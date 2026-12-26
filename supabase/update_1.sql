-- City Parcel PK: update 1. For a project that already has the database from setup.sql.
-- Paste this whole file into Supabase, SQL Editor, and press Run. It is safe to run it again.
-- It keeps all data: it only adds columns, a table and replaces functions. It deletes nothing.
-- The same changes are in setup.sql, so a new project gets them too.

-- ============ 1. New columns and the notices table ============

-- Profile: address, a small picture (base64 text, or empty) and the on/off switch for notices.
alter table public.members add column if not exists address text not null default '' check (char_length(address) <= 200);
alter table public.members add column if not exists avatar text not null default '' check (char_length(avatar) <= 200000);
alter table public.members add column if not exists notify boolean not null default true;

-- Messages in the app for one person. Only the database writes them, through the functions below.
create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members (id) on delete cascade,
  text text not null check (char_length(text) between 1 and 500),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists notices_member on public.notices (member_id, created_at);

alter table public.notices enable row level security;
drop policy if exists "own notices" on public.notices;
create policy "own notices" on public.notices for select to authenticated
  using (member_id = (select private.my_id()));
revoke all on public.notices from public, anon, authenticated;
grant select on public.notices to authenticated;

-- ============ 2. Helpers for notices ============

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

revoke execute on function private.notify(uuid, text), private.notify_admins(text) from public, anon, authenticated;

-- ============ 3. Functions that now write notices (same job as before) ============

-- A new seller tells the admin to check the shop.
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

-- The seller sends the details again. The admin is told.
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

-- The admin verifies or refuses a shop. A verified seller is told.
create or replace function public.check_seller(member uuid, verify boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.need('admin');
  update public.members set check_state = case when verify then 'verified' else 'refused' end
  where id = member and role = 'seller' and check_state = 'waiting';
  if not found then raise exception 'This seller was already checked.'; end if;
  if verify then perform private.notify(member, 'Your shop is verified. You can sell now.'); end if;
end $$;

-- The buyer orders. The seller is told.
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
  then raise exception 'Sorry, this item is no longer on sale.'; end if;
  insert into public.orders (item_id, seller_id, buyer_id, buyer_name, phone, address, price, fee)
  values (i.id, i.seller_id, me.id, me.name, delivery_phone, private.clean(delivery_address, 'Address', 8, 200),
    i.new_price, round(i.new_price * private.fee_percent() / 100.0));
  update public.items set status = 'sold' where id = i.id;
  perform private.notify(i.seller_id, 'New order for ' || i.title || ' from ' || me.name || '.');
end $$;

-- The seller moves the order. The buyer can only cancel, before it is sent. The other person is told.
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

-- A buyer reports an item. The admins are told.
create or replace function public.report_item(item uuid, why text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('buyer');
  t text;
begin
  insert into public.reports (item_id, member_id, reason) values (item, me.id, private.clean(why, 'Reason', 3, 300));
  select i.title into t from public.items i where i.id = item;
  perform private.notify_admins('New report on "' || t || '".');
exception
  when unique_violation then raise exception 'You already reported this item.';
  when foreign_key_violation then raise exception 'This item is not here any more.';
end $$;

-- ============ 4. New functions: each person changes only their own data ============

-- Name, mobile number, address and city. The mobile number must be free. The role cannot be changed here.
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
-- The email must be confirmed in Supabase Auth and must not belong to another account.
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

-- ============ 4b. Item photos: the storage limit and add_item ============

-- Item photos only. Storage refuses any file over 400,000 bytes, the same as itemPhotoBytes in lib/config.dart.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 400000, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.add_item(item_title text, item_category text, item_condition text, city uuid, price_before int, price_now int, item_photo text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare me public.members := private.need('seller');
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
  perform private.need_open_city(city);
  insert into public.items (seller_id, city_id, title, category, condition, old_price, new_price, photo)
  values (me.id, city, private.clean(item_title, 'Item name', 3, 80), private.clean(item_category, 'Type', 1, 40),
    private.clean(item_condition, 'Condition', 1, 40), price_before, price_now, coalesce(item_photo, ''));
end $$;

-- add_item is granted here too, the same as in setup.sql part 4.
revoke execute on function public.add_item(text, text, text, uuid, int, int, text) from public, anon;
grant execute on function public.add_item(text, text, text, uuid, int, int, text) to authenticated;

-- ============ 4c. Putting an item on sale again (same as setup.sql part 4) ============

-- Same rule as Store.sellAgain and Item.canSellAgainAt in lib/data: own item, open city, and back or past its days on sale.
create or replace function public.sell_again(item uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me public.members := private.need('seller');
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  update public.items i set status = 'live', live_at = now()
  where i.id = item and i.seller_id = me.id
    and (i.status = 'back' or (i.status = 'live' and i.live_at <= now() - private.hold_time()))
    and exists (select 1 from public.cities c where c.id = i.city_id and c.open);
  if not found then raise exception 'This item cannot be put on sale again.'; end if;
end $$;

revoke execute on function public.sell_again(uuid) from public, anon;
grant execute on function public.sell_again(uuid) to authenticated;

-- ============ 5. Who may run the new functions ============

revoke execute on function
  public.update_my_profile(text, text, text, uuid), public.update_my_shop(jsonb), public.set_my_photo(text),
  public.set_notifications(boolean), public.sync_my_email(), public.mark_notices_read()
from public, anon;
grant execute on function
  public.update_my_profile(text, text, text, uuid), public.update_my_shop(jsonb), public.set_my_photo(text),
  public.set_notifications(boolean), public.sync_my_email(), public.mark_notices_read()
to authenticated;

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
  constraint parcels_id_seller unique (id, seller_id),
  check (source <> 'cod_return' or (char_length(courier) >= 2 and char_length(tracking_ref) >= 3))
);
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
  kind text not null check (kind in ('courier_document', 'parcel_photo')),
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

-- 7b. Helpers
-- True when the person who is logged in may read this parcel: its seller, or the admin.
create or replace function private.may_see_parcel(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.parcels x where x.id = p and (x.seller_id = private.my_id() or private.is_admin()))
$$;

-- The one place where a parcel changes status. Only the allowed moves are written. Each move adds one history event.
create or replace function private.parcel_go(p uuid, target text, why text, actor uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare cur text;
begin
  select pa.status into cur from public.parcels pa where pa.id = p for update;
  if cur is null then raise exception 'This parcel is not here any more.'; end if;
  if not exists (
    select 1 from (values
      ('registered', 'awaiting_evidence'), ('registered', 'authorized'),
      ('awaiting_evidence', 'under_review'),
      ('under_review', 'authorized'), ('under_review', 'rejected'),
      ('rejected', 'under_review'),
      ('authorized', 'listed'),
      ('listed', 'sold'), ('listed', 'authorized'),
      ('sold', 'listed'), ('sold', 'returned_to_seller'),
      ('returned_to_seller', 'listed'), ('returned_to_seller', 'authorized')
    ) as t (from_status, to_status)
    where t.from_status = cur and t.to_status = target
  ) then raise exception 'This parcel cannot go from % to %.', cur, target; end if;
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
create or replace function private.follow_listing() returns trigger
language plpgsql security definer set search_path = '' as $$
declare target text; why text;
begin
  if new.parcel_id is null or old.status = new.status then return new; end if;
  if old.status = 'live' and new.status = 'sold' then target := 'sold'; why := 'Order placed.';
  elsif old.status = 'sold' and new.status = 'live' then target := 'listed'; why := 'Order cancelled. Back on sale.';
  elsif old.status = 'sold' and new.status = 'back' then target := 'returned_to_seller'; why := 'Order returned to the seller.';
  elsif old.status = 'back' and new.status = 'live' and (select pa.status from public.parcels pa where pa.id = new.parcel_id) = 'returned_to_seller' then target := 'listed'; why := 'Listed again.';
  elsif new.status = 'removed' then target := 'authorized'; why := 'Listing removed by the admin.';
  else return new;
  end if;
  perform private.parcel_go(new.parcel_id, target, why, null);
  return new;
end $$;

drop trigger if exists follow_listing on public.items;
create trigger follow_listing after update of status on public.items for each row execute function private.follow_listing();

-- The history cannot be changed. A correction is a new event.
create or replace function private.history_frozen() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Parcel history cannot be changed. Add a new event instead.';
end $$;

drop trigger if exists parcel_events_frozen on public.parcel_events;
create trigger parcel_events_frozen before update or delete on public.parcel_events for each row execute function private.history_frozen();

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

-- Nobody writes these tables directly. Buyers and the public have no access at all.
revoke all on public.parcels, public.parcel_events, public.parcel_evidence from public, anon, authenticated;
grant select on public.parcels, public.parcel_events, public.parcel_evidence to authenticated;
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
create or replace function public.register_parcel(parcel_source text, parcel_courier text, parcel_tracking text, parcel_title text, parcel_city uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.members := private.need('seller');
  src text := coalesce(parcel_source, '');
  pid uuid;
begin
  if me.check_state <> 'verified' then raise exception 'You can sell after the admin verifies your business.'; end if;
  if src not in ('cod_return', 'inventory') then raise exception 'Choose where the parcel comes from.'; end if;
  perform private.need_open_city(parcel_city);
  insert into public.parcels (seller_id, source, title, courier, tracking_ref, city_id)
  values (me.id, src, private.clean(parcel_title, 'Parcel name', 3, 80),
    case when src = 'cod_return' then private.clean(parcel_courier, 'Courier name', 2, 60) else '' end,
    case when src = 'cod_return' then private.clean(parcel_tracking, 'Tracking number', 3, 60) else '' end,
    parcel_city)
  returning id into pid;
  insert into public.parcel_events (parcel_id, from_status, to_status, note, actor_id) values (pid, 'none', 'registered', 'Registered by the seller.', me.id);
  if src = 'cod_return' then
    perform private.parcel_go(pid, 'awaiting_evidence', 'Waiting for a courier document or a photo.', me.id);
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
begin
  select * into p from public.parcels pa where pa.id = parcel and pa.seller_id = me.id for update;
  if p.id is null then raise exception 'This parcel is not yours.'; end if;
  if p.status in ('listed', 'sold', 'returned_to_seller') then raise exception 'This parcel is on sale or sold. Its details cannot change now.'; end if;
  update public.parcels pa set
    title = private.clean(parcel_title, 'Parcel name', 3, 80),
    courier = case when p.source = 'cod_return' then private.clean(parcel_courier, 'Courier name', 2, 60) else '' end,
    tracking_ref = case when p.source = 'cod_return' then private.clean(parcel_tracking, 'Tracking number', 3, 60) else '' end,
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
  if evidence_kind not in ('courier_document', 'parcel_photo') then raise exception 'Choose what the document shows.'; end if;
  -- The file must be in this seller's own folder, and at most 400,000 bytes (parcelEvidenceBytes in lib/config.dart).
  if coalesce(evidence_file, '') = '' or evidence_file !~ ('^' || auth.uid()::text || '/[A-Za-z0-9._-]+$') then raise exception 'The document could not be used. Try another one.'; end if;
  if not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'parcel-evidence' and o.name = evidence_file
      and case when (o.metadata ->> 'size') ~ '^[0-9]{1,15}$' then (o.metadata ->> 'size')::bigint end <= 400000
  ) then raise exception 'The document could not be used. Try another one.'; end if;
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
revoke execute on function public.register_parcel(text, text, text, text, uuid), public.update_parcel_details(uuid, text, text, text),
  public.add_parcel_evidence(uuid, text, text), public.review_parcel_evidence(uuid, boolean, text), public.add_parcel_listing(uuid, text, text, int, int, text)
from public, anon;
grant execute on function public.register_parcel(text, text, text, text, uuid), public.update_parcel_details(uuid, text, text, text),
  public.add_parcel_evidence(uuid, text, text), public.review_parcel_evidence(uuid, boolean, text), public.add_parcel_listing(uuid, text, text, int, int, text)
to authenticated;

notify pgrst, 'reload schema';
