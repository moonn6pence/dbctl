# shellcheck shell=bash
# =============================================================================
#  lib/history.sh - 접속 이력 기록 / 최근 접속 목록
#  형식(TSV): epoch  folder  name  exit_code
# =============================================================================

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dbctl"
HISTORY_FILE="$STATE_DIR/history"
HISTORY_MAX_LINES=1000

history_add() {
    local i=$1 rc=$2
    mkdir -p -- "$STATE_DIR" 2>/dev/null || return 0
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "${C_FOLDER[i]}" "${C_NAME[i]}" "$rc" >> "$HISTORY_FILE" 2>/dev/null || return 0
    chmod 600 -- "$HISTORY_FILE" 2>/dev/null
    # 파일이 커지면 최근 절반만 유지
    local n
    n=$(wc -l < "$HISTORY_FILE" 2>/dev/null) || return 0
    if ((n > HISTORY_MAX_LINES)); then
        tail -n $((HISTORY_MAX_LINES / 2)) "$HISTORY_FILE" > "$HISTORY_FILE.tmp" && mv -f -- "$HISTORY_FILE.tmp" "$HISTORY_FILE"
    fi
}

# 최근 접속 (중복 제거, 최신순) → RECENT_IDX, RECENT_TS
# conf 에서 삭제된 커넥션은 제외
history_recent() {
    RECENT_IDX=(); RECENT_TS=()
    [[ -f $HISTORY_FILE ]] || return 0
    local -A seen=()
    local -a lines=()
    local ts folder name rc idx key k
    mapfile -t lines < "$HISTORY_FILE"
    # 최신 줄부터 (tac 이 없는 macOS 도 동작하도록 배열로 역순 처리)
    for ((k = ${#lines[@]} - 1; k >= 0; k--)); do
        IFS=$'\t' read -r ts folder name rc <<< "${lines[k]}"
        [[ -z $name ]] && continue
        key="$folder"$'\t'"$name"
        [[ -n ${seen[$key]+x} ]] && continue
        seen[$key]=1
        idx=$(find_conn "$folder" "$name") || continue
        RECENT_IDX+=("$idx"); RECENT_TS+=("$ts")
        ((${#RECENT_IDX[@]} >= SET[RECENT_SIZE])) && break
    done
}

history_clear() { rm -f -- "$HISTORY_FILE"; }
