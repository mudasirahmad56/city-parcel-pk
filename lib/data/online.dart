import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import 'database.dart';
import 'login.dart';
import 'models.dart';
import 'store.dart';

/// The online database. The tables, the rules and the functions are in supabase/setup.sql.
class SupabaseDatabase implements Database {
  SupabaseDatabase(this._client);
  final SupabaseClient _client;

  static const _item = 'id,sellerId:seller_id,cityId:city_id,title,category,condition,oldPrice:old_price,newPrice:new_price,photo,status,over,liveAt:live_at,created_at,parcelId:parcel_id';
  // Parcels: the database gives only what the person may see (the seller of a parcel, or the admin).
  static const _parcel = 'id,sellerId:seller_id,source,title,courier,trackingRef:tracking_ref,cityId:city_id,status,at:created_at,declaredAt:declared_at,declaredTerms:declared_terms';
  static const _event = 'id,parcelId:parcel_id,from:from_status,to:to_status,note,at:created_at';
  static const _evidence = 'id,parcelId:parcel_id,uploaderId:uploader_id,kind,file,review:review_status,reviewNote:review_note,at:created_at';

  @override
  bool get isOnline => true;
  @override
  Future<void> save(String table, Json row) async {}
  @override
  Future<void> clear() async {}

  @override
  Future<Map<String, List<Json>>> load() async {
    // Listings whose days are over go back to their parcels first. Each load does this, so the parcels stay in step.
    // If the server does not have this function yet (an old project), reading still works.
    try {
      await _client.rpc<void>('close_expired_items');
    } catch (_) {}
    final user = _client.auth.currentUser?.id;
    final [cities, live, sellers, members, orders, reports, notices] = await Future.wait<List<Json>>([
      _client.from('cities').select('id,name,urdu,open').order('created_at', ascending: true).order('name', ascending: true),
      _client.from('items').select(_item).eq('status', 'live').order('live_at', ascending: false).limit(300),
      _client.rpc<List<dynamic>>('sellers').then((rows) => [for (final r in rows) Json.from(r)]),
      if (user == null) ...[
        Future.value([]), Future.value([]), Future.value([]), Future.value([]),
      ] else ...[
        _client.from('members').select('id,login_id,name,email,phone,role,cityId:city_id,active,shop_name,shop_about,shop_location,shop_link,check:check_state,address,avatar,notify').order('created_at', ascending: true),
        _client.from('orders').select('id,itemId:item_id,buyerId:buyer_id,buyerName:buyer_name,phone,address,price,fee,status,created_at,item:items($_item)').order('created_at', ascending: false).limit(500),
        _client.from('reports').select('id,itemId:item_id,memberId:member_id,reason,done,item:items($_item)').eq('done', false).order('created_at', ascending: true),
        _client.from('notices').select('id,memberId:member_id,text,read:is_read,createdAt:created_at').order('created_at', ascending: false).limit(100),
      ],
    ]);
    final me = members.where((m) => m['login_id'] == user).firstOrNull;
    final mine = me?['role'] == 'seller' ? await _client.from('items').select(_item).eq('seller_id', me!['id']).order('created_at', ascending: false).limit(500) : <Json>[];
    final fees = me?['role'] == 'admin' && me!['active'] ? await _client.rpc<int>('fees_earned') : null;
    final parcels = me == null ? <Json>[] : await _client.from('parcels').select(_parcel).order('created_at', ascending: false).limit(500);
    final events = me == null ? <Json>[] : await _client.from('parcel_events').select(_event).order('created_at', ascending: true).limit(2000);
    final evidence = me == null ? <Json>[] : await _client.from('parcel_evidence').select(_evidence).order('created_at', ascending: true).limit(500);

    // Items come from the shop, the seller's own list, orders and reports. Each one is kept once.
    final items = <String, Json>{
      for (final i in [...live, ...mine, for (final r in [...orders, ...reports]) if (r['item'] != null) Json.from(r['item'])]) i['id']: i,
    }.values.toList()
      ..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at']));
    final known = {for (final m in members) m['id']};
    return {
      'cities': cities,
      'members': [
        for (final m in members) {...m, 'business': m['shop_name'] == null ? null : _shop(m)},
        for (final s in sellers)
          if (!known.contains(s['id']))
            {'id': s['id'], 'name': s['shop_name'], 'phone': '', 'role': 'seller', 'cityId': s['city_id'], 'active': s['can_sell'], 'check': 'verified', 'business': _shop(s)},
      ],
      'items': [
        for (final i in items)
          {
            ...i,
            'status': i['over'] == true ? 'back' : i['status'],
            'liveAt': DateTime.parse(i['liveAt']).millisecondsSinceEpoch,
            'photo': i['photo'] == '' ? '' : _client.storage.from('photos').getPublicUrl(i['photo']),
          },
      ],
      'orders': orders.reversed.where((o) => o['item'] != null).toList(),
      'reports': reports.where((r) => r['item'] != null).toList(),
      'notices': noticeRows(notices),
      'parcels': [for (final p in parcels) {...p, 'at': _ms(p['at']), 'declaredAt': p['declaredAt'] == null ? 0 : _ms(p['declaredAt'])}],
      'parcel_events': [for (final e in events) {...e, 'at': _ms(e['at'])}],
      'parcel_evidence': [for (final e in evidence) {...e, 'at': _ms(e['at'])}],
      if (fees != null) 'fees': [{'total': fees}],
    };
  }

  static int _ms(Object? time) => DateTime.parse(time as String).millisecondsSinceEpoch;

  /// The server sends the newest notice first. The store keeps the oldest first, and shows the newest on top.
  static List<Json> noticeRows(List<Json> rows) => [for (final n in rows.reversed) {...n, 'at': DateTime.parse(n['createdAt']).millisecondsSinceEpoch}];

  /// Buyers get only the name of a shop. The other details are for the seller and the admin.
  static Json _shop(Json r) => {'name': r['shop_name'], 'about': r['shop_about'] ?? '', 'location': r['shop_location'] ?? '', 'link': r['shop_link'] ?? ''};

  @override
  Future<void> run(String action, Json details) async {
    final photo = details['item_photo'];
    if (photo is String && photo.isNotEmpty) details = {...details, 'item_photo': await _upload(photo, 'photos')};
    final file = details['evidence_file'];
    if (file is String && file.isNotEmpty) details = {...details, 'evidence_file': await _upload(file, 'parcel-evidence')};
    try {
      await _client.rpc<void>(action, params: details);
    } on PostgrestException catch (e) {
      if (e.code == 'P0001') throw Problem(e.message); // our own messages in setup.sql
      rethrow;
    }
  }

  /// Reads a parcel document from the private bucket. Only the seller who sent it and the admin get it.
  @override
  Future<String> evidenceFile(String file) async {
    try {
      return base64Encode(await _client.storage.from('parcel-evidence').download(file));
    } on StorageException {
      throw Problem('The document could not be opened. Try again.');
    }
  }

  /// Saves the file and gives back its place in Storage. Each member has an own folder in each bucket.
  Future<String> _upload(String photo, String bucket) async {
    final bytes = base64Decode(photo);
    final type = switch (bytes) { [0x89, 0x50, ...] => 'png', [0x52, 0x49, 0x46, 0x46, ...] => 'webp', _ => 'jpeg' };
    final random = Random.secure(), name = [for (var n = 0; n < 16; n++) random.nextInt(16).toRadixString(16)].join();
    final path = '${_client.auth.currentUser?.id}/$name.$type';
    try {
      await _client.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: 'image/$type'));
    } on StorageException {
      throw Problem('The photo could not be saved. Try another one.');
    }
    return path;
  }
}

/// What the last code was for. The code type must match when it is checked.
enum _Kind { signUp, reset, change }

/// Real passwords and real codes by email. SMS and Google need more setup first, see supabase/README.md.
class SupabaseLogin implements LoginService {
  SupabaseLogin(this._auth);
  final GoTrueClient _auth;
  _Kind _kind = _Kind.signUp;

  @override
  bool get isDemo => false;
  @override
  String? get demoCode => null;
  @override
  bool get usesPhone => false;
  @override
  String? get remembered => _auth.currentUser?.email;
  @override
  void open(Database db, List<Json> logins) {}

  @override
  Json? get unfinished => switch (_auth.currentUser?.userMetadata?['join']) { final Map<dynamic, dynamic> d => Json.from(d), _ => null };

  @override
  Future<bool> checkPassword(String contact, String password) async {
    try {
      await _auth.signInWithPassword(email: contact, password: password);
      return true;
    } on AuthException catch (e) {
      if (e.code == 'invalid_credentials') return false;
      if (e.code == 'email_not_confirmed') {
        _kind = _Kind.signUp;
        await sendAgain(contact);
        throw NotVerified(contact);
      }
      throw _problem(e);
    }
  }

  @override
  Future<void> setPassword(String contact, String password) async {
    try {
      await _auth.updateUser(UserAttributes(password: password));
    } on AuthException catch (e) {
      if (e.code != 'same_password') throw _problem(e);
    }
  }

  @override
  Future<void> startSignUp(String contact, String password, Json details) => _try(() async {
        _kind = _Kind.signUp;
        final r = await _auth.signUp(email: contact, password: password, data: {'join': details});
        // Supabase does not send a code to an email that already has an account. It gives back a user without identities.
        if (r.user?.identities?.isEmpty ?? false) throw Problem('This email already has an account. Please log in.');
      });

  @override
  Future<void> startReset(String contact) => _try(() async {
        _kind = _Kind.reset;
        await _auth.resetPasswordForEmail(contact);
      });

  /// Supabase sends the code to the new email. The old email stays until the code is right.
  @override
  Future<void> startChange(String email) => _try(() async {
        _kind = _Kind.change;
        await _auth.updateUser(UserAttributes(email: email));
      });

  @override
  Future<void> sendAgain(String contact) => switch (_kind) {
        _Kind.reset => startReset(contact),
        _Kind.change => startChange(contact),
        _Kind.signUp => _try(() => _auth.resend(email: contact, type: OtpType.signup)),
      };

  @override
  Future<void> checkCode(String contact, String code) => _try(() => _auth.verifyOTP(
        email: contact,
        token: code.trim(),
        type: switch (_kind) { _Kind.reset => OtpType.recovery, _Kind.change => OtpType.emailChange, _Kind.signUp => OtpType.signup },
      ));

  /// Online the login is the email, which Supabase already moved. Nothing to do here.
  @override
  Future<void> moveLogin(String from, String to) async {}

  @override
  Future<void> logout() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // Without internet the login is still removed from this device.
    }
  }

  @override
  Future<Social> social(SocialApp app) => throw Problem('${app.label} is not connected yet.');

  /// Asks Supabase first: if this login is off in the dashboard, the person gets one short message.
  @override
  Future<void> startOAuth(SocialApp app) async {
    if (!await _providerOn(app)) throw Problem('${app.label} login is not ready yet. Please use your email.');
    _tapped = app;
    try {
      await _auth.signInWithOAuth(
        app == SocialApp.google ? OAuthProvider.google : OAuthProvider.facebook,
        redirectTo: oauthRedirect,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
    } catch (_) {
      _tapped = null;
      throw Problem('Could not open ${app.label}. Try again.');
    }
  }

  /// The app the person tapped on the last Google or Facebook button. Null when none is waiting.
  SocialApp? _tapped;

  /// Gives the person back when Google or Facebook sent them to the app.
  /// Errors (no internet, cancelled) are passed on as stream errors, and the stream keeps going.
  @override
  Stream<Social> get signedIn => _auth.onAuthStateChange.expand((e) {
        final user = e.session?.user;
        final app = _tapped;
        final p = e.event == AuthChangeEvent.signedIn && user != null && app != null ? socialOf(user, app) : null;
        if (p != null) _tapped = null;
        return p == null ? const <Social>[] : [p];
      });

  /// Who the person is, if this user has the tapped app among their logins. Email-only users give null.
  /// Google or Facebook may be the second login, not the first: Supabase lists all of them in `providers`.
  static Social? socialOf(User user, SocialApp app) {
    final providers = [user.appMetadata['provider'], ...?(user.appMetadata['providers'] as List?)];
    final email = user.email;
    if (!providers.contains(app.name) || email == null) return null;
    final meta = user.userMetadata ?? {};
    final name = meta['full_name'] ?? meta['name'];
    return (app: app, name: name is String && name.trim().length >= 2 ? name.trim() : email.split('@').first, email: email.toLowerCase());
  }

  /// Only if the person's first login was with this app, and its picture is a secure web address.
  @override
  String? socialPicture(SocialApp app) {
    final user = _auth.currentUser;
    if (user?.appMetadata['provider'] != app.name) return null;
    final picture = user?.userMetadata?['picture'] ?? user?.userMetadata?['avatar_url'];
    return picture is String && picture.startsWith('https://') ? picture : null;
  }

  /// Reads the login settings of the project. Only the publishable key is sent.
  static Future<bool> _providerOn(SocialApp app) async {
    try {
      final res = await http.get(Uri.parse('$supabaseUrl/auth/v1/settings'), headers: {'apikey': supabaseKey}).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final external = (jsonDecode(res.body) as Map)['external'];
      return external is Map && external[app.name] == true;
    } catch (_) {
      return false; // no internet: the login is treated as off
    }
  }

  /// If the person asks again within a minute, Supabase sends nothing, because the last code still works.
  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on AuthException catch (e) {
      if (e.code == 'over_email_send_rate_limit' && e.message.contains('only request this after')) return;
      throw _problem(e);
    }
  }

  /// Turns an error from Supabase into one short sentence. An unknown one stays as it is, and the page says "Try again".
  static Exception _problem(AuthException e) => switch (e.code) {
        'otp_expired' => Problem('This code is wrong or too old. Check it, or send a new code.'),
        'user_already_exists' || 'email_exists' => Problem('This email already has an account. Please log in.'),
        'over_email_send_rate_limit' || 'over_request_rate_limit' => Problem('Too many tries. Wait a while and try again.'),
        'weak_password' => Problem('This password is too easy. Choose a longer one.'),
        'email_address_invalid' => Problem('Write the email like name@example.com.'),
        'email_address_not_authorized' => Problem('Codes cannot be sent to this email yet. The email sender is not set up in Supabase.'),
        'user_banned' => Problem('This account is blocked. Please contact the admin.'),
        'unexpected_failure' => Problem('The code could not be sent. Try again later.'),
        _ => e,
      };
}
