# BHX Shipper — App Native iOS Quản Lý Giao Hàng Bách Hóa Xanh

Ứng dụng **Native iOS (SwiftUI, iOS 16+)** thiết kế riêng cho nhân viên giao hàng Bách Hóa Xanh, cài trực tiếp lên iPhone qua **SideStore**, hoạt động **Local-First siêu nhanh** (SQLite3 + lưu ảnh trên máy) và đồng bộ chạy ngầm lên **Supabase** khi rảnh (Wi-Fi) hoặc vào ban khuya.

---

## Các tính năng chính (Bản v3.2)

1. **Chụp 1 ảnh nhiều hóa đơn → Tự tách, cắt & xoay thẳng từng hóa đơn**:
   - Hỗ trợ chụp 2–4 hóa đơn giấy BHX cùng lúc (kể cả bill bị xoay ngang 90°).
   - Chuẩn hóa **Số CT luôn bắt đầu bằng `OV...`**, phân biệt chính xác **Đơn giao hàng** (có dòng `phí giao hàng`, kể cả `quà tặng: phí giao hàng = 0`) vs **Đơn nhận tại siêu thị** (không có dòng `phí giao hàng` → tự động **Lưu vết**).
   - Tách rõ **`Tổng tiền đơn`** và **`Tiền thu khách hàng`** (hỗ trợ cả tiền mặt làm tròn, đơn trừ điểm/thanh toán 1 phần, và đơn **Chuyển khoản** thu 0đ).
2. **Tự động so sánh & ghép thông tin 2 chiều với Ảnh chụp màn hình App giao hàng BHX**:
   - Chọn ảnh chụp màn hình App BHX (`Giao hàng` / `Quản lý đơn hàng`) → tự tách `Mã OV` dạng `OV..._SOOL_<Mã ĐGH>`, đọc đủ SĐT 10 số, **Người nhận riêng** (nếu đặt hộ), địa chỉ, mốc giao (tự bỏ qua trường bị che bởi icon mắt gạch chéo).
   - Tự so sánh & gộp vào hóa đơn giấy theo **Số CT (`OV...`)**, **Mã ĐGH**, hoặc **4 số cuối SĐT (`***xxxx`)**.
3. **Giao tiền cho thu ngân (Đơn lẻ & Nộp gộp nhiều đơn)**:
   - Chọn 1 đơn hoặc tick nộp gộp nhiều đơn → tự cộng tổng `Tiền thu khách hàng` → chọn/nhập tên thu ngân → **tự động khóa Thời gian giao tiền = thời điểm cập nhật**.
4. **Sổ tay Khách hàng (CRM Shipper)**:
   - **AI tự động gán nhãn màu mức độ** khi nhập lưu ý (`Đỏ`: rủi ro cao/bùng hàng, `Cam`: khó tính/yêu cầu bỏ bọc, `Xanh`: khách tốt/quen) + tự bật banner cảnh báo khi quét đơn mới của khách.
   - **Hình ảnh nhà khách hàng**: Chụp & lưu nhiều ảnh mặt tiền nhà/đầu hẻm ngay trong hồ sơ khách.
   - **Tìm Zalo 1 chạm theo SĐT** (`zalo.me/<SĐT>` + tự copy SĐT dự phòng).
   - **Tích hợp Google Maps**: Lưu cả địa chỉ chữ & **tọa độ GPS** (1 chạm lấy vị trí hiện tại, hoặc dán link Google Maps rút gọn `maps.app.goo.gl`).
   - Xem toàn bộ lịch sử đơn hàng của từng khách.
5. **Tìm kiếm nâng cao theo Ngày & Khung giờ + Lưu cục bộ trước, bật Supabase sau**:
   - Lọc đơn theo khoảng ngày + khung giờ (Ca sáng/chiều/tối), tìm tiếng Việt không dấu.
   - Chạy ngay không cần tài khoản Cloud; khi muốn đồng bộ Cloud chỉ cần dán `Supabase URL` & `Anon Key` trong tab **Cài đặt** (hỗ trợ chạy ngầm ban khuya qua `BGProcessingTask`).

---

## Cách tạo file `BHXShipper.ipa` để cài qua SideStore (Không cần máy Mac!)

Dự án đã tích hợp sẵn **GitHub Actions** tự biên dịch trên máy Mac miễn phí của GitHub:

1. Tạo một repository mới trên [GitHub](https://github.com/new) (đặt chế độ **Public** để dùng macOS runner miễn phí không giới hạn phút).
2. Đẩy toàn bộ thư mục `BHXShipper-iOS` này lên GitHub:
   ```bash
   cd BHXShipper-iOS
   git init
   git add .
   git commit -m "Initial BHXShipper iOS app"
   git branch -M main
   git remote add origin https://github.com/<ten-tai-khoan>/BHXShipper-iOS.git
   git push -u origin main
   ```
3. Vào tab **Actions** trên GitHub → đợi khoảng 2–3 phút cho workflow **`Build BHXShipper iOS IPA (SideStore)`** chạy xong (dấu tích xanh).
4. Bấm vào lượt chạy thành công → tải mục **Artifacts → `BHXShipper-iOS-SideStore`** về iPhone → giải nén ra file **`BHXShipper.ipa`**.
5. Mở **SideStore** trên iPhone → bấm dấu **`+`** → chọn `BHXShipper.ipa` để cài trực tiếp lên máy!

*(Nếu bạn có máy Mac cài sẵn Xcode: chạy `brew install xcodegen && xcodegen generate`, sau đó mở `BHXShipper.xcodeproj` bằng Xcode để build trực tiếp).*

---

## Hướng dẫn cấu hình nhanh sau khi cài App

1. **Bật AI đọc hóa đơn (Miễn phí)**:
   - Truy cập [Google AI Studio](https://aistudio.google.com/apikey) → tạo 1 **API Key** miễn phí.
   - Mở App → tab **Cài đặt** → dán API Key → chọn **`Gemini 2.5 Flash`** → bấm **Kiểm tra kết nối**.
2. **Bật đồng bộ Cloud Supabase (Khi bạn sẵn sàng)**:
   - Tạo dự án miễn phí tại [supabase.com](https://supabase.com).
   - Vào **SQL Editor** → dán toàn bộ nội dung file `supabase_schema.sql` (hoặc copy ngay trong tab Cài đặt của app) → bấm **Run**.
   - Vào **Project Settings → API** → copy **Project URL** và **anon public key** dán vào tab **Cài đặt** của app → bật công tắc **Bật đồng bộ Cloud (Supabase)**.
