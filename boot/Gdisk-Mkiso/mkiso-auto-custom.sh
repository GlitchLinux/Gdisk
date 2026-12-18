#!/bin/bash
# ====================================================================
#  mkiso-auto-custom.sh  -  Gdisk v3.2 ISO Compiler, unattended
#                           (portable: Linux + Windows)
# --------------------------------------------------------------------
#  Non-interactive build of the Gdisk tree these scripts live in:
#    - boot/grub/gdisk.cfg is used as grub.cfg
#    - the tree's own prebuilt boot/grub/efi.img is the UEFI image
#      (built on the fly if the tree has none)
#    - label Gdisk-v3.2, output Gdisk-v3.2.iso
#
#  Unlike the old version nothing is written into the source tree
#  or to / : grub.cfg and eltorito.img are grafted into the ISO.
#
#  Usage:
#    mkiso-auto-custom.sh                        # auto-detect tree
#    mkiso-auto-custom.sh /path/to/source [out.iso]
#    mkiso-auto-custom.cmd E:\                   # Windows
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/mkiso-common.sh"

ISO_LABEL="${ISO_LABEL:-Gdisk-v3.2}"

banner "Gdisk v3.2" "ISO Compiler"
need xorriso mkfs.vfat mmd mcopy base64 awk truncate

resolve_src "${1:-}" auto
msg "Source: ${HL}$(showpath "$GDISK_SRC")${NC}"
resolve_out "${2:-}" "Gdisk-v3.2.iso" 0
msg "Output: ${HL}$(showpath "$ISO_OUTPUT")${NC}"

echo
validate_src
pick_grubcfg gdisk
make_workdir

msg "Building BIOS El Torito boot image..."
make_eltorito

if [ -f "$GDISK_SRC/boot/grub/efi.img" ]; then
    EFI_SRC="$GDISK_SRC/boot/grub/efi.img"
    msg "UEFI boot image: using prebuilt boot/grub/efi.img ($(stat -c%s "$EFI_SRC") bytes)"
else
    warn "no prebuilt boot/grub/efi.img - building one"
    make_efi_img
    EFI_SRC="$WORK_DIR/efi.img"
fi

build_iso9660 "-iso-level 3" "$EFI_SRC"
iso_result

line="ISO Build saved to: $(showpath "$ISO_OUTPUT")"
if command -v borderize >/dev/null 2>&1; then
    echo "$line" | borderize
else
    printf '+-%s-+\n| %s |\n+-%s-+\n' "${line//?/-}" "$line" "${line//?/-}"
fi
echo
# the Windows launcher pauses on double-click; keep the old pause on Linux
if [ "$IS_WIN" -eq 0 ] && [ -t 0 ]; then read -r _; fi
