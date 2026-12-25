
#!/usr/bin/env bash
set -Eeuo pipefail

CONFIG_URL="https://raw.githubusercontent.com/Mayuberry205/archsetupcmd/main/archinstall.json"
WORKDIR="/run/64pzlinux-installer"
CONFIG_FILE="$WORKDIR/archinstall.json"
CREDS_FILE="$WORKDIR/user_credentials.json"

mkdir -p "$WORKDIR"
chmod 700 "$WORKDIR"

cleanup() {
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

error() {
    echo
    echo "[ERROR] $1"
    echo "インストールを中止しました。"
    exit 1
}

[[ $EUID -eq 0 ]] || error "root権限で実行してください。"

for cmd in lsblk wipefs curl python iwctl ip; do
    command -v "$cmd" >/dev/null 2>&1 ||
        error "$cmd が見つかりません。"
done

echo "================================"
echo "       64pzLinux Installer"
echo "================================"
echo

# 1. ディスク一覧
echo "インストール先ディスクを選択してください。"
echo

mapfile -t DISKS < <(
    lsblk -dpnro NAME,SIZE,MODEL,TYPE |
    awk '$4 == "disk" {print $1}'
)

((${#DISKS[@]} > 0)) || error "ディスクが見つかりません。"

for i in "${!DISKS[@]}"; do
    lsblk -dnro NAME,SIZE,MODEL "${DISKS[$i]}" |
        awk -v n="$((i+1))" '{printf "%d) /dev/%s  %s  %s\n", n, $1, $2, $3}'
done

echo
read -rp "番号を入力: " DISK_INDEX

[[ "$DISK_INDEX" =~ ^[0-9]+$ ]] ||
    error "不正な番号です。"

((DISK_INDEX >= 1 && DISK_INDEX <= ${#DISKS[@]})) ||
    error "選択範囲外です。"

TARGET_DISK="${DISKS[$((DISK_INDEX-1))]}"

echo
echo "選択されたディスク:"
lsblk -d -o NAME,SIZE,MODEL,SERIAL "$TARGET_DISK"
echo

# 2. 消去確認
echo "警告: このディスクのパーティション情報を消去します。"
read -rp "本当に続行しますか？ (yes と入力): " CONFIRM

[[ "$CONFIRM" == "yes" ]] ||
    error "キャンセルされました。"

# 3. wipefs
echo
echo "ディスクを初期化しています..."
wipefs -af "$TARGET_DISK" ||
    error "wipefs に失敗しました。"

# 4. インターネット確認
internet_ok() {
    curl -fsSI --max-time 5 https://raw.githubusercontent.com/ \
        >/dev/null 2>&1
}

if ! internet_ok; then
    echo
    echo "インターネットに接続されていません。"

    mapfile -t WIFI_DEVICES < <(
        ip -o link show |
        awk -F': ' '{sub(/@.*/, "", $2); if ($2 ~ /^(wlan|wlp|wlx)/) print $2}'
    )

    if ((${#WIFI_DEVICES[@]} == 0)); then
        echo "Wi-Fiデバイスが見当たりません。有線接続を試して下さい。"
        exit 1
    fi

    echo
    echo "Wi-Fiデバイス:"
    for i in "${!WIFI_DEVICES[@]}"; do
        echo "$((i+1))) ${WIFI_DEVICES[$i]}"
    done

    read -rp "使用するWi-Fiデバイスの番号: " WIFI_INDEX

    [[ "$WIFI_INDEX" =~ ^[0-9]+$ ]] ||
        error "不正な番号です。"

    ((WIFI_INDEX >= 1 && WIFI_INDEX <= ${#WIFI_DEVICES[@]})) ||
        error "選択範囲外です。"

    WIFI_DEVICE="${WIFI_DEVICES[$((WIFI_INDEX-1))]}"

    rfkill unblock wifi 2>/dev/null || true
    systemctl start iwd.service ||
        error "iwdを起動できません。"

    iwctl station "$WIFI_DEVICE" scan ||
        error "Wi-Fiスキャンに失敗しました。"

    sleep 3

    echo
    echo "利用可能なWi-Fi:"
    iwctl station "$WIFI_DEVICE" get-networks

    echo
    echo "SSIDを入力してください。"
    echo "手動入力する場合もSSIDをそのまま入力します。"
    read -rp "SSID: " WIFI_SSID

    [[ -n "$WIFI_SSID" ]] || error "SSIDが空です。"

    echo
    echo "Wi-Fiパスワードを入力してください。"
    echo "パスワード入力後、iwctlで接続します。"

    iwctl station "$WIFI_DEVICE" connect "$WIFI_SSID" ||
        error "Wi-Fi接続に失敗しました。"

    echo "接続を確認しています..."
    for i in {1..15}; do
        internet_ok && break
        sleep 2
    done

    internet_ok || error "インターネットに接続できません。"
fi

echo
echo "インターネット接続を確認しました。"

# 7. ユーザー名
echo
while true; do
    read -rp "ユーザー名: " USERNAME

    [[ "$USERNAME" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] ||
        {
            echo "ユーザー名の形式が正しくありません。"
            continue
        }
    break
done

# 8. パスワード
while true; do
    read -rsp "パスワード: " PASSWORD
    echo
    read -rsp "パスワード（確認）: " PASSWORD2
    echo

    [[ -n "$PASSWORD" ]] || {
        echo "パスワードを空にはできません。"
        continue
    }

    [[ "$PASSWORD" == "$PASSWORD2" ]] && break
    echo "パスワードが一致しません。"
done

# 9. GitHubから設定JSONを取得
echo
echo "Archinstall設定を取得しています..."

curl -fL --retry 3 "$CONFIG_URL" -o "$CONFIG_FILE" ||
    error "GitHubから設定JSONを取得できません。"

# JSONを検証し、選択ディスクに合わせる
python - "$CONFIG_FILE" "$TARGET_DISK" <<'PY'
import json
import subprocess
import sys

path, disk = sys.argv[1], sys.argv[2]

with open(path, encoding="utf-8") as f:
    config = json.load(f)

mods = config["disk_config"]["device_modifications"]

if len(mods) != 1:
    raise SystemExit("ディスク設定が想定と異なります")

mod = mods[0]
mod["device"] = disk

parts = mod["partitions"]
if len(parts) != 2:
    raise SystemExit("パーティション構成が想定と異なります")

# 選択ディスクの容量に合わせてルート領域を調整
size = int(subprocess.check_output(
    ["blockdev", "--getsize64", disk], text=True
).strip())

start = int(parts[1]["start"]["value"])
root_size = size - start - 1024 * 1024

if root_size <= 0:
    raise SystemExit("ディスク容量が不足しています")

parts[1]["size"]["value"] = root_size

with open(path, "w", encoding="utf-8") as f:
    json.dump(config, f, ensure_ascii=False, indent=2)
PY

# 10. 認証情報JSONを生成
python - "$CREDS_FILE" "$USERNAME" "$PASSWORD" <<'PY'
import json
import sys

path, username, password = sys.argv[1:]

# Archinstallの機密情報用キーを使用
data = {
    "!users": [
        {
            "username": username,
            "!password": password,
            "sudo": True
        }
    ]
}

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f)

PY

chmod 600 "$CREDS_FILE"
unset PASSWORD PASSWORD2

# 11. Archinstall
echo
echo "================================"
echo "Archinstallを開始します。"
echo "================================"

archinstall \
    --config "$CONFIG_FILE" \
    --creds "$CREDS_FILE" ||
    error "Archinstallに失敗しました。"

# 12. 再起動
echo
echo "インストールが完了しました。"
echo "10秒後に再起動します。"

sleep 10
reboot
