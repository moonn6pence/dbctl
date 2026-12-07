# shellcheck shell=bash
# =============================================================================
#  modules/02_search.sh - 2) Search : 키워드 검색 후 접속 (fzf 있으면 fzf 사용)
# =============================================================================

register_menu 2 "Search (검색 / 빠른 접속)" mod_search

mod_search() {
    load_conf_or_warn "Search" || return

    if fzf_enabled; then
        while ui_fzf_pick "" "${!C_NAME[@]}"; do
            connect_db "$PICKED"
            pause
        done
        return
    fi

    while true; do
        print_header "Search"
        echo "  커넥션 이름 / 폴더 / 호스트 / DB명 / 엔진 / env 의 일부를 입력하세요."
        echo "  공백으로 여러 단어를 입력하면 모두 포함하는 항목만 찾습니다. (예: prod order)"
        echo "  ${C_DIM}빈 입력 + 엔터: 뒤로${C_RST}"
        echo
        ask "검색어: "
        [[ -z $REPLY ]] && return
        local kw=$REPLY
        search_conns "$kw"
        if ((${#SEARCH_IDX[@]} == 0)); then
            msg_warn "'$kw' 와 일치하는 커넥션이 없습니다."
            pause
            continue
        fi
        UI_SHOW_FOLDER=1
        ui_conn_menu "Search: $kw (${#SEARCH_IDX[@]}건)" "${SEARCH_IDX[@]}"
        UI_SHOW_FOLDER=0
    done
}
