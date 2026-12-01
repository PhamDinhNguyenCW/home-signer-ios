# Build app Home Signer bằng xtool (Windows + WSL, không cần Mac)

Tài liệu cho phiên làm việc khác: cách build app iOS **Home Signer** trên laptop Windows bằng **xtool**, rồi
đẩy lên server **Dell** để ký bằng Apple ID và **Dell tự cài vào iPhone** qua Wi-Fi nhà.

## Môi trường đã cài sẵn trên laptop HP

| Thành phần | Giá trị |
|---|---|
| WSL distro | `Ubuntu-24.04`, nằm ở `E:\WSL\Ubuntu` (chạy bằng user `root`) |
| Swift | 6.4.3 (cài qua `swiftly`, env nạp trong `bash -l`) |
| xtool | `/usr/local/bin/xtool` (AppImage) |
| Xcode SDK | `xtool setup` đã giải nén `E:\Xcode\Xcode_27.1.xip` → SDK `iPhoneOS27.1` |
| Gói thêm | `zip`, `libfuse2t64`, `usbmuxd`, `libimobiledevice-utils` |

Kiểm tra nhanh:
```powershell
wsl -d Ubuntu-24.04 -u root -- bash -lc "swift --version; xtool --help | head -1; swift sdk list"
```

## Mã nguồn

- Repo app: https://github.com/PhamDinhNguyenCW/home-signer-ios (công khai)
- File dùng cho xtool:
  - `Package.swift`: Swift Package, target `HomeSigner`, mã nguồn ở `Sources/`, iOS 17, Swift 5 mode
  - `xtool.yml`: bundleID `com.homesigner.app`, `infoPath: xtool-Info.plist`, icon PNG ở `XtoolResources/`
  - `xtool-Info.plist`: khai báo bổ sung (tên hiển thị, icon, mở file .ipa, chạy nền, ATS)
  - `scripts/build-xtool.sh`: build và (tuỳ chọn) đẩy lên Dell
- `project.yml` + `.github/workflows/build.yml`: cách build cũ bằng XcodeGen trên GitHub Actions (dự phòng)

Lưu ý của xtool:
- **Không biên dịch asset catalog** (`Resources/Assets.xcassets` chỉ dùng cho GitHub). Icon phải là PNG thật:
  `AppIcon60x60@2x.png` (120×120) và `@3x` (180×180), khai báo qua `CFBundleIcons` trong `xtool-Info.plist`.
- Mọi khoá Info.plist riêng phải đặt trong `xtool-Info.plist`; xtool gộp đè lên Info.plist tự sinh.
- Đổi phiên bản: sửa `CFBundleShortVersionString` trong `xtool-Info.plist`.

## Build

```powershell
wsl -d Ubuntu-24.04 -u root -- bash -l "/mnt/c/<đường-dẫn-repo>/home-signer-ios/scripts/build-xtool.sh"
```
Kết quả: `~/hs/xtool/HomeSigner.ipa` trong WSL (khoảng 1 MB, chưa ký), mất khoảng 12 giây.

## Build + đưa lên iPhone (qua Dell)

```powershell
wsl -d Ubuntu-24.04 -u root -- bash -l "/mnt/c/<đường-dẫn-repo>/home-signer-ios/scripts/build-xtool.sh" --deploy
```
Script tải IPA lên `https://192.168.1.252:8443` (API chia khúc). Dell đăng nhập Apple, lấy profile 7 ngày, ký bằng
`zsign`, rồi **tự cài vào iPhone** đã ghép đôi (qua Wi-Fi nhà). Tiến trình hiện trên Trang chủ của app.

Đổi server hoặc tài khoản: `HS_SERVER=https://... HS_ACCOUNT=<id> bash scripts/build-xtool.sh --deploy`.

## Server Dell (tham khảo)

- Máy: Dell Inspiron 1464, Debian, `192.168.1.252`, user `nguyen`, mã server ở `~/home-signer`
  (Docker: `signer` + `caddy`). SSH từ laptop: `ssh -i ~/.ssh/dell1464_ed25519 nguyen@192.168.1.252`
- API chính: `GET /api/status`, `POST /api/uploads` → `PUT /api/uploads/<id>?offset=` → `POST /api/uploads/<id>/finish`,
  `POST /api/apps/<id>/install|renew`, `DELETE /api/apps/<id>` (gỡ luôn khỏi iPhone),
  `POST /api/accounts/login` (+ `/code` cho 2FA), `DELETE /api/accounts/<id>`.
- Giới hạn Apple ID miễn phí: 3 app mỗi tài khoản, profile 7 ngày; Dell tự gia hạn khi còn dưới 48 giờ
  và tự cài khi iPhone ở Wi-Fi nhà (thử lại mỗi 10 phút).
