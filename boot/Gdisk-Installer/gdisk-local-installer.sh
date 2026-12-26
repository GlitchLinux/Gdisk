#!/bin/bash
# ====================================================================
#  gdisk-local-installer.sh - install Gdisk from the tree it lies in
#
#  Run it from boot/Gdisk-Installer/ on a Gdisk stick, a mounted Gdisk
#  ISO or a clone. That tree is the source: nothing is downloaded, so it
#  works offline and carries over your own menu and theme changes.
#
#    sudo bash gdisk-local-installer.sh          Create ~ Update ~ Repair
#
#  Not copied: your files in /Gdisk (ISOs, images...) and the LUKS menu
#  of this device (gdisk-crypto.cfg).
#
#  All the work is done by gdisk-v3-installer.sh --source=DIR. Its other
#  options (see --help) can be used here too.
# ====================================================================
HERE=$(dirname "$(readlink -f "$0")")
TREE=$(readlink -f "$HERE/../..")
MAIN=$HERE/gdisk-v3-installer.sh

if [ ! -f "$MAIN" ] || [ "$TREE" = / ] || [ "$HERE" != "$TREE/boot/Gdisk-Installer" ]; then
    echo "ERROR: run this from boot/Gdisk-Installer/ inside a Gdisk tree." >&2
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null || { echo "ERROR: run as root" >&2; exit 1; }
    exec sudo bash "$MAIN" --source="$TREE" "$@"
fi
exec bash "$MAIN" --source="$TREE" "$@"
