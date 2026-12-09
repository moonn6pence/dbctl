# shellcheck shell=bash
# =============================================================================
#  modules/99_settings.sh - 99) Settings
# =============================================================================

register_menu 99 "Settings" mod_settings

# 선택지 중 하나 고르기: $1=설정키 $2=설명, 나머지="값:설명"
settings_choose() {
    local key=$1 desc=$2; shift 2
    local -a opts=("$@")
    local n=0 o
    echo
    echo "  ${C_B}$desc${C_RST}  (현재: ${SET[$key]})"
    for o in "${opts[@]}"; do ((n++)); menu_item "$n" "${o%%:*}  - ${o#*:}"; done
    ask "번호 입력 (취소는 엔터): "
    [[ -z $REPLY ]] && return
    if [[ $REPLY =~ ^[0-9]+$ ]] && ((REPLY >= 1 && REPLY <= ${#opts[@]})); then
        o=${opts[REPLY - 1]}
        setting_set "$key" "${o%%:*}" && msg_ok "$key = ${o%%:*}"
    else
        msg_err "잘못된 입력입니다: $REPLY"
    fi
    pause
}

settings_ask_int() {
    local key=$1 desc=$2 min=$3 max=$4
    ask "$desc [$min-$max] (현재 ${SET[$key]}, 취소는 엔터): "
    [[ -z $REPLY ]] && return 0
    if is_int_between "$REPLY" "$min" "$max"; then
        setting_set "$key" "$REPLY" && msg_ok "$key = $REPLY"
    else
        msg_err "$min~$max 사이 숫자를 입력하세요."
    fi
}

mod_settings() {
    while true; do
        load_conf >/dev/null 2>&1
        print_header "Settings"
        echo "  conf 파일   : ${C_B}$CONF_FILE${C_RST}"
        if [[ -f $CONF_FILE ]]; then
            echo "  등록 현황   : 커넥션 ${#C_NAME[@]}개 / 폴더 ${#FOLDERS[@]}개"
        else
            echo "  등록 현황   : ${C_RED}파일 없음${C_RST}"
        fi
        echo "  설정 파일   : $RC_FILE"
        echo
        echo "  ${C_DIM}[ conf 파일 ]${C_RST}"
        menu_item 1  "conf 파일 경로 변경"
        menu_item 2  "conf 파일 검사 (경고/오류 확인)"
        menu_item 3  "등록된 커넥션 전체 보기"
        menu_item 4  "conf 파일 편집 (\$EDITOR)"
        menu_item 5  "샘플 conf 파일 생성"
        echo "  ${C_DIM}[ 동작 설정 ]${C_RST}"
        menu_item 6  "fzf 사용                   : ${SET[USE_FZF]}"
        menu_item 7  "운영 DB 접속 확인 방식     : ${SET[PROD_CONFIRM]}"
        menu_item 8  "운영 폴더 자동 인식 패턴   : ${SET[PROD_PATTERN]}"
        menu_item 9  "클라이언트 프롬프트 표시   : ${SET[SET_PROMPT]}"
        menu_item 10 "Health Check 동시실행/타임아웃: ${SET[HC_PARALLEL]}개 / ${SET[HC_TIMEOUT]}초"
        menu_item 11 "최근 접속 표시 개수        : ${SET[RECENT_SIZE]}"
        echo "  ${C_DIM}[ SQL Run / Backup ]${C_RST}"
        menu_item 12 "SQL Run 제한 시간         : $( ((SET[SQL_TIMEOUT] > 0)) && echo "${SET[SQL_TIMEOUT]}초" || echo '제한 없음')"
        menu_item 13 "백업 저장 위치             : ${SET[BACKUP_DIR]}"
        menu_item 14 "백업 압축                  : ${SET[BACKUP_COMPRESS]}"
        menu_item 15 "PostgreSQL 백업 형식       : ${SET[BACKUP_PG_FORMAT]}"
        menu_item 16 "MySQL 덤프 옵션            : ${SET[BACKUP_MYSQL_OPTS]}"
        menu_item 17 "pg_dump 추가 옵션          : ${SET[BACKUP_PG_OPTS]:-(없음)}"
        menu_item 18 "백업 보관 기간             : $( ((SET[BACKUP_KEEP_DAYS] > 0)) && echo "${SET[BACKUP_KEEP_DAYS]}일" || echo '자동 삭제 안 함')"
        echo "  ${C_DIM}[ Oracle 백업 ]${C_RST}"
        menu_item 19 "Oracle 백업 기본 방식      : ${SET[BACKUP_ORA_METHOD]}"
        menu_item 20 "expdp DIRECTORY            : ${SET[ORA_DP_DIR]}"
        menu_item 21 "expdp 추가 옵션            : ${SET[EXPDP_OPTS]:-(없음)}"
        echo "  ${C_DIM}[ MySQL/MariaDB TLS ]${C_RST}"
        menu_item 22 "SSL CA 파일                : ${SET[SSL_CA]:-(없음)}"
        menu_item 23 "서버 인증서 검증           : ${SET[SSL_VERIFY]}"
        echo "  ${C_DIM}[ 기타 ]${C_RST}"
        menu_item 24 "필요 프로그램 설치 확인"
        menu_item 25 "최근 접속 기록 삭제"
        echo "  ${C_DIM}[ SQL 파일 ]${C_RST}"
        menu_item 26 "SQL 파일 폴더 (fzf 검색 위치): ${SET[SQL_DIR]:-(실행한 현재 폴더)}"
        echo "  ${C_DIM}[ 쿼리 패널 (DB Connect 화면 분할) ]${C_RST}"
        menu_item 27 "쿼리 패널                  : ${SET[QUERY_PANEL]}$(command -v tmux >/dev/null 2>&1 || echo '  (tmux 없음)')"
        menu_item 28 "쿼리 보내기 방식           : ${SET[QUERY_SEND]}"
        menu_item 29 "쿼리 패널 폭               : ${SET[QUERY_PANEL_WIDTH]}%"
        menu_item 30 "쿼리 폴더 열기 (공용 / 개인 경로 보기)"
        echo
        menu_item 0  "뒤로"
        echo
        ask "메뉴 번호 입력: "
        case $REPLY in
            1)  settings_conf_path ;;
            2)  load_conf; conf_perm_warning
                if ((${#CONF_WARNINGS[@]})); then show_conf_warnings
                else msg_ok "문제 없음 (커넥션 ${#C_NAME[@]}개)"; fi
                pause ;;
            3)  load_conf
                if ((${#C_NAME[@]})); then ui_print_all_conns; else msg_warn "등록된 커넥션이 없습니다."; fi
                pause ;;
            4)  settings_edit_conf ;;
            5)  settings_sample_conf ;;
            6)  settings_choose USE_FZF "fzf 사용 (검색/대상 선택/CLI 검색에서 사용)" \
                    "auto:설치되어 있으면 사용" "on:항상 사용 (미설치 시 일반 검색)" "off:사용 안 함" ;;
            7)  settings_choose PROD_CONFIRM "운영(PROD) DB 접속 시 확인 방식" \
                    "yes:'yes' 입력 시 접속" "name:커넥션 이름을 정확히 입력해야 접속" "off:경고만 표시" ;;
            8)  settings_prod_pattern ;;
            9)  settings_choose SET_PROMPT "mysql/psql 프롬프트에 (커넥션명), [PROD] 표시" \
                    "on:표시" "off:클라이언트 기본 프롬프트 사용" ;;
            10) settings_ask_int HC_PARALLEL "동시 실행 수 (Health Check, 조회용 SQL Run)" 1 64
                settings_ask_int HC_TIMEOUT "접속 타임아웃(초)" 1 120
                pause ;;
            11) settings_ask_int RECENT_SIZE "최근 접속 표시 개수" 1 100; pause ;;
            12) settings_ask_int SQL_TIMEOUT "SQL Run 제한 시간(초, 0 = 제한 없음)" 0 86400; pause ;;
            13) settings_ask_text BACKUP_DIR "백업 저장 위치" ;;
            14) settings_choose BACKUP_COMPRESS "백업 압축 (MySQL 덤프, PG plain 형식에 적용)" \
                    "gzip:gzip (.gz)" "zstd:zstd (.zst, 빠름 - 미설치 시 gzip)" "none:압축 안 함" ;;
            15) settings_choose BACKUP_PG_FORMAT "PostgreSQL 백업 형식" \
                    "custom:pg_restore 용 .dump (압축, 선택 복원 가능)" "plain:SQL 텍스트 (.sql + 압축)" ;;
            16) settings_ask_text BACKUP_MYSQL_OPTS "mariadb-dump/mysqldump 옵션" ;;
            17) settings_ask_text BACKUP_PG_OPTS "pg_dump 추가 옵션 (예: --no-owner --no-privileges)" ;;
            18) settings_ask_int BACKUP_KEEP_DAYS "백업 보관 기간(일, 0 = 자동 삭제 안 함)" 0 3650; pause ;;
            19) settings_choose BACKUP_ORA_METHOD "Oracle 백업 기본 방식 (CLI -B 와 메뉴 기본값)" \
                    "ddl:스키마 DDL 을 로컬 .sql 로 추출 (데이터 제외)" \
                    "expdp:Data Pump - 서버 DIRECTORY 에 덤프 생성, 로컬엔 로그" "both:둘 다" ;;
            20) settings_ask_text ORA_DP_DIR "expdp DIRECTORY 객체 이름 (RDS 는 DATA_PUMP_DIR)" ;;
            21) settings_ask_text EXPDP_OPTS "expdp 추가 옵션 (공백 구분, 예: COMPRESSION=ALL PARALLEL=2 EXCLUDE=STATISTICS)" ;;
            22) settings_ssl_ca ;;
            23) settings_choose SSL_VERIFY "MySQL/MariaDB 서버 인증서 검증 (conf 의 ssl_verify 가 우선)" \
                    "on:검증 (SSL CA 파일이 필요할 수 있음)" "off:검증 안 함 - 서버 위장을 막지 못하고, 암호화되지 않은 연결도 허용될 수 있음" ;;
            24) settings_check_tools ;;
            25) if confirm "최근 접속 기록을 삭제할까요?"; then history_clear; msg_ok "삭제했습니다."; fi
                pause ;;
            26) settings_ask_text SQL_DIR "SQL Run 에서 SQL 파일을 고를 때 검색할 폴더 (하위 폴더 포함, 비우면 실행한 현재 폴더)" ;;
            27) settings_choose QUERY_PANEL "DB Connect 시 tmux 로 화면을 나눠 오른쪽에 자주 쓰는 쿼리 표시" \
                    "auto:tmux 가 있고 터미널 폭이 120 이상이면 사용" "on:항상 사용 (tmux 없으면 일반 접속)" "off:사용 안 함 (기존처럼 접속)" ;;
            28) settings_choose QUERY_SEND "패널에서 고른 쿼리를 왼쪽 클라이언트로 보내는 방식" \
                    "insert:왼쪽에 입력만 (Enter 는 직접) [권장]" "execute:입력 후 바로 실행 (운영 DB 는 입력만)" "copy:클립보드 복사만" ;;
            29) settings_ask_int QUERY_PANEL_WIDTH "쿼리 패널 폭(%)" 25 70; pause ;;
            30) echo
                echo "  공용 (git 으로 배포): $QUERY_DIR/<mysql|pg|ora>/"
                echo "  개인 (같은 이름이면 우선): $APP_DIR/queries/<mysql|pg|ora>/"
                echo "  ${C_DIM}파일 형식: -- title: 제목 / -- param: 이름 설명 / 본문에 {{이름:str}} {{이름:list}} {{이름:num}} {{이름=기본값}}${C_RST}"
                pause ;;
            0|b|B) return ;;
            q|Q) exit 0 ;;
            '') ;;
            *) msg_err "잘못된 입력입니다: $REPLY"; pause ;;
        esac
    done
}

# 문자열 설정 입력 ('-' 입력 시 빈 값)
settings_ask_text() {
    local key=$1 desc=$2
    echo
    echo "  ${C_B}$desc${C_RST}"
    echo "  현재: ${SET[$key]:-(없음)}"
    ask "새 값 (취소: 엔터, 비우기: -): "
    [[ -z $REPLY ]] && return
    [[ $REPLY == "-" ]] && REPLY=""
    setting_set "$key" "$REPLY" && msg_ok "$key = ${REPLY:-(없음)}"
    pause
}

settings_conf_path() {
    ask "새 conf 파일 경로 (취소는 엔터): "
    if [[ -n $REPLY ]]; then
        local newp
        newp=$(expand_path "$REPLY")
        [[ -f $newp ]] || msg_warn "해당 파일이 아직 없습니다. 5) 샘플 생성으로 만들 수 있습니다."
        if setting_set CONF_FILE "$newp"; then
            CONF_FILE=$newp
            msg_ok "저장됨: $CONF_FILE"
            [[ -n $OPT_CONF || -n ${DBCTL_CONF:-${DBCONN_CONF:-}} ]] && \
                msg_warn "-c 옵션/DBCTL_CONF 환경변수가 있으면 다음 실행 때는 그 값이 우선합니다."
        fi
    fi
    pause
}

settings_edit_conf() {
    local ed=${VISUAL:-${EDITOR:-}}
    [[ -z $ed ]] && ed=$(command -v vim || command -v vi || command -v nano)
    if [[ -z $ed ]]; then
        msg_err "사용할 에디터가 없습니다. EDITOR 환경변수를 설정하세요."
        pause
        return
    fi
    $ed "$CONF_FILE"
}

settings_sample_conf() {
    local sample="$SAMPLE_CONF"
    if [[ ! -f $sample ]]; then
        msg_err "샘플 파일이 없습니다: $sample"; pause; return
    fi
    if [[ -e $CONF_FILE ]] && ! confirm "$CONF_FILE 파일이 이미 있습니다. 덮어쓸까요?"; then
        msg_info "취소했습니다."; pause; return
    fi
    if mkdir -p -- "$(dirname -- "$CONF_FILE")" && (umask 077; cp -- "$sample" "$CONF_FILE"); then
        chmod 600 -- "$CONF_FILE"
        msg_ok "샘플 생성 완료 (권한 600): $CONF_FILE"
    else
        msg_err "샘플 생성 실패: $CONF_FILE"
    fi
    pause
}

# SSL CA 파일 지정 (Amazon RDS CA 번들 다운로드 지원)
settings_ssl_ca() {
    local url="https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem"
    local dst="$APP_DIR/rds-global-bundle.pem" p
    echo
    echo "  ${C_B}MySQL/MariaDB TLS CA 파일${C_RST} (conf 의 ssl_ca 가 우선)"
    echo "  MariaDB 클라이언트 11.4+ 는 서버 인증서를 검증하므로, RDS 등 사설 CA 를 쓰는 DB 는 CA 파일이 필요합니다."
    echo
    menu_item 1 "Amazon RDS CA 번들 다운로드 후 지정 ($dst)"
    menu_item 2 "파일 경로 직접 입력"
    menu_item 3 "지정 해제"
    ask "번호 입력 (취소는 엔터): "
    case $REPLY in
        1)  mkdir -p -- "$APP_DIR"
            if command -v curl >/dev/null 2>&1 && curl -fsSL -o "$dst.tmp" "$url" && mv -f -- "$dst.tmp" "$dst"; then
                setting_set SSL_CA "$dst" && msg_ok "다운로드 및 지정 완료: $dst"
            elif command -v wget >/dev/null 2>&1 && wget -q -O "$dst.tmp" "$url" && mv -f -- "$dst.tmp" "$dst"; then
                setting_set SSL_CA "$dst" && msg_ok "다운로드 및 지정 완료: $dst"
            else
                rm -f -- "$dst.tmp"
                msg_err "다운로드 실패. $url 을 직접 받아 2) 로 경로를 지정하세요."
            fi ;;
        2)  ask "CA 파일 경로: "
            if [[ -n $REPLY ]]; then
                p=$(expand_path "$REPLY")
                if [[ -z $p ]]; then
                    msg_err "경로를 해석하지 못했습니다: $REPLY (저장하지 않음)"
                else
                    [[ -f $p ]] || msg_warn "파일이 없습니다: $p (그래도 저장합니다)"
                    setting_set SSL_CA "$p" && msg_ok "SSL_CA = $p"
                fi
            fi ;;
        3)  setting_set SSL_CA "" && msg_ok "SSL CA 지정을 해제했습니다." ;;
        *)  return ;;
    esac
    pause
}

settings_prod_pattern() {
    echo
    echo "  conf 에 env 를 지정하지 않은 커넥션은 폴더명이 이 정규식과 맞으면 운영(PROD)으로 취급합니다."
    echo "  (대소문자 무시, 빈 값 입력 시 '-' 로 비활성화)"
    ask "새 패턴 (현재: ${SET[PROD_PATTERN]}, 취소는 엔터): "
    [[ -z $REPLY ]] && return
    local pat=$REPLY
    [[ $pat == "-" ]] && pat=""
    if [[ -n $pat ]]; then
        [[ "test" =~ $pat ]]
        if (($? == 2)); then msg_err "올바르지 않은 정규식입니다: $pat"; pause; return; fi
    fi
    setting_set PROD_PATTERN "$pat" && msg_ok "PROD_PATTERN = ${pat:-(비활성화)}"
    pause
}

settings_check_tools() {
    local c p v
    for c in mariadb mysql psql sqlplus sql mariadb-dump mysqldump pg_dump expdp gzip zstd fzf timeout gtimeout less; do
        if p=$(command -v "$c"); then
            # sqlplus/sql 은 -V, expdp 는 버전 옵션이 없어 생략 (--version 을 주면 로그인 대기에 걸림)
            case $c in
                sqlplus|sql) v=$(run_with_timeout 15 "$c" -V </dev/null 2>/dev/null | grep -v '^[[:space:]]*$' | head -n1) ;;
                expdp)       v="" ;;
                *)           v=$(run_with_timeout 5 "$c" --version </dev/null 2>/dev/null | head -n1) ;;
            esac
            printf '  %s%s%s %s  %s%s%s\n' "$C_GRN" "$(pad "$c" 8)" "$C_RST" "$p" "$C_DIM" "$v" "$C_RST"
        else
            printf '  %s%s%s 설치되지 않음\n' "$C_RED" "$(pad "$c" 8)" "$C_RST"
        fi
    done
    echo
    echo "  ${C_DIM}* mariadb 또는 mysql 중 하나, psql 은 PostgreSQL, sqlplus 또는 sql(SQLcl) 은 Oracle 사용 시 필요"
    echo "  * expdp 는 Oracle Instant Client Tools 패키지에 포함 (Oracle expdp 백업 시에만 필요)"
    echo "  * 백업: mariadb-dump 또는 mysqldump, pg_dump / 압축: gzip(기본) 또는 zstd"
    echo "  * fzf 는 선택 사항 (검색 편의), timeout 은 시간 제한, less 는 결과 보기에 사용${C_RST}"
    pause
}
