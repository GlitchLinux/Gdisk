#!/bin/bash
# ====================================================================
#  mkiso-common.sh  -  Gdisk-Mkiso portability layer
# --------------------------------------------------------------------
#  Sourced by the mkiso-*.sh builders. Runs unchanged on:
#    - Linux (bash, xorriso, mtools, dosfstools)
#    - Windows via the bundled portable MSYS2 runtime (bin\usr\bin)
#
#  What changed vs the Linux-only builders:
#    - no root / sudo / loop mount: efi.img is filled with mtools
#    - no rsync staging: the source tree is grafted straight into
#      xorriso, generated files are grafted on top (source untouched)
#    - no system GRUB files: cdboot.img + boot_hybrid.img
#      (Debian GRUB 2.12, grub-pc-bin 2.12-9+deb13u4) are spliced in
#    - Windows paths (D:\foo) accepted everywhere
#
#  Layout (Gdisk v3.2):
#    boot/Gdisk-Mkiso/*.sh + *.cmd      builders + Windows launchers
#    boot/grub/mkiso-bin/bin.tar.xz     portable MSYS2 runtime (Windows)
#    boot/grub/mkiso-bin/mkiso-run.cmd  unpacks it to %LOCALAPPDATA%\Gdisk-Mkiso
#
#  Env overrides (all optional):
#    ISO_LABEL=...        volume label
#    XORRISO_EXTRA="..."  extra args appended to the xorriso call
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

export PATH="/usr/local/sbin:/usr/sbin:/sbin:$PATH"
export MTOOLS_SKIP_CHECK=1

COMMON_SELF="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$COMMON_SELF")"          # <Gdisk>/boot/Gdisk-Mkiso
# Windows runtime unpacked inside a tree (boot/grub/mkiso-bin/bin) never goes into images
RT_REL="boot/grub/mkiso-bin/bin"

IS_WIN=0
case "$(uname -s)" in MSYS*|MINGW*|CYGWIN*) IS_WIN=1 ;; esac

# -------------------- styling --------------------
RED=$'\e[0;31m'; GRN=$'\e[0;32m'; YLW=$'\e[1;33m'
CYN=$'\e[0;36m'; BOLD=$'\e[1m'; DIM=$'\e[2m'; NC=$'\e[0m'
MAGENTA=$'\033[38;5;198m'
HL="$MAGENTA"
RULE_COLOR="$DIM$CYN"

rule() {
    local w; w="$(tput cols 2>/dev/null || echo 60)"
    [ "$w" -gt 70 ] && w=70
    printf "${RULE_COLOR}%*s${NC}\n" "$w" '' | tr ' ' '-'
}
msg()  { echo -e "${GRN}[+]${NC} $*"; }
warn() { echo -e "${YLW}[!]${NC} $*"; }
err()  { echo -e "${RED}[x]${NC} $*"; }
info() { echo -e "${CYN}[i]${NC} $*"; }
die()  { err "$*"; exit 1; }

banner() {
    clear 2>/dev/null || true
    echo
    echo "${CYN} ${BOLD}$1${NC} ❖${NC}${CYN} ${BOLD}$2${NC}"
    echo
    rule
}

# -------------------- cleanup --------------------
CLEANUP_PATHS=()
cleanup() {
    local p
    for p in "${CLEANUP_PATHS[@]}"; do [ -n "$p" ] && rm -rf "$p" 2>/dev/null; done
    return 0
}
trap cleanup EXIT

# -------------------- dependency check --------------------
need() {
    local t found p
    for t in "$@"; do
        found=0
        for p in "$t" "/sbin/$t" "/usr/sbin/$t" "/usr/local/sbin/$t"; do
            command -v "$p" >/dev/null 2>&1 && { found=1; break; }
        done
        [ "$found" -eq 1 ] && continue
        if [ "$IS_WIN" -eq 1 ]; then
            die "missing: $t - runtime incomplete, delete %LOCALAPPDATA%\\Gdisk-Mkiso and run again"
        fi
        case "$t" in
            xorriso)             die "missing: xorriso - install with: apt install xorriso" ;;
            mkfs.vfat)           die "missing: mkfs.vfat - install with: apt install dosfstools" ;;
            mcopy|mmd|mdir)      die "missing: $t - install with: apt install mtools" ;;
            git)                 die "missing: git - install with: apt install git" ;;
            *)                   die "missing required tool: $t" ;;
        esac
    done
}

# -------------------- paths --------------------
# user input -> POSIX path (strips quotes from drag & drop, converts D:\x)
topath() {
    local p="$1"
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    p="${p#\"}"; p="${p%\"}"; p="${p#\'}"; p="${p%\'}"
    if [ "$IS_WIN" -eq 1 ] && [[ "$p" == [A-Za-z]:* || "$p" == *\\* ]]; then
        p="$(cygpath -u "$p")"
    fi
    printf '%s' "$p"
}

# POSIX path -> path a native Windows tool understands (D:/x/y)
nativepath() {
    if [ "$IS_WIN" -eq 1 ]; then cygpath -m "$1"; else printf '%s' "$1"; fi
}

# display form for messages
showpath() {
    if [ "$IS_WIN" -eq 1 ]; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

# is $1 equal to or inside directory $2
inside() { case "$1/" in "$2"/*) return 0 ;; esac; return 1; }

# mtools: the Windows build is a native ucrt64 exe -> pass native paths
# and stop MSYS from rewriting the ::/ image paths
mt() {
    if [ "$IS_WIN" -eq 1 ]; then MSYS2_ARG_CONV_EXCL='*' "$@"; else "$@"; fi
}

# -------------------- Gdisk tree helpers --------------------
is_gdisk_tree() {
    [ -f "$1/boot/grub/i386-pc/core-patched.img" ] &&
    [ -f "$1/EFI/BOOT/BOOTX64.EFI" ] &&
    { [ -f "$1/boot/grub/grub.cfg" ] || [ -f "$1/boot/grub/gdisk.cfg" ]; }
}

# detect_src -> prints a Gdisk tree near this kit, if any
#   (scripts live in <Gdisk>/boot/Gdisk-Mkiso, or run from inside a tree)
detect_src() {
    local cand
    for cand in "$SCRIPT_DIR/../.." "$PWD/../.." "$PWD"; do
        cand="$(readlink -f "$cand" 2>/dev/null)" || continue
        if is_gdisk_tree "$cand"; then printf '%s' "$cand"; return 0; fi
    done
    return 1
}

# resolve_src <given> <auto|ask>   -> sets GDISK_SRC
#   auto: use given / $GDISK_SRC / detected tree, prompt only if none
#   ask : always prompt when not given, detected tree is the default
resolve_src() {
    local given="$1" mode="${2:-auto}" det=""
    if [ -z "$given" ] && [ -n "${GDISK_SRC:-}" ]; then given="$GDISK_SRC"; fi
    if [ -z "$given" ]; then
        det="$(detect_src || true)"
        [ "$mode" = "auto" ] && given="$det"
    fi
    if [ -z "$given" ]; then
        echo
        info "Enter path to Gdisk source directory"
        info "  This should contain boot/grub/ and EFI/BOOT/  (drag & drop works)"
        echo
        if [ -n "$det" ]; then
            read -rp "$(echo -e "${CYN}Gdisk source directory [$(showpath "$det")]: ${NC}")" given
            given="${given:-$det}"
        else
            read -rp "$(echo -e "${CYN}Gdisk source directory: ${NC}")" given
        fi
    fi
    given="$(topath "$given")"
    GDISK_SRC="$(realpath -e "$given" 2>/dev/null)" || die "Directory does not exist: ${given:-<empty>}"
    [ -d "$GDISK_SRC" ] || die "Not a directory: $GDISK_SRC"
    [ -n "$(ls -A "$GDISK_SRC")" ] || die "Directory is empty: $GDISK_SRC"
}

validate_src() {
    msg "Validating source structure..."
    [ -f "$GDISK_SRC/boot/grub/i386-pc/core-patched.img" ] || die "Source missing: boot/grub/i386-pc/core-patched.img"
    [ -f "$GDISK_SRC/EFI/BOOT/BOOTX64.EFI" ]               || die "Source missing: EFI/BOOT/BOOTX64.EFI"
    msg "Source structure validated"
}

# pick_grubcfg <prefer|gdisk>  -> sets GRUB_CFG_SRC
#   prefer: boot/grub/grub.cfg, fall back to gdisk.cfg
#   gdisk : always gdisk.cfg (what mkiso-auto-custom / mkiso-hybrid do)
pick_grubcfg() {
    local g="$GDISK_SRC/boot/grub/grub.cfg" d="$GDISK_SRC/boot/grub/gdisk.cfg"
    case "$1" in
        gdisk)
            [ -f "$d" ] || die "Source missing: boot/grub/gdisk.cfg"
            GRUB_CFG_SRC="$d" ;;
        *)
            if   [ -f "$g" ]; then GRUB_CFG_SRC="$g"
            elif [ -f "$d" ]; then GRUB_CFG_SRC="$d"; warn "no boot/grub/grub.cfg - using gdisk.cfg as grub.cfg"
            else die "Source missing: boot/grub/grub.cfg (and no gdisk.cfg)"
            fi ;;
    esac
}

# default_outdir -> sensible folder outside the source tree
default_outdir() {
    local c
    for c in "$(dirname "$GDISK_SRC")" "$PWD" \
             "$( [ "$IS_WIN" -eq 1 ] && [ -n "${USERPROFILE:-}" ] && cygpath -u "$USERPROFILE")" "${HOME:-}"; do
        [ -n "$c" ] && [ -d "$c" ] && [ -w "$c" ] || continue
        [ "$c" = "/" ] && [ "$IS_WIN" -eq 1 ] && continue          # MSYS / = kit\bin
        inside "$(readlink -f "$c")" "$GDISK_SRC" && continue
        printf '%s' "$(readlink -f "$c")"; return 0
    done
    printf '%s' "$PWD"
}

# resolve_out <given> <default-name> <ask:0|1> [default-dir]  -> sets ISO_OUTPUT, ISO_OUTPUT_DIR
#   ask=1: prompt for the path when not given, and confirm overwrites
resolve_out() {
    local given="$1" name="$2" ask="${3:-0}" ddir="${4:-}" def confirm
    def="${ddir:-$(default_outdir)}/$name"
    if [ -z "$given" ] && [ "$ask" -eq 1 ]; then
        echo
        read -rp "$(echo -e "${CYN}ISO output path [$(showpath "$def")]: ${NC}")" given
    fi
    given="$(topath "${given:-$def}")"
    [ -d "$given" ] && given="$given/$name"
    ISO_OUTPUT_DIR="$(realpath -e "$(dirname "$given")" 2>/dev/null)" || die "Output directory does not exist: $(dirname "$given")"
    ISO_OUTPUT="$ISO_OUTPUT_DIR/$(basename "$given")"
    inside "$ISO_OUTPUT_DIR" "$GDISK_SRC" && die "Output must be outside the source tree ($(showpath "$GDISK_SRC"))"
    if [ -f "$ISO_OUTPUT" ] && [ "$ask" -eq 1 ]; then
        warn "File already exists: $(showpath "$ISO_OUTPUT")"
        read -rp "$(echo -e "${YLW}Overwrite? [y/N]: ${NC}")" confirm
        [[ "${confirm,,}" == "y" ]] || { info "Aborted."; exit 0; }
    fi
    rm -f "$ISO_OUTPUT" 2>/dev/null || true
}

# work dir next to the output (same disk, avoids RAM tmpfs / %TEMP% on C:)
make_workdir() {
    WORK_DIR="$(mktemp -d "$ISO_OUTPUT_DIR/.gdisk-mkiso-build-XXXXXX")" || die "cannot create work dir in $ISO_OUTPUT_DIR"
    CLEANUP_PATHS+=("$WORK_DIR")
}

# -------------------- binary helpers --------------------
# grub_img <cdboot|boot_hybrid> <outfile>   (payloads at the end of this file)
grub_img() {
    local m
    case "$1" in
        cdboot)      m=__CDBOOT_IMG_B64__ ;;
        boot_hybrid) m=__BOOT_HYBRID_IMG_B64__ ;;
        *) die "grub_img: unknown $1" ;;
    esac
    awk -v m="$m" '$0==m{f=1;next} /^__[A-Z0-9_]+__$/{f=0} f' "$COMMON_SELF" | base64 -d > "$2"
}

# write little-endian integer ($2 bytes) at byte offset $3 of file $4
put_le() {
    local val=$1 n=$2 off=$3 file=$4 i hex=""
    for ((i=0; i<n; i++)); do hex+=$(printf '\\x%02x' $(( (val >> (8*i)) & 0xff ))); done
    printf "$hex" | dd of="$file" bs=1 seek="$off" conv=notrunc status=none
}

# -------------------- boot image builders --------------------
# BIOS El Torito: cdboot.img (2048 B) + core-patched.img
make_eltorito() {
    grub_img cdboot "$WORK_DIR/cdboot.img"
    [ "$(stat -c%s "$WORK_DIR/cdboot.img")" -eq 2048 ] || die "cdboot.img payload corrupt"
    cat "$WORK_DIR/cdboot.img" "$GDISK_SRC/boot/grub/i386-pc/core-patched.img" > "$WORK_DIR/eltorito.img"
    msg "BIOS boot image: $(stat -c%s "$WORK_DIR/eltorito.img") bytes"
}

# UEFI El Torito / ESP: 4MB FAT12 with EFI/BOOT/BOOTX64.EFI (no mount)
make_efi_img() {
    local img="$WORK_DIR/efi.img"
    truncate -s 4M "$img"
    mkfs.vfat -F 12 "$img" >/dev/null || die "mkfs.vfat failed"
    mt mmd   -i "$(nativepath "$img")" ::/EFI ::/EFI/BOOT || die "mmd failed"
    mt mcopy -i "$(nativepath "$img")" "$(nativepath "$GDISK_SRC/EFI/BOOT/BOOTX64.EFI")" ::/EFI/BOOT/BOOTX64.EFI \
        || die "mcopy BOOTX64.EFI failed (does it fit in 4MB?)"
    msg "UEFI boot image: 4MB FAT12 with BOOTX64.EFI"
}

# build_iso9660 <iso-level-args> <efi.img source path>
#   Grafts: source tree at /, then eltorito.img, efi.img, grub.cfg on top.
build_iso9660() {
    local levelargs="$1" efisrc="$2"
    grub_img boot_hybrid "$WORK_DIR/boot_hybrid.img"
    [ "$(stat -c%s "$WORK_DIR/boot_hybrid.img")" -eq 512 ] || die "boot_hybrid.img payload corrupt"

    msg "Building hybrid ISO..."
    info "  Source: ${HL}$(showpath "$GDISK_SRC")${NC}"
    info "  Output: ${HL}$(showpath "$ISO_OUTPUT")${NC}"
    info "  Label:  ${HL}$ISO_LABEL${NC}"
    echo

    # shellcheck disable=SC2086
    xorriso -as mkisofs \
        -R -J -joliet-long \
        $levelargs \
        -V "$ISO_LABEL" \
        \
        -m .git -m .gitignore -m .gitattributes \
        -x "$GDISK_SRC/boot/grub/i386-pc/eltorito.img" \
        -x "$GDISK_SRC/boot/grub/efi.img" \
        -x "$GDISK_SRC/boot/grub/grub.cfg" \
        -x "$GDISK_SRC/$RT_REL" \
        \
        -b boot/grub/i386-pc/eltorito.img \
        -no-emul-boot \
        -boot-load-size 4 \
        -boot-info-table \
        --grub2-boot-info \
        \
        --grub2-mbr "$WORK_DIR/boot_hybrid.img" \
        \
        --efi-boot boot/grub/efi.img \
        -efi-boot-part \
        --efi-boot-image \
        \
        --protective-msdos-label \
        \
        ${XORRISO_EXTRA:-} \
        \
        -o "$ISO_OUTPUT" \
        -graft-points \
        "/=$GDISK_SRC" \
        "/boot/grub/i386-pc/eltorito.img=$WORK_DIR/eltorito.img" \
        "/boot/grub/efi.img=$efisrc" \
        "/boot/grub/grub.cfg=$GRUB_CFG_SRC" \
        || die "xorriso failed"
}

iso_result() {
    echo
    [ -f "$ISO_OUTPUT" ] || die "ISO build failed - output file not found"
    rule
    msg "${BOLD}ISO build complete!${NC}"
    rule
    info "File   : ${HL}$(showpath "$ISO_OUTPUT")${NC}"
    info "Size   : ${HL}$(du -h "$ISO_OUTPUT" | cut -f1)${NC}"
    info "Label  : ${HL}$ISO_LABEL${NC}"
    info "Source : ${HL}${SRC_DESC:-$(showpath "$GDISK_SRC")}${NC}"
    echo
    info "Boot methods:"
    info "  BIOS : El Torito CD + isohybrid MBR (patched GRUB2)"
    info "  UEFI : El Torito EFI + GPT ESP (patched GRUB2)"
    echo
    info "Write to USB:"
    info "  Linux  : ${DIM}sudo dd if=$ISO_OUTPUT of=/dev/sdX bs=4M status=progress${NC}"
    info "  Windows: ${DIM}Rufus (DD or ISO mode) / Etcher${NC}"
    echo
}

return 0 2>/dev/null || exit 0

# ====================================================================
#  Spliced payloads (base64) - do not edit below this line
#  __CDBOOT_IMG_B64__      : GRUB 2.12 i386-pc cdboot.img      (2048 B)
#  __BOOT_HYBRID_IMG_B64__ : GRUB 2.12 i386-pc boot_hybrid.img (512 B)
#  from Debian grub-pc-bin 2.12-9+deb13u4
# ====================================================================
__CDBOOT_IMG_B64__
6AAA6zsAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAFsxwI7QvABgjtiOwL7dfC5mi48NAGYJyXR2ZoHB/wcAAGbB6QsuZou3CQDoBQDqAAAg
CGYxwGoQZkZmUGZWaAAIZlBqEGYx/4nmi3wQZjnPdgNmic+JfAJmUbRCzRNzFrRCzRNzENHvdCOJ
fBCJfAK0Qs0TcvCJ+MHgBwFEBmYBfAhmWWYp+XXBg8QSw77qfLQOMduszRA8AHX56/5ubyBib290
IGluZm8AY2Ryb20gcmVhZCBmYWlscwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
__BOOT_HYBRID_IMG_B64__
62OQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJDrSSQSDwkAUr4bfDHAzRNGigyEyXUQvjl86HQB6T0B
RmxvcHB5ALsAcI7DMdu4AQK1ALYAzRNy07YBtU/pmAAAAIAAAAAAAAAAAP/66wX2woB0BfbCcHQC
soDqeXwAADHAjtiO0LwAIPugZHw8/3QCiMJSvoB96BcBvr99tEG7qlXNE1pScj2B+1WqdTeD4QF0
MjHAiUQEQIhE/4lEAscEEABmix6wfWaJXAhmix60fWaJXAzHRAYAcLRCzRNyBbsAcOt2tAjNE3MN
WoTSD4M2/76LfemCAGYPtsaIZP9AZolEBA+20cHiAojoiPRAiUQID7bCwOgCZokEZqG0fWYJwHVO
ZqGwfWYx0mb3NIjRMdJm93QEO0QIfTf+wYjFMMDB6AIIwYjQWojGuwBwjsMx27gBAs0Tch6Mw2Ae
uQABjtsx9r8AgI7G/POlH2H/Jlp8voZ96wO+lX3oNAC+mn3oLgDNGOv+R1JVQiAAR2VvbQBIYXJk
IERpc2sAUmVhZAAgRXJyb3INCgC7AQC0Ds0QrDwAdfTDAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVao=
__END__
