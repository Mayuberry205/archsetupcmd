#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# Arch Linux KDE Plasma Setup
# ==========================================

if [[ $EUID -eq 0 ]]; then
    echo "rootではなく通常ユーザーで実行してください。"
    exit 1
fi

for cmd in sudo pacman; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "必要なコマンドがありません: $cmd"
        exit 1
    }
done

if ! grep -q '^ID=arch$' /etc/os-release; then
    echo "Arch Linux以外では実行できません。"
    exit 1
fi

echo "sudo認証を行います..."
sudo -v

# sudo認証を維持
while true; do
    sudo -n true
    sleep 50
done 2>/dev/null &
SUDO_KEEPALIVE_PID=$!

YAY_BUILD_DIR=""

cleanup() {
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true

    if [[ -n "$YAY_BUILD_DIR" && -d "$YAY_BUILD_DIR" ]]; then
        rm -rf "$YAY_BUILD_DIR"
    fi
}
trap cleanup EXIT

# ==========================================
# パッケージインストール
# ==========================================

echo "パッケージをインストールしています..."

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

# ==========================================
# サービス有効化
# ==========================================

echo "サービスを設定しています..."

sudo systemctl enable NetworkManager.service
sudo systemctl enable bluetooth.service
sudo systemctl enable plasmalogin.service
sudo systemctl set-default graphical.target

# ==========================================
# Flatpak / Flathub
# ==========================================

echo "Flathubを設定しています..."

sudo flatpak remote-add --if-not-exists flathub \
    https://flathub.org/repo/flathub.flatpakrepo

# ==========================================
# AUR Helper: yay
# ==========================================

echo "yayをインストールしています..."

YAY_BUILD_DIR="$(mktemp -d)"

git clone https://aur.archlinux.org/yay.git "$YAY_BUILD_DIR/yay"

(
    cd "$YAY_BUILD_DIR/yay"
    makepkg -si --noconfirm
)

command -v yay >/dev/null 2>&1 || {
    echo "yayのインストールに失敗しました。"
    exit 1
}

# ==========================================
# Helium Browser
# ==========================================

echo "Helium Browserをインストールしています..."

yay -S --needed --noconfirm helium-browser-bin

# ==========================================
# アプリケーションメニュー非表示設定
# ==========================================

echo "不要なアプリケーションをメニューから非表示にしています..."

mkdir -p "$HOME/.local/share/applications"

HIDE_APPS=(
    "org.fcitx.fcitx5-migrator.desktop"
    "lstopo.desktop"
    "assistant.desktop"
    "qdbusviewer.desktop"
    "linguist.desktop"
    "qv4l2.desktop"
    "qvidcap.desktop"
    "designer.desktop"
    "vkCube.desktop"
    "vkCubepp.desktop"
    "kbd-layout-viewer5.desktop"
    "org.kde.kinfocenter.desktop"
    "org.kde.kmenuedit.desktop"
    "org.kde.plasma.emojier.desktop"
)

for name in "${HIDE_APPS[@]}"; do
    if [[ -f "/usr/share/applications/$name" ]]; then
        cat > "$HOME/.local/share/applications/$name" <<'EOF'
[Desktop Entry]
Type=Application
NoDisplay=true
EOF
        echo "非表示設定: $name"
    else
        echo "対象ファイルなし: $name"
    fi
done

kbuildsycoca6 --noincremental

# ==========================================
# Fcitx5 Wayland設定
# ==========================================

echo "Fcitx5を設定しています..."

mkdir -p "$HOME/.config"

kwriteconfig6 --file "$HOME/.config/kwinrc" \
    --group Wayland --key InputMethod \
    /usr/share/applications/fcitx5-wayland-launcher.desktop

mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

# ==========================================
# KDE初回ログイン設定
# ==========================================

mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/64pzlinux-first-login.sh" <<'SCRIPT'
#!/usr/bin/env bash

CONFIG="$HOME/.config"

# Breeze Dark
lookandfeeltool -a org.kde.breezedark.desktop >/dev/null 2>&1 || true

# KWin: Shake Cursor無効化
kwriteconfig6 --file "$CONFIG/kwinrc" \
    --group Plugins --key shakecursorEnabled false

# 自動画面ロック無効化
kwriteconfig6 --file "$CONFIG/kscreenlockerrc" \
    --group Daemon --key Autolock false

kwriteconfig6 --file "$CONFIG/kscreenlockerrc" \
    --group Daemon --key Timeout 0

# デスクトップ背景を黒に設定
SCRIPT

chmod +x "$HOME/.config/64pzlinux-first-login.sh"

cat > "$HOME/.config/autostart/64pzlinux-first-login.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=64pzLinux First Login Setup
Exec=$HOME/.config/64pzlinux-first-login.sh
X-KDE-autostart-phase=2
EOF

# ==========================================
# ユーザーディレクトリ
# ==========================================

xdg-user-dirs-update

# ==========================================
# 完了
# ==========================================

echo "セットアップが完了しました。再起動します..."

sudo reboot
