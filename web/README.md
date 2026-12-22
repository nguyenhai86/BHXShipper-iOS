# BHX Shipper Web Laptop (V6.0)

Phiên bản chạy trực tiếp trên trình duyệt máy tính/laptop, đồng bộ dữ liệu 2 chiều với ứng dụng **BHX Shipper iOS V6.0** qua **Supabase** hoặc nhập/xuất file backup JSON từ iPhone.

## Tính năng chính
- **Tổng quan & Biểu đồ ca**: Theo dõi tiền mặt trong túi, CK cá nhân, nợ khách, tiến độ bàn giao thu ngân, mục tiêu đơn/ngày & thưởng dự kiến, biểu đồ 7/14 ngày.
- **Quản lý đơn hàng Desktop**: Bảng dữ liệu đầy đủ, lọc theo ngày/trạng thái/thanh toán/nợ khách, chọn nhiều đơn để **Nộp tiền hàng loạt**, **Mở lộ trình Google Maps nhiều điểm**, **Xuất Excel CSV**, thêm đơn tay & xem/sửa chi tiết trong Drawer trượt.
- **Quét AI hóa đơn hàng loạt**: Kéo-thả hoặc bấm `Ctrl + V` dán ảnh hóa đơn từ Zalo PC/màn hình; xử lý song song đa luồng với nhiều Gemini API Key (chống treo khi quét 8–20 đơn), tự động nhận diện **trừ điểm Quà Tặng VIP / PMH** không báo lệch tiền giả.
- **Khách hàng (CRM)**: Danh bạ kèm cảnh báo rủi ro, thẻ ghi nhớ, xem ảnh nhà đồng bộ từ iPhone, mã thẻ VIP, tọa độ GPS & lịch sử đơn.
- **Hẹn có hàng / Nợ hàng & Khách chào hàng**: Quản lý lời hẹn giao bù và danh sách khách tiềm năng theo món hàng, gửi tin Zalo 1 chạm.
- **Đối soát ca & Máy đếm tiền 9 mệnh giá**: Đếm tờ tiền từ `500k` xuống `1k`, tự trừ quỹ tiền thối đầu ca, đối chiếu Khớp / Thừa / Thiếu theo thời gian thực + máy tính tiền thối nhanh.
- **Mẫu tin nhắn Zalo theo công thức**: Tự do thêm/sửa/sắp xếp mẫu trong **Cài đặt** với 10 tham số (`{ten}`, `{tien}`, `{tong_tien}`, `{ngay}`, `{gio}`, `{mon}`, `{dia_chi}`, `{ma_ov}`, `{ma_dgh}`, `{sdt}`).
- **Bảo mật tuyệt đối**: Không lưu cứng bất kỳ API Key hay Supabase Key nào trong mã nguồn. Tất cả thông tin bảo mật được lưu cục bộ trong trình duyệt (`localStorage`) của máy bạn.

## Cách chạy trên Laptop

### Cách 1: Tải file HTML chạy ngay (không cần cài Node.js)
1. Vào tab **Actions** trên GitHub repo -> mở lần chạy mới nhất của workflow **Build BHXShipper Web Laptop**.
2. Tải artifact **`BHXShipper-Web-Laptop`**, giải nén và mở trực tiếp file **`BHXShipper-Web.html`** bằng Chrome / Edge / Safari.

### Cách 2: Chạy môi trường Dev bằng Node.js
```bash
cd web
npm install
npm run dev
```
Sau đó mở trình duyệt vào địa chỉ hiển thị (mặc định `http://localhost:5173`).

### Build đóng gói
```bash
# Bản web tĩnh (thư mục dist/)
npm run build

# Bản 1 file HTML duy nhất chạy trực tiếp (dist-standalone/index.html)
npm run build:standalone
```
