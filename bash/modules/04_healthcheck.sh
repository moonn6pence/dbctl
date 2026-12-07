# shellcheck shell=bash
# =============================================================================
#  modules/04_healthcheck.sh - 4) Health Check
#  커넥션별로 TCP 포트 연결 → 로그인 + 버전 조회를 병렬로 검사하고 표로 출력
#  대상이 커넥션 하나면 서버 상세 정보(가동시간, 세션 수, read_only/복제 상태 등)도 표시
# =============================================================================

register_menu 4 "Health Check (연결 상태 점검)" mod_healthcheck

declare -A HC_RES=()   # [인덱스]="TCP<TAB>LOGIN<TAB>ms<TAB>메시지"
HC_FAILS=0

mod_healthcheck() {
    load_conf_or_warn "Health Check" || return
    while ui_pick_targets "Health Check"; do
        hc_interactive "${TARGET_IDX[@]}"
    done
}

hc_interactive() {
    print_header "Health Check > $TARGET_LABEL"
    echo "  타임아웃 ${SET[HC_TIMEOUT]}초, 동시 ${SET[HC_PARALLEL]}개 (99) Settings 에서 변경)"
    echo
    if (($# == 1)) && [[ -z ${C_PASS[$1]} ]]; then
        msg_info "conf 에 비밀번호가 없습니다. 입력하면 로그인까지 검사합니다."
        ensure_password "$1"
        echo
    fi
    hc_run "$@"
    hc_print "$@"
    (($# == 1)) && hc_detail "$1"
    echo
    if confirm "결과를 CSV 파일로 저장할까요?"; then
        local f
        f="$STATE_DIR/healthcheck/hc_$(date +%Y%m%d_%H%M%S).csv"
        if hc_save_csv "$f" "$@"; then msg_ok "저장됨: $f"; else msg_err "저장 실패: $f"; fi
    fi
    pause
}

# 커넥션 1개 검사 → "TCP<TAB>LOGIN<TAB>ms<TAB>메시지" 출력
hc_one() {
    local i=$1 to=${SET[HC_TIMEOUT]} t0 t1 rc sql msg tcp=OK
    t0=$(now_ms)
    if [[ -z ${C_HOST[i]} ]]; then
        tcp="-"    # Oracle TNS 별칭 접속은 호스트를 알 수 없어 TCP 검사 생략
    elif ! tcp_check "${C_HOST[i]}" "${C_PORT[i]}" "$to"; then
        t1=$(now_ms)
        printf 'FAIL\t-\t%s\t%s\n' $((t1 - t0)) "TCP 연결 실패 (${C_HOST[i]}:${C_PORT[i]})"
        return
    fi
    t1=$(now_ms)
    if [[ -z ${C_PASS[i]} ]]; then
        printf '%s\tSKIP\t%s\t%s\n' "$tcp" $((t1 - t0)) "password 미설정 → 로그인 검사 생략"
        return
    fi

    case $(engine_family "${C_ENGINE[i]}") in
        mysql) sql="SELECT VERSION()" ;;
        pg)    sql="SHOW server_version" ;;
        ora)   sql="SELECT product || ' ' || version FROM product_component_version WHERE product LIKE 'Oracle%' AND ROWNUM = 1;" ;;
    esac
    t0=$(now_ms)
    db_query "$i" "$sql" "$to"; rc=$?
    t1=$(now_ms)
    if ((rc == 0)); then
        msg=$(grep -v '^[[:space:]]*$' <<< "$Q_OUT" | head -n1)
        printf '%s\tOK\t%s\t%s\n' "$tcp" $((t1 - t0)) "$(trim "${msg//$'\t'/ }")"
    else
        if ((rc == 124)); then
            msg="로그인 timeout (${to}s)"
        else
            msg=$(grep -vi 'warning' <<< "$Q_ERR" | grep -v '^[[:space:]]*$' | head -n1)
            [[ -z $msg ]] && msg="exit code $rc"
        fi
        printf '%s\tFAIL\t%s\t%s\n' "$tcp" $((t1 - t0)) "${msg//$'\t'/ }"
    fi
}

hc_run() {
    local i
    run_parallel "${SET[HC_PARALLEL]}" hc_one "$@"
    HC_RES=()
    for i in "$@"; do
        HC_RES[$i]=${RUN_RES[$i]:-$'FAIL\t-\t0\t검사 결과 없음'}
    done
}

# 결과 표 출력 → HC_FAILS
hc_print() {
    local i n=0 wf=6 wn=4 we=6 tcp login ms msg ok=0 fail=0 skip=0
    for i in "$@"; do
        ((${#C_FOLDER[i]} > wf)) && wf=${#C_FOLDER[i]}
        ((${#C_NAME[i]} > wn)) && wn=${#C_NAME[i]}
        ((${#C_ENGINE[i]} > we)) && we=${#C_ENGINE[i]}
    done
    printf '%s  %3s  %s  %s  %s  %s  %s  %8s  %s%s\n' "$C_B" "No" "$(pad FOLDER "$wf")" "$(pad NAME "$wn")" \
        "$(pad ENGINE "$we")" "$(pad TCP 4)" "$(pad LOGIN 5)" "TIME" "VERSION / MESSAGE" "$C_RST"
    for i in "$@"; do
        ((n++))
        IFS=$'\t' read -r tcp login ms msg <<< "${HC_RES[$i]}"
        if [[ $tcp == FAIL || $login == FAIL ]]; then ((fail++))
        elif [[ $login == SKIP ]]; then ((skip++))
        else ((ok++)); fi
        printf '  %3d  %s  %s  %s  %s  %s  %8s  %s\n' "$n" "$(pad "${C_FOLDER[i]}" "$wf")" "$(pad "${C_NAME[i]}" "$wn")" \
            "$(pad "${C_ENGINE[i]}" "$we")" "$(status_color "$tcp" "$(pad "$tcp" 4)")" "$(status_color "$login" "$(pad "$login" 5)")" \
            "${ms}ms" "$(truncate_str "$msg" 70)"
    done
    echo
    printf '  합계 %d  |  %s  |  %s  |  %s\n' "$n" "$(status_color OK "정상 $ok")" "$(status_color FAIL "실패 $fail")" "$(status_color SKIP "생략 $skip")"
    for i in "$@"; do
        if [[ ${HC_RES[$i]} =~ [Cc]ertificate|TLS/SSL ]]; then
            echo
            msg_warn "TLS 인증서 오류가 있습니다 → 99) Settings → 22) SSL CA 파일 지정 (RDS CA 번들 다운로드 가능) 또는 23) 인증서 검증 끄기"
            break
        fi
    done
    HC_FAILS=$fail
}

# 단일 커넥션 상세 정보 (로그인 성공 시에만)
hc_detail() {
    local i=$1 tcp login ms msg f
    IFS=$'\t' read -r tcp login ms msg <<< "${HC_RES[$i]}"
    [[ $login == OK ]] || return 0
    f=$(mktemp --suffix=.sql "$SESSION_TMP/detail.XXXXXX") || return 0
    echo
    echo "  ${C_B}[ 상세 정보 ]${C_RST}  ${C_FOLDER[i]}/${C_NAME[i]}"
    case $(engine_family "${C_ENGINE[i]}") in
        mysql)
            cat > "$f" <<'SQL'
SELECT @@hostname AS hostname, @@version AS version, @@version_comment AS version_comment,
       @@read_only AS read_only, @@max_connections AS max_connections,
       @@character_set_server AS charset, @@time_zone AS time_zone, NOW() AS server_time;
SQL
            db_batch "$i" "$f" "$f.out" "$f.err" vertical 30 && grep -v '^\*\*\*' "$f.out" | sed 's/^/  /'
            cat > "$f" <<'SQL'
SHOW GLOBAL STATUS WHERE Variable_name IN
 ('Uptime','Threads_connected','Threads_running','Max_used_connections','Questions','Slow_queries','Aborted_connects');
SQL
            db_batch "$i" "$f" "$f.out" "$f.err" table 30 && sed 's/^/    /' "$f.out"
            ;;
        pg)
            cat > "$f" <<'SQL'
SELECT inet_server_addr() AS server_addr,
       current_setting('server_version') AS version,
       pg_is_in_recovery() AS in_recovery,
       date_trunc('second', now() - pg_postmaster_start_time()) AS uptime,
       (SELECT count(*) FROM pg_stat_activity) AS connections,
       (SELECT count(*) FROM pg_stat_activity WHERE state = 'active') AS active,
       current_setting('max_connections') AS max_connections,
       current_database() AS current_db,
       pg_size_pretty(pg_database_size(current_database())) AS current_db_size,
       now() AS server_time;
SQL
            db_batch "$i" "$f" "$f.out" "$f.err" vertical 30 && grep -v '^-\[ RECORD' "$f.out" | sed 's/^/  /'
            ;;
        ora)
            # 1) 일반 계정도 조회 가능한 세션 정보
            cat > "$f" <<'SQL'
COLUMN name FORMAT A16
COLUMN value FORMAT A70
SELECT 'db_name' AS name, SYS_CONTEXT('USERENV','DB_NAME') AS value FROM dual
UNION ALL SELECT 'instance_name', SYS_CONTEXT('USERENV','INSTANCE_NAME') FROM dual
UNION ALL SELECT 'service_name', SYS_CONTEXT('USERENV','SERVICE_NAME') FROM dual
UNION ALL SELECT 'container', SYS_CONTEXT('USERENV','CON_NAME') FROM dual
UNION ALL SELECT 'server_host', SYS_CONTEXT('USERENV','SERVER_HOST') FROM dual
UNION ALL SELECT 'session_user', SYS_CONTEXT('USERENV','SESSION_USER') FROM dual
UNION ALL SELECT 'server_time', TO_CHAR(SYSTIMESTAMP, 'YYYY-MM-DD HH24:MI:SS TZH:TZM') FROM dual;
SQL
            db_batch "$i" "$f" "$f.out" "$f.err" table 30 && sed 's/^/    /' "$f.out"
            # 2) v$ 뷰 조회 권한이 있을 때만 (SELECT_CATALOG_ROLE 등)
            cat > "$f" <<'SQL'
COLUMN name FORMAT A16
COLUMN value FORMAT A70
SELECT 'version' AS name, version AS value FROM v$instance
UNION ALL SELECT 'status', status FROM v$instance
UNION ALL SELECT 'startup_time', TO_CHAR(startup_time, 'YYYY-MM-DD HH24:MI:SS') FROM v$instance
UNION ALL SELECT 'uptime_days', TO_CHAR(ROUND(SYSDATE - startup_time, 1)) FROM v$instance
UNION ALL SELECT 'database_role', database_role FROM v$database
UNION ALL SELECT 'open_mode', open_mode FROM v$database
UNION ALL SELECT 'log_mode', log_mode FROM v$database
UNION ALL SELECT 'sessions', TO_CHAR(COUNT(*)) FROM v$session
UNION ALL SELECT 'sessions_limit', value FROM v$parameter WHERE name = 'sessions';
SQL
            if ! db_batch "$i" "$f" "$f.out" "$f.err" table 30; then
                msg_warn "v\$instance/v\$database 조회 권한이 없어 일부 정보를 생략합니다. (SELECT_CATALOG_ROLE 필요)"
                : > "$f.err"
            else
                sed 's/^/    /' "$f.out"
            fi
            ;;
    esac
    [[ -s $f.err ]] && msg_warn "상세 정보 일부 조회 실패: $(first_error "$f.err")"
    rm -f -- "$f" "$f.out" "$f.err"
}

hc_save_csv() {
    local file=$1; shift
    local i tcp login ms msg
    mkdir -p -- "$(dirname -- "$file")" || return 1
    {
        csv_row folder name engine host port env prod tcp login time_ms result
        for i in "$@"; do
            IFS=$'\t' read -r tcp login ms msg <<< "${HC_RES[$i]}"
            csv_row "${C_FOLDER[i]}" "${C_NAME[i]}" "${C_ENGINE[i]}" "${C_HOST[i]}" "${C_PORT[i]}" \
                "${C_ENV[i]}" "${C_PROD[i]}" "$tcp" "$login" "$ms" "$msg"
        done
    } > "$file"
}
