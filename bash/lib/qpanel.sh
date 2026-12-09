# shellcheck shell=bash
# =============================================================================
#  lib/qpanel.sh - 쿼리 패널: DB Connect 시 tmux 로 화면을 나눠 오른쪽에 자주 쓰는 쿼리 목록
#
#  쿼리 파일 (엔진 공통)
#    <저장소>/queries/<mysql|pg|ora>/*.sql          팀 공용 (git 배포)
#    ~/.config/dbctl/queries/<mysql|pg|ora>/*.sql   개인 (같은 파일명이면 개인 쪽 우선)
#
#  파일 형식
#    -- title: 목록에 표시할 제목
#    -- param: user 조회할 사용자              (선택: 자리표시자 설명)
#    -- engine: mariadb                         (선택: mariadb 또는 mysql 에서만 표시)
#    SELECT ... WHERE rolname = {{user:str}} AND nspname IN ({{schemas:list}});
#
#  자리표시자 {{이름[:형식][=기본값]}}
#    :str   → '값'  (따옴표 자동, 안의 ' 는 '')
#    :list  → 'a', 'b'  (쉼표로 여러 개, IN 절용)
#    :num   → 숫자만
#    (없음) → 입력 그대로 (테이블/컬럼 이름 등)
#    마지막에 입력한 값을 기억해 다음에 기본값으로 보여줌 (엔진별, 이름별)
# =============================================================================

QP_PARAM_FILE="$STATE_DIR/query_params"

# ---- 사용 가능 여부 -----------------------------------------------------------
# 대화형 터미널 + tmux 있음 + 설정 on/auto (auto 는 터미널 폭 120 이상일 때만)
qpanel_usable() {
    local mode=${SET[QUERY_PANEL]:-auto} cols
    [[ $mode == off ]] && return 1
    [[ -t 0 && -t 1 ]] || return 1
    if ! command -v tmux >/dev/null 2>&1; then
        [[ $mode == on ]] && msg_warn "tmux 가 없어 쿼리 패널 없이 접속합니다. (99) Settings → 27) 에서 끌 수 있습니다)"
        return 1
    fi
    if [[ $mode == auto ]]; then
        cols=$(tput cols 2>/dev/null || echo "${COLUMNS:-80}")
        ((cols >= 120)) || return 1
    fi
    return 0
}

qp_family_key() {   # 엔진 → 쿼리 폴더 이름, 엔진 필터 키
    local fam=$1 engine=$2
    case $fam in
        mysql) QP_DIRNAME=mysql; if [[ $engine == mariadb ]]; then QP_KEY=mariadb; else QP_KEY=mysql; fi ;;
        pg)    QP_DIRNAME=pg;    QP_KEY=pg ;;
        ora)   QP_DIRNAME=ora;   QP_KEY=oracle ;;
    esac
}

# ---- 대화형 클라이언트 실행 (패널 사용 가능하면 tmux 분할) ----------------------
#   run_client <idx> <fam> [VAR=값 ...] -- <명령...>
#   VAR=값 은 클라이언트 프로세스에만 전달 (명령행에 노출되지 않음)
run_client() {
    local i=$1 fam=$2; shift 2
    local -a envs=()
    while (($#)) && [[ $1 != -- ]]; do envs+=("$1"); shift; done
    shift
    if qpanel_usable; then
        qpanel_run "$i" "$fam" envs "$@"
        return
    fi
    ( for e in "${envs[@]}"; do export "${e?}"; done; exec "$@" )
}

qpanel_cmd() {   # 오른쪽 패널에서 실행할 명령 (같은 dbctl 을 패널 모드로)
    local i=$1 fam=$2 target=$3 v
    # 이미 떠 있는 tmux 서버의 환경은 지금 셸과 다를 수 있어 설정·상태 경로를 명시적으로 넘김
    printf 'env '
    for v in HOME XDG_CONFIG_HOME XDG_STATE_HOME LANG LC_ALL EDITOR VISUAL; do
        [[ -n ${!v:-} ]] && printf '%q ' "$v=${!v}"
    done
    printf '%q ' "$BASE_DIR/dbctl.sh" --qpanel "$fam" "${C_ENGINE[i]}" "${C_PROD[i]}" "$target" "${C_FOLDER[i]}/${C_NAME[i]}"
}

qpanel_run() {
    local i=$1 fam=$2 envname=$3; shift 3
    local -n _envs=$envname
    local width=${SET[QUERY_PANEL_WIDTH]:-40} title tag="" rc=0
    ((C_PROD[i])) && tag=" [PROD]"
    title="${C_ENGINE[i]} : ${C_FOLDER[i]}/${C_NAME[i]}${tag}"

    if [[ -n ${TMUX:-} && -n ${TMUX_PANE:-} ]]; then
        # 이미 tmux 안: 현재 창을 나눠 오른쪽에 패널, 클라이언트는 지금 창에서 실행
        local panel
        panel=$(tmux split-window -h -d -l "${width}%" -t "$TMUX_PANE" -P -F '#{pane_id}' "$(qpanel_cmd "$i" "$fam" "$TMUX_PANE")" 2>/dev/null) || {
            ( for e in "${_envs[@]}"; do export "${e?}"; done; exec "$@" ); return; }
        tmux select-pane -t "$panel" -T "자주 쓰는 쿼리 ($QP_DIRNAME)" 2>/dev/null
        ( for e in "${_envs[@]}"; do export "${e?}"; done; exec "$@" ); rc=$?
        tmux kill-pane -t "$panel" 2>/dev/null
        return "$rc"
    fi

    # tmux 밖: dbctl 전용 tmux 서버를 잠깐 띄워 왼쪽 클라이언트 / 오른쪽 패널
    local sock="dbctl_$$" sess="dbctl" launcher rcfile cols lines left
    launcher=$(mktemp "$SESSION_TMP/launch.XXXXXX") || return 1
    rcfile="$launcher.rc"
    {
        echo 'rm -f -- "$0"'                      # 비밀번호가 담길 수 있는 실행 파일은 바로 삭제
        for e in "${_envs[@]}"; do printf 'export %q\n' "$e"; done
        printf '%q ' "$@"; echo
        printf 'rc=$?; echo "$rc" > %q\n' "$rcfile"
        # 접속 실패 등으로 바로 끝나면 오류 메시지를 볼 수 있게 잠깐 멈춤
        echo 'if ((rc || SECONDS < 3)); then printf "\n[종료 코드 %s] 엔터를 누르면 닫습니다." "$rc"; read -r _; fi'
        printf 'tmux kill-session -t %q 2>/dev/null\n' "$sess"
    } > "$launcher"
    cols=$(tput cols 2>/dev/null || echo 160); lines=$(tput lines 2>/dev/null || echo 40)
    if ! tmux -u -L "$sock" -f /dev/null new-session -d -s "$sess" -x "$cols" -y "$lines" "bash $(printf '%q' "$launcher")" 2>/dev/null; then
        rm -f -- "$launcher"
        msg_warn "tmux 를 시작하지 못해 쿼리 패널 없이 접속합니다."
        ( for e in "${_envs[@]}"; do export "${e?}"; done; exec "$@" ); return
    fi
    left=$(tmux -L "$sock" display-message -p -t "$sess:0.0" '#{pane_id}')
    tmux -L "$sock" set -g mouse on \; set -g status-style 'bg=colour236,fg=colour250' \
        \; set -g status-left " dbctl " \; set -g status-right " 창 이동: 마우스 클릭 또는 Ctrl-b ←/→ " \
        \; set -g status-right-length 60 \; set -g pane-border-status top \
        \; set -g pane-border-format ' #{pane_title} ' >/dev/null 2>&1
    tmux -L "$sock" split-window -h -d -l "${width}%" -t "$left" "$(qpanel_cmd "$i" "$fam" "$left")" 2>/dev/null
    tmux -L "$sock" select-pane -t "$left" -T "$title" \; select-pane -t "$sess:0.1" -T "자주 쓰는 쿼리 (${fam} 공통)" \; select-pane -t "$left" 2>/dev/null
    tmux -u -L "$sock" attach -t "$sess" 2>/dev/null
    # 분리(detach)로 빠져나온 경우 세션 정리
    tmux -L "$sock" kill-server 2>/dev/null
    rc=1
    [[ -s $rcfile ]] && rc=$(<"$rcfile")
    rm -f -- "$rcfile" "$launcher"
    return "$rc"
}

# ---- 쿼리 목록 ----------------------------------------------------------------
# → QP_FILES, QP_TITLES, QP_SRC(공용/개인)
qp_collect() {
    local fam=$1 engine=$2 f base title eng d src k
    QP_FILES=(); QP_TITLES=(); QP_SRC=()
    qp_family_key "$fam" "$engine"
    local -A seen=()
    local -a dirs=("$APP_DIR/queries/$QP_DIRNAME:개인" "$QUERY_DIR/$QP_DIRNAME:공용")
    local -a all=()
    for d in "${dirs[@]}"; do
        src=${d##*:}; d=${d%:*}
        [[ -d $d ]] || continue
        for f in "$d"/*.sql; do
            [[ -f $f ]] || continue
            base=$(basename -- "$f")
            [[ -n ${seen[$base]+x} ]] && continue      # 같은 이름이면 개인 쪽 우선
            seen[$base]=1
            all+=("$base"$'\t'"$f"$'\t'"$src")
        done
    done
    while IFS=$'\t' read -r base f src; do
        [[ -z $f ]] && continue
        title=$(sed -n 's/^--[[:space:]]*title:[[:space:]]*//p' "$f" | head -n1)
        eng=$(sed -n 's/^--[[:space:]]*engine:[[:space:]]*//p' "$f" | head -n1)
        [[ -n $eng && " ${eng,,} " != *" $QP_KEY "* ]] && continue
        QP_FILES+=("$f"); QP_TITLES+=("${title:-${base%.sql}}"); QP_SRC+=("$src")
    done < <(printf '%s\n' "${all[@]}" | sort)
}

# 쿼리 본문 (title/param/engine 주석 줄 제외)
qp_body() {
    grep -v -E '^--[[:space:]]*(title|param|engine|vertical):' -- "$1"
}

# ---- 자리표시자 ---------------------------------------------------------------
QP_RE='\{\{([A-Za-z_][A-Za-z0-9_]*)(:(str|list|num|raw))?(=([^}]*))?\}\}'

qp_last_get() {   # $1 = 키
    [[ -f $QP_PARAM_FILE ]] || return 0
    awk -F'\t' -v k="$1" '$1 == k { v = $2 } END { if (v != "") print v }' "$QP_PARAM_FILE"
}
qp_last_set() {   # $1 = 키, $2 = 값 (키별 마지막 값만 유지)
    mkdir -p -- "$STATE_DIR" 2>/dev/null || return 0
    local tmp="$QP_PARAM_FILE.tmp"
    { [[ -f $QP_PARAM_FILE ]] && awk -F'\t' -v k="$1" '$1 != k' "$QP_PARAM_FILE"; printf '%s\t%s\n' "$1" "${2//$'\n'/ }"; } > "$tmp" \
        && mv -f -- "$tmp" "$QP_PARAM_FILE" && chmod 600 -- "$QP_PARAM_FILE" 2>/dev/null
}

qp_quote() { local v=${1//\'/\'\'}; printf "'%s'" "$v"; }

# 입력값을 형식에 맞게 변환 → QP_VALUE (형식 오류면 1)
qp_format() {
    local type=$1 val=$2 item out="" sep=""
    case $type in
        str)  QP_VALUE=$(qp_quote "$val") ;;
        num)  [[ $val =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || return 1; QP_VALUE=$val ;;
        list) local -a items=()
              IFS=',' read -r -a items <<< "$val"
              for item in "${items[@]}"; do
                  item=$(trim "$item"); [[ -z $item ]] && continue
                  out+="$sep$(qp_quote "$item")"; sep=", "
              done
              [[ -n $out ]] || return 1
              QP_VALUE=$out ;;
        *)    QP_VALUE=$val ;;
    esac
}

# 쿼리 파일의 자리표시자를 차례로 물어 채움 → QP_SQL (취소 시 1)
qp_fill() {
    local file=$1 fam=$2 text rest name type def desc key last prompt val
    text=$(qp_body "$file")
    local -a names=() types=() defs=()
    local -A seen=() descs=() values=()
    while IFS= read -r line; do
        [[ $line =~ ^--[[:space:]]*param:[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*(.*)$ ]] && descs[${BASH_REMATCH[1]}]=${BASH_REMATCH[2]}
    done < "$file"
    rest=$text
    while [[ $rest =~ $QP_RE ]]; do
        name=${BASH_REMATCH[1]}
        if [[ -z ${seen[$name]+x} ]]; then
            seen[$name]=1; names+=("$name"); types+=("${BASH_REMATCH[3]:-raw}"); defs+=("${BASH_REMATCH[5]}")
        fi
        rest=${rest#*"${BASH_REMATCH[0]}"}
    done

    if ((${#names[@]})); then
        echo "  ${C_DIM}값 입력 (엔터: [기본값] 사용, 취소: Ctrl-C)${C_RST}"
        local k
        for k in "${!names[@]}"; do
            name=${names[k]}; type=${types[k]}; def=${defs[k]}; desc=${descs[$name]:-}
            key="$fam:$name"
            last=$(qp_last_get "$key")
            [[ -n $last ]] && def=$last
            # 설명은 따로 한 줄로 (좁은 패널에서 긴 프롬프트가 줄바꿈되면 readline 표시가 깨짐)
            local hint=$desc
            [[ $type == list && $hint != *쉼표* ]] && hint+="${hint:+ · }쉼표로 여러 개"
            [[ -n $hint ]] && echo "  ${C_DIM}# ${hint}${C_RST}"
            prompt="  ${name}"
            [[ -n $def ]] && prompt+=" [${def}]"
            prompt+=": "
            while true; do
                QP_CANCEL=0
                # readline(read -e) 은 trap 이 걸린 상태에선 Ctrl-C 로 끝나지 않아 서브셸에서 읽음
                if ! val=$(trap - INT; IFS= read -r -e -p "$prompt" v && printf '%s' "$v") || ((QP_CANCEL)); then
                    echo; return 1
                fi
                val=$(trim "$val")
                [[ -z $val ]] && val=$def
                if [[ -z $val ]]; then msg_warn "값이 필요합니다."; continue; fi
                if ! qp_format "$type" "$val"; then
                    [[ $type == num ]] && msg_warn "숫자를 입력하세요." || msg_warn "값이 필요합니다."
                    continue
                fi
                break
            done
            values[$name]=$QP_VALUE
            qp_last_set "$key" "$val"
        done
    fi

    # 치환 (같은 이름이 여러 번 나와도 모두)
    QP_SQL=""
    rest=$text
    while [[ $rest =~ $QP_RE ]]; do
        QP_SQL+=${rest%%"${BASH_REMATCH[0]}"*}
        QP_SQL+=${values[${BASH_REMATCH[1]}]}
        rest=${rest#*"${BASH_REMATCH[0]}"}
    done
    QP_SQL+=$rest
    # 앞뒤 빈 줄 정리
    QP_SQL=$(printf '%s\n' "$QP_SQL" | awk '{ a[NR] = $0 } NF && !s { s = NR } NF { e = NR } END { for (i = s; i <= e; i++) print a[i] }')
    return 0
}

# 한 줄로 (주석 제거 후 공백으로 이어 붙임) - 왼쪽 클라이언트 입력 줄에 넣기 위함
qp_oneline() {
    local fam=$1 sql=$2 line out="" ch k inq=0 cut
    while IFS= read -r line; do
        [[ $fam == mysql && $line =~ ^[[:space:]]*# ]] && continue
        cut=""
        inq=0
        for ((k = 0; k < ${#line}; k++)); do
            ch=${line:k:1}
            if ((inq)); then
                [[ $ch == "'" ]] && inq=0
            else
                [[ $ch == "'" ]] && inq=1
                if [[ $ch == "-" && ${line:k+1:1} == "-" ]]; then break; fi
                # 따옴표 밖의 연속 공백은 하나로 (정렬용 공백 정리)
                [[ $ch == [[:space:]] && ${cut: -1} == [[:space:]] ]] && continue
                [[ $ch == $'\t' ]] && ch=' '
            fi
            cut+=$ch
        done
        cut=$(trim "$cut")
        [[ -n $cut ]] && out+="$cut "
    done <<< "$sql"
    out=$(trim "$out")
    printf '%s' "$out"
}

# 시스템 클립보드 (있으면)
qp_clipboard() {
    local t
    for t in pbcopy clip.exe wl-copy; do
        command -v "$t" >/dev/null 2>&1 && { printf '%s' "$1" | "$t" 2>/dev/null; return 0; }
    done
    command -v xclip >/dev/null 2>&1 && { printf '%s' "$1" | xclip -selection clipboard 2>/dev/null; return 0; }
    return 1
}

# ---- 패널 화면 ----------------------------------------------------------------
#   dbctl.sh --qpanel <fam> <engine> <prod 0|1> <왼쪽 pane id> <커넥션 이름>
qpanel_main() {
    local fam=$1 engine=$2 prod=$3 target=$4 label=$5
    local mode=${SET[QUERY_SEND]:-insert} k sel n f act
    trap 'QP_CANCEL=1' INT
    qp_family_key "$fam" "$engine"
    while true; do
        clear_screen
        printf '%s 자주 쓰는 쿼리%s  %s%s 공통 · %s%s' "$C_B$C_CYN" "$C_RST" "$C_DIM" "$QP_DIRNAME" "$label" "$C_RST"
        ((prod)) && printf '  %s[운영]%s' "$C_RED$C_B" "$C_RST"
        echo
        printf '  보내기: %s' "$(qp_mode_label "$mode")"
        ((prod)) && [[ $mode == execute ]] && printf '  %s(운영 DB → 입력만)%s' "$C_RED" "$C_RST"
        echo; echo
        qp_collect "$fam" "$engine"
        if fzf_enabled && ((${#QP_FILES[@]})); then
            sel=$(for k in "${!QP_FILES[@]}"; do
                      printf '%s\t%s %s\n' "${QP_FILES[k]}" "${QP_TITLES[k]}" "$([[ ${QP_SRC[k]} == 개인 ]] && echo '[개인]')"
                  done | fzf --delimiter=$'\t' --with-nth=2 --reverse --height=100% --prompt="쿼리> " \
                             --header="$label$( ((prod)) && echo ' [운영]') · 보내기: $(qp_mode_label "$mode")"$'\n'"Enter: 선택  Ctrl-N: 새 쿼리  Ctrl-E: 편집  Esc: 새로고침" \
                             --expect=ctrl-n,ctrl-e \
                             --preview="grep -v -E '^--[[:space:]]*(title|param|engine|vertical):' {1}" \
                             --preview-window='down:55%:wrap')
            act=$(head -n1 <<< "$sel"); f=$(sed -n '2p' <<< "$sel"); f=${f%%$'\t'*}
            case $act in
                ctrl-n) qp_new "$fam"; continue ;;
                ctrl-e) [[ -n $f ]] && qp_edit "$f"; continue ;;
            esac
            [[ -z $f ]] && { sleep 0.2; continue; }
        else
            if ((${#QP_FILES[@]} == 0)); then
                msg_info "쿼리가 없습니다. n 을 눌러 추가하세요."
                echo "  ${C_DIM}공용: $QUERY_DIR/$QP_DIRNAME/${C_RST}"
                echo "  ${C_DIM}개인: $APP_DIR/queries/$QP_DIRNAME/${C_RST}"
            fi
            for k in "${!QP_FILES[@]}"; do
                printf '  %s%2d)%s %s' "$C_B" $((k + 1)) "$C_RST" "${QP_TITLES[k]}"
                [[ ${QP_SRC[k]} == 개인 ]] && printf ' %s[개인]%s' "$C_DIM" "$C_RST"
                echo
            done
            echo
            echo "  ${C_DIM}번호: 선택   n: 새 쿼리   e번호: 편집 (예: e2)   엔터: 새로고침${C_RST}"
            QP_CANCEL=0
            read -r -e -p "  > " n || { sleep 1; continue; }
            n=$(trim "$n")
            case $n in
                '') continue ;;
                n|N) qp_new "$fam"; continue ;;
                e[0-9]*|E[0-9]*) n=${n:1}
                     ((n >= 1 && n <= ${#QP_FILES[@]})) && qp_edit "${QP_FILES[n - 1]}"; continue ;;
            esac
            if [[ ! $n =~ ^[0-9]+$ ]] || ((n < 1 || n > ${#QP_FILES[@]})); then continue; fi
            f=${QP_FILES[n - 1]}
        fi
        qp_use "$f" "$fam" "$prod" "$target" "$mode"
    done
}

qp_mode_label() {
    case $1 in
        execute) echo "바로 실행" ;;
        copy)    echo "복사만" ;;
        *)       echo "왼쪽에 입력만 (Enter 는 직접)" ;;
    esac
}

# 쿼리 하나 사용: 값 입력 → 미리보기 → 보내기
qp_use() {
    local f=$1 fam=$2 prod=$3 target=$4 mode=$5 title one a tmp ed
    title=$(sed -n 's/^--[[:space:]]*title:[[:space:]]*//p' "$f" | head -n1)
    clear_screen
    echo "${C_B}[ ${title:-$(basename -- "$f")} ]${C_RST}"
    echo
    qp_fill "$f" "$fam" || return 0
    while true; do
        echo
        echo "${C_DIM}------------------------------------------------------------${C_RST}"
        printf '%s\n' "$QP_SQL"
        echo "${C_DIM}------------------------------------------------------------${C_RST}"
        printf '  %sEnter%s: %s   %si%s: 입력   %sx%s: 실행   %sc%s: 복사   %se%s: 편집   %sq%s: 취소\n' \
            "$C_B" "$C_RST" "$(qp_mode_label "$mode")" "$C_B" "$C_RST" "$C_B" "$C_RST" "$C_B" "$C_RST" "$C_B" "$C_RST" "$C_B" "$C_RST"
        QP_CANCEL=0
        read -r -n1 -s a || return 0
        ((QP_CANCEL)) && return 0
        [[ -z $a ]] && case $mode in execute) a=x ;; copy) a=c ;; *) a=i ;; esac
        case $a in
            i|I|x|X)
                one=$(qp_oneline "$fam" "$QP_SQL")
                if [[ $fam == ora && ${#one} -gt 2400 ]]; then
                    msg_warn "sqlplus 는 한 줄 2499자까지만 받아서 복사로 대신합니다."
                    qp_copy; return 0
                fi
                if [[ $a == [xX] ]] && ((prod)); then
                    msg_warn "운영 DB 라서 실행하지 않고 입력만 합니다. 왼쪽에서 확인 후 Enter 를 누르세요."
                    a=i; sleep 1.5
                fi
                qp_type "$target" "$one"
                [[ $a == [xX] ]] && tmux send-keys -t "$target" Enter
                tmux select-pane -t "$target"
                return 0 ;;
            c|C) qp_copy; return 0 ;;
            e|E)
                tmp=$(mktemp_ext "$SESSION_TMP/qedit" .sql) || continue
                printf '%s\n' "$QP_SQL" > "$tmp"
                ed=${VISUAL:-${EDITOR:-$(command -v vim || command -v vi || command -v nano)}}
                $ed "$tmp"
                QP_SQL=$(<"$tmp"); rm -f -- "$tmp" ;;
            q|Q) return 0 ;;
        esac
    done
}

# 왼쪽 창에 글자 그대로 입력. tmux 는 인자 끝의 ';' 를 명령 구분자로 읽으므로 따로 보냄
qp_type() {
    local target=$1 text=$2
    if [[ $text == *';' ]]; then
        tmux send-keys -t "$target" -l -- "${text%;}"
        tmux send-keys -t "$target" -l -- '\;'
    else
        tmux send-keys -t "$target" -l -- "$text"
    fi
}

qp_copy() {
    printf '%s\n' "$QP_SQL" | tmux load-buffer - 2>/dev/null
    if qp_clipboard "$QP_SQL"; then msg_ok "클립보드에 복사했습니다. 왼쪽 창에 붙여넣으세요."
    else msg_ok "tmux 버퍼에 복사했습니다. 왼쪽 창에서 Ctrl-b ] 로 붙여넣기"; fi
    sleep 1.5
}

qp_editor() { ${VISUAL:-${EDITOR:-$(command -v vim || command -v vi || command -v nano)}} "$@"; }

# 새 쿼리 (개인 폴더)
qp_new() {
    local fam=$1 dir f
    qp_family_key "$fam" ""
    dir="$APP_DIR/queries/$QP_DIRNAME"
    mkdir -p -- "$dir" || return
    f="$dir/my_$(date +%Y%m%d_%H%M%S).sql"
    cat > "$f" <<'EOF'
-- title: 새 쿼리 (제목을 바꾸세요)
-- param: user 조회할 사용자
--
-- 자리표시자: {{이름:str}} 'a'   {{이름:list}} 'a', 'b'   {{이름:num}} 숫자   {{이름}} 그대로
--            {{이름=기본값}} 처럼 기본값 지정 가능
SELECT 1
  FROM dual_or_table
 WHERE col = {{user:str}};
EOF
    local before; before=$(cksum < "$f")
    qp_editor "$f"
    [[ $(cksum < "$f") == "$before" ]] && rm -f -- "$f"
}

# 편집 (공용 쿼리는 개인 폴더로 복사한 뒤 편집 → git 업데이트와 충돌하지 않음)
qp_edit() {
    local f=$1 dir
    if [[ $f != "$APP_DIR/queries/"* ]]; then
        dir="$APP_DIR/queries/$(basename -- "$(dirname -- "$f")")"
        mkdir -p -- "$dir" && cp -- "$f" "$dir/" && f="$dir/$(basename -- "$f")"
    fi
    qp_editor "$f"
}
