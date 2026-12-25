
#!/usr/bin/env bash
set -Eeuo pipefail

# Arch Linux KDE Plasma setup
# Run as a normal user, not root.

if [[ $EUID -eq 0 ]]; then
    echo "通常ユーザーで実行してください。"
    exit 1
fi

if ! grep -q '^ID=arch$' /etc/os-release; then
    echo "Arch Linux以外では実行できません。"
    exit 1
fi

for cmd in sudo pacman git; do
    command -v "$cmd" >/dev/null || {
        echo "必要なコマンドがありません: $cmd"
        exit 1
    }
done

sudo -v

BUILD_DIR=""

(
    while true; do
        sudo -n true
        sleep 50
    done
) &
SUDO_KEEPALIVE_PID=$!

cleanup() {
    if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
        rm -rf -- "$BUILD_DIR"
    fi

    if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    fi
}

trap cleanup EXIT

# Update system and install packages.
sudo pacman -Syu --needed --noconfirm \
    plasma-desktop \
    plasma-workspace \
    plasma-integration \
    plasma-login-manager \
    plasma-nm \
    plasma-pa \
    bluedevil \
    discover \
    dolphin \
    konsole \
    kinfocenter \
    systemsettings \
    networkmanager \
    bluez \
    bluez-utils \
    pipewire \
    pipewire-audio \
    pipewire-alsa \
    pipewire-pulse \
    wireplumber \
    flatpak \
    fcitx5 \
    fcitx5-gtk \
    fcitx5-qt \
    fcitx5-configtool \
    fcitx5-mozc \
    noto-fonts \
    noto-fonts-cjk \
    noto-fonts-emoji \
    xdg-user-dirs \
    qt6-tools \
    git \
    base-devel

# Japanese locale.
if ! grep -q '^ja_JP.UTF-8 UTF-8$' /etc/locale.gen; then
    echo 'ja_JP.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen >/dev/null
fi

sudo sed -i \
    's/^#ja_JP.UTF-8 UTF-8/ja_JP.UTF-8 UTF-8/' \
    /etc/locale.gen

sudo locale-gen
sudo localectl set-locale LANG=ja_JP.UTF-8

# Enable system services.
sudo systemctl enable NetworkManager.service
sudo systemctl enable bluetooth.service
sudo systemctl enable plasmalogin.service
sudo systemctl set-default graphical.target

# Register Flathub system-wide.
sudo flatpak remote-add --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# Build and install Helium Browser from AUR.
BUILD_DIR="$(mktemp -d)"

git clone https://aur.archlinux.org/helium-browser-bin.git \
    "$BUILD_DIR/helium-browser-bin"

(
    cd "$BUILD_DIR/helium-browser-bin"
    makepkg --syncdeps --install --noconfirm
)

# Configure Fcitx5 environment.
mkdir -p "$HOME/.config/environment.d"

cat > "$HOME/.config/environment.d/fcitx5.conf" <<'EOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
EOF

# Configure Fcitx5 and Mozc.
mkdir -p "$HOME/.config/fcitx5"

cat > "$HOME/.config/fcitx5/profile" <<'EOF'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=mozc

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=mozc
Layout=

[GroupOrder]
0=Default
EOF

# Start Fcitx5 automatically.
mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/autostart/fcitx5.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Fcitx5
Exec=fcitx5 -d
Terminal=false
X-KDE-autostart-phase=1
EOF

# Create Plasma panel layout script.
sudo install -d /usr/local/share/arch-kde-setup
sudo install -d /usr/local/bin

sudo tee /usr/local/share/arch-kde-setup/panel-layout.js >/dev/null <<'EOF'
for (const p of panels()) {
    p.remove();
}

// Left: application launcher.
var left = new Panel;
left.location = "bottom";
left.lengthMode = "fit";
left.alignment = "left";
left.height = 48;
left.addWidget("org.kde.plasma.kickoff");
left.locked = true;

// Center: pinned applications.
var center = new Panel;
center.location = "bottom";
center.lengthMode = "fit";
center.alignment = "center";
center.height = 48;

var tasks = center.addWidget("org.kde.plasma.icontasks");
tasks.writeConfig(
    "launchers",
    [
        "applications:org.kde.dolphin.desktop",
        "applications:org.kde.konsole.desktop",
        "applications:helium-browser.desktop"
    ].join(";")
);

center.locked = true;

// Right: system tray and clock.
var right = new Panel;
right.location = "bottom";
right.lengthMode = "fit";
right.alignment = "right";
right.height = 48;
right.addWidget("org.kde.plasma.systemtray");
right.addWidget("org.kde.plasma.digitalclock");
right.locked = true;
EOF

# First-login configuration.
sudo tee /usr/local/bin/arch-kde-first-login >/dev/null <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

MARKER="$HOME/.config/arch-kde-setup-done"
SCRIPT="/usr/local/share/arch-kde-setup/panel-layout.js"

[[ -e "$MARKER" ]] && exit 0

for _ in $(seq 1 60); do
    if qdbus6 org.kde.plasmashell /PlasmaShell \
        org.kde.PlasmaShell.evaluateScript \
        "$(cat "$SCRIPT")" >/dev/null 2>&1; then

        mkdir -p "$(dirname "$MARKER")"
        touch "$MARKER"

        plasma-apply-colorscheme BreezeDark || true

        rm -f "$HOME/.config/autostart/arch-kde-first-login.desktop"
        exit 0
    fi

    sleep 2
done

exit 1
EOF

sudo chmod 755 /usr/local/bin/arch-kde-first-login

cat > "$HOME/.config/autostart/arch-kde-first-login.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Initial KDE Configuration
Exec=/usr/local/bin/arch-kde-first-login
Terminal=false
X-KDE-autostart-phase=2
EOF

# Create user directories.
xdg-user-dirs-update

# Remove temporary build files.
rm -rf -- "$BUILD_DIR"
BUILD_DIR=""

# Reboot.
sudo reboot
