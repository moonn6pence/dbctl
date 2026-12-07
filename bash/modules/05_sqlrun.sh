# shellcheck shell=bash
# =============================================================================
#  modules/05_sqlrun.sh - 5) SQL Run : 같은 SQL 을 여러 DB 에 실행하고 결과를 파일로 저장
#
#  - 조회 전용 SQL  : 병렬 실행
#  - 변경 가능 SQL  : 'yes' 확인 후 한 대씩 순차 실행, 실패하면 이후 대상은 중단
#    (INSERT/UPDATE/DELETE/CREATE/ALTER/DROP/... 단어가 하나라도 있으면 변경으로 간주)
#  - 결과: ~/.local/state/dbctl/sqlrun/<시각>/ 아래에 대상별 파일 + query.sql + summary.csv
# =============================================================================

register_menu 5 "SQL Run (SQL 일괄 실행)" mod_sqlrun

# 변경(쓰기)으로 간주할 단어. 주석/문자열 안의 단어도 걸리므로 '안전한 쪽'으로 오탐함.
SQL_WRITE_RE='insert|update|delete|replace|merge|upsert|create|alter|drop|truncate|rename|grant|revoke|load|call|lock|unlock|set|kill|flush|optimize|repair|analyze|vacuum|reindex|cluster|copy|comment|import|purge|reset|shutdown|handler|do|execute|exec|prepare|begin|declare|start|commit|rollback|savepoint|change|stop|install|uninstall|refresh|reassign|security|audit|noaudit|associate|disassociate|flashback'

SQLRUN_FILE=""; SQLRUN_DIR=""; SQLRUN_FMT=""; SQLRUN_EXT=""

# 변경 가능 구문 감지 → SQL_WRITES (감지되면 0)
sql_detect_writes() {
    SQL_WRITES=$(grep -oiwE "$SQL_WRITE_RE" -- "$1" | tr '[:upper:]' '[:lower:]' | sort -u | tr '\n' ' ')
    SQL_WRITES=$(trim "$SQL_WRITES")
    [[ -n $SQL_WRITES ]]
}

sqlrun_outfile() {
    local ext=$SQLRUN_EXT
    # Oracle(sqlplus/SQLcl)은 탭 구분 출력이 불안정해 TSV 대신 CSV 로 저장
    [[ $ext == tsv && $(engine_family "${C_ENGINE[$1]}") == ora ]] && ext=csv
    printf '%s/%s__%s.%s' "$SQLRUN_DIR" "$(safe_name "${C_FOLDER[$1]}")" "$(safe_name "${C_NAME[$1]}")" "$ext"
}

# 대상 1개 실행 → "STATUS<TAB>ms<TAB>줄수<TAB>메시지"
sqlrun_one() {
    local i=$1 out err t0 t1 rc lines msg
    out=$(sqlrun_outfile "$i"); err="${out%.*}.err"
    if [[ -z ${C_PASS[i]} ]]; then
        printf 'SKIP\t0\t-\t%s\n' "password 미입력"
        return
    fi
    t0=$(now_ms)
    db_batch "$i" "$SQLRUN_FILE" "$out" "$err" "$SQLRUN_FMT" "${SET[SQL_TIMEOUT]}"; rc=$?
    t1=$(now_ms)
    lines=$(wc -l < "$out" 2>/dev/null || echo 0)
    if ((rc == 0)); then
        [[ -s $err ]] || rm -f -- "$err"
        printf 'OK\t%s\t%s\t%s\n' $((t1 - t0)) "$lines" "$(basename -- "$out")"
    else
        if ((rc == 124)); then msg="timeout (${SET[SQL_TIMEOUT]}s)"; else msg=$(first_error "$err"); fi
        [[ -z $msg ]] && msg="exit code $rc"
        printf 'FAIL\t%s\t%s\t%s\n' $((t1 - t0)) "$lines" "$msg"
    fi
}

# 실행 (모드: par | seq) → RUN_RES, SQL_FAILS
sqlrun_execute() {
    local mode=$1; shift
    local i k=0 total=$# stop=0 st
    if [[ $mode == par ]]; then
        run_parallel "${SET[HC_PARALLEL]}" sqlrun_one "$@"
    else
        RUN_RES=()
        for i in "$@"; do
            ((k++))
            if ((stop)); then
                RUN_RES[$i]=$'SKIP\t0\t-\t이전 대상 실패로 실행하지 않음'
                continue
            fi
            printf '  [%d/%d] %s/%s ... ' "$k" "$total" "${C_FOLDER[i]}" "${C_NAME[i]}" >&2
            RUN_RES[$i]=$(sqlrun_one "$i")
            st=${RUN_RES[$i]%%$'\t'*}
            status_color "$st" "$st" >&2; echo >&2
            [[ $st == FAIL ]] && stop=1
        done
        echo >&2
    fi
    SQL_FAILS=0
    for i in "$@"; do
        [[ -z ${RUN_RES[$i]:-} ]] && RUN_RES[$i]=$'FAIL\t0\t-\t실행 결과 없음'
        [[ ${RUN_RES[$i]%%$'\t'*} == FAIL ]] && ((SQL_FAILS++))
    done
}

sqlrun_print() {
    local i n=0 wf=6 wn=4 st ms lines msg
    for i in "$@"; do
        ((${#C_FOLDER[i]} > wf)) && wf=${#C_FOLDER[i]}
        ((${#C_NAME[i]} > wn)) && wn=${#C_NAME[i]}
    done
    printf '%s  %3s  %s  %s  %s  %9s  %6s  %s%s\n' "$C_B" No "$(pad FOLDER "$wf")" "$(pad NAME "$wn")" \
        "$(pad STATUS 6)" TIME LINES "FILE / MESSAGE" "$C_RST"
    for i in "$@"; do
        ((n++))
        IFS=$'\t' read -r st ms lines msg <<< "${RUN_RES[$i]}"
        printf '  %3d  %s  %s  %s  %9s  %6s  %s\n' "$n" "$(pad "${C_FOLDER[i]}" "$wf")" "$(pad "${C_NAME[i]}" "$wn")" \
            "$(status_color "$st" "$(pad "$st" 6)")" "${ms}ms" "$lines" "$(truncate_str "$msg" 80)"
    done
}

sqlrun_save_summary() {
    local i st ms lines msg
    {
        csv_row folder name engine host port status time_ms lines result
        for i in "$@"; do
            IFS=$'\t' read -r st ms lines msg <<< "${RUN_RES[$i]}"
            csv_row "${C_FOLDER[i]}" "${C_NAME[i]}" "${C_ENGINE[i]}" "${C_HOST[i]}" "${C_PORT[i]}" "$st" "$ms" "$lines" "$msg"
        done
    } > "$SQLRUN_DIR/summary.csv"
}

# 실행 준비: 결과 디렉터리, SQL 사본
sqlrun_prepare() {
    local src=$1 fmt=$2
    mkdir -p -- "$STATE_DIR/sqlrun" &&
        SQLRUN_DIR=$(mktemp -d "$STATE_DIR/sqlrun/$(date +%Y%m%d_%H%M%S)_XXXX") ||
        { msg_err "결과 디렉터리 생성 실패: $STATE_DIR/sqlrun"; return 1; }
    SQLRUN_FILE="$SQLRUN_DIR/query.sql"
    cp -- "$src" "$SQLRUN_FILE" || return 1
    case $fmt in
        tsv) SQLRUN_FMT=tsv; SQLRUN_EXT=tsv ;;
        *)   SQLRUN_FMT=log; SQLRUN_EXT=txt ;;
    esac
}

# 여러 줄 SQL 입력 (빈 줄 입력 시 종료) → 파일
sqlrun_read_sql() {
    local f=$1 line n=0
    : > "$f"
    echo "  SQL 을 입력하세요. ${C_B}빈 줄에서 엔터${C_RST}를 치면 입력이 끝납니다. (여러 문장은 ; 로 구분)"
    while true; do
        if ! IFS= read -r -p "  sql> " line; then echo; break; fi
        [[ -z $(trim "$line") ]] && break
        printf '%s\n' "$line" >> "$f"
        ((n++))
    done
    ((n > 0))
}

mod_sqlrun() {
    load_conf_or_warn "SQL Run" || return
    while ui_pick_targets "SQL Run"; do
        sqlrun_flow "${TARGET_IDX[@]}"
    done
}

sqlrun_flow() {
    local -a targets=("$@")
    local src fmt mode
    src=$(mktemp "$SESSION_TMP/sql.XXXXXX") || return

    print_header "SQL Run > $TARGET_LABEL"
    ui_print_targets "${targets[@]}"
    echo
    menu_item 1 "SQL 직접 입력"
    menu_item 2 "SQL 파일 지정"
    menu_item 0 "취소"
    echo
    ask "메뉴 번호 입력: "
    case $REPLY in
        1) echo; sqlrun_read_sql "$src" || { msg_info "입력이 없어 취소했습니다."; pause; return; } ;;
        2) echo; ui_pick_sql_file || return
           local p=$PICKED_FILE
           if [[ ! -r $p || ! -s $p ]]; then msg_err "읽을 수 없거나 빈 파일입니다: $p"; pause; return; fi
           cp -- "$p" "$src"
           msg_info "선택한 파일: $p" ;;
        *) return ;;
    esac

    echo
    echo "  ${C_B}[ 실행할 SQL ]${C_RST}"
    head -n 15 "$src" | sed 's/^/    /'
    (($(wc -l < "$src") > 15)) && echo "    ${C_DIM}... (총 $(wc -l < "$src")줄)${C_RST}"
    echo
    menu_item 1 "표 형식 (.txt) - 실행한 SQL, 영향받은 행 수 포함 [기본]"
    menu_item 2 "TSV (.tsv)     - 데이터 추출/엑셀용 (Oracle 은 .csv)"
    ask "결과 형식 (엔터: 1): "
    if [[ $REPLY == 2 ]]; then fmt=tsv; else fmt=table; fi

    echo
    if sql_detect_writes "$src"; then
        mode=seq
        alert_banner "데이터/구조를 변경할 수 있는 구문이 감지되었습니다"
        echo "    감지된 단어: ${C_YEL}${SQL_WRITES}${C_RST}"
        echo "    ${#targets[@]}개 대상에 한 대씩 순차 실행하며, 실패하면 이후 대상은 실행하지 않습니다."
        prod_banner "${targets[@]}"
        local prod_cnt=0 i
        for i in "${targets[@]}"; do ((C_PROD[i])) && ((prod_cnt++)); done
        if ((prod_cnt == 1 && ${#targets[@]} == 1)) && [[ ${SET[PROD_CONFIRM]} == name ]]; then
            ask "실행하려면 커넥션 이름(${C_NAME[targets[0]]})을 입력하세요: "
            [[ $REPLY == "${C_NAME[targets[0]]}" ]] || { msg_warn "취소했습니다."; pause; return; }
        else
            ask "실행하려면 'yes' 를 입력하세요: "
            [[ ${REPLY,,} == yes ]] || { msg_warn "취소했습니다."; pause; return; }
        fi
    else
        mode=par
        echo "  조회 전용 SQL 로 판단되어 병렬 실행합니다."
        if ((${#targets[@]} > 1)); then
            confirm "${#targets[@]}개 대상에 실행할까요?" || { msg_info "취소했습니다."; pause; return; }
        fi
    fi

    ensure_passwords "${targets[@]}"
    sqlrun_prepare "$src" "$fmt" || { pause; return; }
    echo
    sqlrun_execute "$mode" "${targets[@]}"
    sqlrun_save_summary "${targets[@]}"
    sqlrun_print "${targets[@]}"
    echo
    msg_info "결과 저장 위치: $SQLRUN_DIR"
    sqlrun_view "${targets[@]}"
}

# 결과 파일 보기
sqlrun_view() {
    local -a list=("$@")
    local i out
    if ((${#list[@]} == 1)); then
        out=$(sqlrun_outfile "${list[0]}")
        echo
        if [[ ${RUN_RES[${list[0]}]%%$'\t'*} == OK ]]; then
            confirm "결과를 볼까요?" && view_file "$out"
        else
            [[ -s ${out%.*}.err ]] && { echo "  ${C_B}[ 에러 ]${C_RST}"; sed 's/^/    /' "${out%.*}.err"; }
            pause
        fi
        return
    fi
    while true; do
        echo
        ask "결과를 볼 번호 입력 (엔터: 끝내기): "
        [[ -z $REPLY ]] && return
        if [[ $REPLY =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= ${#list[@]})); then
            i=${list[REPLY - 1]}
            out=$(sqlrun_outfile "$i")
            if [[ -s ${out%.*}.err && ${RUN_RES[$i]%%$'\t'*} != OK ]]; then view_file "${out%.*}.err"
            elif [[ -f $out ]]; then view_file "$out"
            else msg_warn "결과 파일이 없습니다."; fi
        else
            msg_err "잘못된 입력입니다: $REPLY"
        fi
    done
}
