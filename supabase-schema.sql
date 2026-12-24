-- Run once in the Supabase SQL Editor for Akral POS.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  role text not null default 'cashier' check (role in ('owner', 'cashier')),
  created_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  group_type text not null default 'drink' check (group_type in ('food', 'drink', 'bundling', 'makanan', 'minuman')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.categories add column if not exists group_type text not null default 'drink';
alter table public.categories drop constraint if exists categories_group_type_check;
alter table public.categories add constraint categories_group_type_check check (group_type in ('food', 'drink', 'bundling', 'makanan', 'minuman'));
update public.categories set group_type = 'food' where group_type = 'makanan' or lower(name) in ('pastry', 'food');
update public.categories set group_type = 'drink' where group_type = 'minuman';
update public.categories set group_type = 'bundling' where lower(name) = 'bundling';

create table if not exists public.menu_items (
  id text primary key,
  name text not null,
  category text not null,
  price integer not null check (open_price or price > 0),
  open_price boolean not null default false,
  description text not null default '',
  type text not null default 'single' check (type in ('single', 'bundle')),
  components jsonb not null default '[]'::jsonb,
  active boolean not null default true,
  deleted boolean not null default false,
  image text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.menu_items add column if not exists open_price boolean not null default false;
alter table public.menu_items drop constraint if exists menu_items_price_check;
alter table public.menu_items add constraint menu_items_price_check check (open_price or price > 0);

create table if not exists public.orders (
  id text primary key,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null,
  created_by_email text not null default '',
  customer text not null,
  table_name text not null default '',
  pax integer check (pax is null or (pax >= 1 and pax <= 99)),
  payment text not null check (payment in ('CASH', 'QRIS')),
  subtotal integer not null check (subtotal >= 0),
  discount_type text not null default 'none' check (discount_type in ('none', 'amount', 'percent')),
  discount_value integer not null default 0,
  discount_amount integer not null default 0,
  total integer not null check (total >= 0),
  cash_received integer,
  change_amount integer not null default 0,
  items jsonb not null default '[]'::jsonb,
  is_mock boolean not null default false
);

create table if not exists public.order_counters (
  day_code text primary key,
  last_seq integer not null default 0
);

create table if not exists public.shop_settings (
  id integer primary key check (id = 1),
  qris_image text not null default '',
  updated_at timestamptz not null default now()
);

insert into public.shop_settings (id, qris_image)
values (1, '')
on conflict (id) do nothing;

create or replace function public.is_owner()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'owner'
  );
$$;

-- First registered user becomes owner; later staff default to cashier.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  perform pg_advisory_xact_lock(8842101);
  if exists (select 1 from public.profiles where role = 'owner') then
    v_role := 'cashier';
  else
    v_role := 'owner';
  end if;

  insert into public.profiles (id, email, role)
  values (new.id, coalesce(new.email, ''), v_role)
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill profiles for users created before this script ran.
insert into public.profiles (id, email, role)
select
  u.id,
  coalesce(u.email, ''),
  case
    when not exists (select 1 from public.profiles where role = 'owner')
      and row_number() over (order by u.created_at asc) = 1
    then 'owner'
    else 'cashier'
  end
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id);

-- Generates collision-free daily order IDs in Asia/Jakarta time.
create or replace function public.create_order(
  p_customer text,
  p_table_name text,
  p_pax integer,
  p_payment text,
  p_subtotal integer,
  p_discount_type text,
  p_discount_value integer,
  p_discount_amount integer,
  p_total integer,
  p_cash_received integer,
  p_change_amount integer,
  p_items jsonb
)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_day_code text;
  v_seq integer;
  v_id text;
  v_row public.orders;
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  select coalesce(email, '') into v_email from public.profiles where id = v_uid;
  if v_email is null then
    select coalesce(email, '') into v_email from auth.users where id = v_uid;
  end if;

  v_day_code := to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD');

  insert into public.order_counters (day_code, last_seq)
  values (v_day_code, 1)
  on conflict (day_code)
  do update set last_seq = public.order_counters.last_seq + 1
  returning last_seq into v_seq;

  v_id := 'AKR-' || v_day_code || '-' || lpad(v_seq::text, 4, '0');

  insert into public.orders (
    id, created_by, created_by_email, customer, table_name, pax, payment,
    subtotal, discount_type, discount_value, discount_amount, total,
    cash_received, change_amount, items, is_mock
  )
  values (
    v_id, v_uid, coalesce(v_email, ''), p_customer, coalesce(p_table_name, ''), p_pax, p_payment,
    p_subtotal, coalesce(p_discount_type, 'none'), coalesce(p_discount_value, 0), coalesce(p_discount_amount, 0), p_total,
    p_cash_received, coalesce(p_change_amount, 0), coalesce(p_items, '[]'::jsonb), false
  )
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.create_order(
  text, text, integer, text, integer, text, integer, integer, integer, integer, integer, jsonb
) to authenticated;

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.menu_items enable row level security;
alter table public.orders enable row level security;
alter table public.order_counters enable row level security;
alter table public.shop_settings enable row level security;

drop policy if exists "profiles_select_own_or_owner" on public.profiles;
create policy "profiles_select_own_or_owner" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_owner());

drop policy if exists "profiles_update_owner" on public.profiles;
create policy "profiles_update_owner" on public.profiles
  for update to authenticated
  using (public.is_owner())
  with check (public.is_owner());

drop policy if exists "categories_select_auth" on public.categories;
create policy "categories_select_auth" on public.categories
  for select to authenticated using (true);

drop policy if exists "categories_write_owner" on public.categories;
create policy "categories_write_owner" on public.categories
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

drop policy if exists "menu_items_select_auth" on public.menu_items;
create policy "menu_items_select_auth" on public.menu_items
  for select to authenticated using (true);

drop policy if exists "menu_items_write_owner" on public.menu_items;
create policy "menu_items_write_owner" on public.menu_items
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

drop policy if exists "orders_select_auth" on public.orders;
create policy "orders_select_auth" on public.orders
  for select to authenticated using (true);

drop policy if exists "orders_delete_owner" on public.orders;
create policy "orders_delete_owner" on public.orders
  for delete to authenticated
  using (public.is_owner());

drop policy if exists "orders_insert_owner" on public.orders;
create policy "orders_insert_owner" on public.orders
  for insert to authenticated
  with check (public.is_owner());

drop policy if exists "shop_settings_select_auth" on public.shop_settings;
create policy "shop_settings_select_auth" on public.shop_settings
  for select to authenticated using (true);

drop policy if exists "shop_settings_write_owner" on public.shop_settings;
create policy "shop_settings_write_owner" on public.shop_settings
  for all to authenticated
  using (public.is_owner())
  with check (public.is_owner());

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'categories'
  ) then
    alter publication supabase_realtime add table public.categories;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'menu_items'
  ) then
    alter publication supabase_realtime add table public.menu_items;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'orders'
  ) then
    alter publication supabase_realtime add table public.orders;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'shop_settings'
  ) then
    alter publication supabase_realtime add table public.shop_settings;
  end if;
end $$;

insert into public.categories (name, group_type, sort_order) values
  ('Coffee', 'drink', 1),
  ('Non-Coffee', 'drink', 2),
  ('Mocktails', 'drink', 3),
  ('Food', 'food', 4),
  ('Bundling', 'bundling', 5)
on conflict (name) do nothing;

insert into public.menu_items (id, name, category, price, description, type, components, active, deleted, image) values
  ('seed-espresso', 'Espresso', 'Coffee', 22000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-kopi-susu', 'Kopi Susu Akral', 'Coffee', 28000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-americano', 'Americano', 'Coffee', 26000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-cappuccino', 'Cappuccino', 'Coffee', 32000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-matcha', 'Matcha Latte', 'Non-Coffee', 34000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-chocolate', 'Chocolate', 'Non-Coffee', 30000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-lemon-tea', 'Lemon Tea', 'Tea', 24000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-croissant', 'Butter Croissant', 'Pastry', 26000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-banana-bread', 'Banana Bread', 'Pastry', 22000, '', 'single', '[]'::jsonb, true, false, ''),
  ('seed-toast', 'Akral Toast', 'Food', 36000, '', 'single', '[]'::jsonb, true, false, '')
on conflict (id) do nothing;
