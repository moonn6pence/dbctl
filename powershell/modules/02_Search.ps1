# =============================================================================
#  modules/02_Search.ps1 - 2) Search : 키워드 검색 후 접속 (fzf 가 있으면 fzf)
# =============================================================================

Register-Menu 2 'Search (검색 / 빠른 접속)' 'Mod-Search'

function Mod-Search {
    if (-not (Load-ConfOrWarn 'Search')) { return }
    if (Test-FzfEnabled) {
        while ($true) {
            $p = Select-Fzf '' @(All-Idx)
            if ($p -lt 0) { return }
            Connect-Db $p
            Pause-Key
        }
    }
    while ($true) {
        Print-Header 'Search'
        Write-Host '  커넥션 이름 / 폴더 / 호스트 / DB명 / 엔진 / env 의 일부를 입력하세요.'
        Write-Host '  공백으로 여러 단어를 입력하면 모두 포함하는 항목만 찾습니다. (예: prod order)'
        Write-C '  빈 입력 + 엔터: 뒤로' 'DarkGray'
        Write-Host ''
        $kw = Ask '검색어: '
        if (-not $kw) { return }
        $found = @(Search-Conns $kw)
        if (-not $found.Count) { Msg-Warn "'$kw' 와 일치하는 커넥션이 없습니다."; Pause-Key; continue }
        $script:UiShowFolder = $true
        Show-ConnMenu "Search: $kw ($($found.Count)건)" $found
        $script:UiShowFolder = $false
    }
}
