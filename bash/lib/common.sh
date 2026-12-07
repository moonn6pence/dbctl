# shellcheck shell=bash
# =============================================================================
#  lib/common.sh - 공통 유틸 (색상, 메시지, 입력, 문자열/시간 처리)
# =============================================================================

init_colors() {
    if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
        C_RST=$'\e[0m'; C_B=$'\e[1m'; C_DIM=$'\e[2m'
        C_RED=$'\e[31m'; C_GRN=$'\e[32m'; C_YEL=$'\e[33m'; C_CYN=$'\e[36m'
        C_ALERT=$'\e[1;97;41m'
    else
        C_RST=""; C_B=""; C_DIM=""; C_RED=""; C_GRN=""; C_YEL=""; C_CYN=""; C_ALERT=""
    fi
}

msg_err()  { printf '%s[ERROR]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
msg_warn() { printf '%s[WARN]%s  %s\n' "$C_YEL" "$C_RST" "$*" >&2; }
msg_ok()   { printf '%s[OK]%s    %s\n' "$C_GRN" "$C_RST" "$*"; }
msg_info() { printf '%s[INFO]%s  %s\n' "$C_CYN" "$C_RST" "$*"; }

clear_screen() { [[ -t 1 && -z ${DBCTL_NOCLEAR:-${DBCONN_NOCLEAR:-}} ]] && clear; }

# 입력 대기 (Ctrl+D 입력 시 종료)
pause() {
    local _
    read -rp "엔터를 누르면 계속합니다..." _ || { echo; exit 0; }
}

# 한 줄 입력 → REPLY (앞뒤 공백 제거)
ask() {
    REPLY=""
    if ! read -rp "$1" REPLY; then echo; exit 0; fi
    REPLY=$(trim "$REPLY")
}

# y/N 확인
confirm() {
    ask "$1 (y/N): "
    [[ $REPLY =~ ^[yY]([eE][sS])?$ ]]
}

trim() {
    local s=$1
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# 글자 수 기준 오른쪽 공백 채우기 (색상 코드는 바깥에서 감쌀 것)
pad() {
    local n=$(($2 - ${#1}))
    ((n < 0)) && n=0
    printf '%s%*s' "$1" "$n" ''
}

truncate_str() {
    local s=$1 n=$2
    if ((${#s} > n)); then printf '%s...' "${s:0:n-3}"; else printf '%s' "$s"; fi
}

expand_path() {
    local p=$1
    [[ $p == "~" ]] && p=$HOME
    [[ $p == "~/"* ]] && p="$HOME/${p:2}"
    if command -v realpath >/dev/null 2>&1; then realpath -m -- "$p"; else printf '%s' "$p"; fi
}

# 현재 시각 (ms)
now_ms() {
    if [[ -n ${EPOCHREALTIME:-} ]]; then
        local t=${EPOCHREALTIME/[.,]/}
        echo $((10#$t / 1000))
    else
        date +%s%3N
    fi
}

is_int_between() { [[ $1 =~ ^[0-9]+$ ]] && (($1 >= $2 && $1 <= $3)); }

# CSV 한 줄 출력 (모든 필드를 큰따옴표로 감쌈)
csv_row() {
    local out="" sep="" f
    for f in "$@"; do
        f=${f//\"/\"\"}
        out+="$sep\"$f\""
        sep=","
    done
    printf '%s\n' "$out"
}

# timeout 명령이 있으면 시간 제한을 걸어 실행 (0 이하 = 제한 없음)
run_with_timeout() {
    local s=$1; shift
    if ((s > 0)) && command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"; else "$@"; fi
}

# 파일명에 안전한 문자열
safe_name() { printf '%s' "${1//[^A-Za-z0-9._-]/_}"; }

human_size() {
    local b=$1
    if command -v numfmt >/dev/null 2>&1; then numfmt --to=iec --suffix=B "$b"
    else printf '%sB' "$b"; fi
}

fmt_duration() {
    local s=$1
    if ((s >= 3600)); then printf '%dh%02dm%02ds' $((s / 3600)) $((s % 3600 / 60)) $((s % 60))
    elif ((s >= 60)); then printf '%dm%02ds' $((s / 60)) $((s % 60))
    else printf '%ds' "$s"; fi
}

# 결과 파일 보기 (터미널이면 less, 한 화면이면 그대로 출력)
view_file() {
    if [[ -t 1 ]] && command -v less >/dev/null 2>&1; then
        less -SRXF -- "$1"
    else
        cat -- "$1"
    fi
}

# 경고 박스
alert_banner() { printf '  %s  !!!  %s  !!!  %s\n' "$C_ALERT" "$*" "$C_RST"; }

# ---- 병렬 실행기 --------------------------------------------------------------
# run_parallel <최대동시실행> <함수명> <커넥션 인덱스...>
#   각 인덱스로 함수를 백그라운드 실행하고, 함수의 stdout 을 RUN_RES[인덱스] 에 저장
declare -A RUN_RES=()

_run_progress() {
    [[ -t 2 ]] || return 0
    local -a f=("$1"/*.res)
    [[ -e ${f[0]} ]] || f=()
    printf '\r  실행 중... %d/%d ' "${#f[@]}" "$2" >&2
}

run_parallel() {
    local max=$1 func=$2; shift 2
    local total=$# dir i
    dir=$(mktemp -d "$SESSION_TMP/run.XXXXXX") || return 1
    RUN_RES=()
    for i in "$@"; do
        while (($(jobs -rp | wc -l) >= max)); do _run_progress "$dir" "$total"; sleep 0.1; done
        ( "$func" "$i" > "$dir/$i.tmp" 2>/dev/null; mv -f -- "$dir/$i.tmp" "$dir/$i.res" ) </dev/null &
    done
    while (($(jobs -rp | wc -l) > 0)); do _run_progress "$dir" "$total"; sleep 0.2; done
    wait
    _run_progress "$dir" "$total"
    [[ -t 2 ]] && printf '\n\n' >&2
    for i in "$@"; do
        [[ -s $dir/$i.res ]] && RUN_RES[$i]=$(<"$dir/$i.res")
    done
    rm -rf -- "$dir"
}

status_color() {
    case $1 in
        OK)   printf '%s%s%s' "$C_GRN" "$2" "$C_RST" ;;
        FAIL) printf '%s%s%s' "$C_RED$C_B" "$2" "$C_RST" ;;
        SKIP) printf '%s%s%s' "$C_YEL" "$2" "$C_RST" ;;
        *)    printf '%s%s%s' "$C_DIM" "$2" "$C_RST" ;;
    esac
}
