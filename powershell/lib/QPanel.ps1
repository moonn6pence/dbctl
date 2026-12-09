# =============================================================================
#  lib/QPanel.ps1 - 쿼리 패널 (DB Connect 시 Windows Terminal 화면 분할)
#    왼쪽 = DB 클라이언트, 오른쪽 = 엔진별 자주 쓰는 쿼리 목록
#    쿼리 파일: 공용 <저장소>\queries\<mysql|pg|ora>\  +  개인 %APPDATA%\dbctl\queries\<...>\
#    자리표시자 {{이름}} {{이름:str|list|num|raw}} {{이름=기본값}} 는 패널에서 값을 받아 치환
#    보내기: copy(클립보드) / insert(왼쪽 창에 붙여넣기) / execute(붙여넣기 + Enter, 운영 DB 는 insert)
# =============================================================================

# 공용 쿼리: dbctl.ps1 과 같은 폴더의 queries, 없으면 저장소 최상위 queries ($PSScriptRoot 는 여기선 lib 폴더라 BaseDir 사용)
$script:QueryDir = Join-Path $script:BaseDir 'queries'
if (-not (Test-Path -LiteralPath $script:QueryDir)) { $script:QueryDir = Join-Path (Split-Path -Parent $script:BaseDir) 'queries' }
$script:QpParamFile = Join-Path $script:StateDir 'query_params'
$script:QpRe = '\{\{([A-Za-z_][A-Za-z0-9_]*)(:(str|list|num|raw))?(=([^}]*))?\}\}'

function Get-QpDirName {
    param([string]$Fam)
    switch ($Fam) { 'mysql' { return 'mysql' } 'pg' { return 'pg' } 'ora' { return 'ora' } }
    return $Fam
}

# ---- 패널 사용 가능 여부 -------------------------------------------------------
function Test-QPanelUsable {
    $mode = $script:SET.QUERY_PANEL
    if ($mode -eq 'off') { return $false }
    try { if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false } } catch { }
    $why = ''
    if (-not $script:IsWin) { $why = 'Windows 가 아님' }
    elseif (-not $env:WT_SESSION) { $why = 'Windows Terminal 안에서 실행 중이 아님' }
    elseif (-not (Find-Exe @('wt'))) { $why = 'wt.exe 를 찾을 수 없음' }
    if ($why) {
        if ($mode -eq 'on') { Msg-Warn "쿼리 패널 없이 접속합니다 ($why). 99) Settings → 27) 에서 끌 수 있습니다." }
        return $false
    }
    if ($mode -eq 'auto') {
        $w = 0
        try { $w = [Console]::WindowWidth } catch { }
        if ($w -lt 120) { return $false }
    }
    return $true
}

# ---- 패널 시작 / 종료 (DB Connect 쪽) ----------------------------------------------
# 반환: 제어 정보(hashtable) 또는 $null
function Start-QPanel {
    param([int]$i)
    if (-not (Test-QPanelUsable)) { return $null }
    $c = $script:Conns[$i]
    $ctlDir = Join-Path $script:SessionTmp ('qpanel.' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    try { Ensure-Dir $ctlDir } catch { return $null }
    $alive = Join-Path $ctlDir 'alive'
    Write-Utf8 $alive ''
    $info = [ordered]@{
        Fam = $c.Fam; Engine = $c.Engine; Prod = [bool]$c.Prod
        Label = "$($c.Folder)/$($c.Name)"; ParentPid = $PID
        Alive = $alive; PidFile = (Join-Path $ctlDir 'panel.pid')
    }
    $json = Join-Path $ctlDir 'panel.json'
    Write-Utf8 $json ($info | ConvertTo-Json -Compress)

    $hostExe = (Get-Process -Id $PID).Path
    $dbctlPs = Join-Path $script:BaseDir 'dbctl.ps1'
    $size = [Math]::Round([int]$script:SET.QUERY_PANEL_WIDTH / 100.0, 2).ToString([Globalization.CultureInfo]::InvariantCulture)
    # wt 는 ';' 를 하위 명령 구분자로 씀: 분할 후 초점을 다시 왼쪽(클라이언트)으로
    $wtArgs = ('-w 0 split-pane -V -s {0} "{1}" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "{2}" -QPanel "{3}" ; move-focus left' -f $size, $hostExe, $dbctlPs, $json)
    try {
        Start-Process -FilePath (Find-Exe @('wt')) -ArgumentList $wtArgs -WindowStyle Hidden -ErrorAction Stop | Out-Null
    } catch {
        Msg-Warn "쿼리 패널을 열지 못했습니다: $($_.Exception.Message)"
        Remove-Quiet @($ctlDir)
        return $null
    }
    return @{ Dir = $ctlDir; Alive = $alive; PidFile = $info.PidFile }
}

function Stop-QPanel {
    param($Ctl)
    if (-not $Ctl) { return }
    Remove-Quiet @($Ctl.Alive)            # 패널은 이 파일이 없어지면 스스로 종료 (exit 0 → 창 닫힘)
    # 패널이 fzf/에디터를 띄워 놓고 기다리는 중이면 그 자식 프로세스만 정리
    $ppid = 0
    try { $ppid = [int](Read-Utf8 $Ctl.PidFile).Trim() } catch { }
    if ($ppid -gt 0) {
        try {
            Get-CimInstance Win32_Process -Filter "ParentProcessId=$ppid" -ErrorAction Stop |
                Where-Object { $_.Name -match '^(fzf|notepad|less)(\.exe)?$' } |
                ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        } catch { }
    }
    Start-Sleep -Milliseconds 300
    Remove-Quiet @($Ctl.Dir)
}

# ---- 패널 쪽 -------------------------------------------------------------------
$script:QpCtl = $null

function Test-QpAlive {
    if (-not $script:QpCtl) { return $true }
    if (-not (Test-Path -LiteralPath $script:QpCtl.Alive)) { return $false }
    if (-not (Get-Process -Id $script:QpCtl.ParentPid -ErrorAction SilentlyContinue)) { return $false }
    return $true
}

# 동아시아 문자(한글 등)는 화면에서 2칸
function Get-QpCharWidth {
    param([char]$ch)
    $n = [int]$ch
    if (($n -ge 0x1100 -and $n -le 0x115F) -or ($n -ge 0x2E80 -and $n -le 0xA4CF) -or ($n -ge 0xAC00 -and $n -le 0xD7A3) -or
        ($n -ge 0xF900 -and $n -le 0xFAFF) -or ($n -ge 0xFE30 -and $n -le 0xFE4F) -or ($n -ge 0xFF00 -and $n -le 0xFF60) -or
        ($n -ge 0xFFE0 -and $n -le 0xFFE6)) { return 2 }
    return 1
}

# 키 입력을 기다리면서 DB Connect 가 끝났는지 확인 (끝났으면 'QPANEL_STOP' 예외)
function Read-QpKey {
    while (-not [Console]::KeyAvailable) {
        Start-Sleep -Milliseconds 150
        if (-not (Test-QpAlive)) { throw 'QPANEL_STOP' }
    }
    return [Console]::ReadKey($true)
}

# 한 줄 입력. Esc / Ctrl+C = 취소($null)
function Read-QpLine {
    param([string]$Prompt)
    Write-Host $Prompt -NoNewline
    $sb = New-Object System.Text.StringBuilder
    while ($true) {
        $k = Read-QpKey
        $ctrl = ($k.Modifiers -band [ConsoleModifiers]::Control) -ne 0
        if ($k.Key -eq 'Enter') { Write-Host ''; return $sb.ToString() }
        if ($k.Key -eq 'Escape' -or ($ctrl -and $k.Key -eq 'C')) { Write-Host ' (취소)'; return $null }
        if ($k.Key -eq 'Backspace') {
            if ($sb.Length -gt 0) {
                $w = Get-QpCharWidth $sb[$sb.Length - 1]
                [void]$sb.Remove($sb.Length - 1, 1)
                Write-Host (("`b" * $w) + (' ' * $w) + ("`b" * $w)) -NoNewline
            }
            continue
        }
        if ($ctrl -and $k.Key -eq 'U') {
            $w = 0; foreach ($ch in $sb.ToString().ToCharArray()) { $w += Get-QpCharWidth $ch }
            Write-Host (("`b" * $w) + (' ' * $w) + ("`b" * $w)) -NoNewline
            [void]$sb.Clear(); continue
        }
        $ch = $k.KeyChar
        if ([int]$ch -ge 32) { [void]$sb.Append($ch); Write-Host $ch -NoNewline }
    }
}

# ---- 쿼리 목록 -------------------------------------------------------------------
function Get-QpTitle {
    param([string]$Path)
    foreach ($l in (Read-Lines $Path)) {
        if ($l -match '^--\s*title:\s*(.+)$') { return $Matches[1].Trim() }
    }
    return [IO.Path]::GetFileNameWithoutExtension($Path)
}

# 개인 → 공용 순. 같은 파일 이름이면 개인 것만. '-- engine: mariadb,mysql' 로 엔진 제한 가능
function Get-QpQueries {
    param([string]$Fam, [string]$Engine)
    $dn = Get-QpDirName $Fam
    $key = switch -regex ($Engine) { '^maria' { 'mariadb' } '^mysql' { 'mysql' } '^postgres|^pg' { 'pg' } '^ora' { 'oracle' } default { $Engine } }
    $seen = @{}
    $list = New-Object System.Collections.ArrayList
    foreach ($src in @(@{ Dir = (Join-Path (Join-Path $script:AppDir 'queries') $dn); Tag = '개인' },
                       @{ Dir = (Join-Path $script:QueryDir $dn); Tag = '공용' })) {
        if (-not (Test-Path -LiteralPath $src.Dir)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $src.Dir -Filter '*.sql' -File | Sort-Object Name)) {
            if ($seen.ContainsKey($f.Name)) { continue }
            $seen[$f.Name] = 1
            $eng = ''
            foreach ($l in (Read-Lines $f.FullName)) { if ($l -match '^--\s*engine:\s*(.+)$') { $eng = $Matches[1]; break } }
            if ($eng -and (($eng -split '[,\s]+') -notcontains $key)) { continue }
            [void]$list.Add([pscustomobject]@{ Path = $f.FullName; Name = $f.Name; Title = (Get-QpTitle $f.FullName); Src = $src.Tag })
        }
    }
    return @($list | Sort-Object Name)
}

function Get-QpBody {
    param([string]$Path)
    $lines = Read-Lines $Path | Where-Object { $_ -notmatch '^--\s*(title|param|engine|vertical):' }
    return ($lines -join "`n")
}

# ---- 마지막 입력값 ---------------------------------------------------------------
function Get-QpLast {
    param([string]$Key)
    $v = ''
    foreach ($l in (Read-Lines $script:QpParamFile)) {
        $p = $l.Split("`t", 2)
        if ($p.Count -eq 2 -and $p[0] -eq $Key) { $v = $p[1] }
    }
    return $v
}

function Set-QpLast {
    param([string]$Key, [string]$Value)
    try {
        Ensure-Dir $script:StateDir
        $keep = @(Read-Lines $script:QpParamFile | Where-Object { $_ -and $_.Split("`t", 2)[0] -ne $Key })
        $keep += ($Key + "`t" + ($Value -replace "[`r`n]+", ' '))
        Write-Utf8 $script:QpParamFile (($keep -join "`n") + "`n")
        Protect-File $script:QpParamFile
    } catch { }
}

# ---- 값 형식 ------------------------------------------------------------------
function Format-QpQuote { param([string]$v) return "'" + ($v -replace "'", "''") + "'" }

# 반환: 치환할 문자열, 잘못된 값이면 $null
function Format-QpValue {
    param([string]$Type, [string]$Val)
    switch ($Type) {
        'str' { return (Format-QpQuote $Val) }
        'num' { if ($Val -match '^-?[0-9]+(\.[0-9]+)?$') { return $Val } else { return $null } }
        'list' {
            $items = @($Val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
            if ($items.Count -eq 0) { return $null }
            return (($items | ForEach-Object { Format-QpQuote $_ }) -join ', ')
        }
        default { return $Val }
    }
}

# 자리표시자 입력 → 치환된 SQL (취소: $null)
function Invoke-QpFill {
    param([string]$Path, [string]$Fam)
    $text = Get-QpBody $Path
    $descs = @{}
    foreach ($l in (Read-Lines $Path)) {
        if ($l -match '^--\s*param:\s*([A-Za-z_][A-Za-z0-9_]*)\s*(.*)$') { $descs[$Matches[1]] = $Matches[2].Trim() }
    }
    $params = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($m in [regex]::Matches($text, $script:QpRe)) {
        $n = $m.Groups[1].Value
        if ($seen.ContainsKey($n)) { continue }
        $seen[$n] = 1
        $t = if ($m.Groups[3].Success) { $m.Groups[3].Value } else { 'raw' }
        [void]$params.Add(@{ Name = $n; Type = $t; Def = $m.Groups[5].Value })
    }
    $values = @{}
    if ($params.Count) {
        Write-C '  값 입력 (엔터: [기본값] 사용, 취소: Esc)' 'DarkGray'
        foreach ($p in $params) {
            $key = "$($Fam):$($p.Name)"
            $def = $p.Def
            $last = Get-QpLast $key
            if ($last) { $def = $last }
            $hint = if ($descs.ContainsKey($p.Name)) { $descs[$p.Name] } else { '' }
            if ($p.Type -eq 'list' -and $hint -notmatch '쉼표') { $hint = (@($hint, '쉼표로 여러 개') | Where-Object { $_ }) -join ' · ' }
            if ($hint) { Write-C "  # $hint" 'DarkGray' }
            $prompt = "  $($p.Name)" + $(if ($def) { " [$def]" } else { '' }) + ': '
            while ($true) {
                $v = Read-QpLine $prompt
                if ($null -eq $v) { return $null }
                $v = $v.Trim()
                if (-not $v) { $v = $def }
                if (-not $v) { Msg-Warn '값이 필요합니다.'; continue }
                $f = Format-QpValue $p.Type $v
                if ($null -eq $f) { if ($p.Type -eq 'num') { Msg-Warn '숫자를 입력하세요.' } else { Msg-Warn '값이 필요합니다.' }; continue }
                break
            }
            $values[$p.Name] = $f
            Set-QpLast $key $v
        }
    }
    # 치환 (같은 이름이 여러 번 나와도 모두)
    $sb = New-Object System.Text.StringBuilder
    $pos = 0
    foreach ($m in [regex]::Matches($text, $script:QpRe)) {
        [void]$sb.Append($text.Substring($pos, $m.Index - $pos))
        [void]$sb.Append([string]$values[$m.Groups[1].Value])
        $pos = $m.Index + $m.Length
    }
    [void]$sb.Append($text.Substring($pos))
    return $sb.ToString().Trim("`r", "`n", ' ')
}

# 주석 제거(따옴표 밖) + 한 줄로 (왼쪽 클라이언트 입력 줄에 붙여넣기 위함)
function ConvertTo-QpOneLine {
    param([string]$Fam, [string]$Sql)
    $out = New-Object System.Text.StringBuilder
    foreach ($line in ($Sql -split "`r?`n")) {
        if ($Fam -eq 'mysql' -and $line -match '^\s*#') { continue }
        $cut = New-Object System.Text.StringBuilder
        $inq = $false
        for ($k = 0; $k -lt $line.Length; $k++) {
            $ch = $line[$k]
            if ($inq) {
                if ($ch -eq "'") { $inq = $false }
            } else {
                if ($ch -eq "'") { $inq = $true }
                if ($ch -eq '-' -and $k + 1 -lt $line.Length -and $line[$k + 1] -eq '-') { break }
                if ($ch -eq "`t") { $ch = ' ' }
                if ($ch -eq ' ' -and $cut.Length -gt 0 -and $cut[$cut.Length - 1] -eq ' ') { continue }
            }
            [void]$cut.Append($ch)
        }
        $s = $cut.ToString().Trim()
        if ($s) { [void]$out.Append($s).Append(' ') }
    }
    return $out.ToString().Trim()
}

# ---- 보내기 -------------------------------------------------------------------
function Set-QpClipboard {
    param([string]$Text)
    try { Set-Clipboard -Value $Text -ErrorAction Stop; return $true } catch { }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        [System.Windows.Forms.Clipboard]::SetText($Text); return $true
    } catch { }
    return $false
}

# 왼쪽 창으로 초점을 옮기고 Ctrl+V (+ Enter)
function Send-QpToLeft {
    param([bool]$Enter)
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        Start-Process -FilePath (Find-Exe @('wt')) -ArgumentList '-w 0 move-focus left' -WindowStyle Hidden -ErrorAction Stop | Out-Null
        Start-Sleep -Milliseconds 350
        [System.Windows.Forms.SendKeys]::SendWait('^v')
        if ($Enter) { Start-Sleep -Milliseconds 150; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') }
        return $true
    } catch { return $false }
}

function Get-QpModeLabel {
    param([string]$Mode)
    switch ($Mode) {
        'execute' { return '왼쪽에 붙여넣고 실행' }
        'copy'    { return '클립보드에 복사' }
        default   { return '왼쪽에 붙여넣기만 (Enter 는 직접)' }
    }
}

function Invoke-QpUse {
    param($Q, [string]$Fam, [bool]$Prod, [string]$Mode)
    Clear-Screen
    Write-C "[ $($Q.Title) ]" 'White'
    Write-Host ''
    $sql = Invoke-QpFill $Q.Path $Fam
    if ($null -eq $sql) { return }
    while ($true) {
        Write-Host ''
        Write-C '------------------------------------------------------------' 'DarkGray'
        Write-Host $sql
        Write-C '------------------------------------------------------------' 'DarkGray'
        Write-Host '  ' -NoNewline; Write-C 'Enter' 'White' -NoNewline; Write-Host ": $(Get-QpModeLabel $Mode)   " -NoNewline
        Write-C 'i' 'White' -NoNewline; Write-Host ': 붙여넣기   ' -NoNewline
        Write-C 'x' 'White' -NoNewline; Write-Host ': 실행   ' -NoNewline
        Write-C 'c' 'White' -NoNewline; Write-Host ': 복사   ' -NoNewline
        Write-C 'q' 'White' -NoNewline; Write-Host ': 취소'
        $k = Read-QpKey
        $a = if ($k.Key -eq 'Enter') { switch ($Mode) { 'execute' { 'x' } 'copy' { 'c' } default { 'i' } } }
             elseif ($k.Key -eq 'Escape') { 'q' } else { ([string]$k.KeyChar).ToLower() }
        switch ($a) {
            { $_ -in @('i', 'x') } {
                $one = ConvertTo-QpOneLine $Fam $sql
                if ($Fam -eq 'ora' -and $one.Length -gt 2400) {
                    Msg-Warn 'sqlplus 는 한 줄 2499자까지만 받아서 여러 줄로 복사합니다. 왼쪽에 붙여넣으세요.'
                    if (Set-QpClipboard $sql) { Msg-Ok '복사했습니다.' } else { Msg-Err '클립보드 복사 실패' }
                    Start-Sleep -Milliseconds 1500; return
                }
                $enter = ($a -eq 'x')
                if ($enter -and $Prod) {
                    Msg-Warn '운영 DB 라서 실행하지 않고 붙여넣기만 합니다. 왼쪽에서 확인 후 Enter 를 누르세요.'
                    $enter = $false; Start-Sleep -Milliseconds 1500
                }
                if (-not (Set-QpClipboard $one)) { Msg-Err '클립보드 복사 실패'; Start-Sleep -Seconds 2; return }
                if (-not (Send-QpToLeft $enter)) {
                    Msg-Warn '붙여넣기를 자동으로 하지 못했습니다. 왼쪽 창을 클릭하고 Ctrl+V (또는 마우스 오른쪽 클릭) 하세요.'
                    Start-Sleep -Seconds 2
                }
                return
            }
            'c' {
                if (Set-QpClipboard $sql) { Msg-Ok '클립보드에 복사했습니다. 왼쪽 창에서 Ctrl+V (또는 마우스 오른쪽 클릭)' }
                else { Msg-Err '클립보드 복사 실패' }
                Start-Sleep -Milliseconds 1500; return
            }
            'q' { return }
        }
    }
}

function Open-QpEditor {
    param([string]$Path)
    $ed = if ($env:VISUAL) { $env:VISUAL } elseif ($env:EDITOR) { $env:EDITOR } else { $null }
    if (-not $ed) { $ed = if ($script:IsWin) { 'notepad.exe' } else { Find-Exe @('vim', 'vi', 'nano') } }
    if ($script:IsWin) { Start-Process -FilePath $ed -ArgumentList ('"' + $Path + '"') -Wait } else { & $ed $Path }
}

# 새 개인 쿼리 (바뀐 게 없으면 삭제)
function New-QpQuery {
    param([string]$Fam)
    $dir = Join-Path (Join-Path $script:AppDir 'queries') (Get-QpDirName $Fam)
    Ensure-Dir $dir
    $f = Join-Path $dir ('my_' + (Stamp) + '.sql')
    $tpl = "-- title: 새 쿼리 제목`n-- param: name 설명 (값을 입력받을 자리표시자 설명, 없으면 이 줄 삭제)`nSELECT 1;`n"
    Write-Utf8 $f $tpl
    Open-QpEditor $f
    if ((Read-Utf8 $f) -eq $tpl) { Remove-Quiet @($f); Msg-Info '바뀐 내용이 없어 저장하지 않았습니다.'; Start-Sleep -Seconds 1 }
}

# 편집: 공용 쿼리는 개인 폴더로 복사한 뒤 편집 (같은 이름이면 개인 것이 우선)
function Edit-QpQuery {
    param($Q, [string]$Fam)
    $p = $Q.Path
    if ($Q.Src -eq '공용') {
        $dir = Join-Path (Join-Path $script:AppDir 'queries') (Get-QpDirName $Fam)
        Ensure-Dir $dir
        $p = Join-Path $dir $Q.Name
        Copy-Item -LiteralPath $Q.Path -Destination $p -Force
        Msg-Info "개인 폴더로 복사해서 편집합니다: $p"
        Start-Sleep -Milliseconds 800
    }
    Open-QpEditor $p
}

function Invoke-QPanelMain {
    param([string]$CtlFile)
    try { $script:QpCtl = (Read-Utf8 $CtlFile) | ConvertFrom-Json } catch { Msg-Err "패널 정보를 읽지 못했습니다: $CtlFile"; Start-Sleep -Seconds 3; return }
    try { Write-Utf8 $script:QpCtl.PidFile ([string]$PID) } catch { }
    try { [Console]::TreatControlCAsInput = $true } catch { }
    $fam = $script:QpCtl.Fam; $prod = [bool]$script:QpCtl.Prod; $label = $script:QpCtl.Label
    $mode = $script:SET.QUERY_SEND
    try { $Host.UI.RawUI.WindowTitle = "자주 쓰는 쿼리 ($fam) - $label" } catch { }
    try {
        while (Test-QpAlive) {
            $qs = @(Get-QpQueries $fam $script:QpCtl.Engine)
            $prodTag = if ($prod) { ' [운영]' } else { '' }
            if ((Test-FzfEnabled) -and $qs.Count) {
                $lines = foreach ($q in $qs) { "{0}`t{1}{2}" -f $q.Path, $q.Title, $(if ($q.Src -eq '개인') { ' [개인]' } else { '' }) }
                $prev = if ($script:IsWin) { 'type {1}' } else { 'cat {1}' }
                $opts = @("--delimiter=`t", '--with-nth=2', '--reverse', '--height=100%', '--prompt=쿼리> ',
                          "--header=$label$prodTag · 보내기: $(Get-QpModeLabel $mode)`nEnter: 선택  Ctrl-N: 새 쿼리  Ctrl-E: 편집  Esc: 새로고침",
                          '--expect=ctrl-n,ctrl-e', "--preview=$prev", '--preview-window=down:55%:wrap')
                $fzf = Find-Exe @('fzf')
                $oldOut = $global:OutputEncoding; $oldCon = [Console]::OutputEncoding
                try {
                    $global:OutputEncoding = $script:Utf8NoBom; [Console]::OutputEncoding = $script:Utf8NoBom
                    $sel = @($lines | & $fzf @opts)
                } finally {
                    $global:OutputEncoding = $oldOut; try { [Console]::OutputEncoding = $oldCon } catch { }
                }
                if (-not (Test-QpAlive)) { break }
                $act = if ($sel.Count) { [string]$sel[0] } else { '' }
                $path = if ($sel.Count -gt 1) { ([string]$sel[1]).Split("`t")[0] } else { '' }
                $q = $qs | Where-Object { $_.Path -eq $path } | Select-Object -First 1
                if ($act -eq 'ctrl-n') { New-QpQuery $fam; continue }
                if ($act -eq 'ctrl-e') { if ($q) { Edit-QpQuery $q $fam }; continue }
                if (-not $q) { Start-Sleep -Milliseconds 200; continue }
                Invoke-QpUse $q $fam $prod $mode
                continue
            }

            Clear-Screen
            Write-C ' 자주 쓰는 쿼리' 'Cyan' -NoNewline; Write-C "  $(Get-QpDirName $fam) 공통 · $label" 'DarkGray' -NoNewline
            if ($prod) { Write-C '  [운영]' 'Red' } else { Write-Host '' }
            Write-Host "  보내기: $(Get-QpModeLabel $mode)"
            Write-Host ''
            if ($qs.Count -eq 0) {
                Msg-Info '쿼리가 없습니다. n 을 눌러 추가하세요.'
                Write-C "  공용: $(Join-Path $script:QueryDir (Get-QpDirName $fam))" 'DarkGray'
                Write-C "  개인: $(Join-Path (Join-Path $script:AppDir 'queries') (Get-QpDirName $fam))" 'DarkGray'
            }
            for ($k = 0; $k -lt $qs.Count; $k++) {
                Write-C ("  {0,2}) " -f ($k + 1)) 'White' -NoNewline; Write-Host $qs[$k].Title -NoNewline
                if ($qs[$k].Src -eq '개인') { Write-C ' [개인]' 'DarkGray' } else { Write-Host '' }
            }
            Write-Host ''
            Write-C '  번호: 선택   n: 새 쿼리   e번호: 편집 (예: e2)   엔터: 새로고침' 'DarkGray'
            $r = Read-QpLine '  > '
            if ($null -eq $r) { continue }
            $r = $r.Trim()
            $n = 0
            if ($r -eq 'n') { New-QpQuery $fam }
            elseif ($r -match '^e(\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $qs.Count) { Edit-QpQuery $qs[[int]$Matches[1] - 1] $fam }
            elseif ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $qs.Count) { Invoke-QpUse $qs[$n - 1] $fam $prod $mode }
        }
    } catch {
        if ([string]$_.Exception.Message -ne 'QPANEL_STOP') {
            Msg-Err "쿼리 패널 오류: $($_.Exception.Message)"
            Start-Sleep -Seconds 3
        }
    }
}
