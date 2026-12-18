#!/bin/bash
# ====================================================================
#  gdisk-mkiso.sh  -  Gdisk v3.0 ISO Compiler  (portable: Linux + Windows)
# --------------------------------------------------------------------
#  Fetches the Gdisk git repository and builds a hybrid bootable ISO
#  that uses the patched GRUB2 for both BIOS and UEFI boot.
#
#  BIOS boot: cdboot.img + core-patched.img El Torito
#             boot_hybrid.img MBR for USB isohybrid
#  UEFI boot: 4MB FAT12 efi.img with EFI/BOOT/BOOTX64.EFI
#             GPT EFI System Partition for USB isohybrid
#
#  Fetch: git if available (Git for Windows works), otherwise a
#         GitHub tarball via curl + tar (built into Windows 10/11).
#
#  Usage:
#    gdisk-mkiso.sh                      # -> ./Gdisk-v3.iso
#    gdisk-mkiso.sh /path/to/output.iso  # custom output
#    gdisk-mkiso.cmd D:\ISO\Gdisk.iso    # Windows
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/mkiso-common.sh"

# -------------------- config --------------------
GDISK_REPO="https://github.com/GlitchLinux/Gdisk.git"
GDISK_TARBALL="${GDISK_TARBALL:-https://codeload.github.com/GlitchLinux/Gdisk/tar.gz/refs/heads/main}"
REPO_CACHE="${GDISK_CACHE:-${TMPDIR:-/tmp}/gdisk-mkiso-repo}"
ISO_LABEL="${ISO_LABEL:-Gdisk-v3}"

banner "Gdisk v3.0" "ISO Compiler"
need xorriso mkfs.vfat mmd mcopy base64 awk truncate

# ====================================================================
#  Step 1: Fetch / update Gdisk repository
# ====================================================================
echo
msg "Acquiring Gdisk source files..."
mkdir -p "$(dirname "$REPO_CACHE")"

if command -v git >/dev/null 2>&1; then
    if [ -d "$REPO_CACHE/.git" ]; then
        info "Updating cached repo..."
        git -C "$REPO_CACHE" pull --ff-only 2>/dev/null \
            || { warn "git pull failed, re-cloning..."; rm -rf "$REPO_CACHE"; }
    else
        rm -rf "$REPO_CACHE"
    fi
    if [ ! -d "$REPO_CACHE/.git" ]; then
        info "Cloning ${HL}$GDISK_REPO${NC}"
        # autocrlf off: Git for Windows would otherwise hand GRUB CRLF configs
        git -c core.autocrlf=false clone --depth 1 "$GDISK_REPO" "$REPO_CACHE" \
            || die "git clone failed"
    fi
else
    need curl tar
    info "git not found - downloading tarball"
    info "  ${HL}$GDISK_TARBALL${NC}"
    rm -rf "$REPO_CACHE" "$REPO_CACHE.tgz"
    mkdir -p "$REPO_CACHE"
    curl -fL --retry 3 -o "$REPO_CACHE.tgz" "$GDISK_TARBALL" || die "download failed"
    tar -xzf "$REPO_CACHE.tgz" -C "$REPO_CACHE" --strip-components=1 || die "tar extract failed"
    rm -f "$REPO_CACHE.tgz"
fi
msg "Source ready"

GDISK_SRC="$(readlink -f "$REPO_CACHE")"
validate_src
pick_grubcfg prefer

# ====================================================================
#  Step 2: Output path (default: current directory, like the original)
# ====================================================================
resolve_out "${1:-}" "Gdisk-v3.iso" 0 "$PWD"
make_workdir

# ====================================================================
#  Step 3: Boot images
# ====================================================================
msg "Building BIOS El Torito boot image..."
make_eltorito
msg "Building UEFI boot image (efi.img)..."
make_efi_img

# ====================================================================
#  Step 4: Hybrid ISO
# ====================================================================
build_iso9660 "" "$WORK_DIR/efi.img"

SRC_DESC="$GDISK_REPO"
iso_result
