import 'dart:io';

import 'package:cityparcelpk/config.dart';
import 'package:cityparcelpk/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks the SQL files by reading them. These tests do NOT run SQL and do NOT prove that the database
/// behaves correctly. They catch the mistakes that are easy to make by reading: two SQL files that differ,
/// a fee or time limit that differs from config.dart, a function without a grant to authenticated, a photo
/// size rule that is missing, or an action the app calls that the database does not have.
/// Before checking, all "--" comments are removed, so text in a comment cannot pass a test.
/// Real database tests are described in supabase/README.md.
void main() {
  /// Removes "--" comments to the end of each line.
  String code(String sql) => sql.replaceAll(RegExp(r'--[^\n]*'), '');

  /// Removes all spaces and line breaks, so a condition is compared as one piece of code.
  String squash(String s) => s.replaceAll(RegExp(r'\s+'), '');

  final setup = code(File('supabase/setup.sql').readAsStringSync());
  final update = code(File('supabase/update_1.sql').readAsStringSync());
  final store = File('lib/data/store.dart').readAsStringSync();
  final online = File('lib/data/online.dart').readAsStringSync();

  /// Each function in a SQL file: its name, and its text from the arguments to the closing $$;, with spaces made the same.
  Map<String, String> functions(String sql) => {
        for (final m in RegExp(r'create or replace function ((?:public|private)\.\w+)\(([\s\S]*?)\$\$;').allMatches(sql))
          m.group(1)!: m.group(2)!.replaceAll(RegExp(r'\s+'), ' ').trim(),
      };

  /// True if the body of [name] contains [condition] as one piece of code (spaces and line breaks ignored).
  bool hasCondition(String sql, String name, String condition) {
    final body = functions(sql)[name];
    return body != null && squash(body).contains(squash(condition));
  }

  /// The functions that a role may run, from "grant execute on function ... to <roles>;" statements only.
  /// "revoke" statements are never read.
  Set<String> grantedTo(String sql, String role) {
    final granted = <String>{};
    for (final m in RegExp(r'grant execute on function([\s\S]*?);').allMatches(sql)) {
      final statement = m.group(1)!;
      final roles = RegExp(r'\bto\s+([\w,\s]+)$').firstMatch(statement.trimRight())?.group(1) ?? '';
      if (!RegExp('\\b$role\\b').hasMatch(roles)) continue;
      granted.addAll(RegExp(r'public\.(\w+)\(').allMatches(statement).map((g) => g.group(1)!));
    }
    return granted;
  }

  test('every function in update_1.sql is the same as in setup.sql', () {
    final fromUpdate = functions(update), fromSetup = functions(setup);
    expect(fromUpdate, isNotEmpty);
    for (final name in fromUpdate.keys) {
      expect(fromSetup[name], fromUpdate[name], reason: '$name is different in setup.sql and update_1.sql');
    }
  });

  test('the closed-city condition of update_my_profile is the same in both SQL files (regression)', () {
    const condition = 'if city is distinct from (select m.city_id from public.members m where m.id = me) then perform private.need_open_city(city); end if;';
    expect(hasCondition(setup, 'public.update_my_profile', condition), isTrue, reason: 'setup.sql');
    expect(hasCondition(update, 'public.update_my_profile', condition), isTrue, reason: 'update_1.sql');
  });

  test('sell_again allows only back, or live past the days on sale, in an open city, for the owner, in both SQL files (regression)', () {
    const condition = "where i.id = item and i.seller_id = me.id "
        "and (i.status = 'back' or (i.status = 'live' and i.live_at <= now() - private.hold_time())) "
        "and exists (select 1 from public.cities c where c.id = i.city_id and c.open);";
    expect(hasCondition(setup, 'public.sell_again', condition), isTrue, reason: 'setup.sql');
    expect(hasCondition(update, 'public.sell_again', condition), isTrue, reason: 'update_1.sql');
    expect(grantedTo(update, 'authenticated'), contains('sell_again'));
    expect(grantedTo(setup, 'authenticated'), contains('sell_again'));
  });

  test('the fee and the days on sale in setup.sql are the same as in config.dart', () {
    expect(RegExp(r'fee_percent\(\)[\s\S]*?select (\d+) \$\$').firstMatch(setup)?.group(1), feePercent.toString());
    expect(RegExp(r"hold_time\(\)[\s\S]*?interval '(\d+) days'").firstMatch(setup)?.group(1), holdDays.toString());
  });

  test('every public function has an explicit GRANT EXECUTE ... TO authenticated in setup.sql (a revoke does not count)', () {
    final granted = grantedTo(setup, 'authenticated');
    final names = RegExp(r'create or replace function public\.(\w+)\(').allMatches(setup).map((m) => m.group(1)!).toSet();
    expect(names.length, greaterThan(15));
    for (final name in names) {
      expect(granted, contains(name), reason: '$name has no GRANT EXECUTE ... TO authenticated in setup.sql');
    }
  });

  test('update_1.sql grants add_item to authenticated, the same as setup.sql (regression)', () {
    expect(grantedTo(update, 'authenticated'), contains('add_item'));
    expect(grantedTo(setup, 'authenticated'), contains('add_item'));
  });

  test('item photos: the Storage bucket limit is itemPhotoBytes in setup.sql and update_1.sql (regression)', () {
    for (final sql in [setup, update]) {
      expect(RegExp(r"insert into storage\.buckets[^;]*values \('photos', 'photos', true, (\d+),").firstMatch(sql)?.group(1), itemPhotoBytes.toString());
    }
  });

  test('add_item refuses a photo that is not in the photos bucket or is too big (regression)', () {
    const condition = """
      coalesce(item_photo, '') <> '' and not exists (
        select 1 from storage.objects o
        where o.bucket_id = 'photos' and o.name = item_photo
          and case when (o.metadata ->> 'size') ~ '^[0-9]{1,15}\$' then (o.metadata ->> 'size')::bigint end <= $itemPhotoBytes
      )""";
    for (final sql in [setup, update]) {
      expect(hasCondition(sql, 'public.add_item', condition), isTrue, reason: 'the photo check is missing or changed');
    }
  });

  test('add_item casts the stored size only inside the numeric CASE guard, so a malformed size on another object cannot break uploads (regression)', () {
    for (final sql in [setup, update]) {
      final body = squash(functions(sql)['public.add_item']!);
      expect(body.split('::bigint').length, 2, reason: 'exactly one cast, and it must be the guarded one');
      expect(body.substring(0, body.indexOf('::bigint')), endsWith("then(o.metadata->>'size')"), reason: 'the cast must be inside the THEN branch of the CASE');
    }
  });

  test('set_my_photo decodes the picture and refuses more than profilePhotoBytes real bytes, and bad Base64 (regression)', () {
    const decode = "begin n := octet_length(decode(photo, 'base64')); exception when others then n := null; end;";
    const limit = 'if n is null or n > $profilePhotoBytes then raise exception';
    for (final sql in [setup, update]) {
      expect(hasCondition(sql, 'public.set_my_photo', decode), isTrue, reason: 'the decode step, with its error handling, is missing');
      expect(hasCondition(sql, 'public.set_my_photo', limit), isTrue, reason: 'the byte limit check is missing');
    }
  });

  test('the photo size rule for missing, null, malformed and oversized sizes (documents the intended result; mirrors the SQL, not a database test)', () {
    // The same test as in add_item: a size must be plain digits, 1 to 15 of them, and at most itemPhotoBytes.
    bool allowed(String? size) => size != null && RegExp(r'^[0-9]{1,15}$').hasMatch(size) && int.parse(size) <= itemPhotoBytes;
    expect(allowed(null), isFalse, reason: 'missing size');
    expect(allowed(''), isFalse, reason: 'empty size');
    expect(allowed('abc'), isFalse, reason: 'malformed size');
    expect(allowed('12.5'), isFalse, reason: 'decimal size');
    expect(allowed('-1'), isFalse, reason: 'negative size');
    expect(allowed('999999999999999999'), isFalse, reason: 'too many digits, refused before the cast');
    expect(allowed('${itemPhotoBytes + 1}'), isFalse, reason: 'too big');
    expect(allowed('$itemPhotoBytes'), isTrue, reason: 'exactly the limit is allowed');
    expect(allowed('1000'), isTrue, reason: 'a small picture');
  });

  test('every action that the app calls exists in setup.sql', () {
    final actions = {
      for (final m in RegExp(r"(?:_do|db\.run)\(\s*'(\w+)'").allMatches(store)) m.group(1)!,
      for (final m in RegExp(r"rpc(?:<[^>]*>)?\('(\w+)'").allMatches(online)) m.group(1)!,
    };
    expect(actions.length, greaterThan(15));
    for (final action in actions) {
      expect(setup, contains('public.$action('), reason: 'the app calls $action, but setup.sql has no such function');
    }
  });

  test('the database accepts every profile picture that the Store accepts', () {
    final limit = int.parse(RegExp(r'char_length\(avatar\) <= (\d+)').firstMatch(setup)!.group(1)!);
    final longestText = ((profilePhotoBytes + 2) ~/ 3) * 4; // base64 text of the largest picture
    expect(longestText, lessThanOrEqualTo(limit));
  });

  // ---- Parcels (Stage 2). These read the SQL text only. They do not run SQL. ----

  test('parcel tables have row level security on, and nobody can write them directly (regression)', () {
    for (final sql in [setup, update]) {
      for (final table in ['parcels', 'parcel_events', 'parcel_evidence']) {
        expect(sql, contains('alter table public.$table enable row level security;'), reason: '$table has no row level security');
      }
      // A direct insert, update or delete on a parcel table would skip the rules. None may be granted.
      expect(RegExp(r'grant\s+(insert|update|delete|all)[^;]*public\.parcel', caseSensitive: false).hasMatch(sql), isFalse,
          reason: 'a parcel table is granted a direct write');
      expect(sql, contains('grant select on public.parcels, public.parcel_events, public.parcel_evidence to authenticated;'));
    }
  });

  test('the parcel status can only change in private.parcel_go, which only the database calls (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains('revoke execute on function private.parcel_go(uuid, text, text, uuid) from public, anon, authenticated;'));
      expect(RegExp(r'grant execute on function private\.parcel_go').hasMatch(sql), isFalse, reason: 'parcel_go must not be granted');
      expect(hasCondition(sql, 'private.parcel_go', "if cur = 'under_review' and target = 'authorized' and not exists"), isTrue,
          reason: 'a parcel can only be authorized after an approved document');
    }
  });

  test('the allowed parcel moves are the same in Store and in private.parcel_go (regression)', () {
    final body = functions(setup)['private.parcel_go']!;
    final sqlMoves = {for (final m in RegExp(r"\('(\w+)', '(\w+)'\)").allMatches(body)) (m.group(1)!, m.group(2)!)};
    final dartMoves = {for (final (from, to) in Store.parcelMoves) (from.wire, to.wire)};
    expect(dartMoves, sqlMoves);
    expect(sqlMoves.length, 13);
  });

  test('the review of a document is only for the admin, and the uploader cannot review (regression)', () {
    for (final sql in [setup, update]) {
      expect(hasCondition(sql, 'public.review_parcel_evidence', "me public.members := private.need('admin');"), isTrue, reason: 'the admin check is missing');
      expect(hasCondition(sql, 'public.review_parcel_evidence', 'if e.uploader_id = me.id then raise exception'), isTrue, reason: 'the uploader can review');
    }
  });

  test('every parcel function checks its state before it moves a parcel (regression)', () {
    expect(functions(setup)['public.add_parcel_listing']!, contains("if p.status <> 'authorized' then raise exception"));
    expect(functions(setup)['public.add_parcel_evidence']!, contains("if p.status not in ('awaiting_evidence', 'rejected') then raise exception"));
    expect(functions(setup)['public.update_parcel_details']!, contains("if p.status in ('listed', 'sold', 'returned_to_seller') then raise exception"));
  });

  test('a listing belongs to its own seller\'s parcel, and its parcel cannot change (composite key and trigger)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains('foreign key (parcel_id, seller_id) references public.parcels (id, seller_id)'), reason: 'a listing can point at another seller\'s parcel');
      expect(sql, contains("create unique index if not exists items_one_listing_per_parcel on public.items (parcel_id) where parcel_id is not null and status <> 'removed';"));
      expect(sql, contains('create trigger listing_parcel_fixed before update on public.items'));
      expect(sql, contains('create trigger parcel_events_frozen before update or delete on public.parcel_events'), reason: 'history can be changed');
    }
  });

  test('the evidence bucket is private, has no anonymous access, and its size limit is parcelEvidenceBytes (regression)', () {
    for (final sql in [setup, update]) {
      expect(RegExp(r"values \('parcel-evidence', 'parcel-evidence', false, (\d+),").firstMatch(sql)?.group(1), parcelEvidenceBytes.toString());
      for (final policy in RegExp(r'create policy[^;]*parcel-evidence[^;]*;').allMatches(sql).map((m) => m.group(0)!)) {
        expect(policy, contains('to authenticated'));
        expect(policy.contains('anon'), isFalse, reason: 'anonymous access to evidence: $policy');
      }
    }
  });

  test('a seller can only upload evidence to their own folder, and only the sender or the admin can read it', () {
    for (final sql in [setup, update]) {
      expect(sql, contains("(storage.foldername(name))[1] = (select auth.uid())::text and private.can_sell((select private.my_id()))"));
      expect(sql, contains("using (bucket_id = 'parcel-evidence' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select private.is_admin())))"));
    }
  });

  test('the parcel functions are granted to authenticated, and the evidence size check reads the stored size (regression)', () {
    for (final name in ['register_parcel', 'update_parcel_details', 'add_parcel_evidence', 'review_parcel_evidence', 'add_parcel_listing']) {
      expect(grantedTo(setup, 'authenticated'), contains(name));
      expect(grantedTo(update, 'authenticated'), contains(name));
    }
    expect(functions(setup)['public.add_parcel_evidence']!, contains("<= 400000"));
  });
}
