# =============================================================================
#  lib/History.ps1 - 접속 이력 / 최근 접속
#  형식(TSV): epoch  folder  name  exit_code
# =============================================================================

$script:HistoryFile = Join-Path $script:StateDir 'history'
$script:HistoryMax = 1000

function Add-DbHistory {
    param([int]$i, [int]$Rc)
    try {
        Ensure-Dir $script:StateDir
        $c = $script:Conns[$i]
        Append-Utf8 $script:HistoryFile ("{0}`t{1}`t{2}`t{3}`n" -f (Now-Sec), $c.Folder, $c.Name, $Rc)
        Protect-File $script:HistoryFile
        $lines = Read-Lines $script:HistoryFile
        if ($lines.Count -gt $script:HistoryMax) {
            $keep = $lines[($lines.Count - [int]($script:HistoryMax / 2))..($lines.Count - 1)]
            Write-Utf8 $script:HistoryFile (($keep -join "`n") + "`n")
        }
    } catch { }
}

# 최근 접속 (중복 제거, 최신순) → @( @{Idx=..; Ts=..} ... )
function Get-Recent {
    $lines = Read-Lines $script:HistoryFile
    $seen = @{}; $r = @()
    for ($k = $lines.Count - 1; $k -ge 0; $k--) {
        $p = $lines[$k] -split "`t"
        if ($p.Count -lt 3 -or -not $p[2]) { continue }
        $key = $p[1] + "`t" + $p[2]
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = 1
        $idx = Find-Conn $p[1] $p[2]
        if ($idx -lt 0) { continue }
        $r += [pscustomobject]@{ Idx = $idx; Ts = [long]$p[0] }
        if ($r.Count -ge [int]$script:SET.RECENT_SIZE) { break }
    }
    return $r
}

function Clear-DbHistory { Remove-Quiet @($script:HistoryFile) }

function Format-Epoch {
    param([long]$Ts)
    return [DateTimeOffset]::FromUnixTimeSeconds($Ts).LocalDateTime.ToString('yyyy-MM-dd HH:mm')
}
