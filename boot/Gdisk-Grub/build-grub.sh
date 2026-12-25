#!/bin/bash
# ====================================================================
#  build-grub.sh - build Gdisk's boot files from upstream GNU GRUB
#
#    build-grub.sh            newest stable release tag
#    build-grub.sh --check    print newest stable tag and exit
#    build-grub.sh REF        a given tag, branch or commit (e.g. master)
#
#  Upstream GRUB plus the bug fixes in patches/ (each one explains why it
#  is needed). Gdisk's map/wimboot/ntboot/vhd modules are not patches: they
#  are added through GRUB's own GRUB_CONTRIB hook.
#  Output: $WORK/out/{boot/grub/{i386-pc,x86_64-efi},EFI/BOOT/BOOTX64.EFI}
#
#  Debian deps: git gcc gcc-multilib make autoconf automake autopoint
#    autoconf-archive gettext bison flex gawk python3 pkg-config patch
#    xz-utils texinfo help2man libfreetype-dev
# ====================================================================
set -euo pipefail
H=$(dirname "$(readlink -f "$0")")
URL=${GRUB_URL:-https://git.savannah.gnu.org/git/grub.git}
WORK=${WORK:-$PWD/gdisk-grub-build}; JOBS=${JOBS:-$(nproc)}

latest() { # stable = grub-X.YY only, no -rc
  git ls-remote --tags --refs "$URL" 2>/dev/null | sed -n 's#.*refs/tags/\(grub-[0-9][0-9.]*\)$#\1#p' | sort -V | tail -1; }
[ "${1:-}" = --check ] && { latest; exit; }
REF=${1:-$(latest)}; [ -n "$REF" ] || { echo "cannot resolve a release tag" >&2; exit 1; }
echo "==> GRUB $REF"

mkdir -p "$WORK"; cd "$WORK"; rm -rf grub build out
git clone -q "$URL" grub 2>/dev/null; git -C grub checkout -q "$REF"
SHA=$(git -C grub rev-parse HEAD)

for p in "$H"/patches/*.patch; do
  [ -f "$p" ] || continue
  if git -C grub apply --check "$p" 2>/dev/null; then
    git -C grub apply "$p"; echo "==> patch $(basename "$p")"
  elif git -C grub apply --check -R "$p" 2>/dev/null; then
    echo "==> patch $(basename "$p") is already in $REF - it can be deleted"
  else
    echo "patch $(basename "$p") does not fit $REF - check if upstream fixed it, then update or delete it" >&2; exit 1
  fi
done

echo "==> bootstrap"
( cd grub; GRUB_CONTRIB="$H/contrib" ./bootstrap --skip-po ) > bootstrap.log 2>&1 || { tail -20 bootstrap.log; exit 1; }

for t in i386-pc:i386:pc x86_64-efi:x86_64:efi; do
  IFS=: read -r d cpu plat <<<"$t"; echo "==> build $d"
  mkdir -p "build/$d"; ( cd "build/$d"
    # 2.14 picks --image-base with new binutils and shifts kernel.img (fixed upstream after 2.14)
    ax_cv_check_ldflags___Wl___image_base_0x400000=no ../../grub/configure --target=$cpu --with-platform=$plat \
      --disable-nls --disable-werror --disable-grub-mkfont --disable-grub-mount --disable-device-mapper --disable-libzfs
    make -j"$JOBS" ) > "$d.log" 2>&1 || { grep -nE 'error|\*\*\*' "$d.log" | head -20; exit 1; }
done
[ -z "$(git -C grub status --porcelain --untracked-files=no --ignore-submodules)" ] || echo "note: bootstrap touched tracked files"

echo "==> package"
"$H/pack.sh" "$WORK/build" "$WORK/out"
for m in map wimboot ntboot vhd; do for d in i386-pc x86_64-efi; do [ -s "out/boot/grub/$d/$m.mod" ] || { echo "missing $d/$m.mod" >&2; exit 1; }; done; done
printf 'ref=%s\ncommit=%s\nbuilt=%s\npatches=%s\n' "$REF" "$SHA" "$(date -u +%F)" "$(cd "$H/patches" 2>/dev/null && echo *.patch)" > out/boot/grub/GRUB-VERSION
cat out/boot/grub/GRUB-VERSION; echo "==> OK"
