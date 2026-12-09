<#
.SYNOPSIS
    dbctl - 메뉴 기반 원격 DB 접속 도구 (MariaDB/MySQL, PostgreSQL, Oracle) - PowerShell 버전

.DESCRIPTION
    인자 없이 실행하면 메뉴가 나옵니다.
    <대상> = 커넥션 이름 | 폴더/이름 | 폴더명 | 검색어 | ALL(전체)

.EXAMPLE
    dbctl                                  # 메뉴
.EXAMPLE
    dbctl prod-order-db                    # 바로 접속
.EXAMPLE
    dbctl -H production                    # Health Check (실패가 있으면 exit 1)
.EXAMPLE
    dbctl -e "SELECT 1" prod-order-db      # SQL 실행, 결과를 화면으로
.EXAMPLE
    dbctl -T -e "SELECT * FROM t" prod-order-db -o result.tsv
.EXAMPLE
    dbctl -B production                    # 백업
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('c')][string]$Conf,          # 이번 실행에만 사용할 conf 파일
    [Alias('l')][switch]$List,          # 커넥션 목록
    [Alias('H')][switch]$Health,        # Health Check
    [Alias('B')][switch]$Backup,        # 백업
    [Alias('e')][string]$Sql,           # SQL 실행
    [Alias('f')][string]$SqlFile,       # SQL 파일 실행
    [Alias('o')][string]$Out,           # 결과 저장 경로 (-H: CSV, -e/-f 대상 1건: 결과 파일)
    [Alias('T')][switch]$Tsv,           # -e/-f 결과를 TSV 로 (Oracle 은 CSV)
    [Alias('y')][switch]$Yes,           # 변경 구문 실행 허용
    [Alias('V')][switch]$Version,
    [switch]$Help,
    [string]$QPanel,                    # (내부용) 쿼리 패널 모드 - DB Connect 가 Windows Terminal 분할 창에서 실행
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$Target
)

$ErrorActionPreference = 'Continue'
$script:VERSION = '4.1.0-ps'
$script:BaseDir = $PSScriptRoot
# 공용 파일(sql 프리셋, 샘플 conf)은 저장소 최상위에 있음. 같은 폴더에 있으면 그쪽을 우선 사용
$script:SqlDir = Join-Path $PSScriptRoot 'sql'
if (-not (Test-Path -LiteralPath $script:SqlDir)) { $script:SqlDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'sql' }
$script:SampleConf = Join-Path $PSScriptRoot 'db.conf.sample'
if (-not (Test-Path -LiteralPath $script:SampleConf)) { $script:SampleConf = Join-Path (Split-Path -Parent $PSScriptRoot) 'db.conf.sample' }

foreach ($lib in @('Common', 'Config', 'History', 'Process', 'Connect', 'UI', 'QPanel')) {
    . (Join-Path (Join-Path $PSScriptRoot 'lib') "$lib.ps1")
}

# ---- 메뉴 등록 ----------------------------------------------------------------
$script:Menus = New-Object System.Collections.ArrayList

# Register-Menu <번호> <제목> <함수명>   (0 은 Exit 예약, 90 이상은 메뉴 아래쪽)
function Register-Menu {
    param([int]$No, [string]$Title, [string]$Func)
    if ($No -le 0) { Msg-Warn "메뉴 번호가 올바르지 않습니다: $No ($Title)"; return }
    if (@($script:Menus | Where-Object { $_.No -eq $No }).Count) { Msg-Warn "메뉴 번호 중복: $No ($Title) → 무시"; return }
    [void]$script:Menus.Add([pscustomobject]@{ No = $No; Title = $Title; Func = $Func })
}

foreach ($m in @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'modules') -Filter '*.ps1' -File | Sort-Object Name)) {
    . $m.FullName
}

function Main-Menu {
    $order = @($script:Menus | Sort-Object No)
    while ($true) {
        Print-Header 'Main Menu'
        Write-Host '  conf: ' -NoNewline; Write-C $script:CONF_FILE 'DarkGray'
        Write-Host ''
        foreach ($m in $order) { if ($m.No -lt 90) { Menu-Item $m.No $m.Title } }
        Write-Host ''
        foreach ($m in $order) { if ($m.No -ge 90) { Menu-Item $m.No $m.Title } }
        Menu-Item 0 'Exit'
        Write-Host ''
        $r = Ask '메뉴 번호 입력: '
        if ($r -match '^(0|q)$') { Write-Host '종료합니다.'; return }
        if (-not $r) { continue }
        $m = $order | Where-Object { [string]$_.No -eq $r } | Select-Object -First 1
        if ($m) { & $m.Func } else { Msg-Err "잘못된 입력입니다: $r"; Pause-Key }
    }
}

# ---- CLI ---------------------------------------------------------------------
function Show-Usage {
    Write-Host @"
dbctl v$($script:VERSION) - 메뉴 기반 원격 DB 접속 도구 (MariaDB/MySQL, PostgreSQL, Oracle)

사용법:
  dbctl                                메뉴 실행
  dbctl <대상>                          바로 접속 (이름/폴더명 일치 → 즉시, 여러 건이면 선택)
  dbctl -l                             커넥션 목록
  dbctl -H [대상]                       Health Check (대상 생략 = 전체, 1건이면 상세 정보 포함)
  dbctl -H [대상] -o result.csv         Health Check + CSV 저장
  dbctl -e "SQL" <대상> [-o 파일]        SQL 실행 (대상 1건이면 결과를 화면 또는 -o 파일로)
  dbctl -f file.sql <대상>              SQL 파일 실행
  dbctl -B <대상>                       백업 (Settings 의 백업 설정 사용)

  <대상>: 커넥션 이름 | 폴더/이름 | 폴더명 | 검색어 | ALL(전체)

옵션 (긴 이름도 사용 가능):
  -c  / -Conf FILE     이번 실행에만 사용할 conf 파일
  -o  / -Out FILE      결과 저장 경로
  -T  / -Tsv           (-e/-f) TSV 로 출력 (Oracle 은 CSV)
  -y  / -Yes           (-e/-f) 변경 구문(INSERT/UPDATE/DDL 등) 실행 허용. 없으면 거부
  -V  / -Version       버전
  -Help                도움말  (Get-Help dbctl -Examples 도 가능)

  ※ PowerShell 은 옵션을 붙여 쓸 수 없습니다: -Ty (X) → -T -y (O)

종료코드: 0 = 모두 성공, 1 = 하나 이상 실패, 2 = 사용법 오류

환경변수:
  DBCTL_CONF       conf 파일 경로        (예전 이름 DBCONN_CONF 도 인식)
  DBCTL_NOCLEAR    설정 시 메뉴 화면을 지우지 않음
  NO_COLOR         설정 시 색상 끔
"@
}

function Cli-LoadConf {
    [void](Load-Conf)
    if ($script:Conns.Count -eq 0) {
        Show-ConfWarnings
        Msg-Err "등록된 DB 커넥션이 없습니다: $($script:CONF_FILE)"
        exit 1
    }
}

function Cli-Targets {
    param([string]$Keyword, [bool]$Required)
    if (-not $Keyword -and $Required) { Msg-Err '대상을 지정하세요. (커넥션 이름 | 폴더명 | 검색어 | ALL)'; exit 2 }
    if (-not (Resolve-Targets $Keyword)) { Msg-Err "'$Keyword' 에 해당하는 커넥션이 없습니다. ('dbctl -l' 로 목록 확인)"; exit 1 }
}

# 아래 Cli-* 함수는 단독 문장으로 호출하고 결과는 $script:CliRc 로 받음
function Cli-QuickConnect {
    param([string]$Keyword)
    Cli-LoadConf
    $exact = @()
    for ($i = 0; $i -lt $script:Conns.Count; $i++) {
        $c = $script:Conns[$i]
        if ($c.Name -ceq $Keyword -or "$($c.Folder)/$($c.Name)" -ceq $Keyword) { $exact += $i }
    }
    if ($exact.Count -eq 1) { Connect-Db $exact[0]; $script:CliRc = $script:LastRc; return }
    $cand = @(if ($exact.Count -gt 1) { $exact } else { Search-Conns $Keyword })
    if ($cand.Count -eq 0) { Msg-Err "'$Keyword' 와 일치하는 커넥션이 없습니다. ('dbctl -l' 로 목록 확인)"; $script:CliRc = 1; return }
    if ($cand.Count -eq 1) { Connect-Db $cand[0]; $script:CliRc = $script:LastRc; return }
    if (Test-FzfEnabled) {
        $p = Select-Fzf '' $cand
        if ($p -lt 0) { $script:CliRc = 1; return }
        Connect-Db $p; $script:CliRc = $script:LastRc; return
    }
    $script:UiShowFolder = $true
    Show-ConnMenu "'$Keyword' 검색 결과 ($($cand.Count)건)" $cand
    $script:CliRc = 0
}

function Cli-Health {
    param([string]$Keyword, [string]$OutPath)
    Cli-LoadConf
    Cli-Targets $Keyword $false
    $idx = $script:TargetIdx
    Hc-Run $idx
    Hc-Print $idx
    if ($idx.Count -eq 1) { Hc-Detail $idx[0] }
    if ($OutPath) {
        $p = Expand-UserPath $OutPath
        if (Hc-SaveCsv $p $idx) { Msg-Ok "CSV 저장: $p" } else { Msg-Err "CSV 저장 실패: $p" }
    }
    $script:CliRc = if ($script:HcFails -eq 0) { 0 } else { 1 }
}

function Cli-Sql {
    param([string]$SqlText, [string]$File, [string]$Keyword, [string]$OutPath)
    Cli-LoadConf
    Cli-Targets $Keyword $true
    $idx = $script:TargetIdx
    $src = New-TmpFile 'sql' '.sql'
    if ($File) {
        $p = Expand-UserPath $File
        if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-Item -LiteralPath $p).Length -eq 0) { Msg-Err "읽을 수 없거나 빈 파일입니다: $p"; exit 2 }
        Copy-Item -LiteralPath $p -Destination $src -Force
    } else {
        Write-Utf8 $src ($SqlText + "`n")
    }
    $writes = Get-SqlWrites $src
    if ($writes -and -not $Yes) { Msg-Err "변경 가능 구문이 감지되었습니다: $writes  → 실행하려면 -y 옵션을 추가하세요."; exit 2 }
    $mode = if ($writes) { 'seq' } else { 'par' }
    $fmt = if ($Tsv) { 'tsv' } else { 'table' }
    if (-not (SqlRun-Prepare $src $fmt)) { exit 1 }

    if ($idx.Count -eq 1) {
        $i = $idx[0]
        if (-not $Tsv) { $script:SqlRun.Fmt = 'table' }     # 1건은 결과만 깔끔하게
        if (-not $script:Conns[$i].Pass) { Msg-Err "$($script:Conns[$i].Name): password 미설정 (CLI 에서는 입력받지 않음)"; $script:CliRc = 1; return }
        $s = SqlRun-Spec $i
        $h = if ($s) { Invoke-Native $s } else { $null }
        $r = SqlRun-Result $i $h
        $o = SqlRun-OutFile $i
        if ($r.St -ne 'OK') { Msg-Err "$($script:Conns[$i].Folder)/$($script:Conns[$i].Name): $($r.Msg)"; $script:CliRc = 1; return }
        if ($OutPath) {
            $p = Expand-UserPath $OutPath
            Copy-Item -LiteralPath $o -Destination $p -Force
            Msg-Ok "결과 저장: $p"
        } else {
            Read-Lines $o | Write-Output
        }
        $script:CliRc = 0
        return
    }
    SqlRun-Execute $mode $idx
    SqlRun-SaveSummary $idx
    SqlRun-Print $idx
    Write-Host ''
    Msg-Info "결과 저장 위치: $($script:SqlRun.Dir)"
    $script:CliRc = if ($script:SqlFails -eq 0) { 0 } else { 1 }
}

function Cli-Backup {
    param([string]$Keyword)
    Cli-LoadConf
    Cli-Targets $Keyword $true
    Backup-Run $false '' $script:TargetIdx
    $script:CliRc = if ($script:BkFails -eq 0) { 0 } else { 1 }
}

# ---- 시작 --------------------------------------------------------------------
$exitCode = 0
New-SessionTmp
try {
    if ($Help)    { Show-Usage; exit 0 }
    if ($Version) { Write-Host "dbctl v$($script:VERSION)"; exit 0 }
    $script:OptConf = $Conf
    Invoke-LegacyMigration
    Load-Settings
    if ($QPanel) { Invoke-QPanelMain $QPanel; exit 0 }
    $kw = if ($Target) { ($Target -join ' ').Trim() } else { '' }
    $script:CliRc = 0

    if ($List) {
        $script:Interactive = $false
        Cli-LoadConf; Show-AllConns
    } elseif ($Health) {
        $script:Interactive = $false
        Cli-Health $kw $Out
        $exitCode = $script:CliRc
    } elseif ($Sql -or $SqlFile) {
        $script:Interactive = $false
        Cli-Sql $Sql $SqlFile $kw $Out
        $exitCode = $script:CliRc
    } elseif ($Backup) {
        $script:Interactive = $false
        Cli-Backup $kw
        $exitCode = $script:CliRc
    } elseif ($kw) {
        Cli-QuickConnect $kw
        $exitCode = $script:CliRc
    } else {
        Show-ConfPermWarning
        Main-Menu
    }
} catch {
    if ($_.Exception.Message -ne 'DBCTL_EXIT') {
        Msg-Err "예기치 않은 오류: $($_.Exception.Message)"
        Write-Host $_.ScriptStackTrace
        $exitCode = 1
    }
} finally {
    Remove-Quiet @($script:SessionTmp)
}
exit $exitCode
