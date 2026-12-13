#!/usr/bin/env bash
# Full NixOS install from the live ISO using this flake.
#
#   git clone https://github.com/matswuuu/nixos-dotfiles && cd nixos-dotfiles
#   sudo ./install.sh
#
# Steps:
#   1. wipe + partition + format disks (btrfs subvolumes, same layout as hosts/main)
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

# Create a single GPT partition spanning the whole disk.
single_partition() {
  local disk=$1 name=$2
  wipefs -a "$disk"
  parted -s "$disk" -- mklabel gpt mkpart "$name" btrfs 1MiB 100%
  udevadm settle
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

for cmd in git parted mkfs.btrfs mkfs.fat nixos-install nixos-generate-config; do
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
lsblk -d -o NAME,SIZE,MODEL,TYPE | grep -E 'disk|NAME'
echo
read -rp "Main disk (e.g. /dev/nvme0n1): " MAIN_DISK
[[ -b $MAIN_DISK ]] || die "$MAIN_DISK is not a block device"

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

read -rp "Path to sops age key (keys.txt, empty to skip): " AGE_KEY
[[ -z $AGE_KEY || -f $AGE_KEY ]] || die "$AGE_KEY does not exist"

confirm_wipe "$MAIN_DISK"
[[ -n $GAMES_DISK ]] && confirm_wipe "$GAMES_DISK"
[[ -n $DATA_DISK ]] && confirm_wipe "$DATA_DISK"

umount -R "$MNT" 2>/dev/null || true

# ---------- Partition + format ----------
step "Partitioning $MAIN_DISK"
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
make_btrfs "$ROOT_PART" nixos @ @home @nix @log

GAMES_PART="" DATA_PART=""
if [[ -n $GAMES_DISK ]]; then
  step "Preparing games disk $GAMES_DISK"
  single_partition "$GAMES_DISK" games
  GAMES_PART=$(part "$GAMES_DISK" 1)
  make_btrfs "$GAMES_PART" games @games
fi
if [[ -n $DATA_DISK ]]; then
  step "Preparing data disk $DATA_DISK"
  single_partition "$DATA_DISK" data
  DATA_PART=$(part "$DATA_DISK" 1)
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
  install -D -m 600 "$AGE_KEY" "$USER_HOME/.config/sops/age/keys.txt"
fi

# ---------- Install ----------
step "Installing NixOS ($HOST)"
nixos-install --flake "$REPO#$HOST" --no-root-passwd

nixos-enter --root "$MNT" -c "chown -R $USERNAME:users /home/$USERNAME && chmod 700 /home/$USERNAME"

step "Set root password"
nixos-enter --root "$MNT" -c "passwd root"
step "Set password for $USERNAME"
nixos-enter --root "$MNT" -c "passwd $USERNAME"

echo
echo ">> Done. Changes made to the flake (commit them after first boot):"
git -C "$REPO" status --short
echo
echo "Reboot when ready: umount -R $MNT && reboot"
