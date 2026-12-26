# Starter prompts for City Parcel PK

Use these with an AI coding tool, such as Claude Code, Codex or Cursor.

**How to use them**
1. Unzip the code and open the `city_parcel_pk` folder in the tool. `AGENTS.md` and `design.html` are already in it.
2. Copy the first prompt and send it.
3. When it is done and works, send the next one. Do one step at a time.

---

## Prompt 1: start here

```text
You are helping me with City Parcel PK, my university project. It is a Flutter app for Pakistan that sells refused cash on delivery parcels again, at a lower price, in the city where the parcel already is.

Before you do anything:
1. Read AGENTS.md completely. It has the product, my decisions, the rules, the code map and the plan.
2. Open design.html. Every page must keep that look.
3. Read lib/config.dart, lib/data/store.dart, lib/data/database.dart and lib/data/login.dart.
4. Run flutter pub get, flutter analyze and flutter test. Every test should pass. The count is in README.md, "Tests".

Then tell me in simple English:
- what already works
- what is only a demo
- what you suggest as the first step

Rules for all our work:
- Do not change my decisions in AGENTS.md section 3 without asking me.
- The admin never approves items or orders. The admin only verifies sellers, adds members and cities, and looks at reports.
- Never ask users for a CNIC or a shop photo.
- No example text inside form boxes.
- Keep every rule in lib/data/store.dart and add a test for each new rule.
- Use simple words. I am a student, so explain what you changed and why.
- Work in small steps. After each step run flutter analyze and flutter test and show me the result.
- Tell me honestly if something is not tested or does not work.
- Never put a secret key in the code.

Do not change any code yet.
```

---

## Prompt 2: run it on my phone

```text
Help me run the app on my real Android phone. Tell me each step in simple words, from turning on USB debugging to flutter run. Then give me a short list of things to try as buyer, seller and admin. If I send you an error, fix it and explain the cause.
```

## Prompt 3: put it online

```text
Help me put the app online with Supabase. The code and the SQL are already written. Follow supabase/README.md with me, one step at a time, in simple words. Wait until I say each step worked. Never ask me for the database password, the secret key or my email app password. I only give you the project URL and the publishable key, and you put them in lib/config.dart.
```

## Prompt 4: test it online

```text
The app is online now. Make a short test list for two phones: sign up with a code, wrong code, forgot password, verify a seller, add an item with a photo, order it, cancel, deliver, report, block a member, no internet. Go through it with me one by one. If something fails, find the cause first and explain it, then fix it. If you change a rule, change it in lib/data/store.dart and in supabase/setup.sql, and add a test.
```

## Prompt 5: login with Google

```text
Add "Continue with Google" to the online login, as in AGENTS.md section 9. Read the current Supabase guide for Flutter first. Keep the login pages as they look now, and keep Facebook and mobile codes hidden online. A new person must still give their city, and must never be able to choose the admin role. Tell me step by step what to click in Google and in Supabase.
```

## Prompt 6: check everything before I show it

```text
Check the whole project before my presentation.

1. Try every rule in AGENTS.md section 4 and give me a table: rule, tested how, pass or fail.
2. Compare each page with design.html at 340, 390 and 1280 pixels wide. Fix what is different.
3. Look for security problems, mainly roles, orders, phone numbers and keys.
4. Build a release APK and tell me where the file is.
5. Write a 5 minute demo script: buyer, seller, then admin.
6. Write 10 questions my teacher may ask, with short and honest answers.
```

---

## Small prompts

**Add a city**
```text
Add Multan to the starter cities, with its Urdu name. Phones that already have the app must get it too. Run the tests.
```

**Add a role**
```text
Add a courier role. A courier sees only the orders that were given to them and can mark them delivered or returned. The admin adds couriers. Follow AGENTS.md, add tests, and use the existing page design. First show me the plan.
```

**Fix a problem**
```text
This is wrong: [what happened]. I did this: [steps]. I expected: [result]. Find the cause first and explain it. Then fix it, add a test for it, and run all tests.
```

---

## Prompt to build the app again from zero

Use this only if you want a tool to build it without my code. Give it `AGENTS.md` and `design.html` too.

```text
Build a Flutter app named City Parcel PK from the attached AGENTS.md and design.html. AGENTS.md has all rules and decisions. design.html has the colours, letters, parts and all 26 pages.

Work in this order and stop after each step so that I can check it:
1. Project, theme, logo and shared parts.
2. Models and all rules in one Store class, with tests for every rule in section 4.
3. Shop, city list, item, order and report pages for the buyer.
4. Seller pages: sign up, waiting, orders, my items, add item.
5. Admin pages: verify sellers, reports, members, cities.
6. Login, sign up, code and forgot password, first as a demo.
7. Supabase, as in section 9 and the supabase folder.

Run flutter analyze and flutter test after each step. Use simple words. Do not add features that are not in AGENTS.md without asking me.
```
