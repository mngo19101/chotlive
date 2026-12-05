# ChốtLive cho Android

App Android native (Kotlin + Jetpack Compose), chuyển từ app iPhone trong `ios-native/`: cùng màn hình, cùng server, cùng tài khoản và đồng bộ dữ liệu như bản iPhone.

Khác bản iPhone:

- **Máy in:** nối được cả máy in Bluetooth LE lẫn máy chỉ có Bluetooth Classic (SPP). Máy Classic nên ghép đôi trước trong Cài đặt › Bluetooth của điện thoại.
- **Nút Back** ở màn chính đưa app xuống nền, không tắt app, để quay lại live nhanh.

## Build APK

Cần JDK 17 và Android SDK (platform 35, build-tools 35). Trên máy này đã cài sẵn ở `%LOCALAPPDATA%\chotlive-build\jdk17` và `%LOCALAPPDATA%\Android\Sdk`.

```powershell
$env:JAVA_HOME = "$env:LOCALAPPDATA\chotlive-build\jdk17"
cd android
.\gradlew.bat assembleRelease
```

File ra ở `android/app/build/outputs/apk/release/app-release.apk`.

Bản release **dừng build ngay** (không ra APK) khi:

- Thiếu `android/keystore.properties`, file đó thiếu dòng, hoặc không thấy file khoá nó trỏ tới. Xem mục [Khoá ký app](#khoá-ký-app).
- Không đếm đúng được số bản dựng. Số bản dựng (`versionCode`) là số commit của repo, nên cần build từ bản clone đầy đủ có cài `git`. Bản clone nông (`git clone --depth ...`) đếm thiếu commit: chạy `git fetch --unshallow` trước. Muốn tự đặt số thì truyền `-PbuildNumber=...` (hoặc biến môi trường `CHOTLIVE_BUILD_NUMBER`). Số này phải **lớn hơn** số của bản đang cài trên máy khách.

Hai lỗi này trước đây không báo gì mà vẫn ra APK, và APK đó không cài đè được lên app đang dùng.

Chỉ để thử build release trên máy không có khoá, truyền thêm `-PallowDebugSigning=true`. APK ra sẽ ký bằng khoá debug: **không** gửi cho khách.

### Gắn sẵn địa chỉ server

Mặc định app **không** gắn sẵn địa chỉ server, màn đăng nhập cho nhập tay. Muốn gắn sẵn, chọn một trong ba cách:

- Thêm một dòng vào `android/local.properties`. File này không đưa lên git, nên chỉ cần ghi một lần trên máy build:

  ```properties
  chotliveServerUrl=https://ten-mien-cua-ban.vn
  ```

- Truyền khi build:

  ```powershell
  .\gradlew.bat assembleRelease -PchotliveServerUrl=https://ten-mien-cua-ban.vn
  ```

- Đặt biến môi trường `CHOTLIVE_SERVER_URL`, giống bản iPhone.

Đừng ghi địa chỉ thật vào `app/build.gradle.kts` hay file nào khác nằm trên git, vì ai đọc được repo cũng sẽ thấy địa chỉ máy của bạn. Ai có file APK cũng đọc được địa chỉ gắn sẵn, nên chỉ gửi APK có gắn sẵn địa chỉ cho người bạn tin.

## Khoá ký app

APK được ký bằng `android/release-key/chotlive.p12`, mật khẩu nằm trong `android/keystore.properties`. Hai file này **không** đưa lên git.

**Hãy sao lưu cả hai file ra chỗ khác.** Mất khoá thì bản build sau không cài đè được lên app đang dùng: phải gỡ app cũ (mất dữ liệu chưa đồng bộ trên máy) rồi cài lại. Không có `keystore.properties` thì Gradle dừng build bản release, không ký bằng khoá debug nữa.

`keystore.properties` cần đủ 4 dòng (đường dẫn tính từ thư mục `android/`):

```properties
storeFile=release-key/chotlive.p12
storePassword=...
keyAlias=...
keyPassword=...
```

## Test

```powershell
.\gradlew.bat testDebugUnitTest
```

Test chạy trên JVM, không cần điện thoại: bắt giá (so với `public/js/price.js` của bản web), đồng bộ, lưu dữ liệu theo tài khoản, chọn kênh in Bluetooth.
