# =============================================================================
#  modules/01_Connect.ps1 - 1) DB Connect : 폴더 → 커넥션 → 접속
# =============================================================================

Register-Menu 1 'DB Connect' 'Mod-Connect'

function Mod-Connect {
    if (-not (Load-ConfOrWarn 'DB Connect')) { return }
    while ($true) {
        $f = Select-Folder 'DB Connect > 폴더 선택'
        if ($null -eq $f) { return }
        $script:UiShowFolder = $false
        Show-ConnMenu "DB Connect > $f" @(Folder-Conns $f)
    }
}
