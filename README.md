# BHX Shipper V6.0 — Hệ sinh thái Quản Lý Giao Hàng (iPhone + Web Laptop)

Hệ thống quản lý giao hàng **Local-First + Đồng bộ 2 chiều Supabase** thiết kế riêng cho shipper Bách Hóa Xanh, gồm 2 ứng dụng đồng bộ trực tiếp với nhau:

- **iPhone Native (`ios/`)**: SwiftUI (iOS 16+), SQLite3 cục bộ, cài qua SideStore, tự động build `.ipa` bằng GitHub Actions.
- **Web Laptop (`web/`)**: React 19 + TypeScript + Vite, triển khai trên **Cloudflare Pages** kèm **Cloudflare KV** (mở máy nào cũng tự nạp sẵn Key & đồng bộ Supabase — không cần đăng nhập Google).
- **Database Schema (`supabase/`)**: Nguồn chuẩn duy nhất (`schema.sql` và `reset_schema.sql`) cho 7 bảng + 3 Storage buckets dùng chung cho cả iPhone và Web.

---

## Cấu trúc thư mục chuẩn (Monorepo)

```text
BHXShipper-iOS/
├── ios/                          # Ứng dụng Native iOS (SwiftUI + SQLite + XcodeGen)
│   ├── project.yml               # Cấu hình XcodeGen sinh BHXShipper.xcodeproj
│   └── BHXShipper/
│       ├── App/                  # Entry point & điều hướng Tab chính
│       ├── Core/                 # DesignSystem, Networking (4G/5G), Utils/Formatters
│       ├── Domain/               # Entities (7 bảng), DeliveryRunModels, AppSettings
│       ├── Data/                 # Local (SQLite + ảnh), Remote (Supabase), AI (Gemini/OCR), Integrations
│       ├── State/                # AppStore chia nhỏ theo nghiệp vụ (Orders, Customers, Handover, ScanMerge, CRM, Analytics, Sync)
│       ├── Features/             # Màn hình & Sheet gom theo từng phân hệ (Dashboard, Orders, Capture, Delivery, Customers, Sales, Settings)
│       ├── Shared/               # Component dùng chung nhiều màn hình (Zalo/Tiền thối, ImagePicker, Zoom ảnh)
│       └── Resources/            # Assets.xcassets & Info.plist
│
├── web/                          # Ứng dụng Web Laptop (React + Vite + Cloudflare Pages)
│   ├── functions/api/            # Cloudflare Pages Functions (cloud-config KV, supabase-proxy, gemini-proxy)
│   └── src/
│       ├── domain/               # Types, Constants, Business Rules, Shift Reconciliation (đồng bộ 1-1 với ios/Domain)
│       ├── services/             # cloudConfig (KV), supabaseSync, geminiService (đồng bộ 1-1 với ios/Data)
│       ├── store/                # storage, sampleData, useShipperStore (đồng bộ 1-1 với ios/State)
│       ├── components/           # common/ (CopyOVButton) & modals/ (6 modal/drawer tách riêng)
│       ├── pages/                # 7 trang chức năng (đồng bộ 1-1 với ios/Features)
│       ├── styles/               # CSS tách module (tokens, layout, components, features)
│       └── utils/                # format, configTransfer (BHXCFG1/2), supabaseSchema (import trực tiếp từ supabase/schema.sql)
│
├── supabase/                     # Nguồn chuẩn duy nhất cho Database
│   ├── schema.sql                # Tạo bảng an toàn (IF NOT EXISTS) — Web dùng trực tiếp
│   └── reset_schema.sql          # Reset & khởi tạo lại sạch toàn bộ 7 bảng
│
└── .github/workflows/
    ├── build-ipa.yml             # Tự động build BHXShipper.ipa khi thay đổi trong ios/
    └── deploy-web.yml            # Tự động lint + build Web bundle & bản Standalone HTML khi thay đổi trong web/ hoặc supabase/
```

---

## Luồng liên kết giữa iPhone ↔ Supabase ↔ Web Laptop

1. **Dữ liệu đơn hàng & khách hàng (7 bảng)**: Đồng bộ 2 chiều qua **Supabase PostgreSQL** (`cashiers`, `customers`, `customer_photos`, `handover_batches`, `orders`, `customer_promises`, `customer_interests`).
2. **Cấu hình Key & Mẫu Zalo không cần đăng nhập**: Lưu trên **Cloudflare KV** (`/api/cloud-config`) hoặc truyền 1 chạm giữa iPhone ↔ Laptop bằng mã nén `BHXCFG2:...`.
3. **Vượt chặn mạng Việt Nam**: Trên Cloudflare Pages, toàn bộ request tới Supabase và Gemini đều đi qua Cloudflare Edge Proxy (`/api/supabase-proxy`, `/api/gemini-proxy`).

---

## Hướng dẫn nhanh cho Developer

### Build iOS (macOS hoặc GitHub Actions)
- **GitHub Actions**: Push thay đổi trong `ios/` lên `main` → tải Artifact **`BHXShipper-iOS-SideStore`** (`BHXShipper.ipa`) cài bằng SideStore.
- **Máy Mac cục bộ**:
  ```bash
  cd ios
  brew install xcodegen
  xcodegen generate
  open BHXShipper.xcodeproj
  ```

### Chạy & Deploy Web Laptop
```bash
cd web
npm ci
npm run dev              # Chạy phát triển cục bộ
npm run lint             # Kiểm tra lint với oxlint
npm run build            # Build production (dist/)
npm run build:standalone # Build 1 file HTML chạy offline (dist-standalone/)
```
Xem thêm chi tiết cấu hình Cloudflare Pages tại [`web/README.md`](./web/README.md).
