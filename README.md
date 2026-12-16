# CineVault — Trình Xem Phim Riêng Tư Proxy In-App (Hỗ trợ iOS 12.0 – 18+)

- **Tác giả:** Lý Trần
- **Zalo hỗ trợ:** https://zalo.me/0398029854

## Tính năng chính

1. **Tương thích rộng từ iOS 12.0 đến iOS 18+**
   - Xây dựng hoàn toàn bằng **UIKit** thuần, kèm `LaunchScreen.storyboard` và đầy đủ bộ icon `AppIcon` cho cả iPhone/iPad đời cũ chạy **iOS 12**.
2. **Đăng nhập mật khẩu OTP 6 chữ số**
   - Mã OTP được bảo mật (không hiển thị gợi ý ra giao diện); người dùng có thể đổi mã mới trong Cài đặt.
3. **Proxy riêng trong ứng dụng (Không đổi VPN/Proxy toàn điện thoại)**
   - **iOS 17.0+**: Sử dụng `WKWebsiteDataStore.proxyConfigurations` (`ProxyConfiguration`) định tuyến trực tiếp trong WebKit.
   - **iOS 12.0 – 16.x**: Tự động dùng `LegacyProxySchemeHandler` (`WKURLSchemeHandler`) + `URLSessionConfiguration.connectionProxyDictionary` định tuyến qua Proxy tĩnh **IPv4** hoặc **IPv6** (HTTP/HTTPS, SOCKS5, hỗ trợ Username/Password).
   - Hoàn toàn không đụng VPN/Proxy hệ thống, không ảnh hưởng các app khác trên máy.
4. **Giao diện doanh nghiệp hiện đại, che giấu link web**
   - Trang chủ hiển thị các thẻ **Mục ưa thích** dạng lối tắt chuyên nghiệp, **không hiển thị đường dẫn URL** ở màn hình chính hay thanh trình phát.
5. **Trình phát đa tab & Điều khiển thông minh**
   - Mỗi trang web mở trong một **Tab riêng**; hỗ trợ **đóng từng tab** hoặc **đóng tất cả các tab cùng lúc**.
   - **Chọn chế độ xem Ngang / Dọc / Tự động** (hỗ trợ cả iOS 12–15 lẫn iOS 16–18).
   - **Âm lượng tùy chỉnh**, **mặc định tắt tiếng (Muted)** mỗi khi mở ứng dụng hoặc phát video mới.
   - **Tự động lưu bộ phim & vị trí giây đang xem dở**: Dù đóng hẳn ứng dụng và mở lại, sau khi nhập OTP app sẽ khôi phục ngay tab & tua đúng đoạn video đang xem dở.
6. **Xóa lịch sử trình duyệt**
   - Xóa sạch lịch sử, cookie, cache WebKit riêng tư trong 1 chạm.

---

## Hướng dẫn Build file `.ipa` bằng GitHub Actions (Không cần Mac)

1. Đẩy toàn bộ dự án lên nhánh `main` (hoặc `master`) trên GitHub:
   ```bash
   git init
   git add .
   git commit -m "CineVault iOS 12+ app"
   git branch -M main
   git remote add origin https://github.com/<USERNAME>/<REPO>.git
   git push -u origin main
   ```
2. Vào tab **Actions** trên GitHub → workflow **`Build iOS IPA`** tự động chạy trên `macos-15`.
3. Sau khi build xong (~2–3 phút), file **`CineVault-iOS-Unsigned.ipa`** sẽ được xuất **ngay tại thư mục gốc ngoài cùng của dự án** trên GitHub (cùng cấp với `project.yml`, `logo.png`, `README.md`), đồng thời có thêm bản tải trong mục **Releases (`latest`)** và **Actions → Artifacts**.
   - Nếu đang ở thư mục trên máy tính, chạy `git pull` là file `CineVault-iOS-Unsigned.ipa` sẽ tải về ngay ngoài thư mục dự án.
4. Cài `.ipa` lên iPhone (iOS 12.0 trở lên) bằng **AltStore**, **SideStore**, **Sideloadly**, **ESign**, hoặc **TrollStore**.
