#!/bin/bash
# Img2lkrn.sh - pack an MBR-bootable .img into a GRUB-loadable .lkrn
# Keep this script in the same folder as img2lkrn.tar.xz
set -uo pipefail

HERE=$(dirname "$(readlink -f "$0")")
ARCHIVE="$HERE/img2lkrn.tar.xz"

die() { echo "Error: $*" >&2; exit 1; }

# Accept typed, tab-completed or drag-and-dropped paths
clean_path() {
    local p=$1 q="'"
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    case $p in
        "$q"*"$q") p=${p#"$q"}; p=${p%"$q"} ;;
        '"'*'"')   p=${p#\"}; p=${p%\"} ;;
    esac
    # Tab completion escapes spaces with backslashes
    [ -e "$p" ] || p=$(sed 's/\\\(.\)/\1/g' <<< "$p")
    case $p in
        "~")   p=$HOME ;;
        "~/"*) p=$HOME/${p#"~/"} ;;
    esac
    printf '%s' "$p"
}

[ "$(uname -m)" = x86_64 ] || die "img2lkrn needs an x86_64 Linux system"
[ -f "$ARCHIVE" ] || die "img2lkrn.tar.xz not found in $HERE"
command -v xz >/dev/null || die "xz is missing (sudo apt install xz-utils)"

TMP=$(mktemp -d /tmp/img2lkrn.XXXXXX) || die "cannot create a folder in /tmp"
trap 'rm -rf "$TMP"' EXIT
trap 'exit 130' INT TERM
tar -xJf "$ARCHIVE" -C "$TMP" img2lkrn/img2lkrn || die "could not extract $ARCHIVE"
TOOL="$TMP/img2lkrn/img2lkrn"

# Source image
while :; do
    read -r -e -p "Source .img: " SRC || { echo; exit 1; }
    SRC=$(clean_path "$SRC")
    [ -n "$SRC" ] || continue
    [ -f "$SRC" ] || { echo "  Not a file: $SRC"; continue; }
    [ -r "$SRC" ] || { echo "  No read permission: $SRC"; continue; }
    break
done
SRC=$(readlink -f "$SRC")
BASE=$(basename "$SRC")
DEFAULT="$(dirname "$SRC")/${BASE%.*}.lkrn"

# Output file
while :; do
    echo "Default output: $DEFAULT"
    read -r -e -p "Output .lkrn [Enter = default]: " OUT || { echo; exit 1; }
    OUT=$(clean_path "$OUT")
    OUT=${OUT:-$DEFAULT}
    [ -d "$OUT" ] && OUT="${OUT%/}/${BASE%.*}.lkrn"
    case $OUT in *.[lL][kK][rR][nN]) ;; *) OUT="$OUT.lkrn" ;; esac
    DIR=$(dirname "$OUT")
    [ -d "$DIR" ] || { echo "  No such folder: $DIR"; continue; }
    [ -w "$DIR" ] || { echo "  No write permission: $DIR"; continue; }
    [ -d "$OUT" ] && { echo "  That is a folder: $OUT"; continue; }
    [ "$OUT" -ef "$SRC" ] && { echo "  Output cannot be the source image"; continue; }
    if [ -e "$OUT" ]; then
        read -r -p "  $OUT exists. Overwrite? [y/N]: " A || { echo; exit 1; }
        [[ $A == [yY]* ]] || continue
    fi
    break
done
case $OUT in /*) ;; *) OUT="$PWD/$OUT" ;; esac

echo
"$TOOL" -f -o "$OUT" "$SRC" || die "conversion failed"
echo
echo "Done: $OUT"
echo "Load it from GRUB in legacy BIOS mode:  linux16 /path/to/$(basename "$OUT")"
