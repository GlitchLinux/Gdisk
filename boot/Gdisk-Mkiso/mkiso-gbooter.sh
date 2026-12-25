#!/bin/bash
# ====================================================================
#  mkiso-gbooter.sh  -  Gdisk USB ISO Compiler (G-bootmgr + syslinux)
#                       (portable: Linux + Windows)
# --------------------------------------------------------------------
#  Builds the Gdisk ISO meant for USB sticks. BIOS boot always goes
#  through G-bootmgr / syslinux, UEFI through BOOTX64.EFI:
#
#    Rufus "ISO mode" (files copied to FAT32, persistence possible):
#        syslinux.cfg -> lnxboot.img + core.img -> GRUB
#    Raw write (dd, Etcher, Rufus "DD mode"):
#        hybrid MBR -> /G-bootmgr -> GRUB
#
#  Put into the ISO root (the source tree is only read):
#    /G-bootmgr      from boot/grub/i386-pc/G-bootmgr
#    /syslinux.cfg   written below
#    /ldlinux.sys    from boot/Gdisk-Mkiso/ldlinux-4.07.bin (Syslinux 4.07)
#
#  The El Torito record stays: the hybrid MBR and tools like PowerISO
#  use it to find the boot image. Use mkiso-auto-custom for CD/DVD.
#
#  Usage:
#    mkiso-gbooter.sh                        # -> /tmp/Gdisk-v3.2.iso
#    mkiso-gbooter.sh /path/to/source [out.iso]
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/mkiso-common.sh"

ISO_LABEL="${ISO_LABEL:-Gdisk-v3.2}"

banner "Gdisk v3.2" "USB ISO Compiler ${DIM}(G-bootmgr)${NC}"
need xorriso mkfs.vfat mmd mcopy base64 awk truncate

resolve_src "${1:-}" auto
if [ "$IS_WIN" -eq 1 ]; then OUT_DIR=""; else OUT_DIR=/tmp; fi
resolve_out "${2:-}" "Gdisk-v3.2.iso" 0 "$OUT_DIR"
validate_src
pick_grubcfg gdisk

PC="$GDISK_SRC/boot/grub/i386-pc"
LDLINUX="$SCRIPT_DIR/ldlinux-4.07.bin"
for f in "$PC/G-bootmgr" "$PC/core.img" "$PC/lnxboot.img" "$LDLINUX"; do
    [ -f "$f" ] || die "missing: $(showpath "$f")"
done
make_workdir

cat > "$WORK_DIR/syslinux.cfg" <<'EOF'
default grub2_chainload

label grub2_chainload
  linux /boot/grub/i386-pc/lnxboot.img
  initrd /boot/grub/i386-pc/core.img
EOF

EFI_SRC="$GDISK_SRC/boot/grub/efi.img"
if [ ! -f "$EFI_SRC" ]; then make_efi_img; EFI_SRC="$WORK_DIR/efi.img"; fi
grub_img boot_hybrid "$WORK_DIR/boot_hybrid.img"

msg "Building USB ISO..."
info "  Source: ${HL}$(showpath "$GDISK_SRC")${NC}"
info "  Output: ${HL}$(showpath "$ISO_OUTPUT")${NC}"
echo
# shellcheck disable=SC2086
xorriso -as mkisofs \
    -R -J -joliet-long -iso-level 3 \
    -V "$ISO_LABEL" \
    -m .git -m .gitignore -m .gitattributes \
    -x "$GDISK_SRC/boot/grub/i386-pc/eltorito.img" \
    -x "$GDISK_SRC/boot/grub/efi.img" \
    -x "$GDISK_SRC/boot/grub/grub.cfg" \
    -x "$GDISK_SRC/$RT_REL" \
    -b G-bootmgr -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
    --grub2-mbr "$WORK_DIR/boot_hybrid.img" \
    --efi-boot boot/grub/efi.img -efi-boot-part --efi-boot-image \
    --protective-msdos-label \
    ${XORRISO_EXTRA:-} \
    -o "$ISO_OUTPUT" \
    -graft-points \
    "/=$GDISK_SRC" \
    "/G-bootmgr=$PC/G-bootmgr" \
    "/syslinux.cfg=$WORK_DIR/syslinux.cfg" \
    "/ldlinux.sys=$LDLINUX" \
    "/boot/grub/efi.img=$EFI_SRC" \
    "/boot/grub/grub.cfg=$GRUB_CFG_SRC" \
    || die "xorriso failed"

echo
msg "${BOLD}USB ISO build complete!${NC}"
info "BIOS : syslinux / G-bootmgr      UEFI : BOOTX64.EFI"
info "Write: Rufus (ISO mode for persistence, or DD mode), Etcher, dd"
line="ISO Build saved to: $(showpath "$ISO_OUTPUT")"
if command -v borderize >/dev/null 2>&1; then echo "$line" | borderize; else echo "$line"; fi
echo
if [ "$IS_WIN" -eq 0 ] && [ -t 0 ]; then read -r _; fi
