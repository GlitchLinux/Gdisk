#!/bin/bash
# apply-to-tree.sh OUT GDISK_TREE - put a finished GRUB build into a Gdisk tree
set -euo pipefail
O=$(readlink -f "$1") T=$(readlink -f "$2"); G=$T/boot/grub
for d in i386-pc x86_64-efi; do rm -f "$G/$d"/*.mod "$G/$d"/*.lst; cp -f "$O/boot/grub/$d"/* "$G/$d/"; done
cp -f "$O/EFI/BOOT/BOOTX64.EFI" "$T/EFI/BOOT/BOOTX64.EFI"
[ -f "$O/boot/grub/GRUB-VERSION" ] && cp -f "$O/boot/grub/GRUB-VERSION" "$G/"
cat "$G/i386-pc/cdboot.img" "$G/i386-pc/core-patched.img" > "$G/i386-pc/eltorito.img"
# prebuilt UEFI boot image used by mkiso-auto-custom
export MTOOLS_SKIP_CHECK=1; F=$(mdir -b -/ -i "$G/efi.img" ::/ | grep -i 'bootx64.efi' | head -1)
mdel -i "$G/efi.img" "$F"; mcopy -o -i "$G/efi.img" "$T/EFI/BOOT/BOOTX64.EFI" "$F"
mtype -i "$G/efi.img" "$F" | cmp - "$T/EFI/BOOT/BOOTX64.EFI" && echo "efi.img updated ($F)"
# config changes needed since GRUB 2.12+ (safe to run twice)
cd "$G"
{ grep -rlE '^ *insmod video_(bochs|cirrus) *$' --include=*.cfg . || true; } | xargs -r sed -i -E 's/^( *)insmod (video_(bochs|cirrus)) *$/\1if [ "${grub_platform}" = "pc" ]; then insmod \2; fi/'
sed -i -E 's/loopback (wimboot|install) (.*\.xz)/loopback -D \1 \2/' *.cfg
# prebuilt EFI partition used by the installer's NTFS/exFAT layouts
P=$T/boot/Gdisk-Installer/Gdisk-Efi.tar.xz.sh; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; cd "$W"
bash "$P" </dev/null >/dev/null; tar -xJf Gdisk-Efi.tar.xz; rm Gdisk-Efi.tar.xz; I=Gdisk_Efi-20MB.img
S=$(parted -s -m $I unit B print | awk -F: '/^1:/{sub(/B/,"",$2);print $2}')
mdel -i $I@@$S ::/EFI/BOOT/BOOTX64.EFI; mcopy -i $I@@$S "$T/EFI/BOOT/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
mtype -i $I@@$S ::/EFI/BOOT/BOOTX64.EFI | cmp - "$T/EFI/BOOT/BOOTX64.EFI"
tar -cf - --owner=0 --group=0 $I | xz -9e > Gdisk-Efi.tar.xz; N=$(stat -c%s Gdisk-Efi.tar.xz)
{ sed -n "1,/^base64 -d <<'B64_DATA'/p" "$P" | sed -E "s/^# Original size: .*/# Original size: $N bytes/; s/^EXPECTED_SIZE=.*/EXPECTED_SIZE=$N/"
  base64 -w 80 Gdisk-Efi.tar.xz; sed -n '/^B64_DATA$/,$p' "$P"; } > new.sh
mkdir t; (cd t; bash ../new.sh </dev/null >/dev/null; cmp Gdisk-Efi.tar.xz ../Gdisk-Efi.tar.xz) && cat new.sh > "$P" && echo "Gdisk-Efi.tar.xz.sh updated ($N bytes)"
