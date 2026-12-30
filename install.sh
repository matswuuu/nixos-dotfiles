#!/usr/bin/env bash
# Full NixOS install from the live ISO using this flake.
#
#   git clone https://github.com/matswuuu/nixos-dotfiles && cd nixos-dotfiles
#   sudo ./install.sh
#
# Modes:
#   wipe : erase the selected disks entirely
#   dual : dual boot (e.g. next to Windows) - only the largest block of unallocated
#          space on each disk is used, existing partitions are never touched.
#          The Windows ESP can be reused for /boot if it is big enough (>= 512MiB),
#          otherwise a separate 1GiB ESP is created in the free space.
#
# Steps:
#   1. partition + format disks (btrfs subvolumes, same layout as hosts/main)
#        main disk : EFI (vfat, /boot) + btrfs with @, @home, @nix, @log
#        games disk: btrfs @games -> /home/<user>/games   (optional, main host)
#        data disk : btrfs @data  -> /mnt/data            (optional, main host)
#   2. copy this repo to /home/<user>/nixos-dotfiles on the new system
#   3. regenerate hosts/<host>/hardware/hardware-configuration.nix, update disk UUIDs
#   4. install the sops age key (optional)
#   5. nixos-install --flake .#<host>, set root + user passwords
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  exec sudo -E bash "$0" "$@"
fi

MNT=/mnt
BTRFS_OPTS="compress=zstd"
REPO_SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export NIX_CONFIG="experimental-features = nix-command flakes"

die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo ">> $*"; }

# /dev/nvme0n1 -> /dev/nvme0n1p1, /dev/sda -> /dev/sda1
part() {
  if [[ $1 =~ [0-9]$ ]]; then echo "${1}p$2"; else echo "${1}$2"; fi
}

confirm_wipe() {
  local disk=$1 answer
  echo
  lsblk -o NAME,SIZE,MODEL,FSTYPE,MOUNTPOINTS "$disk"
  read -rp "ALL DATA ON $disk WILL BE DESTROYED. Type the disk path again to confirm: " answer
  [[ $answer == "$disk" ]] || die "confirmation did not match, aborting"
}

confirm_free() {
  local disk=$1 min=$2 answer region
  echo
  parted -s "$disk" unit GiB print free 2>/dev/null || lsblk -o NAME,SIZE,MODEL,FSTYPE "$disk"
  region=$(free_region_desc "$disk" "$min")
  echo "NixOS will be installed into: $region"
  echo "Existing partitions on $disk will NOT be touched."
  read -rp "Type 'yes' to continue: " answer
  [[ $answer == yes ]] || die "aborted"
}

# ---------- Free-space (dual boot) helpers ----------
ESP_GUID=c12a7328-f81f-11d2-ba4b-00a0c93ec93b

# Partition table type of a disk: gpt, msdos, ... or "none" for a blank disk.
disk_label() {
  local label
  label=$(parted -sm "$1" print 2>/dev/null | awk -F: 'NR==2 {print $6}' || true)
  if [[ -z $label || $label == unknown ]]; then
    [[ -z $(blkid -p "$1" 2>/dev/null || true) ]] || die "$1 has no partition table but contains data, refusing to touch it"
    echo none
  else
    echo "$label"
  fi
}

# Make sure the disk is GPT. A completely blank disk gets a new GPT label.
check_gpt() {
  case $(disk_label "$1") in
    gpt | none) ;;
    *) die "$1 does not use a GPT partition table; dual boot mode only supports GPT (UEFI) disks" ;;
  esac
}
ensure_gpt() {
  [[ $(disk_label "$1") == none ]] && parted -s "$1" -- mklabel gpt && udevadm settle
  return 0
}

# Largest unallocated region of a GPT disk, MiB-aligned: prints "<start> <end>" (MiB).
largest_free() {
  parted -sm "$1" unit MiB print free | awk -F: '
    $5 ~ /^free/ {
      s = $2; e = $3; sub(/MiB/, "", s); sub(/MiB/, "", e)
      s = (s == int(s)) ? s : int(s) + 1; e = int(e)
      if (e - s > best) { best = e - s; bs = s; be = e }
    }
    END { if (best > 0) print bs, be }'
}

# Human readable description of the region that will be used; dies if it is too small.
free_region_desc() {
  local disk=$1 min=$2 start end
  if [[ $(disk_label "$disk") == none ]]; then
    echo "the whole (blank) disk"
    return
  fi
  read -r start end < <(largest_free "$disk") || true
  [[ -n ${start:-} ]] || die "no unallocated space on $disk"
  (( end - start >= min )) || die "largest free block on $disk is $(( end - start ))MiB, need at least ${min}MiB"
  echo "${start}MiB - ${end}MiB ($(( (end - start) / 1024 ))GiB)"
}

partitions() { lsblk -nrpo PATH,TYPE "$1" | awk '$2 == "part" {print $1}'; }

# Create a partition and print its device path (found by diffing partitions before/after,
# since GPT reuses the lowest free partition number).
mkpart_new() {
  local disk=$1 name=$2 fs=$3 start=$4 end=$5 before new
  before=$(partitions "$disk")
  parted -s "$disk" -- mkpart "$name" "$fs" "${start}MiB" "${end}MiB"
  partprobe "$disk" 2>/dev/null || true
  udevadm settle
  new=$(comm -13 <(sort <<<"$before") <(partitions "$disk" | sort))
  [[ -n $new && $(wc -l <<<"$new") -eq 1 ]] || die "could not identify new partition on $disk"
  echo "$new"
}

part_number() { cat "/sys/class/block/$(basename "$1")/partition"; }

# Existing ESP on a disk: prints "<path> <size in bytes>" of the first one found.
find_esp() {
  lsblk -nrpbo PATH,PARTTYPE,SIZE "$1" | awk -v g="$ESP_GUID" 'tolower($2) == g {print $1, $3; exit}'
}

# Create one btrfs partition: whole disk (wipe mode) or largest free block (dual mode).
# Prints the partition path.
data_partition() {
  local disk=$1 name=$2 start end
  if [[ $MODE == wipe ]]; then
    wipefs -a "$disk" >&2
    parted -s "$disk" -- mklabel gpt mkpart "$name" btrfs 1MiB 100%
    udevadm settle
    part "$disk" 1
  else
    ensure_gpt "$disk"
    read -r start end < <(largest_free "$disk")
    mkpart_new "$disk" "$name" btrfs "$start" "$end"
  fi
}

# Format a partition as btrfs and create the given subvolumes on it.
make_btrfs() {
  local dev=$1 label=$2; shift 2
  mkfs.btrfs -f -L "$label" "$dev"
  mount "$dev" "$MNT"
  for sv in "$@"; do
    btrfs subvolume create "$MNT/$sv"
  done
  umount "$MNT"
}

uuid() { blkid -s UUID -o value "$1"; }

# Replace the by-uuid device inside the `fileSystems."<mountpoint>"` block of a nix file.
set_fs_uuid() {
  local file=$1 mountpoint=$2 new=$3
  sed -i "\|fileSystems.\"$mountpoint\" = {|,\|};| s|/dev/disk/by-uuid/[^\"]*|/dev/disk/by-uuid/$new|" "$file"
}

for cmd in git parted partprobe blkid mkfs.btrfs mkfs.fat nixos-install nixos-generate-config; do
  command -v "$cmd" >/dev/null || die "$cmd not found (on the ISO try: nix-shell -p git)"
done
[[ -f $REPO_SRC/flake.nix ]] || die "run this script from the nixos-dotfiles repo"

# ---------- Questions ----------
mapfile -t HOSTS < <(find "$REPO_SRC/hosts" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
echo "Available hosts: ${HOSTS[*]}"
read -rp "Host [main]: " HOST
HOST=${HOST:-main}
[[ -d $REPO_SRC/hosts/$HOST ]] || die "unknown host $HOST"
HW_DIR=hosts/$HOST/hardware

DEFAULT_USER=$(sed -n 's|.*import ./users/\([^;]*\);.*|\1|p' "$REPO_SRC/flake.nix")
read -rp "Username [$DEFAULT_USER]: " USERNAME
USERNAME=${USERNAME:-$DEFAULT_USER}
[[ $USERNAME =~ ^[a-z_][a-z0-9_-]*$ ]] || die "invalid username: $USERNAME"

echo
echo "Install mode:"
echo "  1) wipe - erase the selected disks entirely"
echo "  2) dual - dual boot: use only unallocated space, keep existing partitions (e.g. Windows)"
read -rp "Mode [1]: " MODE
case ${MODE:-1} in
  1 | wipe) MODE=wipe ;;
  2 | dual) MODE=dual ;;
  *) die "invalid mode: $MODE" ;;
esac

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,TYPE
echo
read -rp "Main disk (e.g. /dev/nvme0n1): " MAIN_DISK
[[ -b $MAIN_DISK ]] || die "$MAIN_DISK is not a block device"

REUSE_ESP=""
if [[ $MODE == dual ]]; then
  check_gpt "$MAIN_DISK"
  read -r esp_path esp_size < <(find_esp "$MAIN_DISK") || true
  if [[ -n ${esp_path:-} ]]; then
    if (( esp_size >= 512 * 1024 * 1024 )); then
      read -rp "Reuse existing ESP $esp_path ($(( esp_size / 1024 / 1024 ))MiB) for /boot? It will NOT be formatted [Y/n]: " answer
      [[ ${answer:-y} =~ ^[Yy] ]] && REUSE_ESP=$esp_path
    else
      echo "Existing ESP $esp_path is only $(( esp_size / 1024 / 1024 ))MiB (too small for NixOS kernels);"
      echo "a separate 1GiB ESP will be created in the free space."
    fi
  fi
fi

GAMES_DISK="" DATA_DISK=""
if [[ -f $REPO_SRC/$HW_DIR/disk3.nix ]]; then
  read -rp "Games disk (empty to skip): " GAMES_DISK
  [[ -z $GAMES_DISK || -b $GAMES_DISK ]] || die "$GAMES_DISK is not a block device"
fi
if [[ -f $REPO_SRC/$HW_DIR/disk2.nix ]]; then
  read -rp "Data disk (empty to skip): " DATA_DISK
  [[ -z $DATA_DISK || -b $DATA_DISK ]] || die "$DATA_DISK is not a block device"
fi
for d in "$GAMES_DISK" "$DATA_DISK"; do
  [[ -n $d && $d == "$MAIN_DISK" ]] && die "$d is already used as the main disk"
done
[[ -n $GAMES_DISK && $GAMES_DISK == "$DATA_DISK" ]] && die "games and data disk must differ"
if [[ $MODE == dual ]]; then
  for d in "$GAMES_DISK" "$DATA_DISK"; do
    [[ -n $d ]] && check_gpt "$d"
  done
fi

read -rp "Path to sops age key (keys.txt, empty to skip): " AGE_KEY
[[ -z $AGE_KEY || -f $AGE_KEY ]] || die "$AGE_KEY does not exist"

if [[ $MODE == wipe ]]; then
  confirm_wipe "$MAIN_DISK"
  [[ -n $GAMES_DISK ]] && confirm_wipe "$GAMES_DISK"
  [[ -n $DATA_DISK ]] && confirm_wipe "$DATA_DISK"
else
  # main: >= 20GiB for the root fs (+1GiB if a new ESP is needed)
  main_min=$(( 20 * 1024 ))
  [[ -z $REUSE_ESP ]] && main_min=$(( main_min + 1024 ))
  confirm_free "$MAIN_DISK" "$main_min"
  [[ -n $GAMES_DISK ]] && confirm_free "$GAMES_DISK" 1024
  [[ -n $DATA_DISK ]] && confirm_free "$DATA_DISK" 1024
fi

umount -R "$MNT" 2>/dev/null || true

# ---------- Partition + format ----------
step "Partitioning $MAIN_DISK ($MODE mode)"
if [[ $MODE == wipe ]]; then
  wipefs -a "$MAIN_DISK"
  parted -s "$MAIN_DISK" -- \
    mklabel gpt \
    mkpart ESP fat32 1MiB 1GiB \
    set 1 esp on \
    mkpart nixos btrfs 1GiB 100%
  udevadm settle
  BOOT_PART=$(part "$MAIN_DISK" 1)
  ROOT_PART=$(part "$MAIN_DISK" 2)
  mkfs.fat -F 32 -n BOOT "$BOOT_PART"
else
  ensure_gpt "$MAIN_DISK"
  read -r FREE_START FREE_END < <(largest_free "$MAIN_DISK")
  if [[ -n $REUSE_ESP ]]; then
    BOOT_PART=$REUSE_ESP
    echo "Reusing existing ESP $BOOT_PART (not formatted)"
  else
    BOOT_PART=$(mkpart_new "$MAIN_DISK" ESP fat32 "$FREE_START" $(( FREE_START + 1024 )))
    parted -s "$MAIN_DISK" -- set "$(part_number "$BOOT_PART")" esp on
    udevadm settle
    mkfs.fat -F 32 -n NIXBOOT "$BOOT_PART"
    FREE_START=$(( FREE_START + 1024 ))
  fi
  ROOT_PART=$(mkpart_new "$MAIN_DISK" nixos btrfs "$FREE_START" "$FREE_END")
fi
make_btrfs "$ROOT_PART" nixos @ @home @nix @log

GAMES_PART="" DATA_PART=""
if [[ -n $GAMES_DISK ]]; then
  step "Preparing games disk $GAMES_DISK"
  GAMES_PART=$(data_partition "$GAMES_DISK" games)
  make_btrfs "$GAMES_PART" games @games
fi
if [[ -n $DATA_DISK ]]; then
  step "Preparing data disk $DATA_DISK"
  DATA_PART=$(data_partition "$DATA_DISK" data)
  make_btrfs "$DATA_PART" data @data
fi

# ---------- Mount ----------
step "Mounting under $MNT"
mount -o "subvol=@,$BTRFS_OPTS" "$ROOT_PART" "$MNT"
mkdir -p "$MNT"/{boot,home,nix,var/log}
mount -o "subvol=@home,$BTRFS_OPTS" "$ROOT_PART" "$MNT/home"
mount -o "subvol=@nix,$BTRFS_OPTS" "$ROOT_PART" "$MNT/nix"
mount -o "subvol=@log,$BTRFS_OPTS" "$ROOT_PART" "$MNT/var/log"
mount -o fmask=0022,dmask=0022 "$BOOT_PART" "$MNT/boot"

# ---------- Repo ----------
USER_HOME=$MNT/home/$USERNAME
REPO=$USER_HOME/nixos-dotfiles
step "Copying flake to /home/$USERNAME/nixos-dotfiles"
mkdir -p "$USER_HOME"
rm -rf "$REPO"
cp -a "$REPO_SRC" "$REPO"
git config --global --add safe.directory "$REPO"

# Hardware config: generated before games/data are mounted so they stay in disk2/disk3.nix
step "Generating $HW_DIR/hardware-configuration.nix"
nixos-generate-config --root "$MNT" --show-hardware-config \
  | sed "s|\"subvol=\(@[a-z]*\)\"|\"subvol=\1\" \"$BTRFS_OPTS\"|" \
  > "$REPO/$HW_DIR/hardware-configuration.nix"

if [[ -n $GAMES_PART ]]; then
  # shellcheck disable=SC2016 # literal Nix interpolation
  set_fs_uuid "$REPO/$HW_DIR/disk3.nix" '/home/${username}/games' "$(uuid "$GAMES_PART")"
  mkdir -p "$USER_HOME/games"
  mount -o "subvol=@games,$BTRFS_OPTS,noatime" "$GAMES_PART" "$USER_HOME/games"
fi
if [[ -n $DATA_PART ]]; then
  set_fs_uuid "$REPO/$HW_DIR/disk2.nix" /mnt/data "$(uuid "$DATA_PART")"
  mkdir -p "$MNT/mnt/data"
  mount -o "subvol=@data,$BTRFS_OPTS,noatime" "$DATA_PART" "$MNT/mnt/data"
fi

# Username different from the one in flake.nix -> add users/<name> and point the flake at it
if [[ $USERNAME != "$DEFAULT_USER" ]]; then
  step "Configuring flake for user $USERNAME"
  mkdir -p "$REPO/users/$USERNAME"
  printf '{\n  username = "%s";\n}\n' "$USERNAME" > "$REPO/users/$USERNAME/default.nix"
  sed -i "s|import ./users/$DEFAULT_USER;|import ./users/$USERNAME;|" "$REPO/flake.nix"
fi

# Flakes only see files tracked by git
git -C "$REPO" add -A

# ---------- sops key ----------
if [[ -n $AGE_KEY ]]; then
  step "Installing sops age key"
  install -D -m 400 "$AGE_KEY" "$MNT/var/lib/sops-nix/key.txt"
fi

# ---------- Install ----------
step "Installing NixOS ($HOST)"
nixos-install --flake "$REPO#$HOST" --no-root-passwd

mkdir -p "$USER_HOME/{Documents}"
nixos-enter --root "$MNT" -c "chown -R $USERNAME:users /home/$USERNAME && chmod 700 /home/$USERNAME"
if [[ -n $AGE_KEY ]]; then
  nixos-enter --root "$MNT" -c "chown $USERNAME:users /var/lib/sops-nix/key.txt"
fi

step "Set root password"
nixos-enter --root "$MNT" -c "passwd root"
step "Set password for $USERNAME"
nixos-enter --root "$MNT" -c "passwd $USERNAME"

echo
echo ">> Done. Changes made to the flake (commit them after first boot):"
git -C "$REPO" status --short
echo
echo "Reboot when ready: umount -R $MNT && reboot"
