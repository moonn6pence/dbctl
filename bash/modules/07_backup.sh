# shellcheck shell=bash
# =============================================================================
#  modules/07_backup.sh - 7) Backup : mariadb-dump/mysqldump, pg_dump 로 덤프 백업
#
#  저장 경로: <BACKUP_DIR>/<폴더>/<커넥션>/<커넥션>__<DB>__<시각>[__schema].<확장자>
#    - MariaDB/MySQL : .sql.gz (압축 설정에 따라 .sql.zst / .sql)
#                      DB 미지정 시 --all-databases (파일명 DB 자리에 ALL)
#    - PostgreSQL    : custom 형식 .dump (pg_restore 용, 자체 압축) 또는 plain .sql.gz
#                      DB 마다 파일 1개. DB 미지정이면 백업하지 않음
#    - Oracle        : 방식 선택 (Settings 의 기본값 또는 메뉴에서 선택)
#        ddl   : DBMS_METADATA 로 스키마 DDL 을 로컬 .sql.gz 로 저장 (데이터 제외)
#        expdp : Data Pump 실행. 덤프 파일은 DB 서버의 DIRECTORY(기본 DATA_PUMP_DIR)에 생성,
#                로컬에는 expdp 실행 로그만 저장
#        both  : 둘 다
#      스키마: 직접 입력 > conf 의 schema > 접속 계정
#  대상은 한 대씩 순차 실행 (DB 부하/대역폭 고려)
# =============================================================================

register_menu 7 "Backup (덤프 백업)" mod_backup

BK_FAILS=0
BK_ORA_METHOD=""   # 이번 실행에서 고른 Oracle 백업 방식 (비우면 설정값)
BK_SKIP=200   # backup_one: 실행하지 않고 건너뜀

mysql_dump_client() {
    if [[ ${C_ENGINE[$1]} == mariadb ]]; then
        command -v mariadb-dump || command -v mysqldump
    else
        command -v mysqldump || command -v mariadb-dump
    fi
}

# 압축 명령 → COMP(배열), COMP_EXT
backup_compressor() {
    case ${SET[BACKUP_COMPRESS]} in
        none) COMP=(cat); COMP_EXT=""; return ;;
        zstd) if command -v zstd >/dev/null 2>&1; then COMP=(zstd -q -c -T0); COMP_EXT=".zst"; return; fi ;;
    esac
    COMP=(gzip -c); COMP_EXT=".gz"
}

backup_prune() {
    local dir=$1 days=${SET[BACKUP_KEEP_DAYS]} n
    ((days > 0)) || return 0
    n=$(find "$dir" -maxdepth 1 -type f \( -name '*.sql*' -o -name '*.dump' \) -mtime +"$days" -print -delete 2>/dev/null | wc -l)
    ((n > 0)) && printf '        %s보관기간(%s일) 지난 백업 %d개 삭제%s\n' "$C_DIM" "$days" "$n" "$C_RST"
}

# Oracle 스키마 DDL 추출 SQL
ora_ddl_sql() {
    local owner=$1
    cat <<SQL
BEGIN
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'SQLTERMINATOR', TRUE);
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'PRETTY', TRUE);
    DBMS_METADATA.SET_TRANSFORM_PARAM(DBMS_METADATA.SESSION_TRANSFORM, 'STORAGE', FALSE);
END;
/
SELECT ddl FROM (
    SELECT CASE o.object_type
               WHEN 'SEQUENCE' THEN 1 WHEN 'TYPE' THEN 2 WHEN 'TABLE' THEN 3 WHEN 'VIEW' THEN 5
               WHEN 'MATERIALIZED VIEW' THEN 6 WHEN 'FUNCTION' THEN 7 WHEN 'PROCEDURE' THEN 8
               WHEN 'PACKAGE' THEN 9 WHEN 'TRIGGER' THEN 10 ELSE 11 END AS ord,
           o.object_name,
           TO_CLOB(CHR(10) || '-- ' || o.object_type || ' ' || o.owner || '.' || o.object_name || CHR(10))
             || DBMS_METADATA.GET_DDL(REPLACE(o.object_type, ' ', '_'), o.object_name, o.owner) AS ddl
    FROM all_objects o
    WHERE o.owner = '${owner}'
      AND o.object_type IN ('SEQUENCE', 'TYPE', 'TABLE', 'VIEW', 'MATERIALIZED VIEW',
                            'FUNCTION', 'PROCEDURE', 'PACKAGE', 'TRIGGER', 'SYNONYM')
      AND o.generated = 'N' AND o.secondary = 'N'
      AND o.object_name NOT LIKE 'BIN\$%'
      AND NOT (o.object_type = 'TABLE' AND EXISTS
               (SELECT 1 FROM all_mviews m WHERE m.owner = o.owner AND m.mview_name = o.object_name))
    UNION ALL
    -- 제약조건(PK/UK)에 딸리지 않은 일반 인덱스
    SELECT 4, i.index_name,
           TO_CLOB(CHR(10) || '-- INDEX ' || i.owner || '.' || i.index_name || CHR(10))
             || DBMS_METADATA.GET_DDL('INDEX', i.index_name, i.owner)
    FROM all_indexes i
    WHERE i.owner = '${owner}'
      AND i.index_type NOT IN ('LOB', 'IOT - TOP', 'CLUSTER')
      AND i.generated = 'N'
      AND NOT EXISTS (SELECT 1 FROM all_constraints c
                      WHERE c.owner = i.owner AND c.index_name = i.index_name)
)
ORDER BY ord, object_name;
SQL
}

# Oracle Data Pump 실행 → BK_FILES 에 로그 추가, BK_NOTES 에 서버 덤프 위치, ORA_EXPDP_MSG
#   $1=인덱스 $2=스키마만(0/1) $3=로컬 디렉터리 $4=파일명 접두어 $5=시각 $6...=스키마
ora_expdp() {
    local i=$1 schema=$2 dir=$3 name=$4 ts=$5; shift 5
    local -a schemas=("$@")
    local parfile base log erc
    ORA_EXPDP_MSG=""
    command -v expdp >/dev/null 2>&1 || { ORA_EXPDP_MSG="expdp 를 찾을 수 없습니다 (Instant Client Tools 패키지 필요)"; return 127; }
    [[ -n ${C_ROLE[i]} ]] && { ORA_EXPDP_MSG="role(${C_ROLE[i]}) 이 지정된 커넥션은 expdp 를 지원하지 않습니다"; return 1; }
    base=$(safe_name "${name}_$(IFS=_; echo "${schemas[*]}")_${ts}")
    ((schema)) && base+="_meta"
    log="$dir/${base}__expdp.log"
    parfile=$(mktemp "$SESSION_TMP/par.XXXXXX") || return 1
    {
        # 비밀번호는 parfile(600)로만 전달 → ps 에 노출되지 않음
        printf 'USERID=%s/"%s"@%s\n' "${C_USER[i]}" "${C_PASS[i]}" "$(ora_connect_string "$i")"
        echo "DIRECTORY=${SET[ORA_DP_DIR]}"
        echo "DUMPFILE=${base}.dmp"
        echo "LOGFILE=${base}.log"
        echo "SCHEMAS=$(IFS=,; echo "${schemas[*]}")"
        echo "FLASHBACK_TIME=SYSTIMESTAMP"
        ((schema)) && echo "CONTENT=METADATA_ONLY"
        local opt
        for opt in ${SET[EXPDP_OPTS]}; do echo "$opt"; done
    } > "$parfile"
    (umask 077; expdp parfile="$parfile" </dev/null > "$log" 2>&1)
    erc=$?
    rm -f -- "$parfile"
    BK_FILES+=("$log")
    case $erc in
        0) BK_NOTES+=("서버 DIRECTORY ${SET[ORA_DP_DIR]}: ${base}.dmp, ${base}.log")
           return 0 ;;
        5) BK_NOTES+=("서버 DIRECTORY ${SET[ORA_DP_DIR]}: ${base}.dmp (오류 포함)")
           ORA_EXPDP_MSG="완료됐지만 오류가 있습니다 (로그 확인: $log)"
           return 5 ;;
        *) ORA_EXPDP_MSG=$(grep -E '^(ORA|UDE|UDI)-[0-9]+' "$log" | head -n1)
           [[ -z $ORA_EXPDP_MSG ]] && ORA_EXPDP_MSG="exit code $erc (로그: $log)"
           return "$erc" ;;
    esac
}

# 백업 1건 → BK_FILES(생성 파일), BK_MSG(실패 사유), 반환값 0=성공
#   $1=인덱스 $2=스키마만(0/1) $3=DB 목록(공백 구분, 비우면 conf 값)
backup_one() {
    local i=$1 schema=$2 dbs_in=$3
    local fam ts root dir name suffix="" errf rc=0 tmp file
    BK_FILES=(); BK_MSG=""; BK_NOTES=()
    fam=$(engine_family "${C_ENGINE[i]}")
    ts=$(date +%Y%m%d_%H%M%S)
    name=$(safe_name "${C_NAME[i]}")
    ((schema)) && suffix="__schema"
    local -a dbs=()
    read -ra dbs <<< "${dbs_in:-${C_DB[i]}}"

    if [[ -z ${C_PASS[i]} ]]; then BK_MSG="password 미입력"; return "$BK_SKIP"; fi
    root=$(expand_path "${SET[BACKUP_DIR]}")
    dir="$root/$(safe_name "${C_FOLDER[i]}")/$name"
    (umask 077; mkdir -p -- "$dir") || { BK_MSG="디렉터리 생성 실패: $dir"; return 1; }
    errf=$(mktemp "$SESSION_TMP/bkerr.XXXXXX") || return 1
    conn_extra_opts "$i"
    backup_compressor

    case $fam in
        mysql)
            local dump optf label
            dump=$(mysql_dump_client "$i") || { BK_MSG="mariadb-dump/mysqldump 를 찾을 수 없습니다"; return 127; }
            optf=$(mysql_optfile "${C_PASS[i]}") || return 1
            local -a a=(--defaults-extra-file="$optf" -h "${C_HOST[i]}" -P "${C_PORT[i]}" -u "${C_USER[i]}")
            mysql_ssl_args "$i" "$dump"; a+=("${SSL_ARGS[@]}")
            local -a o=(); read -ra o <<< "${SET[BACKUP_MYSQL_OPTS]}"
            a+=("${o[@]}")
            # MySQL 8 의 mysqldump 로 MariaDB 를 덤프할 때 발생하는 column_statistics 오류 방지
            if [[ ${C_ENGINE[i]} == mariadb ]] && "$dump" --help 2>/dev/null | grep -q -- '--column-statistics'; then
                a+=(--column-statistics=0)
            fi
            ((schema)) && a+=(--no-data)
            a+=("${CONN_EXTRA[@]}")
            if ((${#dbs[@]})); then
                a+=(--databases "${dbs[@]}")
                label=$(IFS=+; echo "${dbs[*]}")
            else
                a+=(--all-databases)
                label=ALL
            fi
            file="$dir/${name}__$(safe_name "$label")__${ts}${suffix}.sql${COMP_EXT}"
            tmp="$file.part"
            (
                umask 077
                "$dump" "${a[@]}" 2>"$errf" | "${COMP[@]}" > "$tmp"
                s=("${PIPESTATUS[@]}")
                ((s[0] != 0)) && exit "${s[0]}"
                exit "${s[1]}"
            )
            rc=$?
            rm -f -- "$optf"
            if ((rc == 0)); then mv -f -- "$tmp" "$file"; BK_FILES+=("$file")
            else rm -f -- "$tmp"; BK_MSG=$(first_error "$errf"); [[ -z $BK_MSG ]] && BK_MSG="exit code $rc"; fi
            ;;
        pg)
            command -v pg_dump >/dev/null 2>&1 || { BK_MSG="pg_dump 를 찾을 수 없습니다"; return 127; }
            if ((${#dbs[@]} == 0)); then BK_MSG="database 미지정 (conf 에 database 를 지정하거나 직접 입력)"; return "$BK_SKIP"; fi
            local db one
            local -a o=(); read -ra o <<< "${SET[BACKUP_PG_OPTS]}"
            for db in "${dbs[@]}"; do
                local -a a=(-h "${C_HOST[i]}" -p "${C_PORT[i]}" -U "${C_USER[i]}" -w -d "$db" "${o[@]}" "${CONN_EXTRA[@]}")
                ((schema)) && a+=(--schema-only)
                if [[ ${SET[BACKUP_PG_FORMAT]} == custom ]]; then
                    file="$dir/${name}__$(safe_name "$db")__${ts}${suffix}.dump"
                    tmp="$file.part"
                    (
                        umask 077
                        export PGPASSWORD="${C_PASS[i]}" PGCONNECT_TIMEOUT="${SET[HC_TIMEOUT]}"
                        pg_dump -Fc "${a[@]}" -f "$tmp" 2>"$errf"
                    )
                    one=$?
                else
                    file="$dir/${name}__$(safe_name "$db")__${ts}${suffix}.sql${COMP_EXT}"
                    tmp="$file.part"
                    (
                        umask 077
                        export PGPASSWORD="${C_PASS[i]}" PGCONNECT_TIMEOUT="${SET[HC_TIMEOUT]}"
                        pg_dump "${a[@]}" 2>"$errf" | "${COMP[@]}" > "$tmp"
                        s=("${PIPESTATUS[@]}")
                        ((s[0] != 0)) && exit "${s[0]}"
                        exit "${s[1]}"
                    )
                    one=$?
                fi
                if ((one == 0)); then
                    mv -f -- "$tmp" "$file"; BK_FILES+=("$file")
                else
                    rm -f -- "$tmp"; rc=$one
                    BK_MSG+="[$db] $(first_error "$errf") "
                fi
            done
            BK_MSG=$(trim "$BK_MSG")
            ((rc != 0)) && [[ -z $BK_MSG ]] && BK_MSG="exit code $rc"
            ;;
        ora)
            local method s one ddlsql out
            local -a schemas=()
            local raw_s=${dbs_in:-${C_SCHEMA[i]:-${C_USER[i]}}}
            read -ra schemas <<< "${raw_s//,/ }"
            for s in "${!schemas[@]}"; do schemas[s]=${schemas[s]^^}; done
            for s in "${schemas[@]}"; do
                if [[ ! $s =~ ^[A-Z][A-Z0-9_\$#]*$ ]]; then BK_MSG="스키마 이름이 올바르지 않습니다: $s"; rm -f -- "$errf"; return 1; fi
            done
            method=${BK_ORA_METHOD:-${SET[BACKUP_ORA_METHOD]}}
            if [[ $method == ddl || $method == both ]]; then
                for s in "${schemas[@]}"; do
                    ddlsql=$(ora_tmpfile ddl) || return 1
                    out="$ddlsql.out"
                    ora_ddl_sql "$s" > "$ddlsql"
                    file="$dir/${name}__${s}__${ts}__ddl.sql${COMP_EXT}"
                    tmp="$file.part"
                    : > "$errf"
                    db_batch "$i" "$ddlsql" "$out" "$errf" raw 0; one=$?
                    if ((one == 0)) && (umask 077; "${COMP[@]}" < "$out" > "$tmp"); then
                        mv -f -- "$tmp" "$file"; BK_FILES+=("$file")
                        grep -q '[^[:space:]]' "$out" || BK_NOTES+=("[$s] 추출된 객체가 없습니다 (스키마명/권한 확인)")
                    else
                        rm -f -- "$tmp"; ((one == 0)) && one=1; rc=$one
                        BK_MSG+="[$s DDL] $(first_error "$errf") "
                    fi
                    rm -f -- "$ddlsql" "$out"
                done
            fi
            if [[ $method == expdp || $method == both ]]; then
                ora_expdp "$i" "$schema" "$dir" "$name" "$ts" "${schemas[@]}"; one=$?
                if ((one != 0)); then rc=$one; BK_MSG+="[expdp] $ORA_EXPDP_MSG "; fi
            fi
            BK_MSG=$(trim "$BK_MSG")
            ((rc != 0)) && [[ -z $BK_MSG ]] && BK_MSG="exit code $rc"
            ;;
    esac
    rm -f -- "$errf"
    BK_DIR=$dir
    return "$rc"
}

# 대상 순차 백업 + 결과 출력 → BK_FAILS
backup_run() {
    local schema=$1 dbs=$2; shift 2
    local i k=0 total=$# t0 rc f size
    BK_FAILS=0
    for i in "$@"; do
        ((k++))
        printf '  [%d/%d] %s%s/%s%s ... ' "$k" "$total" "$C_B" "${C_FOLDER[i]}" "${C_NAME[i]}" "$C_RST"
        t0=$(date +%s)
        backup_one "$i" "$schema" "$dbs"; rc=$?
        if ((rc == 0)); then
            printf '%s (%s)\n' "$(status_color OK OK)" "$(fmt_duration $(($(date +%s) - t0)))"
            for f in "${BK_FILES[@]}"; do
                size=$(stat -c %s -- "$f" 2>/dev/null || echo 0)
                printf '        %s  %s%s%s\n' "$f" "$C_DIM" "$(human_size "$size")" "$C_RST"
            done
            for f in "${BK_NOTES[@]}"; do printf '        %s* %s%s\n' "$C_CYN" "$f" "$C_RST"; done
            backup_prune "$BK_DIR"
        elif ((rc == BK_SKIP)); then
            printf '%s  %s\n' "$(status_color SKIP SKIP)" "$BK_MSG"
            ((BK_FAILS++))
        else
            printf '%s  %s\n' "$(status_color FAIL FAIL)" "$BK_MSG"
            for f in "${BK_FILES[@]}"; do printf '        (생성) %s\n' "$f"; done
            for f in "${BK_NOTES[@]}"; do printf '        %s* %s%s\n' "$C_CYN" "$f" "$C_RST"; done
            ((BK_FAILS++))
        fi
    done
    echo
    printf '  합계 %d  |  %s  |  %s\n' "$total" "$(status_color OK "성공 $((total - BK_FAILS))")" "$(status_color FAIL "실패/생략 $BK_FAILS")"
}

mod_backup() {
    load_conf_or_warn "Backup" || return
    while ui_pick_targets "Backup"; do
        backup_flow "${TARGET_IDX[@]}"
    done
}

backup_flow() {
    local -a targets=("$@")
    local schema=0 dbs=""
    print_header "Backup > $TARGET_LABEL"
    ui_print_targets "${targets[@]}"
    echo
    backup_compressor
    echo "  저장 위치   : $(expand_path "${SET[BACKUP_DIR]}")/<폴더>/<커넥션>/"
    local comp_note=${SET[BACKUP_COMPRESS]}
    [[ $comp_note == zstd && $COMP_EXT != .zst ]] && comp_note="zstd (미설치 → gzip 사용)"
    echo "  압축        : ${comp_note}   PG 형식: ${SET[BACKUP_PG_FORMAT]}   보관기간: $( ((SET[BACKUP_KEEP_DAYS] > 0)) && echo "${SET[BACKUP_KEEP_DAYS]}일" || echo '무제한')"
    echo "  MySQL 옵션  : ${SET[BACKUP_MYSQL_OPTS]}"
    [[ -n ${SET[BACKUP_PG_OPTS]} ]] && echo "  PG 옵션     : ${SET[BACKUP_PG_OPTS]}"
    echo "  ${C_DIM}(99) Settings 에서 변경)${C_RST}"
    echo

    if ((${#targets[@]} == 1)); then
        local i=${targets[0]} hint
        if [[ $(engine_family "${C_ENGINE[i]}") == ora ]]; then
            hint="${C_SCHEMA[i]:-${C_USER[i]^^}}"
            ask "백업할 스키마 (공백으로 여러 개, 엔터: $hint): "
        else
            if [[ -n ${C_DB[i]} ]]; then hint="conf 값: ${C_DB[i]}"
            elif [[ $(engine_family "${C_ENGINE[i]}") == mysql ]]; then hint="conf 미지정 → 전체 DB"
            else hint="conf 미지정 → 반드시 입력"; fi
            ask "백업할 DB (공백으로 여러 개, 엔터: $hint): "
        fi
        dbs=$REPLY
    fi

    BK_ORA_METHOD=""
    local t has_ora=0
    for t in "${targets[@]}"; do [[ $(engine_family "${C_ENGINE[t]}") == ora ]] && has_ora=1; done
    if ((has_ora)); then
        echo "  ${C_B}Oracle 백업 방식${C_RST} (기본: ${SET[BACKUP_ORA_METHOD]})"
        menu_item 1 "DDL 추출   - 스키마 정의를 로컬 .sql 로 저장 (데이터 제외)"
        menu_item 2 "expdp      - 서버 DIRECTORY(${SET[ORA_DP_DIR]})에 덤프 생성, 로컬엔 로그만"
        menu_item 3 "둘 다"
        ask "선택 (엔터: 기본값): "
        case $REPLY in
            1) BK_ORA_METHOD=ddl ;;
            2) BK_ORA_METHOD=expdp ;;
            3) BK_ORA_METHOD=both ;;
        esac
        echo
    fi

    menu_item 1 "스키마 + 데이터 [기본]"
    menu_item 2 "스키마만 (테이블/뷰/프로시저 정의, Oracle expdp 는 METADATA_ONLY)"
    ask "백업 종류 (엔터: 1): "
    [[ $REPLY == 2 ]] && schema=1

    if prod_banner "${targets[@]}"; then
        echo "    백업은 조회 작업이지만 대용량 DB 는 I/O 부하가 생길 수 있습니다."
        echo
    fi
    confirm "${#targets[@]}개 대상 백업을 시작할까요?" || { msg_info "취소했습니다."; pause; return; }
    echo
    ensure_passwords "${targets[@]}"
    echo
    backup_run "$schema" "$dbs" "${targets[@]}"
    echo
    pause
}
