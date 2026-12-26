import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Where the data is kept. PhoneDatabase is the demo, SupabaseDatabase is the online one.
abstract class Database {
  /// Online, the server checks and saves each action, and other people see it too.
  bool get isOnline;

  /// Online, this gives only what the person who is logged in may see.
  Future<Map<String, List<Json>>> load();

  /// Demo only: the app checks the rules itself and saves the rows.
  Future<void> save(String table, Json row);
  Future<void> clear();

  /// Online only: asks the server to do something. Throws a Problem if the server says no.
  Future<void> run(String action, Json details);

  /// Gives the picture of a parcel document as base64 text. The demo keeps it on the phone already.
  /// Online it is read from the private Storage bucket, and only the seller who sent it and the admin can read it.
  Future<String> evidenceFile(String file) async => file;
}

const tables = ['cities', 'members', 'items', 'orders', 'reports', 'notices', 'logins', 'parcels', 'parcel_events', 'parcel_evidence'];

/// Keeps everything on this one phone. Good for the first version and for showing the app.
class PhoneDatabase implements Database {
  // The app's first name. Keep it, or data that people already saved will not open.
  static const _prefix = 'carepoint_';
  final _prefs = SharedPreferencesAsync();
  Map<String, List<Json>> _data = {};

  @override
  bool get isOnline => false;
  @override
  Future<void> run(String action, Json details) => throw UnsupportedError(action);
  @override
  Future<String> evidenceFile(String file) async => file;

  @override
  Future<Map<String, List<Json>>> load() async {
    _data = {
      for (final t in tables) t: [for (final r in jsonDecode(await _prefs.getString('$_prefix$t') ?? '[]')) Json.from(r)],
    };
    return _data;
  }

  @override
  Future<void> save(String table, Json row) async {
    final rows = _data.putIfAbsent(table, () => []);
    final at = rows.indexWhere((r) => r['id'] == row['id']);
    at < 0 ? rows.add(row) : rows[at] = row;
    await _prefs.setString('$_prefix$table', jsonEncode(rows));
  }

  @override
  Future<void> clear() async {
    _data = {};
    for (final t in tables) {
      await _prefs.remove('$_prefix$t');
    }
  }
}
