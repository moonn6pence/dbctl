# shellcheck shell=bash
# =============================================================================
#  lib/ui.sh - 공통 화면 (헤더, 폴더 선택, 커넥션 목록/선택, fzf 선택)
#  다른 모듈에서 "DB 고르기"가 필요하면 여기 함수를 재사용
# =============================================================================

UI_SHOW_FOLDER=0          # 1 이면 커넥션 목록에 folder/name 으로 표시
declare -A UI_EXTRA=()    # [커넥션 인덱스]=목록 끝에 덧붙일 문구

print_header() {
    clear_screen
    echo "${C_B}${C_CYN}============================================================${C_RST}"
    printf '%s  dbctl v%s  %s%s\n' "$C_B" "$VERSION" "$1" "$C_RST"
    echo "${C_B}${C_CYN}============================================================${C_RST}"
}

menu_item() { printf '  %s%3s)%s %s\n' "$C_B" "$1" "$C_RST" "$2"; }

# conf 로드 후 커넥션이 없으면 안내하고 1 반환
load_conf_or_warn() {
    load_conf
    if ((${#C_NAME[@]} == 0)); then
        print_header "$1"
        show_conf_warnings
        msg_err "등록된 DB 커넥션이 없습니다. conf 파일을 확인하세요: $CONF_FILE"
        pause
        return 1
    fi
    return 0
}

# [PROD] / [STG] 등 환경 태그 (색상 없음)
env_tag() {
    local i=$1
    if ((C_PROD[i])); then printf '[PROD]'
    elif [[ -n ${C_ENV[i]} ]]; then printf '[%s]' "${C_ENV[i]^^}"
    fi
}

conn_label() {
    if ((UI_SHOW_FOLDER)); then printf '%s/%s' "${C_FOLDER[$1]}" "${C_NAME[$1]}"
    else printf '%s' "${C_NAME[$1]}"
    fi
}

# 번호가 매겨진 커넥션 목록 출력
ui_print_conn_list() {
    local i n=0 wl=4 we=6 wt=0 label tag tc
    for i in "$@"; do
        label=$(conn_label "$i"); tag=$(env_tag "$i")
        ((${#label} > wl)) && wl=${#label}
        ((${#C_ENGINE[i]} > we)) && we=${#C_ENGINE[i]}
        ((${#tag} > wt)) && wt=${#tag}
    done
    for i in "$@"; do
        ((n++))
        label=$(conn_label "$i"); tag=$(env_tag "$i")
        if ((C_PROD[i])); then tc=$C_RED$C_B; else tc=$C_CYN; fi
        printf '  %s%3d)%s ' "$C_B" "$n" "$C_RST"
        ((wt)) && printf '%s%s%s ' "$tc" "$(pad "$tag" "$wt")" "$C_RST"
        printf '%s  %s%s%s  %s' "$(pad "$label" "$wl")" "$C_YEL" "$(pad "[${C_ENGINE[i]}]" $((we + 2)))" "$C_RST" "$(conn_desc "$i")"
        [[ -n ${UI_EXTRA[$i]:-} ]] && printf '  %s%s%s' "$C_DIM" "${UI_EXTRA[$i]}" "$C_RST"
        echo
    done
}

# 커넥션 목록에서 하나 고르기 → PICKED (0 입력 시 1 반환)
ui_pick_from_list() {
    local title=$1; shift
    local -a list=("$@")
    while true; do
        print_header "$title"
        ui_print_conn_list "${list[@]}"
        echo
        menu_item 0 "뒤로"
        echo
        ask "커넥션 번호 입력: "
        case $REPLY in
            0|b|B) return 1 ;;
            q|Q)   exit 0 ;;
            '')    continue ;;
        esac
        if [[ $REPLY =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= ${#list[@]})); then
            PICKED=${list[REPLY - 1]}
            return 0
        fi
        msg_err "잘못된 입력입니다: $REPLY"; pause
    done
}

# 커넥션 목록 메뉴: 번호 선택 → 접속 → 다시 목록 (0: 뒤로)
ui_conn_menu() {
    local title=$1; shift
    while ui_pick_from_list "$title" "$@"; do
        connect_db "$PICKED"
        pause
    done
}

# 커넥션 하나 고르기 (fzf 또는 폴더 → 커넥션) → PICKED (취소 시 1 반환)
ui_pick_one_conn() {
    local title=$1
    if fzf_enabled; then
        ui_fzf_pick "" "${!C_NAME[@]}"
        return
    fi
    while ui_pick_folder "$title > 폴더 선택"; do
        folder_conns "$PICKED_FOLDER"
        UI_SHOW_FOLDER=0
        ui_pick_from_list "$title > $PICKED_FOLDER" "${FOLDER_IDX[@]}" && return 0
    done
    return 1
}

# 작업 대상 고르기 (단일 / 폴더 / 검색 / 전체) → TARGET_IDX, TARGET_LABEL (취소 시 1 반환)
ui_pick_targets() {
    local title=$1
    while true; do
        print_header "$title > 대상 선택"
        menu_item 1 "커넥션 하나"
        menu_item 2 "폴더 단위"
        menu_item 3 "검색어로 선택"
        menu_item 4 "전체 (${#C_NAME[@]}개)"
        echo
        menu_item 0 "뒤로"
        echo
        ask "메뉴 번호 입력: "
        case $REPLY in
            1)  if ui_pick_one_conn "$title"; then
                    TARGET_IDX=("$PICKED"); TARGET_LABEL="${C_FOLDER[PICKED]}/${C_NAME[PICKED]}"
                    return 0
                fi ;;
            2)  if ui_pick_folder "$title > 폴더 선택"; then
                    folder_conns "$PICKED_FOLDER"
                    TARGET_IDX=("${FOLDER_IDX[@]}"); TARGET_LABEL="폴더 $PICKED_FOLDER (${#FOLDER_IDX[@]}개)"
                    return 0
                fi ;;
            3)  ask "검색어 (공백 구분 = AND, 취소는 엔터): "
                [[ -z $REPLY ]] && continue
                local kw=$REPLY
                search_conns "$kw"
                if ((${#SEARCH_IDX[@]} == 0)); then
                    msg_warn "'$kw' 와 일치하는 커넥션이 없습니다."; pause; continue
                fi
                echo
                UI_SHOW_FOLDER=1; ui_print_conn_list "${SEARCH_IDX[@]}"; UI_SHOW_FOLDER=0
                echo
                if confirm "위 ${#SEARCH_IDX[@]}개를 대상으로 할까요?"; then
                    TARGET_IDX=("${SEARCH_IDX[@]}"); TARGET_LABEL="검색 '$kw' (${#SEARCH_IDX[@]}개)"
                    return 0
                fi ;;
            4)  TARGET_IDX=("${!C_NAME[@]}"); TARGET_LABEL="전체 (${#C_NAME[@]}개)"
                return 0 ;;
            0|b|B) return 1 ;;
            q|Q) exit 0 ;;
            '') ;;
            *) msg_err "잘못된 입력입니다: $REPLY"; pause ;;
        esac
    done
}

# 대상 목록 요약 출력
ui_print_targets() {
    local save=$UI_SHOW_FOLDER
    UI_SHOW_FOLDER=1
    echo "  ${C_B}대상: $TARGET_LABEL${C_RST}"
    ui_print_conn_list "$@"
    UI_SHOW_FOLDER=$save
}

# 폴더 선택 → PICKED_FOLDER (0 입력 시 1 반환)
ui_pick_folder() {
    local title=$1 i j cnt prod
    while true; do
        print_header "$title"
        for i in "${!FOLDERS[@]}"; do
            cnt=0; prod=0
            for j in "${!C_FOLDER[@]}"; do
                if [[ ${C_FOLDER[j]} == "${FOLDERS[i]}" ]]; then
                    ((cnt++)); ((C_PROD[j])) && prod=1
                fi
            done
            printf '  %s%3d)%s %s  %s(%d)%s' "$C_B" $((i + 1)) "$C_RST" "${FOLDERS[i]}" "$C_DIM" "$cnt" "$C_RST"
            ((prod)) && printf '  %s[PROD]%s' "$C_RED$C_B" "$C_RST"
            echo
        done
        echo
        menu_item 0 "뒤로"
        echo
        ask "폴더 번호 입력: "
        case $REPLY in
            0|b|B) return 1 ;;
            q|Q)   exit 0 ;;
            '')    continue ;;
        esac
        if [[ $REPLY =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= ${#FOLDERS[@]})); then
            PICKED_FOLDER=${FOLDERS[REPLY - 1]}
            return 0
        fi
        msg_err "잘못된 입력입니다: $REPLY"; pause
    done
}

# fzf 사용 가능 여부 (설정 + 설치 + 터미널)
fzf_enabled() {
    [[ ${SET[USE_FZF]} == off ]] && return 1
    command -v fzf >/dev/null 2>&1 && [[ -t 0 && -t 1 ]]
}

# fzf 로 커넥션 선택 → PICKED (취소 시 1 반환)
#   $1 = 초기 검색어, 나머지 = 후보 인덱스
ui_fzf_pick() {
    local query=$1; shift
    local i wl=4 we=6 sel label
    for i in "$@"; do
        label="${C_FOLDER[i]}/${C_NAME[i]}"
        ((${#label} > wl)) && wl=${#label}
        ((${#C_ENGINE[i]} > we)) && we=${#C_ENGINE[i]}
    done
    local -a fzf_opts=(--delimiter=$'\t' --with-nth=2.. --height=60% --reverse
                       --prompt="DB> " --header="Enter: 접속 / Esc: 취소")
    [[ -n $query ]] && fzf_opts+=(--query="$query" --select-1)
    sel=$(
        for i in "$@"; do
            printf '%s\t%s %s  %s  %s\n' "$i" "$(pad "$(env_tag "$i")" 6)" \
                "$(pad "${C_FOLDER[i]}/${C_NAME[i]}" "$wl")" "$(pad "${C_ENGINE[i]}" "$we")" "$(conn_desc "$i")"
        done | fzf "${fzf_opts[@]}"
    ) || return 1
    PICKED=${sel%%$'\t'*}
    [[ -n $PICKED ]]
}

# .sql 파일 고르기 → PICKED_FILE (취소 시 1 반환)
#   fzf 가 있으면 SQL 폴더(Settings 26, 비우면 현재 폴더) 아래 .sql 을 검색 + 미리보기로 선택
#   fzf 가 없거나 Esc → 경로 직접 입력 (상대 경로는 SQL 폴더 기준으로도 찾음)
ui_pick_sql_file() {
    local dir sel n list p
    PICKED_FILE=""
    dir=$(expand_path "${SET[SQL_DIR]:-$PWD}")
    if fzf_enabled && [[ -d $dir ]]; then
        list=$(mktemp "$SESSION_TMP/files.XXXXXX") || return 1
        # 숨김 폴더(.git 등)는 제외, 최대 5000개
        find "$dir" -mindepth 1 -type d -name '.*' -prune -o -type f -iname '*.sql' -print 2>/dev/null |
            sort | head -n 5000 |
            while IFS= read -r p; do printf '%s\t%s\n' "$p" "${p#"$dir"/}"; done > "$list"
        n=$(count_lines "$list")
        if ((n > 0)); then
            sel=$(fzf --delimiter=$'\t' --with-nth=2 --height=80% --reverse --prompt="SQL> " \
                      --header="$dir (${n}개)  Enter: 선택 / Esc: 경로 직접 입력" \
                      --preview='head -n 200 {1}' --preview-window='right:60%:wrap' < "$list")
            rm -f -- "$list"
            if [[ -n $sel ]]; then PICKED_FILE=${sel%%$'\t'*}; return 0; fi
        else
            rm -f -- "$list"
            msg_info "$dir 아래에 .sql 파일이 없습니다. (99) Settings → 26) 에서 SQL 파일 폴더 지정)"
        fi
    fi
    ask "SQL 파일 경로 (취소는 엔터): "
    [[ -z $REPLY ]] && return 1
    p=$(expand_path "$REPLY")
    if [[ ! -f $p && $REPLY != /* && $REPLY != "~"* && -f $dir/$REPLY ]]; then p="$dir/$REPLY"; fi
    PICKED_FILE=$p
    return 0
}

# 전체 커넥션을 폴더별로 출력 (비밀번호는 가림)
ui_print_all_conns() {
    local f k
    for f in "${FOLDERS[@]}"; do
        echo "  ${C_B}[$f]${C_RST}"
        for k in "${!C_NAME[@]}"; do
            [[ ${C_FOLDER[k]} == "$f" ]] || continue
            printf '    - %s %s %s  pw:%s\n' "$(pad "${C_NAME[k]}" 22)" "$(pad "$(env_tag "$k")" 7)" \
                "$(pad "${C_ENGINE[k]}" 11)$(conn_desc "$k")" \
                "$([[ -n ${C_PASS[k]} ]] && echo '****' || echo '(접속 시 입력)')"
        done
    done
}
