# Put City Parcel PK online

Do these steps one time, in this order. It takes about 30 minutes. Names in the Supabase dashboard change sometimes, so look for the nearest word.

## Which SQL file to run
- **A new project:** run `setup.sql` once (step 1 below).
- **A project that already ran `setup.sql`:** do not run `setup.sql` again. Run `update_1.sql` instead. See "Update 1" at the end.
- `first_admin.sql` makes the first admin. Run it once, after `setup.sql`.

## 1. Make the database
1. In your Supabase project, open **SQL Editor** and press **New query**.
2. Copy everything from `setup.sql`, paste it and press **Run**. If Supabase warns about a "destructive" query, press Run again. The file only replaces its own rules.
3. You should see "Success". Under **Table Editor** you now see cities, members, items, orders and reports, with four cities.

## 2. Make yourself admin
1. Open `first_admin.sql` and write your own email in it.
2. Paste it in a new query and press **Run**.
3. Do not share this file with your email in it.

Later you sign up in the app with this same email. The form shows Buyer or Seller, but your account opens as admin.

## 3. Connect an email sender
Supabase's own email sends only to your Supabase team, about 2 emails an hour, and new free projects cannot change its text. The app needs the 6 digit code in the email, so an own sender is needed. Gmail is enough for a university project.

1. Turn on **2-Step Verification** in your Google account.
2. Open https://myaccount.google.com/apppasswords and make an app password, named Supabase. Google shows 16 letters.
3. In Supabase open **Authentication**, **Emails**, **SMTP Settings**, turn on custom SMTP and fill in:

| Box | Write |
|---|---|
| Sender email | your Gmail address |
| Sender name | City Parcel PK |
| Host | smtp.gmail.com |
| Port | 465 |
| Username | your Gmail address |
| Password | the 16 letters, without spaces |

Everyone who gets a code sees this Gmail address, so a new Gmail account for the project is better. Never send the app password to anyone, and never write it in the code.

## 4. Write the emails
In **Authentication**, **Emails**, **Templates**, change these three and save each one:

**Change email address**, subject `Confirm your new email`:
```html
<h2>City Parcel PK</h2>
<p>Your code to confirm your new email is <b>{{ .Token }}</b></p>
<p>If you did not ask for this, do nothing.</p>
```

**Confirm signup**, subject `Your City Parcel PK code`:
```html
<h2>Welcome to City Parcel PK</h2>
<p>Your code is <b>{{ .Token }}</b></p>
<p>It works for 10 minutes. Do not share it.</p>
```

**Reset password**, subject `Your new password code`:
```html
<h2>City Parcel PK</h2>
<p>Your code to choose a new password is <b>{{ .Token }}</b></p>
<p>If you did not ask for this, do nothing.</p>
```

## 5. Check the login settings
In **Authentication**, **Sign In / Providers**, open **Email**:
- **Confirm email: ON.** This is important. The app trusts an email only after its code.
- Email OTP expiration: `600` seconds
- Email OTP length: `6`
- Minimum password length: `8`

## 6. Give the app its address
In `lib/config.dart` write the two values from **Project Settings**, **API Keys** (and **Data API** for the URL):
```dart
const supabaseUrl = 'https://yourproject.supabase.co';
const supabaseKey = 'sb_publishable_...';
```
Only the **publishable** key. **Never the secret or service_role key.** Stop the app and run it again. The Demo button is gone, and everything is online.

To show the demo without internet, make both empty again.

## 7. Try it with two phones
1. Sign up with the admin email.
2. On another phone sign up as a seller. The admin sees the shop under Admin and verifies it.
3. The seller adds an item. Sign up as a buyer on a third account and order it.
4. The seller sees the order after half a minute, or when they open another tab.

## How it stays safe
- The app can only read tables, and each person gets only what they may see. Every change goes through a function in `setup.sql`, which checks the rules again.
- Addresses and phone numbers of an order are seen only by its buyer and seller. Not even the admin sees them in the app.
- A person whom the admin adds (for example a second admin) signs up with that same email and gets the role that the admin chose.
- A member keeps their own city when they save their profile, even if the admin has closed it. Any other city must be open.
- **Putting an item on sale again (`sell_again`):** only the seller of the item, a verified seller, and only when the item is `back`, or `live` with its 3 days over (exactly 3 days counts as over). The item's city must be open. Same rule in `Store.sellAgain` and `Item.canSellAgainAt` in the app. Regression tests are in `test/store_test.dart`, and `test/sql_rules_test.dart` checks that both SQL files have the same rule.
- **Photo limits (Stage 0):**
  - Parcel photos are uploaded to the Storage bucket `photos`. The bucket's file size limit must be **400,000 bytes**. `setup.sql` and `update_1.sql` set it. Storage then refuses any larger upload. `add_item` also checks that the uploaded file exists and is at most 400,000 bytes.
  - Profile pictures are base64 text in `members.avatar`. `set_my_photo` checks that the decoded picture is at most **100,000 bytes**.
  - Check in the dashboard: **Storage**, `photos` bucket, file size limit should show 400 KB after you run `update_1.sql`. Before the migration it shows 1 MB (1048576 bytes), which is correct then.
  - Not checked against a real Supabase project. The size check in `add_item` reads `storage.objects.metadata ->> 'size'`. The owner should confirm this once on the real project.
  - Pictures stored before this change are not removed, even if they are above the new limit.

## Update 1 (for a project that already runs)
If you ran `setup.sql` before, do not run it again. Run **`update_1.sql`** once in **SQL Editor** instead. It keeps all data. It adds the profile fields (address, picture, notice switch), the notices table and the new functions. It is safe to run it again. Then write the **Change email address** template from step 4.

**Stage 0 change:** `update_1.sql` now also lets a member keep their own closed city when they save the profile. A project that already ran update 1 must run `update_1.sql` once more to get this. Nothing is changed in the online project until the owner runs it.

## Parcels (stage 2)

Part 7 of `setup.sql` is the parcel part. `update_1.sql` is the same file plus the columns that an old project lacks. A new project runs `setup.sql`. A project that already runs runs `update_1.sql` once. Nothing here is run on the real project until the owner does it.

### Preflight (read-only, run before the migration)
`supabase/preflight_readonly.sql` holds eleven read-only queries. It contains no insert, update, delete, drop, alter, create or grant (a test checks this). Run it in SQL Editor on the real project and send back the results. Nothing is changed.

What to expect:
- **1. Functions:** `close_report` with 2 arguments (`uuid, boolean`) on a project from the first setup. `update_1.sql` drops it. After the migration only `close_report(uuid, boolean, text)` exists.
- **1. Functions:** `add_item` with 7 arguments on a project from the first setup. After the migration only the 8-argument version exists.
- **4. Pre-check counts:** all three must be 0. Each one that is not 0 stops `update_1.sql`. Nothing is deleted. Fix those rows first.
- **4 and 5 can return errors on the existing Stage 1 database.** The parcel tables, `declared_terms` and `items.parcel_id` do not exist there yet, so the query says "relation does not exist" or "column does not exist". That is expected. It does not mean data failed a check, because there is no parcel data to check yet. These are not failed validations.
- **6 to 9:** constraints, indexes, policies, triggers and row level security. Parcel tables and `item_removals` may be missing on a project that never ran part 7. That is expected.
- **10. Anonymous role:** only `sellers` and `over` may be run by `anon`. Anything else is a problem to report before the migration. Event trigger functions (such as `rls_auto_enable`) are not callable RPCs, so the query leaves them out. The query only reads the grants and changes nothing.
- **11. Storage, before the migration:** `photos` is public with a 1 MB limit (1048576 bytes), and `parcel-evidence` does not exist yet. **After `update_1.sql`:** `photos` is public with 400000 bytes, and `parcel-evidence` is private with 400000 bytes. Pre and post are different on purpose. A result that shows 1048576 before the migration is correct.

### Migration (for the real project)
1. **Back up first.** Use the backup of the Supabase project (Database, Backups) or export the tables.
2. **Run the preflight** (above). Stop if the counts in step 4 are not 0, or if section 10 shows anything other than `sellers` and `over`.
3. **Run `update_1.sql` in full** in SQL Editor. It is safe to run again. If a check stops it, nothing was deleted: fix those rows, then run the file again. Nothing is deleted by the file.
4. **Check the result** (read-only, same as the preflight):
   ```sql
   select p.proname, pg_get_function_identity_arguments(p.oid) as arguments
   from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname in ('add_item', 'close_report', 'register_parcel') order by 1, 2;
   -- expect exactly: add_item (8 arguments, the last is item_terms_version),
   --                 close_report (uuid, boolean, text), register_parcel (6 arguments, the last is parcel_terms_version)
   -- and NO add_item with 7 or 8 boolean arguments, NO close_report (uuid, boolean), NO register_parcel with 5 or boolean.
   select conname from pg_constraint where conname in ('parcels_own_stock_declared', 'parcel_evidence_kind_check', 'items_parcel_owner');
   -- expect all three rows
   select relname, relrowsecurity from pg_class where relname = 'item_removals' and relnamespace = 'public'::regnamespace;
   -- expect one row with relrowsecurity = true
   ```
   In **Storage** (after `update_1.sql`): `photos` is public with a 400,000 byte limit, and `parcel-evidence` is private with a 400,000 byte limit. See the Preflight section above (section 11).
5. **Test with two phones** (see step 7 above): a refused parcel, a document, the admin approval, a listing, an order, a cancel, and an expiry after 3 days.

Migration notes:
- Old listings without a parcel are not changed. They still show and can be bought, but they cannot be put on sale again. The seller adds the item again as own stock.
- Old demo data on a phone (saved before the parcel rules) is not converted into parcels. The demo keeps it as it is, so the demo behaves like the online project for old listings. Converting it would mean guessing which parcel state each old item had, so it is not done.
- The old `add_item` (7 arguments and the 8-argument boolean version), `close_report` (2 arguments: it removed listings with no reason) and `register_parcel` (5 arguments and the 6-argument boolean version) are dropped. The app calls the new versions.

### The lifecycle (short)
- **Refused COD parcel:** registered, waiting for a document, under review, approved (or rejected, then a new document), listed, sold. Only the admin approves.
- **Own stock:** the seller ticks the declaration, and the parcel is listed at once. No document.
- **Order cancelled:** the parcel is listed again.
- **Order returned:** a COD parcel goes to `returned_to_seller` and then to `awaiting_evidence`, so a new admin-approved document is needed. Own stock goes to approved.
- **Days on sale over (3 days, exactly 3 counts as over):** the listing goes back and the parcel goes back to approved. This is not a refusal, so the seller can list it again with no new document.
- **Admin removes a listing:** custody moves the parcel to `rejected`; conduct and listing move it back to `authorized`. A back listing removed for custody moves an `authorized` parcel to `rejected`. See "Known limit and compliance".
- Every move is written to `parcel_events`. The history is never changed.
- The expiry check runs at the start of each write that needs it, and each time the app loads (`close_expired_items`). So a parcel shows the right state within about 30 seconds of the expiry, the same as the shop.

### Security rules (what the database enforces)
- Only the functions in part 7 change parcels. The tables have no write rights for the app. The status moves go through `private.parcel_go`, which allows only the listed moves.
- A COD parcel can be listed only after the admin approved a document (`under_review` to `authorized`). Only ordinary stock can be authorized without a document.
- A rejected or returned COD parcel never goes to listed without a new approved document.
- A picture or document can be sent for one parcel only.
- Once a document is sent, the courier and tracking number of a COD parcel cannot change.
- One parcel has at most one listing that is not removed (unique index). `add_parcel_listing` closes an old listing that ran out first.
- A listing's status moves its parcel only by the moves allowed in `follow_listing`. Any other change is refused.
- A listing with a parcel can be bought only while its parcel is listed (`place_order`).
- Each function checks who calls it. Sellers see only their own parcels; the admin reviews documents; buyers see no parcel data.
- Every `SECURITY DEFINER` function uses an empty `search_path`. The trigger functions and the expiry helper are not callable by the app.

### Known limit and compliance (own stock)
No software can prove that a seller really owns a parcel. The declaration is a promise the seller makes when they put own stock on sale. It is recorded (`declared_at`), but it does not prove anything. The admin uses these steps:
1. **Reports:** a buyer picks one reason from the list (`reportReasons` in `lib/config.dart`). The admin reads the report and removes the listing (close report, remove item, with a reason for the seller). The kind decides the parcel:
   - **Custody** ("Fake or wrong item", "Photo does not match", "Not allowed to be sold"): the parcel goes to `rejected`. The seller must send a new document and an admin must approve it before the parcel can be listed again. The reason is in the parcel history.
   - **Seller conduct** ("Seller asked for money first"): the parcel goes back to `authorized`. Not custody. No new document. The seller is not blocked automatically.
   - **Listing** ("Wrong price or description"): the parcel goes back to `authorized`. No new document.
   - Any custody or unknown reason makes the removal custody. With no open report, it is custody too.
   - The kind and the reason are stored in `item_removals`. Only the seller of the item and the admin can read that table. Buyers cannot read the reason, even if they ordered the item, because the item rows do not hold it. The seller sees the reason in the parcel history.
2. **Suspend:** only after a confirmed fraud, repeated violations or serious misconduct. Never automatically after one report. The admin blocks the account (Admin, Members, block); their items leave the shop at once.
3. **Terms:** the Terms text in `lib/screens/about.dart` says: "You can sell your own items or items you have permission to sell. Refused or returned parcels are not your own stock. You must provide correct information. We may remove listings or suspend accounts if sellers provide false information or break these rules." The version is `ownStockTermsVersion` (`own-stock-v1`), stored with each declaration as `declared_terms`. When the text changes, change the version in `lib/config.dart` and in `private.own_stock_terms()` together. The owner must approve the wording.
4. **Random checks:** the owner can, later, ask a few own-stock sellers per city for a photo of the item with the label. A screen for this is **not built**.

### Testing status (be exact)
- `test/store_test.dart` (the demo rules, including every parcel move, expiry at exactly 3 days, relisting, cancel, return, removal, declaration, the tracking lock, the one-picture rule and both own-stock routes) runs with `flutter test`.
- `test/sql_rules_test.dart` reads `setup.sql` and `update_1.sql`. It checks the SQL text: the same functions in both files, the grants, the move table, the source checks, the expiry, the search paths, the revokes and the pre-checks. It does **not** run SQL.
- **Not tested in PostgreSQL.** The SQL has not been run. The database tests in "Testing the database" are still to be written, and must cover: expiry moves the parcel, a returned COD parcel needs a new document, the declaration is required, the tracking number is locked after a document, a picture is used once, one listing per parcel, the admin-only review, and the search paths.

## Duplicate phone numbers (check only, no unique index yet)

A phone number should belong to one account, but there is **no unique index on `members.phone` yet**. A unique index would fail on the real project if two accounts already share a number, and it would stop the update. Do not add it until the owner has run this check on the real project and chosen what to do with any duplicates (keep the oldest, clear the newer number after a backup, or keep both and wait). Run these two queries in **SQL Editor**. They only read data:

```sql
-- Numbers used by more than one account (oldest account first)
select phone, count(*) as accounts, array_agg(id order by created_at) as member_ids
from public.members where phone <> ''
group by phone having count(*) > 1
order by accounts desc;

-- Numbers that do not look like 03001234567
select id, phone from public.members
where phone <> '' and phone !~ '^03[0-9]{9}$';
```

Do not change any phone number or account from these results without a backup and the owner's decision.

## Testing the database

There are two kinds of test. Only the first kind is run today.

**1. Checks that read the SQL files (automatic, run with `flutter test`).** File: `test/sql_rules_test.dart`. They check that `update_1.sql` and `setup.sql` have the same functions, that the closed-city rule is in both, that the fee and the days match `lib/config.dart`, that every public function has `GRANT EXECUTE ... TO authenticated` (a revoke does not count), that the Storage bucket limit and the photo size checks in `add_item` and `set_my_photo` match `lib/config.dart`, and that every function the app calls exists. These checks do not run SQL, and they cannot see a wrong rule, a syntax error, or a wrong policy. They cannot find a wrong rule, only a rule that is different in two places.

**2. Database behaviour tests (planned, not written, not run).** They would run the functions in a real Postgres database and check the rules, for example:
- a member in a closed city can save the profile, but cannot move to another closed city, and a new sign up in a closed city is refused;
- a second buyer cannot order an item that is already sold;
- a seller who is not verified cannot add an item;
- a buyer cannot read another buyer's order;
- an item older than 3 days is shown as `back`.

They should run on a **local** Supabase (the Supabase CLI with `supabase start`, which needs Docker), never on the owner's project. Until they exist, no claim is made that the database rules were tested in a real database. The earlier tests of the online login used a local copy of the login server and data API, and only reading from the real project was tested.

## Not connected yet
- **Mobile number and SMS code:** needs a paid SMS company, such as Twilio. Until then people join with an email. The buyer still gives a mobile number with each order.
- **Google and Facebook:** see the section below. Until a provider is turned on, the app says it is not ready yet.
- **Apple:** not in the app.
- A free Supabase project can pause when nobody uses it for some days. Open the dashboard and start it again before your presentation.

## Google and Facebook login
The app is ready. Do these steps in the Supabase dashboard. **Never put the client secret in the app, in Git or in a chat.**
1. In Google Cloud and in the Facebook developer page, make a login app. Copy its client ID and client secret.
2. In Supabase, open **Authentication, Sign In / Providers**. Turn on **Google** and **Facebook**, and paste the client ID and secret there.
3. In **Authentication, URL Configuration, Redirect URLs**, add `cityparcelpk://login`.
4. Google and Facebook also need the Supabase callback address they show you. Put it in their login app settings.

Until a provider is on, the app says "Google login is not ready yet. Please use your email." and logs nobody in. A new person chooses their role, city and shop after they sign in.
