# shellcheck shell=bash
# =============================================================================
#  lib/config.sh - 도구 설정(rc) 및 DB 접속정보(conf) 로드/검색
# =============================================================================

APP_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dbctl"
RC_FILE="$APP_DIR/dbctl.rc"
DEFAULT_CONF="$APP_DIR/db.conf"

# ---- 도구 설정 (dbctl.rc) ---------------------------------------------------
SETTING_KEYS=(CONF_FILE USE_FZF PROD_CONFIRM PROD_PATTERN SET_PROMPT HC_PARALLEL HC_TIMEOUT RECENT_SIZE
              SQL_TIMEOUT BACKUP_DIR BACKUP_COMPRESS BACKUP_PG_FORMAT BACKUP_MYSQL_OPTS BACKUP_PG_OPTS BACKUP_KEEP_DAYS
              BACKUP_ORA_METHOD ORA_DP_DIR EXPDP_OPTS SSL_CA SSL_VERIFY SQL_DIR
              QUERY_PANEL QUERY_SEND QUERY_PANEL_WIDTH)
declare -A SET=(
    [CONF_FILE]=""                                  # 비어 있으면 DEFAULT_CONF
    [USE_FZF]="auto"                                # auto | on | off
    [PROD_CONFIRM]="yes"                            # yes(yes 입력) | name(커넥션명 입력) | off
    [PROD_PATTERN]="^(prod|prd|production|live)"   # env 미지정 시 운영으로 볼 폴더명 정규식
    [SET_PROMPT]="on"                               # 클라이언트 프롬프트에 커넥션명/PROD 표시
    [HC_PARALLEL]="8"                               # Health Check 동시 실행 수
    [HC_TIMEOUT]="5"                                # Health Check 타임아웃(초)
    [RECENT_SIZE]="15"                              # 최근 접속 표시 개수
    [SQL_TIMEOUT]="0"                               # SQL Run 쿼리 제한 시간(초), 0 = 제한 없음
    [BACKUP_DIR]="~/dbctl_backup"                  # 백업 저장 위치
    [BACKUP_COMPRESS]="gzip"                        # gzip | zstd | none
    [BACKUP_PG_FORMAT]="custom"                     # custom(pg_restore 용 .dump) | plain(.sql)
    [BACKUP_MYSQL_OPTS]="--single-transaction --quick --routines --triggers --events --hex-blob"
    [BACKUP_PG_OPTS]=""                             # pg_dump 추가 옵션
    [BACKUP_KEEP_DAYS]="0"                          # N일 지난 백업 자동 삭제, 0 = 사용 안 함
    [BACKUP_ORA_METHOD]="ddl"                       # Oracle 백업: ddl | expdp | both
    [ORA_DP_DIR]="DATA_PUMP_DIR"                    # expdp DIRECTORY 객체 이름
    [EXPDP_OPTS]=""                                 # expdp 추가 옵션 (예: COMPRESSION=ALL PARALLEL=2)
    [SSL_CA]=""                                     # MySQL/MariaDB TLS CA 파일 (예: RDS global-bundle.pem)
    [SSL_VERIFY]="on"                               # 서버 인증서 검증 on | off
    [SQL_DIR]=""                                    # SQL Run 파일 선택(fzf) 검색 폴더, 비우면 실행한 현재 폴더
    [QUERY_PANEL]="auto"                            # DB Connect 쿼리 패널(tmux): auto | on | off
    [QUERY_SEND]="insert"                           # 쿼리 보내기: insert(입력만) | execute(실행, 운영 DB 는 입력만) | copy
    [QUERY_PANEL_WIDTH]="40"                        # 쿼리 패널 폭(%)
)
CONF_FILE=""   # 실제 사용 중인 conf 경로 (옵션/환경변수 반영)
OPT_CONF=""    # -c 옵션 값

load_settings() {
    if [[ -f $RC_FILE ]]; then
        local k v
        while IFS='=' read -r k v || [[ -n $k ]]; do
            k=$(trim "$k")
            [[ -z $k || $k == \#* ]] && continue
            [[ -n ${SET[$k]+x} ]] && SET[$k]=$(trim "$v")
        done < "$RC_FILE"
    fi
    [[ ${SET[USE_FZF]} =~ ^(auto|on|off)$ ]]       || SET[USE_FZF]=auto
    [[ ${SET[PROD_CONFIRM]} =~ ^(yes|name|off)$ ]] || SET[PROD_CONFIRM]=yes
    [[ ${SET[SET_PROMPT]} =~ ^(on|off)$ ]]         || SET[SET_PROMPT]=on
    is_int_between "${SET[HC_PARALLEL]}" 1 64      || SET[HC_PARALLEL]=8
    is_int_between "${SET[HC_TIMEOUT]}" 1 120      || SET[HC_TIMEOUT]=5
    is_int_between "${SET[RECENT_SIZE]}" 1 100     || SET[RECENT_SIZE]=15
    is_int_between "${SET[SQL_TIMEOUT]}" 0 86400   || SET[SQL_TIMEOUT]=0
    is_int_between "${SET[BACKUP_KEEP_DAYS]}" 0 3650 || SET[BACKUP_KEEP_DAYS]=0
    [[ ${SET[BACKUP_COMPRESS]} =~ ^(gzip|zstd|none)$ ]] || SET[BACKUP_COMPRESS]=gzip
    [[ ${SET[BACKUP_PG_FORMAT]} =~ ^(custom|plain)$ ]]  || SET[BACKUP_PG_FORMAT]=custom
    [[ -z ${SET[BACKUP_DIR]} ]] && SET[BACKUP_DIR]="~/dbctl_backup"
    [[ ${SET[BACKUP_ORA_METHOD]} =~ ^(ddl|expdp|both)$ ]] || SET[BACKUP_ORA_METHOD]=ddl
    [[ ${SET[QUERY_PANEL]} =~ ^(auto|on|off)$ ]]   || SET[QUERY_PANEL]=auto
    [[ ${SET[QUERY_SEND]} =~ ^(insert|execute|copy)$ ]] || SET[QUERY_SEND]=insert
    is_int_between "${SET[QUERY_PANEL_WIDTH]}" 25 70 || SET[QUERY_PANEL_WIDTH]=40
    [[ ${SET[SSL_VERIFY]} =~ ^(on|off)$ ]]          || SET[SSL_VERIFY]=on
    [[ ${SET[ORA_DP_DIR]} =~ ^[A-Za-z][A-Za-z0-9_\$#]*$ ]]  || SET[ORA_DP_DIR]=DATA_PUMP_DIR
    resolve_conf_path
}

# 예전 이름(dbconn) 의 설정/데이터 폴더가 있고 새 폴더가 없으면 한 번 복사
#   rc 파일 이름 변경, rc 안의 예전 경로(conf, CA 파일 등)를 새 경로로 바꿈. 예전 폴더는 그대로 둠
migrate_legacy() {
    local old_app="${XDG_CONFIG_HOME:-$HOME/.config}/dbconn"
    local old_state="${XDG_STATE_HOME:-$HOME/.local/state}/dbconn"
    if [[ -d $old_app && ! -e $APP_DIR ]]; then
        if mkdir -p -- "$(dirname -- "$APP_DIR")" && cp -a -- "$old_app" "$APP_DIR"; then
            [[ -f $APP_DIR/dbconn.rc && ! -e $RC_FILE ]] && mv -- "$APP_DIR/dbconn.rc" "$RC_FILE"
            if [[ -f $RC_FILE ]]; then
                local tmp="$RC_FILE.tmp" line
                while IFS= read -r line || [[ -n $line ]]; do
                    printf '%s\n' "${line//"$old_app"/"$APP_DIR"}"
                done < "$RC_FILE" > "$tmp" && mv -f -- "$tmp" "$RC_FILE"
            fi
            msg_info "예전 dbconn 설정을 복사했습니다: $old_app → $APP_DIR" >&2
        fi
    fi
    if [[ -d $old_state && ! -e $STATE_DIR ]]; then
        mkdir -p -- "$(dirname -- "$STATE_DIR")" && cp -a -- "$old_state" "$STATE_DIR" &&
            msg_info "예전 dbconn 이력/결과를 복사했습니다: $old_state → $STATE_DIR" >&2
    fi
    return 0
}

# conf 경로 우선순위: -c 옵션 > DBCTL_CONF > rc 저장값 > 기본값
resolve_conf_path() {
    local p=${SET[CONF_FILE]}
    local envc=${DBCTL_CONF:-${DBCONN_CONF:-}}      # DBCONN_CONF: 예전 이름 호환
    [[ -n $envc ]] && p=$envc
    [[ -n $OPT_CONF ]] && p=$OPT_CONF
    [[ -z $p ]] && p=$DEFAULT_CONF
    CONF_FILE=$(expand_path "$p")
}

save_settings() {
    mkdir -p -- "$APP_DIR" || return 1
    local k
    {
        echo "# dbctl 설정 파일 - 99) Settings 메뉴에서 변경됩니다."
        for k in "${SETTING_KEYS[@]}"; do printf '%s=%s\n' "$k" "${SET[$k]}"; done
    } > "$RC_FILE"
}

setting_set() {
    SET[$1]=$2
    save_settings || { msg_err "설정 저장 실패: $RC_FILE"; return 1; }
}

# ---- 엔진 ---------------------------------------------------------------------
# mysql 계열 → mysql, postgres 계열 → pg, 그 외 → 빈 문자열
engine_family() {
    case "${1,,}" in
        mariadb|mysql|aurora-mysql|aurora_mysql) echo mysql ;;
        postgresql|postgres|pg|psql|aurora-postgresql|aurora_postgresql) echo pg ;;
        oracle|ora|oracle-ee|oracle-se2|oracle-ee-cdb|oracle-se2-cdb) echo ora ;;
        *) echo "" ;;
    esac
}

default_port() {
    case "$(engine_family "$1")" in
        mysql) echo 3306 ;;
        pg)    echo 5432 ;;
        ora)   echo 1521 ;;
    esac
}

# ---- DB 접속정보 (conf) -------------------------------------------------------
# 병렬 배열: 인덱스 i 가 커넥션 하나
C_NAME=(); C_FOLDER=(); C_ENGINE=(); C_HOST=(); C_PORT=()
C_USER=(); C_PASS=(); C_DB=(); C_OPTS=(); C_ENV=(); C_PROD=()
C_SID=(); C_TNS=(); C_SCHEMA=(); C_ROLE=()     # Oracle 전용
C_SSLCA=(); C_SSLVERIFY=()                     # MySQL/MariaDB TLS
FOLDERS=()
CONF_WARNINGS=()

folder_is_prod() {
    local pat=${SET[PROD_PATTERN]} rc restore=0
    [[ -z $pat ]] && return 1
    shopt -q nocasematch || restore=1
    shopt -s nocasematch
    [[ $1 =~ $pat ]]; rc=$?
    ((restore)) && shopt -u nocasematch
    return $((rc == 0 ? 0 : 1))
}

_reset_cur() {
    cur_folder=""; cur_engine=""; cur_host=""; cur_port=""
    cur_user=""; cur_pass=""; cur_db=""; cur_opts=""; cur_env=""
    cur_sid=""; cur_tns=""; cur_schema=""; cur_role=""
    cur_sslca=""; cur_sslverify=""
}

_commit_cur() {
    [[ -z $cur_name ]] && return 0
    local miss=()
    # Oracle 은 tns(TNS 별칭/접속 문자열)가 있으면 endpoint 생략 가능
    [[ -z $cur_host && ! ( $(engine_family "$cur_engine") == ora && -n $cur_tns ) ]] && miss+=("endpoint")
    [[ -z $cur_user   ]] && miss+=("username")
    [[ -z $cur_engine ]] && miss+=("engine")
    if ((${#miss[@]})); then
        CONF_WARNINGS+=("[$cur_name] (line $cur_line) 필수 항목 누락: ${miss[*]} → 건너뜀")
        return 0
    fi
    if [[ -z $(engine_family "$cur_engine") ]]; then
        CONF_WARNINGS+=("[$cur_name] (line $cur_line) 지원하지 않는 engine '$cur_engine' → 건너뜀 (mariadb/mysql/postgresql/oracle)")
        return 0
    fi
    [[ -z $cur_port ]] && cur_port=$(default_port "$cur_engine")
    if [[ ! $cur_port =~ ^[0-9]+$ ]]; then
        CONF_WARNINGS+=("[$cur_name] (line $cur_line) port 값이 숫자가 아님: '$cur_port' → 건너뜀")
        return 0
    fi
    [[ -z $cur_folder ]] && cur_folder="default"
    cur_sslverify=${cur_sslverify,,}
    if [[ -n $cur_sslverify && ! $cur_sslverify =~ ^(on|off)$ ]]; then
        CONF_WARNINGS+=("[$cur_name] (line $cur_line) ssl_verify 는 on 또는 off → 무시 (Settings 값 사용)")
        cur_sslverify=""
    fi

    local prod=0
    case "${cur_env,,}" in
        prod|production|prd|live) prod=1 ;;
        '') folder_is_prod "$cur_folder" && prod=1 ;;
    esac

    C_NAME+=("$cur_name");  C_FOLDER+=("$cur_folder"); C_ENGINE+=("${cur_engine,,}")
    C_HOST+=("$cur_host");  C_PORT+=("$cur_port");     C_USER+=("$cur_user")
    C_PASS+=("$cur_pass");  C_DB+=("$cur_db");         C_OPTS+=("$cur_opts")
    C_ENV+=("$cur_env");    C_PROD+=("$prod")
    C_SID+=("$cur_sid");    C_TNS+=("$cur_tns");       C_SCHEMA+=("$cur_schema"); C_ROLE+=("$cur_role")
    C_SSLCA+=("$cur_sslca"); C_SSLVERIFY+=("$cur_sslverify")
}

load_conf() {
    C_NAME=(); C_FOLDER=(); C_ENGINE=(); C_HOST=(); C_PORT=()
    C_USER=(); C_PASS=(); C_DB=(); C_OPTS=(); C_ENV=(); C_PROD=()
    C_SID=(); C_TNS=(); C_SCHEMA=(); C_ROLE=()
    C_SSLCA=(); C_SSLVERIFY=()
    FOLDERS=(); CONF_WARNINGS=()

    if [[ ! -f $CONF_FILE ]]; then
        CONF_WARNINGS+=("conf 파일이 없습니다: $CONF_FILE  (99) Settings 에서 경로 변경/샘플 생성)")
        return 1
    fi
    if [[ ! -r $CONF_FILE ]]; then
        CONF_WARNINGS+=("conf 파일을 읽을 수 없습니다: $CONF_FILE")
        return 1
    fi

    local line key val sec lineno=0
    cur_name=""; cur_line=0; _reset_cur
    while IFS= read -r line || [[ -n $line ]]; do
        ((lineno++))
        line=${line%$'\r'}
        line=$(trim "$line")
        [[ -z $line || $line == \#* || $line == \;* ]] && continue

        if [[ $line =~ ^\[(.*)\]$ ]]; then
            sec=${BASH_REMATCH[1]}   # _commit_cur 의 정규식이 BASH_REMATCH 를 덮어쓰므로 먼저 저장
            _commit_cur
            cur_name=$(trim "$sec"); cur_line=$lineno
            _reset_cur
            [[ -z $cur_name ]] && CONF_WARNINGS+=("line $lineno: 빈 섹션 이름")
            continue
        fi
        if [[ $line != *=* ]]; then
            CONF_WARNINGS+=("line $lineno: 해석할 수 없는 줄 → 무시"); continue
        fi
        if [[ -z $cur_name ]]; then
            CONF_WARNINGS+=("line $lineno: [섹션] 밖의 항목 → 무시"); continue
        fi

        key=$(trim "${line%%=*}"); key=${key,,}
        val=$(trim "${line#*=}")
        if [[ ${#val} -ge 2 && ( $val == \"*\" || $val == \'*\' ) ]]; then
            val=${val:1:${#val}-2}
        fi

        case $key in
            folder|category|group)   cur_folder=$val ;;
            engine|dbms|type)        cur_engine=$val ;;
            endpoint|host|hostname)  cur_host=$val ;;
            port)                    cur_port=$val ;;
            username|user)           cur_user=$val ;;
            password|pass|passwd)    cur_pass=$val ;;
            database|dbname|db|service_name|service) cur_db=$val ;;
            sid)                     cur_sid=$val ;;
            tns|tns_alias|connect_string) cur_tns=$val ;;
            schema|schemas)          cur_schema=$val ;;
            role)                    cur_role=$val ;;
            ssl_ca|ssl-ca|sslca)     cur_sslca=$val ;;
            ssl_verify|ssl-verify|sslverify) cur_sslverify=$val ;;
            options|opts|extra)      cur_opts=$val ;;
            env|environment)         cur_env=$val ;;
            *) CONF_WARNINGS+=("line $lineno: 알 수 없는 키 '$key' → 무시") ;;
        esac
    done < "$CONF_FILE"
    _commit_cur

    # 폴더 목록 (conf 에 처음 등장한 순서)
    local f x seen
    for f in "${C_FOLDER[@]}"; do
        seen=0
        for x in "${FOLDERS[@]}"; do [[ $x == "$f" ]] && { seen=1; break; }; done
        ((seen)) || FOLDERS+=("$f")
    done
    return 0
}

show_conf_warnings() {
    local w
    for w in "${CONF_WARNINGS[@]}"; do msg_warn "$w"; done
}

conf_perm_warning() {
    [[ -f $CONF_FILE ]] || return 0
    local perm
    perm=$(file_mode "$CONF_FILE")
    [[ $perm =~ ^[0-7]+$ ]] || return 0
    if (((8#$perm & 8#077) != 0)); then
        msg_warn "conf 파일 권한이 $perm 입니다. 비밀번호 보호를 위해 'chmod 600 $CONF_FILE' 를 권장합니다."
    fi
}

# ---- 조회 헬퍼 ----------------------------------------------------------------
conn_desc() {
    local i=$1
    if [[ -n ${C_TNS[i]} ]]; then
        printf '%s@%s' "${C_USER[i]}" "${C_TNS[i]}"
    elif [[ -n ${C_SID[i]} ]]; then
        printf '%s@%s:%s:%s' "${C_USER[i]}" "${C_HOST[i]}" "${C_PORT[i]}" "${C_SID[i]}"
    else
        printf '%s@%s:%s%s' "${C_USER[i]}" "${C_HOST[i]}" "${C_PORT[i]}" "${C_DB[i]:+/${C_DB[i]}}"
    fi
}

# 폴더에 속한 커넥션 인덱스 → FOLDER_IDX
folder_conns() {
    FOLDER_IDX=()
    local i
    for i in "${!C_NAME[@]}"; do [[ ${C_FOLDER[i]} == "$1" ]] && FOLDER_IDX+=("$i"); done
}

# folder + name 으로 인덱스 찾기
find_conn() {
    local i
    for i in "${!C_NAME[@]}"; do
        [[ ${C_FOLDER[i]} == "$1" && ${C_NAME[i]} == "$2" ]] && { echo "$i"; return 0; }
    done
    return 1
}

# 키워드 검색 (대소문자 무시, 공백으로 나눈 단어 모두 포함 = AND) → SEARCH_IDX
#   1차: 폴더/이름/env 에서 검색 → 결과가 없을 때만
#   2차: 엔진/호스트/포트/DB명까지 넓혀서 검색
#   (예: 'stg' 가 'postgresql' 에 걸리는 것을 방지)
search_conns() {
    SEARCH_IDX=()
    local -a words
    read -ra words <<< "${1,,}"
    local i w hay ok level
    for level in 1 2; do
        for i in "${!C_NAME[@]}"; do
            hay="${C_FOLDER[i]}/${C_NAME[i]} ${C_ENV[i]}"
            ((level == 2)) && hay+=" ${C_ENGINE[i]} ${C_HOST[i]}:${C_PORT[i]} ${C_DB[i]} ${C_SID[i]} ${C_TNS[i]}"
            hay=${hay,,}
            ok=1
            for w in "${words[@]}"; do [[ $hay == *"$w"* ]] || { ok=0; break; }; done
            ((ok)) && SEARCH_IDX+=("$i")
        done
        ((${#SEARCH_IDX[@]})) && return 0
    done
}

# CLI 대상 해석 → TARGET_IDX, TARGET_LABEL (대상이 없으면 1 반환)
#   ALL/빈 값 → 전체, 폴더명 일치 → 폴더 전체, 이름(또는 폴더/이름) 일치 → 해당 커넥션, 그 외 → 검색
resolve_targets() {
    local kw=$1 i
    TARGET_IDX=(); TARGET_LABEL=""
    if [[ -z $kw || ${kw^^} == ALL ]]; then
        TARGET_IDX=("${!C_NAME[@]}"); TARGET_LABEL="전체"
    else
        folder_conns "$kw"
        if ((${#FOLDER_IDX[@]})); then
            TARGET_IDX=("${FOLDER_IDX[@]}"); TARGET_LABEL="폴더 $kw"
        else
            for i in "${!C_NAME[@]}"; do
                [[ ${C_NAME[i]} == "$kw" || "${C_FOLDER[i]}/${C_NAME[i]}" == "$kw" ]] && TARGET_IDX+=("$i")
            done
            if ((${#TARGET_IDX[@]})); then
                TARGET_LABEL=$kw
            else
                search_conns "$kw"; TARGET_IDX=("${SEARCH_IDX[@]}"); TARGET_LABEL="검색 '$kw'"
            fi
        fi
    fi
    ((${#TARGET_IDX[@]}))
}
