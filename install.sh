
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# 64pzLinux - Arch KDE Setup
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
# Flathub
# ==========================================

echo "Flathubを設定しています..."

sudo flatpak remote-add --if-not-exists flathub \
    https://flathub.org/repo/flathub.flatpakrepo

# ==========================================
# yay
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

echo "不要なアプリケーションを非表示にしています..."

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

# Vulkan Cubeは実際のファイル名を検索して非表示化
while IFS= read -r -d '' file; do
    name="$(basename "$file")"

    cat > "$HOME/.local/share/applications/$name" <<'EOF'
[Desktop Entry]
Type=Application
NoDisplay=true
EOF

    echo "Vulkan非表示設定: $name"
done < <(
    find /usr/share/applications \
        -maxdepth 1 -type f \
        -iname '*vkcube*.desktop' -print0
)

kbuildsycoca6 --noincremental

# ==========================================
# Fcitx5 Wayland設定
# ==========================================

echo "Fcitx5を設定しています..."

mkdir -p "$HOME/.config"

kwriteconfig6 --file "$HOME/.config/kwinrc" \
    --group Wayland \
    --key InputMethod \
    /usr/share/applications/fcitx5-wayland-launcher.desktop

mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

# ==========================================
# Plasma Login Manager ダーク設定
# ==========================================

echo "ログイン画面をダーク設定にしています..."

PLM_CONFIG_DIR="/var/lib/plasmalogin/.config/kdedefaults"

sudo install -d \
    -o plasmalogin \
    -g plasmalogin \
    "$PLM_CONFIG_DIR"

# Breeze Darkを設定
sudo -u plasmalogin kwriteconfig6 \
    --file "$PLM_CONFIG_DIR/kdeglobals" \
    --group General \
    --key ColorScheme \
    BreezeDark

# ウィジェットスタイル
sudo -u plasmalogin kwriteconfig6 \
    --file "$PLM_CONFIG_DIR/kdeglobals" \
    --group KDE \
    --key widgetStyle \
    Breeze

# アイコンテーマ
sudo -u plasmalogin kwriteconfig6 \
    --file "$PLM_CONFIG_DIR/kdeglobals" \
    --group Icons \
    --key Theme \
    breeze

# BreezeDarkが正しく書き込まれたか確認
if ! sudo grep -q '^ColorScheme=BreezeDark$' \
    "$PLM_CONFIG_DIR/kdeglobals"; then
    echo "PLMのダークモード設定に失敗しました。"
    exit 1
fi

echo "PLM ColorScheme: BreezeDark"

# ==========================================
# KDE 初回ログイン設定
# ==========================================

echo "KDE初回ログイン設定を準備しています..."

CONFIG_DIR="$HOME/.config/64pzlinux"
AUTOSTART_DIR="$HOME/.config/autostart"

mkdir -p "$CONFIG_DIR" "$AUTOSTART_DIR"

# ------------------------------------------
# パネルレイアウト
# ------------------------------------------

cat > "$CONFIG_DIR/panel-layout.js" <<'JAVASCRIPT'
// 既存パネルを削除
for (const p of panels()) {
    p.remove();
}

// 新しいパネルを作成
var panel = new Panel;

panel.location = "bottom";
panel.lengthMode = "fill";
panel.alignment = "center";
panel.height = 48;
panel.hiding = "autohide";

// フローティングを無効化
if (typeof panel.floating !== "undefined") {
    panel.floating = false;
}

// スタートメニュー
var kickoff = panel.addWidget("org.kde.plasma.kickoff");
kickoff.currentConfigGroup = ["General"];
kickoff.writeConfig("favorites", []);
kickoff.writeConfig("favoritesPortedToKAstats", false);
kickoff.reloadConfig();

// 左側の伸縮スペーサー
var spacerLeft = panel.addWidget("org.kde.plasma.panelspacer");
spacerLeft.currentConfigGroup = ["General"];
spacerLeft.writeConfig("expanding", "true");
spacerLeft.reloadConfig();

// タスクマネージャー
var tasks = panel.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", []);
tasks.reloadConfig();

// 右側の伸縮スペーサー
var spacerRight = panel.addWidget("org.kde.plasma.panelspacer");
spacerRight.currentConfigGroup = ["General"];
spacerRight.writeConfig("expanding", "true");
spacerRight.reloadConfig();

// システムトレイ
panel.addWidget("org.kde.plasma.systemtray");

// デジタル時計
var clock = panel.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("showSeconds", 2);
clock.reloadConfig();

panel.locked = true;

// デスクトップ背景を黒に設定
for (const desktop of desktops()) {
    desktop.wallpaperPlugin = "org.kde.color";
    desktop.currentConfigGroup = [
        "Wallpaper",
        "org.kde.color",
        "General"
    ];
    desktop.writeConfig("Color", "#000000");
    desktop.reloadConfig();
}
JAVASCRIPT

# ------------------------------------------
# 初回ログイン時の実行スクリプト
# ------------------------------------------

cat > "$CONFIG_DIR/first-login.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -Eeuo pipefail

CONFIG_DIR="$HOME/.config/64pzlinux"
AUTOSTART_FILE="$HOME/.config/autostart/64pzlinux-first-login.desktop"

# Plasma Shellの起動を待つ
for i in {1..30}; do
    if qdbus6 org.kde.plasmashell \
        /PlasmaShell \
        org.kde.PlasmaShell.evaluateScript \
        "" >/dev/null 2>&1; then
        break
    fi
    sleep 1
done

# パネル・デスクトップ設定を適用
qdbus6 org.kde.plasmashell \
    /PlasmaShell \
    org.kde.PlasmaShell.evaluateScript \
    "$(cat "$CONFIG_DIR/panel-layout.js")"

# Breeze Darkを適用
plasma-apply-colorscheme BreezeDark

# Shake Cursorを無効化
kwriteconfig6 --file "$HOME/.config/kwinrc" \
    --group Plugins \
    --key shakecursorEnabled false

# 自動画面ロックを無効化
kwriteconfig6 --file "$HOME/.config/kscreenlockerrc" \
    --group Daemon \
    --key Autolock false

kwriteconfig6 --file "$HOME/.config/kscreenlockerrc" \
    --group Daemon \
    --key Timeout 0

# アプリケーション情報を再構築
kbuildsycoca6 --noincremental

# 初回設定完了後は自動実行を解除
rm -f "$AUTOSTART_FILE"
SCRIPT

chmod +x "$CONFIG_DIR/first-login.sh"

cat > "$AUTOSTART_DIR/64pzlinux-first-login.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=64pzLinux First Login Setup
Exec=$CONFIG_DIR/first-login.sh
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
