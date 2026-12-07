# shellcheck shell=bash
# =============================================================================
#  modules/01_connect.sh - 1) DB Connect : 폴더 → 커넥션 → 접속
# =============================================================================

register_menu 1 "DB Connect" mod_connect

mod_connect() {
    load_conf_or_warn "DB Connect" || return
    while ui_pick_folder "DB Connect > 폴더 선택"; do
        folder_conns "$PICKED_FOLDER"
        UI_SHOW_FOLDER=0
        ui_conn_menu "DB Connect > $PICKED_FOLDER" "${FOLDER_IDX[@]}"
    done
}
