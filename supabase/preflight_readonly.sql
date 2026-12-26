-- City Parcel PK: read-only preflight. Run it in Supabase, SQL Editor, BEFORE update_1.sql.
-- Every statement here only reads. It creates, changes and deletes nothing.
-- Some parts fail with "relation does not exist" or "column does not exist" on a project that never had
-- those parts (for example the parcel tables). That is expected: it means the file creates them. Write the error down.
-- Send the results back, then decide. The expected results are in supabase/README.md, "Preflight".

-- 1. Which versions of the changed functions exist now. Expect the old close_report (2 arguments) and
--    the old add_item (7 arguments) on a project from the first setup. update_1.sql drops both.
select p.proname, pg_get_function_identity_arguments(p.oid) as arguments
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('add_item', 'close_report', 'register_parcel', 'report_item', 'place_order', 'sell_again',
                    'add_parcel_listing', 'update_parcel_details', 'add_parcel_evidence', 'review_parcel_evidence', 'close_expired_items')
order by 1, 2;

-- 2. Which tables exist. The parcel tables and item_removals are created by update_1.sql if missing.
select table_name
from information_schema.tables
where table_schema = 'public'
  and table_name in ('cities', 'members', 'items', 'orders', 'reports', 'notices', 'parcels', 'parcel_events', 'parcel_evidence', 'item_removals')
order by table_name;

-- 3. Which member columns exist. update_1.sql adds address, avatar and notify if they are missing.
select column_name
from information_schema.columns
where table_schema = 'public' and table_name = 'members'
  and column_name in ('address', 'avatar', 'notify', 'phone', 'email', 'check_state', 'role', 'city_id', 'login_id')
order by column_name;

-- 4. Old data that would stop update_1.sql (its pre-checks). Expect 0 for each. Nothing is changed here.
--    On the existing Stage 1 database the parcel tables do NOT exist yet. This query then fails with
--    "relation does not exist" (or "column does not exist" for declared_terms). That is expected. It does not
--    mean any data failed a check. There is no parcel data to check yet.
select
  (select count(*) from public.parcel_evidence where kind not in ('courier_release', 'parcel_photo')) as old_document_kinds,
  (select count(*) from public.parcels where source = 'inventory' and declared_at is null) as own_stock_without_declaration,
  (select count(*) from public.parcels where source = 'inventory' and declared_terms is null) as own_stock_without_terms_version;

-- 5. Listings that have a parcel, and listings that do not. Old listings without a parcel are kept as they are.
--    On the existing Stage 1 database items.parcel_id does NOT exist yet, so this query fails with
--    "column parcel_id does not exist". That is expected. It does not mean any data failed a check.
select count(*) filter (where parcel_id is null) as listings_without_parcel,
       count(*) filter (where parcel_id is not null) as listings_with_parcel
from public.items;

-- 6. Constraints and indexes that update_1.sql checks or creates.
select conname from pg_constraint
where conname in ('items_parcel_owner', 'parcels_own_stock_declared', 'parcel_evidence_kind_check', 'parcels_id_seller');
select indexname from pg_indexes
where schemaname = 'public' and indexname in ('items_one_listing_per_parcel', 'parcels_seller', 'parcel_events_parcel', 'parcel_evidence_parcel');

-- 7. Policies that update_1.sql drops and creates again, by name. Look at the table each one is on.
select schemaname, tablename, policyname
from pg_policies
where (schemaname = 'public' and tablename in ('cities', 'members', 'items', 'orders', 'reports', 'notices', 'parcels', 'parcel_events', 'parcel_evidence', 'item_removals'))
   or (schemaname = 'storage' and tablename = 'objects')
order by 1, 2, 3;

-- 8. Triggers that update_1.sql creates again.
select tgname, tgrelid::regclass as on_table
from pg_trigger
where not tgisinternal and tgname in ('items_need_parcel', 'listing_parcel_fixed', 'follow_listing', 'parcel_events_frozen');

-- 9. Row level security. Every public table that the app reads must have it on.
select relname, relrowsecurity
from pg_class
where relnamespace = 'public'::regnamespace
  and relname in ('cities', 'members', 'items', 'orders', 'reports', 'notices', 'parcels', 'parcel_events', 'parcel_evidence', 'item_removals')
order by relname;

-- 10. What the anonymous (not logged in) role can run in public. Expect only sellers() and over() (from part 3 of setup.sql).
--     Event trigger functions (return type event_trigger, such as rls_auto_enable) are not callable RPCs, so they are left out.
--     This query only reads the grants. It does not change them.
select r.routine_name
from information_schema.routine_privileges r
join pg_namespace n on n.nspname = r.routine_schema
join pg_proc p on p.pronamespace = n.oid and p.proname = r.routine_name
where r.routine_schema = 'public' and r.grantee = 'anon'
  and p.prorettype <> 'event_trigger'::regtype
order by r.routine_name;

-- 11. Storage buckets. Before the migration: photos is public with 1048576 bytes (1 MB), and parcel-evidence does not exist.
--     After update_1.sql: photos is public with 400000 bytes, and parcel-evidence is private with 400000 bytes.
select id, public, file_size_limit
from storage.buckets
where id in ('photos', 'parcel-evidence');
