#!/bin/bash
# ====================================================================
#  mkiso-hybrid.sh  -  Gdisk v3.0 Hybrid FAT Image Compiler
#                      (portable: Linux + Windows)
# --------------------------------------------------------------------
#  Builds a bootable .iso image of a Gdisk tree. Unlike the other
#  builders there is NO ISO9660/Joliet filesystem: the image is a
#  plain MBR disk with ONE FAT32 partition that holds the whole tree.
#
#  BIOS/CSM boot: G-bootmgr single binary (boot/grub/i386-pc/G-bootmgr)
#                 MBR  -> GRUB boot.img code (boot/grub/i386-pc/boot.img)
#                 LBA1 -> G-bootmgr core, embedded in the MBR gap
#                 /G-bootmgr is also copied to the FAT root
#  UEFI boot:     /EFI/BOOT/BOOTX64.EFI on the same FAT32 partition
#                 (partition type 0x0C + active flag, no separate ESP)
#
#  dd the image to a USB/SD/disk -> one readable FAT32 partition,
#  same size as the image, visible in Windows Explorer, BIOS+UEFI.
#  A fixed-VHD footer is appended (VHD_FOOTER=1, default): rename a
#  copy to .vhd and Windows mounts it natively with a double click.
#  NOTE: no El Torito - optical media (CD/DVD burning) is not supported.
#
#  Portable changes: MBR partition entry written directly (no sfdisk),
#  gdisk.cfg -> grub.cfg is done inside the image (source untouched),
#  no root needed, work dir next to the output.
#
#  Usage:
#    mkiso-hybrid.sh                          # tree these scripts live in
#    mkiso-hybrid.sh out.iso [/path/to/src]
#    EXTRA_MB=256 mkiso-hybrid.sh             # more free space on FAT
#    mkiso-hybrid.cmd D:\ISO\hyb.iso E:\      # Windows
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

set -euo pipefail
SELF="$(readlink -f "${BASH_SOURCE[0]}")"
. "$(dirname "$SELF")/mkiso-common.sh"

# -------------------- config --------------------
VOL_LABEL="${VOL_LABEL:-Gdisk-v3}"         # FAT label, max 11 chars
VHD_FOOTER="${VHD_FOOTER:-1}"
EXTRA_MB="${EXTRA_MB:-0}"
PART_START=2048                            # 1 MiB aligned, gap holds G-bootmgr core

# MBR CHS triple for an LBA (255 heads / 63 spt, clamped like fdisk)
chs_bytes() {
    local l=$1 c h s
    c=$(( l / (255*63) ))
    if [ "$c" -gt 1023 ]; then printf '\\xfe\\xff\\xff'; return; fi
    h=$(( (l / 63) % 255 )); s=$(( l % 63 + 1 ))
    printf '\\x%02x\\x%02x\\x%02x' "$h" $(( s | ((c >> 2) & 0xc0) )) $(( c & 0xff ))
}

# one primary partition, FAT32 LBA (0x0C), active  (replaces sfdisk)
write_mbr_table() {
    local f=$1 start=$2 size=$3
    head -c 4 /dev/urandom | dd of="$f" bs=1 seek=440 conv=notrunc status=none   # disk id
    printf '\x00\x00' | dd of="$f" bs=1 seek=444 conv=notrunc status=none
    printf "\\x80$(chs_bytes "$start")\\x0c$(chs_bytes $((start + size - 1)))" \
        | dd of="$f" bs=1 seek=446 conv=notrunc status=none
    put_le "$start" 4 $((446 + 8))  "$f"
    put_le "$size"  4 $((446 + 12)) "$f"
    head -c 48 /dev/zero | dd of="$f" bs=1 seek=462 conv=notrunc status=none     # entries 2-4
    printf '\x55\xaa' | dd of="$f" bs=1 seek=510 conv=notrunc status=none
}

banner "Gdisk v3.0" "Hybrid FAT Image Compiler ${DIM}(G-bootmgr)${NC}"
need mkfs.vfat mcopy mmd mdir awk dd truncate od

# ====================================================================
#  Step 1: Source + output
# ====================================================================
echo
resolve_src "${2:-}" auto
msg "Source: ${HL}$(showpath "$GDISK_SRC")${NC}"
[ -f "$GDISK_SRC/EFI/BOOT/BOOTX64.EFI" ] || die "Source missing: EFI/BOOT/BOOTX64.EFI"
[ -d "$GDISK_SRC/boot/grub/i386-pc" ]    || die "Source missing: boot/grub/i386-pc"
pick_grubcfg gdisk

resolve_out "${1:-}" "Gdisk-v3.2-hybrid.iso" 0
msg "Output: ${HL}$(showpath "$ISO_OUTPUT")${NC}"
make_workdir
BUILD_DIR="$WORK_DIR"

# ====================================================================
#  Step 2: G-bootmgr + MBR boot code from the Gdisk tree
# ====================================================================
for f in G-bootmgr boot.img; do
    [ -f "$GDISK_SRC/boot/grub/i386-pc/$f" ] || die "Source missing: boot/grub/i386-pc/$f"
    cp -f "$GDISK_SRC/boot/grub/i386-pc/$f" "$BUILD_DIR/$f"
done
[ "$(stat -c%s "$BUILD_DIR/G-bootmgr")" -gt 100000 ] || die "G-bootmgr is damaged"
[ "$(stat -c%s "$BUILD_DIR/boot.img")"  -eq 512 ]    || die "boot.img is damaged"

# G-bootmgr = cdboot.img (2048 B, El Torito loader) + GRUB i386-pc core.img
tail -c +2049 "$BUILD_DIR/G-bootmgr" > "$BUILD_DIR/core.img"
CORE_BYTES=$(stat -c%s "$BUILD_DIR/core.img")
CORE_SECT=$(( (CORE_BYTES + 511) / 512 ))
[ $((1 + CORE_SECT)) -lt "$PART_START" ] || die "G-bootmgr core too big for MBR gap"
msg "G-bootmgr: $(stat -c%s "$BUILD_DIR/G-bootmgr") bytes (core $CORE_SECT sectors)"

# ====================================================================
#  Step 3: Size the FAT32 partition
# ====================================================================
# every file rounded up to a 4 KiB cluster + 4 KiB per directory, +5%, + EXTRA_MB
# the portable Windows runtime is left out of the image when the kit lives in the tree
KIT_BIN_REL=""
[ -d "$GDISK_SRC/$RT_REL" ] && KIT_BIN_REL="$RT_REL"
DATA_BYTES=$(cd "$GDISK_SRC" && find . -path ./.git -prune -o -path "./${KIT_BIN_REL:-.git}" -prune \
             -o \( -type f -printf 'f %s\n' -o -type d -printf 'd 0\n' \) \
             | awk '{ if ($1=="f") s+=int(($2+4095)/4096)*4096; else s+=4096 } END { printf "%d", s }')
DATA_BYTES=$(( DATA_BYTES + $(stat -c%s "$GRUB_CFG_SRC") + $(stat -c%s "$BUILD_DIR/G-bootmgr") ))
PART_MB=$(( DATA_BYTES * 105 / 100 / 1048576 + 1 + EXTRA_MB ))
[ "$PART_MB" -lt 64 ] && PART_MB=64           # FAT32 needs >= 65525 clusters
PART_SECT=$(( PART_MB * 2048 ))
TOTAL_SECT=$(( PART_START + PART_SECT ))
msg "Payload $(( DATA_BYTES / 1048576 )) MiB -> FAT32 partition ${HL}${PART_MB} MiB${NC}"

# ====================================================================
#  Step 4: Build the FAT32 filesystem and copy the Gdisk tree
# ====================================================================
PART_IMG="$BUILD_DIR/part.img"
truncate -s $(( PART_SECT * 512 )) "$PART_IMG"
mkfs.vfat -F 32 -n "$VOL_LABEL" -h "$PART_START" "$PART_IMG" >/dev/null \
    || die "mkfs.vfat failed"

msg "Copying Gdisk tree onto FAT32..."
PI="$(nativepath "$PART_IMG")"

# fat_copy <src dir> <image dir> <excluded path relative to src, or "">
#   mcopy -s every entry, but walk down into the branch holding the
#   excluded path so it is never copied (kit bin\ when the kit is in the tree)
fat_copy() {
    local src=$1 dst=$2 ex=$3 head rest e b items=()
    head="${ex%%/*}"; rest=""; [[ "$ex" == */* ]] && rest="${ex#*/}"
    shopt -s nullglob dotglob
    for e in "$src"/*; do
        b="$(basename "$e")"
        if [ "$dst" = "::" ]; then
            case "$b" in .git|.gitignore|.gitattributes) continue ;; esac
        fi
        if [ -n "$ex" ] && [ "$b" = "$head" ]; then
            [ -z "$rest" ] && continue
            mt mmd -i "$PI" "$dst/$b" || die "mmd $dst/$b failed"
            fat_copy "$e" "$dst/$b" "$rest"
            continue
        fi
        items+=("$(nativepath "$e")")
    done
    shopt -u nullglob dotglob
    if [ "${#items[@]}" -gt 0 ]; then
        mt mcopy -s -Q -m -i "$PI" "${items[@]}" "$dst/" || die "mcopy failed"
    fi
}
fat_copy "$GDISK_SRC" "::" "$KIT_BIN_REL"
mt mcopy -o -Q -i "$PI" "$(nativepath "$GRUB_CFG_SRC")" ::/boot/grub/grub.cfg || die "mcopy grub.cfg failed"
mt mcopy -o -Q -i "$PI" "$(nativepath "$BUILD_DIR/G-bootmgr")" ::/G-bootmgr || die "mcopy G-bootmgr failed"
msg "FAT32 populated (gdisk.cfg -> /boot/grub/grub.cfg)"

# ====================================================================
#  Step 5: Assemble disk image: MBR + G-bootmgr core in gap + FAT32
# ====================================================================
msg "Assembling MBR disk image..."
OUT_TMP="$BUILD_DIR/disk.img"
truncate -s $(( PART_START * 512 )) "$OUT_TMP"
cat "$PART_IMG" >> "$OUT_TMP"
rm -f "$PART_IMG"

write_mbr_table "$OUT_TMP" "$PART_START" "$PART_SECT"

# MBR boot code (GRUB boot.img, bytes 0-439). Partition table untouched.
dd if="$BUILD_DIR/boot.img" of="$OUT_TMP" bs=440 count=1 conv=notrunc status=none
put_le 1 8 $((0x5c)) "$OUT_TMP"                  # boot.img kernel_sector -> LBA 1

# G-bootmgr core -> LBA 1.., patch diskboot blocklist (start LBA 2, len, seg 0x820)
dd if="$BUILD_DIR/core.img" of="$OUT_TMP" bs=512 seek=1 conv=notrunc status=none
put_le 2 8 $((512 + 0x1f4)) "$OUT_TMP"
put_le $((CORE_SECT - 1)) 2 $((512 + 0x1fc)) "$OUT_TMP"
put_le $((0x820)) 2 $((512 + 0x1fe)) "$OUT_TMP"
msg "BIOS: MBR -> LBA1 G-bootmgr core ($CORE_SECT sectors) -> /boot/grub/grub.cfg"

# ====================================================================
#  Step 6: Optional fixed-VHD footer (Windows native mount as .vhd)
# ====================================================================
if [ "$VHD_FOOTER" = "1" ]; then
    SIZE=$(( TOTAL_SECT * 512 ))
    # CHS geometry per VHD spec
    TS=$TOTAL_SECT; [ "$TS" -gt $((65535*16*255)) ] && TS=$((65535*16*255))
    if [ "$TS" -ge $((65535*16*63)) ]; then SPT=255; HDS=16; CYLH=$((TS/SPT))
    else SPT=17; CYLH=$((TS/SPT)); HDS=$(( (CYLH+1023)/1024 )); [ "$HDS" -lt 4 ] && HDS=4
        if [ "$CYLH" -ge $((HDS*1024)) ] || [ "$HDS" -gt 16 ]; then SPT=31; HDS=16; CYLH=$((TS/SPT)); fi
        if [ "$CYLH" -ge $((HDS*1024)) ]; then SPT=63; HDS=16; CYLH=$((TS/SPT)); fi
    fi
    CYL=$(( CYLH / HDS ))
    F="$BUILD_DIR/footer"; head -c 512 /dev/zero > "$F"
    printf 'conectix' | dd of="$F" conv=notrunc status=none
    be() { local v=$1 n=$2 o=$3 i h=""; for ((i=n-1;i>=0;i--)); do h+=$(printf '\\x%02x' $(( (v>>(8*i)) & 0xff ))); done
           printf "$h" | dd of="$F" bs=1 seek="$o" conv=notrunc status=none; }
    be 2 4 8; be $((0x00010000)) 4 12
    printf '\xff\xff\xff\xff\xff\xff\xff\xff' | dd of="$F" bs=1 seek=16 conv=notrunc status=none
    be $(( $(date +%s) - 946684800 )) 4 24
    printf 'gdsk' | dd of="$F" bs=1 seek=28 conv=notrunc status=none
    be $((0x00030000)) 4 32
    printf 'Wi2k' | dd of="$F" bs=1 seek=36 conv=notrunc status=none
    be "$SIZE" 8 40; be "$SIZE" 8 48
    be "$CYL" 2 56; be "$HDS" 1 58; be "$SPT" 1 59
    be 2 4 60                                            # fixed disk
    head -c 16 /dev/urandom | dd of="$F" bs=1 seek=68 conv=notrunc status=none
    SUM=$(od -An -v -tu1 "$F" | awk '{for(i=1;i<=NF;i++)s+=$i} END{print s}')
    be $(( ~SUM & 0xffffffff )) 4 64
    cat "$F" >> "$OUT_TMP"
    msg "Fixed-VHD footer appended (copy/rename to .vhd to mount in Windows)"
fi

mv -f "$OUT_TMP" "$ISO_OUTPUT" || die "could not write $(showpath "$ISO_OUTPUT")"

# ====================================================================
#  Step 7: Result
# ====================================================================
echo
rule
msg "${BOLD}Hybrid FAT image build complete!${NC}"
rule
info "File   : ${HL}$(showpath "$ISO_OUTPUT")${NC}"
info "Size   : ${HL}$(du -h "$ISO_OUTPUT" | cut -f1)${NC}  (FAT32 partition ${PART_MB} MiB, label $VOL_LABEL)"
info "Source : ${HL}$(showpath "$GDISK_SRC")${NC}"
echo
info "Boot methods:"
info "  BIOS : MBR -> G-bootmgr (GRUB2 core in MBR gap) -> /boot/grub/grub.cfg"
info "  UEFI : /EFI/BOOT/BOOTX64.EFI on the same FAT32 partition"
echo
info "Write to USB/SD/disk (creates ONE readable FAT32 partition):"
info "  Linux  : ${DIM}sudo dd if=$ISO_OUTPUT of=/dev/sdX bs=4M conv=fsync status=progress${NC}"
info "  Windows: ${DIM}Rufus in DD mode / Etcher / Win32DiskImager${NC}"
info "Mount    : ${DIM}copy to .vhd and double-click (Windows)${NC}"
echo
exit 0
