#!/bin/bash
# Build Home Signer bằng xtool trong WSL rồi (tuỳ chọn) đẩy lên server Dell để ký + tự cài vào iPhone.
#
# Dùng (trong WSL Ubuntu, user root):
#   bash scripts/build-xtool.sh                 # chỉ build, ra file ~/hs/xtool/HomeSigner.ipa
#   bash scripts/build-xtool.sh --deploy        # build + tải lên Dell (Dell ký rồi tự cài vào iPhone)
#
# Biến môi trường (tuỳ chọn):
#   HS_SERVER   địa chỉ server (mặc định https://192.168.1.252:8443)
#   HS_ACCOUNT  id tài khoản iCloud trên server (mặc định: tài khoản đầu tiên)
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$HOME/hs"
SERVER="${HS_SERVER:-https://192.168.1.252:8443}"

# 1) Chép mã nguồn vào ổ Linux (build trên /mnt/c chậm hơn nhiều)
rm -rf "$WORK" && mkdir -p "$WORK"
cp -r "$SRC"/Sources "$SRC"/XtoolResources "$SRC"/Package.swift "$SRC"/xtool.yml "$SRC"/xtool-Info.plist "$WORK"/
cd "$WORK"

# 2) Build bản release, đóng gói .ipa (chưa ký – server sẽ ký)
xtool dev build --ipa -c release
IPA="$WORK/xtool/HomeSigner.ipa"
echo "IPA: $IPA ($(du -h "$IPA" | cut -f1))"

[ "${1:-}" = "--deploy" ] || exit 0

# 3) Tải lên server (API chia khúc), server ký rồi tự cài vào iPhone
ACC="${HS_ACCOUNT:-$(curl -sk "$SERVER/api/status" | python3 -c 'import json,sys;a=json.load(sys.stdin)["accounts"];print(a[0]["id"] if a else "")')}"
[ -n "$ACC" ] || { echo "Server chưa có tài khoản iCloud nào"; exit 1; }
SIZE=$(stat -c%s "$IPA")
UP=$(curl -sk -H "Content-Type: application/json" \
     -d "{\"filename\":\"HomeSigner.ipa\",\"size\":$SIZE,\"accountId\":\"$ACC\"}" \
     "$SERVER/api/uploads" | python3 -c 'import json,sys;print(json.load(sys.stdin)["uploadId"])')
curl -sk -X PUT --data-binary @"$IPA" "$SERVER/api/uploads/$UP?offset=0" >/dev/null
curl -sk -X POST "$SERVER/api/uploads/$UP/finish"; echo
echo "Đã gửi lên Dell – theo dõi tiến trình trong app (Trang chủ)."
