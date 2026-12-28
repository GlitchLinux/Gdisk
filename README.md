## Gdisk -  Grub2  Device  Image  System  Kit

<img width="1280" height="505" alt="GDISK-ANIMATION-2" src="https://raw.githubusercontent.com/GlitchLinux/Gdisk/assets/GDISK-ANIMATION-2.gif" />

---

Gdisk is a multiboot manager built on **pure GRUB2 scripting** - on the
same path as Ventoy, GrubFM and Easy2Boot, but designed to be transparent, hackable
and centred around GRUB2. There are no opaque binaries: every menu, scan and boot
handler is a readable `.cfg` you can inspect and modify.

Gdisk runs on **upstream GNU GRUB** plus two small bug fixes (see `boot/grub/GRUB-VERSION`),
the same version in BIOS and UEFI. Four add-on modules ported from a1ive's GRUB (`map`, `wimboot`,
`ntboot`, `vhd`) provide raw `.iso` / `.img` booting in UEFI mode and Windows WIM / VHD
booting. See "Updating GRUB" below.

> **Latest release: [v3.2.1](https://github.com/GlitchLinux/Gdisk/releases/tag/Gdisk-v3.2.1)** - GRUB 2.14 in BIOS and UEFI, plus fixes for NTFS booting, menu icons and systems with several Gdisk disks. Update sticks with the v3.2.1 installers.

---

## Screenshots

| Main menu | Quickboot: files are recognised by name |
|---|---|
| <img src="https://raw.githubusercontent.com/GlitchLinux/Gdisk/assets/screenshots/main-menu.png" alt="Gdisk main menu" /> | <img src="https://raw.githubusercontent.com/GlitchLinux/Gdisk/assets/screenshots/quickboot.png" alt="Quickboot list with operating system icons" /> |
| **Boot options for an ISO** | **Boot options for a VHDX** |
| <img src="https://raw.githubusercontent.com/GlitchLinux/Gdisk/assets/screenshots/iso-boot-options.png" alt="Boot options for an ISO file" /> | <img src="https://raw.githubusercontent.com/GlitchLinux/Gdisk/assets/screenshots/vhd-boot-options.png" alt="Boot options for a VHDX file" /> |

---

## Features

- **Pure GRUB2 scripting** - no closed binaries; the whole menu system is editable text
- **Hybrid BIOS + UEFI** - one device boots on legacy CSM and modern UEFI machines
- **Raw ISO / IMG loopback boot** - direct UEFI booting of `.iso` and `.img` files
- **Dynamic pre-boot menus** - loopback-mounts an image, detects the OS, and offers the
  right boot paths automatically
- **Fast ISO scanner** - speed-optimised scan of every partition for bootable images
- **Partition & directory browser** - walks each partition and routes every file type to
  the correct boot handler
- **WIM / WinPE booting** - `.wim` and WinPE boot on both UEFI (grubfm `wimboot`) and BIOS,
  plus a native Windows Boot Manager loader
- **VHD / VHDX booting** - native NT6+ boot of `.vhd` and `.vhdx` via `ntloader` on both
  UEFI and BIOS, plus raw disk-mapping fallbacks (`map`, grub4dos, memdisk) for fixed VHDs.
  See "VHD / VHDX boot" below for the NTFS requirement.
- **GdiskChain** - finds `.gdisk` and `.vtoy` virtual disks in `/Gdisk` (and one folder deeper) and on the
  root of every other partition. The menu entry only shows when there is one
- **Live-system entries** - direct boot menus for Glitch Linux, Bonsai and other live distros
- **Bundled loaders** - rEFInd and an iPXE network-boot framework under `EFI/`, agFM (grubfm) under `boot/grub/agFM/`
- **Flexible installers** - portable Linux GUI installer, Linux CLI installer, Windows
  installer and iPXE network install, with selectable disk layouts
  (FAT32, FAT32 + NTFS, FAT32 + exFAT)
- **Self-contained installers** - the CLI and Windows installers also ship inside the device
  itself (`boot/Gdisk-Installer/`)

---

## Installing Gdisk

There are four ways to install Gdisk onto a target USB drive or disk. The Linux GUI installer is the recommended starting point.

### Method 1 - Linux GUI Installer (gdisk-v3.2.1-gui-linux)

| Image | Format | Description |
|---|---|---|
| [gdisk-v3.2.1-gui-linux](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2.1-gui-linux) | Portable Linux Binary | GUI Installer |

---

<img width="902" height="755" alt="gdisk-gui-installer" src="https://github.com/user-attachments/assets/9c380aac-ae52-4770-b055-aa717cec7c72" />

---

A graphical installer for Linux. It is a single portable binary, so there is nothing to install and no dependencies to set up first. Make it executable and launch it with `sudo`:

```bash
chmod +x gdisk-v3.2.1-gui-linux
sudo ./gdisk-v3.2.1-gui-linux
```

Root is required because the installer partitions, formats and writes boot code to the target disk. It drives the same **Create**, **Update** and **Repair** operations and the same disk layouts as the CLI installer below.

### Method 2 - Linux CLI Installer (gdisk-v3-installer.sh)

| Image | Format | Description |
|---|---|---|
| [gdisk-v3.2.1-installer.sh](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2.1-installer.sh) | Linux Bash Script | Interactive CLI Installer |

An interactive CLI installer that runs on any Linux system with GRUB2 tools available. Downloads the latest Gdisk files from GitHub and deploys them to the target device. Must be run as root:

```bash
chmod +x gdisk-v3-installer.sh
sudo ./gdisk-v3-installer.sh
```

**Requirements:** Linux with `git`, `parted`, `mkfs.vfat`, `rsync`, `grub-bios-setup` (from `grub-pc-bin`). Missing tools are detected and the installer offers to install them with your package manager (apt, dnf, yum, pacman or zypper). The NTFS and exFAT layouts additionally need `mkfs.ntfs` (`ntfs-3g`) or `mkfs.exfat`.

Three operations are available:

- **Create** - Wipe a whole disk, create a new MBR partition table with the layout of your choice (see below), deploy all Gdisk files, and install the BIOS + UEFI boot chain.
- **Update** - Install or refresh Gdisk onto an existing partition. Existing user data is preserved, Gdisk boot files are added/overwritten.
- **Repair** - Reinstall the MBR core.img and/or UEFI BOOTX64.EFI on an existing Gdisk device without touching user data. Useful when the boot chain is broken but your ISOs and other files are fine.

**Disk layouts for Create:**

| Layout | Partitions |
|---|---|
| Pure FAT32 | Single FAT32 partition across the whole disk |
| FAT32 + NTFS | 32 MB `Gdisk-EFI` FAT32 partition + `Gdisk-Ntfs` data partition (custom size or rest of disk) |
| FAT32 + exFAT | 32 MB `Gdisk-EFI` FAT32 partition + `Gdisk-exFAT` data partition (custom size or rest of disk) |

In the two hybrid layouts the small FAT32 partition holds the GRUB modules and `BOOTX64.EFI`, while the data partition holds your boot images (ISO / IMG / WIM / VHD). Use **FAT32 + NTFS** if you want native VHD / VHDX boot, which requires NTFS. Both hybrid layouts also avoid the 4 GiB single-file limit of FAT32.

**Offline, from a tree you already have:** every Gdisk stick, ISO and clone can install itself onto another disk.

```bash
sudo bash boot/Gdisk-Installer/gdisk-local-installer.sh
```

It uses the tree it lies in as the source and downloads nothing, so changes you made to the menus or theme
come along. Your files in `/Gdisk` are not copied, and it refuses to write to the disk it runs from.
The same works for any tree with `gdisk-v3-installer.sh --source=DIR`.

### Method 3 - Windows Installer (gdisk-v3-installer.exe)

| Image | Format | Description |
|---|---|---|
| [gdisk-v3-installer.exe](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.0/gdisk-v3-installer.exe) | Portable Windows Executable | GUI Installer |

A portable GUI installer for Windows and WinPE. Everything is self-contained - `wget.exe`, `7z.exe` and a cross-compiled `grub-bios-setup.exe` are all embedded. No installation or external dependencies required.

The installer fetches the latest Gdisk build from GitHub, partitions and formats the target with `diskpart`, deploys the files, and installs the BIOS + UEFI boot chain. Works on physical drives and mounted virtual disks - anything `diskpart` can see.

Operations:

- **Create Gdisk device** - Format the target disk as MBR/FAT32 and deploy Gdisk
- **Update / Repair** - Reinstall the MBR boot chain and refresh boot files (`boot/` and `EFI/`), preserving user data

**Note:** Run as Administrator. In WinPE, the installer works out of the box since WinPE runs with full privileges.

### Method 4 - iPXE Network Boot (no local media needed)

| Image | Format | Description |
|---|---|---|
| [Gdisk-ISO-v3.2-Installer-iPXE.iso](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2/Gdisk-ISO-v3.2-Installer-iPXE.iso) | Bootable ISO | iPXE boots minimal buildroot linux and then auto-launches gdisk cli installer |

For situations where you don't have a working Linux or Windows environment available, or you want to install Gdisk to the same disk you're booting from.

iPXE images boot a minimal buildroot live system entirely into RAM via network boot. Once booted, the Gdisk installer runs automatically. Because the OS is running from RAM, the target disk is completely free - you can install Gdisk to the very disk you booted from.

**Requirements:** Wired internet connection (Ethernet). The iPXE boot image must be flashed to a USB stick or disk first using any raw image writer (dd, Rufus, Etcher, etc) OR launch the .iso in a virtual machine with wifi so ethernet is virtualized. OR burn it to a cd/dvd and boot bare-metal.

**iPXE install workflow:**

1. Download the iPXE ISO image
2. Launch in Virtual-Machine OR: 
3. Flash it to a USB stick using dd, Rufus, Etcher or similar:
   ```bash
   sudo dd if=Gdisk-ISO-v3.2-iPXE.iso of=/dev/sdX bs=4M status=progress
   ```
4. Boot the target machine from the USB stick (BIOS or UEFI)
5. The system network-boots a minimal buildroot live environment into RAM
6. The Gdisk installer (`gdisk-v3.sh`) starts automatically
7. Select your target disk - this can be the same USB stick you booted from, since the live system is running entirely from RAM
8. The installer downloads and deploys Gdisk to the target

---

## Booting

Boot the target device in either BIOS/CSM or UEFI mode. The primary menu opens on
**Browse Partitions**; from there you can walk partitions and directories, and Gdisk
routes each `.iso`, `.img`, `.wim`, `.vhd`, `.vhdx` or `.vtoy` to the appropriate
pre-boot handler.

### Supported boot formats

Gdisk can directly boot the following file types from any attached partition:

| Format | Description |
|---|---|
| `.iso` | CD/DVD images - Linux, Windows, utilities |
| `.img` | Raw disk images |
| `.wim` | Windows Imaging Format / WinPE |
| `.vhd` / `.vhdx` | Virtual hard disks (Windows native boot) |
| `.vtoy` | Ventoy-compatible disk images (vDiskChain) |
| `.efi` | UEFI executables and shell applications |

### Bundled bootloaders

Gdisk ships with custom versions of several well-known bootloaders and network-boot tools, all accessible from the main menu:

- **agFM** (a1ive GrubFM) - file manager and boot helper with patched GRUB2 modules for raw ISO/IMG loopback in UEFI
- **rEFInd** - graphical UEFI boot manager for multi-OS setups
- **Ventoy** - vDiskChain support for `.vtoy` disk images
- **netboot.xyz** - iPXE-based network boot framework for installing or booting dozens of operating systems over the network

### VHD / VHDX boot

Drop `.vhd` or `.vhdx` files into the root, `/VHD/` or `/Gdisk/` of any attached
partition and pick **VHD / VHDX Boot** from the main menu, or reach them through the
browser or the Quickboot menu.

Boot methods offered per image:

| Method | Platform | Container support |
|---|---|---|
| **ntloader** (preferred) | BIOS + UEFI | fixed and dynamic VHD, VHDX |
| ntloader `ram=` (load to RAM) | BIOS + UEFI | fixed and dynamic VHD, VHDX |
| `ntboot --vhd` (native NT6+ boot) | UEFI + BIOS | fixed and dynamic VHD, VHDX |
| `map --type=HD` / `map -f` | UEFI | fixed VHD only |
| grub4dos `map` | BIOS | fixed VHD only |
| memdisk raw (loads to RAM) | BIOS | fixed VHD only |
| vDiskChain | UEFI + BIOS | fixed VHD only |

Native boot uses the Windows Boot Manager, so two host-volume constraints apply:

- **The VHD should live on an NTFS volume.** `bootmgr` attaches the VHD with its own
  filesystem drivers plus `bootvhd.dll`, and does not mount VHDs from FAT32 or exFAT.
- **FAT32 caps single files at 4 GiB.** Gdisk's own partition is FAT32, so anything
  larger than 4 GiB has to sit on a separate NTFS partition. The installer's
  **FAT32 + NTFS** layout provides this out of the box.

### Why ntloader is preferred for BIOS

On UEFI, `bootmgfw.efi` has VHD support compiled in. On BIOS, `bootmgr` must load
`\boot\bootvhd.dll` to attach the VHD, and Windows boot modules are version-locked:
a mismatched `bootmgr` / `bootvhd.dll` pair is rejected with Windows Boot Manager
status `0xc0000098` (`STATUS_FILE_INVALID`). ntloader ships its own `initrd.cpio`
containing a matched 10.0.20348 set (`bootmgr.exe`, `bootvhd.dll`, `boot.sdi`,
`bootx64.efi`), which avoids the problem entirely.

The `ntboot` entries remain as a fallback. They use `bootmgr-nt11.exe`
(10.0.22621.2283) paired with `bootvhd.dll` (10.0.22621.1555) rather than the older
`bootmgr.exe` (10.0.19041.1), which is kept only for the BIOS WIM boot path.

Supporting files live in `boot/grub/ntloader/` (ntloader binaries plus `initrd.cpio`)
and `boot/grub/wimboot/` (`wimboot.xz` holding `bootmgfw.efi` for UEFI, plus
`bootmgr.exe`, `bootmgr-nt11.exe`, `bootvhd.dll` and `boot.sdi` for BIOS).

You can also test a device without rebooting using the bundled QEMU launcher. It boots the
physical disk Gdisk is installed on and asks whether to use BIOS (SeaBIOS) or UEFI (OVMF):

```bash
./Qemu-Boot.sh     # choose BIOS or UEFI (UEFI requires: apt install ovmf)
```

The standalone `qemu-bios.sh` and `qemu-uefi.sh` scripts remain in `boot/Gdisk-Scripts/`.

---

## Install without a USB stick (Debian / Ubuntu)

Gdisk can be added to the GRUB of almost any installed Debian or Ubuntu system. No USB stick, no new
partition and no formatting: it goes into `/boot/gdisk` and shows up as an entry in the normal GRUB menu.

```bash
wget https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2_3.2.1-0.2_amd64.deb
sudo apt install ./gdisk-v3.2_3.2.1-0.2_amd64.deb
sudo gdisk-grub install     # later: update | remove
```

- **UEFI:** Gdisk runs its own GRUB 2.14 with all its features. Secure Boot must be off.
- **BIOS:** Gdisk's menus run in the GRUB of your distro, without Gdisk's extra modules.
- Works with `/boot` on the root partition or on its own partition (400 MB free), also when it is encrypted
  with LUKS. In UEFI mode Gdisk then asks for the passphrase once more, because it starts its own GRUB.

The package is also in the [Glitch Linux apt repo](https://glitchlinux.com/apt): `sudo apt install gdisk-v3.2`

---

## Updating GRUB

`boot/Gdisk-Scripts/gdisk-grub-update.sh` checks https://git.savannah.gnu.org/git/grub.git for a
new stable GRUB release. If there is one, it asks, builds it and puts it into the Gdisk tree.

```bash
boot/Gdisk-Scripts/gdisk-grub-update.sh --check           # only check
sudo boot/Gdisk-Scripts/gdisk-grub-update.sh              # check, build and update
sudo boot/Gdisk-Scripts/gdisk-grub-update.sh --ref REF    # a given tag, branch or commit
boot/Gdisk-Scripts/gdisk-grub-update.sh --extract DIR     # only unpack the build files
```

Run it in a clone of Gdisk, not on an installed stick. Sticks get the new GRUB through
Gdisk-Installer -> Update. Boot-test in BIOS and UEFI before releasing. Made for Debian 13;
missing build packages are listed and can be installed by the script.

The build files are packed in `boot/grub/grub-src/gdisk-grub-VERSION.tar.xz` and are only unpacked
for a build. The add-on modules are compiled in through GRUB's own `GRUB_CONTRIB` hook. Fixes to
GRUB itself are in `patches/`, each with its reason. If a patch no longer fits a new release, the
build stops and nothing is changed. After editing unpacked files, pack them again with:

```bash
tar -C DIR -cJf boot/grub/grub-src/gdisk-grub-VERSION.tar.xz Gdisk-Grub
```

---

## Building an ISO

`boot/Gdisk-Mkiso/` builds bootable Gdisk images from the tree it lives in, on Linux
and on Windows. No root and no loop mounts are needed, and the source tree is only read.

| Builder | Output |
|---|---|
| `mkiso-auto-custom` | unattended `Gdisk-v3.2.iso`: BIOS + UEFI El Torito, isohybrid MBR/GPT (recognised by Rufus) |
| `mkiso-custom` | same ISO type, asks for the source tree and output path |
| `gdisk-mkiso` | fetches this repo and builds `Gdisk-v3.iso` |
| `mkiso-gbooter` | ISO for USB sticks: BIOS boot via G-bootmgr / syslinux, for Rufus ISO mode and persistence |
| `mkiso-hybrid` | MBR disk image, one FAT32 partition + G-bootmgr (dd to USB, or mount as `.vhd`) |

Linux (needs `xorriso`, `mtools`, `dosfstools`):

```bash
bash boot/Gdisk-Mkiso/mkiso-auto-custom.sh
```

Windows 10/11: double-click `boot\Gdisk-Mkiso\mkiso-auto-custom.cmd` (or another `.cmd`).
The portable runtime (bash, xorriso, mtools, mkfs.vfat from MSYS2) ships as
`boot/grub/mkiso-bin/bin.tar.xz` (9 MiB) and is unpacked once to
`%LOCALAPPDATA%\Gdisk-Mkiso` with Windows' own `tar.exe`. `mkiso-shell.cmd` opens a
bash prompt with the same toolchain for hand-made xorriso builds.

Gdisk boots only through `/boot/grub/gdisk.cfg`: `core.img`, `G-bootmgr` and `BOOTX64.EFI`
all start it, in BIOS and UEFI. No `grub.cfg` is shipped or added to the images.

## Layout

```
Gdisk/
├── boot/
│   ├── grub/                           GRUB2 core: modules, theme, images, and all menu logic
│   │   ├── gdisk.cfg                   main menu (v3.2), the only file the boot loaders start
│   │   ├── gdisk-partitions.cfg        "Browse Partitions" partition list
│   │   ├── gdisk-browse.cfg            directory browser
│   │   ├── gdisk-scan.cfg              GdiskChain: list of .gdisk / .vtoy virtual disks
│   │   ├── gdisk-vdisk-find.cfg        the search behind it, also decides if the menu entry shows
│   │   ├── gdisk-boot.cfg              dynamic loader for .iso .img .wim .vhd .vhdx .vtoy
│   │   ├── iso-preboot.cfg             ISO pre-boot menu (loopback + OS detection)
│   │   ├── img-preboot.cfg             IMG pre-boot menu (loopback + analysis)
│   │   ├── wim-preboot.cfg             WIM pre-boot menu
│   │   ├── vhd-preboot.cfg             VHD/VHDX pre-boot menu (ntloader, ntboot, raw maps)
│   │   ├── iso-scan.cfg                speed-optimised ISO scanner
│   │   ├── vhd-scan.cfg                .vhd/.vhdx auto-scan across all partitions
│   │   ├── wimdiskchain.cfg            dynamic WIM boot scanner (all partitions)
│   │   ├── wimboot-scan.cfg            wimboot payload with dynamic .wim discovery
│   │   ├── winpe-native.cfg            native Windows Boot Manager / WinPE loader
│   │   ├── winpe-iso.cfg               WinPE ISO boot menu
│   │   ├── vdiskchain.cfg              .vtoy disk-image auto-scan and chainload
│   │   ├── glitch-live.cfg             Glitch Linux live boot
│   │   ├── linux-live.cfg              Linux live system boot entries
│   │   ├── grub-ipxe.cfg               Glitch iPXE multi-net-boot (UEFI / BIOS)
│   │   ├── system.cfg                  System menu
│   │   ├── release.cfg                 disclaimer / banner screen
│   │   ├── iso-boot.cfg  iso-menu.cfg  legacy v2.0 ISO menus (not linked from main menu)
│   │   ├── boot-local-efi.cfg          boot local EFI loader from 1st drive (unlinked helper)
│   │   ├── i386-pc/                    BIOS modules + patched core-patched.img / boot.img
│   │   ├── x86_64-efi/                 UEFI modules
│   │   ├── grub-src/                   packed GRUB build files (used by gdisk-grub-update.sh)
│   │   ├── img-2-boot/                 img2efi and img2lkrn: turn a bootable .img into a .efi (UEFI) or .lkrn (BIOS)
│   │   ├── ntloader/                   ntloader v3.0.7 + initrd.cpio (NT6+ VHD/VHDX/WIM)
│   │   ├── mkiso-bin/                  Windows runtime for the ISO builders (bin.tar.xz)
│   │   ├── agFM/  theme/  images/  fonts/  locale/  wimboot/  vdiskchain/   supporting assets
│   │   └── efi.img  font.pf2  grubenv
│   ├── Gdisk-Installer/                CLI, Windows and GUI installers (+ payload helpers)
│   ├── Gdisk-Mkiso/                    ISO/image builders: Linux .sh + Windows .cmd launchers
│   └── Gdisk-Scripts/                  GRUB updater, QEMU launchers, grub4dos generator, WIM converters, download helpers
├── EFI/
│   ├── BOOT/BOOTX64.EFI                UEFI boot binary (upstream GRUB + Gdisk modules)
│   ├── refind/                         rEFInd boot manager
│   └── iPXE/                           iPXE network-boot binary (Glitch-iPXE.efi)
├── Gdisk/                              drop folder for bootable files (.iso .img .vtoy .wim .vhd .vhdx .ima)
├── Qemu-Boot.sh                        boot this device in QEMU (BIOS or UEFI)
├── autorun.inf
├── Gdisk.ico
└── README.md
```

## Release Downloads - v3.2.1

| File | Use it for | Size |
|------|-----------|------|
| [`gdisk-v3.2.1-gui-linux`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2.1-gui-linux) | **Recommended.** Graphical installer, portable binary | 40.2 MB |
| [`gdisk-v3.2.1-installer.sh`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2.1-installer.sh) | Command-line installer (bash script) | 68.6 KB |
| [`gdisk-v3-installer.exe`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2/gdisk-v3-installer.exe) | Windows portable GUI installer (v3.0, FAT32 only) | 11.4 MB |
| [`gdisk-v3.2_3.2.1-0.2_amd64.deb`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/gdisk-v3.2_3.2.1-0.2_amd64.deb) | Debian/Ubuntu package: adds Gdisk to an installed system's GRUB, no USB needed. Includes the installers | 40.3 MB |
| [`Gdisk-ISO-v3.2.1.iso`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/Gdisk-ISO-v3.2.1.iso) | Full bootable image with complete Gdisk repo | 158.6 MB |
| [`Gdisk-ISO-v3.2.1-installer.iso`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2.1/Gdisk-ISO-v3.2.1-installer.iso) | Minimal Buildroot Linux Gdisk installer | 43.7 MB |
| [`Gdisk-ISO-v3.2-iPXE.iso`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2/Gdisk-ISO-v3.2-iPXE.iso) | iPXE network-boot to full Gdisk ISO | 3.0 MB |
| [`Gdisk-ISO-v3.2-Installer-iPXE.iso`](https://github.com/GlitchLinux/Gdisk/releases/download/Gdisk-v3.2/Gdisk-ISO-v3.2-Installer-iPXE.iso) | iPXE network-boot to minimal Buildroot Gdisk installer | 3.0 MB |

<details>
<summary>Checksums (SHA-256)</summary>

```
e2de2bbd1fe3ae31523b24a15e21739dfc2f046dfd51000e99e1ea2eeaa21bdc  gdisk-v3.2.1-gui-linux
f9616a3ec0075ec12f13e945779e6170b714423578bd4819d6cbb74be026ea3a  gdisk-v3.2.1-installer.sh
59f16167b993e3d9f4b43802586cc3984b3e252780c0eabecdc87f0b8d2c93ae  gdisk-v3-installer.exe
4f44cfde7abbf6b7af5b58708f0b1227925aca66b38f21e16f9d9fc8985034b3  gdisk-v3.2_3.2.1-0.2_amd64.deb
a9f380dd3de86016ea1208b3abe3dcb6de433efb952a0c285263339b958ce24b  Gdisk-ISO-v3.2.1.iso
2430f2fc2dcac64545219c17c7cb80a98dc7a471c030aad1b9c67df08082a840  Gdisk-ISO-v3.2.1-installer.iso
0e3d5c71a035746c347293f60f2f1e3a1af2cc74ea8d816884d17ec48a004a19  Gdisk-ISO-v3.2-iPXE.iso
c6af1e58d3cf3546d1a1843c9b5c632a0b934faa2b80ffb3737e307f53807051  Gdisk-ISO-v3.2-Installer-iPXE.iso
```

</details>

---

![Gdisk Banner](https://github.com/user-attachments/assets/014a9470-a477-4c9e-b66e-2482cd2bb0e8)

---

Source: https://github.com/GlitchLinux · Glitch::blog https://glitchlinux.com/blog · GPLv3
