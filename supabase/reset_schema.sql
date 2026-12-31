-- =====================================================================
-- BƯỚC 1: XÓA SẠCH 7 BẢNG CŨ (Con -> Cha)
-- =====================================================================
drop table if exists public.customer_interests cascade;
drop table if exists public.customer_promises cascade;
drop table if exists public.orders cascade;
drop table if exists public.handover_batches cascade;
drop table if exists public.customer_photos cascade;
drop table if exists public.customers cascade;
drop table if exists public.cashiers cascade;

-- =====================================================================
-- BƯỚC 2: KHỞI TẠO LẠI TOÀN BỘ DATABASE BHX SHIPPER V4.0 (5 Bảng & 7 FK)
-- =====================================================================

-- 1. Bảng Thu ngân / Két tiền (cashiers)
create table public.cashiers (
  id text primary key,
  name text not null unique,
  is_safe_deposit boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.cashiers (id, name, is_safe_deposit, is_active)
values ('cashier_safe_deposit', 'Đưa két', true, true);

-- 2. Bảng Khách hàng (customers — 1 SĐT = 1 Khách hàng duy nhất)
create table public.customers (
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

create index idx_customers_phone on public.customers(phone);
create unique index idx_customers_phone_unique
  on public.customers(phone) where phone is not null and phone <> '';
create index idx_customers_severity on public.customers(severity);

-- 3. Bảng Ảnh nhà khách hàng (customer_photos — FK2 customer_id, FK3 customer_phone)
create table public.customer_photos (
  id text primary key,
  customer_id text not null references public.customers(id) on delete cascade,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  cloud_url text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_customer_photos_customer_id on public.customer_photos(customer_id);
create index idx_customer_photos_customer_phone on public.customer_photos(customer_phone);

-- 4. Bảng Đợt nộp tiền / Đưa két (handover_batches — FK1 cashier_id)
create table public.handover_batches (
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

create index idx_handover_batches_cashier_id on public.handover_batches(cashier_id);
create index idx_handover_batches_time on public.handover_batches(handover_time desc);

-- 5. Bảng Đơn hàng (orders — FK4 customer_phone, FK5 customer_id, FK6 handover_batch_id, FK7 cashier_id)
create table public.orders (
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
  customer_paid boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_orders_delivery_time on public.orders(delivery_time desc);
create index idx_orders_invoice_code on public.orders(invoice_code);
create unique index idx_orders_invoice_code_unique
  on public.orders(invoice_code) where invoice_code <> '';
create index idx_orders_delivery_code on public.orders(delivery_code);
create index idx_orders_customer_id on public.orders(customer_id);
create index idx_orders_customer_phone on public.orders(customer_phone);
create index idx_orders_handover_batch_id on public.orders(handover_batch_id);
create index idx_orders_cashier_id on public.orders(cashier_id);

-- 6. Bảng Hẹn hàng & Nợ hàng (customer_promises — FK8 customer_id, FK9 customer_phone, FK10 order_id)
create table public.customer_promises (
  id text primary key,
  customer_id text references public.customers(id) on delete cascade,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  order_id text references public.orders(id) on delete set null,
  kind text not null default 'HEN_CO_HANG',
  item_name text not null default '',
  customer_name_snapshot text not null default '',
  note text not null default '',
  due_date timestamptz,
  is_completed boolean not null default false,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_customer_promises_customer_id on public.customer_promises(customer_id);
create index idx_customer_promises_customer_phone on public.customer_promises(customer_phone);
create index idx_customer_promises_order_id on public.customer_promises(order_id);
create index idx_customer_promises_completed on public.customer_promises(is_completed);

-- 7. Bảng Khách tiềm năng / Chào hàng (customer_interests — FK11 customer_id, FK12 customer_phone)
create table public.customer_interests (
  id text primary key,
  customer_id text references public.customers(id) on delete cascade,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  customer_name_snapshot text not null default '',
  product_name text not null default '',
  product_key text not null default '',
  note text not null default '',
  is_high_priority boolean not null default false,
  last_contacted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index idx_customer_interests_customer_id on public.customer_interests(customer_id);
create index idx_customer_interests_customer_phone on public.customer_interests(customer_phone);
create index idx_customer_interests_product_key on public.customer_interests(product_key);

-- Tắt RLS trên cả 7 bảng cá nhân
alter table public.cashiers disable row level security;
alter table public.customers disable row level security;
alter table public.customer_photos disable row level security;
alter table public.handover_batches disable row level security;
alter table public.orders disable row level security;
alter table public.customer_promises disable row level security;
alter table public.customer_interests disable row level security;

-- Đảm bảo 3 Storage Bucket + Policy đọc/ghi ảnh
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