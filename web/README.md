# BHX Shipper — Web Laptop V6.0 (Cloudflare Pages)

Ứng dụng web dành cho máy tính/laptop, đồng bộ 2 chiều trực tiếp với ứng dụng **BHX Shipper iOS** qua **Supabase** và tự động nạp cấu hình Key/Mẫu Zalo trên mọi máy qua **Cloudflare KV** (không cần đăng nhập Google).

## Cấu trúc mã nguồn (`web/`)

```text
web/
├── functions/api/          # Cloudflare Pages Functions (Edge Backend)
│   ├── cloud-config.js     # Đọc/ghi cấu hình vào Cloudflare KV (binding: BHX_CONFIG_KV)
│   ├── supabase-proxy.js   # Edge Proxy tới *.supabase.co (chống chặn ISP/CORS)
│   └── gemini-proxy.js     # Edge Proxy tới Gemini API (chạy được cả khi mạng chặn Google)
└── src/
    ├── domain/             # types, constants, rules, reconciliation (khớp 1-1 với iOS Domain)
    ├── services/           # cloudConfig, supabaseSync, geminiService
    ├── store/              # storage, sampleData, useShipperStore
    ├── components/
    │   ├── common/         # CopyOVButton
    │   └── modals/         # ZaloTemplateModal, ChangeCalculatorModal, HandoverModal, CustomerFormModal, OrderDetailDrawer, QuickSearchModal
    ├── pages/              # Dashboard, Orders, ScanAI, Customers, SalesAndPromises, Reconcile, Settings
    ├── styles/             # tokens.css, layout.css, components.css, features.css, index.css
    └── utils/              # format, configTransfer (BHXCFG1/2), supabaseSchema (đọc từ ../supabase/schema.sql)
```

## Lệnh phát triển & triển khai

```bash
npm ci
npm run dev              # Chạy máy chủ phát triển Vite
npm run lint             # Kiểm tra lỗi code bằng oxlint
npm run build            # Build production (dist/)
npm run build:standalone # Build file đơn offline (dist-standalone/index.html)
npm run deploy:cf        # Deploy trực tiếp lên Cloudflare Pages (cần CLOUDFLARE_API_TOKEN)
```

## Cấu hình Cloudflare Pages
- **Root directory**: `web`
- **Build command**: `npm run build`
- **Build output directory**: `dist`
- **KV Namespace Binding** (Settings → Functions → KV namespace bindings):
  - Variable name: `BHX_CONFIG_KV` → trỏ tới namespace lưu cấu hình shipper.
