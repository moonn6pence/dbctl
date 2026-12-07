# shellcheck shell=bash
# =============================================================================
#  modules/03_recent.sh - 3) Recent : 최근 접속한 커넥션 목록
# =============================================================================

register_menu 3 "Recent (최근 접속)" mod_recent

mod_recent() {
    load_conf_or_warn "Recent" || return
    history_recent
    if ((${#RECENT_IDX[@]} == 0)); then
        print_header "Recent"
        msg_info "최근 접속 기록이 없습니다."
        pause
        return
    fi
    local k
    UI_EXTRA=()
    for k in "${!RECENT_IDX[@]}"; do
        UI_EXTRA[${RECENT_IDX[k]}]=$(printf '%(%Y-%m-%d %H:%M)T' "${RECENT_TS[k]}")
    done
    UI_SHOW_FOLDER=1
    ui_conn_menu "Recent (최근 접속 ${#RECENT_IDX[@]}개)" "${RECENT_IDX[@]}"
    UI_SHOW_FOLDER=0
    UI_EXTRA=()
}
