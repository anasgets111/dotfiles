#!/usr/bin/env bash
# Installs Arch with my desktop (Wolverine, Mentalist, any new system) or the Paper desktop for someone else.
# Every question comes first; after the disk is confirmed it runs on its own.
# From the Arch ISO:
# curl -fsSL -o arch-install.sh https://raw.githubusercontent.com/anasgets111/dotfiles/main/bin/.local/bin/arch-install.sh && bash arch-install.sh
# curl -fsSL -o arch-install.sh https://codeberg.org/anasgets111/dotfiles/raw/branch/main/bin/.local/bin/arch-install.sh && bash arch-install.sh
# -E: without it the trap stays silent for failures inside functions.
set -Eeuo pipefail
trap 'printf "%b\n" "${RED:-}[ERROR]${COLOR_RESET:-} Command failed at line ${LINENO}: ${BASH_COMMAND:-unknown}"; exit 1' ERR
# pacman stops half-way on Ctrl+C but still reports success, which would mark the step as done.
trap 'exit 130' INT

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
COLOR_RESET='\033[0m'

log_info() { printf '%b%s\n' "${BLUE}[INFO]${COLOR_RESET} " "$1"; }
log_success() { printf '%b%s\n' "${GREEN}[SUCCESS]${COLOR_RESET} " "$1"; }
WARNINGS=()
log_warning() {
    WARNINGS+=("$1")
    printf '%b%s\n' "${YELLOW}[WARNING]${COLOR_RESET} " "$1"
}
log_error() { printf '%b%s\n' "${RED}[ERROR]${COLOR_RESET} " "$1"; }
# Numbered by the step that runs; anything outside the lists goes without.
log_step() {
    local steps=("${LIVE_STEPS[@]}" "${TARGET_STEPS[@]}") i count=""
    for i in "${!steps[@]}"; do
        [[ "${steps[i]}" == "${NEXT_CHECKPOINT:-}" ]] && count="$((i + 1)) of ${#steps[@]}: "
    done
    printf '\n%b%s%b\n' "${GREEN}=== " "$count$1" " ===${COLOR_RESET}"
}
die() {
    log_error "$1"
    exit 1
}
# For a dropped connection. Real commands only: set -e is off inside a function called this way.
retry() {
    for _ in 1 2 3; do
        "$@" && return
        log_warning "${1##*/} stopped; trying again in 30 seconds."
        sleep 30
    done
    "$@"
}

TIMEZONE="Africa/Cairo"
LOCALE="en_US.UTF-8"
VCONSOLE_KEYMAP="us"
USERNAME=""
MY_USERNAME="anas"
DOTS_DIR="/mnt/Work/1Progs/Dots"
DOTS_RAW="https://raw.githubusercontent.com/anasgets111/dotfiles/main"
PAPER_REMOTE="https://github.com/anasgets111/mantle-paper"
DOTS_REMOTES=(https://github.com/anasgets111/dotfiles https://codeberg.org/anasgets111/dotfiles)
TARGET_ROOT="/mnt"
BTRFS_OPTS="noatime,compress=zstd:1"
OMARCHY_SIGNING_KEY="40DFB630FF42BCFFB047046CF0134EE680CAC571"
ARDIA_SIGNING_KEY="A7B4D2851BB44561DD10C03B484742F0A39B0332"
TEMP_SUDOERS=/etc/sudoers.d/99-installer-temp
SCRIPT_PATH=$(realpath "${BASH_SOURCE[0]}")
MY_MACHINES=(Wolverine Mentalist)
# Known machines by /sys/class/dmi/id/product_name, when the disk also has my partitions (others own the same
# models); anything else defaults to a new system with Paper.
declare -A KNOWN_PRODUCTS=(["MS-7C94"]=Wolverine ["Vivobook_ASUSLaptop X1605VA_X1605VA"]=Mentalist)

DESKTOP=dots # or paper
HOSTNAME=""
COMPOSITOR=""
USER_FULLNAME=""
USER_HASH=""
ROOT_HASH=""
KEYBOARD=""
APP_GROUPS=""
NEXT_CHECKPOINT=""
BOOT_PARTITION=""
ROOT_PARTITION=""
KEEP_HOME=0
# The only state file lives on the target root, so it exists once there is something to resume.
INSTALL_STATE_FILE="$TARGET_ROOT/root/install.state"
INSTALL_COMPLETE_MARKER="complete"
# Resume state is layout-specific; reject state written by a previous layout.
INSTALL_LAYOUT="btrfs-v3"
STATE_VARS=(NEXT_CHECKPOINT DESKTOP HOSTNAME COMPOSITOR USERNAME USER_FULLNAME USER_HASH ROOT_HASH
    TIMEZONE KEYBOARD APP_GROUPS BOOT_PARTITION ROOT_PARTITION KEEP_HOME)

# The groups Paper's setup.sh knows; the first word is the name it takes.
PAPER_GROUPS=(
    "everyday   Chrome, photos, PDF, video, calculator"
    "office     Word, Excel and PowerPoint replacements"
    "chat       Telegram, Zoom, Thunderbird"
    "help       RustDesk, for screen sharing they accept"
    "printing   Printers and scanners"
    "developer  Zed, Podman, Rust, Node and Python tools"
    "gaming     Steam, Heroic"
)

# Official repos (pacstrap), for both desktops
BASE_PACKAGES=(
    base base-devel linux-firmware linux-firmware-marvell btrfs-progs networkmanager efibootmgr
    bluez bluez-utils plymouth wireless-regdb zram-generator dosfstools
    pipewire-alsa pipewire-jack pipewire-pulse playerctl rtkit wireplumber sound-theme-freedesktop
    gnome-keyring pacman-contrib fish git xdg-desktop-portal-gnome
)
DOTS_PACKAGES=(
    # Hardware / audio
    dnsmasq mandoc man-pages gnome-firmware i2c-tools lshw espeak-ng speech-dispatcher
    # System
    kvantum mkcert mold nautilus pkgstats slurp wl-clipboard wl-clip-persist wtype
    greetd xdg-terminal-exec xdg-user-dirs showmethekey cloudflared sshfs tailscale unixodbc
    # Shell
    bash-completion bat btop dysk expac eza fastfetch fd fnm fzf kitty starship tealdeer zoxide xsel
    # CLI
    7zip curl ffmpegthumbnailer git-filter-repo git-lfs github-cli inotify-tools jq
    less neovim prettier python-black rate-mirrors ripgrep rsync sassc shfmt stow stylua tokei tree-sitter-cli unzip unrar wget zip
    # Dev
    clang just lychee mdbook pnpm podman podman-compose podman-docker rustup sccache uv yaak
    # Apps
    gnome-calculator gnome-disk-utility gnome-text-editor gpu-screen-recorder
    mission-center nautilus-image-converter papers qbittorrent simple-scan
    rustdesk telegram-desktop thunderbird
    cava mpv-mpris satty zed
    # Theme / fonts
    adw-gtk-theme breeze tela-circle-icon-theme-dracula
    adobe-source-code-pro-fonts gnu-free-fonts inter-font noto-fonts-emoji noto-fonts-extra opendesktop-fonts
    otf-font-awesome terminus-font ttf-bitstream-vera ttf-cascadia-code-nerd ttf-fira-code ttf-firacode-nerd ttf-liberation
    ttf-material-symbols-variable ttf-roboto ttf-roboto-mono-nerd ttf-scheherazade-new ttf-jetbrains-mono-nerd
)
NVIDIA_PACKAGES=(nvidia-settings libva-nvidia-driver lib32-nvidia-utils)
INTEL_GPU_PACKAGES=(intel-media-driver vulkan-intel)
AMD_GPU_PACKAGES=(vulkan-radeon)
LAPTOP_PACKAGES=(brightnessctl sof-firmware)
HYPRLAND_PACKAGES=(hyprland hyprpicker hyprshot uwsm xdg-desktop-portal-hyprland)
WOLVERINE_PACKAGES=(gamemode lib32-gamemode mangohud steam solaar openrgb cliphist hyprsunset)
MENTALIST_PACKAGES=(acpi_call grim pipewire-libcamera pipewire-v4l2)

# AUR only
AUR_PACKAGES=(mantle-bin)

# Chaotic-AUR / Omarchy / Ardia (post-chroot)
DOTS_EXTRA_PACKAGES=(
    omarchy-keyring shellcheck-bin bibata-cursor-theme fish-autopair qt6ct-kde
    nautilus-code-git
    vesktop
    piper-tts-git piper-voices-en-us-lessac hex-bin t3code-bin
    zen-browser-bin subliminal-git
    ttf-material-icons-git ttf-ms-fonts
)
WOLVERINE_EXTRA_PACKAGES=(heroic-games-launcher-bin ardia-bin cadcraft gridcraft wordcraft)
MENTALIST_EXTRA_PACKAGES=(asusctl photocraft deckcraft aws-cli-v2)
AUXILIARY_PARTITION_LABELS=(Work Media Games)

LIVE_STEPS=(
    choose_system
    prepare_disk
    mount_filesystems
    install_base_system
    generate_fstab
    install_boot_manager
    run_target_configuration
)
TARGET_STEPS=(
    configure_system_basics
    write_boot_config
    configure_package_repositories
    configure_initramfs
    enable_system_services
    create_user_account
    bootstrap_user_environment
)

contains() {
    local n=$1
    shift
    [[ -n "$n" && " $* " == *" $n "* ]]
}

is_protected_partition() {
    local label
    label=$(blkid -s LABEL -o value "$1" 2>/dev/null || true)
    # The install stick (ARCH_<date>, ARCHISO_EFI) is unmounted when the ISO runs from RAM.
    [[ "$label" == ARCH* ]] && return 0
    contains "$label" "${AUXILIARY_PARTITION_LABELS[@]}" Ventoy VTOYEFI
}

# A disk is off limits when anything on it is mounted (the ISO, swap) or carries a protected label.
disk_in_use() {
    local part
    [[ -n $(lsblk -nro MOUNTPOINT "$1") ]] && return 0
    for part in $(lsblk -lnpo NAME "$1"); do
        is_protected_partition "$part" && return 0
    done
    return 1
}

has_windows() { [[ "$(lsblk -nro FSTYPE "$1")" =~ ntfs|BitLocker ]]; }

unmount_target() {
    mountpoint -q "$TARGET_ROOT" || return 0
    cd /
    umount -R "$TARGET_ROOT"
}

mount_root() { mountpoint -q "$TARGET_ROOT" || mount -t btrfs -o "$BTRFS_OPTS,subvol=@" "$1" "$TARGET_ROOT"; }

mount_target() {
    mount_root "$ROOT_PARTITION"
    mountpoint -q "$TARGET_ROOT/boot" || mount --mkdir -o noatime,umask=0077 "$BOOT_PARTITION" "$TARGET_ROOT/boot"
    mountpoint -q "$TARGET_ROOT/home" || mount --mkdir -t btrfs -o "$BTRFS_OPTS,subvol=@home" "$ROOT_PARTITION" "$TARGET_ROOT/home"
}

apply_pacman_defaults() {
    sed -i \
        -e 's/^#ParallelDownloads/ParallelDownloads/' \
        -e 's/^#Color/Color/' \
        -e '/\[multilib\]/,/Include/s/^#//' \
        "$1"
    grep -q "^ILoveCandy" "$1" || sed -i '/^Color/a ILoveCandy' "$1"
}

ensure_pacman_repo() {
    local pacman_config="$1" repo_name="$2"
    shift 2
    grep -q "^\[${repo_name}\]" "$pacman_config" && return 0
    printf '\n[%s]\n' "$repo_name" >>"$pacman_config"
    printf '%s\n' "$@" >>"$pacman_config"
}

run_as_user() { sudo -u "$USERNAME" -H -- bash -s -- "$@"; }

detect_hardware() {
    local dev
    CPU_VENDOR=$(awk -F: '/vendor_id/{print tolower($2); exit}' /proc/cpuinfo | xargs)
    GPU_VENDORS="" NVIDIA_ID=0 BROADCOM_WL=0
    for dev in /sys/bus/pci/devices/*; do
        # BCM43142, BCM4360 and BCM4352: only Broadcom's own driver runs them.
        [[ "$(<"$dev/vendor"):$(<"$dev/device")" =~ ^0x14e4:0x(4365|43a0|43b1)$ ]] && BROADCOM_WL=1
        [[ "$(<"$dev/class")" == 0x03* ]] || continue
        GPU_VENDORS+=" $(<"$dev/vendor")"
        [[ "$(<"$dev/vendor")" == 0x10de ]] && NVIDIA_ID=$(($(<"$dev/device")))
    done
    IS_LAPTOP=0
    compgen -G '/sys/class/power_supply/BAT*' >/dev/null && IS_LAPTOP=1
    return 0
}

# Builds the package, service and stow lists from the desktop, hardware, compositor and hostname.
resolve_profile() {
    detect_hardware
    PACKAGES=("${BASE_PACKAGES[@]}") EXTRA_PACKAGES=() INITRAMFS_MODULES=() STOW_PACKAGES=()
    SERVICES=(NetworkManager systemd-timesyncd fstrim.timer bluetooth fwupd-refresh.timer paccache.timer systemd-boot-update)
    if [[ "$DESKTOP" == paper ]]; then
        # Paper's setup.sh installs the desktop and the apps.
        KERNEL=linux-lts USER_GROUPS=wheel
        PACKAGES+=(fwupd)
    else
        KERNEL=linux USER_GROUPS=wheel,input
        PACKAGES+=("${DOTS_PACKAGES[@]}") EXTRA_PACKAGES+=("${DOTS_EXTRA_PACKAGES[@]}") SERVICES+=(tailscaled)
    fi
    PACKAGES+=("$KERNEL")
    case "$CPU_VENDOR" in
    *authenticamd*) PACKAGES+=(amd-ucode) ;;
    *genuineintel*) PACKAGES+=(intel-ucode) ;;
    esac
    # nvidia-open needs Turing (0x1e02) or newer, the 580 branch Maxwell (0x1340) or newer; older cards stay on nouveau.
    # ponytail: hybrid Intel+NVIDIA laptops get both drivers but no PRIME offload setup.
    if ((NVIDIA_ID >= 0x1340)); then
        if ((NVIDIA_ID >= 0x1e00)); then
            PACKAGES+=("nvidia-open${KERNEL#linux}" "${NVIDIA_PACKAGES[@]}")
        else
            EXTRA_PACKAGES+=("$KERNEL-headers" nvidia-580xx-dkms nvidia-580xx-utils lib32-nvidia-580xx-utils libva-nvidia-driver)
        fi
        SERVICES+=(nvidia-persistenced)
        INITRAMFS_MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)
    fi
    # Zed and Steam need a Vulkan driver; left to choose, pacman takes nvidia-utils, which blocks nouveau and the 580 driver.
    ((NVIDIA_ID >= 0x1e00)) || [[ "$GPU_VENDORS" =~ 0x8086|0x1002 ]] || PACKAGES+=(vulkan-nouveau)
    [[ "$GPU_VENDORS" == *0x8086* ]] && PACKAGES+=("${INTEL_GPU_PACKAGES[@]}")
    [[ "$GPU_VENDORS" == *0x1002* ]] && PACKAGES+=("${AMD_GPU_PACKAGES[@]}")
    ((IS_LAPTOP)) && PACKAGES+=("${LAPTOP_PACKAGES[@]}")
    # Mentalist has asusctl for this.
    ((IS_LAPTOP)) && [[ "$DESKTOP" == dots && "$HOSTNAME" != Mentalist ]] &&
        PACKAGES+=(power-profiles-daemon) SERVICES+=(power-profiles-daemon)
    ((BROADCOM_WL)) && EXTRA_PACKAGES+=("$KERNEL-headers" broadcom-wl-dkms)
    if [[ "$COMPOSITOR" == hyprland ]]; then
        PACKAGES+=("${HYPRLAND_PACKAGES[@]}") STOW_PACKAGES=(hypr)
    else
        PACKAGES+=(niri) STOW_PACKAGES=(niri)
    fi
    case "$HOSTNAME" in
    Wolverine)
        PACKAGES+=("${WOLVERINE_PACKAGES[@]}") EXTRA_PACKAGES+=("${WOLVERINE_EXTRA_PACKAGES[@]}")
        USER_GROUPS+=,gamemode
        ;;
    Mentalist)
        PACKAGES+=("${MENTALIST_PACKAGES[@]}") EXTRA_PACKAGES+=("${MENTALIST_EXTRA_PACKAGES[@]}")
        AUR_PACKAGES+=(aws-session-manager-plugin) SERVICES+=(sshd)
        ;;
    esac
}

has_my_partitions() {
    local label
    for label in BOOT Archlinux Work; do blkid -L "$label" >/dev/null || return 1; done
}

valid_hostname() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,62}$ ]]; }
valid_username() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,30}$ ]] && ! getent passwd "$1" >/dev/null; }
valid_name() { [[ -n "$1" && "$1" != *[:,]* ]]; }
valid_timezone() { [[ -n "$1" && -f "/usr/share/zoneinfo/$1" ]]; }

save_install_state() {
    [[ -d "${INSTALL_STATE_FILE%/*}" ]] || return 0
    (
        umask 077
        {
            printf '%s\n' "$INSTALL_LAYOUT"
            for name in "${STATE_VARS[@]}"; do printf '%s=%s\n' "$name" "${!name}"; done
        } >"$INSTALL_STATE_FILE.tmp"
        mv -f -- "$INSTALL_STATE_FILE.tmp" "$INSTALL_STATE_FILE"
    )
}

load_install_state() {
    [[ -f "$INSTALL_STATE_FILE" && ! -L "$INSTALL_STATE_FILE" && -O "$INSTALL_STATE_FILE" ]] || return 1
    local line
    {
        read -r line && [[ "$line" == "$INSTALL_LAYOUT" ]] || return 1
        while IFS= read -r line; do
            contains "${line%%=*}" "${STATE_VARS[@]}" || return 1
            printf -v "${line%%=*}" '%s' "${line#*=}"
        done
    } <"$INSTALL_STATE_FILE"
    valid_hostname "$HOSTNAME" || return 1
    resolve_profile
}

run_resumable_steps() {
    local resume=$NEXT_CHECKPOINT step
    [[ "$resume" == "$INSTALL_COMPLETE_MARKER" ]] && return 0
    [[ -z "$resume" ]] || contains "$resume" "$@" || die "Unknown resume checkpoint: $resume"
    for step in "$@"; do
        [[ -z "$resume" || "$step" == "$resume" ]] || continue
        resume=""
        NEXT_CHECKPOINT=$step
        save_install_state
        "$step"
    done
    NEXT_CHECKPOINT="$INSTALL_COMPLETE_MARKER"
    save_install_state
}

# Mounts an existing Archlinux root and loads its state; leaves nothing mounted when there is none.
find_previous_install() {
    local root_partition
    root_partition=$(blkid -L Archlinux 2>/dev/null) || return 1
    mount_root "$root_partition" 2>/dev/null || return 1
    load_install_state && [[ "$ROOT_PARTITION" == "$root_partition" ]] && return 0
    NEXT_CHECKPOINT=""
    unmount_target
    return 1
}

import_iwd_wifi_into_nm() {
    local dest_dir="$1" iwd_dir="${2:-/var/lib/iwd}" psk_file name ssid passphrase hidden
    for psk_file in "$iwd_dir"/*.psk; do
        [[ -e "$psk_file" ]] || continue
        name=$(basename "$psk_file" .psk) ssid=$name hidden=false
        # iwd writes a name with anything but letters, digits, space, - and _ as =<hex>.
        if [[ "$name" == =* ]]; then
            ssid=${name#=}
            printf -v ssid '%b' "${ssid//??/\\x&}"
        fi
        ssid=${ssid//\\/\\\\}
        ssid=${ssid/# /\\s}
        ! grep -qx 'Hidden=true' "$psk_file" || hidden=true
        passphrase=$(awk -F= '/^(Passphrase|PreSharedKey)=/{print substr($0, index($0, "=") + 1); exit}' "$psk_file")
        [[ -n "$passphrase" ]] || continue
        printf '%s\n' "[connection]" "id=$ssid" "type=wifi" "" "[wifi]" "ssid=$ssid" "hidden=$hidden" "" \
            "[wifi-security]" "key-mgmt=wpa-psk" "psk=$passphrase" |
            install -Dm600 /dev/stdin "$dest_dir/$name.nmconnection"
    done
}

select_from_menu() {
    local prompt=$1 default_index=$2 i reply
    shift 2
    local options=("$@")
    printf '%s\n' "$prompt" >/dev/tty
    for i in "${!options[@]}"; do
        printf '  %d) %s\n' $((i + 1)) "${options[i]}" >/dev/tty
    done
    while true; do
        read -rp "Choice [$((default_index + 1))]: " reply </dev/tty
        reply=${reply:-$((default_index + 1))}
        [[ "$reply" =~ ^[1-9][0-9]*$ ]] && ((reply >= 1 && reply <= ${#options[@]})) && break
    done
    printf '%s\n' $((reply - 1))
}

ask() {
    local prompt=$1 default=$2 valid=$3 reply
    while true; do
        read -rp "$prompt${default:+ [$default]}: " reply </dev/tty
        reply=${reply:-$default}
        "$valid" "$reply" && break
        log_warning "Can't use '$reply'." >/dev/tty
    done
    printf '%s\n' "$reply"
}

# Puts the hash of a password typed twice in the variable named $1; Enter takes $3 when given.
ask_password() {
    local first second
    while true; do
        IFS= read -rsp "$2: " first </dev/tty
        printf '\n'
        if [[ -z "$first" && -n "${3:-}" ]]; then
            printf -v "$1" '%s' "$3"
            return
        fi
        IFS= read -rsp "Again: " second </dev/tty
        printf '\n'
        [[ -n "$first" && "$first" == "$second" ]] && break
        log_warning "Empty, or not the same twice."
    done
    printf -v "$1" '%s' "$(openssl passwd -6 -stdin <<<"$first")"
}

select_app_groups() {
    local i reply number names=()
    printf '%s\n' "App groups" >/dev/tty
    for i in "${!PAPER_GROUPS[@]}"; do
        printf '  %d) %s\n' $((i + 1)) "${PAPER_GROUPS[i]}" >/dev/tty
    done
    while true; do
        read -rp "Numbers separated by spaces, 0 for none [1 2 3 4]: " reply </dev/tty
        reply=${reply:-1 2 3 4}
        [[ "$reply" =~ ^[0-${#PAPER_GROUPS[@]}]([\ ,]+[0-${#PAPER_GROUPS[@]}])*$ ]] && break
    done
    for number in ${reply//,/ }; do
        ((number)) && names+=("${PAPER_GROUPS[number - 1]%% *}")
    done
    printf '%s\n' "${names[*]}"
}

# Nothing is erased yet: a wrong answer only costs asking again.
choose_system() {
    local reply languages
    while true; do
        ask_system
        languages=English
        [[ "$KEYBOARD" != *,* ]] || languages+=" and Arabic"
        printf '\n'
        printf '%-10s %s\n' "System" "$HOSTNAME, $DESKTOP desktop, $COMPOSITOR" "Person" "$USER_FULLNAME ($USERNAME)" "Timezone" "$TIMEZONE"
        [[ "$DESKTOP" != paper ]] || printf '%-10s %s\n' "Keyboard" "$languages" "Apps" "${APP_GROUPS:-none}"
        read -rp "Enter to go on, r to answer again: " reply </dev/tty
        [[ "$reply" =~ ^[RrNn] ]] || break
    done
    resolve_profile
    log_success "$HOSTNAME | $DESKTOP | $COMPOSITOR | CPU:$CPU_VENDOR | GPU:${GPU_VENDORS:- none} | laptop:$IS_LAPTOP"
}

ask_system() {
    log_step "System"
    local product last_hostname=$HOSTNAME systems=("${MY_MACHINES[@]}" "New system, my desktop" "New system, Paper desktop") default=3 i
    local compositors=(niri hyprland) keyboards=("us,eg" "us")
    product=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
    for i in "${!MY_MACHINES[@]}"; do
        [[ "${KNOWN_PRODUCTS[${product:-none}]:-}" == "${MY_MACHINES[i]}" ]] && has_my_partitions && default=$i
    done
    i=$(select_from_menu "Select system (product: ${product:-unknown})" "$default" "${systems[@]}")
    HOSTNAME=${systems[i]} DESKTOP=dots
    ((i == 3)) && DESKTOP=paper
    contains "$HOSTNAME" "${MY_MACHINES[@]}" || HOSTNAME=$(ask "Hostname (letters, digits, hyphens)" "$last_hostname" valid_hostname)
    if [[ "$DESKTOP" == paper ]]; then
        COMPOSITOR=niri
        KEYBOARD=${keyboards[$(select_from_menu "Keyboard" 0 "English and Arabic" "English")]}
        TIMEZONE=$(ask "Timezone (like Africa/Cairo)" "$TIMEZONE" valid_timezone)
        APP_GROUPS=$(select_app_groups)
    else
        default=0
        [[ "$HOSTNAME" == Wolverine ]] && default=1
        COMPOSITOR=${compositors[$(select_from_menu "Select compositor" "$default" "${compositors[@]}")]}
    fi
    USER_FULLNAME=$(ask "Full name (no commas or colons)" "$USER_FULLNAME" valid_name)
    [[ "$DESKTOP" == paper ]] || USERNAME=${USERNAME:-$MY_USERNAME}
    USERNAME=$(ask "Username (lowercase)" "$USERNAME" valid_username)
    ask_password USER_HASH "Password for $USERNAME"
    ask_password ROOT_HASH "Root password (Enter: the same one)" "$USER_HASH"
}

# Not ping: some networks block it.
online() { { curl -fsI -m 5 https://archlinux.org || curl -fsI -m 5 https://geo.mirror.pkgbuild.com; } >/dev/null 2>&1; }

ensure_network_connection() {
    log_step "Checking connectivity"
    online && return 0
    local interfaces wifi_interface attempt ssid wifi_passphrase
    log_warning "No internet connection detected"
    interfaces=(/sys/class/net/wl*)
    wifi_interface=${interfaces[0]##*/}
    [[ -e "${interfaces[0]}" ]] || die "No internet connection, and no Wi-Fi to join. Check the cable and run this again."
    while true; do
        iwctl station "$wifi_interface" scan || true
        sleep 3
        iwctl station "$wifi_interface" get-networks || true
        read -rp "Wi-Fi network: " ssid </dev/tty
        read -rsp "Passphrase for $ssid: " wifi_passphrase </dev/tty
        printf '\n'
        if iwctl --passphrase "$wifi_passphrase" station "$wifi_interface" connect "$ssid" ||
            iwctl --passphrase "$wifi_passphrase" station "$wifi_interface" connect-hidden "$ssid"; then
            for ((attempt = 0; attempt < 20; attempt++)); do
                online && break 2
                sleep 1
            done
        fi
        log_warning "Could not get online through $ssid. Try again, or press Ctrl+C to stop."
    done
    log_success "Connected to $ssid"
}

# Fresh system: GPT with BOOT (1 GiB) and Archlinux. My desktop also gets Work, after a root of the chosen size, unless another disk has it.
wipe_disk() {
    local -a disks=() options=() parts=()
    local disk size model tran disk_gib root_gib reply layout=(-n1:0:+1G -t1:ef00)
    while read -r disk size model; do
        [[ "$disk" == /dev/zram* ]] || disk_in_use "$disk" && continue
        has_windows "$disk" && model+="  (Windows is on this disk)"
        disks+=("$disk") options+=("$disk  $size  $model")
    done < <(for tran in 'TRAN!="usb" && TRAN!="mmc"' 'TRAN=="mmc"' 'TRAN=="usb"'; do
        lsblk -dnpo NAME,SIZE,TRAN,MODEL -Q "TYPE==\"disk\" && $tran"
    done)
    ((${#disks[@]})) || die "No disk to offer. Disks in use, or with a partition called ${AUXILIARY_PARTITION_LABELS[*]}, Ventoy, VTOYEFI or ARCH*, are left out. If lsblk does not show the disk at all, change RAID/RST to AHCI in the BIOS."
    disk=${disks[$(select_from_menu "Select disk to WIPE" 0 "${options[@]}")]}
    if [[ "$DESKTOP" == paper ]] || blkid -L Work >/dev/null; then
        layout+=(-n2:0:0 -t2:8300)
    else
        disk_gib=$(($(blockdev --getsize64 "$disk") >> 30))
        root_gib=$((disk_gib / 2 < 150 ? disk_gib / 2 : 150))
        while true; do
            read -rp "Root size in GiB; $disk is $disk_gib GiB, Work gets the rest [$root_gib]: " reply </dev/tty
            reply=${reply:-$root_gib}
            [[ "$reply" =~ ^[1-9][0-9]*$ ]] && ((reply >= 20 && reply <= disk_gib - 11)) && break
            log_warning "Pick 20 to $((disk_gib - 11)) GiB."
        done
        layout+=("-n2:0:+${reply}G" -t2:8300 -n3:0:0 -t3:8300)
    fi
    lsblk -o NAME,SIZE,FSTYPE,LABEL,TRAN "$disk"
    log_warning "This ERASES every partition on $disk!"
    has_windows "$disk" && log_warning "Windows and all the files in it will be gone for good."
    read -rp "Type ${disk##*/} to confirm: " reply </dev/tty
    [[ "$reply" == "${disk##*/}" ]] || die "Aborted by user"
    sgdisk --zap-all "$disk"
    sgdisk "${layout[@]}" "$disk"
    udevadm settle
    mapfile -t parts < <(lsblk -lnpo NAME -Q 'TYPE=="part"' "$disk")
    ((${#parts[@]} == ${#layout[@]} / 2)) || die "Expected $((${#layout[@]} / 2)) partitions on $disk, found ${#parts[@]}."
    BOOT_PARTITION=${parts[0]} ROOT_PARTITION=${parts[1]}
    ((${#parts[@]} < 3)) || mkfs.ext4 -F -L Work "${parts[2]}"
}

select_partitions() {
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT
    printf '\n'
    local -a partitions=()
    local raw_entry
    while IFS= read -r raw_entry; do
        is_protected_partition "${raw_entry%% *}" && continue
        partitions+=("$raw_entry")
    done < <(lsblk -lnpo NAME,SIZE,FSTYPE,LABEL -Q 'TYPE=="part"')
    ((${#partitions[@]})) || die "No eligible (unprotected) partitions found!"

    local current_boot current_root options=() boot_default=0 root_default=0 i
    current_boot=$(blkid -L BOOT 2>/dev/null || true)
    current_root=$(blkid -L Archlinux 2>/dev/null || true)
    for i in "${!partitions[@]}"; do
        local device="${partitions[i]%% *}" marker=""
        [[ "$device" == "$current_boot" ]] && marker=" [current BOOT]" boot_default=$i
        [[ "$device" == "$current_root" ]] && marker=" [current Archlinux]" root_default=$i
        options+=("${partitions[i]}$marker")
    done

    BOOT_PARTITION="${partitions[$(select_from_menu "Select BOOT partition" "$boot_default" "${options[@]}")]%% *}"
    while true; do
        ROOT_PARTITION="${partitions[$(select_from_menu "Select ROOT partition" "$root_default" "${options[@]}")]%% *}"
        [[ "$BOOT_PARTITION" != "$ROOT_PARTITION" ]] && break
        log_warning "BOOT and ROOT cannot be the same partition. Please choose again."
    done
    (($(blockdev --getsize64 "$BOOT_PARTITION") >= 1 << 30)) ||
        die "$BOOT_PARTITION is under 1 GiB, too small for the boot files. Pick a bigger one or wipe the whole disk."
    [[ "$(lsblk -ndo PARTTYPE "$BOOT_PARTITION")" == c12a7328-f81f-11d2-ba4b-00a0c93ec93b ]] ||
        die "$BOOT_PARTITION is not an EFI System partition, so the computer could not start from it. Pick another one or wipe the whole disk."
    local response homes="" kept="" keep_default=1 choice boot_disk root_disk
    if mount -t btrfs -o subvolid=5 "$ROOT_PARTITION" "$TARGET_ROOT" 2>/dev/null; then
        homes=$(find "$TARGET_ROOT/@home" -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null || true)
        umount "$TARGET_ROOT"
    fi
    if [[ -n "$homes" ]]; then
        [[ "$DESKTOP" == paper ]] && keep_default=0
        choice=$(select_from_menu "Files from the previous install: ${homes% }" "$keep_default" "Keep everyone's files (only $USERNAME gets a login)" "Erase them")
        if ((choice == 0)); then
            KEEP_HOME=1 kept=", except the files in /home"
            if contains "$USERNAME" "$homes"; then
                log_warning "Use the same password as before for $USERNAME, or their saved passwords stay locked until they type the old one."
            else
                log_warning "None of these folders is called $USERNAME, so $USERNAME starts with no files: ${homes% }. To use one of those names, answer N and start again."
            fi
        fi
    else
        log_warning "Found no files that can be kept on $ROOT_PARTITION, or it cannot be read. Everything on it will be erased."
    fi
    boot_disk=/dev/$(lsblk -ndo PKNAME "$BOOT_PARTITION") root_disk=/dev/$(lsblk -ndo PKNAME "$ROOT_PARTITION")
    [[ "$boot_disk" == "$root_disk" ]] || log_warning "BOOT and ROOT are on different disks: $boot_disk and $root_disk."
    { has_windows "$boot_disk" || has_windows "$root_disk"; } && log_warning "Windows is on the same disk and may not start afterwards."
    log_warning "This will ERASE $BOOT_PARTITION and $ROOT_PARTITION$kept!"
    read -rp "Are you sure you want to continue? [y/N]: " response </dev/tty
    [[ "$response" =~ ^[Yy]$ ]] || die "Aborted by user"
}

prepare_disk() {
    log_step "Disk"
    local default=0 choice
    KEEP_HOME=0
    if contains "$HOSTNAME" "${MY_MACHINES[@]}" || blkid -L Archlinux >/dev/null; then default=1; fi
    unmount_target
    choice=$(select_from_menu "Disk setup" "$default" "Wipe a whole disk" "Reuse existing partitions")
    if ((choice == 0)); then
        wipe_disk
    else
        select_partitions
    fi
    log_info "Preparing $BOOT_PARTITION as FAT32, $ROOT_PARTITION as Btrfs with @ and @home"
    mkfs.fat -F32 -n BOOT "$BOOT_PARTITION"
    ((KEEP_HOME)) || mkfs.btrfs -f -L Archlinux "$ROOT_PARTITION"
    mount -t btrfs -o subvolid=5 "$ROOT_PARTITION" "$TARGET_ROOT"
    if ((KEEP_HOME)); then
        btrfs filesystem label "$TARGET_ROOT" Archlinux
        [[ ! -d "$TARGET_ROOT/@" ]] || btrfs subvolume delete -R "$TARGET_ROOT/@"
    else
        btrfs subvolume create "$TARGET_ROOT/@home"
    fi
    btrfs subvolume create "$TARGET_ROOT/@"
    umount "$TARGET_ROOT"
}

mount_filesystems() {
    log_step "Mounting filesystems"
    mount_target
    install -d -m 0700 "$TARGET_ROOT/root"
}

install_base_system() {
    log_step "Installing base system"
    reflector --country Germany,Austria,Italy,Netherlands,France \
        --latest 20 --protocol https --sort rate \
        --save /etc/pacman.d/mirrorlist --number 12 ||
        log_warning "Could not rank the mirrors; using the list on the ISO."
    apply_pacman_defaults /etc/pacman.conf
    retry pacman -Sy --noconfirm archlinux-keyring
    retry pacstrap -K "$TARGET_ROOT" "${PACKAGES[@]}"
}

# The auxiliary partitions are never mounted into the target, so genfstab leaves them to us.
generate_fstab() {
    log_step "Generating fstab"
    genfstab -L "$TARGET_ROOT" >"$TARGET_ROOT/etc/fstab"
    local label device
    for label in "${AUXILIARY_PARTITION_LABELS[@]}"; do
        device=$(blkid -L "$label" 2>/dev/null) || continue
        printf 'LABEL=%s  /mnt/%s  %s  nosuid,nodev,nofail,x-gvfs-show,noatime  0 0\n' \
            "$label" "$label" "$(blkid -s TYPE -o value "$device")" >>"$TARGET_ROOT/etc/fstab"
    done
}

# Not from the chroot: without udev's data there, bootctl gives the firmware an entry with an empty disk address.
# --graceful: some firmware refuses new entries, and the fallback path still boots.
install_boot_manager() {
    log_step "Installing bootloader"
    bootctl --root="$TARGET_ROOT" --esp-path=/boot --variables=yes --graceful install
}

run_target_configuration() {
    log_step "Preparing chroot"
    install -m 0755 "$SCRIPT_PATH" "$TARGET_ROOT/root/install.sh"
    apply_pacman_defaults "$TARGET_ROOT/etc/pacman.conf"
    import_iwd_wifi_into_nm "$TARGET_ROOT/etc/NetworkManager/system-connections"
    # Each try goes on from the step that stopped.
    retry arch-chroot "$TARGET_ROOT" /root/install.sh chroot
}

configure_system_basics() {
    log_step "System basics"
    ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
    hwclock --systohc
    sed -i "s/^#$LOCALE/$LOCALE/" /etc/locale.gen
    locale-gen
    printf '%s\n' "LANG=$LOCALE" >/etc/locale.conf
    printf '%s\n' "KEYMAP=$VCONSOLE_KEYMAP" >/etc/vconsole.conf
    printf '%s\n' "$HOSTNAME" >/etc/hostname
    cat >/etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME.localdomain $HOSTNAME
EOF
    chpasswd -e <<<"root:$ROOT_HASH"
}

write_loader_entry() {
    printf '%s\n' "title   $2" "linux   /vmlinuz-$KERNEL" "initrd  $3" "options $4" >"/boot/loader/entries/$1"
}

write_boot_config() {
    log_step "Boot entries"
    cat >/boot/loader/loader.conf <<'EOF'
default arch.conf
timeout 0
console-mode max
editor no
EOF
    # zswap.enabled=0: zram wiki — zswap in front of zram intercepts pages.
    # microcode is embedded by the mkinitcpio microcode hook; no separate initrd line.
    local kernel_options="root=LABEL=Archlinux rootflags=subvol=@ rw quiet splash loglevel=3 nowatchdog zswap.enabled=0"
    write_loader_entry arch.conf "Arch Linux" "/initramfs-$KERNEL.img" "$kernel_options"
    write_loader_entry arch-fallback.conf "Arch Linux (fallback)" "/initramfs-$KERNEL-fallback.img" "$kernel_options"
    cat >/etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram / 2
EOF
    # Btrfs keeps half-empty data blocks reserved, until metadata has no room to grow. This gives them back.
    printf 'w /sys/fs/btrfs/*/allocation/data/%s - - - - 1\n' dynamic_reclaim periodic_reclaim >/etc/tmpfiles.d/btrfs-reclaim.conf
    # A shutdown during an update leaves pacman's lock behind, and every later update waits for it. r!: only at boot.
    echo 'r! /var/lib/pacman/db.lck' >/etc/tmpfiles.d/pacman-lock.conf

    cat >/etc/sysctl.d/99-zram.conf <<'EOF'
vm.swappiness = 180
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF
}

configure_package_repositories() {
    log_step "Additional repositories"
    pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com ||
        pacman-key --recv-key 3056513887B78AEB --keyserver hkp://keyserver.ubuntu.com:80
    pacman-key --lsign-key 3056513887B78AEB
    pacman -U --needed --noconfirm \
        'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst' \
        'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst'
    ensure_pacman_repo /etc/pacman.conf chaotic-aur 'Include = /etc/pacman.d/chaotic-mirrorlist'
    if [[ " ${EXTRA_PACKAGES[*]} " == *" ardia-bin "* ]]; then
        # On no keyserver. Signing by fingerprint fails if the site serves another key.
        curl -fsSL https://ardia.dev/arch/ardia.asc -o /tmp/ardia.asc
        pacman-key --add /tmp/ardia.asc
        pacman-key --lsign-key "$ARDIA_SIGNING_KEY"
        # shellcheck disable=SC2016  # $arch is a pacman token
        ensure_pacman_repo /etc/pacman.conf ardia \
            'SigLevel = Required TrustedOnly' \
            'Server = https://ardia.dev/arch/stable/$arch'
    fi
    if [[ "$DESKTOP" == dots ]]; then
        pacman-key --recv-keys "$OMARCHY_SIGNING_KEY" --keyserver keys.openpgp.org
        pacman-key --lsign-key "$OMARCHY_SIGNING_KEY"
        # shellcheck disable=SC2016  # $arch is a pacman token
        ensure_pacman_repo /etc/pacman.conf omarchy \
            'SigLevel = Required DatabaseOptional' \
            'Server = https://pkgs.omarchy.org/edge/$arch'
    fi
    pacman -Syu --needed --noconfirm yay "${EXTRA_PACKAGES[@]}"
}

configure_initramfs() {
    log_step "Configuring initramfs"
    cat >/etc/mkinitcpio.conf.d/99-mantle.conf <<EOF
MODULES=(${INITRAMFS_MODULES[*]})
HOOKS=(systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block filesystems)
EOF
    # Arch ships the preset without the fallback image arch-fallback.conf boots.
    sed -i -e "s/^PRESETS=.*/PRESETS=('default' 'fallback')/" -e 's/^#\(fallback_image\|fallback_options\)=/\1=/' \
        "/etc/mkinitcpio.d/$KERNEL.preset"
    mkinitcpio -P
}

enable_system_services() {
    log_step "Enabling services"
    systemctl enable "${SERVICES[@]}"
    install -Dm644 /dev/stdin /etc/systemd/system/paccache.timer.d/daily.conf <<<$'[Timer]\nOnCalendar=\nOnCalendar=daily'
    # Arch spreads this over a week, counted again from every boot, so a laptop that is shut down daily hardly ever runs it.
    install -Dm644 /dev/stdin /etc/systemd/system/archlinux-keyring-wkd-sync.timer.d/soon.conf <<<$'[Timer]\nRandomizedDelaySec=10min'
    # My desktop handles the lid itself; Paper leaves it to logind, which suspends.
    ((IS_LAPTOP)) && [[ "$DESKTOP" == dots ]] || return 0
    install -d /etc/systemd/logind.conf.d
    printf '%s\n' "[Login]" HandleLidSwitch=ignore HandleLidSwitchExternalPower=ignore HandleLidSwitchDocked=ignore \
        >/etc/systemd/logind.conf.d/lid.conf
}

# Kept homes belong to numbers, not names: give this person their own back, or one nobody in $1 has.
pick_uid() {
    local owner=0
    [[ -d "$1/$2" ]] && owner=$(stat -c %u "$1/$2")
    ((owner >= 1000)) || owner=$(find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%U\n' |
        awk 'BEGIN { max = 999 } $1 > max && $1 < 60000 { max = $1 } END { print max + 1 }')
    printf '%s\n' "$owner"
}

create_user_account() {
    log_step "Creating user"
    if id -u "$USERNAME" &>/dev/null; then
        usermod -aG "$USER_GROUPS" "$USERNAME"
    else
        useradd -m -u "$(pick_uid /home "$USERNAME")" -c "$USER_FULLNAME" -G "$USER_GROUPS" -s /usr/bin/fish "$USERNAME"
    fi
    chpasswd -e <<<"$USERNAME:$USER_HASH"
    printf '%s\n' '%wheel ALL=(ALL:ALL) ALL' >/etc/sudoers.d/10-wheel
    chmod 440 /etc/sudoers.d/10-wheel
}

# A cargo-built mantle in ~/.local/share/cargo/bin wins on PATH over mantle-bin.
install_aur_packages() {
    # shellcheck disable=SC2064  # expanded now: a local or a changed value would leave sudo open
    trap "rm -f -- '$TEMP_SUDOERS'" EXIT
    printf '%s\n' "$USERNAME ALL=(ALL) NOPASSWD: ALL" >"$TEMP_SUDOERS"
    chmod 440 "$TEMP_SUDOERS"
    run_as_user "${AUR_PACKAGES[@]}" <<<'yay -S --needed --noconfirm --removemake --cleanafter "$@"'
    rm -f -- "$TEMP_SUDOERS"
    trap - EXIT
}

bootstrap_user_environment() {
    log_step "Setting up the $DESKTOP desktop"
    # A resume can come days later, when mirrors no longer have the versions in the old lists.
    pacman -Syu --noconfirm
    "bootstrap_$DESKTOP"
}

bootstrap_paper() {
    local paper="/home/$USERNAME/.config/mantle" groups
    # Kept files may already hold an older copy.
    # shellcheck disable=SC2016  # expanded by the user shell
    run_as_user "$paper" "$PAPER_REMOTE" <<<'if [[ -d "$1" ]]; then git -C "$1" pull --ff-only; else git clone "$2" "$1"; fi'
    install_aur_packages
    { curl -fsSL "$DOTS_RAW/bin/.local/bin/setup-reboot-required" -o /tmp/reboot-required && bash /tmp/reboot-required; } ||
        log_warning "Failed to install reboot-required hook; continuing."
    read -ra groups <<<"$APP_GROUPS"
    SUDO_USER=$USERNAME "$paper/setup.sh" "$KEYBOARD" "${groups[@]}"
}

bootstrap_dots() {
    # Reused partitions may come without a Work one; then it is a plain folder.
    if grep -q '^LABEL=Work ' /etc/fstab; then
        mountpoint -q /mnt/Work || mount --mkdir /mnt/Work || die "Failed to mount /mnt/Work."
    else
        mkdir -p /mnt/Work
    fi
    chown "$USERNAME:" /mnt/Work
    if [[ ! -d "$DOTS_DIR" ]]; then
        # shellcheck disable=SC2016  # expanded by the user shell
        run_as_user "$DOTS_DIR" "${DOTS_REMOTES[@]}" <<<'git clone "$2" "$1" || git clone "$3" "$1"'
    fi

    # A kept home is newer than the backup. </dev/null: on a terminal, sudo would keep Ctrl+C to itself.
    if ((!KEEP_HOME)) && [[ -d /mnt/Work/Home_backup ]] && ! sudo -u "$USERNAME" -H -- "$DOTS_DIR/bin/.local/bin/backup-home" -r </dev/null; then
        log_warning "backup-home restore failed; continuing."
    fi

    # logind is unreachable inside the chroot; linger is just this file, which
    # no package ships (logind mkdirs it at first boot).
    install -d /var/lib/systemd/linger
    touch "/var/lib/systemd/linger/$USERNAME"
    systemctl --global enable podman.socket podman-restart.service hex.service
    # The docker command prints a notice about podman without it.
    touch /etc/containers/nodocker
    # Defaults only: a restored or changed setting wins. Without the first, kitty opens folders.
    printf '%s\n' '[Default Applications]' inode/directory=org.gnome.Nautilus.desktop text/plain=org.gnome.TextEditor.desktop >/etc/xdg/mimeapps.list
    install -Dm644 /dev/stdin /etc/dconf/db/local.d/00-dots <<<$'[org/gnome/desktop/interface]\nicon-theme=\'Tela-circle-dracula\'\ncursor-theme=\'Bibata-Modern-Ice\''
    install -Dm644 /dev/stdin /etc/dconf/profile/user <<<$'user-db:user\nsystem-db:local'
    dconf update

    run_as_user "$DOTS_DIR" home config bin xdg-desktop-portal btop kitty mantle fish nvim mpv containers zed \
        "${STOW_PACKAGES[@]}" <<'SCRIPT'
		rm -f "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.bash_logout"
		# Without a real ~/.local, ~/.config/containers, ~/.config/systemd/user or ~/.config/uv, stow folds the whole dir into the repo and apps write their data there.
		mkdir -p "$HOME/.local" "$HOME/.config/containers/containers.conf.d" "$HOME/.config/systemd/user/timers.target.wants" "$HOME/.config/uv" /mnt/Work/Downloads
		install -d -m700 "$HOME/.local/share/gnupg"
		xdg-user-dirs-update --set DOWNLOAD /mnt/Work/Downloads
		xdg-user-dirs-update --set PROJECTS "$HOME"
		xdg-user-dirs-update
		for pkg in btop fish kitty mantle nvim mpv zed hypr niri xdg-desktop-portal; do
			target="$HOME/.config/$pkg"
			[[ -e "$target" && ! -L "$target" ]] && rm -rf "$target"
		done
		cd "$1" && shift && stow -R -t "$HOME" "$@" || exit 1
		# What `systemctl --user enable` does, which has no user manager to talk to here.
		ln -sfn ../disk-janitor.timer "$HOME/.config/systemd/user/timers.target.wants/disk-janitor.timer"
		bin/sync-skills --install-hooks
		# qt6ct-kde's icon engine drops `-symbolic` when Tela has the full-colour icon, so Telegram's
		# monochrome tray names point at Tela's own panel icons.
		for panel in /usr/share/icons/Tela-circle-dracula/*/panel; do
			overlay="$HOME/.local/share/icons/Tela-circle-dracula/${panel#/usr/share/icons/Tela-circle-dracula/}"
			mkdir -p "$overlay"
			for variant in "" -attention -mute; do
				ln -sf "$panel/telegram$variant-panel.svg" "$overlay/org.telegram.desktop$variant-symbolic.svg"
			done
		done
SCRIPT

    install_aur_packages

    if [[ $HOSTNAME == Mentalist ]]; then
        "$DOTS_DIR/bin/.local/bin/setup-cpu-power-limit" || log_warning "Failed to install CPU power limit service; continuing."
    fi
    "$DOTS_DIR/bin/.local/bin/setup-reboot-required" || log_warning "Failed to install reboot-required hook; continuing."
    # Last, so it sees every service the steps above enabled for all users.
    SUDO_USER=$USERNAME "$DOTS_DIR/login/setup.sh" /usr/bin/mantle ||
        log_warning "Failed to set up the login screen; log in on the text console and run 'just login' in $DOTS_DIR."
    [[ -x "/home/$USERNAME/.local/share/cargo/bin/kdeconnect-service" ]] ||
        log_warning "Phone link and per-window keyboard layout are not installed; follow step 4 of the README's Installation."
}

live_main() {
    ((EUID == 0)) || die "Run this script as root from the Arch live ISO."
    [[ -d /sys/firmware/efi/efivars ]] || die "Not booted in UEFI mode. The install uses systemd-boot."
    ensure_network_connection

    if find_previous_install; then
        local resume_reply
        read -rp "Resume previous install of $HOSTNAME at $NEXT_CHECKPOINT? [Y/n] " resume_reply </dev/tty
        if [[ "$resume_reply" =~ ^[Nn] ]]; then
            rm -f "$INSTALL_STATE_FILE"
            unmount_target
            # Start over, so none of the old answers become defaults.
            exec bash "$SCRIPT_PATH"
        else
            mount_target
            # A power cut leaves pacman's lock behind, and nothing else can be using it here.
            rm -f "$TARGET_ROOT/var/lib/pacman/db.lck"
        fi
    fi

    if contains "$NEXT_CHECKPOINT" "${TARGET_STEPS[@]}"; then
        run_target_configuration
    else
        run_resumable_steps "${LIVE_STEPS[@]}"
    fi

    log_success "Installation complete"
    rm -f "$INSTALL_STATE_FILE"
    printf '\n'
    # Keys pressed during the install would answer this one.
    while read -rsn1 -t 0.1; do :; done </dev/tty
    read -rsn1 -p "Press any key to unmount and reboot (Ctrl+C to cancel)..." </dev/tty
    printf '\n'
    umount -R "$TARGET_ROOT" 2>/dev/null || true
    sleep 2
    reboot
}

target_main() {
    INSTALL_STATE_FILE="/root/install.state"
    load_install_state || die "Missing or invalid chroot installation state"
    contains "$NEXT_CHECKPOINT" "${TARGET_STEPS[@]}" || NEXT_CHECKPOINT=""
    run_resumable_steps "${TARGET_STEPS[@]}"
    rm -f /root/install.sh
    log_success "Target configuration complete"
    ((${#WARNINGS[@]} == 0)) || printf 'Not done: %s\n' "${WARNINGS[@]}"
}

self_check() {
    local dir
    dir=$(mktemp -d)

    detect_hardware() { :; }
    CPU_VENDOR=authenticamd GPU_VENDORS=" 0x10de" NVIDIA_ID=$((0x2206)) BROADCOM_WL=0 IS_LAPTOP=0 HOSTNAME=Wolverine COMPOSITOR=hyprland
    resolve_profile
    [[ " ${PACKAGES[*]} " == *" linux amd-ucode nvidia-open "*" steam "* && "${STOW_PACKAGES[*]}" == hypr ]]
    [[ "${SERVICES[*]}" == *"tailscaled nvidia-persistenced" && ${#INITRAMFS_MODULES[@]} == 4 && "$USER_GROUPS" == wheel,input,gamemode ]]
    CPU_VENDOR=genuineintel GPU_VENDORS=" 0x8086" NVIDIA_ID=0 IS_LAPTOP=1 HOSTNAME=Scratch COMPOSITOR=niri DESKTOP=paper
    resolve_profile
    [[ "${PACKAGES[*]}" == "${BASE_PACKAGES[*]} fwupd linux-lts intel-ucode ${INTEL_GPU_PACKAGES[*]} ${LAPTOP_PACKAGES[*]} niri" ]]
    [[ ${#EXTRA_PACKAGES[@]} == 0 && ${#INITRAMFS_MODULES[@]} == 0 && "$USER_GROUPS" == wheel ]]
    NVIDIA_ID=$((0x2206)) && resolve_profile
    [[ " ${PACKAGES[*]} " == *" nvidia-open-lts "* ]]
    NVIDIA_ID=$((0x1c8d)) && resolve_profile # GTX 1050 Mobile
    [[ " ${PACKAGES[*]} " != *nvidia* && " ${EXTRA_PACKAGES[*]} " == *" linux-lts-headers nvidia-580xx-dkms "* ]]
    NVIDIA_ID=$((0x1140)) && resolve_profile # GeForce 710M
    [[ "${PACKAGES[*]} ${EXTRA_PACKAGES[*]} ${INITRAMFS_MODULES[*]}" != *nvidia* ]]

    INSTALL_STATE_FILE="$dir/install.state"
    # shellcheck disable=SC2016  # a literal hash
    NEXT_CHECKPOINT=enable_system_services USER_FULLNAME="A = B" USER_HASH='$6$x$y' APP_GROUPS="everyday chat" BOOT_PARTITION=/dev/example1 ROOT_PARTITION=/dev/example2
    save_install_state
    [[ "$(stat -c '%a' "$INSTALL_STATE_FILE")" == 600 ]]
    NEXT_CHECKPOINT="" HOSTNAME="" DESKTOP="" USER_FULLNAME="" USER_HASH="" APP_GROUPS=""
    load_install_state
    [[ "$NEXT_CHECKPOINT $HOSTNAME $DESKTOP $ROOT_PARTITION" == "enable_system_services Scratch paper /dev/example2" ]]
    # shellcheck disable=SC2016  # a literal hash
    [[ "$USER_FULLNAME|$USER_HASH|$APP_GROUPS" == 'A = B|$6$x$y|everyday chat' ]]
    printf '%s\n' "$INSTALL_LAYOUT" 'PATH=/evil' >"$INSTALL_STATE_FILE"
    load_install_state && die "Self-check accepted an unknown variable"
    printf '%s\n' "$INSTALL_LAYOUT" 'HOSTNAME=bad host!' >"$INSTALL_STATE_FILE"
    load_install_state && die "Self-check accepted an invalid hostname"
    printf '%s\n' old-layout HOSTNAME=Scratch >"$INSTALL_STATE_FILE"
    load_install_state && die "Self-check accepted an old layout"

    local step_log="$dir/steps.log"
    _sc1() { printf '%s\n' one >>"$step_log"; }
    _sc2() { printf '%s\n' two >>"$step_log"; }
    NEXT_CHECKPOINT=_sc2
    run_resumable_steps _sc1 _sc2
    [[ "$(<"$step_log")" == two && "$NEXT_CHECKPOINT" == "$INSTALL_COMPLETE_MARKER" ]]

    local pacman_fixture="$dir/pacman.conf"
    printf '%s\n' '[options]' '#Color' '#ParallelDownloads = 5' '' '#[multilib]' '#Include = /etc/pacman.d/mirrorlist' >"$pacman_fixture"
    apply_pacman_defaults "$pacman_fixture"
    apply_pacman_defaults "$pacman_fixture"
    ensure_pacman_repo "$pacman_fixture" chaotic-aur 'Include = /etc/pacman.d/chaotic-mirrorlist'
    ensure_pacman_repo "$pacman_fixture" chaotic-aur 'Include = /etc/pacman.d/chaotic-mirrorlist'
    [[ "$(grep -cE '^(Color|ILoveCandy|ParallelDownloads = 5|\[multilib\]|\[chaotic-aur\])$' "$pacman_fixture")" == 5 ]]

    install -d "$dir/iwd"
    printf '%s\n' '[Security]' 'Passphrase=secret=value' >"$dir/iwd/Home_5G.psk"
    import_iwd_wifi_into_nm "$dir/nm" "$dir/iwd"
    local nm="$dir/nm/Home_5G.nmconnection"
    [[ "$(stat -c '%a' "$nm")" == 600 && "$(grep -cE '^(ssid=Home_5G|psk=secret=value)$' "$nm")" == 2 ]]

    mkdir -p "$dir/home/kept" "$dir/empty"
    [[ "$(pick_uid "$dir/empty" new)" == 1000 ]]
    if ((EUID >= 1000)); then
        [[ "$(pick_uid "$dir/home" kept) $(pick_uid "$dir/home" new)" == "$EUID $((EUID + 1))" ]]
    fi

    rm -rf -- "$dir"
    log_success "Self-check passed"
}

case "${1:-}" in
chroot) target_main ;;
--self-check) self_check ;;
*) live_main ;;
esac
