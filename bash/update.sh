#!/usr/bin/env bash
# =============================================================================
#  update.sh - dbctl (bash 버전) 업데이트 / Update dbctl from a zip, tar.gz or folder
#
#  git 을 쓸 수 없는 환경(폐쇄망 등)에서, 반입한 zip / tar.gz / 압축을 푼 폴더로
#  설치 폴더를 교체합니다. git clone 으로 설치했다면 `git pull` 을 쓰세요.
#
#  사용법 / Usage:
#    update.sh <zip | tar.gz | 폴더>      설치 폴더를 새 버전으로 교체
#    update.sh --rollback                 직전 백업으로 되돌리기
#
#  옵션 / Options:
#    --dest DIR   설치 폴더 (기본: 이 스크립트가 들어 있는 dbctl 폴더)
#    --keep N     남길 백업 개수 (기본 3, 0 = 모두 보관)
#    -y, --yes    확인 없이 진행
#    -h, --help   도움말
#
#  하는 일:
#    1) 새 버전 확인 (bash/dbctl.sh 가 있는지, 현재/새 버전 표시)
#    2) 기존 폴더를 <dbctl>.bak.<시각> 으로 이름 변경 → 새 버전 배치
#    3) 직접 추가한 sql/ 프리셋, queries/ 공용 쿼리, modules/ 파일 중 새 버전에 없는 것을 복원
#    4) CRLF 줄바꿈 보정, 실행 권한, ~/bin/dbctl 링크가 없으면 생성
#    5) 오래된 백업 정리
#  conf, 설정, 이력은 설치 폴더 밖(~/.config/dbctl, ~/.local/state/dbctl)에 있어 그대로 유지됩니다.
# =============================================================================

set -u

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    R=$'\e[0m'; B=$'\e[1m'; RED=$'\e[31m'; GRN=$'\e[32m'; YEL=$'\e[33m'; CYN=$'\e[36m'
else
    R=""; B=""; RED=""; GRN=""; YEL=""; CYN=""
fi
info() { printf '%s[INFO]%s  %s\n' "$CYN" "$R" "$*"; }
ok()   { printf '%s[OK]%s    %s\n' "$GRN" "$R" "$*"; }
warn() { printf '%s[WARN]%s  %s\n' "$YEL" "$R" "$*" >&2; }
die()  { printf '%s[ERROR]%s %s\n' "$RED" "$R" "$*" >&2; exit 1; }

usage() { sed -n '4,22p' "$0" | sed 's/^# \{0,2\}//'; exit 0; }

# ---- 이 스크립트의 실제 위치 (심볼릭 링크 따라가기) -----------------------------
self=${BASH_SOURCE[0]}
while [[ -L $self ]]; do
    d=$(cd -P -- "$(dirname -- "$self")" && pwd)
    self=$(readlink -- "$self")
    [[ $self != /* ]] && self="$d/$self"
done
SCRIPT_DIR=$(cd -P -- "$(dirname -- "$self")" && pwd)

# ---- 인자 --------------------------------------------------------------------
SRC=""; DEST=""; KEEP=3; YES=0; ROLLBACK=0
while (($#)); do
    case $1 in
        --dest)     DEST=${2:-}; shift ;;
        --keep)     KEEP=${2:-}; shift ;;
        -y|--yes)   YES=1 ;;
        --rollback) ROLLBACK=1 ;;
        -h|--help)  usage ;;
        -*)         die "알 수 없는 옵션: $1 (update.sh --help)" ;;
        *)          SRC=$1 ;;
    esac
    shift
done
[[ $KEEP =~ ^[0-9]+$ ]] || die "--keep 값은 숫자여야 합니다: $KEEP"
[[ -z $DEST ]] && DEST=$(dirname -- "$SCRIPT_DIR")       # bash/ 의 상위 = dbctl 설치 폴더
[[ $DEST != /* ]] && DEST="$PWD/$DEST"
DEST=${DEST%/}
PARENT=$(dirname -- "$DEST")
NAME=$(basename -- "$DEST")

confirm() {
    ((YES)) && return 0
    local a
    read -rp "$1 (y/N): " a || return 1
    [[ $a =~ ^[yY]([eE][sS])?$ ]]
}

get_version() {   # $1 = dbctl 폴더 → bash 버전 문자열
    tr -d '\r' < "$1/bash/dbctl.sh" 2>/dev/null | sed -n 's/^VERSION="\(.*\)"$/\1/p' | head -n1
}

latest_backup() {
    ls -1d "$PARENT/$NAME".bak.* 2>/dev/null | sort | tail -n1
}

# ---- 되돌리기 ----------------------------------------------------------------
if ((ROLLBACK)); then
    bak=$(latest_backup)
    [[ -n $bak ]] || die "백업이 없습니다: $PARENT/$NAME.bak.*"
    info "현재: $DEST ($(get_version "$DEST"))"
    info "백업: $bak ($(get_version "$bak"))"
    confirm "백업으로 되돌릴까요?" || { info "취소했습니다."; exit 0; }
    cd "$PARENT" || exit 1
    failed="$DEST.failed.$(date +%Y%m%d_%H%M%S)"
    i=1; base=$failed
    while [[ -e $failed ]]; do failed="${base}_$i"; i=$((i + 1)); done
    [[ -e $DEST ]] && { mv -- "$DEST" "$failed" || die "현재 폴더 이름 변경 실패"; }
    mv -- "$bak" "$DEST" || die "백업 복원 실패"
    ok "되돌렸습니다: $(get_version "$DEST")  (교체 전 폴더: $failed)"
    exit 0
fi

# ---- 확인 --------------------------------------------------------------------
[[ -n $SRC ]] || die "새 버전 zip / tar.gz / 폴더를 지정하세요. 예: update.sh /mnt/c/transfer/dbctl-20261209.zip"
[[ -e $SRC ]] || die "파일이 없습니다: $SRC"
[[ $SRC != /* ]] && SRC="$PWD/$SRC"

if [[ -d $DEST/.git ]]; then
    die "$DEST 는 git clone 입니다. 'git -C $DEST pull' 로 업데이트하세요."
fi
case $DEST in
    /mnt/[a-z]/*) warn "$DEST 는 Windows 드라이브입니다. Windows 에서 PowerShell 의 update.ps1 로 업데이트하는 것을 권장합니다." ;;
esac

WORK=$(mktemp -d "$PARENT/.dbctl_update.XXXXXX" 2>/dev/null || mktemp -d "${TMPDIR:-/tmp}/dbctl_update.XXXXXX") \
    || die "작업 폴더를 만들 수 없습니다."
cleanup() { [[ -n ${WORK:-} && -d $WORK ]] && rm -rf -- "$WORK"; }
trap cleanup EXIT

# ---- 새 버전 풀기 ------------------------------------------------------------
if [[ -d $SRC ]]; then
    cp -R -- "$SRC" "$WORK/src" || die "폴더 복사 실패: $SRC"
else
    mkdir -p "$WORK/src"
    case ${SRC,,} in
        *.zip)
            if command -v unzip >/dev/null 2>&1; then
                unzip -q -- "$SRC" -d "$WORK/src" || die "압축 해제 실패: $SRC"
            elif command -v bsdtar >/dev/null 2>&1; then
                bsdtar -xf "$SRC" -C "$WORK/src" || die "압축 해제 실패: $SRC"
            elif command -v python3 >/dev/null 2>&1; then
                python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$SRC" "$WORK/src" \
                    || die "압축 해제 실패: $SRC"
            else
                die "zip 을 풀 도구(unzip, bsdtar, python3)가 없습니다. Windows 에서 압축을 푼 폴더를 지정하세요."
            fi ;;
        *.tar.gz|*.tgz) tar -xzf "$SRC" -C "$WORK/src" || die "압축 해제 실패: $SRC" ;;
        *) die "지원하지 않는 형식입니다 (zip, tar.gz, 폴더): $SRC" ;;
    esac
fi

# 압축 안 최상위 폴더 이름(dbctl, dbctl-main 등)에 상관없이 bash/dbctl.sh 가 있는 폴더를 찾음
NEW=""
if [[ -f $WORK/src/bash/dbctl.sh ]]; then
    NEW="$WORK/src"
else
    for d in "$WORK"/src/*/; do
        [[ -f ${d}bash/dbctl.sh ]] && { NEW=${d%/}; break; }
    done
fi
[[ -n $NEW ]] || die "dbctl 이 아닌 것 같습니다 (bash/dbctl.sh 없음): $SRC"

OLD_VER=$(get_version "$DEST"); NEW_VER=$(get_version "$NEW")
echo
echo "  설치 폴더 : ${B}$DEST${R}"
echo "  현재 버전 : ${OLD_VER:-(설치 안 됨)}"
echo "  새 버전   : ${B}${NEW_VER:-?}${R}"
echo
[[ -n $OLD_VER && $OLD_VER == "$NEW_VER" ]] && warn "같은 버전입니다. (PowerShell 버전만 바뀐 경우일 수 있습니다)"
confirm "업데이트할까요?" || { info "취소했습니다."; exit 0; }

# ---- 교체 --------------------------------------------------------------------
{ mkdir -p -- "$PARENT" && cd -- "$PARENT"; } || die "상위 폴더로 이동 실패: $PARENT"
BAK=""
if [[ -e $DEST ]]; then
    BAK="$DEST.bak.$(date +%Y%m%d_%H%M%S)"
    i=1; base=$BAK
    while [[ -e $BAK ]]; do BAK="${base}_$i"; i=$((i + 1)); done    # 같은 초에 다시 실행해도 겹치지 않게
    mv -- "$DEST" "$BAK" || die "기존 폴더 백업(이름 변경) 실패: $DEST"
fi
if ! mv -- "$NEW" "$DEST"; then
    [[ -n $BAK ]] && mv -- "$BAK" "$DEST"
    die "새 버전 배치 실패. 기존 폴더를 되돌렸습니다."
fi

# Windows 를 거치며 CRLF 로 바뀐 경우 대비 (macOS 와 리눅스 모두 동작하는 방식) + 실행 권한
for f in "$DEST"/bash/*.sh "$DEST"/bash/lib/*.sh "$DEST"/bash/modules/*.sh; do
    [[ -f $f ]] || continue
    if grep -q $'\r' "$f"; then tr -d '\r' < "$f" > "$f.tmp" && mv -f -- "$f.tmp" "$f"; fi
done
chmod +x "$DEST/bash/dbctl.sh" "$DEST/bash/update.sh" 2>/dev/null

# 직접 추가한 파일 복원: 백업에만 있고 새 버전에 없는 파일
if [[ -n $BAK ]]; then
    restored=0
    for sub in sql queries bash/modules powershell/modules; do
        [[ -d $BAK/$sub ]] || continue
        while IFS= read -r f; do
            rel=${f#"$BAK/"}
            if [[ ! -e $DEST/$rel ]]; then
                mkdir -p -- "$(dirname -- "$DEST/$rel")" && cp -p -- "$f" "$DEST/$rel" && {
                    info "복원: $rel"; restored=$((restored + 1)); }
            fi
        done < <(find "$BAK/$sub" -type f 2>/dev/null)
    done
    ((restored)) && ok "직접 추가한 파일 ${restored}개를 새 버전으로 옮겼습니다."
fi

# ~/bin/dbctl 링크 (없을 때만 생성)
if [[ ! -e $HOME/bin/dbctl && ! -L $HOME/bin/dbctl ]]; then
    mkdir -p "$HOME/bin" && ln -s "$DEST/bash/dbctl.sh" "$HOME/bin/dbctl" && info "링크 생성: ~/bin/dbctl → $DEST/bash/dbctl.sh"
fi
case ":$PATH:" in
    *":$HOME/bin:"*) ;;
    *) warn "~/bin 이 PATH 에 없습니다. ~/.bashrc (macOS 는 ~/.zshrc 또는 ~/.bash_profile) 에 다음을 추가하세요:"
       echo "        export PATH=\"\$HOME/bin:\$PATH\"" ;;
esac

# 오래된 백업 정리
if ((KEEP > 0)); then
    baks=()
    while IFS= read -r b; do baks+=("$b"); done < <(ls -1d "$PARENT/$NAME".bak.* 2>/dev/null | sort)
    for ((k = 0; k < ${#baks[@]} - KEEP; k++)); do
        [[ -d ${baks[k]} ]] && rm -rf -- "${baks[k]}" && info "오래된 백업 삭제: $(basename -- "${baks[k]}")"
    done
fi

echo
ok "업데이트 완료: ${OLD_VER:-(새로 설치)} → ${NEW_VER}"
[[ -n $BAK ]] && info "문제가 있으면 되돌리기: $DEST/bash/update.sh --rollback"
