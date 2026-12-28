#!/bin/bash
# ====================================================================
#  gdisk-grub-update.sh - keep Gdisk on the latest stable GNU GRUB
#
#    gdisk-grub-update.sh               check, ask, then build + update
#    gdisk-grub-update.sh --check       only check (exit 0 = up to date,
#                                       10 = new version available)
#    gdisk-grub-update.sh --ref REF     build this tag/branch/commit
#                                       (e.g. grub-2.14 or master)
#    gdisk-grub-update.sh --extract DIR only unpack the build files
#    options: -y  do not ask    WORK=DIR  build folder
#
#  The build files (scripts, patches, map/wimboot/ntboot/vhd source) are
#  packed in boot/grub/grub-src/gdisk-grub-VERSION.tar.xz and are only
#  unpacked when a build is needed.
#
#  Run it in a clone or folder of Gdisk, not on an installed USB stick:
#  a stick also has GRUB in its MBR / EFI partition. Those are updated by
#  Gdisk-Installer -> Update.
# ====================================================================
set -euo pipefail

URL=${GRUB_URL:-https://git.savannah.gnu.org/git/grub.git}
WORK=${WORK:-/var/tmp/gdisk-grub-build}
TREE=$(readlink -f "$(dirname "$(readlink -f "$0")")/../..")
G=$TREE/boot/grub
PKGS="git gcc gcc-multilib make autoconf automake autopoint autoconf-archive gettext bison flex gawk python3 pkg-config patch xz-utils texinfo help2man libfreetype-dev mtools dosfstools parted"

die() { echo "ERROR: $*" >&2; exit 1; }
usage() { sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'; }
ask() { [ "$YES" = 1 ] && return 0; local a; read -rp "$1 [y/N] " a || return 1; [[ $a == [yY]* ]]; }

MODE=update REF='' YES=0 DIR=''
while [ $# -gt 0 ]; do
  case $1 in
    --check)   MODE=check ;;
    --ref)     REF=${2:-}; [ -n "$REF" ] || die "--ref needs a tag, branch or commit"; shift ;;
    --extract) MODE=extract; DIR=${2:-}; [ -n "$DIR" ] || die "--extract needs a folder"; shift ;;
    -y|--yes)  YES=1 ;;
    -h|--help) usage; exit 0 ;;
    *)         usage; die "unknown option: $1" ;;
  esac
  shift
done

KIT=$(find "$G/grub-src" -maxdepth 1 -name 'gdisk-grub-*.tar.xz' 2>/dev/null | sort -V | tail -1)
[ -n "$KIT" ] || die "no gdisk-grub-*.tar.xz in $G/grub-src"

if [ "$MODE" = extract ]; then
  mkdir -p "$DIR"; tar -xJf "$KIT" -C "$DIR"; echo "Unpacked to $DIR/Gdisk-Grub"; exit 0
fi

# ---- version check -------------------------------------------------
CUR=$(sed -n 's/^ref=//p' "$G/GRUB-VERSION" 2>/dev/null || true)
echo "Gdisk uses : ${CUR:-unknown}"
if [ -z "$REF" ]; then
  # stable releases only: grub-X.YY, no -rc
  NEW=$( { git ls-remote --tags --refs "$URL" 2>/dev/null || true; } | sed -n 's#.*refs/tags/\(grub-[0-9][0-9.]*\)$#\1#p' | sort -V | tail -1)
  [ -n "$NEW" ] || die "could not read the GRUB releases from $URL"
  echo "Latest GRUB: $NEW"
  case $CUR in
    ''|grub-[0-9]*) ;;
    *) echo "This is not a release build. To go to the latest release: --ref $NEW"; exit 0 ;;
  esac
  if [ -n "$CUR" ] && [ "$(printf '%s\n' "$CUR" "$NEW" | sort -V | tail -1)" = "$CUR" ]; then
    echo "Gdisk is up to date."; exit 0
  fi
  echo "New version available."
  [ "$MODE" = check ] && exit 10
  REF=$NEW
elif [ "$MODE" = check ]; then
  die "--check and --ref cannot be used together"
fi

# ---- can we build here? --------------------------------------------
if mountpoint -q "$TREE"; then
  die "$TREE is an installed stick/partition. Run this in a clone of Gdisk, then use Gdisk-Installer -> Update on the stick."
fi
[ -w "$G/i386-pc" ] || die "no write access to $G - run as root"
ask "Build $REF and update $TREE?" || { echo "Nothing changed."; exit 0; }

if command -v dpkg-query >/dev/null; then
  MISS=''
  for p in $PKGS; do
    dpkg-query -W -f='${Status}\n' "$p" 2>/dev/null | grep -q 'install ok installed' || MISS="$MISS $p"
  done
  if [ -n "$MISS" ]; then
    echo "Missing packages:$MISS"
    ask "Install them with apt?" || die "install them first:  apt install$MISS"
    SUDO=''; [ "$(id -u)" = 0 ] || SUDO=sudo
    # shellcheck disable=SC2086
    { $SUDO apt-get update -qq && $SUDO apt-get install -y --no-install-recommends $MISS; } || die "apt failed"
  fi
else
  echo "Not a Debian system - make sure you have the equivalents of: $PKGS"
fi

mkdir -p "$WORK"
FREE=$(df -Pm "$WORK" | awk 'NR==2{print $4}')
[ "$FREE" -ge 2000 ] || die "$WORK has ${FREE} MB free, 2000 MB needed (set WORK=DIR)"

# ---- unpack, build, apply ------------------------------------------
rm -rf "$WORK/Gdisk-Grub"
tar -xJf "$KIT" -C "$WORK"
export WORK
bash "$WORK/Gdisk-Grub/build-grub.sh" "$REF"

# apply-to-tree.sh changes several files: put everything back if it fails
B=$WORK/before-update.tar
tar -C "$TREE" -cf "$B" boot/grub boot/Gdisk-Installer/Gdisk-Efi.tar.xz.sh EFI/BOOT/BOOTX64.EFI
if ! bash "$WORK/Gdisk-Grub/apply-to-tree.sh" "$WORK/out" "$TREE"; then
  rm -rf "$G/i386-pc" "$G/x86_64-efi"
  tar -C "$TREE" -xf "$B" || die "restore failed - the old files are in $B"
  die "update failed, the old files were put back"
fi

# the archive carries the version it last built
case $REF in
  grub-[0-9]*) N=$G/grub-src/gdisk-$REF.tar.xz; [ "$KIT" = "$N" ] || mv -f "$KIT" "$N" ;;
esac
rm -rf "$WORK/grub" "$WORK/build" "$WORK/Gdisk-Grub"

echo
echo "Done: ${CUR:-unknown} -> $REF"
echo "Previous files: $B"
echo "Test it in BIOS and UEFI before you push it or update your sticks."
