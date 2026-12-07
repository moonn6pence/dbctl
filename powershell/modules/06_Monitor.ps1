# =============================================================================
#  modules/06_Monitor.ps1 - 6) Monitor : 엔진별 프리셋 쿼리로 현재 상태 스냅샷
#  프리셋: sql\mysql\*.sql, sql\pg\*.sql, sql\ora\*.sql  (bash 버전과 같은 파일)
#    -- title: 메뉴 제목 / -- engine: mariadb|mysql / -- vertical: yes
#  .sql 파일을 추가하면 메뉴에 자동으로 나타남
# =============================================================================

Register-Menu 6 'Monitor (모니터링 스냅샷)' 'Mod-Monitor'

$script:MonTimeout = 60

function Get-MonPresets {
    param([int]$i)
    $c = $script:Conns[$i]
    switch ($c.Fam) {
        'mysql' { $dir = 'mysql'; $key = if ($c.Engine -eq 'mariadb') { 'mariadb' } else { 'mysql' } }
        'ora'   { $dir = 'ora';   $key = 'oracle' }
        default { $dir = 'pg';    $key = 'pg' }
    }
    $path = Join-Path $script:SqlDir $dir
    $list = @()
    if (-not (Test-Path -LiteralPath $path)) { return $list }
    foreach ($f in (Get-ChildItem -LiteralPath $path -Filter '*.sql' -File | Sort-Object Name)) {
        $title = ''; $eng = ''; $vert = $false
        foreach ($l in (Read-Lines $f.FullName | Select-Object -First 10)) {
            if ($l -match '^--\s*title:\s*(.+)$')    { $title = $Matches[1].Trim() }
            if ($l -match '^--\s*engine:\s*(.+)$')   { $eng = $Matches[1].Trim().ToLower() }
            if ($l -match '^--\s*vertical:\s*yes')   { $vert = $true }
        }
        if ($eng -and ((" $eng ") -notlike "* $key *")) { continue }
        if (-not $title) { $title = $f.BaseName }
        $list += [pscustomobject]@{ File = $f.FullName; Title = $title; Vertical = $vert }
    }
    return $list
}

# 프리셋 1개 실행 → 결과를 $Dest 에 추가
function Mon-RunOne {
    param([int]$i, $Preset, [string]$Dest)
    $c = $script:Conns[$i]
    $fmt = if ($Preset.Vertical) { 'vertical' } else { 'table' }
    $t = New-TmpFile 'mon' '.txt'
    $rc = Invoke-DbBatch $i $Preset.File "$t.out" "$t.err" $fmt $script:MonTimeout
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("### $($Preset.Title)")
    [void]$sb.AppendLine(('### {0}/{1}  ({2})  {3}' -f $c.Folder, $c.Name, (Conn-Desc $i), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')))
    [void]$sb.AppendLine('')
    if ($rc -eq 0) {
        $o = Read-Utf8 "$t.out"
        if ($o.Trim()) { [void]$sb.Append($o) } else { [void]$sb.AppendLine('(결과 없음)') }
    } else {
        [void]$sb.AppendLine("[실패] exit code $rc")
        [void]$sb.Append((Read-Utf8 "$t.err"))
    }
    [void]$sb.AppendLine('')
    Append-Utf8 $Dest $sb.ToString()
    Remove-Quiet @($t, "$t.out", "$t.err")
}

function Mod-Monitor {
    if (-not (Load-ConfOrWarn 'Monitor')) { return }
    while ($true) {
        $p = Select-OneConn 'Monitor'
        if ($p -lt 0) { return }
        Mon-Conn $p
    }
}

function Mon-Conn {
    param([int]$i)
    $c = $script:Conns[$i]
    $presets = @(Get-MonPresets $i)
    if (-not $presets.Count) { Msg-Err "사용할 수 있는 프리셋이 없습니다: $($script:SqlDir)"; Pause-Key; return }
    if (-not $c.Pass) {
        Write-Host ''
        if (-not (Ensure-Password $i)) { Msg-Warn '비밀번호가 없어 조회할 수 없습니다.'; Pause-Key; return }
    }
    while ($true) {
        Print-Header "Monitor > $($c.Folder)/$($c.Name)"
        Write-Host ("  {0}  ({1})  " -f (Conn-Desc $i), $c.Engine) -NoNewline
        if ($c.Prod) { Write-C '[PROD]' 'Red' } else { Write-Host '' }
        Write-Host ''
        for ($k = 0; $k -lt $presets.Count; $k++) { Menu-Item ($k + 1) $presets[$k].Title }
        Write-Host ''
        Menu-Item 'a' '전체 실행 후 리포트 파일로 저장'
        Menu-Item 0 '뒤로'
        Write-Host ''
        $r = Ask '번호 입력 (같은 번호를 다시 입력하면 새로 조회): '
        if ($r -match '^(0|b)$') { return }
        if ($r -eq 'q') { throw 'DBCTL_EXIT' }
        if (-not $r) { continue }
        if ($r -eq 'a') {
            $dir = Join-Path $script:StateDir 'monitor'; Ensure-Dir $dir
            $out = Join-Path $dir ('{0}_{1}.txt' -f (Safe-Name $c.Name), (Stamp))
            Write-Utf8 $out ''
            for ($k = 0; $k -lt $presets.Count; $k++) {
                Write-Host ("`r  실행 중... {0}/{1} " -f ($k + 1), $presets.Count) -NoNewline
                Mon-RunOne $i $presets[$k] $out
            }
            Write-Host ''
            Msg-Ok "리포트 저장: $out"
            if (Confirm-YN '지금 볼까요?') { View-File $out }
            continue
        }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $presets.Count) {
            $out = New-TmpFile 'monview' '.txt'
            Mon-RunOne $i $presets[$n - 1] $out
            View-File $out
            Remove-Quiet @($out)
            Pause-Key
        } else { Msg-Err "잘못된 입력입니다: $r"; Pause-Key }
    }
}
