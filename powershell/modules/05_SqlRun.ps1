# =============================================================================
#  modules/05_SqlRun.ps1 - 5) SQL Run : 같은 SQL 을 여러 DB 에 실행, 결과 파일 저장
#   - 조회 전용 SQL : 동시 실행
#   - 변경 가능 SQL : 'yes' 확인 후 한 대씩 순차 실행, 실패하면 이후 대상은 중단
#     (INSERT/UPDATE/DELETE/CREATE/ALTER/DROP/SET ... 단어가 하나라도 있으면 변경으로 간주)
#   - 결과: %LOCALAPPDATA%\dbctl\sqlrun\<시각>\ 에 대상별 파일 + query.sql + summary.csv
# =============================================================================

Register-Menu 5 'SQL Run (SQL 일괄 실행)' 'Mod-SqlRun'

$script:SqlWriteRe = '\b(insert|update|delete|replace|merge|upsert|create|alter|drop|truncate|rename|grant|revoke|load|call|lock|unlock|set|kill|flush|optimize|repair|analyze|vacuum|reindex|cluster|copy|comment|import|purge|reset|shutdown|handler|do|execute|exec|prepare|begin|declare|start|commit|rollback|savepoint|change|stop|install|uninstall|refresh|reassign|security|audit|noaudit|associate|disassociate|flashback)\b'
$script:SqlRun = @{ Dir = ''; File = ''; Fmt = ''; Ext = '' }
$script:SqlRes = @{}     # [인덱스] = @{St; Ms; Lines; Msg}
$script:SqlFails = 0

# 변경 가능 단어 목록 (없으면 빈 문자열)
function Get-SqlWrites {
    param([string]$Path)
    $text = Read-Utf8 $Path
    $m = [regex]::Matches($text, $script:SqlWriteRe, 'IgnoreCase')
    $w = @($m | ForEach-Object { $_.Value.ToLower() } | Sort-Object -Unique)
    return ($w -join ' ')
}

function SqlRun-OutFile {
    param([int]$i)
    $c = $script:Conns[$i]
    $ext = $script:SqlRun.Ext
    if ($ext -eq 'tsv' -and $c.Fam -eq 'ora') { $ext = 'csv' }   # Oracle 은 TSV 대신 CSV
    return (Join-Path $script:SqlRun.Dir ('{0}__{1}.{2}' -f (Safe-Name $c.Folder), (Safe-Name $c.Name), $ext))
}
function SqlRun-ErrFile { param([int]$i) return ([IO.Path]::ChangeExtension((SqlRun-OutFile $i), '.err')) }

function SqlRun-Prepare {
    param([string]$Src, [string]$Fmt)
    try {
        $root = Join-Path $script:StateDir 'sqlrun'
        Ensure-Dir $root
        $d = Join-Path $root ('{0}_{1}' -f (Stamp), [Guid]::NewGuid().ToString('N').Substring(0, 4))
        Ensure-Dir $d
        $script:SqlRun.Dir = $d
        $script:SqlRun.File = Join-Path $d 'query.sql'
        Copy-Item -LiteralPath $Src -Destination $script:SqlRun.File -Force
        if ($Fmt -eq 'tsv') { $script:SqlRun.Fmt = 'tsv'; $script:SqlRun.Ext = 'tsv' } else { $script:SqlRun.Fmt = 'log'; $script:SqlRun.Ext = 'txt' }
        return $true
    } catch { Msg-Err "결과 디렉터리 생성 실패: $($_.Exception.Message)"; return $false }
}

function SqlRun-Spec {
    param([int]$i)
    $spec = New-BatchSpec $i $script:SqlRun.File (SqlRun-OutFile $i) (SqlRun-ErrFile $i) $script:SqlRun.Fmt ([int]$script:SET.SQL_TIMEOUT)
    return $spec
}

function SqlRun-Result {
    param([int]$i, $h)
    $out = SqlRun-OutFile $i; $err = SqlRun-ErrFile $i
    $lines = @(Read-Lines $out).Count
    $ms = if ($h) { $h.Ms } else { 0 }
    $rc = if ($h) { $h.ExitCode } else { 127 }
    if ($rc -eq 0) {
        if (-not (Read-Utf8 $err).Trim()) { Remove-Quiet @($err) }
        return @{ St = 'OK'; Ms = $ms; Lines = $lines; Msg = (Split-Path -Leaf $out) }
    }
    $m = if ($rc -eq 124) { "timeout ($($script:SET.SQL_TIMEOUT)s)" } else { First-Error $err }
    if (-not $m) { $m = "exit code $rc" }
    return @{ St = 'FAIL'; Ms = $ms; Lines = $lines; Msg = $m }
}

# 실행 (Mode: par | seq) → $script:SqlRes, $script:SqlFails
function SqlRun-Execute {
    param([string]$Mode, [int[]]$Idx)
    $script:SqlRes = @{}
    if ($Mode -eq 'par') {
        $specs = @()
        foreach ($i in $Idx) {
            if (-not $script:Conns[$i].Pass) { $script:SqlRes[$i] = @{ St = 'SKIP'; Ms = 0; Lines = '-'; Msg = 'password 미입력' }; continue }
            $s = SqlRun-Spec $i
            if ($s) { $specs += $s } else { $script:SqlRes[$i] = SqlRun-Result $i $null }
        }
        if ($specs.Count) {
            $res = Invoke-NativeParallel $specs ([int]$script:SET.HC_PARALLEL) -Progress:($specs.Count -gt 1)
            foreach ($s in $specs) { $script:SqlRes[$s.Key] = SqlRun-Result $s.Key $res[$s.Key] }
        }
    } else {
        $k = 0; $stop = $false
        foreach ($i in $Idx) {
            $k++
            $c = $script:Conns[$i]
            if ($stop) { $script:SqlRes[$i] = @{ St = 'SKIP'; Ms = 0; Lines = '-'; Msg = '이전 대상 실패로 실행하지 않음' }; continue }
            Write-Host ("  [{0}/{1}] {2}/{3} ... " -f $k, $Idx.Count, $c.Folder, $c.Name) -NoNewline
            if (-not $c.Pass) { $script:SqlRes[$i] = @{ St = 'SKIP'; Ms = 0; Lines = '-'; Msg = 'password 미입력' } }
            else {
                $s = SqlRun-Spec $i
                $h = if ($s) { Invoke-Native $s } else { $null }
                $script:SqlRes[$i] = SqlRun-Result $i $h
            }
            $st = $script:SqlRes[$i].St
            Write-Status $st $st; Write-Host ''
            if ($st -eq 'FAIL') { $stop = $true }
        }
        Write-Host ''
    }
    $script:SqlFails = @($Idx | Where-Object { $script:SqlRes[$_].St -eq 'FAIL' }).Count
}

function SqlRun-Print {
    param([int[]]$Idx)
    $wf = 6; $wn = 4
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]
        if ($c.Folder.Length -gt $wf) { $wf = $c.Folder.Length }
        if ($c.Name.Length -gt $wn) { $wn = $c.Name.Length }
    }
    Write-C ('  {0}  {1}  {2}  {3}  {4}  {5}  {6}' -f (PadL 'No' 3), (Pad 'FOLDER' $wf), (Pad 'NAME' $wn), (Pad 'STATUS' 6), (PadL 'TIME' 9), (PadL 'LINES' 6), 'FILE / MESSAGE') 'White'
    $n = 0
    foreach ($i in $Idx) {
        $n++
        $c = $script:Conns[$i]; $r = $script:SqlRes[$i]
        Write-Host ('  {0}  {1}  {2}  ' -f (PadL $n 3), (Pad $c.Folder $wf), (Pad $c.Name $wn)) -NoNewline
        Write-Status $r.St (Pad $r.St 6)
        Write-Host ('  {0}  {1}  {2}' -f (PadL "$($r.Ms)ms" 9), (PadL $r.Lines 6), (Truncate $r.Msg 80))
    }
}

function SqlRun-SaveSummary {
    param([int[]]$Idx)
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine((Csv-Row @('folder', 'name', 'engine', 'host', 'port', 'status', 'time_ms', 'lines', 'result')))
    foreach ($i in $Idx) {
        $c = $script:Conns[$i]; $r = $script:SqlRes[$i]
        [void]$sb.AppendLine((Csv-Row @($c.Folder, $c.Name, $c.Engine, $c.Host, $c.Port, $r.St, $r.Ms, $r.Lines, $r.Msg)))
    }
    [IO.File]::WriteAllText((Join-Path $script:SqlRun.Dir 'summary.csv'), $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
}

# 여러 줄 SQL 입력 (빈 줄에서 종료)
function Read-SqlInput {
    param([string]$Path)
    Write-Host '  SQL 을 입력하세요. ' -NoNewline; Write-C '빈 줄에서 엔터' 'White' -NoNewline; Write-Host '를 치면 입력이 끝납니다. (여러 문장은 ; 로 구분)'
    $sb = New-Object Text.StringBuilder; $n = 0
    while ($true) {
        Write-Host '  sql> ' -NoNewline
        $l = [Console]::ReadLine()
        if ($null -eq $l -or -not $l.Trim()) { break }
        [void]$sb.AppendLine($l); $n++
    }
    Write-Utf8 $Path $sb.ToString()
    return ($n -gt 0)
}

function Mod-SqlRun {
    if (-not (Load-ConfOrWarn 'SQL Run')) { return }
    while (Select-Targets 'SQL Run') { SqlRun-Flow $script:TargetIdx }
}

function SqlRun-Flow {
    param([int[]]$Idx)
    $src = New-TmpFile 'sql' '.sql'
    Print-Header "SQL Run > $($script:TargetLabel)"
    Show-Targets $Idx
    Write-Host ''
    Menu-Item 1 'SQL 직접 입력'
    Menu-Item 2 'SQL 파일 지정'
    Menu-Item 0 '취소'
    Write-Host ''
    switch (Ask '메뉴 번호 입력: ') {
        '1' { Write-Host ''; if (-not (Read-SqlInput $src)) { Msg-Info '입력이 없어 취소했습니다.'; Pause-Key; return } }
        '2' {
            Write-Host ''
            $full = Select-SqlFile
            if (-not $full) { return }
            if (-not (Test-Path -LiteralPath $full -PathType Leaf) -or (Get-Item -LiteralPath $full).Length -eq 0) {
                Msg-Err "읽을 수 없거나 빈 파일입니다: $full"; Pause-Key; return
            }
            Copy-Item -LiteralPath $full -Destination $src -Force
            Msg-Info "선택한 파일: $full"
        }
        default { return }
    }

    $lines = @(Read-Lines $src)
    Write-Host ''
    Write-C '  [ 실행할 SQL ]' 'White'
    $lines | Select-Object -First 15 | ForEach-Object { Write-Host "    $_" }
    if ($lines.Count -gt 15) { Write-C "    ... (총 $($lines.Count)줄)" 'DarkGray' }
    Write-Host ''
    Menu-Item 1 '표 형식 (.txt) - 실행한 SQL, 영향받은 행 수 포함 [기본]'
    Menu-Item 2 'TSV (.tsv)     - 데이터 추출/엑셀용 (Oracle 은 .csv)'
    $fmt = if ((Ask '결과 형식 (엔터: 1): ') -eq '2') { 'tsv' } else { 'table' }

    Write-Host ''
    $writes = Get-SqlWrites $src
    if ($writes) {
        $mode = 'seq'
        Show-Alert '데이터/구조를 변경할 수 있는 구문이 감지되었습니다'
        Write-Host '    감지된 단어: ' -NoNewline; Write-C $writes 'Yellow'
        Write-Host "    $($Idx.Count)개 대상에 한 대씩 순차 실행하며, 실패하면 이후 대상은 실행하지 않습니다."
        [void](Show-ProdBanner $Idx)
        $prodCnt = @($Idx | Where-Object { $script:Conns[$_].Prod }).Count
        if ($prodCnt -eq 1 -and $Idx.Count -eq 1 -and $script:SET.PROD_CONFIRM -eq 'name') {
            $nm = $script:Conns[$Idx[0]].Name
            if ((Ask "실행하려면 커넥션 이름($nm)을 입력하세요: ") -cne $nm) { Msg-Warn '취소했습니다.'; Pause-Key; return }
        } else {
            if ((Ask "실행하려면 'yes' 를 입력하세요: ") -ne 'yes') { Msg-Warn '취소했습니다.'; Pause-Key; return }
        }
    } else {
        $mode = 'par'
        Write-Host '  조회 전용 SQL 로 판단되어 동시 실행합니다.'
        if ($Idx.Count -gt 1 -and -not (Confirm-YN "$($Idx.Count)개 대상에 실행할까요?")) { Msg-Info '취소했습니다.'; Pause-Key; return }
    }

    Ensure-Passwords $Idx
    if (-not (SqlRun-Prepare $src $fmt)) { Pause-Key; return }
    Write-Host ''
    SqlRun-Execute $mode $Idx
    SqlRun-SaveSummary $Idx
    SqlRun-Print $Idx
    Write-Host ''
    Msg-Info "결과 저장 위치: $($script:SqlRun.Dir)"
    SqlRun-View $Idx
}

function SqlRun-View {
    param([int[]]$Idx)
    if ($Idx.Count -eq 1) {
        $i = $Idx[0]
        Write-Host ''
        if ($script:SqlRes[$i].St -eq 'OK') { if (Confirm-YN '결과를 볼까요?') { View-File (SqlRun-OutFile $i) } }
        else {
            $e = SqlRun-ErrFile $i
            if (Test-Path -LiteralPath $e) { Write-C '  [ 에러 ]' 'White'; Read-Lines $e | ForEach-Object { Write-Host "    $_" } }
            Pause-Key
        }
        return
    }
    while ($true) {
        Write-Host ''
        $r = Ask '결과를 볼 번호 입력 (엔터: 끝내기): '
        if (-not $r) { return }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $Idx.Count) {
            $i = $Idx[$n - 1]
            $e = SqlRun-ErrFile $i; $o = SqlRun-OutFile $i
            if ($script:SqlRes[$i].St -ne 'OK' -and (Test-Path -LiteralPath $e)) { View-File $e }
            elseif (Test-Path -LiteralPath $o) { View-File $o }
            else { Msg-Warn '결과 파일이 없습니다.' }
        } else { Msg-Err "잘못된 입력입니다: $r" }
    }
}
