#!/usr/bin/env bash
# =============================================================================
#  dbctl - 메뉴 기반 원격 DB 접속 도구 (MariaDB/MySQL, PostgreSQL, Oracle)
#
#  구조
#    dbctl.sh          진입점: 옵션 처리, lib/modules 로드, 메인 메뉴
#    lib/*.sh           공통 기능 (common, config, history, connect, ui)
#    modules/NN_*.sh    메뉴 기능. 파일 안에서 register_menu 로 메뉴에 등록
#                       → 새 기능은 modules/ 에 파일만 추가하면 메뉴에 자동 표시
# =============================================================================

if [[ -z ${BASH_VERSINFO:-} || ${BASH_VERSINFO[0]} -lt 4 || (${BASH_VERSINFO[0]} -eq 4 && ${BASH_VERSINFO[1]} -lt 3) ]]; then
    echo "이 스크립트는 bash 4.3 이상이 필요합니다." >&2
    exit 1
fi
set -o pipefail

VERSION="4.1.0"
# 심볼릭 링크를 따라가 실제 설치 폴더 찾기 (readlink -f 가 없는 macOS 도 동작)
_self=${BASH_SOURCE[0]}
while [[ -L $_self ]]; do
    _dir=$(cd -P -- "$(dirname -- "$_self")" && pwd)
    _self=$(readlink -- "$_self")
    [[ $_self != /* ]] && _self="$_dir/$_self"
done
BASE_DIR=$(cd -P -- "$(dirname -- "$_self")" && pwd)
unset _self _dir
# 공용 파일(sql 프리셋, 샘플 conf)은 저장소 최상위에 있음. 같은 폴더에 있으면 그쪽을 우선 사용
SQL_PRESET_DIR="$BASE_DIR/sql";       [[ -d $SQL_PRESET_DIR ]] || SQL_PRESET_DIR="$(dirname -- "$BASE_DIR")/sql"
SAMPLE_CONF="$BASE_DIR/db.conf.sample"; [[ -f $SAMPLE_CONF ]]   || SAMPLE_CONF="$(dirname -- "$BASE_DIR")/db.conf.sample"
QUERY_DIR="$BASE_DIR/queries";          [[ -d $QUERY_DIR ]]     || QUERY_DIR="$(dirname -- "$BASE_DIR")/queries"

for _lib in common config history connect ui qpanel; do
    # shellcheck source=/dev/null
    source "$BASE_DIR/lib/$_lib.sh" || { echo "lib 로드 실패: $BASE_DIR/lib/$_lib.sh" >&2; exit 1; }
done
unset _lib
init_colors

SESSION_TMP=$(mktemp -d "${TMPDIR:-/tmp}/dbctl.XXXXXX") || { echo "임시 디렉터리 생성 실패" >&2; exit 1; }
trap 'rm -rf -- "$SESSION_TMP"' EXIT

# ---- 메뉴 등록 ----------------------------------------------------------------
MENU_NO=(); MENU_TITLE=(); MENU_FUNC=()

# register_menu <번호> <제목> <함수명>   (0 은 Exit 예약)
register_menu() {
    local no=$1 title=$2 func=$3 n
    if [[ ! $no =~ ^[0-9]+$ || $no -eq 0 ]]; then
        msg_warn "메뉴 번호가 올바르지 않습니다: '$no' ($title)"; return 1
    fi
    for n in "${MENU_NO[@]}"; do
        [[ $n -eq $no ]] && { msg_warn "메뉴 번호 중복: $no ($title) → 무시"; return 1; }
    done
    MENU_NO+=("$no"); MENU_TITLE+=("$title"); MENU_FUNC+=("$func")
}

shopt -s nullglob
for _mod in "$BASE_DIR"/modules/*.sh; do
    # shellcheck source=/dev/null
    source "$_mod" || msg_warn "모듈 로드 실패: $_mod"
done
shopt -u nullglob
unset _mod

main_menu() {
    local -a order
    mapfile -t order < <(for k in "${!MENU_NO[@]}"; do printf '%s\t%s\n' "${MENU_NO[k]}" "$k"; done | sort -n | cut -f2)
    local k found
    while true; do
        print_header "Main Menu"
        echo "  conf: ${C_DIM}$CONF_FILE${C_RST}"
        echo
        for k in "${order[@]}"; do
            ((MENU_NO[k] >= 90)) && continue
            menu_item "${MENU_NO[k]}" "${MENU_TITLE[k]}"
        done
        echo
        for k in "${order[@]}"; do
            ((MENU_NO[k] >= 90)) && menu_item "${MENU_NO[k]}" "${MENU_TITLE[k]}"
        done
        menu_item 0 "Exit"
        echo
        ask "메뉴 번호 입력: "
        case $REPLY in
            0|q|Q) echo "종료합니다."; exit 0 ;;
            '')    continue ;;
        esac
        found=0
        if [[ $REPLY =~ ^[0-9]+$ ]]; then
            for k in "${!MENU_NO[@]}"; do
                if ((MENU_NO[k] == 10#$REPLY)); then found=1; "${MENU_FUNC[k]}"; break; fi
            done
        fi
        ((found)) || { msg_err "잘못된 입력입니다: $REPLY"; pause; }
    done
}

# ---- CLI ---------------------------------------------------------------------
usage() {
    local me; me=$(basename "$0")
    cat <<EOF
dbctl v$VERSION - 메뉴 기반 원격 DB 접속 도구 (MariaDB/MySQL, PostgreSQL, Oracle)

사용법:
  $me                              메뉴 실행
  $me <대상>                        바로 접속 (이름/폴더명 일치 → 즉시, 여러 건이면 선택)
  $me -l                           커넥션 목록
  $me -H [대상]                     Health Check (대상 생략 = 전체, 1건이면 상세 정보 포함)
  $me -H [대상] -o result.csv       Health Check + CSV 저장
  $me -e "SQL" <대상>               SQL 실행 (대상 1건이면 결과를 표준출력으로)
  $me -f file.sql <대상>            SQL 파일 실행
  $me -B <대상>                     백업 (Settings 의 백업 설정 사용)

  <대상>: 커넥션 이름 | 폴더/이름 | 폴더명 | 검색어 | ALL(전체)

옵션:
  -c FILE   이번 실행에만 사용할 conf 파일
  -o FILE   (-H) CSV 저장 경로
  -T        (-e/-f) 결과를 TSV 로 출력 (기본: 표 형식)
  -y        (-e/-f) 변경 구문(INSERT/UPDATE/DDL 등) 실행 허용. 없으면 거부
  -h        도움말
  -V        버전

종료코드: 0 = 모두 성공, 1 = 하나 이상 실패, 2 = 사용법 오류

환경변수:
  DBCTL_CONF       conf 파일 경로        (예전 이름 DBCONN_CONF 도 인식)
  DBCTL_NOCLEAR    설정 시 메뉴 화면을 지우지 않음
  NO_COLOR         설정 시 색상 끔
EOF
}

cli_load_conf() {
    load_conf
    if ((${#C_NAME[@]} == 0)); then
        show_conf_warnings
        msg_err "등록된 DB 커넥션이 없습니다: $CONF_FILE"
        exit 1
    fi
}

# 대상 해석 (required=1 이면 빈 값 거부)
cli_targets() {
    local kw=$1 required=$2
    if [[ -z $kw && $required == 1 ]]; then
        msg_err "대상을 지정하세요. (커넥션 이름 | 폴더명 | 검색어 | ALL)"; exit 2
    fi
    resolve_targets "$kw" || { msg_err "'$kw' 에 해당하는 커넥션이 없습니다. ('$(basename "$0") -l' 로 목록 확인)"; exit 1; }
}

cli_quick_connect() {
    local kw=$1 i
    cli_load_conf
    local -a exact=() cand=()
    for i in "${!C_NAME[@]}"; do
        [[ ${C_NAME[i]} == "$kw" || "${C_FOLDER[i]}/${C_NAME[i]}" == "$kw" ]] && exact+=("$i")
    done
    if ((${#exact[@]} == 1)); then connect_db "${exact[0]}"; return; fi
    if ((${#exact[@]} > 1)); then
        cand=("${exact[@]}")
    else
        search_conns "$kw"; cand=("${SEARCH_IDX[@]}")
    fi
    case ${#cand[@]} in
        0) msg_err "'$kw' 와 일치하는 커넥션이 없습니다. ('$(basename "$0") -l' 로 목록 확인)"; return 1 ;;
        1) connect_db "${cand[0]}"; return ;;
    esac
    if fzf_enabled; then
        ui_fzf_pick "" "${cand[@]}" || return 1
        connect_db "$PICKED"
        return
    fi
    UI_SHOW_FOLDER=1
    ui_conn_menu "'$kw' 검색 결과 (${#cand[@]}건)" "${cand[@]}"
}

cli_list() {
    cli_load_conf
    ui_print_all_conns
}

cli_healthcheck() {
    local out=$2
    cli_load_conf
    cli_targets "$1" 0
    hc_run "${TARGET_IDX[@]}"
    hc_print "${TARGET_IDX[@]}"
    ((${#TARGET_IDX[@]} == 1)) && hc_detail "${TARGET_IDX[0]}"
    if [[ -n $out ]]; then
        if hc_save_csv "$out" "${TARGET_IDX[@]}"; then msg_ok "CSV 저장: $out"; else msg_err "CSV 저장 실패: $out"; fi
    fi
    ((HC_FAILS == 0))
}

cli_sqlrun() {
    local sql=$1 file=$2 kw=$3 src mode fmt=table
    cli_load_conf
    cli_targets "$kw" 1
    src=$(mktemp "$SESSION_TMP/sql.XXXXXX") || exit 1
    if [[ -n $file ]]; then
        file=$(expand_path "$file")
        [[ -r $file && -s $file ]] || { msg_err "읽을 수 없거나 빈 파일입니다: $file"; exit 2; }
        cp -- "$file" "$src"
    else
        printf '%s\n' "$sql" > "$src"
    fi
    if sql_detect_writes "$src"; then
        if ((OPT_YES == 0)); then
            msg_err "변경 가능 구문이 감지되었습니다: $SQL_WRITES  → 실행하려면 -y 옵션을 추가하세요."
            exit 2
        fi
        mode=seq
    else
        mode=par
    fi
    ((OPT_TSV)) && fmt=tsv
    sqlrun_prepare "$src" "$fmt" || exit 1

    # 대상 1건: 결과를 표준출력으로 (파이프/리다이렉트용)
    if ((${#TARGET_IDX[@]} == 1)); then
        local i=${TARGET_IDX[0]} out
        ((OPT_TSV)) || SQLRUN_FMT=table
        RUN_RES[$i]=$(sqlrun_one "$i")
        out=$(sqlrun_outfile "$i")
        if [[ ${RUN_RES[$i]%%$'\t'*} == OK ]]; then
            cat -- "$out"; return 0
        fi
        msg_err "${C_FOLDER[i]}/${C_NAME[i]}: $(cut -f4 <<< "${RUN_RES[$i]}")"
        return 1
    fi
    # 대상 여러 건: 요약 표 + 대상별 결과 파일
    sqlrun_execute "$mode" "${TARGET_IDX[@]}"
    sqlrun_save_summary "${TARGET_IDX[@]}"
    sqlrun_print "${TARGET_IDX[@]}"
    echo
    msg_info "결과 저장 위치: $SQLRUN_DIR"
    ((SQL_FAILS == 0))
}

cli_backup() {
    cli_load_conf
    cli_targets "$1" 1
    backup_run 0 "" "${TARGET_IDX[@]}"
    ((BK_FAILS == 0))
}

# ---- 시작 --------------------------------------------------------------------
# 쿼리 패널 모드 (DB Connect 가 tmux 오른쪽 창에서 실행, 직접 쓰는 옵션 아님)
if [[ ${1:-} == --qpanel ]]; then
    shift
    load_settings
    qpanel_main "$@"
    exit 0
fi

MODE=menu
HC_OUT=""; OPT_SQL=""; OPT_SQLFILE=""; OPT_TSV=0; OPT_YES=0
while getopts ":c:lHBe:f:o:TyhV" opt; do
    case $opt in
        c) OPT_CONF=$OPTARG ;;
        l) MODE=list ;;
        H) MODE=hc ;;
        B) MODE=backup ;;
        e) MODE=sql; OPT_SQL=$OPTARG ;;
        f) MODE=sql; OPT_SQLFILE=$OPTARG ;;
        o) HC_OUT=$OPTARG ;;
        T) OPT_TSV=1 ;;
        y) OPT_YES=1 ;;
        h) usage; exit 0 ;;
        V) echo "dbctl v$VERSION"; exit 0 ;;
        :) msg_err "-$OPTARG 옵션에 값이 필요합니다."; exit 2 ;;
        *) msg_err "알 수 없는 옵션: -$OPTARG"; usage; exit 2 ;;
    esac
done
shift $((OPTIND - 1))

migrate_legacy
load_settings

case $MODE in
    list)   cli_list; exit ;;
    hc)     cli_healthcheck "${1:-}" "$HC_OUT"; exit $? ;;
    sql)    cli_sqlrun "$OPT_SQL" "$OPT_SQLFILE" "${1:-}"; exit $? ;;
    backup) cli_backup "${1:-}"; exit $? ;;
esac

if [[ -n ${1:-} ]]; then
    cli_quick_connect "$*"
    exit
fi

conf_perm_warning
main_menu
