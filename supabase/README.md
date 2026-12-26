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
  - Check in the dashboard: **Storage**, `photos` bucket, file size limit should show 400 KB after you run the SQL.
  - Not checked against a real Supabase project. The size check in `add_item` reads `storage.objects.metadata ->> 'size'`. The owner should confirm this once on the real project.
  - Pictures stored before this change are not removed, even if they are above the new limit.

## Update 1 (for a project that already runs)
If you ran `setup.sql` before, do not run it again. Run **`update_1.sql`** once in **SQL Editor** instead. It keeps all data. It adds the profile fields (address, picture, notice switch), the notices table and the new functions. It is safe to run it again. Then write the **Change email address** template from step 4.

**Stage 0 change:** `update_1.sql` now also lets a member keep their own closed city when they save the profile. A project that already ran update 1 must run `update_1.sql` once more to get this. Nothing is changed in the online project until the owner runs it.

## Parcels (stage 2)

The parcel part is in part 7 of `setup.sql`, and the same text is at the end of `update_1.sql`. For a project that already runs, run `update_1.sql` in **SQL Editor**. It only adds tables, columns, triggers, policies and functions, and deletes nothing. Nothing in this stage is deployed yet. The owner has to run it.

What it adds:
- Tables `parcels`, `parcel_events` (append-only; updates and deletes are refused) and `parcel_evidence`. Row level security is on, and the app has only read rights on them, through the rules in each policy.
- `items.parcel_id`, empty for ordinary stock. A composite key stops a listing from pointing at another seller's parcel. A unique index allows one listing on sale per parcel. A trigger stops the parcel of a listing from changing.
- Private function `private.parcel_go`: the only place where a parcel status changes. It allows only the moves in `Store.parcelMoves`. Moving to approved needs an approved document. A trigger on `items` moves the parcel when its listing is ordered, cancelled, returned or removed.
- Functions: `register_parcel`, `update_parcel_details`, `add_parcel_evidence` (seller), `review_parcel_evidence` (admin only; the uploader cannot review) and `add_parcel_listing` (seller, approved parcels only).
- Storage bucket `parcel-evidence`: private, 400,000 bytes, images only. Sellers upload to their own folder. Only the sender and the admin read a file. There is no public or anonymous access.

Not tested on a real database. Checked only by the SQL text tests in `test/sql_rules_test.dart`. Before real use, run `update_1.sql` on the project and check in **Storage** that `parcel-evidence` is private.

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
