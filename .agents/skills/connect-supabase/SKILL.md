---
name: connect-supabase
description: Set up, change or fix the online part of the City Parcel PK app, which uses Supabase for the database, safety rules, login, email codes and photos. Use for any Supabase, database or real login work.
---

# Work on the Supabase part

The code is written. Read `AGENTS.md` section 9 and `supabase/README.md` first, and check the current Supabase documentation before you say what to click.

**To set it up:** follow `supabase/README.md` with the owner, one step at a time.

**To change a rule or a table:**
1. Change `lib/data/store.dart` and `supabase/setup.sql` together, and add a test.
2. Keep `setup.sql` safe to run again. It must not delete data. An existing table needs `alter table`.
3. Add a new function to the `revoke` and `grant` lists.
4. Test it as a guest, a buyer, a seller who is not verified, a verified seller and an admin. A buyer must not be able to change their role or read another person's order.
5. Tell the owner to run `setup.sql` again.
6. Follow the steps in the `check-app` skill.

**To fix a login or email problem:** look at Authentication, Logs in the Supabase dashboard first. Most problems are the email sender or the email text.

Never do these:
- Put the secret or service key in the app, in Git or in the chat.
- Turn off Row Level Security or "Confirm email" to make an error go away.
- Delete a table or its data without a clear yes from the owner.
