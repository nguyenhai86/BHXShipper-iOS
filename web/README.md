# BHX Shipper Web Laptop (V6.0)

Phiên bản chạy trực tiếp trên trình duyệt máy tính/laptop, **không cần đăng nhập Google**, đồng bộ dữ liệu 2 chiều với ứng dụng **BHX Shipper iOS V6.0** qua **Supabase** (tích hợp sẵn cầu nối Edge Proxy vượt chặn mạng cho cả Supabase & Gemini AI).

## Deploy miễn phí trên Cloudflare Pages hoặc Vercel (Nhập Key 1 lần — Mở mọi máy dùng ngay!)

Cả **Cloudflare Pages** và **Vercel** đều miễn phí, hỗ trợ repo GitHub **Private**, không cần đăng nhập Google, và đã có sẵn Edge Proxy (`/api/supabase-proxy`, `/api/gemini-proxy`) ngay trong thư mục `web/`.

### Cách 1: Cloudflare Pages (Khuyên dùng — máy chủ Edge tại Việt Nam/Singapore, băng thông không giới hạn)
1. Đăng nhập https://dash.cloudflare.com bằng email/GitHub → **Workers & Pages** → **Create** → **Pages** → **Connect to Git** → chọn repo `nguyenhai86/BHXShipper-iOS`.
2. Điền cấu hình build:
   - **Root directory (path):** `web`
   - **Build command:** `npm run build`
   - **Build output directory:** `dist`
3. Mở mục **Environment variables (Production)** và nhập **1 lần duy nhất**:
   - `VITE_SUPABASE_URL` = `https://xxxx.supabase.co`
   - `VITE_SUPABASE_ANON_KEY` = `sb_publishable_...`
   - `VITE_GEMINI_API_KEYS` = `AIzaSy_key1,AIzaSy_key2` *(có thể nhập nhiều key cách nhau bằng dấu phẩy)*
4. Bấm **Save and Deploy** (~30 giây là có link `https://<ten-ban-dat>.pages.dev`).
   - Từ đó về sau, mở đúng link đó trên **bất kỳ máy tính hay trình duyệt nào** là **tự có sẵn toàn bộ Key & tự tải toàn bộ đơn từ iPhone về**, không cần đăng nhập và không cần nhập lại Key! *(Gợi ý: đặt tên project khó đoán như `bhx-shipper-hai86` và không chia sẻ link công khai).*

### Cách 2: Vercel (3 bước)
1. Đăng nhập https://vercel.com bằng GitHub → **Add New Project** → chọn `nguyenhai86/BHXShipper-iOS`.
2. Chọn **Root Directory** = `web` (Vercel tự nhận `web/vercel.json` vùng Singapore `sin1`).
3. Thêm 3 biến môi trường `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_GEMINI_API_KEYS` → bấm **Deploy**.

### Cách 3: Dùng Link Riêng 1 chạm (không cần biến môi trường)
- Nhập Key 1 lần trong mục **Cài đặt** → bấm **"Copy Link Riêng dùng mọi máy"** → dán lưu vào **Zalo → Cloud của tôi**.
- Sang bất kỳ máy nào bấm link đó là tự nạp sạch Key, Mẫu Zalo và đồng bộ đơn hàng ngay mà không cần đăng nhập.

## Chạy local bằng Node.js
```bash
cd web
npm install
npm run dev
```
