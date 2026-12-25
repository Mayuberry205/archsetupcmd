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

for cmd in sudo pacman; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "必要なコマンドがありません: $cmd"
        exit 1
    }
done

# sudo authentication
sudo -v

# Keep sudo authentication alive without terminal output.
(
    while sleep 45; do
        sudo -n -v
    done
) >/dev/null 2>&1 &
SUDO_KEEPALIVE_PID=$!

BUILD_DIR=""

cleanup() {
    if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
        rm -rf -- "$BUILD_DIR"
    fi

    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
}

trap cleanup EXIT

# --------------------------------------------------
# 1. Install packages.
# --------------------------------------------------

echo "[1/11] パッケージをインストールしています..."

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

# Verify git after installation.
command -v git >/dev/null 2>&1 || {
    echo "Gitのインストールに失敗しました。"
    exit 1
}

# --------------------------------------------------
# 2. Japanese locale.
# --------------------------------------------------

echo "[2/11] 日本語環境を設定しています..."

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

echo "[3/11] システムサービスを設定しています..."

sudo systemctl enable NetworkManager.service
sudo systemctl enable bluetooth.service
sudo systemctl enable plasmalogin.service
sudo systemctl set-default graphical.target

# --------------------------------------------------
# 4. Configure Flatpak.
# --------------------------------------------------

echo "[4/11] Flathubを設定しています..."

sudo flatpak remote-add --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# --------------------------------------------------
# 5. Install yay.
# --------------------------------------------------

echo "[5/11] yayをインストールしています..."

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

echo "[6/11] Helium Browserをインストールしています..."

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

echo "[7/11] Fcitx5を設定しています..."

FCITX_WAYLAND_DESKTOP="/usr/share/applications/fcitx5-wayland-launcher.desktop"

if [[ ! -f "$FCITX_WAYLAND_DESKTOP" ]]; then
    echo "Fcitx5 Wayland Launcherが見つかりません。"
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
# 8. Hide unwanted applications.
# --------------------------------------------------

echo "[8/11] 不要なアプリをメニューから非表示にしています..."

APP_OVERRIDE_DIR="$HOME/.local/share/applications"
mkdir -p "$APP_OVERRIDE_DIR"

# Match both desktop file names and localized application names.
HIDE_PATTERN='fcitx.*(migration|wizard)|移行ウィザード|lstopo|hardware.locality|qtassistant|assistant.*qt|qdbusviewer|dbus.*viewer|linguist|qv4l2|v4l2|designer|vulkan.*cube|cube.*vulkan|keyboard.*layout.*viewer|キーボードレイアウトビューアー|kinfocenter|system.*information.*center|システム情報センター|kmenuedit|menu.*editor|メニューエディタ|emoji.*selector|絵文字セレクター'

while IFS= read -r -d '' desktop; do
    filename="$(basename "$desktop")"

    if [[ "$filename" =~ $HIDE_PATTERN ]] ||
       grep -Eiq \
       "^(Name|GenericName|Comment)(\\[[^]]+\\])?=.*($HIDE_PATTERN)" \
       "$desktop"; then

        cat > "$APP_OVERRIDE_DIR/$filename" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

        echo "非表示: $filename"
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

echo "[9/11] KDEパネル設定を作成しています..."

sudo install -d /usr/local/share/arch-kde-setup
sudo install -d /usr/local/bin

sudo tee /usr/local/share/arch-kde-setup/panel-layout.js >/dev/null <<'EOF'

// Remove existing panels.
const oldPanels = panels();

for (const p of oldPanels) {
    p.remove();
}

// Create one full-width bottom panel.
var panel = new Panel;

panel.location = "bottom";
panel.lengthMode = "fill";
panel.alignment = "center";
panel.height = 48;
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

// Right: system tray.
panel.addWidget("org.kde.plasma.systemtray");

// Clock with seconds.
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

echo "KDEパネル設定に失敗しました。" >&2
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
# 11. User directories and reboot.
# --------------------------------------------------

echo "[10/11] ユーザーディレクトリを設定しています..."

xdg-user-dirs-update

echo "[11/11] セットアップ完了。再起動します..."

if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
    rm -rf -- "$BUILD_DIR"
fi

BUILD_DIR=""

sudo reboot
