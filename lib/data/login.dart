import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../config.dart';
import 'database.dart';
import 'models.dart';
import 'store.dart';

/// Who the person is, as told by Google or Facebook (not connected yet).
typedef Social = ({SocialApp app, String name, String email});

/// Keeps passwords, and checks that an email, mobile number or social account belongs to the person.
/// DemoLogin shows the codes on the screen. SupabaseLogin is the real one.
abstract class LoginService {
  /// True while no real code is sent and no real Google or Facebook account is used.
  bool get isDemo;

  /// The code to show on the screen in the demo. Always null in the real one.
  String? get demoCode;

  /// False while no SMS company is connected. Then people join with an email.
  bool get usesPhone;

  /// Who is still logged in from the last time, or null.
  String? get remembered;

  /// The details of a person who proved the email but whose account was not made yet.
  Json? get unfinished;

  /// Only for the demo, which keeps the scrambled passwords next to the other data.
  void open(Database db, List<Json> logins);

  /// True if the password is right.
  Future<bool> checkPassword(String contact, String password);
  Future<void> setPassword(String contact, String password);

  /// These four send a code. [contact] is an email like name@example.com or a number like 03001234567.
  Future<void> startSignUp(String contact, String password, Json details);
  Future<void> startReset(String contact);
  Future<void> startChange(String email); // a new email of a person who is logged in
  Future<void> sendAgain(String contact);

  /// Throws a [Problem] if the code is wrong or too old.
  Future<void> checkCode(String contact, String code);

  /// The password follows the person when the email or number changes.
  Future<void> moveLogin(String from, String to);

  Future<Social> social(SocialApp app);

  /// Opens Google or Facebook in the browser. Throws a [Problem] if that login is off.
  Future<void> startOAuth(SocialApp app);

  /// Emits when a Google or Facebook login comes back to the app.
  Stream<Social> get signedIn;

  /// The web address of the picture from this app, if the person really logged in with it. Else null.
  String? socialPicture(SocialApp app);
  Future<void> logout();
}

/// Sends nothing: it makes a code and lets the app show it. For showing the project only.
class DemoLogin implements LoginService {
  DemoLogin({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  String? _contact, _code;
  DateTime? _until;
  int _triesLeft = 0;
  late Database _db;
  Map<String, Json> _logins = {};

  @override
  void open(Database db, List<Json> logins) {
    _db = db;
    _logins = {for (final r in logins) r['id']: r};
  }

  /// The password itself is never saved, only a scrambled form of it.
  static String _scramble(String password, String salt) {
    var bytes = utf8.encode('$salt$password');
    for (var n = 0; n < 2000; n++) {
      bytes = Uint8List.fromList(Hmac(sha256, utf8.encode(salt)).convert(bytes).bytes);
    }
    return base64Encode(bytes);
  }

  @override
  Future<bool> checkPassword(String contact, String password) async {
    final r = _logins[contact];
    return r != null && r['hash'] == _scramble(password, r['salt']);
  }

  @override
  Future<void> setPassword(String contact, String password) async {
    final random = Random.secure(), salt = base64Encode([for (var n = 0; n < 16; n++) random.nextInt(256)]);
    final r = {'id': contact, 'salt': salt, 'hash': _scramble(password, salt)};
    _logins[contact] = r;
    try {
      await _db.save('logins', r);
    } catch (_) {
      // It still works until the app closes. The app already warns when it cannot save.
    }
  }

  @override
  bool get isDemo => true;
  @override
  String? get demoCode => _code;

  @override
  bool get usesPhone => true;
  @override
  String? get remembered => null;
  @override
  Json? get unfinished => null;
  @override
  Future<void> logout() async {}

  @override
  Future<void> startSignUp(String contact, String password, Json details) => sendAgain(contact);
  @override
  Future<void> startReset(String contact) => sendAgain(contact);
  @override
  Future<void> startChange(String email) => sendAgain(email);

  @override
  Future<void> moveLogin(String from, String to) async {
    final r = _logins.remove(from);
    if (r == null) return;
    final moved = {...r, 'id': to};
    _logins[to] = moved;
    // The old row is kept, but with no password, so the old email cannot log in any more.
    try {
      await _db.save('logins', {'id': from, 'salt': '', 'hash': ''});
      await _db.save('logins', moved);
    } catch (_) {
      // It still works until the app closes. The app already warns when it cannot save.
    }
  }

  @override
  Future<void> sendAgain(String contact) async {
    _contact = contact;
    _code = '${100000 + Random.secure().nextInt(900000)}';
    _until = _clock().add(const Duration(minutes: codeMinutes));
    _triesLeft = codeTries;
  }

  @override
  Future<void> checkCode(String contact, String code) async {
    if (_code == null || contact != _contact || _clock().isAfter(_until!)) throw Problem('This code is too old. Send a new code.');
    if (_triesLeft < 1) throw Problem('Too many wrong codes. Send a new code.');
    if (code.trim() != _code) {
      _triesLeft--;
      throw Problem('This code is not right. Please check it.');
    }
    _code = null; // a code works only once
  }

  @override
  Future<Social> social(SocialApp app) async => (app: app, name: 'Sample ${app.label} User', email: 'sample.${app.name}@example.com');

  @override
  Future<void> startOAuth(SocialApp app) async => throw Problem('${app.label} login is not ready yet. Please use your email.');

  @override
  Stream<Social> get signedIn => const Stream.empty();

  @override
  String? socialPicture(SocialApp app) => null; // the demo has no real Facebook or Google account
}
