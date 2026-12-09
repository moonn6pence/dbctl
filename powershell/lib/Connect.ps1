# =============================================================================
#  lib/Connect.ps1 - DB 클라이언트 실행 (대화형 접속 / 배치 실행 / 짧은 쿼리)
#  비밀번호는 명령행 인자로 넘기지 않음
#    - MariaDB/MySQL : 임시 옵션 파일 (--defaults-extra-file)
#    - PostgreSQL    : 자식 프로세스에만 PGPASSWORD
#    - Oracle        : /nolog + 임시 스크립트의 CONNECT (대화형은 접속 직후 스크립트 삭제)
#  임시 파일은 세션 임시 폴더(%TEMP%\dbctl.xxxx, 본인 전용)에 만들고 종료 시 삭제
# =============================================================================

# ---- 공통 ---------------------------------------------------------------------
function Get-ExtraOpts {
    param($c)
    if (-not $c.Opts) { return @() }
    return @($c.Opts -split '\s+' | Where-Object { $_ })
}

function Get-MysqlClient {
    param($c)
    if ($c.Engine -eq 'mariadb') { return Find-Exe @('mariadb', 'mysql') }
    return Find-Exe @('mysql', 'mariadb')
}

# ---- MySQL/MariaDB TLS ---------------------------------------------------------
# 클라이언트 실행 파일이 MariaDB 계열인지 MySQL 계열인지 (--version 결과로 판별, 캐시)
$script:MysqlFlavorCache = @{}
function Get-MysqlFlavor {
    param([string]$Exe)
    if (-not $Exe) { return 'mysql' }
    if (-not $script:MysqlFlavorCache.ContainsKey($Exe)) {
        $h = Invoke-Native @{ Key = 0; File = $Exe; ArgList = @('--version'); TimeoutSec = 15 }
        $script:MysqlFlavorCache[$Exe] = if ("$($h.Out) $($h.Err)" -match 'MariaDB') { 'mariadb' } else { 'mysql' }
    }
    return $script:MysqlFlavorCache[$Exe]
}

# TLS 옵션 (커넥션 설정 > Settings 순). 클라이언트 종류에 맞는 옵션만 반환
#   MariaDB 클라이언트 11.4+ 는 서버 인증서 검증이 기본으로 켜져 있어,
#   CA 를 모르는 서버(예: RDS MariaDB 10.x)는 CA 파일 지정 또는 검증 끄기가 필요
function Get-MysqlSslArgs {
    param($c, [string]$Exe)
    $ca = if ($c.SslCa) { $c.SslCa } else { $script:SET.SSL_CA }
    $verify = if ($c.SslVerify) { $c.SslVerify } else { $script:SET.SSL_VERIFY }
    $a = @()
    if ((Get-MysqlFlavor $Exe) -eq 'mariadb') {
        if ($ca) { $a += "--ssl-ca=$(Expand-UserPath $ca)" }
        # 11.4 미만 MariaDB 클라이언트는 --ssl-ca 만으로는 검증하지 않으므로 검증 옵션을 명시
        if ($ca -and $verify -ne 'off') { $a += '--ssl-verify-server-cert' }
        if ($verify -eq 'off') { $a += '--skip-ssl-verify-server-cert' }
    } else {
        # MySQL 클라이언트는 기본이 PREFERRED(검증 안 함). CA 가 있고 검증 on 일 때만 CA 검증
        if ($ca) {
            $a += "--ssl-ca=$(Expand-UserPath $ca)"
            if ($verify -ne 'off') { $a += '--ssl-mode=VERIFY_CA' }
        }
    }
    return $a
}

function New-MysqlOptFile {
    param([string]$Pass)
    $f = New-TmpFile 'my' '.cnf'
    $p = $Pass.Replace('\', '\\').Replace('"', '\"')
    Write-Utf8 $f "[client]`npassword=`"$p`"`n"
    return $f
}

# ---- Oracle -------------------------------------------------------------------
function Get-OraClient { return Find-Exe @('sqlplus', 'sql') }
function Get-OraKind {
    param([string]$Path)
    if ([IO.Path]::GetFileNameWithoutExtension($Path) -eq 'sqlplus') { return 'sqlplus' }
    return 'sqlcl'
}

# 접속 식별자: tns > sid > service_name(database)
function Get-OraConnectString {
    param($c)
    if ($c.Tns) { return $c.Tns }
    if ($c.Sid) { return "(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=$($c.Host))(PORT=$($c.Port)))(CONNECT_DATA=(SID=$($c.Sid))))" }
    $d = if ($c.Db) { "/$($c.Db)" } else { '' }
    return "//$($c.Host):$($c.Port)$d"
}

function Get-OraLoginLine {
    param($c)
    $conn = Get-OraConnectString $c
    $role = if ($c.Role) { ' AS ' + $c.Role.ToUpper() } else { '' }
    if ($c.Pass) { return "CONNECT $($c.User)/`"$($c.Pass)`"@$conn$role" }
    return "CONNECT $($c.User)@$conn$role"
}

# sqlplus 는 마지막 문장에 종결자가 없으면 실행하지 않으므로 보정한 사본 생성
function ConvertTo-OraBody {
    param([string]$Src, [string]$Dst)
    $text = Read-Utf8 $Src
    if ($text -and -not $text.EndsWith("`n")) { $text += "`n" }
    $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('--') })
    $last = if ($lines.Count) { $lines[-1].Trim() } else { '' }
    if ($last -and $last -ne '/') {
        $plsql = $text -match '(?im)^\s*(declare|begin|create(\s+or\s+replace)?\s+(editionable\s+|noneditionable\s+)?(procedure|function|package|trigger|type))\b'
        if ($plsql) { if ($last.EndsWith(';')) { $text += "/`n" } else { $text += ";`n/`n" } }
        elseif (-not $last.EndsWith(';')) { $text += "/`n" }
    }
    Write-Utf8 $Dst $text
}

function Get-OraEnv {
    $e = @{}
    if (-not $env:NLS_LANG) { $e.NLS_LANG = 'AMERICAN_AMERICA.AL32UTF8' }   # 출력을 UTF-8 로 받기 위함
    return $e
}

# ---- 비밀번호 / 운영 DB 경고 -------------------------------------------------
# conf 에 비밀번호가 없으면 (대화형일 때) 입력받아 이번 메뉴 동안 메모리에만 보관
function Ensure-Password {
    param([int]$i)
    $c = $script:Conns[$i]
    if ($c.Pass) { return $true }
    if (-not $script:Interactive) { return $false }
    $pw = Read-Secret "  $($c.Folder)/$($c.Name) ($($c.User)) 비밀번호 (건너뛰기: 엔터)"
    if (-not $pw) { return $false }
    $c.Pass = $pw
    return $true
}
function Ensure-Passwords { param([int[]]$Idx) foreach ($i in $Idx) { [void](Ensure-Password $i) } }

function Show-ProdBanner {
    param([int[]]$Idx)
    $prods = @($Idx | Where-Object { $script:Conns[$_].Prod })
    if (-not $prods.Count) { return $false }
    Write-Host ''
    Show-Alert '운영(PROD) DB 가 포함되어 있습니다'
    foreach ($i in $prods) {
        $c = $script:Conns[$i]
        Write-C ("    - {0}/{1}" -f $c.Folder, $c.Name) 'Red' -NoNewline
        Write-Host ("  ({0})" -f (Conn-Desc $i))
    }
    Write-Host ''
    return $true
}

# 운영 DB 접속 전 확인 (진행하면 $true)
function Confirm-Prod {
    param([int]$i)
    $c = $script:Conns[$i]
    if (-not $c.Prod) { return $true }
    Write-Host ''
    Show-Alert '운영(PROD) DB 입니다'
    Write-Host ("  {0}/{1}  ({2})" -f $c.Folder, $c.Name, (Conn-Desc $i))
    Write-Host ''
    switch ($script:SET.PROD_CONFIRM) {
        'off'  { return $true }
        'name' { if ((Ask "접속하려면 커넥션 이름($($c.Name))을 입력하세요: ") -ceq $c.Name) { return $true } }
        default { if ((Ask "접속하려면 'yes' 를 입력하세요: ") -eq 'yes') { return $true } }
    }
    Msg-Warn '접속을 취소했습니다.'
    return $false
}

# ---- 대화형 접속 --------------------------------------------------------------
# 주의: 반드시 단독 문장으로 호출 ( $x = Connect-Db ... 처럼 결과를 받으면 클라이언트 출력이
#       파이프로 바뀌어 대화형 화면이 깨짐). 종료코드는 $script:LastRc 로 전달
function Connect-Db {
    param([int]$i)
    $c = $script:Conns[$i]
    $script:LastRc = 1
    if (-not (Confirm-Prod $i)) { return }
    $extra = @(Get-ExtraOpts $c)
    $tag = if ($c.Prod) { '[PROD] ' } else { '' }
    Write-Host ''
    Msg-Info ("접속: {0}/{1}  ({2}) {3}" -f $c.Folder, $c.Name, $c.Engine, (Conn-Desc $i))
    Write-C '------------------------------------------------------------' 'DarkGray'
    $rc = 0
    $tmp = @()
    $qp = $null      # 쿼리 패널 (Windows Terminal 분할)
    try {
        switch ($c.Fam) {
            'mysql' {
                $client = Get-MysqlClient $c
                if (-not $client) { Msg-Err 'mysql/mariadb 클라이언트를 찾을 수 없습니다. (MariaDB/MySQL 클라이언트 설치 후 PATH 추가)'; $script:LastRc = 127; return }
                $a = @()
                if ($c.Pass) { $opt = New-MysqlOptFile $c.Pass; $tmp += $opt; $a += "--defaults-extra-file=$opt" }   # 반드시 첫 번째 옵션
                $a += @('-h', $c.Host, '-P', $c.Port, '-u', $c.User)
                $a += @(Get-MysqlSslArgs $c $client)
                if (-not $c.Pass) { $a += '-p' }
                if ($script:SET.SET_PROMPT -eq 'on') { $a += ("--prompt={0}({1}) \u [\d]> " -f $tag, $c.Name) }
                $a += $extra
                if ($c.Db) { $a += $c.Db }
                $qp = Start-QPanel $i
                & $client @a
                $rc = $LASTEXITCODE
            }
            'pg' {
                $client = Find-Exe @('psql')
                if (-not $client) { Msg-Err 'psql 을 찾을 수 없습니다. (PostgreSQL 클라이언트 설치 후 PATH 추가)'; $script:LastRc = 127; return }
                $a = @('-h', $c.Host, '-p', $c.Port, '-U', $c.User)
                if ($c.Db) { $a += @('-d', $c.Db) }
                if (-not $c.Pass) { $a += '-W' }
                if ($script:SET.SET_PROMPT -eq 'on') { $a += @('-v', ("PROMPT1={0}({1}) %n@%/%R%# " -f $tag, $c.Name)) }
                $a += $extra
                # 패널은 PGPASSWORD 를 넣기 전에 띄움 (wt 로 여는 창이 이 환경변수를 물려받지 않도록)
                $qp = Start-QPanel $i
                $old = $env:PGPASSWORD
                try {
                    if ($c.Pass) { $env:PGPASSWORD = $c.Pass }
                    & $client @a
                    $rc = $LASTEXITCODE
                } finally {
                    if ($null -eq $old) { Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue } else { $env:PGPASSWORD = $old }
                }
            }
            'ora' {
                $client = Get-OraClient
                if (-not $client) { Msg-Err 'sqlplus 또는 sql(SQLcl) 을 찾을 수 없습니다. (Oracle Instant Client basic + sqlplus 설치 후 PATH 추가)'; $script:LastRc = 127; return }
                $loginFile = New-TmpFile 'login' '.sql'; $tmp += $loginFile
                $del = if ($script:IsWin) { "HOST del /f /q `"$loginFile`"" } else { "HOST rm -f `"$loginFile`"" }
                $body = (Get-OraLoginLine $c) + "`n" + $del + "`n"   # 접속 직후 스크립트 자신을 삭제
                if ($script:SET.SET_PROMPT -eq 'on') { $body += ("SET SQLPROMPT `"{0}({1}) _USER@_CONNECT_IDENTIFIER> `"`n" -f $tag, $c.Name) }
                Write-Utf8 $loginFile $body
                $a = @() + $extra + @('/nolog', ('@' + (Get-ShortPath $loginFile)))
                $qp = Start-QPanel $i
                & $client @a
                $rc = $LASTEXITCODE
            }
        }
    } finally {
        Stop-QPanel $qp
        Remove-Quiet $tmp
    }
    if ($null -eq $rc) { $rc = 0 }
    Write-C '------------------------------------------------------------' 'DarkGray'
    Add-DbHistory $i $rc
    if ($rc -eq 0) { Msg-Ok "접속 종료: $($c.Name)" } else {
        Msg-Err "접속 실패 또는 비정상 종료 (exit code $rc): $($c.Name)"
        if ($c.Fam -eq 'mysql') { Write-C '        TLS 인증서 오류라면 99) Settings → 22) SSL CA 파일 지정 또는 23) 인증서 검증 끄기' 'DarkGray' }
    }
    $script:LastRc = $rc
}

# ---- 배치 실행 ----------------------------------------------------------------
# 실행 명세 만들기 (Invoke-Native / Invoke-NativeParallel 에 전달)
#   Fmt: table | log(표 + 실행한 SQL/영향받은 행 수) | tsv | raw(헤더 없음) | vertical
#   반환: 명세 hashtable, 만들 수 없으면 $null (사유는 ErrFile 에 기록)
function New-BatchSpec {
    param([int]$i, [string]$SqlFile, [string]$OutFile, [string]$ErrFile, [string]$Fmt,
          [int]$TimeoutSec = 0, [int]$ConnTimeout = 0, $Key = $null)
    $c = $script:Conns[$i]
    if (-not $ConnTimeout) { $ConnTimeout = [int]$script:SET.HC_TIMEOUT }
    if ($null -eq $Key) { $Key = $i }
    $extra = @(Get-ExtraOpts $c)
    $spec = @{ Key = $Key; OutFile = $OutFile; ErrFile = $ErrFile; TimeoutSec = $TimeoutSec; Env = @{}; Cleanup = @(); OraPost = $false }
    switch ($c.Fam) {
        'mysql' {
            $client = Get-MysqlClient $c
            if (-not $client) { Write-Utf8 $ErrFile "mysql/mariadb 클라이언트를 찾을 수 없습니다.`n"; Write-Utf8 $OutFile ''; return $null }
            $a = @()
            if ($c.Pass) { $opt = New-MysqlOptFile $c.Pass; $spec.Cleanup += $opt; $a += "--defaults-extra-file=$opt" }
            $a += @('-h', $c.Host, '-P', $c.Port, '-u', $c.User, "--connect-timeout=$ConnTimeout", '--default-character-set=utf8mb4')
            $a += @(Get-MysqlSslArgs $c $client)
            switch ($Fmt) {
                'table'    { $a += '-t' }
                'log'      { $a += @('-t', '-vvv') }
                'tsv'      { $a += '-B' }
                'raw'      { $a += @('-B', '-N') }
                'vertical' { $a += '-E' }
            }
            $a += $extra
            if ($c.Db) { $a += $c.Db }
            $spec.File = $client; $spec.ArgList = $a; $spec.StdinFile = $SqlFile
        }
        'pg' {
            $client = Find-Exe @('psql')
            if (-not $client) { Write-Utf8 $ErrFile "psql 을 찾을 수 없습니다.`n"; Write-Utf8 $OutFile ''; return $null }
            $a = @('-X', '-w', '-v', 'ON_ERROR_STOP=1', '-h', $c.Host, '-p', $c.Port, '-U', $c.User)
            if ($c.Db) { $a += @('-d', $c.Db) }
            switch ($Fmt) {
                'table'    { $a += '-q' }
                'log'      { $a += '-e' }
                'tsv'      { $a += @('-q', '-A', '-F', "`t", '-P', 'footer=off') }
                'raw'      { $a += @('-q', '-A', '-t', '-F', "`t") }
                'vertical' { $a += @('-q', '-x') }
            }
            $a += $extra
            $a += @('-f', $SqlFile)
            if ($c.Pass) { $spec.Env.PGPASSWORD = $c.Pass }
            $spec.Env.PGCONNECT_TIMEOUT = [string]$ConnTimeout
            $spec.Env.PGCLIENTENCODING = 'UTF8'
            $spec.File = $client; $spec.ArgList = $a
        }
        'ora' {
            $client = Get-OraClient
            if (-not $client) { Write-Utf8 $ErrFile "sqlplus 또는 sql(SQLcl) 을 찾을 수 없습니다.`n"; Write-Utf8 $OutFile ''; return $null }
            if (-not $c.Pass) { Write-Utf8 $ErrFile "password 미설정`n"; Write-Utf8 $OutFile ''; return $null }
            $kind = Get-OraKind $client
            $body = New-TmpFile 'body' '.sql'
            ConvertTo-OraBody $SqlFile $body
            $w = New-Object Text.StringBuilder
            # 에러 시 즉시 종료 + ROLLBACK, 모두 성공하면 마지막에 COMMIT
            [void]$w.AppendLine('WHENEVER OSERROR EXIT FAILURE ROLLBACK')
            [void]$w.AppendLine('WHENEVER SQLERROR EXIT FAILURE ROLLBACK')
            [void]$w.AppendLine((Get-OraLoginLine $c))
            [void]$w.AppendLine('SET DEFINE OFF VERIFY OFF SQLBLANKLINES ON TAB OFF TRIMOUT ON TRIMSPOOL ON')
            [void]$w.AppendLine('SET LINESIZE 32767 PAGESIZE 50000 LONG 2000000 LONGCHUNKSIZE 2000000')
            switch ($Fmt) {
                'log' { [void]$w.AppendLine('SET FEEDBACK ON HEADING ON ECHO ON') }
                'tsv' {
                    [void]$w.AppendLine('SET FEEDBACK OFF HEADING ON')
                    if ($kind -eq 'sqlcl') { [void]$w.AppendLine('SET SQLFORMAT csv') } else { [void]$w.AppendLine('SET MARKUP CSV ON QUOTE ON') }
                }
                'raw' { [void]$w.AppendLine('SET PAGESIZE 0 FEEDBACK OFF HEADING OFF') }
                default { [void]$w.AppendLine('SET FEEDBACK ON HEADING ON') }   # table, vertical
            }
            [void]$w.AppendLine("@`"$body`"")
            [void]$w.AppendLine('EXIT SUCCESS COMMIT')
            $wrapper = New-TmpFile 'batch' '.sql'
            Write-Utf8 $wrapper $w.ToString()
            $spec.File = $client; $spec.ArgList = @($extra) + @('-S', '/nolog', ('@' + (Get-ShortPath $wrapper)))
            $spec.Env = Get-OraEnv
            $spec.Cleanup = @($wrapper, $body)
            $spec.OraPost = $true
        }
        default { Write-Utf8 $ErrFile "지원하지 않는 engine: $($c.Engine)`n"; Write-Utf8 $OutFile ''; return $null }
    }
    return $spec
}

# 배치 1건 실행 → 종료코드 (124 = 제한 시간 초과)
function Invoke-DbBatch {
    param([int]$i, [string]$SqlFile, [string]$OutFile, [string]$ErrFile, [string]$Fmt, [int]$TimeoutSec = 0, [int]$ConnTimeout = 0)
    $spec = New-BatchSpec $i $SqlFile $OutFile $ErrFile $Fmt $TimeoutSec $ConnTimeout
    if (-not $spec) { return 127 }
    $h = Invoke-Native $spec
    return [int]$h.ExitCode
}

# 에러 파일에서 대표 메시지 한 줄
function First-Error {
    param([string]$Path)
    $l = @(Read-Lines $Path | Where-Object { $_.Trim() })
    $m = $l | Where-Object { $_ -notmatch 'warning' } | Select-Object -First 1
    if (-not $m) { $m = $l | Select-Object -First 1 }
    if ($m) { return ($m -replace "`t", ' ').Trim() }
    return ''
}

# 짧은 쿼리 → $script:QOut, $script:QErr, 반환값 = 종료코드
function Invoke-DbQuery {
    param([int]$i, [string]$Sql, [int]$Timeout = 0)
    if (-not $Timeout) { $Timeout = [int]$script:SET.HC_TIMEOUT }
    $f = New-TmpFile 'q' '.sql'
    Write-Utf8 $f ($Sql + "`n")
    $rc = Invoke-DbBatch $i $f "$f.out" "$f.err" 'raw' ($Timeout + 5) $Timeout
    $script:QOut = Read-Utf8 "$f.out"; $script:QErr = Read-Utf8 "$f.err"
    Remove-Quiet @($f, "$f.out", "$f.err")
    return $rc
}
