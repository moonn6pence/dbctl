# shellcheck shell=bash
# =============================================================================
#  modules/06_monitor.sh - 6) Monitor : 엔진별 프리셋 쿼리로 현재 상태 스냅샷 조회
#
#  프리셋 위치: (저장소 최상위) sql/mysql/*.sql (MariaDB/MySQL), sql/pg/*.sql (PostgreSQL), sql/ora/*.sql (Oracle)
#  파일 앞부분 주석으로 동작 지정
#    -- title: 메뉴에 표시할 제목          (없으면 파일명)
#    -- engine: mariadb                   (선택: 특정 엔진에서만 표시. mariadb | mysql)
#    -- vertical: yes                     (선택: 세로 출력, Oracle 은 미지원 → 표 형식)
#  → 자주 보는 쿼리는 .sql 파일만 추가하면 메뉴에 나타납니다.
# =============================================================================

register_menu 6 "Monitor (모니터링 스냅샷)" mod_monitor

MON_TIMEOUT=60

# 커넥션에 맞는 프리셋 목록 → MON_FILES, MON_TITLES, MON_VERT
mon_presets() {
    local i=$1 fam key f title eng vert
    MON_FILES=(); MON_TITLES=(); MON_VERT=()
    fam=$(engine_family "${C_ENGINE[i]}")
    case $fam in
        mysql) if [[ ${C_ENGINE[i]} == mariadb ]]; then key=mariadb; else key=mysql; fi ;;
        ora)   key=oracle ;;
        *)     key=pg ;;
    esac
    shopt -s nullglob
    for f in "$SQL_PRESET_DIR/$fam"/*.sql; do
        title=$(sed -n 's/^--[[:space:]]*title:[[:space:]]*//p' "$f" | head -n1)
        eng=$(sed -n 's/^--[[:space:]]*engine:[[:space:]]*//p' "$f" | head -n1)
        vert=$(sed -n 's/^--[[:space:]]*vertical:[[:space:]]*//p' "$f" | head -n1)
        if [[ -n $eng && " ${eng,,} " != *" $key "* ]]; then continue; fi
        MON_FILES+=("$f"); MON_TITLES+=("${title:-$(basename "$f" .sql)}")
        if [[ ${vert,,} == yes ]]; then MON_VERT+=(1); else MON_VERT+=(0); fi
    done
    shopt -u nullglob
}

# 프리셋 1개 실행 → 결과를 $3 파일에 추가 (제목/시각/에러 포함)
mon_run_one() {
    local i=$1 k=$2 dest=$3 fmt=table rc tmp
    ((MON_VERT[k])) && fmt=vertical
    tmp=$(mktemp "$SESSION_TMP/mon.XXXXXX") || return 1
    db_batch "$i" "${MON_FILES[k]}" "$tmp.out" "$tmp.err" "$fmt" "$MON_TIMEOUT"; rc=$?
    {
        printf '### %s\n' "${MON_TITLES[k]}"
        printf '### %s/%s  (%s)  %s\n\n' "${C_FOLDER[i]}" "${C_NAME[i]}" "$(conn_desc "$i")" "$(date '+%Y-%m-%d %H:%M:%S')"
        if ((rc == 0)); then
            if [[ -s $tmp.out ]]; then cat -- "$tmp.out"; else echo "(결과 없음)"; fi
        else
            echo "[실패] exit code $rc"
            ((rc == 124)) && echo "timeout (${MON_TIMEOUT}s)"
            cat -- "$tmp.err"
        fi
        echo
    } >> "$dest"
    rm -f -- "$tmp" "$tmp.out" "$tmp.err"
    return "$rc"
}

mod_monitor() {
    load_conf_or_warn "Monitor" || return
    while ui_pick_one_conn "Monitor"; do
        mon_conn "$PICKED"
    done
}

mon_conn() {
    local i=$1 k out
    mon_presets "$i"
    if ((${#MON_FILES[@]} == 0)); then
        msg_err "사용할 수 있는 프리셋이 없습니다: $SQL_PRESET_DIR/$(engine_family "${C_ENGINE[i]}")/"
        pause; return
    fi
    if [[ -z ${C_PASS[i]} ]]; then
        echo
        ensure_password "$i" || { msg_warn "비밀번호가 없어 조회할 수 없습니다."; pause; return; }
    fi
    local prodtag=""
    ((C_PROD[i])) && prodtag="[PROD]"
    while true; do
        print_header "Monitor > ${C_FOLDER[i]}/${C_NAME[i]}"
        printf '  %s  (%s)  %s%s%s\n\n' "$(conn_desc "$i")" "${C_ENGINE[i]}" "$C_RED$C_B" "$prodtag" "$C_RST"
        for k in "${!MON_FILES[@]}"; do menu_item $((k + 1)) "${MON_TITLES[k]}"; done
        echo
        menu_item a "전체 실행 후 리포트 파일로 저장"
        menu_item 0 "뒤로"
        echo
        ask "번호 입력 (같은 번호를 다시 입력하면 새로 조회): "
        case $REPLY in
            0|b|B) return ;;
            q|Q) exit 0 ;;
            '') continue ;;
            a|A)
                out="$STATE_DIR/monitor/$(safe_name "${C_NAME[i]}")_$(date +%Y%m%d_%H%M%S).txt"
                mkdir -p -- "$(dirname -- "$out")" || { msg_err "디렉터리 생성 실패"; pause; continue; }
                : > "$out"; chmod 600 -- "$out"
                for k in "${!MON_FILES[@]}"; do
                    printf '\r  실행 중... %d/%d ' $((k + 1)) "${#MON_FILES[@]}"
                    mon_run_one "$i" "$k" "$out"
                done
                echo
                msg_ok "리포트 저장: $out"
                confirm "지금 볼까요?" && view_file "$out"
                ;;
            *)
                if [[ $REPLY =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= ${#MON_FILES[@]})); then
                    out=$(mktemp "$SESSION_TMP/monview.XXXXXX")
                    mon_run_one "$i" $((REPLY - 1)) "$out"
                    view_file "$out"
                    rm -f -- "$out"
                    pause
                else
                    msg_err "잘못된 입력입니다: $REPLY"; pause
                fi
                ;;
        esac
    done
}
