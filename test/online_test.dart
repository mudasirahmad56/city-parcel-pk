import 'dart:async';

import 'package:cityparcelpk/config.dart';
import 'package:cityparcelpk/data/database.dart';
import 'package:cityparcelpk/data/login.dart';
import 'package:cityparcelpk/data/models.dart';
import 'package:cityparcelpk/data/online.dart';
import 'package:cityparcelpk/data/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

/// Pretends to be the online database. It records every action, and keeps the rows in memory.
class OnlineStub implements Database {
  final calls = <String>[];
  String email = 'old@example.com'; // the email in the members table
  bool joinCopiesEmail = false; // join_app also copies the new email
  final newEmail = 'new@example.com';

  @override
  bool get isOnline => true;
  @override
  Future<Map<String, List<Json>>> load() async => {
        'cities': [
          {'id': 'c1', 'name': 'Karachi', 'urdu': '', 'open': true},
        ],
        'members': [
          {'id': 'm1', 'login_id': null, 'name': 'Sample Buyer', 'email': email, 'phone': '', 'role': 'buyer', 'cityId': 'c1', 'active': true, 'business': null, 'check': 'verified'},
        ],
      };
  @override
  Future<void> save(String table, Json row) async {}
  @override
  Future<void> clear() async {}
  @override
  Future<void> run(String action, Json details) async {
    calls.add(action);
    if (action == 'sync_my_email' || (action == 'join_app' && joinCopiesEmail)) email = newEmail;
  }
  @override
  Future<String> evidenceFile(String file) async => file;
}

/// A login that says the person has a sign up to finish, like after a real code.
class _SignUpLogin extends DemoLogin {
  @override
  Json? get unfinished => {'full_name': 'Sample Buyer', 'wanted_role': 'buyer', 'city': 'c1', 'shop': null};
}

void main() {
  test('the newest notice is on top when the app is online', () {
    final rows = SupabaseDatabase.noticeRows([
      {'id': 'new', 'memberId': 'm1', 'text': 'New order', 'read': false, 'createdAt': '2026-01-02T10:00:00Z'},
      {'id': 'old', 'memberId': 'm1', 'text': 'Old notice', 'read': true, 'createdAt': '2026-01-01T10:00:00Z'},
    ]);
    final s = Store(OnlineStub(), DemoLogin());
    s.notices = [for (final r in rows) Notice.fromRow(r)];
    s.me = Member(id: 'm1', name: 'Sample Buyer', role: Role.buyer, cityId: 'c1');
    expect(s.myNotices.map((n) => n.id), ['new', 'old']);
    expect(s.unreadNotices, 1);
  });

  test('after the code, the new email is copied when the member is not found yet', () async {
    final db = OnlineStub();
    final s = Store(db, _SignUpLogin())..auth.open(db, []);
    await s.start();
    final c = await s.startReset('new@example.com');
    await s.confirm(c, s.auth.demoCode!);
    await s.enter(c, password: 'new pass 22');
    expect(db.calls, ['join_app', 'sync_my_email']);
    expect(s.me!.email, 'new@example.com');
  });

  test('when join_app already finds the member, nothing is copied again', () async {
    final db = OnlineStub()..joinCopiesEmail = true;
    final s = Store(db, _SignUpLogin())..auth.open(db, []);
    await s.start();
    final c = await s.startReset('new@example.com');
    await s.confirm(c, s.auth.demoCode!);
    await s.enter(c, password: 'new pass 22');
    expect(db.calls, ['join_app']);
    expect(s.me!.email, 'new@example.com');
  });

  test('a new email needs two codes online: the new one, then the old one', () async {
    final db = OnlineStub();
    final login = _TwoCodeLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    expect(s.me, isNotNull);
    final e = await s.startEmailChange(db.newEmail);
    expect(await s.confirmEmailChange(e, '111111'), isFalse, reason: 'the new email is not changed yet');
    expect(s.me!.email, 'old@example.com');
    expect(db.calls, isEmpty, reason: 'sync_my_email waits for the second code');
    await expectLater(s.confirmOldEmail('999999'), throwsA(isA<Problem>()), reason: 'the code for the old email must be right');
    await s.confirmOldEmail('222222');
    expect(db.calls, ['sync_my_email']);
    expect(s.me!.email, 'new@example.com');
  });

  test('Google or Facebook: a known person goes straight in', () async {
    final db = OnlineStub();
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    await s.startOAuth(SocialApp.google);
    expect(login.started, [SocialApp.google]);
    login.comeBack((app: SocialApp.google, name: 'Sample Buyer', email: 'old@example.com'));
    await _settle();
    expect(s.me!.email, 'old@example.com');
    expect(s.newSocial, isNull);
    expect(db.calls, isEmpty, reason: 'nothing to join');
  });

  test('Google or Facebook: a new person chooses role, city and shop, then join_app runs', () async {
    final db = OnlineStub()..joinCopiesEmail = true;
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    await s.startOAuth(SocialApp.facebook);
    login.comeBack((app: SocialApp.facebook, name: 'New Person', email: 'new@example.com'));
    await _settle();
    expect(s.me, isNull, reason: 'not logged in before the form is filled');
    expect(s.newSocial!.email, 'new@example.com');
    await s.finishSocialJoin(role: Role.buyer, cityId: 'c1');
    expect(db.calls, ['join_app']);
    expect(s.me!.email, 'new@example.com');
    expect(s.newSocial, isNull);
  });

  test('Google or Facebook: cancel saves nothing and says so', () async {
    final db = OnlineStub();
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    await s.startOAuth(SocialApp.google);
    login.comeBack((app: SocialApp.google, name: 'New Person', email: 'new@example.com'));
    await _settle();
    await s.cancelSocialJoin();
    expect(s.newSocial, isNull);
    expect(s.me, isNull);
    expect(s.socialNote, 'Sign up cancelled. Nothing was saved.');
    expect(db.calls, isEmpty);
  });

  test('a Google or Facebook login that this app did not start is ignored', () async {
    final db = OnlineStub();
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    login.comeBack((app: SocialApp.google, name: 'New Person', email: 'new@example.com'));
    await _settle();
    expect(s.newSocial, isNull);
    expect(db.calls, isEmpty);
  });

  test('Google as the second login still counts, and the tapped app is the one used', () {
    final user = User(
      id: 'u1', aud: 'authenticated', createdAt: '2026-01-01T00:00:00Z', email: 'Ali@Gmail.com',
      appMetadata: {'provider': 'email', 'providers': ['email', 'google']},
      userMetadata: {'full_name': 'Ali Khan'},
    );
    final p = SupabaseLogin.socialOf(user, SocialApp.google);
    expect(p!.app, SocialApp.google);
    expect(p.email, 'ali@gmail.com');
    expect(p.name, 'Ali Khan');
    expect(SupabaseLogin.socialOf(user, SocialApp.facebook), isNull, reason: 'Facebook was not tapped and not joined');
  });

  test('a person with only an email login is not taken as a Google login', () {
    final user = User(id: 'u2', aud: 'authenticated', createdAt: '2026-01-01T00:00:00Z', email: 'b@example.com', appMetadata: {'provider': 'email', 'providers': ['email']}, userMetadata: null);
    expect(SupabaseLogin.socialOf(user, SocialApp.google), isNull);
  });

  test('a login error while waiting stops the wait, says so, and the next login still works', () async {
    final db = OnlineStub();
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    await s.startOAuth(SocialApp.google);
    login.fail(Exception('no internet'));
    await _settle();
    expect(s.socialNote, 'Login did not finish. Try again, or use your email.');
    await s.startOAuth(SocialApp.google); // the person taps again
    login.comeBack((app: SocialApp.google, name: 'New Person', email: 'new@example.com'));
    await _settle();
    expect(s.newSocial!.email, 'new@example.com', reason: 'the stream kept listening after the error');
  });

  test('a login error when the app was not waiting shows nothing', () async {
    final db = OnlineStub();
    final login = _OAuthLogin();
    final s = Store(db, login)..auth.open(db, []);
    await s.start();
    login.fail(Exception('no internet'));
    await _settle();
    expect(s.socialNote, isNull);
  });
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

/// Pretends to be Supabase with "Secure email change": one code goes to the new email, one to the old email.
/// The login only changes after both codes.
class _TwoCodeLogin extends DemoLogin {
  String signed = 'old@example.com';
  bool _newDone = false;

  @override
  String? get remembered => signed;

  @override
  Future<void> startChange(String email) async => _newDone = false;

  @override
  Future<void> checkCode(String contact, String code) async {
    if (contact == 'new@example.com' && code == '111111' && !_newDone) {
      _newDone = true;
      return;
    }
    if (contact == 'old@example.com' && code == '222222' && _newDone) {
      signed = 'new@example.com';
      return;
    }
    throw Problem('This code is not right. Please check it.');
  }
}

/// Pretends that Google or Facebook sent the person back to the app, or that the login failed.
class _OAuthLogin extends DemoLogin {
  final _back = StreamController<Social>.broadcast();
  final started = <SocialApp>[];

  @override
  Future<void> startOAuth(SocialApp app) async => started.add(app);

  @override
  Stream<Social> get signedIn => _back.stream;

  void comeBack(Social p) => _back.add(p);

  void fail(Object error) => _back.addError(error);
}
