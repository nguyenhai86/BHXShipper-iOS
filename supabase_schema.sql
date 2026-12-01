-- =====================================================================
-- BHX Shipper iOS V4.0 — Supabase Relational Schema (5 Bảng & 7 Khóa ngoại)
-- Hướng dẫn: Mở Supabase Dashboard -> SQL Editor -> Dán toàn bộ và bấm Run
-- =====================================================================

-- 1. Bảng Thu ngân / Két tiền (cashiers)
create table if not exists public.cashiers (
  id text primary key,
  name text not null unique,
  is_safe_deposit boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.cashiers (id, name, is_safe_deposit)
values ('cashier_safe_deposit', 'Đưa két', true)
on conflict (id) do nothing;

-- 2. Bảng Khách hàng (customers — 1 SĐT = 1 Khách hàng duy nhất)
create table if not exists public.customers (
  id text primary key,
  name text not null default '',
  phone text unique,
  zalo_name text not null default '',
  zalo_link text not null default '',
  has_no_zalo boolean not null default false,
  address text not null default '',
  latitude double precision,
  longitude double precision,
  map_url text not null default '',
  note text not null default '',
  severity text not null default 'neutral',
  ai_warning_summary text not null default '',
  tags jsonb not null default '[]'::jsonb,
  loyalty_barcode text not null default '',
  loyalty_barcode_format text not null default 'CODE128',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Migration an toàn cho bảng customers từ bản cũ
alter table public.customers add column if not exists has_no_zalo boolean not null default false;
alter table public.customers add column if not exists loyalty_barcode text not null default '';
alter table public.customers add column if not exists loyalty_barcode_format text not null default 'CODE128';
alter table public.customers alter column phone drop not null;
alter table public.customers alter column phone drop default;
update public.customers set phone = null where phone = '';

create index if not exists idx_customers_phone on public.customers(phone);
create unique index if not exists idx_customers_phone_unique on public.customers(phone) where phone is not null and phone <> '';
create index if not exists idx_customers_severity on public.customers(severity);

-- 3. Bảng Ảnh nhà khách hàng (customer_photos — FK2 customer_id, FK3 customer_phone)
create table if not exists public.customer_photos (
  id text primary key,
  customer_id text not null references public.customers(id) on delete cascade,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  cloud_url text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_customer_photos_customer_id on public.customer_photos(customer_id);
create index if not exists idx_customer_photos_customer_phone on public.customer_photos(customer_phone);

-- 4. Bảng Đợt nộp tiền / Đưa két (handover_batches — FK1 cashier_id)
create table if not exists public.handover_batches (
  id text primary key,
  cashier_id text not null references public.cashiers(id) on update cascade on delete restrict,
  cashier_name text not null default '',
  total_amount integer not null default 0,
  order_count integer not null default 0,
  collage_cloud_url text,
  handover_time timestamptz not null default now(),
  note text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_handover_batches_cashier_id on public.handover_batches(cashier_id);
create index if not exists idx_handover_batches_time on public.handover_batches(handover_time desc);

-- 5. Bảng Đơn hàng (orders — FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id)
create table if not exists public.orders (
  id text primary key,
  customer_id text references public.customers(id) on delete set null,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  handover_batch_id text references public.handover_batches(id) on delete set null,
  cashier_id text references public.cashiers(id) on update cascade on delete set null,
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

-- Migration bổ sung 3 cột khóa ngoại mới cho bảng orders từ bản cũ
alter table public.orders add column if not exists customer_phone text references public.customers(phone) on update cascade on delete set null;
alter table public.orders add column if not exists handover_batch_id text references public.handover_batches(id) on delete set null;
alter table public.orders add column if not exists cashier_id text references public.cashiers(id) on update cascade on delete set null;

create index if not exists idx_orders_delivery_time on public.orders(delivery_time desc);
create index if not exists idx_orders_invoice_code on public.orders(invoice_code);
create unique index if not exists idx_orders_invoice_code_unique on public.orders(invoice_code) where invoice_code <> '';
create index if not exists idx_orders_delivery_code on public.orders(delivery_code);
create index if not exists idx_orders_customer_id on public.orders(customer_id);
create index if not exists idx_orders_customer_phone on public.orders(customer_phone);
create index if not exists idx_orders_handover_batch_id on public.orders(handover_batch_id);
create index if not exists idx_orders_cashier_id on public.orders(cashier_id);

-- Tắt RLS trên cả 5 bảng cá nhân để đồng bộ trực tiếp bằng Publishable Key
alter table public.cashiers disable row level security;
alter table public.customers disable row level security;
alter table public.customer_photos disable row level security;
alter table public.handover_batches disable row level security;
alter table public.orders disable row level security;

-- Tạo 3 Storage Bucket (hóa đơn, ảnh nhà khách, ảnh ghép đợt nộp)
insert into storage.buckets (id, name, public)
values
  ('receipts', 'receipts', true),
  ('house-photos', 'house-photos', true),
  ('collages', 'collages', true)
on conflict (id) do nothing;

drop policy if exists "Allow public read bhx buckets" on storage.objects;
create policy "Allow public read bhx buckets"
on storage.objects for select
using (bucket_id in ('receipts', 'house-photos', 'collages'));

drop policy if exists "Allow anon upload bhx buckets" on storage.objects;
create policy "Allow anon upload bhx buckets"
on storage.objects for insert
with check (bucket_id in ('receipts', 'house-photos', 'collages'));

drop policy if exists "Allow anon update bhx buckets" on storage.objects;
create policy "Allow anon update bhx buckets"
on storage.objects for update
using (bucket_id in ('receipts', 'house-photos', 'collages'));
