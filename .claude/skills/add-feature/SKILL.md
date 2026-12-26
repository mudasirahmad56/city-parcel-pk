---
name: add-feature
description: Add or change a page, rule, button, city, member type or item type in the City Parcel PK Flutter app. Use for any new feature or change in how the app works or looks. For work only on Supabase, use connect-supabase.
---

# Add or change a feature

1. Read `AGENTS.md`. If the request goes against section 3 (decisions of the owner), stop and ask first.
2. Look in section 7 (easy changes). If it is there, do only that small change.
3. For anything bigger, first show a short plan: which pages, which rules, which files. Wait for a yes.
4. Put each new rule in `lib/data/store.dart` and in `supabase/setup.sql`, never in a page. If a rule is broken, throw `Problem` with one short sentence that says what to do.
5. Add a test for each new rule in `test/store_test.dart`.
6. Build the page from the shared parts in `lib/widgets.dart` and the colours in `lib/theme.dart`. Look at the nearest page in `design.html` and match it. No example text inside form boxes.
7. Follow the steps in the `check-app` skill.
8. If a rule, page or decision changed, update `AGENTS.md` too.

Finish with: what changed, which files, and how the owner can try it.
