# shellcheck shell=bash
# =============================================================================
#  lib/connect.sh - DB 클라이언트 실행 (대화형 접속 / 비대화형 쿼리 / TCP 검사)
#  비밀번호는 명령행 인자(ps 노출)로 넘기지 않음
#    - MariaDB/MySQL : SESSION_TMP 안의 600 권한 임시 옵션 파일 (--defaults-extra-file)
#    - PostgreSQL    : 해당 psql 프로세스에만 PGPASSWORD 환경변수 전달
# =============================================================================

# engine 에 맞는 mysql 계열 클라이언트 경로
mysql_client() {
    if [[ ${C_ENGINE[$1]} == mariadb ]]; then
        command -v mariadb || command -v mysql
    else
        command -v mysql || command -v mariadb
    fi
}

# ---- MySQL/MariaDB TLS ---------------------------------------------------------
# 클라이언트 실행 파일이 MariaDB 계열인지 MySQL 계열인지 (--version 으로 판별, 캐시)
declare -A MYSQL_FLAVOR_CACHE=()
mysql_flavor() {
    local exe=$1
    if [[ -z ${MYSQL_FLAVOR_CACHE[$exe]+x} ]]; then
        if run_with_timeout 15 "$exe" --version </dev/null 2>&1 | grep -q MariaDB; then
            MYSQL_FLAVOR_CACHE[$exe]=mariadb
        else
            MYSQL_FLAVOR_CACHE[$exe]=mysql
        fi
    fi
    echo "${MYSQL_FLAVOR_CACHE[$exe]}"
}

# TLS 옵션 → SSL_ARGS (커넥션의 ssl_ca/ssl_verify > Settings 순, 클라이언트 종류에 맞는 옵션만)
#   MariaDB 클라이언트 11.4+ 는 서버 인증서 검증이 기본으로 켜져 있어,
#   CA 를 모르는 서버(예: RDS MariaDB 10.x)는 CA 파일 지정 또는 검증 끄기가 필요
#   ※ $(...) 안에서 부르면 캐시가 사라지므로 반드시 단독 호출 후 SSL_ARGS 사용
mysql_ssl_args() {
    local i=$1 exe=$2 ca verify flavor
    SSL_ARGS=()
    ca=${C_SSLCA[i]:-${SET[SSL_CA]}}
    verify=${C_SSLVERIFY[i]:-${SET[SSL_VERIFY]}}
    [[ -n $ca ]] && ca=$(expand_path "$ca")
    mysql_flavor "$exe" >/dev/null          # 현재 셸에서 호출해 캐시를 채움
    flavor=${MYSQL_FLAVOR_CACHE[$exe]}
    if [[ $flavor == mariadb ]]; then
        # 11.4 미만 MariaDB 클라이언트는 --ssl-ca 만으로는 검증하지 않으므로 검증 옵션을 명시
        [[ -n $ca && $verify != off ]] && SSL_ARGS+=("--ssl-ca=$ca" --ssl-verify-server-cert)
        [[ -n $ca && $verify == off ]] && SSL_ARGS+=("--ssl-ca=$ca")
        [[ $verify == off ]] && SSL_ARGS+=(--skip-ssl-verify-server-cert)
    else
        # MySQL 클라이언트는 기본이 PREFERRED(검증 안 함). CA 가 있고 검증 on 일 때만 CA 검증
        if [[ -n $ca ]]; then
            SSL_ARGS+=("--ssl-ca=$ca")
            [[ $verify != off ]] && SSL_ARGS+=(--ssl-mode=VERIFY_CA)
        fi
    fi
    return 0
}

# 비밀번호용 임시 옵션 파일 생성 → 경로 출력
mysql_optfile() {
    local f p
    f=$(mktemp "$SESSION_TMP/my.XXXXXX") || return 1
    p=${1//\\/\\\\}; p=${p//\"/\\\"}
    printf '[client]\npassword="%s"\n' "$p" > "$f"
    echo "$f"
}

conn_extra_opts() {
    CONN_EXTRA=()
    [[ -n ${C_OPTS[$1]} ]] && read -ra CONN_EXTRA <<< "${C_OPTS[$1]}"
}

# ---- Oracle ------------------------------------------------------------------
# 클라이언트: sqlplus 우선, 없으면 SQLcl(sql)
ora_client() { command -v sqlplus || command -v sql; }
ora_client_kind() { if [[ $(basename -- "$1") == sqlplus ]]; then echo sqlplus; else echo sqlcl; fi; }

# 접속 식별자: tns > sid > service_name(database)
ora_connect_string() {
    local i=$1
    if [[ -n ${C_TNS[i]} ]]; then
        printf '%s' "${C_TNS[i]}"
    elif [[ -n ${C_SID[i]} ]]; then
        printf '(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=%s)(PORT=%s))(CONNECT_DATA=(SID=%s)))' "${C_HOST[i]}" "${C_PORT[i]}" "${C_SID[i]}"
    else
        printf '//%s:%s%s' "${C_HOST[i]}" "${C_PORT[i]}" "${C_DB[i]:+/${C_DB[i]}}"
    fi
}

# CONNECT 명령 한 줄 (비밀번호가 없으면 접속 시 클라이언트가 직접 물어봄)
#   비밀번호는 명령행 인자가 아니라 600 권한 스크립트 파일로만 전달
ora_login_line() {
    local i=$1 conn role=""
    conn=$(ora_connect_string "$i")
    [[ -n ${C_ROLE[i]} ]] && role=" AS ${C_ROLE[i]^^}"
    if [[ -n ${C_PASS[i]} ]]; then
        printf 'CONNECT %s/"%s"@%s%s\n' "${C_USER[i]}" "${C_PASS[i]}" "$conn" "$role"
    else
        printf 'CONNECT %s@%s%s\n' "${C_USER[i]}" "$conn" "$role"
    fi
}

# Oracle 용 임시 SQL 파일 (sqlplus 는 확장자가 없으면 .sql 을 붙이므로 .sql 로 생성)
ora_tmpfile() { mktemp_ext "$SESSION_TMP/${1:-ora}" .sql; }

# sqlplus 는 마지막 문장에 종결자가 없으면 실행하지 않으므로 보정한 사본 생성
#   - 마지막 줄이 '/'                      → 그대로
#   - PL/SQL 블록(BEGIN/DECLARE/CREATE PROCEDURE 등) 이 있고 마지막이 ';' → '/' 추가
#   - 마지막 줄이 ';' 로 끝남               → 그대로
#   - 그 외                                → '/' 추가 (버퍼 실행)
#   $1=원본 $2=사본
ora_normalize_sql() {
    local src=$1 dst=$2 last
    cp -- "$src" "$dst" || return 1
    [[ -n $(tail -c1 -- "$dst") ]] && echo >> "$dst"
    last=$(grep -v '^[[:space:]]*$' -- "$dst" | grep -v '^[[:space:]]*--' | tail -n1)
    last=$(trim "$last")
    [[ -z $last || $last == "/" ]] && return 0
    if grep -qiE '^[[:space:]]*(declare|begin|create([[:space:]]+or[[:space:]]+replace)?[[:space:]]+(editionable[[:space:]]+|noneditionable[[:space:]]+)?(procedure|function|package|trigger|type))\b' -- "$dst"; then
        [[ $last == *";" ]] && echo "/" >> "$dst" || printf ';\n/\n' >> "$dst"
    elif [[ $last != *";" ]]; then
        echo "/" >> "$dst"     # 버퍼에 남은 마지막 문장 실행
    fi
}

# 클라이언트 프롬프트에 커넥션명 / [PROD] 표시 → PROMPT_ARGS
client_prompt_args() {
    local i=$1 fam=$2 name=${C_NAME[$1]}
    PROMPT_ARGS=()
    [[ ${SET[SET_PROMPT]} == on ]] || return 0
    case $fam in
        mysql)
            local tag=""
            ((C_PROD[i])) && tag="[PROD] "
            PROMPT_ARGS=("--prompt=${tag}(${name}) \\u [\\d]> ")
            ;;
        pg)
            local p1="(${name}) %n@%/%R%# "
            ((C_PROD[i])) && p1="%[%033[1;97;41m%][PROD]%[%033[0m%] ${p1}"
            PROMPT_ARGS=(-v "PROMPT1=${p1}")
            ;;
    esac
}

# 운영 DB 접속 전 경고/확인. 진행하면 0, 취소하면 1
prod_guard() {
    local i=$1
    ((C_PROD[i])) || return 0
    echo
    printf '  %s  !!!  운영(PROD) DB 입니다  !!!  %s\n' "$C_ALERT" "$C_RST"
    printf '  %s%s / %s%s  (%s)\n' "$C_B" "${C_FOLDER[i]}" "${C_NAME[i]}" "$C_RST" "$(conn_desc "$i")"
    echo
    case ${SET[PROD_CONFIRM]} in
        off)  return 0 ;;
        name) ask "접속하려면 커넥션 이름(${C_NAME[i]})을 입력하세요: "
              [[ $REPLY == "${C_NAME[i]}" ]] && return 0 ;;
        *)    ask "접속하려면 'yes' 를 입력하세요: "
              [[ ${REPLY,,} == yes ]] && return 0 ;;
    esac
    msg_warn "접속을 취소했습니다."
    return 1
}

# 대화형 접속
connect_db() {
    local i=$1
    local name=${C_NAME[i]} engine=${C_ENGINE[i]} host=${C_HOST[i]} port=${C_PORT[i]}
    local user=${C_USER[i]} pass=${C_PASS[i]} db=${C_DB[i]}
    local fam rc
    fam=$(engine_family "$engine")

    prod_guard "$i" || return 1
    conn_extra_opts "$i"
    client_prompt_args "$i" "$fam"

    echo
    msg_info "접속: ${C_B}${C_FOLDER[i]}/${name}${C_RST}  (${engine}) $(conn_desc "$i")"
    echo "${C_DIM}------------------------------------------------------------${C_RST}"

    case $fam in
        mysql)
            local client
            client=$(mysql_client "$i") || {
                msg_err "mysql/mariadb 클라이언트를 찾을 수 없습니다. (예: dnf install mariadb / apt install mariadb-client)"
                return 127
            }
            local -a args=()
            local optf=""
            if [[ -n $pass ]]; then
                optf=$(mysql_optfile "$pass") || { msg_err "임시 파일 생성 실패"; return 1; }
                args+=(--defaults-extra-file="$optf")   # 반드시 첫 번째 옵션
            fi
            args+=(-h "$host" -P "$port" -u "$user")
            mysql_ssl_args "$i" "$client"; args+=("${SSL_ARGS[@]}")
            [[ -z $pass ]] && args+=(-p)                 # 비밀번호 미설정 → 직접 입력
            args+=("${PROMPT_ARGS[@]}" "${CONN_EXTRA[@]}")
            [[ -n $db ]] && args+=("$db")
            run_client "$i" "$fam" -- "$client" "${args[@]}"
            rc=$?
            [[ -n $optf ]] && rm -f -- "$optf"
            ;;
        pg)
            command -v psql >/dev/null 2>&1 || {
                msg_err "psql 클라이언트를 찾을 수 없습니다. (예: dnf install postgresql / apt install postgresql-client)"
                return 127
            }
            local -a args=(-h "$host" -p "$port" -U "$user")
            [[ -n $db ]] && args+=(-d "$db")
            args+=("${PROMPT_ARGS[@]}" "${CONN_EXTRA[@]}")
            if [[ -n $pass ]]; then
                run_client "$i" "$fam" "PGPASSWORD=$pass" -- psql "${args[@]}"
            else
                run_client "$i" "$fam" -- psql -W "${args[@]}"
            fi
            rc=$?
            ;;
        ora)
            local client script
            client=$(ora_client) || {
                msg_err "sqlplus 또는 sql(SQLcl) 을 찾을 수 없습니다. (Oracle Instant Client basic + sqlplus 설치)"
                return 127
            }
            script=$(ora_tmpfile login) || { msg_err "임시 파일 생성 실패"; return 1; }
            {
                ora_login_line "$i"
                # 접속 직후 스크립트 자신을 삭제 (비밀번호가 담긴 파일을 세션 동안 남기지 않음)
                printf 'HOST rm -f "%s"\n' "$script"
                if [[ ${SET[SET_PROMPT]} == on ]]; then
                    local tag=""
                    ((C_PROD[i])) && tag="[PROD] "
                    printf 'SET SQLPROMPT "%s(%s) _USER@_CONNECT_IDENTIFIER> "\n' "$tag" "$name"
                fi
            } > "$script"
            run_client "$i" "$fam" -- "$client" "${CONN_EXTRA[@]}" /nolog @"$script"
            rc=$?
            rm -f -- "$script"
            ;;
        *)
            msg_err "지원하지 않는 engine: $engine"
            return 1
            ;;
    esac

    echo "${C_DIM}------------------------------------------------------------${C_RST}"
    history_add "$i" "$rc"
    if ((rc == 0)); then
        msg_ok "접속 종료: $name"
    else
        msg_err "접속 실패 또는 비정상 종료 (exit code $rc): $name"
        [[ $fam == mysql ]] && echo "${C_DIM}        TLS 인증서 오류라면 99) Settings → 22) SSL CA 파일 지정 또는 23) 인증서 검증 끄기${C_RST}"
    fi
    return "$rc"
}

# 비밀번호가 비어 있으면 (터미널일 때) 입력받아 이번 세션 메모리에만 보관
ensure_password() {
    local i=$1 pw
    [[ -n ${C_PASS[i]} ]] && return 0
    [[ -t 0 ]] || return 1
    read -rsp "  ${C_FOLDER[i]}/${C_NAME[i]} (${C_USER[i]}) 비밀번호 입력 (건너뛰기: 엔터): " pw || { echo; return 1; }
    echo
    [[ -n $pw ]] || return 1
    C_PASS[i]=$pw
}

ensure_passwords() {
    local i
    for i in "$@"; do ensure_password "$i"; done
}

# 대상 중 운영 DB 가 있으면 경고 박스와 목록 출력 (있으면 0)
prod_banner() {
    local i found=0
    for i in "$@"; do ((C_PROD[i])) && { found=1; break; }; done
    ((found)) || return 1
    echo
    alert_banner "운영(PROD) DB 가 포함되어 있습니다"
    for i in "$@"; do
        ((C_PROD[i])) && printf '    %s- %s/%s%s  (%s)\n' "$C_RED$C_B" "${C_FOLDER[i]}" "${C_NAME[i]}" "$C_RST" "$(conn_desc "$i")"
    done
    echo
    return 0
}

# 비대화형 실행 (SQL 파일을 실행해 결과를 파일로 저장)
#   db_batch <idx> <sql파일> <출력파일> <에러파일> <형식> [전체 제한시간(초, 0=무제한)] [접속 제한시간(초)]
#   형식: table(표) | log(표 + 실행한 SQL/영향받은 행 수) | tsv(헤더 포함) | raw(헤더 없음 TSV) | vertical(세로)
#   반환값 = 클라이언트 종료코드 (124 = 제한시간 초과)
db_batch() {
    local i=$1 sqlf=$2 outf=$3 errf=$4 fmt=$5 to=${6:-0} ct=${7:-${SET[HC_TIMEOUT]}}
    local fam rc
    fam=$(engine_family "${C_ENGINE[i]}")
    conn_extra_opts "$i"
    case $fam in
        mysql)
            local client optf=""
            client=$(mysql_client "$i") || { echo "mysql/mariadb 클라이언트를 찾을 수 없습니다." > "$errf"; : > "$outf"; return 127; }
            local -a a=()
            if [[ -n ${C_PASS[i]} ]]; then
                optf=$(mysql_optfile "${C_PASS[i]}") || return 1
                a+=(--defaults-extra-file="$optf")
            fi
            a+=(-h "${C_HOST[i]}" -P "${C_PORT[i]}" -u "${C_USER[i]}" --connect-timeout="$ct")
            mysql_ssl_args "$i" "$client"; a+=("${SSL_ARGS[@]}")
            case $fmt in
                table)    a+=(-t) ;;
                log)      a+=(-t -vvv) ;;
                tsv)      a+=(-B) ;;
                raw)      a+=(-B -N) ;;
                vertical) a+=(-E) ;;
            esac
            a+=("${CONN_EXTRA[@]}")
            [[ -n ${C_DB[i]} ]] && a+=("${C_DB[i]}")
            run_with_timeout "$to" "$client" "${a[@]}" <"$sqlf" >"$outf" 2>"$errf"
            rc=$?
            [[ -n $optf ]] && rm -f -- "$optf"
            ;;
        pg)
            command -v psql >/dev/null 2>&1 || { echo "psql 클라이언트를 찾을 수 없습니다." > "$errf"; : > "$outf"; return 127; }
            local -a a=(-X -w -v ON_ERROR_STOP=1 -h "${C_HOST[i]}" -p "${C_PORT[i]}" -U "${C_USER[i]}")
            [[ -n ${C_DB[i]} ]] && a+=(-d "${C_DB[i]}")
            case $fmt in
                table)    a+=(-q) ;;
                log)      a+=(-e) ;;
                tsv)      a+=(-q -A -F $'\t' -P footer=off) ;;
                raw)      a+=(-q -A -t -F $'\t') ;;
                vertical) a+=(-q -x) ;;
            esac
            a+=("${CONN_EXTRA[@]}" -f "$sqlf")
            (
                [[ -n ${C_PASS[i]} ]] && export PGPASSWORD="${C_PASS[i]}"
                export PGCONNECT_TIMEOUT="$ct"
                run_with_timeout "$to" psql "${a[@]}" </dev/null >"$outf" 2>"$errf"
            )
            rc=$?
            ;;
        ora)
            local client kind wrapper
            client=$(ora_client) || { echo "sqlplus 또는 sql(SQLcl) 을 찾을 수 없습니다." > "$errf"; : > "$outf"; return 127; }
            if [[ -z ${C_PASS[i]} ]]; then echo "password 미설정" > "$errf"; : > "$outf"; return 1; fi
            kind=$(ora_client_kind "$client")
            wrapper=$(ora_tmpfile batch) || return 1
            local body
            body=$(ora_tmpfile body) || return 1
            ora_normalize_sql "$sqlf" "$body"
            {
                # 에러 시 즉시 종료 + ROLLBACK, 모두 성공하면 마지막에 COMMIT (하나의 트랜잭션처럼 동작)
                echo "WHENEVER OSERROR EXIT FAILURE ROLLBACK"
                echo "WHENEVER SQLERROR EXIT FAILURE ROLLBACK"
                ora_login_line "$i"
                echo "SET DEFINE OFF VERIFY OFF SQLBLANKLINES ON TAB OFF TRIMOUT ON TRIMSPOOL ON"
                echo "SET LINESIZE 32767 PAGESIZE 50000 LONG 2000000 LONGCHUNKSIZE 2000000"
                case $fmt in
                    table|vertical) echo "SET FEEDBACK ON HEADING ON" ;;
                    log)            echo "SET FEEDBACK ON HEADING ON ECHO ON" ;;
                    tsv)            echo "SET FEEDBACK OFF HEADING ON"
                                    if [[ $kind == sqlcl ]]; then echo "SET SQLFORMAT csv"
                                    else echo "SET MARKUP CSV ON QUOTE ON"; fi ;;
                    raw)            echo "SET PAGESIZE 0 FEEDBACK OFF HEADING OFF" ;;
                esac
                printf '@"%s"\n' "$body"
                echo "EXIT SUCCESS COMMIT"
            } > "$wrapper"
            run_with_timeout "$to" "$client" -S /nolog @"$wrapper" </dev/null >"$outf" 2>"$errf"
            rc=$?
            rm -f -- "$wrapper" "$body"
            # sqlplus 는 에러를 stdout 으로 출력 → 에러 파일로 복사
            grep -E '^(ORA|SP2|TNS|PLS)-[0-9]+' -- "$outf" >> "$errf" 2>/dev/null
            ;;
        *)
            echo "지원하지 않는 engine: ${C_ENGINE[i]}" > "$errf"; : > "$outf"; return 1 ;;
    esac
    return "$rc"
}

# 에러 파일에서 대표 메시지 한 줄 추출
first_error() {
    local m
    m=$(grep -v '^[[:space:]]*$' -- "$1" 2>/dev/null | grep -vi 'warning' | head -n1)
    [[ -z $m ]] && m=$(grep -v '^[[:space:]]*$' -- "$1" 2>/dev/null | head -n1)
    printf '%s' "${m//$'\t'/ }"
}

# 짧은 쿼리 실행 → Q_OUT(결과, 헤더 없음), Q_ERR, 반환값 = 종료코드
db_query() {
    local i=$1 sql=$2 to=${3:-${SET[HC_TIMEOUT]}} f rc
    f=$(mktemp_ext "$SESSION_TMP/q" .sql) || return 1
    printf '%s\n' "$sql" > "$f"
    db_batch "$i" "$f" "$f.out" "$f.err" raw $((to + 5)) "$to"
    rc=$?
    Q_OUT=$(<"$f.out"); Q_ERR=$(<"$f.err")
    rm -f -- "$f" "$f.out" "$f.err"
    return "$rc"
}

# TCP 포트 연결 가능 여부
tcp_check() {
    local host=$1 port=$2 to=$3
    run_with_timeout "$to" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$host" "$port" 2>/dev/null
}
