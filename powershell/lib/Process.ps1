# =============================================================================
#  lib/Process.ps1 - 외부 프로그램(DB 클라이언트) 실행기
#   - 표준입력 파일 전달, 표준출력/에러를 파일로 저장 (UTF-8)
#   - 자식 프로세스에만 환경변수 전달 (PGPASSWORD 등이 현재 세션에 남지 않음)
#   - 제한 시간 초과 시 종료 (종료코드 124)
#   - 여러 개 동시 실행 (PowerShell 5.1 에서도 동작하도록 프로세스 단위 병렬)
# =============================================================================

# Windows 명령행 규칙(CommandLineToArgvW)에 맞게 인자 하나를 인용
function Quote-Arg {
    param([string]$a)
    if ($a -eq '') { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('"')
    $bs = 0
    foreach ($ch in $a.ToCharArray()) {
        if ($ch -eq [char]'\') { $bs++; continue }
        if ($ch -eq [char]'"') { [void]$sb.Append(('\' * ($bs * 2 + 1)) + '"'); $bs = 0; continue }
        if ($bs) { [void]$sb.Append('\' * $bs); $bs = 0 }
        [void]$sb.Append($ch)
    }
    [void]$sb.Append('\' * ($bs * 2))
    [void]$sb.Append('"')
    return $sb.ToString()
}

# 실행 명세: @{ Key; File; ArgList; StdinFile; Env(hashtable); OutFile; ErrFile; TimeoutSec; OraPost(bool); Cleanup(string[]) }
function Start-NativeProc {
    param([hashtable]$Spec)
    $h = [pscustomobject]@{ Spec = $Spec; Proc = $null; OutTask = $null; ErrTask = $null
                            Start = (Now-Ms); Ms = 0; ExitCode = $null; TimedOut = $false; Done = $false; Error = '' }
    try {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $Spec.File
        $al = $null
        if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) { $al = $psi.ArgumentList }
        if ($null -ne $al) { foreach ($a in $Spec.ArgList) { $al.Add([string]$a) } }
        else { $psi.Arguments = (@($Spec.ArgList) | ForEach-Object { Quote-Arg ([string]$_) }) -join ' ' }
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $script:Utf8NoBom
        $psi.StandardErrorEncoding = $script:Utf8NoBom
        if ($Spec.Env) { foreach ($k in $Spec.Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Spec.Env[$k] } }
        $p = [Diagnostics.Process]::Start($psi)
        $h.Proc = $p
        $h.OutTask = $p.StandardOutput.ReadToEndAsync()
        $h.ErrTask = $p.StandardError.ReadToEndAsync()
        if ($Spec.StdinFile) {
            try {
                $bytes = [IO.File]::ReadAllBytes($Spec.StdinFile)
                $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
                $p.StandardInput.BaseStream.Flush()
            } catch { }
        }
        try { $p.StandardInput.Close() } catch { }
    } catch {
        $h.Done = $true; $h.ExitCode = 127
        $h.Error = "실행 실패: $($Spec.File) - $($_.Exception.Message)"
        Finish-NativeProc $h
    }
    return $h
}

function Test-NativeDone {
    param($h)
    if ($h.Done) { return $true }
    if ($h.Proc.HasExited) { return $true }
    $to = [int]$h.Spec.TimeoutSec
    if ($to -gt 0 -and ((Now-Ms) - $h.Start) -gt ($to * 1000)) { return $true }
    return $false
}

# 종료 대기 → 결과 파일 저장 → 종료코드 반환
function Complete-NativeProc {
    param($h)
    if (-not $h.Done) {
        $p = $h.Proc
        $to = [int]$h.Spec.TimeoutSec
        if ($to -gt 0) {
            $remain = [int]($to * 1000 - ((Now-Ms) - $h.Start))
            if ($remain -lt 0) { $remain = 0 }
            if (-not $p.WaitForExit($remain)) {
                try { $p.Kill() } catch { }
                $h.TimedOut = $true
            }
        }
        $p.WaitForExit()
        $h.ExitCode = if ($h.TimedOut) { 124 } else { $p.ExitCode }
        $h.Done = $true
        Finish-NativeProc $h
    }
    return [int]$h.ExitCode
}

function Finish-NativeProc {
    param($h)
    $h.Ms = (Now-Ms) - $h.Start
    $out = ''; $err = ''
    if ($h.OutTask) { try { $out = $h.OutTask.Result } catch { } }
    if ($h.ErrTask) { try { $err = $h.ErrTask.Result } catch { } }
    if ($h.Error) { $err = $h.Error + "`n" + $err }
    if ($h.TimedOut) { $err = "제한 시간 초과 ($($h.Spec.TimeoutSec)s)`n" + $err }
    # Oracle(sqlplus) 은 에러를 표준출력으로 내보내므로 에러 줄을 에러 파일에도 복사
    if ($h.Spec.OraPost -and $out) {
        $oraErr = ($out -split "`r?`n") | Where-Object { $_ -match '^(ORA|SP2|TNS|PLS)-\d+' }
        if ($oraErr) { $err += (($oraErr -join "`n") + "`n") }
    }
    if ($h.Spec.OutFile) { Write-Utf8 $h.Spec.OutFile $out } else { $h | Add-Member -NotePropertyName Out -NotePropertyValue $out -Force }
    if ($h.Spec.ErrFile) { Write-Utf8 $h.Spec.ErrFile $err } else { $h | Add-Member -NotePropertyName Err -NotePropertyValue $err -Force }
    if ($h.Spec.Cleanup) { Remove-Quiet $h.Spec.Cleanup }
}

function Invoke-Native {
    param([hashtable]$Spec)
    $h = Start-NativeProc $Spec
    [void](Complete-NativeProc $h)
    return $h
}

# 여러 명세를 최대 $Max 개씩 동시 실행 → @{ Key = 핸들 }
function Invoke-NativeParallel {
    param([object[]]$Specs, [int]$Max = 8, [switch]$Progress)
    $queue = New-Object System.Collections.Queue
    foreach ($s in $Specs) { $queue.Enqueue($s) }
    $running = New-Object System.Collections.ArrayList
    $result = @{}
    $total = $Specs.Count; $done = 0
    while ($queue.Count -gt 0 -or $running.Count -gt 0) {
        while ($queue.Count -gt 0 -and $running.Count -lt $Max) {
            [void]$running.Add((Start-NativeProc ($queue.Dequeue())))
        }
        foreach ($h in @($running)) {
            if (Test-NativeDone $h) {
                [void](Complete-NativeProc $h)
                $result[$h.Spec.Key] = $h
                $running.Remove($h); $done++
            }
        }
        if ($Progress) { Write-Host ("`r  실행 중... {0}/{1} " -f $done, $total) -NoNewline }
        if ($running.Count -gt 0) { Start-Sleep -Milliseconds 100 }
    }
    if ($Progress -and $total) { Write-Host ''; Write-Host '' }
    return $result
}

# TCP 포트 연결 검사 (여러 개 동시) → @{ Key = @{Ok; Ms} }
function Test-TcpMany {
    param([object[]]$Targets, [int]$TimeoutSec)   # Targets: @{Key; Host; Port}
    $list = @()
    foreach ($t in $Targets) {
        $c = New-Object Net.Sockets.TcpClient
        $task = $null
        try { $task = $c.ConnectAsync($t.Host, [int]$t.Port) } catch { }
        $list += [pscustomobject]@{ T = $t; Client = $c; Task = $task; Start = (Now-Ms) }
    }
    $res = @{}
    $deadline = (Now-Ms) + $TimeoutSec * 1000
    foreach ($x in $list) {
        $ok = $false
        if ($x.Task) {
            $remain = [int]($deadline - (Now-Ms)); if ($remain -lt 0) { $remain = 0 }
            try { $ok = $x.Task.Wait($remain) -and $x.Client.Connected } catch { $ok = $false }
        }
        $res[$x.T.Key] = [pscustomobject]@{ Ok = [bool]$ok; Ms = ((Now-Ms) - $x.Start) }
        try { $x.Client.Close() } catch { }
    }
    return $res
}
