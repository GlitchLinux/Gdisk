#!/bin/bash
# ╔════════════════════════════════════════════════════════════════════╗
# ║ encrypted-partition-setup.sh                                       ║
# ║ Wipe a pre-existing partition, LUKS-encrypt it, and register its   ║
# ║ UUID in the gdisk-crypto.cfg of the Gdisk device this is run from  ║
# ╚════════════════════════════════════════════════════════════════════╝
#
# Uses LUKS2 with Argon2id, which needs GRUB 2.14 or newer on the Gdisk
# device. GRUB has to do the key derivation itself, on one CPU core and with
# little memory, so the cost is fixed here (see LUKS_KDF). cryptsetup's own
# default takes up to 1 GB of RAM, which GRUB may not get.
#
# Run as root from the Gdisk device, e.g.:
#   sudo /boot/Gdisk-Installer/gdisk-luks-setup.sh

set -eu

MAPNAME="gdisk_luks_setup"
FSLABEL="Gdisk-Luks"
# 256 MB memory, 4 passes, 1 thread. More = harder to crack, slower to unlock.
LUKS_KDF="--pbkdf argon2id --pbkdf-memory 262144 --pbkdf-parallel 1 --pbkdf-force-iterations 4"
RED=$'\e[31m'; GRN=$'\e[32m'; YEL=$'\e[33m'; CYA=$'\e[36m'; RST=$'\e[0m'
info(){ echo "${CYA}==>${RST} $*"; }
ok(){   echo "${GRN}OK:${RST} $*"; }
warn(){ echo "${YEL}!!${RST} $*"; }
die(){  echo "${RED}ERROR:${RST} $*" >&2; exit 1; }
cleanup(){ cryptsetup close "$MAPNAME" 2>/dev/null || true; }
trap cleanup EXIT

# --- preconditions ---------------------------------------------------------
[ "$(id -u)" -eq 0 ] || die "must run as root (use sudo)."
command -v cryptsetup >/dev/null || die "cryptsetup not found."
command -v lsblk      >/dev/null || die "lsblk not found."

# --- locate this script and its Gdisk device's gdisk-crypto.cfg ------------
SELF="$(readlink -f "$0")"
SCRIPT_DIR="$(dirname "$SELF")"
# The config is not shipped and is only written once encryption succeeded:
# gdisk-main.cfg shows "Gdisk Luks Mount" only when this file exists.
[ -d "$SCRIPT_DIR/../grub" ] || \
    die "could not find ../grub next to this script ($SCRIPT_DIR)."
CRYPTO_CFG="$(readlink -f "$SCRIPT_DIR/../grub")/gdisk-crypto.cfg"
info "Gdisk crypto config: $CRYPTO_CFG"
# older Gdisk GRUBs cannot open LUKS2 with Argon2id
for p in i386-pc x86_64-efi; do
    [ -f "$SCRIPT_DIR/../grub/$p/argon2.mod" ] || \
        die "the GRUB on this Gdisk device is too old for LUKS2/Argon2id. Update Gdisk first."
done

# source partition that holds this script (never encrypt that one)
if command -v findmnt >/dev/null; then
    SELF_PART="$(findmnt -n -o SOURCE --target "$SCRIPT_DIR" 2>/dev/null || true)"
else
    SELF_PART="$(df --output=source "$SCRIPT_DIR" 2>/dev/null | tail -1 || true)"
fi
SELF_PART="$(readlink -f "$SELF_PART" 2>/dev/null || echo "$SELF_PART")"
info "This Gdisk device lives on: ${SELF_PART:-unknown}"

# --- choose target partition -----------------------------------------------
echo
info "Block devices on this system:"
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT
echo
warn "The partition you pick will be COMPLETELY WIPED."
read -rp "Partition to encrypt (e.g. /dev/sdb2): " TARGET
[ -n "$TARGET" ] || die "no partition given."
case "$TARGET" in /dev/*) ;; *) TARGET="/dev/$TARGET" ;; esac
TARGET="$(readlink -f "$TARGET" 2>/dev/null || echo "$TARGET")"

# --- validate --------------------------------------------------------------
[ -b "$TARGET" ] || die "$TARGET is not a block device."
TTYPE="$(lsblk -ndo TYPE "$TARGET" 2>/dev/null || true)"
[ "$TTYPE" = "part" ] || die "$TARGET is type '${TTYPE:-?}', not a partition. Create the partition first."
[ "$TARGET" != "$SELF_PART" ] || die "that is the partition this Gdisk device runs from. Refusing."
MNT="$(lsblk -no MOUNTPOINT "$TARGET" 2>/dev/null | grep -v '^$' || true)"
[ -z "$MNT" ] || die "$TARGET is mounted at: $MNT . Unmount it first."

TSIZE="$(lsblk -ndo SIZE "$TARGET")"
echo
warn "About to ERASE and encrypt ${RED}$TARGET${RST} ($TSIZE)."
read -rp "Type the full device path again to confirm: " CONFIRM
[ "$CONFIRM" = "$TARGET" ] || die "confirmation did not match. Aborting."

# --- passphrase (entered once) ---------------------------------------------
echo
read -rsp "New LUKS passphrase: " PP;  echo
read -rsp "Repeat passphrase:   " PP2; echo
[ -n "$PP" ] || die "empty passphrase."
[ "$PP" = "$PP2" ] || die "passphrases do not match."
unset PP2

# --- LUKS2 format + open ----------------------------------------------------
info "Formatting $TARGET as LUKS2 (aes-xts-plain64 / sha256, Argon2id)..."
# shellcheck disable=SC2086
printf '%s' "$PP" | cryptsetup luksFormat --type luks2 $LUKS_KDF \
    --cipher aes-xts-plain64 --hash sha256 --key-size 512 --sector-size 512 \
    --batch-mode "$TARGET" -
ok "LUKS2 header written."

info "Opening the volume..."
printf '%s' "$PP" | cryptsetup open "$TARGET" "$MAPNAME" -
ok "Opened as /dev/mapper/$MAPNAME"

# --- optional filesystem inside --------------------------------------------
echo
echo "Filesystem to create inside the encrypted volume:"
echo "  1) FAT32   (default - best GRUB/Gdisk support)"
echo "  2) ext4"
echo "  3) exfat"
echo "  4) ntfs"
echo "  5) none    (leave raw - not browsable until you format it)"
read -rp "Choice [1]: " FSC; FSC="${FSC:-1}"
case "$FSC" in
    1) mkfs.vfat -F32 -n "$FSLABEL" "/dev/mapper/$MAPNAME" >/dev/null && ok "FAT32 created." ;;
    2) mkfs.ext4 -q -L "$FSLABEL" "/dev/mapper/$MAPNAME"   && ok "ext4 created." ;;
    3) mkfs.exfat -n "$FSLABEL" "/dev/mapper/$MAPNAME"     >/dev/null && ok "exfat created." ;;
    4) mkfs.ntfs -f -L "$FSLABEL" "/dev/mapper/$MAPNAME"   >/dev/null && ok "ntfs created." ;;
    5) warn "No filesystem created." ;;
    *) warn "Unknown choice - no filesystem created." ;;
esac

# --- detached keyfile for single-passphrase Gdisk boot ---------------------
# A second keyslot unlocked by a random keyfile stored INSIDE this encrypted
# volume (encrypted at rest) as a hidden dotfile in the volume root, so it is
# not visible when browsing the unlocked partition. When Gdisk boots a .gdisk
# from this volume it injects the keyfile into the guest initramfs, so the
# guest opens the container without asking for the passphrase a second time.
# The volume must have a filesystem for the key to be stored; "none" skips it.
KEYMNT="/run/gdisk-luks-key-$$"
KEYTMP="$(mktemp)"
info "Adding Gdisk boot keyfile (second LUKS keyslot)..."
dd if=/dev/urandom of="$KEYTMP" bs=512 count=8 status=none 2>/dev/null || \
    dd if=/dev/urandom of="$KEYTMP" bs=512 count=8 2>/dev/null
# The keyfile is 4096 random bytes, so it needs no slow key derivation. A fast
# one keeps GRUB quick too: it also tries this slot after a wrong passphrase.
if printf '%s' "$PP" | cryptsetup luksAddKey --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "$TARGET" "$KEYTMP" -; then
    ok "Keyfile keyslot added."
    mkdir -p "$KEYMNT"
    if mount "/dev/mapper/$MAPNAME" "$KEYMNT" 2>/dev/null; then
        cp "$KEYTMP" "$KEYMNT/.gdisk-host.key"
        chmod 400 "$KEYMNT/.gdisk-host.key" 2>/dev/null || true
        # dot already hides it on Linux; also set the FAT hidden bit if we can
        command -v fatattr >/dev/null 2>&1 && fatattr +h "$KEYMNT/.gdisk-host.key" 2>/dev/null || true
        sync
        umount "$KEYMNT"
        ok "Keyfile stored at /.gdisk-host.key inside the volume (hidden; single-prompt boot)."
    else
        warn "Could not mount the volume to store the keyfile - boot will prompt for the passphrase."
    fi
    rmdir "$KEYMNT" 2>/dev/null || true
else
    warn "luksAddKey failed - boot will prompt for the passphrase."
fi
shred -u "$KEYTMP" 2>/dev/null || rm -f "$KEYTMP"

cryptsetup close "$MAPNAME"
unset PP

# --- register UUID in gdisk-crypto.cfg -------------------------------------
# GRUB on this build matches the dash-STRIPPED LUKS UUID, so store that form.
UUID_ND="$(cryptsetup luksUUID "$TARGET" | tr -d -)"
[ -n "$UUID_ND" ] || die "could not read LUKS UUID back from $TARGET."
info "LUKS UUID (dash-stripped): $UUID_ND"

# the config holds one UUID, so keep the previous registration as .bak
if [ -s "$CRYPTO_CFG" ]; then
    cp -f "$CRYPTO_CFG" "${CRYPTO_CFG}.bak"
    info "Backed up old config to ${CRYPTO_CFG}.bak"
fi

# regenerate the config (placeholder filled after the heredoc)
cat > "$CRYPTO_CFG" <<'GRUBCFG'
# ╔══════════════════════════════════════════════════╗
# ║ gdisk-crypto.cfg - unlock a LUKS volume by UUID, ║
# ║ then list its files in the native Gdisk browser  ║
# ╚══════════════════════════════════════════════════╝
# UUID below is written by gdisk-luks-setup.sh (dashes stripped,
# which is what this GRUB build matches). Container is LUKS2 (Argon2id),
# needs GRUB 2.14 or newer.

insmod part_msdos
insmod part_gpt
insmod cryptodisk
insmod luks
insmod luks2
insmod argon2
insmod gcry_rijndael
insmod gcry_sha256
insmod gcry_sha512
insmod pbkdf2
insmod afsplitter
insmod fat
insmod iso9660
insmod loopback
insmod regexp
insmod probe
insmod png

set timeout=15
set default=0
set theme=/boot/grub/theme/theme-luks.cfg
set color_normal=white/black
set color_highlight=white/black

# >>> managed by gdisk-luks-setup.sh - do not edit this line <<<
set crypto_uuid="__UUID_ND__"
# <<< end managed >>>

echo " "
echo " "
echo " "
echo " "
echo " "

# Argon2id takes a few seconds after the passphrase
if cryptomount -u "${crypto_uuid}"; then
    set gdisk_browse_dev="crypto0"
    set gdisk_browse_path=""
    export gdisk_browse_dev
    export gdisk_browse_path
    configfile /boot/grub/gdisk-browse.cfg
else
    echo ""
    echo "  Unlock failed - wrong passphrase, or no LUKS volume with that UUID."
    echo "  Press any key to return to the Gdisk menu..."
    read _dummy
    configfile /boot/grub/gdisk-boot.cfg
fi
GRUBCFG

sed -i "s/__UUID_ND__/$UUID_ND/" "$CRYPTO_CFG"
sync

echo
ok "Done. $TARGET is encrypted (label: $FSLABEL) and registered."
echo "   In Gdisk: 'Gdisk Luks Mount' unlocks and lists it; afterwards it also"
echo "   appears under 'Gdisk Browse Partitions' as a (crypto0) *LUKS* entry."
