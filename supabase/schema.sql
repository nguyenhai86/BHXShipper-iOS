-- BHX Shipper V4/V6 Schema (7 bảng + 3 Storage buckets)
-- Copy và chạy trong Supabase Dashboard -> SQL Editor

create table if not exists public.cashiers (
  id text primary key,
  name text not null unique,
  is_safe_deposit boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.cashiers add column if not exists is_active boolean not null default true;

insert into public.cashiers (id, name, is_safe_deposit, is_active)
values ('cashier_safe_deposit', 'Đưa két', true, true)
on conflict (id) do nothing;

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

create table if not exists public.customer_photos (
  id text primary key,
  customer_id text not null references public.customers(id) on delete cascade,
  customer_phone text references public.customers(phone) on update cascade on delete set null,
  cloud_url text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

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
  customer_paid boolean not null default true,
  needs_distance_complaint boolean not null default false,
  system_distance_km double precision,
  actual_distance_km double precision,
  distance_complaint_note text not null default '',
  distance_complaint_resolved boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.customer_promises (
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

create table if not exists public.customer_interests (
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

alter table public.cashiers disable row level security;
alter table public.customers disable row level security;
alter table public.customer_photos disable row level security;
alter table public.handover_batches disable row level security;
alter table public.orders disable row level security;
alter table public.customer_promises disable row level security;
alter table public.customer_interests disable row level security;

insert into storage.buckets (id, name, public)
values ('receipts', 'receipts', true), ('house-photos', 'house-photos', true), ('collages', 'collages', true)
on conflict (id) do nothing;

-- Performance indexes for fast sync & monthly distance complaint queries
create index if not exists idx_orders_delivery_time on public.orders (delivery_time desc);
create index if not exists idx_orders_updated_at on public.orders (updated_at desc);
create index if not exists idx_orders_invoice_code on public.orders (invoice_code);
create index if not exists idx_orders_distance_complaint
  on public.orders (needs_distance_complaint, delivery_time desc)
  where needs_distance_complaint = true;
create index if not exists idx_customers_updated_at on public.customers (updated_at desc);
create index if not exists idx_customer_promises_order_id on public.customer_promises (order_id);
