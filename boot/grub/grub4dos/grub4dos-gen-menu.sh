#!/bin/bash

clear

sudo cp * /tmp/
sudo cp ../../Gdisk-Installer/gdisk.ascii /tmp/

cd /tmp

sudo chmod +x /tmp/lolcat /tmp/borderize

sudo rm -f /tmp/grub4dos-generate /tmp/grub4dos-list /tmp/gdisk-path

cat > "/tmp/grub4dos-generate" << 'EOF'

LOG=/tmp/gdisk-scan.log
: > "$LOG"

cat /tmp/gdisk.ascii | /tmp/lolcat
echo
sudo -v

# ---------------------------------------------------------------
#  Discover ALL Gdisk devices. Three independent sources, merged:
#    1. lsblk  (udev label cache)
#    2. blkid  (as root, probes the real superblocks, no cache)
#    3. content: any mounted partition holding /Gdisk + /boot/grub
#       (catches sticks that were relabeled)
#  Label match: ^gdisk*  (Gdisk-v3, Gdisk-Ntfs, Gdisk-exFAT, ...)
#  Gdisk-EFI is the helper partition in hybrid layouts, skipped.
#  Log of the scan: /tmp/gdisk-scan.log
# ---------------------------------------------------------------
declare -A SEEN
DEVS=()

is_gdisk_label() {
    local l="${1,,}"
    [[ "$l" == gdisk* && "$l" != "gdisk-efi" ]]
}

add_dev() {   # dev label fs source
    local dev="$1" label="$2" fs="$3" src="$4"
    [ -b "$dev" ] || return 0
    [ -n "${SEEN[$dev]:-}" ] && return 0
    SEEN[$dev]=1
    DEVS+=("$dev|${label:-(no label)}|${fs:-?}")
    echo "found $dev label='$label' fs='$fs' via $src" >> "$LOG"
}

# 1) lsblk - parsed with regex only, never eval'd (labels are untrusted)
while IFS= read -r line; do
    k=""; l=""; f=""
    [[ "$line" =~ KNAME=\"([^\"]*)\" ]]  && k="${BASH_REMATCH[1]}"
    [[ "$line" =~ LABEL=\"([^\"]*)\" ]]  && l="${BASH_REMATCH[1]}"
    [[ "$line" =~ FSTYPE=\"([^\"]*)\" ]] && f="${BASH_REMATCH[1]}"
    [ -n "$f" ] || continue
    is_gdisk_label "$l" && add_dev "$k" "$l" "$f" lsblk
done < <(lsblk -pP -o KNAME,LABEL,FSTYPE 2>>"$LOG")

# 2) blkid as root (bypasses the udev/blkid caches)
while IFS= read -r line; do
    d="${line%%:*}"; l=""; f=""
    [[ "$line" =~ [[:space:]]LABEL=\"([^\"]*)\" ]] && l="${BASH_REMATCH[1]}"
    [[ "$line" =~ [[:space:]]TYPE=\"([^\"]*)\" ]]  && f="${BASH_REMATCH[1]}"
    is_gdisk_label "$l" && add_dev "$d" "$l" "$f" blkid
done < <(sudo blkid -c /dev/null -s LABEL -s TYPE 2>>"$LOG")

# 3) content: mounted partition with /Gdisk and /boot/grub
while read -r src tgt fst; do
    src="${src%%\[*}"
    tgt=$(printf '%b' "$tgt")
    [ -d "$tgt/Gdisk" ] && [ -d "$tgt/boot/grub" ] || continue
    l=$(lsblk -ndo LABEL "$src" 2>/dev/null | head -n1)
    [ "${l,,}" = "gdisk-efi" ] && continue
    add_dev "$src" "$l" "$fst" content
done < <(findmnt -rno SOURCE,TARGET,FSTYPE 2>/dev/null | grep '^/dev/')

TOTAL=${#DEVS[@]}
OK=0
FAIL=0

if (( TOTAL > 0 )); then
    mapfile -t DEVS < <(printf '%s\n' "${DEVS[@]}" | sort)
fi

# parent disk + "partition n of m" per disk
declare -A PCNT PPOS
PARENT=()
for ent in "${DEVS[@]}"; do
    dev="${ent%%|*}"
    p=$(lsblk -ndo PKNAME "$dev" 2>/dev/null | head -n1)
    [ -n "$p" ] || p="${dev#/dev/}"
    PARENT+=("$p")
    PCNT[$p]=$(( ${PCNT[$p]:-0} + 1 ))
done

# ---------------------------------------------------------------
#  Progress block (4 lines, redrawn in place per device):
#    [1/4] sdb  no: 1 of 2
#    [] /dev/sdb1  label: Gdisk-v3
#    [] Boot files  2 iso 1 img 0 wim
#     50% [██████████░░░░░░░░░░]
# ---------------------------------------------------------------
BLOCK_H=4

bar_line() {
    local done_n=$1 w=20 f i fill="" rest=""
    f=$(( done_n * w / TOTAL ))
    for (( i=0; i<w; i++ )); do
        if (( i < f )); then fill+="█"; else rest+="░"; fi
    done
    printf '%3d%% [%s%s]\n' $(( done_n * 100 / TOTAL )) "$fill" "$rest"
}

block() {   # state idx dev label parent pos pcnt done detail
    local st="$1" idx="$2" dev="$3" label="$4" par="$5" pos="$6" pc="$7" dn="$8" detail="$9" mark col
    case "$st" in
        run) mark=''; col=33 ;;
        ok)  mark=''; col=32 ;;
        *)   mark='✘'; col=31 ;;
    esac
    printf '[%d/%d] %s  no: %d of %d\n' "$idx" "$TOTAL" "$par" "$pos" "$pc"
    printf '\033[%dm[%s]\033[0m %s  label: %s\n' "$col" "$mark" "$dev" "$label"
    printf '\033[%dm[%s]\033[0m Boot files  %s\n' "$col" "$mark" "$detail"
    bar_line "$dn"
}

clear_block() { printf '\033[%dA\033[J' "$BLOCK_H"; }

if (( TOTAL == 0 )); then
    echo "[!] No Gdisk devices found"
    echo "    scan log: $LOG"
    {
        echo "--- no devices matched. raw lsblk: ---"
        lsblk -pP -o KNAME,LABEL,FSTYPE,MOUNTPOINT 2>&1
        echo "--- raw blkid (root): ---"
        sudo blkid -c /dev/null 2>&1
    } >> "$LOG"
else
    i=0
    for ent in "${DEVS[@]}"; do
        i=$(( i + 1 ))
        IFS='|' read -r dev label fs <<< "$ent"
        par="${PARENT[$(( i - 1 ))]}"
        PPOS[$par]=$(( ${PPOS[$par]:-0} + 1 ))
        pos="${PPOS[$par]}"
        pc="${PCNT[$par]}"

        block run "$i" "$dev" "$label" "$par" "$pos" "$pc" $(( i - 1 )) "scanning..."

        status=""
        detail=""

        mp=$(findmnt -rn -S "$dev" -o TARGET 2>/dev/null | head -n1)
        mp=$(printf '%b' "$mp")
        ours=0
        if [ -z "$mp" ]; then
            mp="/tmp/gdisk-g4d-$$-$i"
            if sudo mkdir -p "$mp" && sudo mount "$dev" "$mp" 2>/dev/null; then
                ours=1
            else
                sudo rmdir "$mp" 2>/dev/null
                mp=""
                status="fail"; detail="mount failed"
            fi
        fi

        if [ -n "$mp" ]; then
            opts=$(findmnt -rn -T "$mp" -o OPTIONS 2>/dev/null | head -n1)
            case ",$opts," in
                *,ro,*) status="fail"; detail="mounted read-only" ;;
                *)
                    out=$(sudo bash /tmp/gen-menulst "$mp" 2>&1)
                    if grep -q 'no /Gdisk dir' <<< "$out"; then
                        status="fail"; detail="no /Gdisk dir"
                    elif sudo test -s "$mp/menu.lst"; then
                        status="ok"
                        detail=$(sed -n 's/.*Entries: \([0-9]*\) ISO, \([0-9]*\) IMG, \([0-9]*\) WIM.*/\1 iso \2 img \3 wim/p' <<< "$out")
                    else
                        status="fail"; detail="write failed"
                    fi
                    ;;
            esac
            if (( ours )); then
                sync
                sudo umount "$mp" 2>/dev/null
                sudo rmdir "$mp" 2>/dev/null
            fi
        fi

        echo "result $dev: $status $detail" >> "$LOG"

        clear_block
        if [ "$status" = "ok" ]; then
            OK=$(( OK + 1 ))
            block ok "$i" "$dev" "$label" "$par" "$pos" "$pc" "$i" "$detail"
        else
            FAIL=$(( FAIL + 1 ))
            block fail "$i" "$dev" "$label" "$par" "$pos" "$pc" "$i" "$detail"
        fi

        # not the last one: let the result show briefly, then wipe it for the next device
        if (( i < TOTAL )); then
            sleep 0.6
            clear_block
            # failures stay on screen as one line
            [ "$status" = "ok" ] || printf '\033[31m[✘]\033[0m %s  %s\n' "${dev#/dev/}" "$detail"
        fi
    done
    printf '%d ok' "$OK"
    (( FAIL > 0 )) && printf '  %d fail' "$FAIL"
    echo
fi
echo

echo  "  ~  SCRIPT WILL AUTO-EXIT IN: 10 SECONDS  ~  " > /tmp/grub4dos-list

cat /tmp/grub4dos-list | /tmp/borderize

sudo rm -rf /tmp/lolcat /tmp/borderize /tmp/gen-menulst /tmp/gdisk.ascii /tmp/gdisk-path  /tmp/grub4dos*

sleep 10

exit

EOF

# Window: 50x22 = original 50 cols, 4-line progress block + 2 spare rows for failure lines
xterm -geometry 50x22 -e 'bash "/tmp/grub4dos-generate"' &
