---
name: check-app
description: Check that the City Parcel PK Flutter app works. Use after a code change, before a presentation, or when the owner asks to test the app or find mistakes.
---

# Check the app

1. Run `flutter pub get`, `flutter analyze` and `flutter test`. All must pass. Fix the cause of a failure. Never delete or skip a test.
2. Run the app and try what changed. For a full check, do these four steps:
   - Buyer: sign up, enter the code, open an item, order it, cancel it.
   - Seller: sign up, send the shop details, and see that adding an item is not possible yet.
   - Admin: verify that seller, add a city, add a member, close a report.
   - Seller again: add an item, accept an order, send it, mark it delivered.
3. Look at each changed page at 340, 390 and 1280 pixels wide. Compare it with `design.html`. No text may be cut and nothing may scroll sideways.
4. Try mistakes: empty boxes, a wrong password, a wrong code, a new price higher than the old price. Each must show one clear sentence.

Finish with a table: what was tried, pass or fail, and what was fixed. If something could not be tried, such as a real phone, say so.
