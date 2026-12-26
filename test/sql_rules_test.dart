import 'dart:io';

import 'package:cityparcelpk/config.dart';
import 'package:cityparcelpk/data/models.dart';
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
      expect(sql, contains('grant select on public.parcels, public.parcel_events, public.parcel_evidence, public.item_removals to authenticated;'));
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
    expect(sqlMoves.length, 15);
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

  test('the evidence kinds are the same in Dart and in both SQL files, and a rejection needs a reason (regression)', () {
    final wires = EvidenceKind.values.map((k) => "'${k.wire}'").join(', ');
    for (final sql in [setup, update]) {
      expect(sql, contains('check (kind in ($wires))'), reason: 'the table allows other kinds than EvidenceKind');
      expect(sql, contains('add constraint parcel_evidence_kind_check check (kind in ($wires));'), reason: 'an old project would keep the old kinds');
      expect(functions(sql)['public.add_parcel_evidence']!, contains('if evidence_kind not in ($wires) then raise exception'));
      expect(functions(sql)['public.review_parcel_evidence']!, contains('if not approve and char_length(trim(note)) < 3 then raise exception'),
          reason: 'a rejection without a reason is allowed');
    }
    expect(store, contains('if (!approve && comment.trim().length < 3) throw Problem'), reason: 'Store allows a rejection without a reason');
  });

  test('every new listing comes from a parcel: add_item creates an inventory parcel, and a trigger refuses an insert without one (regression)', () {
    for (final sql in [setup, update]) {
      final body = functions(sql)['public.add_item']!;
      expect(body, contains("insert into public.parcels (seller_id, source, title, city_id, declared_at, declared_terms) values (me.id, 'inventory',"), reason: 'add_item does not create its parcel');
      expect(body, contains('old_price, new_price, photo, parcel_id) values'), reason: 'add_item inserts a listing without parcel_id');
      expect(body, isNot(contains("'cod_return'")), reason: 'add_item can create a COD parcel');
      expect(body, isNot(contains('evidence')), reason: 'add_item involves evidence');
      expect(sql, contains('create trigger items_need_parcel before insert on public.items for each row execute function private.items_need_parcel();'));
      expect(functions(sql)['private.items_need_parcel']!, contains('if new.parcel_id is null then raise exception'));
      expect(functions(sql)['public.sell_again']!, contains('i.parcel_id is null) then raise exception'), reason: 'an old listing without a parcel can be put on sale again');
    }
  });

  test('a refusal notice cannot be a document kind, and the admin is the only one who approves (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, isNot(contains("'courier_document'")), reason: 'the old kind is still allowed');
      expect(hasCondition(sql, 'public.review_parcel_evidence', "me public.members := private.need('admin');"), isTrue);
    }
  });

  // ---- Security and lifecycle (Task 1 and Task 2). Reading the SQL only; supabase/README.md says what is not tested. ----

  test('the old 7-argument add_item and 5-argument register_parcel are dropped, so no old way in remains (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains('drop function if exists public.add_item(text, text, text, uuid, int, int, text);'));
      expect(sql, contains('drop function if exists public.register_parcel(text, text, text, text, uuid);'));
      // Outside the drop statements, the old signatures must not be granted or revoked any more.
      final outsideDrops = sql.replaceAll(RegExp(r'drop function if exists[^;]*;'), '');
      expect(outsideDrops, isNot(contains('public.add_item(text, text, text, uuid, int, int, text)')), reason: 'an old signature is still granted');
      expect(outsideDrops, isNot(contains('public.register_parcel(text, text, text, text, uuid)')), reason: 'an old signature is still granted');
    }
  });

  test('own stock needs the declaration in add_item and in register_parcel, before anything is saved (regression)', () {
    for (final sql in [setup, update]) {
      expect(functions(sql)['public.add_item']!, contains("if coalesce(item_terms_version, '') <> private.own_stock_terms() then raise exception"));
      expect(functions(sql)['public.register_parcel']!, contains("if src = 'inventory' and coalesce(parcel_terms_version, '') <> private.own_stock_terms() then raise exception"));
    }
  });

  test('a returned COD parcel never goes back to listed without a new document; the return moves it to awaiting_evidence (regression)', () {
    for (final sql in [setup, update]) {
      final body = squash(functions(sql)['private.parcel_go']!);
      expect(body, isNot(contains("('returned_to_seller','listed')")), reason: 'a returned parcel can be listed with no document');
      expect(body, contains("('returned_to_seller','awaiting_evidence')"));
      expect(body, contains(squash("if target = 'awaiting_evidence' and src <> 'cod_return' then raise exception")));
      expect(body, contains(squash("if target = 'authorized' and (cur = 'registered' or cur = 'returned_to_seller') and src <> 'inventory' then")),
          reason: 'a COD parcel can be authorized without a document');
    }
  });

  test('the listing trigger moves the parcel for each allowed listing move, and refuses any other (regression)', () {
    for (final sql in [setup, update]) {
      final body = functions(sql)['private.follow_listing']!;
      expect(body, contains("raise exception 'This listing cannot go from % to %.', old.status, new.status;"));
      expect(body, contains("perform private.parcel_go(new.parcel_id, 'authorized', 'The days on sale are over. Back with the seller.', null);"));
      expect(body, contains("perform private.parcel_go(new.parcel_id, 'listed', 'Listed again.', null);"));
    }
  });

  test('the listing moves in Store are the same as in the trigger follow_listing (regression)', () {
    final body = functions(setup)['private.follow_listing']!;
    final sqlMoves = {for (final m in RegExp(r"old\.status = '(\w+)' and new\.status = '(\w+)'").allMatches(body)) (m.group(1)!, m.group(2)!)};
    final dartMoves = {for (final (from, to) in Store.listingMoves) (from.name, to.name)};
    expect(dartMoves, sqlMoves);
  });

  test('expiry: a listing that runs out goes back, and the parcel too, before a new listing or sale is checked (regression)', () {
    expect(functions(setup)['private.close_expired']!, contains("set status = 'back'"));
    expect(functions(setup)['private.close_expired']!, contains('and parcel_id is not null and live_at <= now() - private.hold_time()'),
        reason: 'old listings without a parcel must not be changed by the sweep');
    expect(functions(setup)['public.add_parcel_listing']!, contains('perform private.close_expired();'));
    expect(functions(setup)['public.sell_again']!, contains('perform private.close_expired();'));
    expect(grantedTo(setup, 'authenticated'), contains('close_expired_items'));
    expect(grantedTo(update, 'authenticated'), contains('close_expired_items'));
  });

  test('add_parcel_listing: one listing at a time. A live or sold listing refuses it, an old back listing is closed first (regression)', () {
    for (final sql in [setup, update]) {
      final body = functions(sql)['public.add_parcel_listing']!;
      expect(body, contains("if exists (select 1 from public.items i where i.parcel_id = p.id and i.status in ('live', 'sold')) then raise exception 'This parcel is already on sale.';"));
      expect(body, contains("update public.items set status = 'removed' where parcel_id = p.id and status = 'back';"));
    }
  });

  test('a picture or document is used for one parcel only, and the owner of a parcel cannot change its courier or tracking after a document (regression)', () {
    for (final sql in [setup, update]) {
      expect(functions(sql)['public.add_parcel_evidence']!, contains('where pe.file = evidence_file'));
      expect(functions(sql)['public.update_parcel_details']!, contains("if p.status not in ('registered', 'awaiting_evidence', 'rejected') and (c <> p.courier or t <> p.tracking_ref) then"));
    }
  });

  test('place_order refuses an item whose parcel is not listed (regression)', () {
    for (final sql in [setup, update]) {
      expect(functions(sql)['public.place_order']!, contains("pa.status = 'listed'"));
    }
  });

  test('every SECURITY DEFINER function sets an empty search_path, so nothing outside the schema can be swapped in (regression)', () {
    for (final sql in [setup, update]) {
      for (final entry in functions(sql).entries) {
        if (!entry.value.contains('security definer')) continue;
        expect(entry.value, contains("set search_path = ''"), reason: '${entry.key} has no empty search_path');
      }
    }
  });

  test('the trigger functions and the expiry helper cannot be called by a person (revoked from public, anon and authenticated) (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains('revoke execute on function private.follow_listing(), private.listing_parcel_fixed(), private.close_expired()'));
      expect(sql, contains('revoke execute on function private.history_frozen() from public, anon, authenticated;'));
      expect(grantedTo(sql, 'authenticated'), isNot(contains('close_expired')));
    }
  });

  test('report reasons: the SQL list matches config.dart, each reason has one kind, and a removal works out its kind before the reports close (regression)', () {
    final kinds = functions(setup)['private.report_kind']!;
    final sqlReasons = {for (final m in RegExp(r"when '([^']+)' then '(\w+)'").allMatches(kinds)) (m.group(1)!, m.group(2)!)};
    final dartReasons = {
      for (final r in custodyReasons) (r, 'custody'),
      for (final r in conductReasons) (r, 'conduct'),
      for (final r in listingReasons) (r, 'listing'),
    };
    expect(sqlReasons, dartReasons, reason: 'private.report_kind and config.dart must list the same reasons and kinds');
    expect(reportReasons.toSet(), dartReasons.map((x) => x.$1).toSet());
    for (final sql in [setup, update]) {
      expect(functions(sql)['public.report_item']!, contains('if private.report_kind(why) is null then raise exception'));
      final close = functions(sql)['public.close_report']!;
      expect(close, contains('if char_length(why) < 3 or char_length(why) > 200 then raise exception'), reason: 'a removal needs a reason');
      expect(close, contains("insert into public.item_removals (item_id, kind, reason, actor_id) values (target, kind, why,"), reason: 'the kind and reason are written to the private table');
      expect(close.indexOf('kind := private.removal_kind(target)'), lessThan(close.indexOf('update public.reports set done = true')), reason: 'the kind is worked out before the reports are closed');
      expect(close.indexOf('insert into public.item_removals'), lessThan(close.indexOf("update public.items set status = 'removed' where id = target")), reason: 'the row exists before the trigger reads it');
      final follow = functions(sql)['private.follow_listing']!;
      expect(follow, contains("select r.kind, r.reason into rk, rr from public.item_removals r where r.item_id = new.id;"), reason: 'the trigger reads the kind from the private table');
      expect(follow, contains("if rk = 'custody' and"), reason: 'a back removal moves the parcel only for custody');
      expect(follow, contains("if rk is distinct from 'listing' and rk is distinct from 'conduct' then"), reason: 'a live removal with no kind is custody');
    }
  });

  test('removal reasons are private: items has no reason column, the item read rules are unchanged, and only the seller and admin read item_removals (regression)', () {
    expect(setup, isNot(contains('removal_reason')), reason: 'the reason must not be a column of items (buyers can read items they ordered)');
    expect(update, isNot(contains('removal_reason')));
    expect(online, isNot(contains('removal_reason')), reason: 'the app must not ask for it through the items select');
    expect(setup, contains('create table if not exists public.item_removals'));
    expect(setup, contains('alter table public.item_removals enable row level security;'));
    expect(setup, contains('create policy "removal reason, for the seller or admin only" on public.item_removals for select to authenticated'));
    expect(setup, contains('or exists (select 1 from public.items i where i.id = item_removals.item_id and i.seller_id = (select private.my_id()))'));
    expect(setup, contains('grant select on public.parcels, public.parcel_events, public.parcel_evidence, public.item_removals to authenticated;'));
    expect(setup, contains('create policy "own items, ordered items, or admin" on public.items'), reason: 'the existing item read rule is kept');
  });

  test('every old function signature is dropped by its exact old argument list, before the new one is created (regression)', () {
    final drops = {
      'drop function if exists public.add_item(text, text, text, uuid, int, int, text);',
      'drop function if exists public.add_item(text, text, text, uuid, int, int, text, boolean);',
      'drop function if exists public.close_report(uuid, boolean);',
      'drop function if exists public.register_parcel(text, text, text, text, uuid);',
      'drop function if exists public.register_parcel(text, text, text, text, uuid, boolean);',
    };
    for (final sql in [setup, update]) {
      for (final d in drops) {
        expect(sql, contains(d), reason: 'missing: $d');
      }
      // The close_report drop must come before its create, or the old overload would stay.
      expect(sql.indexOf('drop function if exists public.close_report(uuid, boolean);'),
          lessThan(sql.indexOf('create or replace function public.close_report(')), reason: 'close_report drop must come first');
    }
  });

  test('the preflight file only reads: no statement that writes, changes, deletes or grants anything (regression)', () {
    final text = code(File('supabase/preflight_readonly.sql').readAsStringSync());
    final write = RegExp(r'\b(insert|update|delete|drop|alter|create|grant|revoke|truncate|set|call|copy|do)\b', caseSensitive: false);
    expect(write.firstMatch(text)?.group(0), isNull, reason: 'the preflight must not write');
    expect(text, contains('information_schema'));
  });

  test('the Terms version is the same in Dart and in both SQL files (regression)', () {
    for (final sql in [setup, update]) {
      expect(functions(sql)['private.own_stock_terms']!, contains("'$ownStockTermsVersion'"), reason: 'config.dart and private.own_stock_terms must match');
      expect(functions(sql)['public.add_item']!, contains('coalesce(item_terms_version, '));
      expect(functions(sql)['public.register_parcel']!, contains('coalesce(parcel_terms_version, '));
    }
  });

  test('the reasons that buyers choose are the same in config.dart and in the docs (regression)', () {
    final docs = [File('AGENTS.md').readAsStringSync(), File('supabase/README.md').readAsStringSync()];
    for (final reason in reportReasons) {
      for (final doc in docs) {
        expect(doc, contains(reason), reason: '"$reason" is missing from a document');
      }
    }
  });

  test('a parcel table has an own-stock declaration check, so an own-stock parcel cannot be saved without it (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains("check (source <> 'inventory' or (declared_at is not null and declared_terms is not null))"));
    }
  });

  test('an old project with rows the new rules refuse stops before any constraint change (regression)', () {
    for (final sql in [setup, update]) {
      expect(sql, contains("raise exception 'Old document kinds were found in parcel_evidence."));
      expect(sql, contains("raise exception 'Own-stock parcels without a declaration were found."));
    }
  });

  test('every grant or revoke on a function comes after the function is created, so a fresh run and an upgrade do not stop (regression)', () {
    for (final entry in {'setup.sql': setup, 'update_1.sql': update}.entries) {
      final created = <String, int>{};
      for (final m in RegExp(r'create or replace function ((?:public|private)\.\w+)\(').allMatches(entry.value)) {
        created.putIfAbsent(m.group(1)!, () => m.start);
      }
      for (final m in RegExp(r'(?:grant|revoke) execute on function([\s\S]*?);').allMatches(entry.value)) {
        for (final n in RegExp(r'((?:public|private)\.\w+)\(').allMatches(m.group(1)!)) {
          final name = n.group(1)!;
          expect(created.containsKey(name) && created[name]! < m.start, isTrue,
              reason: '${entry.key}: $name is granted or revoked before it is created');
        }
      }
    }
  });
}
