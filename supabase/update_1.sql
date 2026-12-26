-- City Parcel PK: update 1. For a project that already runs the first setup.sql.
-- Paste this whole file into Supabase, SQL Editor, and press Run. It is safe to run it again.
-- It keeps all data. It adds the missing columns and tables, replaces the functions and changes the parcel rules.
-- It deletes nothing. If old rows would break the new rules, a check in part 7 stops the script with a message.
-- Run the script once in full. If it stops, fix those rows (the message says which) and run it again.
-- This file is setup.sql plus the columns that an old project lacks. Keep the functions the same as setup.sql
-- (a test checks this). A new project runs setup.sql only.

-- ============ 1. Tables ============

create schema if not exists private; -- helpers that the app cannot call by itself

-- Keep these two the same as feePercent and holdDays in lib/config.dart.
create or replace function private.fee_percent() returns int language sql immutable set search_path = '' as $$ select 10 $$;
create or replace function private.hold_time() returns interval language sql immutable set search_path = '' as $$ select interval '3 days' $$;

create table if not exists public.cities (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 40),
  urdu text not null default '' check (char_length(urdu) <= 40),
  open boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists cities_name on public.cities (lower(name));

-- login_id is empty when the admin added the person and they have not signed up yet.
create table if not exists public.members (
  id uuid primary key default gen_random_uuid(),
  login_id uuid unique references auth.users (id) on delete set null,
  name text not null check (char_length(name) between 2 and 60),
  email text not null default '',
  phone text not null default '',
  role text not null check (role in ('buyer', 'seller', 'admin')),
  city_id uuid not null references public.cities (id),
  active boolean not null default true,
  shop_name text,
  shop_about text,
  shop_location text,
  shop_link text,
  check_state text not null default 'verified' check (check_state in ('waiting', 'verified', 'refused')),
  address text not null default '' check (char_length(address) <= 200),
  avatar text not null default '' check (char_length(avatar) <= 200000), -- small JPEG as base64 text, or empty
  notify boolean not null default true, -- false: no notices for this person
  created_at timestamptz not null default now(),
  check (role <> 'seller' or (shop_name is not null and shop_about is not null and shop_location is not null and shop_link is not null))
);
create unique index if not exists members_email on public.members (lower(email)) where email <> '';

-- Update 1 only: columns that a project from the first setup.sql does not have. A new project gets them from the create table above.
alter table public.members add column if not exists address text not null default '' check (char_length(address) <= 200);
alter table public.members add column if not exists avatar text not null default '' check (char_length(avatar) <= 200000);
alter table public.members add column if not exists notify boolean not null default true;

create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.members (id),
  city_id uuid not null references public.cities (id),
  title text not null check (char_length(title) between 3 and 80),
  category text not null check (char_length(category) between 1 and 40),
  condition text not null check (char_length(condition) between 1 and 40),
  old_price int not null check (old_price between 1 and 1000000),
  new_price int not null check (new_price >= 1 and new_price < old_price),
  photo text not null default '', -- the place of the photo in Storage, or empty
  status text not null default 'live' check (status in ('live', 'sold', 'back', 'removed')),
  live_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists items_shop on public.items (status, live_at);
create index if not exists items_seller on public.items (seller_id);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items (id),
  seller_id uuid not null references public.members (id),
  buyer_id uuid not null references public.members (id),
  buyer_name text not null,
  phone text not null,
  address text not null check (char_length(address) between 8 and 200),
  price int not null,
  fee int not null,
  status text not null default 'ordered' check (status in ('ordered', 'accepted', 'sent', 'delivered', 'returned', 'cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists orders_item on public.orders (item_id);
create index if not exists orders_seller on public.orders (seller_id);
create index if not exists orders_buyer on public.orders (buyer_id);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items (id),
  member_id uuid not null references public.members (id),
  reason text not null check (char_length(reason) between 3 and 300),
  done boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index if not exists reports_once on public.reports (item_id, member_id) where not done;

-- Messages in the app for one person. Only the database writes them, through the functions in part 4.
create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id) on delete cascade,
  text text not null check (char_length(text) between 1 and 500),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists notices_member on public.notices (member_id, created_at);

-- ============ 2. Helpers ============

-- The member who is logged in. Empty if nobody is, or if the admin blocked them.
create or replace function private.my_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.members where login_id = (select auth.uid()) and active
$$;

create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members where login_id = (select auth.uid()) and active and role = 'admin')
$$;

create or replace function private.can_sell(member uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members where id = member and active and role = 'seller' and check_state = 'verified')
$$;

create or replace function private.i_ordered(item uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.orders where item_id = item and buyer_id = private.my_id())
$$;

-- The app reads this like a column: true when the days on sale are over.
create or replace function public.over(i public.items) returns boolean
language sql stable set search_path = '' as $$ select i.status = 'live' and i.live_at <= now() - private.hold_time() $$;

-- Stops with a message if the person who calls does not have this role.
create or replace function private.need(wanted text) returns public.members
language plpgsql stable security definer set search_path = '' as $$
declare m public.members;
begin
  select * into m from public.members where login_id = auth.uid();
  if m.id is null then raise exception 'Please log in first.'; end if;
  if not m.active then raise exception 'This account is blocked. Please contact the admin.'; end if;
  if m.role <> wanted then raise exception 'Your account cannot do this.'; end if;
  return m;
end $$;

create or replace function private.clean(value text, label text, shortest int, longest int) returns text
language plpgsql immutable set search_path = '' as $$
declare t text := btrim(coalesce(value, ''), E' \t\r\n');
begin
  if char_length(t) < shortest then raise exception '% is too short.', label; end if;
  if char_length(t) > longest then raise exception '% is too long.', label; end if;
  return t;
end $$;

create or replace function private.need_open_city(city uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.cities where id = city and open) then raise exception 'Choose a city that is open.'; end if;
end $$;

-- Checks the shop details: {"name", "about", "location", "link"}.
create or replace function private.clean_shop(shop jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare link text := private.clean(shop ->> 'link', 'Website or social media link', 5, 200);
begin
  if link !~ '^(https?://)?[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+(/\S*)?$' then raise exception 'Write the link like facebook.com/yourshop.'; end if;
  return jsonb_build_object(
    'name', private.clean(shop ->> 'name', 'Shop name', 2, 60),
    'about', private.clean(shop ->> 'about', 'Shop details', 5, 300),
    'location', private.clean(shop ->> 'location', 'Shop location', 5, 200),
    'link', link);
end $$;

-- Writes a notice for one person, if that person has notices switched on.
create or replace function private.notify(to_member uuid, msg text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.notices (member_id, text)
  select m.id, msg from public.members m where m.id = to_member and m.notify;
end $$;

-- Writes the same notice for every active admin who has notices switched on.
create or replace function private.notify_admins(msg text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.notices (member_id, text)
  select m.id, msg from public.members m where m.role = 'admin' and m.active and m.notify;
end $$;

-- ============ 3. Who can read what ============

alter table public.cities enable row level security;
alter table public.members enable row level security;
alter table public.items enable row level security;
alter table public.orders enable row level security;
alter table public.reports enable row level security;
alter table public.notices enable row level security;

drop policy if exists "everyone sees cities" on public.cities;
create policy "everyone sees cities" on public.cities for select to anon, authenticated using (true);

drop policy if exists "own account, or admin" on public.members;
create policy "own account, or admin" on public.members for select to authenticated
  using (login_id = (select auth.uid()) or (select private.is_admin()));

drop policy if exists "items on sale" on public.items;
create policy "items on sale" on public.items for select to anon, authenticated
  using (status = 'live' and live_at > now() - private.hold_time() and private.can_sell(seller_id)
    and exists (select 1 from public.cities c where c.id = city_id and c.open));

drop policy if exists "own items, ordered items, or admin" on public.items;
create policy "own items, ordered items, or admin" on public.items for select to authenticated
  using (seller_id = (select private.my_id()) or private.i_ordered(id) or (select private.is_admin()));

-- An order holds an address and a phone number, so not even the admin reads it.
drop policy if exists "the buyer and the seller" on public.orders;
create policy "the buyer and the seller" on public.orders for select to authenticated
  using (buyer_id = (select private.my_id()) or seller_id = (select private.my_id()));

drop policy if exists "own reports, or admin" on public.reports;
create policy "own reports, or admin" on public.reports for select to authenticated
  using (member_id = (select private.my_id()) or (select private.is_admin()));

drop policy if exists "own notices" on public.notices;
create policy "own notices" on public.notices for select to authenticated
  using (member_id = (select private.my_id()));

revoke all on public.cities, public.members, public.items, public.orders, public.reports, public.notices from public, anon, authenticated;
grant select on public.cities, public.items to anon, authenticated;
grant select on public.members, public.orders, public.reports, public.notices to authenticated;

-- What everyone may know about a shop: its name, and if it can sell now. Never its location or link.
create or replace function public.sellers() returns table (id uuid, shop_name text, city_id uuid, can_sell boolean)
language sql stable security definer set search_path = '' as $$
  select m.id, m.shop_name, m.city_id, m.active from public.members m where m.role = 'seller' and m.check_state = 'verified'
$$;

create or replace function public.fees_earned() returns bigint
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.need('admin');
  return (select coalesce(sum(fee), 0) from public.orders where status = 'delivered');
end $$;

-- ============ 4. What people can do ============

-- The last step of sign up, after the email was proved by the code.
-- If the admin already added this email, the person gets the role that the admin chose.
create or replace function public.join_app(full_name text, wanted_role text, city uuid, shop jsonb default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  person text;
  m public.members;
  s jsonb;
begin
  select lower(email) into person from auth.users where id = auth.uid() and email_confirmed_at is not null and not is_anonymous;
  if coalesce(person, '') = '' then raise exception 'Please verify your email first.'; end if;
  if exists (select 1 from public.members where login_id = auth.uid()) then return; end if;

  select * into m from public.members where lower(email) = person for update;
  if m.id is not null then
    if m.login_id is not null then raise exception 'This email already has an account. Please log in.'; end if;
    update public.members set login_id = auth.uid(), name = private.clean(full_name, 'Full name', 2, 60) where id = m.id;
    return;
  end if;

  if wanted_role is null or wanted_role not in ('buyer', 'seller') then raise exception 'Only an admin can add this type of member.'; end if;
  perform private.need_open_city(city);
  if wanted_role = 'seller' then s := private.clean_shop(shop); end if;
  insert into public.members (login_id, name, email, role, city_id, shop_name, shop_about, shop_location, shop_link, check_state)
  values (auth.uid(), private.clean(full_name, 'Full name', 2, 60), person, wanted_role, city,
    s ->> 'name', s ->> 'about', s ->> 'location', s ->> 'link', case when wanted_role = 'seller' then 'waiting' else 'verified' end);
  if wanted_role = 'seller' then perform private.notify_admins('New seller to check: ' || (s ->> 'name') || '.'); end if;
end $$;

-- The new member then signs up with the same email. A seller added here is already verified.
create or replace function public.add_member(full_name text, member_email text, member_role text, city uuid, shop jsonb default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  person text := lower(btrim(coalesce(member_email, '')));
  s jsonb;
begin
  perform private.need('admin');
  if person !~ '^[^\s@]+@[a-z0-9_-]+(\.[a-z0-9_-]+)+$' or char_length(person) > 200 then raise exception 'Write the email like name@example.com.'; end if;
  if member_role is null or member_role not in ('buyer', 'seller', 'admin') then raise exception 'Choose the type of member.'; end if;
  if exists (select 1 from public.members where lower(email) = person) then raise exception 'This email already has an account. Please log in.'; end if;
  perform private.need_open_city(city);
  if member_role = 'seller' then s := private.clean_shop(shop); end if;
  insert into public.members (name, email, role, city_id, shop_name, shop_about, shop_location, shop_link)
  values (private.clean(full_name, 'Full name', 2, 60), person, member_role, city, s ->> 'name', s ->> 'about', s ->> 'location', s ->> 'link');
end $$;

create or replace function public.check_seller(member uuid, verify boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.need('admin');
  update public.members set check_state = case when verify then 'verified' else 'refused' end
  where id = member and role = 'seller' and check_state = 'waiting';
  if not found then raise exception 'This seller was already checked.'; end if;
  if verify then perform private.notify(member, 'Your shop is verified. You can sell now.'); end if;
end $$;

-- A refused seller corrects the details and asks again.
create or replace function public.send_shop_again(shop jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  s jsonb := private.clean_shop(shop);
begin
  update public.members
  set shop_name = s ->> 'name', shop_about = s ->> 'about', shop_location = s ->> 'location', shop_link = s ->> 'link', check_state = 'waiting'
  where id = me.id and check_state = 'refused';
  if not found then raise exception 'Your details were already sent.'; end if;
  perform private.notify_admins('New seller to check: ' || (s ->> 'name') || '.');
end $$;

-- The shop details of a seller. A new name or link makes the admin check the shop again.
create or replace function public.update_my_shop(shop jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  s jsonb := private.clean_shop(shop);
  again boolean;
begin
  again := (s ->> 'name') is distinct from me.shop_name or (s ->> 'link') is distinct from me.shop_link;
  update public.members
  set shop_name = s ->> 'name', shop_about = s ->> 'about', shop_location = s ->> 'location', shop_link = s ->> 'link',
    check_state = case when again then 'waiting' else check_state end
  where id = me.id;
  if again then perform private.notify_admins('New seller to check: ' || (s ->> 'name') || '.'); end if;
end $$;

create or replace function public.set_member_active(member uuid, is_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare me public.members := private.need('admin');
begin
  if member = me.id then raise exception 'You cannot block yourself.'; end if;
  update public.members set active = is_active where id = member;
end $$;

create or replace function public.add_city(city_name text, city_urdu text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare n text;
begin
  perform private.need('admin');
  n := private.clean(city_name, 'City name', 2, 40);
  if exists (select 1 from public.cities where lower(name) = lower(n)) then raise exception '% is already in the list.', n; end if;
  insert into public.cities (name, urdu) values (n, private.clean(city_urdu, 'Urdu name', 0, 40));
end $$;

create or replace function public.set_city_open(city uuid, is_open boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.need('admin');
  update public.cities set open = is_open where id = city;
end $$;

-- The Terms version the seller must confirm for own stock. Must equal ownStockTermsVersion in lib/config.dart.
-- Defined before the revoke on the private schema (below), so nobody can call it directly.
create or replace function private.own_stock_terms() returns text
language sql immutable set search_path = '' as $$ select 'own-stock-v1'::text $$;

-- The version before the declaration had 7 arguments. Drop it, so no old way in remains.
drop function if exists public.add_item(text, text, text, uuid, int, int, text);
-- The version before the Terms version had a boolean. Drop it, so no old way in remains.
drop function if exists public.add_item(text, text, text, uuid, int, int, text, boolean);
create or replace function public.add_item(item_title text, item_category text, item_condition text, city uuid, price_before int, price_now int, item_photo text default '', item_terms_version text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  pid uuid;
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  if price_before is null or price_now is null or price_now < 1 or price_before > 1000000 then raise exception 'The price must be a number from 1 to 1,000,000.'; end if;
  if price_now >= price_before then raise exception 'The new price must be lower than the old price.'; end if;
  if coalesce(item_photo, '') <> '' and item_photo !~ ('^' || auth.uid()::text || '/[A-Za-z0-9._-]+$') then raise exception 'The photo could not be used. Try another one.'; end if;
  -- The photo must already be uploaded to Storage, and be at most 400,000 bytes (itemPhotoBytes). A missing size counts as too big.
  -- The cast to a number happens only when the stored size is plain digits (CASE). A missing, null or malformed size matches no row, so the photo is refused.
  if coalesce(item_photo, '') <> '' and not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'photos' and o.name = item_photo
      and case when (o.metadata ->> 'size') ~ '^[0-9]{1,15}$' then (o.metadata ->> 'size')::bigint end <= 400000
  ) then raise exception 'The photo could not be used. Try another one.'; end if;
  -- The seller confirms that this is their own stock (or stock they may sell). This records the promise;
  -- it does not prove ownership. A refused or returned COD parcel never comes through here.
  -- The seller must confirm the current Terms version. Any other or missing version is refused.
  if coalesce(item_terms_version, '') <> private.own_stock_terms() then raise exception 'Please confirm that this is your own stock. Refused or returned parcels go in My parcels.'; end if;
  perform private.need_open_city(city);
  -- Every listing comes from a parcel. Ordinary stock is a parcel of its own (source inventory): no courier
  -- evidence and no admin approval, and it is on sale at once.
  insert into public.parcels (seller_id, source, title, city_id, declared_at, declared_terms)
  values (me.id, 'inventory', private.clean(item_title, 'Item name', 3, 80), city, now(), item_terms_version)
  returning id into pid;
  insert into public.parcel_events (parcel_id, from_status, to_status, note, actor_id) values (pid, 'none', 'registered', 'Registered by the seller.', me.id);
  perform private.parcel_go(pid, 'authorized', 'Own stock of the seller. No document needed.', me.id);
  insert into public.items (seller_id, city_id, title, category, condition, old_price, new_price, photo, parcel_id)
  values (me.id, city, private.clean(item_title, 'Item name', 3, 80), private.clean(item_category, 'Type', 1, 40),
    private.clean(item_condition, 'Condition', 1, 40), price_before, price_now, coalesce(item_photo, ''), pid);
  perform private.parcel_go(pid, 'listed', 'Listed for sale.', me.id);
end $$;

-- An item is "back" when it was returned, or when its days on sale are over.
create or replace function public.sell_again(item uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me public.members := private.need('seller');
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  -- Listings whose days are over go back first, so the parcel moves at once (same as the expiry in private.close_expired).
  perform private.close_expired();
  -- A returned COD parcel waits for a new document before it can be sold again.
  if exists (select 1 from public.items i join public.parcels pa on pa.id = i.parcel_id
    where i.id = item and i.seller_id = me.id and i.status = 'back' and pa.status = 'awaiting_evidence') then
    raise exception 'This parcel needs a new document first. Send one from My parcels.';
  end if;
  -- An old listing made before the parcel rule has no parcel. It is not put on sale again: add the item again as own stock.
  if exists (select 1 from public.items i where i.id = item and i.seller_id = me.id and i.parcel_id is null) then raise exception 'This old listing has no parcel. Add the item again as your own stock.'; end if;
  -- Same rule as Store.sellAgain and Item.canSellAgainAt in lib/data: own item, open city, and back or past its days on sale.
  update public.items i set status = 'live', live_at = now()
  where i.id = item and i.seller_id = me.id
    and (i.status = 'back' or (i.status = 'live' and i.live_at <= now() - private.hold_time()))
    and exists (select 1 from public.cities c where c.id = i.city_id and c.open);
  if not found then raise exception 'This item cannot be put on sale again.'; end if;
end $$;

-- The item is locked while this runs, so two people cannot buy the same parcel.
create or replace function public.place_order(item uuid, delivery_address text, delivery_phone text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('buyer');
  i public.items;
begin
  if delivery_phone is null or delivery_phone !~ '^03[0-9]{9}$' then raise exception 'Write the mobile number like 03001234567.'; end if;
  select * into i from public.items where id = item for update;
  if i.id is null or i.status <> 'live' or i.live_at <= now() - private.hold_time() or not private.can_sell(i.seller_id)
    or not exists (select 1 from public.cities where id = i.city_id and open)
    or (i.parcel_id is not null and not exists (select 1 from public.parcels pa where pa.id = i.parcel_id and pa.status = 'listed'))
  then raise exception 'Sorry, this item is no longer on sale.'; end if;
  insert into public.orders (item_id, seller_id, buyer_id, buyer_name, phone, address, price, fee)
  values (i.id, i.seller_id, me.id, me.name, delivery_phone, private.clean(delivery_address, 'Address', 8, 200),
    i.new_price, round(i.new_price * private.fee_percent() / 100.0));
  update public.items set status = 'sold' where id = i.id;
  perform private.notify(i.seller_id, 'New order for ' || i.title || ' from ' || me.name || '.');
end $$;

-- The seller moves the order. The buyer can only cancel, before it is sent.
create or replace function public.move_order(order_id uuid, new_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := private.my_id();
  o public.orders;
  allowed text[];
  t text;
begin
  if me is null then raise exception 'Please log in first.'; end if;
  select * into o from public.orders where id = order_id for update;
  allowed := case o.status when 'ordered' then array['accepted', 'cancelled'] when 'accepted' then array['sent', 'cancelled']
    when 'sent' then array['delivered', 'returned'] else array[]::text[] end;
  if o.id is null or new_status is null or not (new_status = any (allowed)) or not (o.seller_id = me or (o.buyer_id = me and new_status = 'cancelled'))
  then raise exception 'You cannot change this order.'; end if;
  update public.orders set status = new_status where id = o.id;
  select i.title into t from public.items i where i.id = o.item_id;
  if new_status = 'cancelled' then
    update public.items set status = 'live', live_at = now() where id = o.item_id;
    if o.buyer_id = me then perform private.notify(o.seller_id, 'The buyer cancelled the order for ' || t || '.');
    else perform private.notify(o.buyer_id, 'The seller cancelled your order for ' || t || '.'); end if;
  end if;
  if new_status = 'returned' then update public.items set status = 'back' where id = o.item_id; end if;
  if new_status in ('accepted', 'sent', 'delivered') then perform private.notify(o.buyer_id, 'Your order for ' || t || ' is ' || new_status || '.'); end if;
end $$;

create or replace function public.report_item(item uuid, why text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('buyer');
  t text;
begin
  -- Only the reasons in the fixed list are accepted (reportReasons in lib/config.dart).
  if private.report_kind(why) is null then raise exception 'Choose a reason from the list.'; end if;
  insert into public.reports (item_id, member_id, reason) values (item, me.id, private.clean(why, 'Reason', 3, 300));
  select i.title into t from public.items i where i.id = item;
  perform private.notify_admins('New report on "' || t || '".');
exception
  when unique_violation then raise exception 'You already reported this item.';
  when foreign_key_violation then raise exception 'This item is not here any more.';
end $$;

-- Name, mobile number, address and city of the person who is logged in. The role cannot be changed here.
create or replace function public.update_my_profile(full_name text, member_phone text, member_address text, city uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := private.my_id();
  ph text := coalesce(member_phone, '');
begin
  if me is null then raise exception 'Please log in first.'; end if;
  if ph <> '' and ph !~ '^03[0-9]{9}$' then raise exception 'Write the mobile number like 03001234567.'; end if;
  if ph <> '' and exists (select 1 from public.members where phone = ph and id <> me) then raise exception 'This mobile number already has an account. Please log in.'; end if;
  -- A member may keep their own city even when it is closed. Any other city must be open.
  if city is distinct from (select m.city_id from public.members m where m.id = me) then perform private.need_open_city(city); end if;
  update public.members
  set name = private.clean(full_name, 'Full name', 2, 60), phone = ph, address = private.clean(member_address, 'Address', 0, 200), city_id = city
  where id = me;
end $$;

-- The picture as small base64 text. Pass '' to remove it.
create or replace function public.set_my_photo(photo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := private.my_id();
  n bigint;
begin
  if me is null then raise exception 'Please log in first.'; end if;
  if coalesce(photo, '') <> '' then
    if char_length(photo) > 200000 or photo !~ '^[A-Za-z0-9+/=]+$' then
      raise exception 'The picture could not be saved. Try another one.';
    end if;
    -- The real size of the picture: the decoded bytes must be at most 100,000 (profilePhotoBytes in lib/config.dart).
    begin
      n := octet_length(decode(photo, 'base64'));
    exception when others then
      n := null; -- not valid base64
    end;
    if n is null or n > 100000 then raise exception 'The picture could not be saved. Try another one.'; end if;
  end if;
  update public.members set avatar = coalesce(photo, '') where id = me;
end $$;

-- Notices on or off for this person.
create or replace function public.set_notifications(notify_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := private.my_id();
begin
  if me is null then raise exception 'Please log in first.'; end if;
  update public.members set notify = coalesce(notify_on, notify) where id = me;
end $$;

-- After the code for a new email is right, the members table gets the new email.
create or replace function public.sync_my_email() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := private.my_id();
  person text;
begin
  if me is null then raise exception 'Please log in first.'; end if;
  select lower(u.email) into person from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
  if coalesce(person, '') = '' then raise exception 'Please verify your email first.'; end if;
  if exists (select 1 from public.members where lower(email) = person and id <> me) then raise exception 'This email already has an account. Please log in.'; end if;
  update public.members set email = person where id = me;
end $$;

-- Marks all notices of this person as read.
create or replace function public.mark_notices_read() returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := private.my_id();
begin
  if me is null then raise exception 'Please log in first.'; end if;
  update public.notices set is_read = true where member_id = me and not is_read;
end $$;

-- The kind of a report reason. 'custody' = the parcel itself may be wrong (needs new evidence after a removal),
-- 'conduct' = the seller's behaviour, 'listing' = an ordinary listing problem. Any other text is not a reason (null).
-- The same list is reportReasons in lib/config.dart (a test checks it).
create or replace function private.report_kind(reason text) returns text
language sql immutable set search_path = '' as $$
  select case reason
    when 'Fake or wrong item' then 'custody'
    when 'Photo does not match' then 'custody'
    when 'Not allowed to be sold' then 'custody'
    when 'Seller asked for money first' then 'conduct'
    when 'Wrong price or description' then 'listing'
    else null end
$$;

-- The kind of an admin removal, from the open reports of the item. Any custody (or unknown) reason makes it custody.
-- Conduct beats listing. With no open report at all, it is custody (the safer choice).
create or replace function private.removal_kind(item uuid) returns text
language sql stable set search_path = '' as $$
  select case
    when exists (select 1 from public.reports r where r.item_id = item and not r.done and coalesce(private.report_kind(r.reason), 'custody') = 'custody') then 'custody'
    when exists (select 1 from public.reports r where r.item_id = item and not r.done and private.report_kind(r.reason) = 'conduct') then 'conduct'
    when exists (select 1 from public.reports r where r.item_id = item and not r.done and private.report_kind(r.reason) = 'listing') then 'listing'
    else 'custody' end
$$;

-- Closes every open report on the same item. Removing needs a reason for the seller (3 to 200 letters).
-- The kind is worked out before the reports are closed, and the item changes in one update with its kind and reason.
drop function if exists public.close_report(uuid, boolean);
create or replace function public.close_report(report uuid, remove_item boolean, seller_reason text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  target uuid;
  kind text;
  why text := trim(coalesce(seller_reason, ''));
begin
  perform private.need('admin');
  select r.item_id into target from public.reports r where r.id = report;
  if target is null then raise exception 'This report is not here any more.'; end if;
  if remove_item then
    if char_length(why) < 3 or char_length(why) > 200 then raise exception 'Write a short reason for the seller, 3 to 200 letters.'; end if;
    kind := private.removal_kind(target);
  end if;
  update public.reports set done = true where item_id = target and not done;
  -- The kind and the reason go into item_removals first, because the listing trigger reads them when the status changes.
  -- A listing that is already sold or removed is not changed (no row is written for it).
  if remove_item and exists (select 1 from public.items i where i.id = target and i.status in ('live', 'back')) then
    insert into public.item_removals (item_id, kind, reason, actor_id) values (target, kind, why, (select private.my_id()));
    update public.items set status = 'removed' where id = target;
  end if;
end $$;

-- Nobody can call a function unless it is written here.
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function
  public.sellers(), public.over(public.items), public.fees_earned(), public.join_app(text, text, uuid, jsonb), public.add_member(text, text, text, uuid, jsonb),
  public.check_seller(uuid, boolean), public.send_shop_again(jsonb), public.set_member_active(uuid, boolean),
  public.add_city(text, text), public.set_city_open(uuid, boolean), public.add_item(text, text, text, uuid, int, int, text, text),
  public.sell_again(uuid), public.place_order(uuid, text, text), public.move_order(uuid, text),
  public.report_item(uuid, text), public.close_report(uuid, boolean, text),
  public.update_my_profile(text, text, text, uuid), public.update_my_shop(jsonb), public.set_my_photo(text),
  public.set_notifications(boolean), public.sync_my_email(), public.mark_notices_read()
from public, anon;
grant execute on function
  public.fees_earned(), public.join_app(text, text, uuid, jsonb), public.add_member(text, text, text, uuid, jsonb),
  public.check_seller(uuid, boolean), public.send_shop_again(jsonb), public.set_member_active(uuid, boolean),
  public.add_city(text, text), public.set_city_open(uuid, boolean), public.add_item(text, text, text, uuid, int, int, text, text),
  public.sell_again(uuid), public.place_order(uuid, text, text), public.move_order(uuid, text),
  public.report_item(uuid, text), public.close_report(uuid, boolean, text),
  public.update_my_profile(text, text, text, uuid), public.update_my_shop(jsonb), public.set_my_photo(text),
  public.set_notifications(boolean), public.sync_my_email(), public.mark_notices_read()
to authenticated;
grant execute on function public.sellers(), public.over(public.items) to anon, authenticated;
-- The reading rules in part 3 use these.
grant usage on schema private to anon, authenticated;
grant execute on function private.hold_time(), private.can_sell(uuid), private.my_id(), private.is_admin(), private.i_ordered(uuid) to anon, authenticated;

-- ============ 5. Photos ============

-- Item photos only. Storage refuses any file over 400,000 bytes, the same as itemPhotoBytes in lib/config.dart.
-- (Profile pictures are not stored here. They are base64 text in members.avatar.)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 400000, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "verified sellers add photos to their own folder" on storage.objects;
create policy "verified sellers add photos to their own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = (select auth.uid())::text and private.can_sell((select private.my_id())));

-- ============ 6. Starter cities ============

insert into public.cities (name, urdu)
values ('Karachi', 'کراچی'), ('Lahore', 'لاہور'), ('Islamabad', 'اسلام آباد'), ('Peshawar', 'پشاور')
on conflict (lower(name)) do nothing;

-- ============ 7. Parcels (Stage 2): refused parcels, documents and listings ============
-- A parcel is a COD parcel that was refused or returned, or the seller's own stock.
-- A listing is an ordinary item (items) with parcel_id set. Ordinary listings have no parcel and are not changed.
-- A courier refusal, failed delivery or return never allows resale. A COD parcel needs a document that the admin approved.
-- Only the functions below write parcels. Nobody updates parcels, parcel_events or parcel_evidence directly.

-- 7a. Tables
create table if not exists public.parcels (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.members (id),
  source text not null check (source in ('cod_return', 'inventory')),
  title text not null check (char_length(title) between 3 and 80),
  courier text not null default '' check (char_length(courier) <= 60),
  tracking_ref text not null default '' check (char_length(tracking_ref) <= 60), -- private: only the seller and the admin read it
  city_id uuid not null references public.cities (id),
  status text not null default 'registered' check (status in ('registered', 'awaiting_evidence', 'under_review', 'authorized', 'rejected', 'listed', 'sold', 'returned_to_seller')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  declared_at timestamptz, -- when the seller confirmed that ordinary stock is their own. Empty for a COD parcel
  declared_terms text, -- the Terms version the seller accepted with that confirmation (private.own_stock_terms)
  constraint parcels_id_seller unique (id, seller_id),
  check (source <> 'cod_return' or (char_length(courier) >= 2 and char_length(tracking_ref) >= 3)),
  constraint parcels_own_stock_declared check (source <> 'inventory' or (declared_at is not null and declared_terms is not null))
);
-- A project that ran an earlier version of this part has no declared_at or declared_terms column yet, and no constraint.
alter table public.parcels add column if not exists declared_at timestamptz;
alter table public.parcels add column if not exists declared_terms text;
create index if not exists parcels_seller on public.parcels (seller_id);

-- Status history. Append-only: a trigger below refuses any update or delete.
create table if not exists public.parcel_events (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.parcels (id),
  from_status text not null,
  to_status text not null,
  note text not null default '' check (char_length(note) <= 300), -- never a buyer's name, phone or address
  actor_id uuid references public.members (id),
  created_at timestamptz not null default now()
);
create index if not exists parcel_events_parcel on public.parcel_events (parcel_id, created_at);

-- Documents and photos for a parcel. Only the admin decides. The uploader cannot change the review.
create table if not exists public.parcel_evidence (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.parcels (id),
  uploader_id uuid not null references public.members (id),
  kind text not null check (kind in ('courier_release', 'parcel_photo')), -- a refusal or failed delivery notice is not a kind: it never allows resale alone
  file text not null check (char_length(file) <= 600000), -- the place in the private Storage bucket, or a small picture in the demo
  review_status text not null default 'pending' check (review_status in ('pending', 'approved', 'rejected')),
  reviewer_id uuid references public.members (id),
  review_note text not null default '' check (char_length(review_note) <= 300),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check ((review_status = 'pending') = (reviewed_at is null)),
  check (reviewer_id is null or reviewer_id <> uploader_id)
);
create index if not exists parcel_evidence_parcel on public.parcel_evidence (parcel_id);
-- Stops before any change if an old project has rows that the new rules would refuse. Nothing is deleted.
do $$
begin
  if exists (select 1 from public.parcel_evidence where kind not in ('courier_release', 'parcel_photo')) then
    raise exception 'Old document kinds were found in parcel_evidence. Nothing was deleted. Fix those rows, then run this file again.';
  end if;
  if exists (select 1 from public.parcels where source = 'inventory' and declared_at is null) then
    raise exception 'Own-stock parcels without a declaration were found. Nothing was deleted. Fix those rows, then run this file again.';
  end if;
  -- Rows declared before the Terms version was stored cannot be matched to a version. They are not changed here.
  if exists (select 1 from public.parcels where source = 'inventory' and declared_terms is null) then
    raise exception 'Own-stock parcels without a Terms version were found. Nothing was deleted. Fix those rows, then run this file again.';
  end if;
end $$;
-- The same own-stock check for a project whose parcels table existed before (the pre-check above has passed).
alter table public.parcels drop constraint if exists parcels_own_stock_declared;
alter table public.parcels add constraint parcels_own_stock_declared check (source <> 'inventory' or (declared_at is not null and declared_terms is not null));

-- Why the admin removed a listing: the kind (decides where the parcel goes, see follow_listing) and the reason for the seller.
-- The reason is private. Items are readable by buyers who ordered them, so the reason is NOT a column of items.
-- Only the seller of the item and the admin read this table. Written only by close_report.
create table if not exists public.item_removals (
  item_id uuid primary key references public.items (id),
  kind text not null check (kind in ('custody', 'conduct', 'listing')),
  reason text not null check (char_length(reason) between 3 and 200),
  actor_id uuid references public.members (id),
  created_at timestamptz not null default now()
);
-- A project that ran an earlier version has the old kinds. Replace the check so only these two kinds are allowed.
alter table public.parcel_evidence drop constraint if exists parcel_evidence_kind_check;
alter table public.parcel_evidence add constraint parcel_evidence_kind_check check (kind in ('courier_release', 'parcel_photo'));

-- A listing points at its parcel. The listing's seller must be the parcel's seller (composite key).
alter table public.items add column if not exists parcel_id uuid;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'items_parcel_owner') then
    alter table public.items add constraint items_parcel_owner foreign key (parcel_id, seller_id) references public.parcels (id, seller_id);
  end if;
end $$;
-- One listing per parcel. A removed listing does not count, so the parcel can be listed again.
create unique index if not exists items_one_listing_per_parcel on public.items (parcel_id) where parcel_id is not null and status <> 'removed';

-- Every new listing must come from a parcel. This only checks new rows (inserts). Older listings keep their state, and nothing is changed or deleted.
create or replace function private.items_need_parcel() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.parcel_id is null then raise exception 'A listing must come from a registered parcel.'; end if;
  return new;
end $$;

drop trigger if exists items_need_parcel on public.items;
create trigger items_need_parcel before insert on public.items for each row execute function private.items_need_parcel();
revoke execute on function private.items_need_parcel() from public, anon, authenticated;

-- 7b. Helpers
-- True when the person who is logged in may read this parcel: its seller, or the admin.
create or replace function private.may_see_parcel(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.parcels x where x.id = p and (x.seller_id = private.my_id() or private.is_admin()))
$$;

-- The one place where a parcel changes status. Only the allowed moves are written. Each move adds one history event.
create or replace function private.parcel_go(p uuid, target text, why text, actor uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cur text; src text;
begin
  select pa.status, pa.source into cur, src from public.parcels pa where pa.id = p for update;
  if cur is null then raise exception 'This parcel is not here any more.'; end if;
  if not exists (
    select 1 from (values
      ('registered', 'awaiting_evidence'), ('registered', 'authorized'),
      ('awaiting_evidence', 'under_review'),
      ('under_review', 'authorized'), ('under_review', 'rejected'),
      ('rejected', 'under_review'),
      ('authorized', 'listed'),
      ('listed', 'sold'), ('listed', 'authorized'), ('listed', 'rejected'),
      ('authorized', 'rejected'),
      ('sold', 'listed'), ('sold', 'returned_to_seller'),
      ('returned_to_seller', 'awaiting_evidence'), ('returned_to_seller', 'authorized')
    ) as t (from_status, to_status)
    where t.from_status = cur and t.to_status = target
  ) then raise exception 'This parcel cannot go from % to %.', cur, target; end if;
  -- Only a COD parcel waits for a document. Only ordinary stock goes on sale without one.
  if target = 'awaiting_evidence' and src <> 'cod_return' then raise exception 'Only a COD parcel waits for a document.'; end if;
  if target = 'authorized' and (cur = 'registered' or cur = 'returned_to_seller') and src <> 'inventory' then
    raise exception 'A COD parcel needs an approved document before it can be sold.';
  end if;
  -- A parcel can be authorized after a review only if an admin approved a document for it.
  if cur = 'under_review' and target = 'authorized' and not exists (
    select 1 from public.parcel_evidence e where e.parcel_id = p and e.review_status = 'approved'
  ) then raise exception 'A document must be approved before this parcel can be sold.'; end if;
  update public.parcels pa set status = target, updated_at = now() where pa.id = p;
  insert into public.parcel_events (parcel_id, from_status, to_status, note, actor_id) values (p, cur, target, why, actor);
end $$;

-- A listing keeps its parcel. Once it has one, the parcel cannot be changed.
create or replace function private.listing_parcel_fixed() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.parcel_id is not null and new.parcel_id is distinct from old.parcel_id then raise exception 'The parcel of a listing cannot be changed.'; end if;
  return new;
end $$;

drop trigger if exists listing_parcel_fixed on public.items;
create trigger listing_parcel_fixed before update on public.items for each row execute function private.listing_parcel_fixed();

-- When a listing's status moves, its parcel moves the same way. The same moves are in Store (Dart).
-- The only moves of a listing that has a parcel. Any other move is refused. The same moves are in Store (Dart).
--   live -> sold      order placed                 parcel: listed -> sold
--   sold -> live      order cancelled              parcel: sold -> listed
--   sold -> back      order returned               parcel: sold -> returned_to_seller, then awaiting_evidence (COD) or authorized (own stock)
--   live -> back      days on sale over            parcel: listed -> authorized (the seller may list it again, no new document)
--   back -> live      put on sale again            parcel: authorized -> listed
--   live -> removed   admin, ordinary reason       parcel: listed -> authorized (no new document)
--   live -> removed   admin, custody reason        parcel: listed -> rejected (new document and admin approval)
--   back -> removed   admin, custody reason        parcel: authorized -> rejected; otherwise the parcel does not move
--   back -> removed   old listing closed by relist the parcel does not move (it is listed again later)
-- A removal by the admin has a kind (item_removals.kind, written by close_report). Only a custody removal can reject a parcel.
-- Rows that are removed without a kind are not custody, so nothing moves for them. The admin's reason goes into the note.
create or replace function private.follow_listing() returns trigger
language plpgsql security definer set search_path = '' as $$
declare src text; rk text; rr text;
begin
  if new.parcel_id is null or old.status = new.status then return new; end if;
  select pa.source into src from public.parcels pa where pa.id = new.parcel_id;
  if old.status = 'live' and new.status = 'sold' then
    perform private.parcel_go(new.parcel_id, 'sold', 'Order placed.', null);
  elsif old.status = 'sold' and new.status = 'live' then
    perform private.parcel_go(new.parcel_id, 'listed', 'Order cancelled. Back on sale.', null);
  elsif old.status = 'sold' and new.status = 'back' then
    perform private.parcel_go(new.parcel_id, 'returned_to_seller', 'Order returned to the seller.', null);
    if src = 'cod_return' then
      perform private.parcel_go(new.parcel_id, 'awaiting_evidence', 'Returned. A new courier release or photo is needed before it can be sold again.', null);
    else
      perform private.parcel_go(new.parcel_id, 'authorized', 'Own stock back with the seller. No document needed.', null);
    end if;
  elsif old.status = 'back' and new.status = 'live' then
    perform private.parcel_go(new.parcel_id, 'listed', 'Listed again.', null);
  elsif old.status = 'live' and new.status = 'back' then
    perform private.parcel_go(new.parcel_id, 'authorized', 'The days on sale are over. Back with the seller.', null);
  elsif old.status = 'live' and new.status = 'removed' then
    -- The kind and reason were written to item_removals by close_report, in the same transaction, before this update.
    select r.kind, r.reason into rk, rr from public.item_removals r where r.item_id = new.id;
    -- Any removal that is not an ordinary listing or conduct problem is treated as custody (the safer choice).
    if rk is distinct from 'listing' and rk is distinct from 'conduct' then
      perform private.parcel_go(new.parcel_id, 'rejected', 'Removed by the admin for a custody concern. Reason: ' || rr, null);
    else
      perform private.parcel_go(new.parcel_id, 'authorized', 'Removed by the admin. Reason: ' || rr, null);
    end if;
  elsif old.status = 'back' and new.status = 'removed' then
    -- Only an admin custody removal moves the parcel, and only when it is authorized (a COD parcel waiting for a document is already blocked).
    -- An old listing closed when the seller lists the parcel again has no removal row, so it moves nothing.
    select r.kind, r.reason into rk, rr from public.item_removals r where r.item_id = new.id;
    if rk = 'custody' and (select pa.status from public.parcels pa where pa.id = new.parcel_id) = 'authorized' then
      perform private.parcel_go(new.parcel_id, 'rejected', 'Removed by the admin for a custody concern. Reason: ' || rr, null);
    end if;
  else
    raise exception 'This listing cannot go from % to %.', old.status, new.status;
  end if;
  return new;
end $$;

drop trigger if exists follow_listing on public.items;
create trigger follow_listing after update of status on public.items for each row execute function private.follow_listing();

-- Listings whose days on sale are over go back to the seller. Runs at the start of each write that needs it,
-- and the app calls close_expired_items() each time it loads. Only listings with a parcel are changed here;
-- old listings without a parcel keep their status (they are shown as back, and nothing else changes).
create or replace function private.close_expired() returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.items set status = 'back'
  where status = 'live' and parcel_id is not null and live_at <= now() - private.hold_time();
end $$;

create or replace function public.close_expired_items() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.close_expired();
end $$;

revoke execute on function private.follow_listing(), private.listing_parcel_fixed(), private.close_expired()
  from public, anon, authenticated;

-- The history cannot be changed. A correction is a new event.
create or replace function private.history_frozen() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Parcel history cannot be changed. Add a new event instead.';
end $$;

drop trigger if exists parcel_events_frozen on public.parcel_events;
create trigger parcel_events_frozen before update or delete on public.parcel_events for each row execute function private.history_frozen();
revoke execute on function private.history_frozen() from public, anon, authenticated;

-- 7c. Who can read what
alter table public.parcels enable row level security;
alter table public.parcel_events enable row level security;
alter table public.parcel_evidence enable row level security;

drop policy if exists "own parcels, or admin" on public.parcels;
create policy "own parcels, or admin" on public.parcels for select to authenticated
  using (seller_id = (select private.my_id()) or (select private.is_admin()));

drop policy if exists "history of own parcels, or admin" on public.parcel_events;
create policy "history of own parcels, or admin" on public.parcel_events for select to authenticated
  using ((select private.may_see_parcel(parcel_id)));

drop policy if exists "own evidence, or admin" on public.parcel_evidence;
create policy "own evidence, or admin" on public.parcel_evidence for select to authenticated
  using (uploader_id = (select private.my_id()) or (select private.is_admin()));

-- The reason for a removal: only the seller of the item and the admin. Buyers, even those who ordered it, cannot read it.
alter table public.item_removals enable row level security;
drop policy if exists "removal reason, for the seller or admin only" on public.item_removals;
create policy "removal reason, for the seller or admin only" on public.item_removals for select to authenticated
  using (
    (select private.is_admin())
    or exists (select 1 from public.items i where i.id = item_removals.item_id and i.seller_id = (select private.my_id()))
  );

-- Nobody writes these tables directly. Buyers and the public have no access at all.
revoke all on public.parcels, public.parcel_events, public.parcel_evidence, public.item_removals from public, anon, authenticated;
grant select on public.parcels, public.parcel_events, public.parcel_evidence, public.item_removals to authenticated;
revoke execute on function private.parcel_go(uuid, text, text, uuid) from public, anon, authenticated;
revoke execute on function private.may_see_parcel(uuid) from public, anon;
grant execute on function private.may_see_parcel(uuid) to authenticated;

-- 7d. Evidence files: a private bucket. No public link, no anonymous access. Only the sender and the admin read them.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('parcel-evidence', 'parcel-evidence', false, 400000, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "sellers add evidence to their own folder" on storage.objects;
create policy "sellers add evidence to their own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'parcel-evidence' and (storage.foldername(name))[1] = (select auth.uid())::text and private.can_sell((select private.my_id())));

drop policy if exists "evidence read by its sender or admin" on storage.objects;
create policy "evidence read by its sender or admin" on storage.objects for select to authenticated
  using (bucket_id = 'parcel-evidence' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select private.is_admin())));

-- 7e. Functions: each checks who calls it and the state of the parcel

-- Step 1: the seller registers a parcel. A COD parcel then waits for a document. The seller's own stock is ready at once.
-- The version before the declaration had 5 arguments. Drop it, so no old way in remains.
drop function if exists public.register_parcel(text, text, text, text, uuid);
-- The version before the Terms version had a boolean. Drop it, so no old way in remains.
drop function if exists public.register_parcel(text, text, text, text, uuid, boolean);
create or replace function public.register_parcel(parcel_source text, parcel_courier text, parcel_tracking text, parcel_title text, parcel_city uuid, parcel_terms_version text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  src text := coalesce(parcel_source, '');
  pid uuid;
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  if src not in ('cod_return', 'inventory') then raise exception 'Choose where the parcel comes from.'; end if;
  -- Own stock needs the seller's confirmation (the same as add_item). A COD parcel never goes this way without a document.
  if src = 'inventory' and coalesce(parcel_terms_version, '') <> private.own_stock_terms() then raise exception 'Please confirm that this is your own stock. Refused or returned parcels need a courier document.'; end if;
  perform private.need_open_city(parcel_city);
  insert into public.parcels (seller_id, source, title, courier, tracking_ref, city_id, declared_at, declared_terms)
  values (me.id, src, private.clean(parcel_title, 'Parcel name', 3, 80),
    case when src = 'cod_return' then private.clean(parcel_courier, 'Courier name', 2, 60) else '' end,
    case when src = 'cod_return' then private.clean(parcel_tracking, 'Tracking number', 3, 60) else '' end,
    parcel_city,
    case when src = 'inventory' then now() end,
    case when src = 'inventory' then parcel_terms_version end)
  returning id into pid;
  insert into public.parcel_events (parcel_id, from_status, to_status, note, actor_id) values (pid, 'none', 'registered', 'Registered by the seller.', me.id);
  if src = 'cod_return' then
    perform private.parcel_go(pid, 'awaiting_evidence', 'Waiting for a courier release or a photo.', me.id);
  else
    perform private.parcel_go(pid, 'authorized', 'Own stock of the seller. No document needed.', me.id);
  end if;
end $$;

-- The seller corrects the details of a parcel, until it is on sale.
create or replace function public.update_parcel_details(parcel uuid, parcel_courier text, parcel_tracking text, parcel_title text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  p public.parcels;
  c text;
  t text;
begin
  select * into p from public.parcels pa where pa.id = parcel and pa.seller_id = me.id for update;
  if p.id is null then raise exception 'This parcel is not yours.'; end if;
  if p.status in ('listed', 'sold', 'returned_to_seller') then raise exception 'This parcel is on sale or sold. Its details cannot change now.'; end if;
  c := case when p.source = 'cod_return' then private.clean(parcel_courier, 'Courier name', 2, 60) else '' end;
  t := case when p.source = 'cod_return' then private.clean(parcel_tracking, 'Tracking number', 3, 60) else '' end;
  -- Once a document is sent, the courier and the tracking number are what the admin checks. They cannot change then.
  -- (A rejected parcel may change them before it takes a new document.)
  if p.status not in ('registered', 'awaiting_evidence', 'rejected') and (c <> p.courier or t <> p.tracking_ref) then
    raise exception 'The courier and tracking number were checked with the document. They cannot change now.';
  end if;
  update public.parcels pa set
    title = private.clean(parcel_title, 'Parcel name', 3, 80),
    courier = c,
    tracking_ref = t,
    updated_at = now()
  where pa.id = p.id;
end $$;

-- Step 2: the seller sends a document or photo. The parcel then waits for the admin.
create or replace function public.add_parcel_evidence(parcel uuid, evidence_kind text, evidence_file text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  p public.parcels;
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  select * into p from public.parcels pa where pa.id = parcel and pa.seller_id = me.id for update;
  if p.id is null then raise exception 'This parcel is not yours.'; end if;
  if p.status not in ('awaiting_evidence', 'rejected') then raise exception 'No document is needed for this parcel now.'; end if;
  if evidence_kind not in ('courier_release', 'parcel_photo') then raise exception 'Choose what the document shows.'; end if;
  -- The file must be in this seller's own folder, and at most 400,000 bytes (parcelEvidenceBytes in lib/config.dart).
  if coalesce(evidence_file, '') = '' or evidence_file !~ ('^' || auth.uid()::text || '/[A-Za-z0-9._-]+$') then raise exception 'The document could not be used. Try another one.'; end if;
  if not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'parcel-evidence' and o.name = evidence_file
      and case when (o.metadata ->> 'size') ~ '^[0-9]{1,15}$' then (o.metadata ->> 'size')::bigint end <= 400000
  ) then raise exception 'The document could not be used. Try another one.'; end if;
  -- A picture can be used for one parcel only, so an approved document cannot be sent again for another parcel.
  if exists (select 1 from public.parcel_evidence pe where pe.file = evidence_file) then raise exception 'This picture was already sent. Choose a new one.'; end if;
  insert into public.parcel_evidence (parcel_id, uploader_id, kind, file) values (p.id, me.id, evidence_kind, evidence_file);
  perform private.parcel_go(p.id, 'under_review', 'The seller sent a document.', me.id);
end $$;

-- The admin approves or rejects a document. Only the admin can do this. An approved document lets the parcel be listed.
create or replace function public.review_parcel_evidence(evidence uuid, approve boolean, review_comment text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('admin');
  e public.parcel_evidence;
  note text := coalesce(review_comment, '');
begin
  select * into e from public.parcel_evidence pe where pe.id = evidence for update;
  if e.id is null then raise exception 'This document is not here any more.'; end if;
  if e.review_status <> 'pending' then raise exception 'This document was already checked.'; end if;
  if e.uploader_id = me.id then raise exception 'Your account cannot do this.'; end if;
  if char_length(note) > 300 then raise exception 'The note is too long.'; end if;
  if not approve and char_length(trim(note)) < 3 then raise exception 'Write a short reason for the seller, 3 letters or more.'; end if;
  if approve then
    update public.parcel_evidence pe set review_status = 'approved', reviewer_id = me.id, review_note = note, reviewed_at = now() where pe.id = e.id;
    perform private.parcel_go(e.parcel_id, 'authorized', 'The admin approved a document.', me.id);
  else
    update public.parcel_evidence pe set review_status = 'rejected', reviewer_id = me.id, review_note = note, reviewed_at = now() where pe.id = e.id;
    perform private.parcel_go(e.parcel_id, 'rejected', 'The admin rejected a document.', me.id);
  end if;
end $$;

-- Step 3: the seller lists an authorized parcel for sale. The listing takes the parcel's name and city.
create or replace function public.add_parcel_listing(parcel uuid, item_category text, item_condition text, price_before int, price_now int, item_photo text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  p public.parcels;
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  -- Listings whose days are over go back first. If this parcel was one of them, it is authorized now.
  perform private.close_expired();
  select * into p from public.parcels pa where pa.id = parcel and pa.seller_id = me.id for update;
  if p.id is null then raise exception 'This parcel is not yours.'; end if;
  if p.status <> 'authorized' then raise exception 'This parcel cannot be listed yet. Its document must be approved first.'; end if;
  if price_before is null or price_now is null or price_now < 1 or price_before > 1000000 then raise exception 'The price must be a number from 1 to 1,000,000.'; end if;
  if price_now >= price_before then raise exception 'The new price must be lower than the old price.'; end if;
  if coalesce(item_photo, '') <> '' and item_photo !~ ('^' || auth.uid()::text || '/[A-Za-z0-9._-]+$') then raise exception 'The photo could not be used. Try another one.'; end if;
  if coalesce(item_photo, '') <> '' and not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'photos' and o.name = item_photo
      and case when (o.metadata ->> 'size') ~ '^[0-9]{1,15}$' then (o.metadata ->> 'size')::bigint end <= 400000
  ) then raise exception 'The photo could not be used. Try another one.'; end if;
  perform private.need_open_city(p.city_id);
  if exists (select 1 from public.items i where i.parcel_id = p.id and i.status in ('live', 'sold')) then raise exception 'This parcel is already on sale.'; end if;
  -- An old listing of this parcel that ran out (back) is closed, so the parcel has one listing at a time.
  update public.items set status = 'removed' where parcel_id = p.id and status = 'back';
  begin
    insert into public.items (seller_id, city_id, title, category, condition, old_price, new_price, photo, parcel_id)
    values (me.id, p.city_id, p.title, private.clean(item_category, 'Type', 1, 40), private.clean(item_condition, 'Condition', 1, 40),
      price_before, price_now, coalesce(item_photo, ''), p.id);
  exception when unique_violation then
    raise exception 'This parcel is already on sale.';
  end;
  perform private.parcel_go(p.id, 'listed', 'Listed for sale.', me.id);
end $$;

-- Only the seller of the parcel and the admin read the history and the documents of a parcel.
revoke execute on function public.register_parcel(text, text, text, text, uuid, text), public.update_parcel_details(uuid, text, text, text),
  public.add_parcel_evidence(uuid, text, text), public.review_parcel_evidence(uuid, boolean, text), public.add_parcel_listing(uuid, text, text, int, int, text),
  public.close_expired_items()
from public, anon;
grant execute on function public.register_parcel(text, text, text, text, uuid, text), public.update_parcel_details(uuid, text, text, text),
  public.add_parcel_evidence(uuid, text, text), public.review_parcel_evidence(uuid, boolean, text), public.add_parcel_listing(uuid, text, text, int, int, text),
  public.close_expired_items()
to authenticated;

notify pgrst, 'reload schema';
