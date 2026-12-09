# =============================================================================
#  lib/Config.ps1 - 도구 설정(dbctl.rc) 및 DB 접속정보(db.conf) 로드 / 검색
# =============================================================================

if ($script:IsWin) {
    $script:AppDir   = Join-Path $env:APPDATA 'dbctl'
    $script:StateDir = Join-Path $env:LOCALAPPDATA 'dbctl'
    $defBackup = '~\dbctl_backup'
} else {
    $cfgBase = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HOME '.config' }
    $stBase  = if ($env:XDG_STATE_HOME)  { $env:XDG_STATE_HOME }  else { Join-Path (Join-Path $HOME '.local') 'state' }
    $script:AppDir   = Join-Path $cfgBase 'dbctl'
    $script:StateDir = Join-Path $stBase 'dbctl'
    $defBackup = '~/dbctl_backup'
}
$script:RcFile      = Join-Path $script:AppDir 'dbctl.rc'
$script:DefaultConf = Join-Path $script:AppDir 'db.conf'

# ---- 도구 설정 ----------------------------------------------------------------
$script:SET = [ordered]@{
    CONF_FILE         = ''                                 # 비어 있으면 기본 경로
    USE_FZF           = 'auto'                             # auto | on | off
    PROD_CONFIRM      = 'yes'                              # yes | name | off
    PROD_PATTERN      = '^(prod|prd|production|live)'      # env 미지정 시 운영으로 볼 폴더명 정규식
    SET_PROMPT        = 'on'                               # 클라이언트 프롬프트에 커넥션명/PROD 표시
    HC_PARALLEL       = '8'                                # 동시 실행 수
    HC_TIMEOUT        = '5'                                # 접속 타임아웃(초)
    RECENT_SIZE       = '15'
    SQL_TIMEOUT       = '0'                                # SQL Run 제한 시간(초), 0 = 무제한
    BACKUP_DIR        = $defBackup
    BACKUP_COMPRESS   = 'gzip'                             # gzip | zstd | none
    BACKUP_PG_FORMAT  = 'custom'                           # custom | plain
    BACKUP_MYSQL_OPTS = '--single-transaction --quick --routines --triggers --events --hex-blob'
    BACKUP_PG_OPTS    = ''
    BACKUP_KEEP_DAYS  = '0'
    BACKUP_ORA_METHOD = 'ddl'                              # ddl | expdp | both
    ORA_DP_DIR        = 'DATA_PUMP_DIR'
    EXPDP_OPTS        = ''
    SSL_CA            = ''                                 # MySQL/MariaDB TLS CA 파일 (예: RDS global-bundle.pem)
    SSL_VERIFY        = 'on'                               # 서버 인증서 검증 on | off
    SQL_DIR           = ''                                 # SQL Run 파일 선택(fzf) 검색 폴더, 비우면 실행한 현재 폴더
    QUERY_PANEL       = 'auto'                             # DB Connect 쿼리 패널(Windows Terminal 분할) auto | on | off
    QUERY_SEND        = 'insert'                           # 쿼리 보내기 insert(붙여넣기) | execute(붙여넣기+Enter) | copy(클립보드)
    QUERY_PANEL_WIDTH = '40'                               # 패널 폭(%)
}
$script:CONF_FILE = ''
$script:OptConf   = ''

function Load-Settings {
    foreach ($line in (Read-Lines $script:RcFile)) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $pos = $t.IndexOf('=')
        if ($pos -lt 1) { continue }
        $k = $t.Substring(0, $pos).Trim()
        $v = $t.Substring($pos + 1).Trim()
        if ($script:SET.Contains($k)) { $script:SET[$k] = $v }
    }
    $S = $script:SET
    if ($S.USE_FZF -notmatch '^(auto|on|off)$')            { $S.USE_FZF = 'auto' }
    if ($S.PROD_CONFIRM -notmatch '^(yes|name|off)$')      { $S.PROD_CONFIRM = 'yes' }
    if ($S.SET_PROMPT -notmatch '^(on|off)$')              { $S.SET_PROMPT = 'on' }
    if (-not (Test-IntRange $S.HC_PARALLEL 1 64))          { $S.HC_PARALLEL = '8' }
    if (-not (Test-IntRange $S.HC_TIMEOUT 1 120))          { $S.HC_TIMEOUT = '5' }
    if (-not (Test-IntRange $S.RECENT_SIZE 1 100))         { $S.RECENT_SIZE = '15' }
    if (-not (Test-IntRange $S.SQL_TIMEOUT 0 86400))       { $S.SQL_TIMEOUT = '0' }
    if (-not (Test-IntRange $S.BACKUP_KEEP_DAYS 0 3650))   { $S.BACKUP_KEEP_DAYS = '0' }
    if ($S.BACKUP_COMPRESS -notmatch '^(gzip|zstd|none)$') { $S.BACKUP_COMPRESS = 'gzip' }
    if ($S.BACKUP_PG_FORMAT -notmatch '^(custom|plain)$')  { $S.BACKUP_PG_FORMAT = 'custom' }
    if ($S.BACKUP_ORA_METHOD -notmatch '^(ddl|expdp|both)$') { $S.BACKUP_ORA_METHOD = 'ddl' }
    if ($S.SSL_VERIFY -notmatch '^(on|off)$')              { $S.SSL_VERIFY = 'on' }
    if ($S.QUERY_PANEL -notmatch '^(auto|on|off)$')        { $S.QUERY_PANEL = 'auto' }
    if ($S.QUERY_SEND -notmatch '^(insert|execute|copy)$') { $S.QUERY_SEND = 'insert' }
    if (-not (Test-IntRange $S.QUERY_PANEL_WIDTH 25 70))   { $S.QUERY_PANEL_WIDTH = '40' }
    if ($S.ORA_DP_DIR -notmatch '^[A-Za-z][A-Za-z0-9_$#]*$') { $S.ORA_DP_DIR = 'DATA_PUMP_DIR' }
    if (-not $S.BACKUP_DIR) { $S.BACKUP_DIR = $defBackup }
    Resolve-ConfPath
}

# 예전 이름(dbconn) 의 설정/데이터 폴더가 있고 새 폴더가 없으면 한 번 복사
#   rc 파일 이름 변경, rc 안의 예전 경로(conf, CA 파일 등)를 새 경로로 바꿈. 예전 폴더는 그대로 둠
function Invoke-LegacyMigration {
    $oldApp   = Join-Path (Split-Path -Parent $script:AppDir) 'dbconn'
    $oldState = Join-Path (Split-Path -Parent $script:StateDir) 'dbconn'
    try {
        if ((Test-Path -LiteralPath $oldApp -PathType Container) -and -not (Test-Path -LiteralPath $script:AppDir)) {
            Copy-Item -LiteralPath $oldApp -Destination $script:AppDir -Recurse
            $oldRc = Join-Path $script:AppDir 'dbconn.rc'
            if ((Test-Path -LiteralPath $oldRc) -and -not (Test-Path -LiteralPath $script:RcFile)) { Move-Item -LiteralPath $oldRc -Destination $script:RcFile }
            if (Test-Path -LiteralPath $script:RcFile) { Write-Utf8 $script:RcFile ((Read-Utf8 $script:RcFile).Replace($oldApp, $script:AppDir)) }
            Msg-Info "예전 dbconn 설정을 복사했습니다: $oldApp → $($script:AppDir)"
        }
        if ((Test-Path -LiteralPath $oldState -PathType Container) -and -not (Test-Path -LiteralPath $script:StateDir)) {
            Copy-Item -LiteralPath $oldState -Destination $script:StateDir -Recurse
            Msg-Info "예전 dbconn 이력/결과를 복사했습니다: $oldState → $($script:StateDir)"
        }
    } catch { Msg-Warn "예전 설정 복사 중 오류: $($_.Exception.Message)" }
}

# conf 경로 우선순위: -Conf(-c) > DBCTL_CONF > 저장값 > 기본값
function Resolve-ConfPath {
    $p = $script:SET.CONF_FILE
    $envConf = if ($env:DBCTL_CONF) { $env:DBCTL_CONF } else { $env:DBCONN_CONF }   # DBCONN_CONF: 예전 이름 호환
    if ($envConf) { $p = $envConf }
    if ($script:OptConf)  { $p = $script:OptConf }
    if (-not $p) { $p = $script:DefaultConf }
    $script:CONF_FILE = Expand-UserPath $p
}

function Save-Settings {
    Ensure-Dir $script:AppDir
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('# dbctl 설정 파일 - 99) Settings 메뉴에서 변경됩니다.')
    foreach ($k in $script:SET.Keys) { [void]$sb.AppendLine("$k=$($script:SET[$k])") }
    Write-Utf8 $script:RcFile $sb.ToString()
}

function Set-Setting {
    param([string]$Key, [string]$Value)
    $script:SET[$Key] = $Value
    try { Save-Settings; return $true } catch { Msg-Err "설정 저장 실패: $($script:RcFile)"; return $false }
}

# ---- 엔진 ---------------------------------------------------------------------
function Get-EngineFamily {
    param([string]$Engine)
    switch -regex ($Engine.ToLower()) {
        '^(mariadb|mysql|aurora-mysql|aurora_mysql)$' { return 'mysql' }
        '^(postgresql|postgres|pg|psql|aurora-postgresql|aurora_postgresql)$' { return 'pg' }
        '^(oracle|ora|oracle-ee|oracle-se2|oracle-ee-cdb|oracle-se2-cdb)$' { return 'ora' }
    }
    return ''
}
function Get-DefaultPort {
    param([string]$Engine)
    switch (Get-EngineFamily $Engine) { 'mysql' { return '3306' } 'pg' { return '5432' } 'ora' { return '1521' } }
    return ''
}

function Test-FolderProd {
    param([string]$Folder)
    $pat = $script:SET.PROD_PATTERN
    if (-not $pat) { return $false }
    try { return ($Folder -match $pat) } catch { return $false }   # -match 는 대소문자 무시
}

# ---- DB 접속정보 (db.conf) ----------------------------------------------------
$script:Conns = New-Object System.Collections.ArrayList
$script:Folders = New-Object System.Collections.ArrayList
$script:ConfWarnings = New-Object System.Collections.ArrayList

function New-ConnEntry {
    return [ordered]@{ name = ''; line = 0; folder = ''; engine = ''; host = ''; port = ''; user = ''; pass = '';
                       db = ''; opts = ''; env = ''; sid = ''; tns = ''; schema = ''; role = ''; sslca = ''; sslverify = '' }
}

function Commit-ConnEntry {
    param($e)
    if (-not $e -or -not $e.name) { return }
    $fam = Get-EngineFamily $e.engine
    $miss = @()
    if (-not $e.host -and -not ($fam -eq 'ora' -and $e.tns)) { $miss += 'endpoint' }
    if (-not $e.user)   { $miss += 'username' }
    if (-not $e.engine) { $miss += 'engine' }
    if ($miss.Count) { [void]$script:ConfWarnings.Add("[$($e.name)] (line $($e.line)) 필수 항목 누락: $($miss -join ', ') → 건너뜀"); return }
    if (-not $fam)   { [void]$script:ConfWarnings.Add("[$($e.name)] (line $($e.line)) 지원하지 않는 engine '$($e.engine)' → 건너뜀 (mariadb/mysql/postgresql/oracle)"); return }
    if (-not $e.port) { $e.port = Get-DefaultPort $e.engine }
    if ($e.port -notmatch '^\d+$') { [void]$script:ConfWarnings.Add("[$($e.name)] (line $($e.line)) port 값이 숫자가 아님: '$($e.port)' → 건너뜀"); return }
    if (-not $e.folder) { $e.folder = 'default' }
    if ($e.sslverify -and $e.sslverify -notmatch '^(on|off)$') {
        [void]$script:ConfWarnings.Add("[$($e.name)] (line $($e.line)) ssl_verify 는 on 또는 off → 무시 (Settings 값 사용)"); $e.sslverify = ''
    }

    $prod = $false
    switch -regex ($e.env.ToLower()) {
        '^(prod|production|prd|live)$' { $prod = $true }
        '^$' { $prod = Test-FolderProd $e.folder }
    }
    $c = [pscustomobject]@{
        Name = $e.name; Folder = $e.folder; Engine = $e.engine.ToLower(); Fam = $fam
        Host = $e.host; Port = $e.port; User = $e.user; Pass = $e.pass; Db = $e.db; Opts = $e.opts
        Env = $e.env; Prod = $prod; Sid = $e.sid; Tns = $e.tns; Schema = $e.schema; Role = $e.role
        SslCa = $e.sslca; SslVerify = $e.sslverify.ToLower()
    }
    [void]$script:Conns.Add($c)
}

function Load-Conf {
    $script:Conns.Clear(); $script:Folders.Clear(); $script:ConfWarnings.Clear()
    if (-not (Test-Path -LiteralPath $script:CONF_FILE -PathType Leaf)) {
        [void]$script:ConfWarnings.Add("conf 파일이 없습니다: $($script:CONF_FILE)  (99) Settings 에서 경로 변경/샘플 생성)")
        return $false
    }
    try { $lines = Read-Lines $script:CONF_FILE } catch {
        [void]$script:ConfWarnings.Add("conf 파일을 읽을 수 없습니다: $($script:CONF_FILE)"); return $false
    }
    $cur = $null; $n = 0
    foreach ($raw in $lines) {
        $n++
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#') -or $line.StartsWith(';')) { continue }
        if ($line -match '^\[(.*)\]$') {
            $sec = $Matches[1].Trim()
            Commit-ConnEntry $cur
            $cur = New-ConnEntry; $cur.name = $sec; $cur.line = $n
            if (-not $sec) { [void]$script:ConfWarnings.Add("line ${n}: 빈 섹션 이름") }
            continue
        }
        $pos = $line.IndexOf('=')
        if ($pos -lt 1) { [void]$script:ConfWarnings.Add("line ${n}: 해석할 수 없는 줄 → 무시"); continue }
        if (-not $cur)  { [void]$script:ConfWarnings.Add("line ${n}: [섹션] 밖의 항목 → 무시"); continue }
        $key = $line.Substring(0, $pos).Trim().ToLower()
        $val = $line.Substring($pos + 1).Trim()
        if ($val.Length -ge 2 -and (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'")))) {
            $val = $val.Substring(1, $val.Length - 2)
        }
        switch -regex ($key) {
            '^(folder|category|group)$'                         { $cur.folder = $val; break }
            '^(engine|dbms|type)$'                              { $cur.engine = $val; break }
            '^(endpoint|host|hostname)$'                        { $cur.host = $val; break }
            '^port$'                                            { $cur.port = $val; break }
            '^(username|user)$'                                 { $cur.user = $val; break }
            '^(password|pass|passwd)$'                          { $cur.pass = $val; break }
            '^(database|dbname|db|service_name|service)$'       { $cur.db = $val; break }
            '^(options|opts|extra)$'                            { $cur.opts = $val; break }
            '^(env|environment)$'                               { $cur.env = $val; break }
            '^sid$'                                             { $cur.sid = $val; break }
            '^(tns|tns_alias|connect_string)$'                  { $cur.tns = $val; break }
            '^(schema|schemas)$'                                { $cur.schema = $val; break }
            '^role$'                                            { $cur.role = $val; break }
            '^(ssl_ca|ssl-ca|sslca)$'                           { $cur.sslca = $val; break }
            '^(ssl_verify|ssl-verify|sslverify)$'               { $cur.sslverify = $val; break }
            default { [void]$script:ConfWarnings.Add("line ${n}: 알 수 없는 키 '$key' → 무시") }
        }
    }
    Commit-ConnEntry $cur
    foreach ($c in $script:Conns) { if (-not $script:Folders.Contains($c.Folder)) { [void]$script:Folders.Add($c.Folder) } }
    return $true
}

function Show-ConfWarnings { foreach ($w in $script:ConfWarnings) { Msg-Warn $w } }

function Show-ConfPermWarning {
    if ($script:IsWin -or -not (Test-Path -LiteralPath $script:CONF_FILE)) { return }
    try {
        $mode = (& stat -c '%a' $script:CONF_FILE 2>$null)
        if ($mode -and ([Convert]::ToInt32($mode, 8) -band 63)) {
            Msg-Warn "conf 파일 권한이 $mode 입니다. 'chmod 600 $($script:CONF_FILE)' 를 권장합니다."
        }
    } catch { }
}

# ---- 조회 헬퍼 ----------------------------------------------------------------
function Conn { param([int]$i) return $script:Conns[$i] }

function Conn-Desc {
    param([int]$i)
    $c = $script:Conns[$i]
    if ($c.Tns) { return "$($c.User)@$($c.Tns)" }
    if ($c.Sid) { return "$($c.User)@$($c.Host):$($c.Port):$($c.Sid)" }
    $d = if ($c.Db) { "/$($c.Db)" } else { '' }
    return "$($c.User)@$($c.Host):$($c.Port)$d"
}

function All-Idx { if ($script:Conns.Count -eq 0) { return @() }; return @(0..($script:Conns.Count - 1)) }

function Folder-Conns {
    param([string]$Folder)
    $r = @()
    for ($i = 0; $i -lt $script:Conns.Count; $i++) { if ($script:Conns[$i].Folder -ceq $Folder) { $r += $i } }
    return $r
}

function Find-Conn {
    param([string]$Folder, [string]$Name)
    for ($i = 0; $i -lt $script:Conns.Count; $i++) {
        $c = $script:Conns[$i]
        if ($c.Folder -ceq $Folder -and $c.Name -ceq $Name) { return $i }
    }
    return -1
}

# 키워드 검색 (대소문자 무시, 공백으로 나눈 단어 모두 포함 = AND)
#   1차: 폴더/이름/env → 결과 없으면 2차: 엔진/호스트/포트/DB/SID/TNS 까지
function Search-Conns {
    param([string]$Keyword)
    $words = @($Keyword.ToLower() -split '\s+' | Where-Object { $_ })
    foreach ($level in 1, 2) {
        $r = @()
        for ($i = 0; $i -lt $script:Conns.Count; $i++) {
            $c = $script:Conns[$i]
            $hay = "$($c.Folder)/$($c.Name) $($c.Env)"
            if ($level -eq 2) { $hay += " $($c.Engine) $($c.Host):$($c.Port) $($c.Db) $($c.Sid) $($c.Tns)" }
            $hay = $hay.ToLower()
            $ok = $true
            foreach ($w in $words) { if (-not $hay.Contains($w)) { $ok = $false; break } }
            if ($ok) { $r += $i }
        }
        if ($r.Count) { return $r }
    }
    return @()
}

# CLI 대상 해석 → $script:TargetIdx, $script:TargetLabel (대상이 없으면 $false)
function Resolve-Targets {
    param([string]$Keyword)
    $script:TargetIdx = @(); $script:TargetLabel = ''
    if (-not $Keyword -or $Keyword -eq 'ALL' -or $Keyword -eq 'all') {
        $script:TargetIdx = @(All-Idx); $script:TargetLabel = '전체'
    } else {
        $f = @(Folder-Conns $Keyword)
        if ($f.Count) { $script:TargetIdx = $f; $script:TargetLabel = "폴더 $Keyword" }
        else {
            $ex = @()
            for ($i = 0; $i -lt $script:Conns.Count; $i++) {
                $c = $script:Conns[$i]
                if ($c.Name -ceq $Keyword -or "$($c.Folder)/$($c.Name)" -ceq $Keyword) { $ex += $i }
            }
            if ($ex.Count) { $script:TargetIdx = $ex; $script:TargetLabel = $Keyword }
            else { $script:TargetIdx = @(Search-Conns $Keyword); $script:TargetLabel = "검색 '$Keyword'" }
        }
    }
    return ($script:TargetIdx.Count -gt 0)
}
