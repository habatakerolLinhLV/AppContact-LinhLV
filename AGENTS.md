---
description: Quy trình 3 bước trước khi code, triết lý thiết kế tối giản 1 chạm cho tất cả, chuẩn Apple iOS/macOS 120Hz và đăng nhập 1 chạm cho AppContact.
---

# AppContact — Quy tắc làm việc & Tiêu chuẩn kỹ thuật

## 1. Quy trình 3 bước bắt buộc trước khi code hoặc phát hành
Trước mọi thao tác sửa mã nguồn hoặc đóng gói phát hành, luôn thực hiện đủ 3 bước:
1. **Phân tích ý hiểu & nội dung**: Tóm tắt chính xác yêu cầu và bối cảnh kỹ thuật.
2. **Đưa giải pháp xử lý & Prompt chuẩn**: Nêu rõ hướng xử lý, file ảnh hưởng và prompt kỹ thuật tương ứng.
3. **Hỏi xác nhận trước khi code**: Chỉ triển khai mã nguồn sau khi người dùng xác nhận các vấn đề cần chốt.

## 2. Chuẩn giao diện 100% Apple iOS & macOS (Sáng / Tối) + OTT tinh tế
- **Triết lý tối giản & 1 chạm cho tất cả**:
  - Mọi thao tác chính của người dùng (**Gọi điện, Nhắn Zalo, Nhắn WhatsApp, Đăng nhập, Đồng bộ, Kiểm tra/Cài cập nhật, Đổi Sáng/Tối, Ghim VIP, Sao chép SĐT**) đều phải thực hiện được trong **tối đa 1 chạm** — loại bỏ các bước xác nhận thừa hoặc menu lồng nhiều lớp.
  - **Tối giản tuyệt đối**: Mỗi màn hình chỉ hiển thị đúng thông tin cần thiết, đủ khoảng thở, không chữ thừa, không nút màu mè rối mắt; mọi tùy chọn kỹ thuật/nâng cao phải ẩn gọn (Progressive Disclosure) để người dùng cơ bản dùng được ngay không cần học.
- Giữ phong cách tối giản Apple Contacts (Light `#F2F2F7` / Dark `#000000`, xanh hệ thống `#007AFF` / `#0A84FF`).
- Khi chỉnh sửa giao diện lớn, tạo bản xem trước HTML tương tác trước khi đưa vào Flutter.
- Biểu tượng gọi nhanh trên danh sách và thẻ chi tiết dùng 3 nút kính mờ dịu mắt với nhận diện đặc trưng không gây nhầm lẫn:
  - **Điện thoại**: Ống nghe SF Symbols xanh Apple (`tel:`).
  - **Zalo**: Bong bóng có chữ `Zalo` xanh `#0068FF` (trên Android ưu tiên ép mở app `com.zing.zalo` kèm sao chép SĐT dự phòng).
  - **WhatsApp**: Bong bóng chứa ống nghe xanh `#25D366` (ưu tiên `whatsapp://send?phone=84...`).

## 3. Hiệu năng 120Hz & Dung lượng siêu nhẹ (~19 MB)
- **Không** đặt `BackdropFilter` đè lên danh sách cuộn (`CustomScrollView` / `ListView`).
- Luôn dùng danh sách ảo hóa phẳng 1D (`SliverList.builder` từng dòng độc lập với chiều cao cố định), **không** gom tất cả liên hệ cùng chữ cái (như họ `Nguyễn`) vào một `Column` duy nhất.
- Tính sẵn khóa tìm kiếm không dấu, viết tắt chữ cái đầu (`nmq`) và 4 số cuối SĐT trong `Isolate` nền.
- Luôn build Android release với R8 shrinking + `--split-per-abi --obfuscate` để giữ bản `arm64-v8a` dưới 20 MB.

## 4. Đăng nhập 1 chạm tin cậy cho người dùng cơ bản
- Nhúng sẵn Google & Microsoft Client ID tại `lib/core/config/app_oauth_defaults.dart` (hoặc qua `--dart-define`); ẩn hoàn toàn các trường cấu hình kỹ thuật vào mục "Cài đặt nhà phát triển".
- Mở luồng OAuth 2.0 + PKCE bằng trình duyệt tin cậy trong app (`LaunchMode.inAppBrowserView`) hỗ trợ Mật khẩu + 2FA/MFA, lưu `refresh_token` tự gia hạn và tự đóng cửa sổ sau khi đăng nhập xong.
