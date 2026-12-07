# =============================================================================
#  modules/03_Recent.ps1 - 3) Recent : 최근 접속한 커넥션
# =============================================================================

Register-Menu 3 'Recent (최근 접속)' 'Mod-Recent'

function Mod-Recent {
    if (-not (Load-ConfOrWarn 'Recent')) { return }
    $rec = @(Get-Recent)
    if (-not $rec.Count) { Print-Header 'Recent'; Msg-Info '최근 접속 기록이 없습니다.'; Pause-Key; return }
    $script:UiExtra = @{}
    foreach ($r in $rec) { $script:UiExtra[$r.Idx] = Format-Epoch $r.Ts }
    $script:UiShowFolder = $true
    Show-ConnMenu "Recent (최근 접속 $($rec.Count)개)" @($rec | ForEach-Object { $_.Idx })
    $script:UiShowFolder = $false
    $script:UiExtra = @{}
}
