#!/usr/bin/bash
set -Eeuo pipefail

if [[ $EUID -eq 0 ]]; then
    echo "rootではなく通常ユーザーで実行してください。"
    exit 1
fi

for cmd in sudo pacman git; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "必要なコマンドがありません: $cmd"
        exit 1
    }
done

if ! grep -q '^ID=arch$' /etc/os-release; then
    echo "Arch Linux以外では実行できません。"
    exit 1
fi

sudo -v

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
    kscreen \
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

sudo systemctl enable NetworkManager.service
sudo systemctl enable bluetooth.service
sudo systemctl enable plasmalogin.service
sudo systemctl set-default graphical.target

sudo flatpak remote-add --if-not-exists flathub \
    https://flathub.org/repo/flathub.flatpakrepo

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

yay -S --needed --noconfirm helium-browser-bin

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

mkdir -p "$HOME/.config"

kwriteconfig6 \
    --file "$HOME/.config/kwinrc" \
    --group Wayland \
    --key InputMethod \
    /usr/share/applications/fcitx5-wayland-launcher.desktop

mkdir -p "$HOME/.config/autostart"

cat > "$HOME/.config/autostart/org.fcitx.Fcitx5.desktop" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

PLM_CONFIG_DIR="/var/lib/plasmalogin/.config"
PLM_DEFAULTS_DIR="$PLM_CONFIG_DIR/kdedefaults"

sudo install -d \
    -o plasmalogin \
    -g plasmalogin \
    "$PLM_CONFIG_DIR" \
    "$PLM_DEFAULTS_DIR"

for config_file in \
    "$PLM_CONFIG_DIR/kdeglobals" \
    "$PLM_DEFAULTS_DIR/kdeglobals"
do
    sudo -u plasmalogin kwriteconfig6 \
        --file "$config_file" \
        --group General \
        --key ColorScheme \
        BreezeDark

    sudo -u plasmalogin kwriteconfig6 \
        --file "$config_file" \
        --group KDE \
        --key widgetStyle \
        Breeze

    sudo -u plasmalogin kwriteconfig6 \
        --file "$config_file" \
        --group Icons \
        --key Theme \
        breeze

    sudo chown plasmalogin:plasmalogin "$config_file"
done

for config_file in \
    "$PLM_CONFIG_DIR/kdeglobals" \
    "$PLM_DEFAULTS_DIR/kdeglobals"
do
    if ! sudo grep -q '^ColorScheme=BreezeDark$' "$config_file"; then
        echo "PLMのダークモード設定に失敗しました。"
        exit 1
    fi
done

sudo install -d /etc/plasmalogin.conf.d

sudo tee /etc/plasmalogin.conf.d/64pzlinux.conf > /dev/null <<'EOF'
[Greeter]
WallpaperPluginId=org.kde.color

[Greeter][Wallpaper][org.kde.color][General]
Color=#000000
EOF

CONFIG_DIR="$HOME/.config/64pzlinux"
AUTOSTART_DIR="$HOME/.config/autostart"

mkdir -p "$CONFIG_DIR" "$AUTOSTART_DIR"

cat > "$CONFIG_DIR/panel-layout.js" <<'JAVASCRIPT'

for (const p of panels()) {
    p.remove();
}

var panel = new Panel;

panel.location = "bottom";
panel.lengthMode = "fill";
panel.alignment = "center";
panel.height = 48;
panel.hiding = "autohide";

if (typeof panel.floating !== "undefined") {
    panel.floating = false;
}

var kickoff = panel.addWidget("org.kde.plasma.kickoff");

kickoff.currentConfigGroup = ["General"];
kickoff.writeConfig("favorites", []);
kickoff.writeConfig("favoritesPortedToKAstats", false);
kickoff.reloadConfig();

var spacerLeft = panel.addWidget("org.kde.plasma.panelspacer");

spacerLeft.currentConfigGroup = ["General"];
spacerLeft.writeConfig("expanding", "true");
spacerLeft.reloadConfig();

var tasks = panel.addWidget("org.kde.plasma.icontasks");

tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", []);
tasks.reloadConfig();

var spacerRight = panel.addWidget("org.kde.plasma.panelspacer");

spacerRight.currentConfigGroup = ["General"];
spacerRight.writeConfig("expanding", "true");
spacerRight.reloadConfig();

panel.addWidget("org.kde.plasma.systemtray");

var clock = panel.addWidget("org.kde.plasma.digitalclock");

clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("showSeconds", 2);
clock.reloadConfig();

panel.locked = true;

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

cat > "$CONFIG_DIR/first-login.sh" <<'SCRIPT'
#!/usr/bin/bash

set -Eeuo pipefail

CONFIG_DIR="$HOME/.config/64pzlinux"
AUTOSTART_FILE="$HOME/.config/autostart/64pzlinux-first-login.desktop"

PLASMA_READY=false

for i in {1..60}; do
    if qdbus6 org.kde.plasmashell \
        /PlasmaShell \
        org.kde.PlasmaShell.evaluateScript \
        'print("64pzLinux ready")' >/dev/null 2>&1; then

        PLASMA_READY=true
        break
    fi

    sleep 1
done

if [[ "$PLASMA_READY" != true ]]; then
    echo "Plasma Shellの起動を確認できませんでした。"
    exit 1
fi

plasma-apply-colorscheme BreezeDark

qdbus6 org.kde.plasmashell \
    /PlasmaShell \
    org.kde.PlasmaShell.evaluateScript \
    "$(cat "$CONFIG_DIR/panel-layout.js")"

kwriteconfig6 \
    --file "$HOME/.config/kwinrc" \
    --group Plugins \
    --key shakecursorEnabled \
    false

kwriteconfig6 \
    --file "$HOME/.config/kscreenlockerrc" \
    --group Daemon \
    --key Autolock \
    false

kwriteconfig6 \
    --file "$HOME/.config/kscreenlockerrc" \
    --group Daemon \
    --key Timeout \
    0

kbuildsycoca6 --noincremental

rm -f "$AUTOSTART_FILE"

SCRIPT

chmod +x "$CONFIG_DIR/first-login.sh"

cat > "$AUTOSTART_DIR/64pzlinux-first-login.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=64pzLinux First Login Setup
Exec=/usr/bin/bash "$CONFIG_DIR/first-login.sh"
X-KDE-autostart-phase=2
EOF

xdg-user-dirs-update

sudo reboot
