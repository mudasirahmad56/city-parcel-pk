# City Parcel PK: instructions for AI coding agents

Read this file before you change anything. `design.html` shows how every page must look. `starter_prompt.md` has ready prompts for each next step.

## 1. The product

City Parcel PK is a Flutter app for Pakistan. When a customer refuses a cash on delivery parcel, sending it back costs the seller money. With this app the seller puts the parcel on sale at a lower price in the city where it already is. A buyer there orders it and pays cash on delivery.

- It is a university project. It must stay simple to explain and easy to extend.
- It must work for all of Pakistan. Cities open one by one.
- Many users have little education. Use short, simple English.

## 2. What is done and what is not

"Implemented" means the code exists and is tested as the row says. "Planned" means it is not built. Nothing in the Planned rows is in the app.

| Part | State |
|---|---|
| All pages, for buyer, seller and admin | Implemented |
| Rules (who can do what) | Implemented. 59 rule tests in `test/store_test.dart` |
| Parcels: refused COD parcels, documents, admin review, listing, expiry and returns, own-stock declaration | Implemented in `Store`, the screens and the demo, with tests in `test/store_test.dart`. The SQL (part 7 of `setup.sql`; `update_1.sql` is the same file plus the columns an old project lacks) is written and checked by reading tests in `test/sql_rules_test.dart`. Not run on the real Supabase project. Not run in PostgreSQL by any test |
| Picture size limits, checked in `Store` | Implemented. Tests in `test/store_test.dart` |
| A member keeps their own closed city when saving the profile | Implemented in `Store`, `supabase/setup.sql` and `supabase/update_1.sql`. The real Supabase project still needs `update_1.sql` run again. Not run there yet |
| The SQL files agree with each other and with `config.dart` | Checked by tests that read the files, with comments removed first (`test/sql_rules_test.dart`). These tests do not run SQL |
| Photo size limits in the database (Storage bucket, `add_item`, `set_my_photo`) | Implemented in `setup.sql` and `update_1.sql`. Not yet confirmed on the real Supabase project (see section 9) |
| What the database functions do, tested in a real database | Planned. Not written and not run. See "Testing the database" in `supabase/README.md` |
| Cities: Karachi, Lahore, Islamabad, Peshawar | Implemented |
| Demo mode: data on one device, codes shown on the screen | Done. It is on while `supabaseUrl` in `lib/config.dart` is empty |
| Online mode with Supabase: database, rules, photos, email and password, email codes | Code done. Tested against a local copy of the Supabase login server and data API. The owner's real project is connected. Reading from it works. Sign up and orders are not yet tested there |
| Mobile number sign up, SMS codes | Demo only. Online it says "not available yet" and asks for an email. Needs an SMS company |
| Google, Facebook login | Code done (Supabase OAuth, deep link `cityparcelpk://login`). Works only when the login is switched on in the Supabase dashboard and the redirect address is in its list. Until then the app says "Google login is not ready yet. Please use your email." Not tested on a phone yet |
| Apple login | Planned. Not built. The app has only Google and Facebook |
| Courier integrations and live tracking, COD records, settlements, refunds, reviews, complaints about orders | Planned. Not built. Sellers type the tracking number by hand |
| Test on a real Android phone or iPhone | Not done |

## 3. Decisions of the owner. Do not change them without asking

1. The app is built in **Flutter**. The backend will be **Supabase**.
2. The name is **City Parcel PK**.
3. The admin only verifies sellers, adds members, adds cities and looks at reported items. **The admin never approves items or orders.**
4. Anyone can sign up as a buyer and order at once.
5. A seller gives shop name, shop details, location and a website or social media link. The admin verifies the shop once. After that the seller works without waiting.
6. **Never ask for a CNIC or a shop photo.** People do not trust giving them.
7. Sign up needs full name, email **or** mobile number, password and city. A 6 digit code proves the email or number.
8. People can also join with Google or Facebook. They need no password and no code. A new person chooses only role, city and shop details; name and email come from Google or Facebook.
9. "Forgot password?" sends a code, then asks for a new password.
10. The main colour is emerald green with a small warm yellow. The look must be professional, not like a cartoon or a beginner's work.
11. **No example text inside form boxes.** A box shows only its name, like Instagram.
12. New cities and members must be easy to add.
13. The app opens with a short animation: the logo comes in, moves up, and the ways to log in show below it. Do not make it longer.
14. The shop is never an empty page. If a city has no items, items from other cities show under the title "On sale in other cities".
15. The admin page opens by itself after an admin logs in, and the Account page has a button to it. Buyers and sellers never see it.

## 4. Rules of the app

### Members
- Three roles: `buyer`, `seller`, `admin` (enum `Role` in `lib/config.dart`).
- People can sign up as buyer or seller. Only an admin can add an admin.
- One email or mobile number belongs to one account.
- Mobile numbers are saved like `03001234567`. The app also accepts `+92 300 1234567`. Emails are saved in small letters.
- A password has 8 to 70 characters.
- A code has 6 digits, works once, for 10 minutes, with 5 tries. A new code can be sent after 60 seconds.
- A person who left the code page logs in with the same email and password. The app sends a new code and opens the code page again.
- An account that the admin blocked cannot log in, and its items leave the shop. An admin cannot block themselves.
- A member added by the admin has no password. They choose one with "Forgot password?". A seller added by the admin is already verified.
- Changing the email online needs two codes, because Supabase "Secure email change" is on: the first goes to the new email, the second to the old email. The email changes only after the second code (`Store.confirmEmailChange` returns false after the first, `Store.confirmOldEmail` finishes). "Send a new code" starts again from the new email. The demo keeps one code. My profile says codes go to both emails.
- Changing the password needs the current password first (`Store.changePassword`). The new one has 8 to 70 characters.

### Seller check
- States: `waiting`, `verified`, `refused` (enum `Check`).
- A waiting or refused seller cannot add items.
- A refused seller corrects the details and sends them again.
- Only the admin sees the shop location and link.

### Items
- A verified seller adds a photo (can be left out), name, old price, new price, city, type and condition. The item goes on sale at once.
- The new price must be lower than the old price. Prices are whole rupees from 1 to 1,000,000.
- An item stays on sale for 3 days (`holdDays`). Exactly 3 days counts as over: then it goes back to the seller, who can put it on sale again. The same rule is in `Item.expiredAt`, `Store.closeOldItems` and the SQL.
- States: `live`, `sold`, `back`, `removed` (enum `ItemStatus`).
- An item shows in the shop only if it is `live`, its city is open and its seller is active and verified.
- Conditions: "Sealed, never opened", "Opened, not used", "Small damage".

### Orders
- Each order has one item. Payment is cash on delivery only.
- `ordered` can become `accepted` or `cancelled`. `accepted` can become `sent` or `cancelled`. `sent` can become `delivered` or `returned`.
- The seller moves the order. The buyer can only cancel, and only before it is sent. The admin does nothing here.
- Cancelled: the item goes on sale again. Returned: the item goes back to the seller.
- The fee is 10% of the price (`feePercent`). It counts only for delivered orders.
- The seller needs a mobile number to call. A buyer who joined with an email gives one with the order.

### Reports
- A buyer can report an item with one reason from `reportReasons` (`lib/config.dart`, the same list as `private.report_kind` in SQL). Custody: "Fake or wrong item", "Photo does not match", "Not allowed to be sold". Seller conduct: "Seller asked for money first". Listing: "Wrong price or description".
- One buyer can have one open report for an item.
- The admin either removes the item (with a reason of 3 to 200 letters, shown to the seller in the parcel history; stored in `item_removals`, readable only by the seller and the admin) or closes the report. This closes all open reports on that item. The kind of the removal comes from the open reports: any custody (or unknown) reason is custody; otherwise conduct beats listing. With no open report, it is custody.
- Removal kinds: custody moves the parcel `listed` to `rejected`, or `authorized` to `rejected` when it is back with the seller. The seller needs a new document and admin approval before it can be listed again. Conduct and listing move the parcel `listed` to `authorized` (no new document). A back listing removed for a listing reason moves nothing. A removal with no kind moves nothing (old relisting path).

### Parcels (stage 2)
- A parcel is a refused or returned COD parcel (`cod_return`), or the seller's own stock (`inventory`, ready at once after the seller's declaration). Ordinary stock has no document step.
- COD parcel moves (the only ones; `Store.parcelMoves` and `private.parcel_go` in SQL are the same table): registered, waiting for documents (`awaiting_evidence`), under admin review, approved (`authorized`) or rejected (then the seller sends another document), listed, sold, returned to the seller (`returned_to_seller`).
- A returned COD parcel goes back to `awaiting_evidence`: it needs a new admin-approved document before it can be sold again. Own stock returned goes to `authorized` (no document). A returned COD parcel never goes straight to `listed`.
- A listing that runs out (`live` to `back`, after `holdDays`) moves its parcel from `listed` to `authorized`. This is not a refusal, so the seller may put it on sale again with no new document.
- Listing moves (`Store.listingMoves`, same as the trigger `private.follow_listing`): live to sold (parcel `sold`), sold to live (`listed`), sold to back (`returned_to_seller`, then `awaiting_evidence` or `authorized`), back to live (`listed`), live to back (`authorized`), live to removed (`authorized`, or `rejected` for custody), back to removed (`rejected` only for custody on an `authorized` parcel, else no move). Any other move is refused.
- Expiry happens at the start of each write that needs it (`private.close_expired`) and each time the app loads (`close_expired_items`). The demo does it in `Store.closeOldItems`. Exactly 3 days counts as over.
- Document kinds (`EvidenceKind`, and the check on `parcel_evidence.kind` in both SQL files): `courier_release` and `parcel_photo`. A refusal or failed-delivery notice is not a kind, and it never allows resale alone.
- Admin review: approve only when the document shows the seller has the parcel, or the courier released or redirected it. A rejection needs a reason of 3 letters or more (`Store.reviewEvidence`, and `review_parcel_evidence` in SQL). A rejected parcel takes a new document, and the admin reviews that one too. A picture can be sent for one parcel only.
- The courier and tracking number of a COD parcel cannot change once a document was sent (only while it is registered, waiting for a document or rejected). The title can change until the parcel is listed.
- Own stock: a seller ticks the declaration (`ownStockDeclaration` in `lib/config.dart`) on "Own stock" or in My parcels. `add_item` and `register_parcel` refuse own stock without it, and the parcel stores `declared_at`. The tick records the seller's promise, with the Terms version (`ownStockTermsVersion`, same as `private.own_stock_terms()`), which is stored as `declared_terms`. It does NOT prove ownership.
- Every listing comes from a parcel. The trigger `items_need_parcel` refuses a new listing without one, and only `add_item` and `add_parcel_listing` insert listings (both set `parcel_id`). One parcel has at most one listing that is not removed (unique index). `add_parcel_listing` refuses a parcel that is already on sale, and closes an old listing that ran out before it lists the parcel again.
- A listing with a parcel is bought only while its parcel is `listed` (`Store.order` and `place_order`).
- An old listing made before the parcel rule has no parcel. It is kept as it is (nothing is changed or deleted), it still shows and can still be bought, but it cannot be put on sale again (`sell_again` and `Store.sellAgain` refuse it). The seller adds the item again as own stock.
- The admin is the only one who approves or rejects a document, and a rejection needs a reason.
- Limit: no software can verify that a parcel is really the seller's own stock. A seller who lies can still declare a refused COD parcel as own stock. The compliance process is in section 9.
- Only the seller of the parcel and the admin see its tracking number, documents and history. Buyers see the listing only.
- The history is append-only. Corrections are new events.
- Demo: everything on the phone. Online: the database functions `register_parcel`, `update_parcel_details`, `add_parcel_evidence`, `review_parcel_evidence`, `add_parcel_listing`, `add_item` and `close_expired_items`, and the private bucket `parcel-evidence`.

## 5. Code map

| File | What it holds |
|---|---|
| `lib/config.dart` | Easy settings: name, fee, days, starter cities, item types, roles, login apps |
| `lib/theme.dart` | Colours, letters, button and box shapes |
| `lib/logo.dart` | The logo, drawn in code |
| `lib/widgets.dart` | Shared parts: `Field`, `PasswordField`, `Choice`, `Pills`, `Tabs`, `Tag`, `Panel`, `Fact`, `PageList`, `FormPage`, `openSheet` |
| `lib/data/models.dart` | `City`, `Member`, `Business`, `Item`, `Order`, `Report` |
| `lib/data/store.dart` | **All the rules.** Pages call its methods |
| `lib/data/database.dart` | `Database` and `PhoneDatabase` (demo) |
| `lib/data/online.dart` | `SupabaseDatabase` and `SupabaseLogin` (online) |
| `supabase/setup.sql` | The online tables, reading rules and functions. **The same rules as `Store`** |
| `supabase/first_admin.sql` | Makes the first admin |
| `supabase/update_1.sql` | The changes for a project that already runs `setup.sql`. Run it there instead of `setup.sql`. It has the same functions as `setup.sql` (a test checks this) |
| `supabase/README.md` | Every setup step in the dashboard |
| `lib/data/login.dart` | `LoginService` (password, code, social) and `DemoLogin` |
| `lib/data/sample_data.dart` | Made up people, items and orders |
| `lib/screens/` | The pages. `opening.dart` has the opening animation, `account.dart` the welcome (email and Google/Facebook buttons, no product photos) and the Account page, `settings.dart` the Settings page (Account, Preferences, Your Data, Help & Information, Log out), `about.dart` the About page and the Terms and Conditions page, `social_join.dart` the form for a new Google or Facebook person, `profile.dart` the profile and picture, `help.dart` the Help page with the photo credit |
| `lib/picture.dart` | Makes a downloaded Facebook or Google photo small, as base64 |
| `lib/screens/parcels.dart` | Parcel pages: the list, add a parcel, its detail with documents and history, send a document, list for sale, admin approve or reject |
| `lib/screens/demo_accounts.dart` | The Demo button. Remove it before real use |
| `test/store_test.dart` | Tests for the rules, including the picture limits, the exact 3-day expiry and the parcel rules |
| `test/online_test.dart` | Tests for the online logic, against a stub database (no real Supabase) |
| `test/pages_test.dart` | Page tests at 340, 390 and 1280 pixels |
| `test/sql_rules_test.dart` | Reads the SQL files and checks them against each other and `config.dart`. It does not run SQL |

How it fits together: a page calls a method of `Store`, and waits for it. `Store` checks the rule. In the demo it changes the lists and saves them. Online it calls the function with the same job in `setup.sql`, which checks the rule again, and then loads the new data. Then the pages redraw. If a rule is broken, `Problem` is thrown with a message that is safe to show.

Ready instructions for common jobs are in `.agents/skills/`: `add-feature`, `check-app` and `connect-supabase`. `.claude/skills/` holds the same files, because Claude Code looks there. If you change one, copy it to the other folder.

## 6. How to work on the code

- Flutter 3.47 or newer (tested with 3.47.9). The Dart SDK is `^3.14.4`, as set in `pubspec.yaml`. Run `flutter pub get`, then `flutter run`.
- Picture size limits are in `lib/config.dart` (`itemPhotoBytes`, `profilePhotoBytes`). `Store.checkPhoto` checks them when a picture is saved. The screens show the message from `Store`. They do not check the size again.
- Before you finish, run `flutter analyze` and `flutter test`. Both must pass. Never delete or skip a test to make it pass.
- Put every rule in `Store`, never in a page. Add a test for each new rule. **Write the same rule in `supabase/setup.sql`**, because rules in the app alone can be bypassed.
- SQL changes: change the function in `setup.sql` and copy the same text into `update_1.sql`. The test `every function in update_1.sql is the same as in setup.sql` fails if they differ. Nothing is deployed by the code. The owner runs the SQL in the Supabase dashboard.
- Pages run actions with `attempt`, or with the `Busy` mixin if they have one main action. Both are in `lib/widgets.dart`.
- Pages use the shared parts in `widgets.dart` and the colours in `theme.dart`. Do not write new colours in a page.
- Show errors with `Problem` and one short sentence that says what to do.
- Keep the code short. Do not add a package if Flutter can already do it.
- Import `package:material_ui/material_ui.dart`, as the other files do.
- Keep the storage prefix `carepoint_` in `database.dart`. It is the app's first name, and old saved data needs it.
- Check each changed page at 340, 390 and 1280 pixels wide.

## 7. Easy changes

| To add | Do this |
|---|---|
| A city | In the app: Admin, Cities, Add city. This is all you need online. For the demo: one line in `starterCities` |
| A member | In the app: Admin, Members, Add member |
| An item type | One line in `categoryPictures`, and a picture in `assets/products/` |
| A role, such as courier | One line in `Role`, the role in `supabase/setup.sql`, then a tab in `lib/main.dart` if it needs its own page |
| Another login app | One line in `SocialApp`, and its logo in `assets/brands/` |
| Another fee or number of days | `feePercent` or `holdDays`, and the same number in part 1 of `supabase/setup.sql` |

## 8. Design rules

Open `design.html` for the pictures. In short:

- Colours: emerald `#00694A`, deep green `#05382A`, warm yellow `#FFC53D` (small labels only), mint `#CDE7D7`, photo ground `#F2F4F0`, text `#10211A`, second text `#58635C`, line `#E1E6DF`, warning `#9A4A00`, error `#B3261E`.
- Letters: Manrope for English and prices, Noto Nastaliq Urdu for city names in Urdu.
- White pages, real product photos, one green main button on each page.
- Login, sign up, code and password pages have a green top and a white sheet.
- The profile picture is round, in the centre, with a small green pencil on its lower right edge. Tapping it opens a bottom sheet: camera, gallery, Facebook or Google photo (only if the person logged in with that app), and remove. Facebook and Google photos are downloaded, made small and saved like any other picture, never kept as a link. The About page (`about.dart`, opened from Settings) shows the logo, the tagline, the version read from `appVersion`, how the app works, the features, the roles, cash on delivery, the city based marketplace, Flutter and Supabase, the photo credit, and links to Privacy Policy and Terms and Conditions. It names no developer.
- The welcome page: green top with the logo, then "Log in or sign up", one short line, the green "Email or mobile number" button, a line with "or", and the Google and Facebook buttons with centred text. It must fit at 340, 390 and 1280 pixels. The product photos were removed on purpose.
- Help page: short answers for buying, orders, selling (the fee comes from `feePercent`), your details, Forgot password, Report a problem and Notifications. The photo credit stays at the bottom.
- Settings (from Account, for every role): groups with a title and thin lines between rows. Account: My profile, Change password. Preferences: Notifications in the app (switch). Your Data: Privacy and data information. Help & Information: Help and support, Privacy Policy, Terms and Conditions, About. Then Log out. There is no Language switch and no export, because the app does not support them. Only rows that really work are shown.
- Touch targets are at least 48 pixels high.
- Write prices like `Rs 3,500`.

## 9. Supabase

The setup steps for a person are in `supabase/README.md`. This is how it is built.

### Tables
`cities`, `members` (with the shop details of a seller), `items`, `orders`, `reports`, `notices`, and for parcels `parcels`, `parcel_events` (append-only history) and `parcel_evidence` (documents, reviewed by the admin). `items.parcel_id` is empty for ordinary stock. `members.login_id` is the Supabase login. It is empty while a person whom the admin added has not signed up.

### Safety
- The app has only read rights. Row Level Security is on for every table. There are no insert, update or delete rights, so a person cannot change their own role or a price.
- Every change is a function in part 4 of `setup.sql`. Each one checks who calls it.
- Everyone reads cities, items on sale and shop names (`sellers()`). A shop's location and link are only for the seller and the admin.
- Only the buyer and the seller read an order. The admin gets only the sum of the fees (`fees_earned()`).
- `place_order` locks the item, so two people cannot buy the same parcel.
- Photos: the Storage bucket `photos` (parcel photos only) has a file size limit of 400,000 bytes, set in `setup.sql` and `update_1.sql`. `add_item` checks the uploaded file's size. `set_my_photo` checks the decoded size of a profile picture, at most 100,000 bytes. These match `itemPhotoBytes` and `profilePhotoBytes`. The size check in `add_item` is not yet confirmed on the real Supabase project.
- A member can keep their own city when they save the profile, even if the admin has closed it. Any other city must be open, for new sign ups and for every other action. Same rule in `Store.updateProfile` and in `update_my_profile`.
- An item older than 3 days is shown as `back` when it is read. No timer job is needed.
- "Confirm email" must stay ON in Supabase. `join_app` gives a member whom the admin added their role by email.
- A new function must be added to the `revoke` and `grant` lists at the end of part 4.

### Login
- Sign up: `signUp`, then the code from the email, then `join_app` makes the member.
- Forgot password: `resetPasswordForEmail`, then the code, then the new password.
- The email texts need `{{ .Token }}` and an own email sender (custom SMTP).
- Google and Facebook: `SupabaseLogin.startOAuth` first reads `<supabaseUrl>/auth/v1/settings` with the publishable key. If that provider is not `true` in `external`, the app says it is not ready. Else `signInWithOAuth` opens the browser with `redirectTo: cityparcelpk://login` and `LaunchMode.externalApplication`. When the app gets the person back, `SupabaseLogin.signedIn` gives a `Social`. Only a login that this app started (`Store._oauthWaiting`) is handled: a known member goes straight in; a new one fills `SocialJoinForm`, then `Store.finishSocialJoin` runs `join_app`. Cancel: `Store.cancelSocialJoin` logs out and says "Sign up cancelled. Nothing was saved."
- Native setup, already in the code: `android/app/src/main/AndroidManifest.xml` has the VIEW intent-filter for scheme `cityparcelpk`, host `login`, and `flutter_deeplinking_enabled` false. `ios/Runner/Info.plist` has `CFBundleURLTypes` for the same scheme and `FlutterDeepLinkingEnabled` false. No secret key is in the code. The owner must enable Google and Facebook in the dashboard and add `cityparcelpk://login` to the redirect URLs there.
- The email change needs no SQL change: `sync_my_email` reads the email that Supabase has already changed.

### Loading
One load gets what the member may see: at most 300 items on sale and 500 orders. The app loads again after each action, when a tab opens and every 30 seconds. When the shop gets bigger, load per city and page.

### Still to build
- SMS codes: an SMS company, `usesPhone`, and numbers like `+923001234567`. `join_app` and `add_member` use the email only, so they need the phone too.
- Google and Facebook: code is done. Still to do by the owner: turn on each provider in Supabase with its keys from the Google or Facebook console, add the redirect address, and test on a real Android phone and iPhone.
- Privacy policy text is in `PrivacyPage` (`settings.dart`). The owner must check it before real use.
- Photos of items that failed to save are not cleaned up. Evidence files of failed document sends are not cleaned up either.
- Parcels: run `update_1.sql` on the real project and test the parcel flow with two phones. Courier integrations are not built. Until it is run, nothing of stage 2 is online.
- Parcels, own-stock compliance: the declaration and its Terms version are built (section 4). The owner must check the Terms text in `about.dart`; the random review of own-stock listings per city is not built. The admin procedures are in `supabase/README.md`, "Compliance".
- Parcels, admin removal: decided and built. Custody removals reject the parcel (new document and approval); conduct and listing removals return it to authorized. The owner should still confirm the reason list and that unknown reasons count as custody.
- Parcels, database tests: the lifecycle and security rules are checked only by reading the SQL and by the Dart tests. They have not run in PostgreSQL. See "Testing the database" in `supabase/README.md`.
- Parcels, old demo data: old demo listings without a parcel are kept, as online. They are not converted into parcels (see `supabase/README.md`, "Migration").
- Parcels, update_1.sql: it stops with a message if an old project has a document of an old kind, own stock without a declaration, or own stock without a Terms version. Nothing is deleted for those. Nothing is deleted for that.
- Database behaviour tests (run against a local Supabase, never the real project). Planned. See "Testing the database" in `supabase/README.md`.

### Keys
- The app may hold the project URL and the **publishable** key.
- **Never put the secret or service key in the app, in Git or in a chat.**

## 10. Before real use

- Online, the Demo button and the sample accounts are not shown. Remove them from the code before you publish.
- Replace the sample photos. They are from Amazon Berkeley Objects (CC BY 4.0). While they are in the app, the credit in `photoCredit` must stay, at the bottom of the Help page. Some show a small brand name.
- Change `com.example.cityparcelpk` to your own app id.
- Write a privacy policy, because the app keeps phone numbers and addresses.
- A grocery app named "City Parcel" already exists. Check the name before you publish.
- Test on real phones.
