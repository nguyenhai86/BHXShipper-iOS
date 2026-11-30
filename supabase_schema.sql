-- =====================================================================
-- BHX Shipper iOS — Supabase Schema & Storage Setup
-- Hướng dẫn: Mở Supabase Dashboard -> SQL Editor -> Dán toàn bộ và bấm Run
-- =====================================================================

-- 1. Bảng Khách hàng (customers)
create table if not exists public.customers (
  id text primary key,
  name text not null default '',
  phone text not null default '',
  zalo_name text not null default '',
  zalo_link text not null default '',
  address text not null default '',
  latitude double precision,
  longitude double precision,
  map_url text not null default '',
  note text not null default '',
  severity text not null default 'neutral',
  ai_warning_summary text not null default '',
  tags jsonb not null default '[]'::jsonb,
  house_image_cloud_urls jsonb not null default '[]'::jsonb,
  loyalty_barcode text not null default '',
  loyalty_barcode_format text not null default 'CODE128',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Bổ sung cột barcode nếu bảng customers đã tồn tại từ bản trước
alter table public.customers add column if not exists loyalty_barcode text not null default '';
alter table public.customers add column if not exists loyalty_barcode_format text not null default 'CODE128';

create index if not exists idx_customers_phone on public.customers(phone);
create unique index if not exists idx_customers_phone_unique on public.customers(phone) where phone <> '';
create index if not exists idx_customers_severity on public.customers(severity);

-- 2. Bảng Đơn hàng (orders)
create table if not exists public.orders (
  id text primary key,
  customer_id text references public.customers(id) on delete set null,
  batch_capture_id text,
  order_type text not null default 'GIAO_HANG',
  payment_method text not null default 'TIEN_MAT',
  status text not null default 'CHO_NOP_TIEN',
  invoice_code text not null default '',
  delivery_code text not null default '',
  delivery_slot text not null default '',
  summary text not null default '',
  delivery_time timestamptz not null default now(),
  total_amount integer not null default 0,
  collect_amount integer not null default 0,
  transfer_amount integer not null default 0,
  points_used integer not null default 0,
  customer_name_hint text not null default '',
  customer_phone_hint text not null default '',
  customer_phone_last4 text not null default '',
  receiver_name text not null default '',
  receiver_phone text not null default '',
  delivery_address text not null default '',
  cashier_name text not null default '',
  handover_time timestamptz,
  cloud_image_url text,
  ocr_status text not null default 'DONE',
  note text not null default '',
  staff_code text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_orders_delivery_time on public.orders(delivery_time desc);
create index if not exists idx_orders_invoice_code on public.orders(invoice_code);
create unique index if not exists idx_orders_invoice_code_unique on public.orders(invoice_code) where invoice_code <> '';
create index if not exists idx_orders_delivery_code on public.orders(delivery_code);
create index if not exists idx_orders_customer_id on public.orders(customer_id);

-- Tắt RLS trên 2 bảng cá nhân để cho phép INSERT / UPDATE / DELETE trực tiếp bằng Publishable Key
alter table public.customers disable row level security;
alter table public.orders disable row level security;

-- 3. Tạo 2 Storage Bucket lưu ảnh hóa đơn & ảnh nhà khách hàng
insert into storage.buckets (id, name, public)
values
  ('receipts', 'receipts', true),
  ('house-photos', 'house-photos', true)
on conflict (id) do nothing;

-- 4. Policy cho phép ứng dụng cá nhân upload & xem ảnh trong 2 bucket trên
drop policy if exists "Allow public read receipts & house photos" on storage.objects;
create policy "Allow public read receipts & house photos"
on storage.objects for select
using (bucket_id in ('receipts', 'house-photos'));

drop policy if exists "Allow anon upload receipts & house photos" on storage.objects;
create policy "Allow anon upload receipts & house photos"
on storage.objects for insert
with check (bucket_id in ('receipts', 'house-photos'));

drop policy if exists "Allow anon update receipts & house photos" on storage.objects;
create policy "Allow anon update receipts & house photos"
on storage.objects for update
using (bucket_id in ('receipts', 'house-photos'));
