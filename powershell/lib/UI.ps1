# =============================================================================
#  lib/UI.ps1 - 공통 화면 (헤더, 커넥션 목록, 폴더/커넥션/대상 선택, fzf)
# =============================================================================

$script:UiShowFolder = $false   # 커넥션 목록에 folder/name 으로 표시
$script:UiExtra = @{}           # [인덱스] = 목록 끝에 덧붙일 문구

function Print-Header {
    param([string]$Title)
    Clear-Screen
    Write-C '============================================================' 'Cyan'
    Write-C ("  dbctl v{0}  {1}" -f $script:VERSION, $Title) 'White'
    Write-C '============================================================' 'Cyan'
}

function Menu-Item {
    param([string]$No, [string]$Text)
    Write-C ('  ' + (PadL $No 3) + ') ') 'White' -NoNewline
    Write-Host $Text
}

function Load-ConfOrWarn {
    param([string]$Title)
    [void](Load-Conf)
    if ($script:Conns.Count -eq 0) {
        Print-Header $Title
        Show-ConfWarnings
        Msg-Err "등록된 DB 커넥션이 없습니다. conf 파일을 확인하세요: $($script:CONF_FILE)"
        Pause-Key
        return $false
    }
    return $true
}

function Get-EnvTag {
    param([int]$i)
    $c = $script:Conns[$i]
    if ($c.Prod) { return '[PROD]' }
    if ($c.Env)  { return '[' + $c.Env.ToUpper() + ']' }
    return ''
}

function Get-ConnLabel {
    param([int]$i)
    $c = $script:Conns[$i]
    if ($script:UiShowFolder) { return "$($c.Folder)/$($c.Name)" }
    return $c.Name
}

# 번호가 매겨진 커넥션 목록
function Show-ConnList {
    param([int[]]$Idx)
    $wl = 4; $we = 6; $wt = 0
    foreach ($i in $Idx) {
        $l = Get-ConnLabel $i; $t = Get-EnvTag $i
        if ($l.Length -gt $wl) { $wl = $l.Length }
        if ($script:Conns[$i].Engine.Length -gt $we) { $we = $script:Conns[$i].Engine.Length }
        if ($t.Length -gt $wt) { $wt = $t.Length }
    }
    $n = 0
    foreach ($i in $Idx) {
        $n++
        $c = $script:Conns[$i]
        Write-C ('  ' + (PadL $n 3) + ') ') 'White' -NoNewline
        if ($wt) {
            $color = if ($c.Prod) { 'Red' } else { 'Cyan' }
            Write-C ((Pad (Get-EnvTag $i) $wt) + ' ') $color -NoNewline
        }
        Write-Host ((Pad (Get-ConnLabel $i) $wl) + '  ') -NoNewline
        Write-C (Pad "[$($c.Engine)]" ($we + 2)) 'Yellow' -NoNewline
        Write-Host ('  ' + (Conn-Desc $i)) -NoNewline
        if ($script:UiExtra.ContainsKey($i)) { Write-C ('  ' + $script:UiExtra[$i]) 'DarkGray' -NoNewline }
        Write-Host ''
    }
}

# 목록에서 하나 고르기 → 인덱스 (뒤로: -1)
function Select-FromList {
    param([string]$Title, [int[]]$Idx)
    while ($true) {
        Print-Header $Title
        Show-ConnList $Idx
        Write-Host ''
        Menu-Item 0 '뒤로'
        Write-Host ''
        $r = Ask '커넥션 번호 입력: '
        if ($r -match '^(0|b)$') { return -1 }
        if ($r -eq 'q') { throw 'DBCTL_EXIT' }
        if (-not $r) { continue }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $Idx.Count) { return $Idx[$n - 1] }
        Msg-Err "잘못된 입력입니다: $r"; Pause-Key
    }
}

# 목록 메뉴: 번호 선택 → 접속 → 다시 목록
function Show-ConnMenu {
    param([string]$Title, [int[]]$Idx)
    while ($true) {
        $p = Select-FromList $Title $Idx
        if ($p -lt 0) { return }
        Connect-Db $p
        Pause-Key
    }
}

# 폴더 선택 → 폴더명 (뒤로: $null)
function Select-Folder {
    param([string]$Title)
    while ($true) {
        Print-Header $Title
        for ($k = 0; $k -lt $script:Folders.Count; $k++) {
            $f = $script:Folders[$k]
            $list = @(Folder-Conns $f)
            $prod = @($list | Where-Object { $script:Conns[$_].Prod }).Count -gt 0
            Write-C ('  ' + (PadL ($k + 1) 3) + ') ') 'White' -NoNewline
            Write-Host "$f  " -NoNewline
            Write-C "($($list.Count))" 'DarkGray' -NoNewline
            if ($prod) { Write-C '  [PROD]' 'Red' -NoNewline }
            Write-Host ''
        }
        Write-Host ''
        Menu-Item 0 '뒤로'
        Write-Host ''
        $r = Ask '폴더 번호 입력: '
        if ($r -match '^(0|b)$') { return $null }
        if ($r -eq 'q') { throw 'DBCTL_EXIT' }
        if (-not $r) { continue }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $script:Folders.Count) { return $script:Folders[$n - 1] }
        Msg-Err "잘못된 입력입니다: $r"; Pause-Key
    }
}

# ---- fzf ---------------------------------------------------------------------
function Test-FzfEnabled {
    if ($script:SET.USE_FZF -eq 'off') { return $false }
    if (-not (Find-Exe @('fzf'))) { return $false }
    try { return -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected } catch { return $true }
}

# fzf 로 커넥션 선택 → 인덱스 (취소: -1)
function Select-Fzf {
    param([string]$Query, [int[]]$Idx)
    $fzf = Find-Exe @('fzf')
    $wl = 4; $we = 6
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        $l = "$($c.Folder)/$($c.Name)"
        if ($l.Length -gt $wl) { $wl = $l.Length }
        if ($c.Engine.Length -gt $we) { $we = $c.Engine.Length }
    }
    $lines = foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        "{0}`t{1} {2}  {3}  {4}" -f $i, (Pad (Get-EnvTag $i) 6), (Pad "$($c.Folder)/$($c.Name)" $wl), (Pad $c.Engine $we), (Conn-Desc $i)
    }
    $opts = @("--delimiter=`t", '--with-nth=2..', '--height=60%', '--reverse', '--prompt=DB> ', '--header=Enter: 선택 / Esc: 취소')
    if ($Query) { $opts += @("--query=$Query", '--select-1') }
    $oldOut = $OutputEncoding; $oldCon = [Console]::OutputEncoding
    try {
        $global:OutputEncoding = $script:Utf8NoBom
        [Console]::OutputEncoding = $script:Utf8NoBom
        $sel = $lines | & $fzf @opts
    } finally {
        $global:OutputEncoding = $oldOut
        try { [Console]::OutputEncoding = $oldCon } catch { }
    }
    if (-not $sel) { return -1 }
    return [int](([string]$sel).Split("`t")[0])
}

# 커넥션 하나 고르기 (fzf 또는 폴더 → 커넥션) → 인덱스 (취소: -1)
function Select-OneConn {
    param([string]$Title)
    if (Test-FzfEnabled) { return (Select-Fzf '' @(All-Idx)) }
    while ($true) {
        $f = Select-Folder "$Title > 폴더 선택"
        if ($null -eq $f) { return -1 }
        $script:UiShowFolder = $false
        $p = Select-FromList "$Title > $f" @(Folder-Conns $f)
        if ($p -ge 0) { return $p }
    }
}

# 작업 대상 고르기 → $script:TargetIdx, $script:TargetLabel (취소: $false)
function Select-Targets {
    param([string]$Title)
    while ($true) {
        Print-Header "$Title > 대상 선택"
        Menu-Item 1 '커넥션 하나'
        Menu-Item 2 '폴더 단위'
        Menu-Item 3 '검색어로 선택'
        Menu-Item 4 "전체 ($($script:Conns.Count)개)"
        Write-Host ''
        Menu-Item 0 '뒤로'
        Write-Host ''
        $r = Ask '메뉴 번호 입력: '
        switch ($r) {
            '1' {
                $p = Select-OneConn $Title
                if ($p -ge 0) {
                    $c = $script:Conns[$p]
                    $script:TargetIdx = @($p); $script:TargetLabel = "$($c.Folder)/$($c.Name)"
                    return $true
                }
            }
            '2' {
                $f = Select-Folder "$Title > 폴더 선택"
                if ($null -ne $f) {
                    $script:TargetIdx = @(Folder-Conns $f); $script:TargetLabel = "폴더 $f ($($script:TargetIdx.Count)개)"
                    return $true
                }
            }
            '3' {
                $kw = Ask '검색어 (공백 구분 = AND, 취소는 엔터): '
                if ($kw) {
                    $found = @(Search-Conns $kw)
                    if (-not $found.Count) { Msg-Warn "'$kw' 와 일치하는 커넥션이 없습니다."; Pause-Key }
                    else {
                        Write-Host ''
                        $script:UiShowFolder = $true; Show-ConnList $found; $script:UiShowFolder = $false
                        Write-Host ''
                        if (Confirm-YN "위 $($found.Count)개를 대상으로 할까요?") {
                            $script:TargetIdx = $found; $script:TargetLabel = "검색 '$kw' ($($found.Count)개)"
                            return $true
                        }
                    }
                }
            }
            '4' { $script:TargetIdx = @(All-Idx); $script:TargetLabel = "전체 ($($script:Conns.Count)개)"; return $true }
            '0' { return $false }
            'b' { return $false }
            'q' { throw 'DBCTL_EXIT' }
            ''  { }
            default { Msg-Err "잘못된 입력입니다: $r"; Pause-Key }
        }
    }
}

function Show-Targets {
    param([int[]]$Idx)
    $save = $script:UiShowFolder
    $script:UiShowFolder = $true
    Write-C "  대상: $($script:TargetLabel)" 'White'
    Show-ConnList $Idx
    $script:UiShowFolder = $save
}

# fzf 실행 (한글이 깨지지 않도록 입출력 인코딩을 잠시 UTF-8 로) → 선택한 줄, 취소 시 $null
function Invoke-FzfLines {
    param([object[]]$Lines, [string[]]$Opts)
    $fzf = Find-Exe @('fzf')
    $oldOut = $global:OutputEncoding; $oldCon = [Console]::OutputEncoding
    try {
        $global:OutputEncoding = $script:Utf8NoBom
        [Console]::OutputEncoding = $script:Utf8NoBom
        $sel = $Lines | & $fzf @Opts
    } finally {
        $global:OutputEncoding = $oldOut
        try { [Console]::OutputEncoding = $oldCon } catch { }
    }
    if ($sel) { return [string]($sel | Select-Object -First 1) }
    return $null
}

# 폴더 아래 .sql 파일 (숨김 폴더 제외, 최대 5000개)
function Get-SqlFiles {
    param([string]$Dir)
    $root = $Dir.TrimEnd('\', '/')
    $files = Get-ChildItem -LiteralPath $Dir -Recurse -File -Filter '*.sql' -ErrorAction SilentlyContinue | Where-Object {
        $rel = $_.FullName.Substring($root.Length).TrimStart('\', '/')
        -not (($rel -split '[\\/]' | Select-Object -SkipLast 1) | Where-Object { $_.StartsWith('.') })
    }
    return @($files | Sort-Object FullName | Select-Object -First 5000 | ForEach-Object { $_.FullName })
}

# .sql 파일 고르기 → 전체 경로 (취소 시 $null)
#   fzf 가 있으면 SQL 폴더(Settings 26, 비우면 현재 폴더) 아래 .sql 을 검색 + 미리보기로 선택
#   fzf 가 없거나 Esc → 경로 직접 입력 (상대 경로는 SQL 폴더 기준으로도 찾음)
function Select-SqlFile {
    $dir = if ($script:SET.SQL_DIR) { Expand-UserPath $script:SET.SQL_DIR } else { (Get-Location).ProviderPath }
    if ((Test-FzfEnabled) -and (Test-Path -LiteralPath $dir -PathType Container)) {
        $files = @(Get-SqlFiles $dir)
        if ($files.Count) {
            $root = $dir.TrimEnd('\', '/')
            $lines = foreach ($f in $files) { "{0}`t{1}" -f $f, $f.Substring($root.Length).TrimStart('\', '/') }
            # 미리보기: Windows 의 fzf 는 cmd 로 실행하므로 type, 그 외는 head
            $prev = if ($script:IsWin) { 'type {1}' } else { 'head -n 200 {1}' }
            $opts = @("--delimiter=`t", '--with-nth=2', '--height=80%', '--reverse', '--prompt=SQL> ',
                      "--header=$dir ($($files.Count)개)  Enter: 선택 / Esc: 경로 직접 입력",
                      "--preview=$prev", '--preview-window=right:60%:wrap')
            $sel = Invoke-FzfLines $lines $opts
            if ($sel) { return $sel.Split("`t")[0] }
        } else {
            Msg-Info "$dir 아래에 .sql 파일이 없습니다. (99) Settings → 26) 에서 SQL 파일 폴더 지정)"
        }
    }
    $p = Ask 'SQL 파일 경로 (취소는 엔터): '
    if (-not $p) { return $null }
    $full = Expand-UserPath $p
    if (-not (Test-Path -LiteralPath $full) -and -not [IO.Path]::IsPathRooted($p) -and -not $p.StartsWith('~')) {
        $alt = Join-Path $dir $p
        if (Test-Path -LiteralPath $alt -PathType Leaf) { $full = $alt }
    }
    return $full
}

# 전체 커넥션을 폴더별로 (비밀번호는 가림)
function Show-AllConns {
    foreach ($f in $script:Folders) {
        Write-C "  [$f]" 'White'
        for ($i = 0; $i -lt $script:Conns.Count; $i++) {
            $c = $script:Conns[$i]
            if ($c.Folder -cne $f) { continue }
            $pw = if ($c.Pass) { '****' } else { '(접속 시 입력)' }
            Write-Host ('    - {0} {1} {2}{3}  pw:{4}' -f (Pad $c.Name 22), (Pad (Get-EnvTag $i) 7), (Pad $c.Engine 11), (Conn-Desc $i), $pw)
        }
    }
}
