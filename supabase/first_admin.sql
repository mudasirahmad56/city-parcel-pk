-- Makes the first admin. Run setup.sql first.
-- 1. Change the email below to the admin's own email.
-- 2. Paste this into Supabase, SQL Editor, and press Run.
-- 3. Sign up in the app with the same email (or log in again, if you already did).

do $$
declare admin_email text := lower('mudai0791@gmail.com');
begin
  if admin_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then raise exception 'First write the admin email in this file.'; end if;
  insert into public.members (name, email, role, city_id)
  values ('Admin', admin_email, 'admin', (select id from public.cities order by created_at, name limit 1))
  on conflict (lower(email)) where email <> '' do update set role = 'admin', check_state = 'verified', active = true;
end $$;
