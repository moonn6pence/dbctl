# =============================================================================
#  lib/Common.ps1 - 공통 유틸 (출력, 입력, 문자열, 경로, 시간, 파일)
#  PowerShell 5.1 / 7 공통 문법만 사용
# =============================================================================

$script:IsWin     = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($IsWindows -eq $true)
$script:UseColor  = -not $env:NO_COLOR
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:Interactive = $true      # CLI 모드에서는 $false (비밀번호 입력 등을 묻지 않음)

# ---- 출력 --------------------------------------------------------------------
function Write-C {
    param([string]$Text, [string]$Color = '', [switch]$NoNewline, [string]$Back = '')
    $p = @{ Object = $Text; NoNewline = [bool]$NoNewline }
    if ($script:UseColor -and $Color) { $p.ForegroundColor = $Color }
    if ($script:UseColor -and $Back)  { $p.BackgroundColor = $Back }
    Write-Host @p
}
function Msg-Err  { param([string]$m) Write-C '[ERROR] ' 'Red' -NoNewline; Write-Host $m }
function Msg-Warn { param([string]$m) Write-C '[WARN]  ' 'Yellow' -NoNewline; Write-Host $m }
function Msg-Ok   { param([string]$m) Write-C '[OK]    ' 'Green' -NoNewline; Write-Host $m }
function Msg-Info { param([string]$m) Write-C '[INFO]  ' 'Cyan' -NoNewline; Write-Host $m }

function Show-Alert { param([string]$m) Write-Host '  ' -NoNewline; Write-C "  !!!  $m  !!!  " 'White' -Back 'DarkRed' }

# 상태값 색상 출력 (줄바꿈 없음)
function Write-Status {
    param([string]$Status, [string]$Text)
    switch ($Status) {
        'OK'    { Write-C $Text 'Green'    -NoNewline }
        'FAIL'  { Write-C $Text 'Red'      -NoNewline }
        'SKIP'  { Write-C $Text 'Yellow'   -NoNewline }
        default { Write-C $Text 'DarkGray' -NoNewline }
    }
}

function Clear-Screen {
    if (-not ($env:DBCTL_NOCLEAR -or $env:DBCONN_NOCLEAR)) { try { Clear-Host } catch { } }
}

# ---- 입력 --------------------------------------------------------------------
# 한 줄 입력 (앞뒤 공백 제거). 입력 스트림이 끝나면(Ctrl+Z) 종료
function Ask {
    param([string]$Prompt)
    Write-Host $Prompt -NoNewline
    $r = [Console]::ReadLine()
    if ($null -eq $r) { Write-Host ''; throw 'DBCTL_EXIT' }
    return $r.Trim()
}

function Pause-Key { [void](Ask '엔터를 누르면 계속합니다...') }

function Confirm-YN {
    param([string]$Prompt)
    $r = Ask "$Prompt (y/N): "
    return ($r -match '^(y|yes)$')
}

function Read-Secret {
    param([string]$Prompt)
    $s = Read-Host -Prompt $Prompt -AsSecureString
    if ($null -eq $s -or $s.Length -eq 0) { return '' }
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

# ---- 문자열 ------------------------------------------------------------------
function Pad {
    param($Text, [int]$Width)
    $s = [string]$Text
    if ($s.Length -ge $Width) { return $s }
    return $s + (' ' * ($Width - $s.Length))
}
function PadL {
    param($Text, [int]$Width)
    $s = [string]$Text
    if ($s.Length -ge $Width) { return $s }
    return (' ' * ($Width - $s.Length)) + $s
}
function Truncate {
    param([string]$Text, [int]$Max)
    if ($null -eq $Text) { return '' }
    if ($Text.Length -gt $Max) { return $Text.Substring(0, $Max - 3) + '...' }
    return $Text
}
function Safe-Name { param([string]$s) return ($s -replace '[^A-Za-z0-9._-]', '_') }

function Csv-Row {
    param([object[]]$Fields)
    $out = foreach ($f in $Fields) { '"' + ([string]$f).Replace('"', '""') + '"' }
    return ($out -join ',')
}

function Human-Size {
    param([long]$Bytes)
    $u = @('B', 'KB', 'MB', 'GB', 'TB')
    $v = [double]$Bytes; $i = 0
    while ($v -ge 1024 -and $i -lt $u.Count - 1) { $v /= 1024; $i++ }
    if ($i -eq 0) { return "$Bytes B" }
    return ('{0:N1} {1}' -f $v, $u[$i])
}

function Fmt-Duration {
    param([int]$Sec)
    if ($Sec -ge 3600) { return ('{0}h{1:00}m{2:00}s' -f [int][math]::Floor($Sec / 3600), [int][math]::Floor(($Sec % 3600) / 60), ($Sec % 60)) }
    if ($Sec -ge 60)   { return ('{0}m{1:00}s' -f [int][math]::Floor($Sec / 60), ($Sec % 60)) }
    return "${Sec}s"
}

function Test-IntRange {
    param([string]$Value, [int]$Min, [int]$Max)
    $n = 0
    if (-not [int]::TryParse($Value, [ref]$n)) { return $false }
    return ($n -ge $Min -and $n -le $Max)
}

# ---- 시간 --------------------------------------------------------------------
function Now-Ms  { return [DateTimeOffset]::Now.ToUnixTimeMilliseconds() }
function Now-Sec { return [DateTimeOffset]::Now.ToUnixTimeSeconds() }
function Stamp   { return (Get-Date).ToString('yyyyMMdd_HHmmss') }

# ---- 경로 / 파일 -------------------------------------------------------------
# ~, 환경변수(%VAR%), 상대경로를 절대경로로
function Expand-UserPath {
    param([string]$Path)
    if (-not $Path) { return $Path }
    $p = [Environment]::ExpandEnvironmentVariables($Path)
    if ($p -eq '~') { $p = $HOME }
    elseif ($p.StartsWith('~/') -or $p.StartsWith('~\')) { $p = Join-Path $HOME $p.Substring(2) }
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p)
}

function Ensure-Dir {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { [void](New-Item -ItemType Directory -Path $Path -Force) }
}

function Write-Utf8   { param([string]$Path, [string]$Text) [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom) }
function Append-Utf8  { param([string]$Path, [string]$Text) [IO.File]::AppendAllText($Path, $Text, $script:Utf8NoBom) }
function Read-Utf8    { param([string]$Path) if (Test-Path -LiteralPath $Path) { return [IO.File]::ReadAllText($Path, $script:Utf8NoBom) } else { return '' } }
function Read-Lines   { param([string]$Path) if (Test-Path -LiteralPath $Path) { return [IO.File]::ReadAllLines($Path, $script:Utf8NoBom) } else { return @() } }

# 본인만 읽을 수 있게 (Linux/macOS 의 pwsh 에서만 의미 있음. Windows 의 %TEMP%, %APPDATA% 는 기본적으로 본인 전용)
function Protect-File {
    param([string]$Path)
    if (-not $script:IsWin) { try { & chmod 600 $Path 2>$null } catch { } }
}

# 세션 임시 디렉터리 (종료 시 삭제)
function New-SessionTmp {
    $d = Join-Path ([IO.Path]::GetTempPath()) ('dbctl.' + [Guid]::NewGuid().ToString('N').Substring(0, 10))
    [void](New-Item -ItemType Directory -Path $d -Force)
    if (-not $script:IsWin) { try { & chmod 700 $d 2>$null } catch { } }
    $script:SessionTmp = $d
}

function New-TmpFile {
    param([string]$Prefix = 'tmp', [string]$Ext = '')
    $f = Join-Path $script:SessionTmp ($Prefix + '.' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + $Ext)
    [IO.File]::WriteAllText($f, '', $script:Utf8NoBom)
    Protect-File $f
    return $f
}

function Remove-Quiet {
    param([string[]]$Paths)
    foreach ($p in $Paths) { if ($p -and (Test-Path -LiteralPath $p)) { Remove-Item -LiteralPath $p -Force -Recurse -ErrorAction SilentlyContinue } }
}

# 공백이 들어간 경로를 8.3 짧은 경로로 (sqlplus 의 @파일 인자는 공백 경로를 제대로 처리하지 못함)
function Get-ShortPath {
    param([string]$Path)
    if (-not $script:IsWin -or $Path -notmatch ' ') { return $Path }
    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        return $fso.GetFile($Path).ShortPath
    } catch { return $Path }
}

# 실행 파일 찾기 (PATH)
function Find-Exe {
    param([string[]]$Names)
    foreach ($n in $Names) {
        $c = Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { return $c.Path }
    }
    return $null
}

# 결과 파일 보기 (less 가 있으면 less, 없으면 페이지 단위 출력)
function View-File {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { Msg-Warn "파일이 없습니다: $Path"; return }
    $less = Find-Exe @('less')
    if ($less) { & $less -SRXF $Path; return }
    $lines = Read-Lines $Path
    try { $lines | Out-Host -Paging } catch { $lines | Out-Host }
}

# gzip 압축 (.NET 내장, 외부 도구 불필요)
function Compress-Gzip {
    param([string]$Src, [string]$Dst)
    $in = [IO.File]::OpenRead($Src)
    try {
        $out = [IO.File]::Create($Dst)
        try {
            $gz = New-Object IO.Compression.GZipStream($out, [IO.Compression.CompressionMode]::Compress)
            try { $in.CopyTo($gz) } finally { $gz.Dispose() }
        } finally { $out.Dispose() }
    } finally { $in.Dispose() }
}
