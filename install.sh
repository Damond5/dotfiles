#!/usr/bin/env bash
set -euo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

# Script outlasts the sudo timestamp: cache credentials and keep them alive.
sudo -v
( while sleep 50; do sudo -n true; done ) &
SUDO_KEEPALIVE=$!
trap 'kill $SUDO_KEEPALIVE 2>/dev/null; rm -rf "${tmpdir:-}"' EXIT

# INSTALL OPTIONS
gaming=false
work=false
tablet=false
device=
read -rp "Gaming, work or tablet? (g/w/t): " device || true
if [[ $device == [gG] ]] then
  gaming=true
elif [[ $device == [wW] ]] then
  work=true
elif [[ $device == [tT] ]] then
  tablet=true
else
  echo "No device chosen, exiting"
  exit 1
fi

portable=false
if [[ $work == true || $tablet == true ]] then
  portable=true
fi


# FUNCTIONS
function install_appimage {
  # install_appimage(user, repo, package)
  local user=$1 repo=$2 package=$3

  local local_dir=~/Applications/

  if compgen -G "$local_dir$package*.AppImage" > /dev/null; then
    return
  fi

  local api_url=https://api.github.com/repos/$user/$repo/releases/latest

  local browser_download_url name
  browser_download_url=$(curl -fsSL "$api_url" | jq -r '.assets[] | select(.name | endswith(".AppImage")) | .browser_download_url' | head -n1)
  name=${browser_download_url##*/}
  if [[ -z $browser_download_url ]]; then
    echo "No AppImage found for $user/$repo" >&2
    return 1
  fi
  echo "Downloading $browser_download_url"
  curl -fLo "$local_dir$name" "$browser_download_url" --create-dirs
  chmod +x "$local_dir$name"
}

have() { command -v "$1" >/dev/null; }
snapper_configured() { sudo snapper -c root list-configs 2>/dev/null | grep -q '^root '; }


# MAINTENANCE
sudo pacman -Syu --needed --noconfirm
sudo pacman -S --needed --noconfirm git


if ! have paru; then
  # AUR (subshell so the cd never leaks into the rest of the script)
  tmpdir=$(mktemp -d)
  git clone https://aur.archlinux.org/paru.git "$tmpdir/paru"
  ( cd "$tmpdir/paru" && makepkg -si --needed --noconfirm )
  rm -rf "$tmpdir"
fi


# BASE
paru -S --needed --noconfirm sd # bootstrap: sd configs below need it
sudo sd "#Color" "Color" /etc/pacman.conf
sudo sd "#ParallelDownloads" "ParallelDownloads" /etc/pacman.conf
BASE_PKGS=(
  linux-headers
  linux-lts-headers
  man-db
  fish
  # vim
  grub-btrfs
  snapper
  snap-pac
  btrfsmaintenance
  inotify-tools
  plocate
  fastfetch
  ventoy-bin
  fwupd
  reflector
  calc
  keyd
  pacman-contrib # paccache: prevents 96G /var/cache/pacman/pkg wedge
)
paru -S --needed --noconfirm "${BASE_PKGS[@]}"
sudo sd GRUB_DEFAULT=0 GRUB_DEFAULT=saved /etc/default/grub
sudo sd \#GRUB_SAVEDEFAULT=true GRUB_SAVEDEFAULT=true /etc/default/grub
sudo grub-mkconfig -o /boot/grub/grub.cfg
# Input tweaks live in /etc so xf86-input-libinput upgrades cannot revert them
# (40-libinput.conf in /usr/share is package-owned).
# Source: ~/.config/xorg.conf.d/50-scroll.conf (touchpad + K400 natural,
# + keyd virtual pointer natural since K400 scroll goes via keyd,
# real mice stay traditional).
sudo install -Dm644 ~/.config/xorg.conf.d/50-scroll.conf /etc/X11/xorg.conf.d/50-scroll.conf
# System-wide remaps (replaces setxkbmap caps:escape + old ~/.Xmodmap Win+hjkl).
# evdev-level via keyd: survives X resets, hotplug, suspend, VT/Wayland.
# Tap Win = Super (i3 $sub bindings keep working), hold Win + h/j/k/l = arrows.
# Sources: ~/.config/keyd/keyd.conf, ~/.config/libinput/local-overrides.quirks.
sudo install -Dm644 ~/.config/keyd/keyd.conf /etc/keyd/keyd.conf
sudo install -Dm644 ~/.config/libinput/local-overrides.quirks /etc/libinput/local-overrides.quirks
sudo usermod -aG keyd "$USER" || true
sudo systemctl enable --now keyd
# restart (not reload): applies config changes on reruns too, no socket race
sudo systemctl restart keyd
# Single owner of XKB: plain dk (keyd already provides esc-on-caps).
# NOTE: `localectl set-x11-keymap` always exits 1 here ("cannot be compiled",
# no active VT) but still writes 00-keyboard.conf + vconsole.conf correctly.
sudo localectl set-x11-keymap dk pc105 terminate:ctrl_alt_bksp || true
if [[ ${SHELL:-} != *fish* ]]; then
  chsh -s "$(command -v fish)" "$USER"
fi
grep -q grub-btrfs-overlayfs /etc/mkinitcpio.conf || sudo sd "fsck\)" "fsck grub-btrfs-overlayfs)" /etc/mkinitcpio.conf
sudo systemctl enable --now grub-btrfsd.service
if snapper_configured; then
  : # further snapshots are automatic (snap-pac)
elif sudo snapper -c root create-config / 2>/dev/null; then
  sudo snapper -c root create --description fresh
else
  # Leftover /.snapshots without a config (previous install): unmount if
  # mounted, remove iff empty (never touch real snapshots), retry once.
  sudo umount /.snapshots 2>/dev/null || true
  if [ -z "$(ls -A /.snapshots 2>/dev/null)" ]; then
    sudo rmdir /.snapshots 2>/dev/null || sudo btrfs subvolume delete /.snapshots 2>/dev/null || true
  fi
  sudo snapper -c root create-config /
  sudo snapper -c root create --description fresh
fi
# Enforce retention + auto-cleanup on both new and existing installs
# (prevents metadata ENOSPC from 100+ accumulated snapshots).
sudo snapper -c root set-config NUMBER_LIMIT=20 NUMBER_LIMIT_IMPORTANT=10 TIMELINE_LIMIT_HOURLY=5 TIMELINE_LIMIT_DAILY=7 TIMELINE_LIMIT_WEEKLY=0 TIMELINE_LIMIT_MONTHLY=0 TIMELINE_LIMIT_YEARLY=0 SPACE_LIMIT=0.2 FREE_LIMIT=0.2
sudo systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
# Space-aware snapshot cleanup: needs a quota group or SPACE_LIMIT/FREE_LIMIT are ignored.
sudo snapper -c root setup-quota 2>/dev/null || true
# Auto-balance/scrub so chunk allocation can't wedge at 1MiB unallocated again.
sudo systemctl enable --now btrfs-balance.timer btrfs-scrub.timer
# Pacman cache hygiene: 96G in /var/cache/pacman/pkg wedged / on 2026-12-07.
sudo systemctl enable --now paccache.timer
sudo paccache -rk2 || true
sudo journalctl --vacuum-size=500M || true
sudo mkdir -p /etc/journald.conf.d
echo -e "[Journal]\nSystemMaxUse=500M" | sudo tee /etc/journald.conf.d/limit.conf >/dev/null
# Return empty chunks to the unallocated pool (this is what actually fixes
# "No space left" after deleting files; deletes alone don't free chunks).
# NOTE: balance itself needs unallocated chunks to work, so start at 0 and go
# up; ENOSPC here is expected when wedged and non-fatal (timer retries later).
sudo btrfs balance start -musage=0 / || true
sudo btrfs balance start -musage=1 / || true
sudo btrfs balance start -musage=5 / || true
sudo btrfs balance start -dusage=5 / || true
sudo sd "# --country France,Germany" -- "--country Denmark,Sweden,Netherlands" /etc/xdg/reflector/reflector.conf
sudo sd "latest 5" "latest 10" /etc/xdg/reflector/reflector.conf
sudo sd "sort age" "sort rate" /etc/xdg/reflector/reflector.conf
sudo systemctl enable --now reflector.timer
sudo systemctl start reflector.service # refresh mirrors immediately

# REMOTE ACCESS (personal tailnet, Tailscale SSH)
# Install + enable always (safe). Login only on non-work to avoid
# overwriting headscale mesh (one tailscaled = one active tailnet).
REMOTE_PKGS=(
  tailscale
  openssh
  teamviewer
)
paru -S --needed --noconfirm "${REMOTE_PKGS[@]}"
sudo systemctl enable --now tailscaled
# Restart if already running so a just-upgraded daemon matches the CLI
# (avoids 'client version != tailscaled server version' warnings).
if systemctl is-active --quiet tailscaled; then
  sudo systemctl restart tailscaled
fi
if [[ $work == false ]]; then
  if tailscale status &>/dev/null; then
    sudo tailscale set --ssh=true --operator="$USER"
  else
    sudo tailscale up --ssh --operator="$USER"
  fi
fi

## desktop
DESKTOP_PKGS=(
  i3-wm
  autotiling
  perl-anyevent-i3
  xlayoutdisplay
  redshift
  brightnessctl
  picom
  dunst
  alacritty
  xdg-terminal-exec # default-terminal spec: gsettings exec + ~/.config/xdg-terminals.list
  mpv
  scrot
  loupe
  f3d # fast glb/stl/obj viewer (sculta previews)
  gnome-calculator
  gnome-screenshot
  gpu-screen-recorder-ui
  xclip
  # gnome-shell-extension-dash-to-panel
  nautilus
  evince
  # popsicle-bin
  pizarra-bin
  tor
  firefox
  chromium
  proton-vpn-gtk-app
  qbittorrent
  appimagelauncher
  discord
  flatpak
  krita
  zip
  unzip
  udiskie
  jq
)
DESKTOP_FLATPAKS=(
  com.github.tchx84.Flatseal
  org.localsend.localsend_app
)
paru -S --needed --noconfirm "${DESKTOP_PKGS[@]}"
# fixes long gtk app startup (dbus timeout)
flatpak install -y "${DESKTOP_FLATPAKS[@]}"
# --needed skips packages already pulled in as deps; pin them so orphan cleanups keep them
sudo pacman -D --asexplicit flatpak openssh
sudo systemctl enable tor

## scripts
SCRIPTS_PKGS=(
  pv
  pigz
)

## launcher
LAUNCHER_PKGS=(
  rofi
)

## modern utils
UTILS_PKGS=(
  rustup
  btop
  dua-cli
  bat
  dysk
  tealdeer
  eza
  ripgrep-all
  fd
  helix
  gitui
  starship
  yazi
  7zip
  ueberzugpp
  bluetui
  difftastic
  mermaid-cli
  xan
)
paru -S --needed --noconfirm "${SCRIPTS_PKGS[@]}" "${LAUNCHER_PKGS[@]}" "${UTILS_PKGS[@]}"
# btop GPU box on AMD (vendor 0x1002)
grep -qs 0x1002 /sys/class/drm/card*/device/vendor && paru -S --needed --noconfirm rocm-smi-lib
rustup toolchain list 2>/dev/null | grep -q stable || rustup install stable
have rusti-cal || cargo install rusti-cal

## theme
THEME_PKGS=(
  gnome-themes-extra
  papirus-icon-theme
  vimix-cursors
  ttf-roboto
  ttf-roboto-mono
  # lxappearance-gtk3
  # kvantum
  qt5ct
  qt6ct
  adwaita-qt5-git
  adwaita-qt6-git
)
paru -S --needed --noconfirm "${THEME_PKGS[@]}"
if [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark
fi


# DEVELOPMENT
DEV_PKGS=(
  base-devel
  rust-analyzer
  mold
  ctags
  uv
  ruff
  python-lsp-server
  dart
  fvm
  lldb
  bash-language-server
  shellcheck
  bun
  yaml-language-server
  bear
  markdown-oxide
  entr
)
paru -S --needed --noconfirm "${DEV_PKGS[@]}"


# AI
AI_PKGS=(
  opencode
  # openspec
  agent-browser-bin
  xorg-server-xvfb   # virtual display for agent-driven GUIs (RoboDK)
)
paru -S --needed --noconfirm "${AI_PKGS[@]}"
# OpenCode server: tailnet-only bind + boot-to-login-screen unit (phone web via `opencode pair --url http://<this-host>:49374`)
if tailscale status &>/dev/null; then
  opencode service set hostname "$(tailscale ip -4)"
fi
if [[ -f ~/.config/opencode/opencode.service ]]; then
  sudo cp ~/.config/opencode/opencode.service /etc/systemd/system/opencode.service
  sudo systemctl daemon-reload
  sudo systemctl enable --now opencode.service
else
  echo "No ~/.config/opencode/opencode.service, skipping opencode.service install" >&2
fi
agent-browser install
# NOTE: "PromptScript does not support global skill installation" failure is benign
# (upstream limitation); the skills still install to ~/.agents/skills.
bunx skills add vercel-labs/agent-browser -y -g
bunx skills add https://github.com/jimliu/baoyu-skills --skill baoyu-image-gen -g -y
bunx skills remove forma -g -y &>/dev/null || true # pre-rename (forma -> sculta) leftover
bunx skills add wrong-nebula/sculta -g -y
# re-apply local OpenAI patches: --background + --openaiQuality (wiped by `skills update`)
patch -N -s -d ~/.agents/skills/baoyu-image-gen -p1 < ~/.config/baoyu-image-gen/openai-background-quality.patch || echo "baoyu-image-gen OpenAI patch did not apply cleanly"

# LOCAL LLMs (llama.cpp Vulkan servers, OpenCode providers "llamacpp" + "inkling")
# Qwen4-35B-A3B via upstream mainline; Inkling 2 Mini via pinned Unsloth
# prebuilt (root UD-* GGUFs need Unsloth's looped layout, see setup-inkling.sh).
~/.local/bin/setup-qwen.sh
~/.local/bin/setup-inkling.sh


# # MEDIA
# paru -S --needed --noconfirm nfs-utils
# paru -S --needed --noconfirm mariadb
# sudo systemctl enable mysqld
# mysql -e "CREATE USER 'kodi' IDENTIFIED BY 'kodi';"
# mysql -e "GRANT ALL ON *.* TO 'kodi';"
# mysql -e "flush privileges;"
# paru -S --needed --noconfirm kodi
# mkdir -p ~/Videos/movies
# mkdir -p ~/Videos/shows
# sudo mkdir -p /srv/nfs/videos
# sudo su -c "echo \n >> /etc/fstab"
# sudo su -c "echo /home/nikv/Videos /srv/nfs/videos none defaults,bind 0 0 >> /etc/fstab"

if [[ $gaming == true ]] then
  # GAMING
  GAMING_PKGS=(
    gamemode
    lib32-gamemode
    mangohud
    gamescope
    lib32-vulkan-radeon
    lib32-vulkan-mesa-layers
    vulkan-tools
    # aur, really needed?
    # amdvlk
    # lib32-amdvlk
    protontricks
    ## steam
    # steam-native-runtime
    linux-steam-integration
    ## wine
    dxvk-bin
    lib32-vkd3d
    vkd3d
    wine-staging
    wine-gecko
    wine-mono
    wine-nine
    winetricks
    ## lutris
    lutris
    python-protobuf # lutris Battle.net source dep
    # no longer exists?
    # lutris-battlenet-meta
    # lutris-wine-meta
    # out of date?
    # lutris-world-of-warcraft-dependencies-nvidia
    umu-launcher
    qpdf
    cups
    cups-filters
    samba
    ## heroic
    heroic-games-launcher-bin
    ethtool
    ## game dev (animation/rigging; agent-driven via blender_official MCP in opencode.json)
    blender
    ## Android SDK (for building and running on real device)
    android-cli
    jdk17-openjdk
    android-sdk-cmdline-tools-latest
    android-sdk-platform-tools
    android-sdk-build-tools
  )
  GAMING_FLATPAKS=(
    com.vysp3r.ProtonPlus
    # com.usebottles.bottles
  )
  paru -S --needed --noconfirm "${GAMING_PKGS[@]}"
  # AUR lags upstream, binary self-updates in-place (needs root for /usr/bin/android)
  sudo android update || true
  flatpak install -y "${GAMING_FLATPAKS[@]}"

  ## WoW Forever sim (local WoWSims, self-updates on launch — see setup script)
  ~/.local/bin/setup-wowsimforever.sh

  ## Blender MCP (official, Blender Lab) — provisions what the tracked
  ## opencode.json `blender_official` entry points at (uv run ~/blender_mcp/mcp);
  ## that entry itself needs no changes, `uv` resolves the server on first launch.
  if [[ ! -d ~/blender_mcp ]]; then
    git clone https://projects.blender.org/lab/blender_mcp.git ~/blender_mcp
  fi
  blender --background --quit &>/dev/null || true # ensure ~/.config/blender/<ver> exists
  for ver in ~/.config/blender/*/; do
    [[ -d $ver ]] || continue
    mkdir -p "${ver}extensions/user_default"
    [[ -d ${ver}extensions/user_default/mcp ]] || cp -r ~/blender_mcp/addon/blender_mcp_addon "${ver}extensions/user_default/mcp" # extension id is "mcp"
  done
  # one-time manual step, cannot be scripted reliably:
  # Blender > Preferences > Add-ons > MCP > enable (tick auto-start if wanted)

  ## appimages
  # install_appimage WowUp WowUp WowUp
  # install_appimage RPGLogs Uploaders-warcraftlogs Warcraft-Logs-Uploader
  # curl -fLo ~/Applications/curseforge-latest-linux.zip https://curseforge.overwolf.com/downloads/curseforge-latest-linux.zip --create-dirs
  # cd ~/Applications
  # unzip curseforge-latest-linux.zip
  # rm curseforge-latest-linux.zip
  # cd

  # WAKE-ON-LAN (let LAN Pi wake this PC via the primary NIC, from S5 or suspend)
  # BIOS still needs: ErP Disabled, Power On By PCI-E Enabled.
  WOL_IFACE=$(ip -o route get 1.1.1.1 | awk '{for (i = 1; i <= NF; i++) if ($i == "dev") print $(i + 1)}')
  [[ -n $WOL_IFACE ]] || { echo "Could not detect primary NIC for WoL" >&2; exit 1; }
  sudo tee /etc/systemd/system/wol.service >/dev/null <<EOF
[Unit]
Description=Enable WoL on $WOL_IFACE
After=network.target
[Service]
Type=oneshot
ExecStart=/usr/bin/ethtool -s $WOL_IFACE wol g
[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl enable wol.service
  sudo ethtool -s "$WOL_IFACE" wol g || true

  ## Android SDK (for building and running on real device)
  sudo archlinux-java set java-17-openjdk
  sudo chown -R "$USER:$USER" /opt/android-sdk
  # Set environment variables for session (persistence handled in .profile)
  export ANDROID_HOME=/opt/android-sdk
  export PATH=$PATH:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/build-tools/latest/bin
  # Licenses auto-accepted by `android` CLI (sdkmanager deprecated).
  # Install default platform (already present = no-op).
  if ! android sdk install platforms/android-34; then
    echo "Failed to install Android platform 34" >&2
    exit 1
  fi

  # LOGIN
  if [[ -f ~/.config/monitors.xml ]]; then
    sudo cp ~/.config/monitors.xml /var/lib/gdm/.config/
  else
    echo "No ~/.config/monitors.xml, skipping GDM monitor config" >&2
  fi
fi


if [[ $portable == true ]] then
  # PORTABLE
  PORTABLE_PKGS=(
    battop
    tlp
    tlp-rdw
  )
  paru -S --needed --noconfirm "${PORTABLE_PKGS[@]}"
  sudo systemctl enable tlp.service
  sudo systemctl mask systemd-rfkill.service
  sudo systemctl mask systemd-rfkill.socket
  sudo sd "#START_CHARGE_THRESH_BAT0=75" "START_CHARGE_THRESH_BAT0=75" /etc/tlp.conf
  sudo sd "#STOP_CHARGE_THRESH_BAT0=80" "STOP_CHARGE_THRESH_BAT0=80" /etc/tlp.conf
  sudo sd "#START_CHARGE_THRESH_BAT1=75" "START_CHARGE_THRESH_BAT1=75" /etc/tlp.conf
  sudo sd "#STOP_CHARGE_THRESH_BAT1=80" "STOP_CHARGE_THRESH_BAT1=80" /etc/tlp.conf
  sudo sd "#RESTORE_THRESHOLDS_ON_BAT=1" "RESTORE_THRESHOLDS_ON_BAT=1" /etc/tlp.conf
fi


if [[ $work == true ]] then
  # WORK
  WORK_PKGS=(
    claude-code
    # sandbox backend for claude-code
    bubblewrap
    socat
    jdk-openjdk
    jdtls
    freecad
    podman
    distrobox
    # xhost needed for distrobox
    xorg-xhost
    bats
    bats-assert
    bats-file
    bats-support
    ## universal robots
    docker
    docker-buildx
    docker-compose
    ## virtual machine
    qemu-desktop
    libvirt
    virt-manager
    dnsmasq
    iptables
    mate-polkit
    # google drive
    rclone
    fuse3
    libreoffice-fresh
    rustdesk-bin
    solaar
  )
  WORK_FLATPAKS=(
    org.cloudcompare.CloudCompare
    com.tencent.WeChat
  )
  paru -S --needed --noconfirm "${WORK_PKGS[@]}"
  flatpak install -y "${WORK_FLATPAKS[@]}"
  if [[ -n ${DISPLAY:-} ]]; then
    xhost +si:localuser:"$USER"
  fi
  # Claude Code MCP: sculta (formerly forma) via bunx (zero-maint; skips cleanly where claude is absent)
  have claude && { claude mcp remove --scope user forma &>/dev/null; claude mcp get sculta &>/dev/null || claude mcp add --scope user sculta -- bunx -y -p sculta-3d sculta-3d-mcp; } || true

  ## nordbo vpn (tailscale via self-hosted headscale)
  sudo systemctl enable --now tailscaled
  if tailscale status &>/dev/null; then
    echo "Tailscale already registered"
  else
    echo "Create a pre-auth key at headscale.nordbo.io/admin (Pre-Auth Keys)."
    echo "IMPORTANT: leave tags empty, or the node is owned by tagged-devices and gets no network access."
    hskey=
    read -rsp "Headscale pre-auth key (blank to skip): " hskey || true
    echo
    if [[ -n $hskey ]] then
      sudo tailscale up --login-server=https://headscale.nordbo.io --authkey="$hskey" --accept-routes --accept-dns
      unset hskey
      tailscale status | head -1
    else
      echo "Skipped. Run later:"
      echo "  sudo tailscale up --login-server=https://headscale.nordbo.io --authkey=<key> --accept-routes --accept-dns"
    fi
  fi

  ## universal robots
  bun install -g @devcontainers/cli
  fish -c 'fish_add_path ~/.bun/bin' || true # exits 1 if already added

  ## virtual machine

  # google drive (rclone, mounted with ~/gdMount.sh)
  if rclone listremotes | grep -qx 'gdrive:'; then
    echo "rclone remote gdrive: already configured"
  else
    echo "rclone needs your own OAuth client: Google Cloud project > enable Google Drive API (and Google Slides API)"
    echo "> OAuth consent screen: Internal > Credentials > OAuth client ID > Desktop app."
    echo "In rclone config: n > name gdrive > drive > paste client ID/secret > scope 1 > defaults > log in."
    rclone config
  fi

  # nordbo hardware docs (NORDBO_HARDWARE_DOCS is exported in ~/.profile)
  if [[ ! -d ~/workspace/hardware-docs ]]; then
    git clone git@gitlab.com:nordbo-robotics/internal/robots/robot-hardware-docs.git ~/workspace/hardware-docs \
      || echo "hardware-docs clone failed (GitLab SSH key not set up?); clone it manually later" >&2
  fi
fi
