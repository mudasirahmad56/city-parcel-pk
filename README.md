# City Parcel PK: refused parcels, sold again in the same city

A Flutter app. The name on screen is `appName` in `lib/config.dart`. The logo is drawn in `lib/logo.dart`.

`AGENTS.md` has all rules and decisions for an AI coding tool, `starter_prompt.md` has prompts to copy, and `design.html` shows the whole design. Skills (instructions for one kind of job) are in `.agents/skills/` and `.claude/skills/`.

## Run it
1. Install Flutter 3.47 or newer. The version tested is 3.47.9. The Dart SDK is `^3.14.4`, as set in `pubspec.yaml`.
2. Open this folder in VS Code or Android Studio.
3. Run `flutter pub get`, then `flutter run`.
4. Check the code with `flutter analyze`, and run the tests with `flutter test`.

In the demo, tap Demo on the login page and pick an account. The sample accounts have no password until you choose one with "Forgot password?" (the code shows on the screen):
admin 03005550101, seller 03005550102, buyer 03005550104.

## Who does what
- **Everyone:** joins with full name, email or mobile number, password and city, then types a 6 digit code. Or joins with Google or Facebook, without a password. "Forgot password?" sends a code and then asks for a new password.
- **Buyer:** makes an account, chooses a city, orders, reports a bad item.
- **Seller:** gives shop name, details, location and a website or social media link. After the admin verifies the shop once, the seller adds items and accepts orders without waiting.
- **Admin:** verifies sellers, adds members and cities, looks at reported items.

## Add things later
| To add | Do this |
|---|---|
| A city | In the app: Admin, Cities, Add city. To have it in every new installation, one line in `starterCities` in `lib/config.dart` |
| A member | In the app: Admin, Members, Add member. In the demo they choose a password with "Forgot password?". Online they sign up with the same email |
| An item type | One line in `categoryPictures` in `lib/config.dart` |
| A new member type | One line in `Role` in `lib/config.dart`, then a tab in `lib/main.dart` if it needs its own page |
| Another login app | One line in `SocialApp` in `lib/config.dart`, and its logo in `assets/brands/` |
| Fee, days on sale or picture size | `feePercent`, `holdDays`, `itemPhotoBytes` or `profilePhotoBytes` in `lib/config.dart`. The fee and the days also go in part 1 of `supabase/setup.sql` |

## Where things are
- `lib/config.dart`: easy settings
- `lib/data/store.dart`: all the rules, including the picture size check
- `lib/data/database.dart`: where the demo saves data
- `lib/data/online.dart`: the online database and login
- `lib/data/login.dart`: passwords, codes and Google or Facebook login
- `supabase/`: the online setup. `setup.sql` for a new project, `update_1.sql` for a project that already runs, `first_admin.sql` for the first admin, `README.md` for every step
- `lib/screens/`: the pages
- `test/`: the tests (see below)

## Look and photos
- `lib/theme.dart`: colours, letters and button shapes
- `lib/logo.dart`: the logo
- `assets/products/`: sample photos (CC BY 4.0, see `CREDITS.txt`). Keep the credit in the app while you use them. Some photos show a small brand name, so replace them before real use.
- Picture limits: a parcel photo up to 400,000 bytes, a profile picture up to 100,000 bytes. `Store` checks both before saving. Online, the database checks them too: the Storage bucket refuses larger parcel photos, and `set_my_photo` checks the decoded size of profile pictures.

## Demo or online
- While `supabaseUrl` in `lib/config.dart` is empty, the app is a demo. Data stays on one device, and codes show on the screen.
- To go online, follow `supabase/README.md`. Then all phones see the same items, passwords and email codes are real, and photos are saved online.

## What is built and what is planned

**Built (in the code):**
- All pages for buyer, seller and admin.
- Rules in `Store`, with 59 tests.
- Four cities: Karachi, Lahore, Islamabad, Peshawar. The admin can add more.
- Demo mode, with data on one device.
- Parcels (stage 2): a seller registers a refused COD parcel, sends a courier release or a photo of the parcel with its label, an admin approves it, and the seller lists it. A rejected document needs a reason, and the seller can send another one. Own stock is a parcel with no document step, after a tick box declaration, and every listing comes from a parcel (the database refuses a new listing without one). Refused parcels are sold only from My parcels. The online part is in the SQL files only, until the owner runs `update_1.sql`. Full rules: [AGENTS.md](AGENTS.md), section 4.
- Own stock needs a tick box declaration. It records the seller's promise; it does not prove ownership. Expiry, returns and relisting keep the parcel and its listing in step. Admin removals: a custody reason rejects the parcel (new document and approval); other reasons return it to approved. No stage 2 SQL has run on the real database. See [supabase/README.md](supabase/README.md).
- Online mode with Supabase: tables, rules, functions, photos, email and password, email codes. The code is tested against a local copy of the Supabase login server and data API. The owner's real project is connected, and only reading from it was tested.
- Google and Facebook login. The code is ready, but it works only after the provider is switched on in Supabase.
- A closed city does not stop a member from saving their own profile. Other closed cities cannot be chosen.

**Planned (not built):**
- SMS codes. They need an SMS company. Until then people join with an email.
- Apple login. It is not in the app.
- Courier integrations and live parcel tracking. Sellers type the tracking number by hand. Custody and location history, COD records, seller settlements, refunds, reviews and complaints about orders.
- Database behaviour tests against a real or local Supabase. See "Tests" below.
- Testing on a real Android phone and iPhone.

## Tests
- `flutter test` runs everything. The latest run has 173 tests, and all pass. `flutter analyze` reports no issues.
- `test/store_test.dart`: the rules in `Store`, including the picture limits, the exact 3-day expiry, and every parcel move: documents, rejection and resubmission, approval, listing, expiry and relisting, cancel, return, removal, the own-stock declaration, the tracking lock and the one-picture rule.
- `test/online_test.dart`: tests of the online logic, against a stub database. No real Supabase is used.
- `test/pages_test.dart`: page tests at 340, 390 and 1280 pixels.
- `test/sql_rules_test.dart`: static tests that read the SQL files and do not run SQL. They check that `update_1.sql` matches `setup.sql`, the grants and revokes, the parcel move table against `Store`, the listing moves against `Store`, the source checks, the expiry, the search paths and the migration pre-checks.

**Not verified:** the SQL rules are not run in a database by any test. The database behaviour tests are planned. See "Testing the database" in `supabase/README.md`.

## Before real use
- Remove the sample accounts in `lib/data/sample_data.dart` and `lib/screens/demo_accounts.dart`.
- Write the privacy policy. The owner must check it.
- Change the app id `com.example.cityparcelpk`.
