#!/bin/bash
# ====================================================================
#  mkiso-custom.sh  -  Gdisk v3.0 ISO Compiler  (portable: Linux + Windows)
# --------------------------------------------------------------------
#  Builds a hybrid bootable ISO from a Gdisk source directory.
#  Uses patched GRUB2 for both BIOS and UEFI boot.
#
#  BIOS boot: cdboot.img + core-patched.img El Torito
#             boot_hybrid.img MBR for USB isohybrid
#  UEFI boot: 4MB FAT12 efi.img with EFI/BOOT/BOOTX64.EFI
#             GPT EFI System Partition for USB isohybrid
#
#  The source directory is only read, never modified.
#
#  Usage:
#    mkiso-custom.sh                                  # interactive
#    mkiso-custom.sh /path/to/source /path/to/out.iso
#    mkiso-custom.cmd E:\ D:\ISO\Gdisk-v3.iso         # Windows
#
#  Source: https://github.com/GlitchLinux/Gdisk.git
#  License: GPLv3
# ====================================================================

set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/mkiso-common.sh"

ISO_LABEL="${ISO_LABEL:-Gdisk-v3}"

banner "Gdisk v3.0" "ISO Compiler"
need xorriso mkfs.vfat mmd mcopy base64 awk truncate

# ====================================================================
#  Step 1: Gdisk source directory
# ====================================================================
resolve_src "${1:-}" ask
msg "Source: ${HL}$(showpath "$GDISK_SRC")${NC}"

# ====================================================================
#  Step 2: ISO output path
# ====================================================================
resolve_out "${2:-}" "Gdisk-v3.iso" 1
msg "Output: ${HL}$(showpath "$ISO_OUTPUT")${NC}"

# ====================================================================
#  Step 3: Validate
# ====================================================================
echo
validate_src
pick_grubcfg prefer
make_workdir

# ====================================================================
#  Step 4: Boot images
# ====================================================================
msg "Building BIOS El Torito boot image..."
make_eltorito
msg "Building UEFI boot image (efi.img)..."
make_efi_img

# ====================================================================
#  Step 5: Hybrid ISO
# ====================================================================
build_iso9660 "-iso-level 3" "$WORK_DIR/efi.img"
iso_result
