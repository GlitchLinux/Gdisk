#!/bin/bash
# pack.sh BUILD_ROOT OUT  - turns finished GRUB builds into Gdisk's boot files
set -euo pipefail
B=$1 O=$2 H=$(dirname "$(readlink -f "$0")")
printf '%s\n' 'search --no-floppy --file --set=root /boot/grub/gdisk.cfg' 'set prefix=($root)/boot/grub' 'loadfont unicode' 'configfile $prefix/gdisk.cfg' > "$B/early.cfg"
mk() { # platform format output drop...
  local d=$1 f=$2 out=$3; local mods=()
  while read -r m; do
    [ -f "$B/$d/grub-core/$m.mod" ] && mods+=("$m") || echo "  $d: skipping $m (not in this GRUB)"
  done < "$H/profiles/$d.mods"
  mkdir -p "$(dirname "$out")"
  "$B/$d/grub-mkimage" -d "$B/$d/grub-core" -O "$f" -p /boot/grub -c "$B/early.cfg" -o "$out" "${mods[@]}"
}
for d in i386-pc x86_64-efi; do
  m=$O/boot/grub/$d; mkdir -p "$m"
  for x in "$B/$d"/grub-core/*.mod; do strip --strip-unneeded -K grub_mod_init -K grub_mod_fini -K _grub_mod_init -K _grub_mod_fini -R .note.gnu.gold-version -R .note.GNU-stack -R .gnu.build.attributes -R .rel.gnu.build.attributes -R .rela.gnu.build.attributes -R .eh_frame -R .rela.eh_frame -R .rel.eh_frame -R .note -R .comment -o "$m/$(basename "$x")" "$x" 2>/dev/null || cp "$x" "$m/"; done
  cp "$B/$d"/grub-core/*.lst "$m/"; cp "$B/$d/grub-core/modinfo.sh" "$m/" 2>/dev/null || true
done
cp "$B"/i386-pc/grub-core/{boot,diskboot,cdboot,kernel,lnxboot}.img "$O/boot/grub/i386-pc/"
cp "$B/x86_64-efi/grub-core/kernel.img" "$O/boot/grub/x86_64-efi/"
mk i386-pc i386-pc "$O/boot/grub/i386-pc/core-patched.img"
cp "$O/boot/grub/i386-pc/core-patched.img" "$O/boot/grub/i386-pc/core.img"
mk x86_64-efi x86_64-efi "$O/EFI/BOOT/BOOTX64.EFI"
# G-bootmgr: complete standalone BIOS GRUB (CD loader + core), starts /boot/grub/grub.cfg
sed -i 's#gdisk\.cfg#grub.cfg#g' "$B/early.cfg"
mk i386-pc i386-pc-eltorito "$O/boot/grub/i386-pc/G-bootmgr"
