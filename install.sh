```bash
#!/usr/bin/env bash
set -Eeuo pipefail

# 64pzLinux - Arch KDE Setup
# Run as a normal user.

if [[ $EUID -eq 0 ]]; then
    echo "通常ユーザーで実行してください。"
    exit 1
fi

if ! grep -q '^ID=arch$' /etc/os-release; then
    echo "Arch Linux以外では実行できません。"
    exit 1
fi

# gitはpacmanで後からインストールするため、ここでは確認しない。
for cmd in sudo pacman; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "必要なコマンドがありません: $cmd"
        exit 1
    }
done

sudo -v

BUILD_DIR=""

(
    while true; do
        sudo -n true
        sleep 45
    done
) &
SUDO_KEEPALIVE_PID=$!

cleanup() {
    if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
        rm -rf -- "$BUILD_DIR"
    fi
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
}

trap cleanup EXIT

# --------------------------------------------------
# 1. Install packages.
# --------------------------------------------------

sudo pacman -Syu --needed --noconfirm \
    git \
    base-devel \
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
    qt6-tools

# --------------------------------------------------
# 2. Japanese locale.
# --------------------------------------------------

if ! grep -q '^ja_JP.UTF-8 UTF-8$' /etc/locale.gen; then
    echo 'ja_JP.UTF-8 UTF-8' |
        sudo tee -a /etc/locale.gen >/dev/null
fi

sudo sed -i \
    's/^#ja_JP.UTF-8 UTF-8/ja_JP.UTF-8 UTF-8/' \
    /etc/locale.gen

sudo locale-gen
sudo localectl set-locale LANG=ja_JP.UTF-8

# --------------------------------------------------
# 3. Enable services.
# --------------------------------------------------

sudo systemctl enable NetworkManager.service
sudo systemctl enable bluetooth.service
sudo systemctl enable plasmalogin.service
sudo systemctl set-default graphical.target

# --------------------------------------------------
# 4. Configure Flatpak.
# --------------------------------------------------

sudo flatpak remote-add --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# --------------------------------------------------
# 5. Install yay.
# --------------------------------------------------

if ! command -v yay >/dev/null 2>&1; then
    BUILD_DIR="$(mktemp -d)"

    git clone https://aur.archlinux.org/yay.git \
        "$BUILD_DIR/yay"

    (
        cd "$BUILD_DIR/yay"
        makepkg -si --noconfirm
    )

    rm -rf -- "$BUILD_DIR"
    BUILD_DIR=""
fi

# --------------------------------------------------
# 6. Install Helium Browser.
# --------------------------------------------------

yay -S --needed --noconfirm helium-browser-bin

HELIUM_DESKTOP="$(
    find /usr/share/applications \
        -maxdepth 1 \
        -type f \
        -iname '*helium*.desktop' \
        -printf '%f\n' |
        head -n 1
)"

if [[ -z "$HELIUM_DESKTOP" ]]; then
    echo "Heliumのdesktopファイルが見つかりません。"
    exit 1
fi

# --------------------------------------------------
# 7. Configure Fcitx5 for KDE Wayland.
# --------------------------------------------------

FCITX_WAYLAND_DESKTOP="/usr/share/applications/fcitx5-wayland-launcher.desktop"

if [[ ! -f "$FCITX_WAYLAND_DESKTOP" ]]; then
    echo "Fcitx5 Wayland Launcherが見つかりません。"
    echo "パッケージのdesktopファイルを確認してください。"
    exit 1
fi

rm -f "$HOME/.config/environment.d/fcitx5.conf"
rmdir "$HOME/.config/environment.d" 2>/dev/null || true

rm -f "$HOME/.config/autostart/fcitx5.desktop"

mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Fcitx5
Hidden=true
EOF

kwriteconfig6 --file kwinrc \
    --group Wayland \
    --key VirtualKeyboardEnabled true

kwriteconfig6 --file kwinrc \
    --group Wayland \
    --key InputMethod "$FCITX_WAYLAND_DESKTOP"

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

# --------------------------------------------------
# 8. Hide unwanted applications from the start menu.
# --------------------------------------------------

APP_OVERRIDE_DIR="$HOME/.local/share/applications"
mkdir -p "$APP_OVERRIDE_DIR"

HIDE_PATTERN='^(Name(\[[^]]+\])?=).*(Fcitx5 Migration Wizard|Fcitx5.*移行ウィザード|Hardware Locality|lstopo|Qt Assistant|Qt D-Bus Viewer|Qt Linguist|Qt V4L2 test Utility|Qt V4L2 video capture Utility|Qt Widgets Designer|Vulkan Cube PP|Vulkan Cube|Keyboard Layout Viewer|キーボードレイアウトビューアー|KInfoCenter|システム情報センター|Menu Editor|メニューエディタ|Emoji Selector|絵文字セレクター)'

while IFS= read -r -d '' desktop; do
    filename="$(basename "$desktop")"

    if grep -Eiq "$HIDE_PATTERN" "$desktop"; then
        cat > "$APP_OVERRIDE_DIR/$filename" <<'EOF'
[Desktop Entry]
Hidden=true
EOF
        echo "メニューから非表示: $filename"
    fi
done < <(
    find /usr/share/applications \
        -type f \
        -name '*.desktop' \
        -print0
)

# --------------------------------------------------
# 9. Create one ChromeOS-style panel.
# --------------------------------------------------

sudo install -d /usr/local/share/arch-kde-setup
sudo install -d /usr/local/bin

sudo tee /usr/local/share/arch-kde-setup/panel-layout.js >/dev/null <<'EOF'

// Remove all existing panels.
for (const id of panelIds) {
    const p = panelById(id);
    if (p) {
        p.remove();
    }
}

// Create one full-width bottom panel.
var panel = new Panel;

panel.location = "bottom";
panel.lengthMode = "fill";
panel.alignment = "center";
panel.height = 48;
panel.floating = false;
panel.hiding = "autohide";

// Left: application launcher.
var kickoff = panel.addWidget("org.kde.plasma.kickoff");
kickoff.writeConfig("favorites", "");

// Left spacer.
var spacerLeft = panel.addWidget("org.kde.plasma.panelspacer");
spacerLeft.currentConfigGroup = ["General"];
spacerLeft.writeConfig("expanding", "true");

// Center: running applications only.
var tasks = panel.addWidget("org.kde.plasma.icontasks");
tasks.writeConfig("launchers", "");

// Right spacer.
var spacerRight = panel.addWidget("org.kde.plasma.panelspacer");
spacerRight.currentConfigGroup = ["General"];
spacerRight.writeConfig("expanding", "true");

// Right: system tray and clock.
panel.addWidget("org.kde.plasma.systemtray");

var clock = panel.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("showSeconds", 2);
clock.reloadConfig();

panel.locked = true;
EOF

# --------------------------------------------------
# 10. First-login configuration.
# --------------------------------------------------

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

        plasma-apply-colorscheme BreezeDark

        mkdir -p "$(dirname "$MARKER")"
        touch "$MARKER"

        rm -f "$HOME/.config/autostart/arch-kde-first-login.desktop"
        exit 0
    fi

    sleep 2
done

exit 1
EOF

sudo chmod 755 /usr/local/bin/arch-kde-first-login

rm -f "$HOME/.config/arch-kde-setup-done"

cat > "$HOME/.config/autostart/arch-kde-first-login.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Initial KDE Configuration
Exec=/usr/local/bin/arch-kde-first-login
Terminal=false
X-KDE-autostart-phase=2
EOF

# --------------------------------------------------
# 11. User directories.
# --------------------------------------------------

xdg-user-dirs-update

# --------------------------------------------------
# 12. Clean temporary files.
# --------------------------------------------------

if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
    rm -rf -- "$BUILD_DIR"
fi

BUILD_DIR=""

# --------------------------------------------------
# 13. Reboot.
# --------------------------------------------------

sudo reboot
```
