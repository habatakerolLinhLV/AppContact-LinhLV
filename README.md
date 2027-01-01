# AppContact — Danh bạ hợp nhất (Thiết bị + Google Workspace + Microsoft 365)

Ứng dụng Flutter đa nền tảng (**Android, iOS, macOS, Windows, Linux**) với giao diện Sáng/Tối chuẩn phong cách **macOS & iOS (Apple Contacts)**:
- **Đọc danh bạ thiết bị & iCloud**: Tự động đọc danh bạ trên Android, iOS và macOS thông qua `flutter_contacts`.
- **Đăng nhập 1 chạm tài khoản cơ quan (Domain)**: Hỗ trợ **Google Workspace** (Google People API: danh bạ cơ quan + Google cá nhân) và **Microsoft 365 / Entra ID** (Microsoft Graph API).
- **Khử trùng lặp & lưu trữ ngoại tuyến (Offline SQLite)**: Gộp thông minh theo Email/SĐT chuẩn hóa (`+84`), ưu tiên giữ phòng ban & chức vụ từ danh bạ cơ quan, tìm kiếm tiếng Việt không dấu tức thì ngay cả khi mất mạng.
- **Chế độ Sáng & Tối**: Tự động theo hệ thống hoặc chuyển đổi trực tiếp trong app.

---

## 1. Cách dùng thử ngay (Chế độ Demo)
Khi cài file `AppContact-android-release.apk` lần đầu (chưa nhập OAuth Client ID):
1. Mở **AppContact** và cấp quyền đọc danh bạ máy (nếu muốn gộp cùng danh bạ điện thoại).
2. Bấm **Đăng nhập** → chọn **Google Workspace & Gmail** hoặc **Microsoft 365 / Entra ID**.
3. App sẽ tự động nạp dữ liệu danh bạ cơ quan mẫu để bạn trải nghiệm đầy đủ giao diện Sáng/Tối, lọc phòng ban, tìm kiếm không dấu, gọi/nhắn tin/gửi mail.

---

## 2. Kết nối danh bạ cơ quan thật (Google Workspace & Microsoft 365)

### A. Tạo Google OAuth Client ID (Google Workspace / Gmail)
1. Truy cập [Google Cloud Console](https://console.cloud.google.com/) bằng tài khoản cơ quan (Google Workspace).
2. Tạo một Project mới (ví dụ: `AppContact`).
3. Vào **APIs & Services → Library**, tìm và bật **Google People API**.
4. Vào **APIs & Services → OAuth consent screen**:
   - Chọn **Internal** (nếu chỉ dùng nội bộ cơ quan — không cần Google xét duyệt).
   - Hoặc chọn **External** nếu muốn dùng cả Gmail cá nhân bên ngoài.
   - Thêm 2 quyền (Scopes):
     - `https://www.googleapis.com/auth/contacts.readonly`
     - `https://www.googleapis.com/auth/directory.readonly`
5. Vào **APIs & Services → Credentials → Create Credentials → OAuth client ID**:
   - Chọn loại **Desktop app** (hỗ trợ loopback `http://127.0.0.1:<port>/callback`).
   - Sao chép **Client ID** (dạng `xxxx.apps.googleusercontent.com`).
6. Mở **AppContact → Tài khoản → Cấu hình OAuth Client ID thực tế (Tùy chọn)**, dán Google Client ID và bấm **Lưu Client ID**, sau đó bấm **Đăng nhập**.

*(Lưu ý quản trị: Quản trị viên Google Workspace cần đảm bảo tính năng **Directory → Contact Sharing** đang được bật trong Google Admin Console.)*

### B. Tạo Microsoft Application (Client) ID (Microsoft 365 / Entra ID)
1. Truy cập [Microsoft Entra Admin Center](https://entra.microsoft.com/) → **App registrations → New registration**.
2. Đặt tên `AppContact`, chọn tài khoản tổ chức (hoặc Multitenant), thêm Redirect URI loại **Mobile and desktop applications**: `http://localhost`.
3. Vào **API permissions → Add a permission → Microsoft Graph → Delegated permissions**:
   - `User.Read`
   - `User.ReadBasic.All`
   - `Contacts.Read`
4. Sao chép **Application (client) ID** và **Directory (tenant) ID**, dán vào mục **Cấu hình OAuth Client ID thực tế** trong app.

---

## 3. Tải bản cài đặt cho Windows, macOS và iOS
- **Android**: Dùng trực tiếp file `AppContact-android-release.apk` trong thư mục Google Drive **Appcontact GG** hoặc tải từ tab **Actions** trên GitHub.
- **Windows (`.zip` chứa `.exe`) & macOS (`.zip` chứa `.app`)**: Vào tab **Actions** trên kho GitHub `app_contact` → chọn lần chạy mới nhất → tải mục **Artifacts** (`AppContact-Windows`, `AppContact-macOS`, `AppContact-Android-APK`).
- **iOS**: Mở dự án trên máy Mac có cài Xcode và chạy:
  ```bash
  flutter pub get
  flutter build ipa --release
  ```

---

## 4. Ký APK trên GitHub Actions

Vào **Settings → Secrets and variables → Actions → New repository secret** và tạo 4 secret:

| Tên | Giá trị |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | File keystore đã mã hóa base64 |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` trong `android/key.properties` |
| `ANDROID_KEY_ALIAS` | `keyAlias` |
| `ANDROID_KEY_PASSWORD` | `keyPassword` |

Mã hóa base64:

- Windows (PowerShell): `[Convert]::ToBase64String([IO.File]::ReadAllBytes("duong\dan\file.jks")) | Set-Clipboard`
- macOS: `base64 -i file.jks | pbcopy`
- Linux: `base64 -w0 file.jks`

Không commit file keystore hay `key.properties` vào repo. Giữ một bản sao lưu keystore ở nơi an toàn: mất khóa thì không phát hành được bản cập nhật cài đè.

