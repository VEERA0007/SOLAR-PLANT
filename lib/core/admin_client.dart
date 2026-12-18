import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'server_client.dart';

/// The admin side of the laptop server API (`/api/admin/...`).
///
/// Unlike [ServerClient] it does not use the Firebase sign-in: the admin signs in with the
/// admin password set on the laptop and gets a short-lived token that this object keeps in
/// memory only. The server only answers these calls on the laptop or its own Wi-Fi network.
class AdminClient {
  final String Function() baseUrl;
  final http.Client _http;
  String? _token;
  AdminClient({required this.baseUrl, http.Client? client}) : _http = client ?? http.Client();

  bool get signedIn => _token != null;

  Future<http.Response> _send(String method, String path, Object? body, {bool auth = true}) async {
    final base = normalizeServerUrl(baseUrl());
    if (base.isEmpty) {
      throw const ServerException(0, 'no_server', 'The laptop server address is not set, so the Admin Portal cannot open.');
    }
    try {
      final req = http.Request(method, Uri.parse('$base$path'));
      if (auth && _token != null) req.headers['Authorization'] = 'Bearer $_token';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      const t = Duration(seconds: 25);
      final streamed = await _http.send(req).timeout(t);
      return await http.Response.fromStream(streamed).timeout(t);
    } on TimeoutException {
      throw const ServerException(0, 'timeout', 'The server did not answer. Check that the laptop is on and you are on its network.');
    } on FormatException {
      throw const ServerException(0, 'bad_address', 'The server address is not valid.');
    } catch (e) {
      // Android refuses plain http:// in builds made without the cleartext switch
      if (e.toString().toLowerCase().contains('cleartext')) {
        throw const ServerException(0, 'cleartext', 'This app build does not allow http:// addresses. Use an https:// address, or ask for a build made with ALLOW_CLEARTEXT.');
      }
      throw const ServerException(0, 'offline', 'Cannot reach the server. Check the address, that the laptop server is running, and that the phone is on the same Wi-Fi.');
    }
  }

  ServerException _error(http.Response res) {
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map) {
        return ServerException(res.statusCode, (j['error'] as String?) ?? 'error', (j['message'] as String?) ?? 'The server refused the request (${res.statusCode}).');
      }
    } catch (_) {}
    return ServerException(res.statusCode, 'error', 'The server answered with an error (${res.statusCode}).');
  }

  Map<String, dynamic> _json(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      // a lapsed admin session: ask for the PIN again
      if (res.statusCode == 401 && _error(res).code == 'admin_sign_in_required') _token = null;
      throw _error(res);
    }
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map) return j.cast<String, dynamic>();
    } catch (_) {}
    throw const ServerException(502, 'bad_reply', 'The server sent something unexpected. Is the address right?');
  }

  /// Signs in with the admin e-mail and password (the "Admin Portal Sign In" popup).
  Future<void> login(String email, String password) async {
    final j = _json(await _send('POST', '/api/admin/login', {'email': email.trim(), 'password': password}, auth: false));
    final t = j['token'];
    if (t is! String || t.isEmpty) throw const ServerException(502, 'bad_reply', 'The server did not send an admin session.');
    _token = t;
  }

  Future<void> logout() async {
    if (_token == null) return;
    try {
      await _send('POST', '/api/admin/logout', <String, dynamic>{});
    } catch (_) {
      // leaving anyway
    }
    _token = null;
  }

  /// People, office, hierarchy, pending items, storage and the server version.
  Future<AdminOverview> overview() async => AdminOverview.fromJson(_json(await _send('GET', '/api/admin/overview', null)));

  /// Adds or updates one person (the mobile number is the key).
  Future<Map<String, dynamic>> saveUser(Map<String, dynamic> user) async {
    final j = _json(await _send('PUT', '/api/admin/users', user));
    final u = j['user'];
    return u is Map ? u.cast<String, dynamic>() : user;
  }

  Future<void> deleteUser(String mobile) async {
    _json(await _send('DELETE', '/api/admin/users/$mobile', null));
  }

  Future<Map<String, dynamic>> saveOffice({required String label, required double lat, required double lng, required double radiusM}) async {
    final j = _json(await _send('PUT', '/api/admin/office', {'label': label, 'lat': lat, 'lng': lng, 'radiusM': radiusM}));
    final o = j['office'];
    return o is Map ? o.cast<String, dynamic>() : <String, dynamic>{};
  }

  Future<void> clearOffice() async {
    _json(await _send('DELETE', '/api/admin/office', null));
  }
}

/// One person in the admin list. [raw] keeps every field the server sent so that saving an
/// edit does not drop anything this screen does not show.
class AdminPerson {
  final Map<String, dynamic> raw;
  const AdminPerson(this.raw);

  String _s(String k) => (raw[k] as String?) ?? '';
  String get mobile => _s('mobile');
  String get name => _s('name');
  String get role => _s('role') == 'employee' ? 'employee' : 'customer';
  bool get isEmployee => role == 'employee';
  bool get isManager => isEmployee && raw['isManager'] == true;
  bool get active => raw['active'] != false;
  String get designation => _s('designation');
  String get email => _s('email');
  String get branch => _s('branch');
  String get department => _s('department');
  String get employeeId => _s('employeeId');
  String get notes => _s('notes');
  String get usc => _s('usc');
}

class AdminOverview {
  final List<AdminPerson> people;
  final Map<String, dynamic> office;
  final int pendingLeaves;
  final int pendingTours;
  final String serverVersion;
  final String time;
  final Map<String, dynamic> storage;
  const AdminOverview({
    required this.people,
    required this.office,
    required this.pendingLeaves,
    required this.pendingTours,
    required this.serverVersion,
    required this.time,
    required this.storage,
  });

  factory AdminOverview.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> maps(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Map<String, dynamic>>[];
    Map<String, dynamic> map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
    return AdminOverview(
      people: maps(j['users']).map(AdminPerson.new).toList(),
      office: map(j['office']),
      pendingLeaves: maps(j['pendingLeaves']).length,
      pendingTours: maps(j['pendingTours']).length,
      serverVersion: (j['serverVersion'] as String?) ?? '',
      time: (j['time'] as String?) ?? '',
      storage: map(j['storage']),
    );
  }

  int get customers => people.where((p) => !p.isEmployee).length;
  int get employees => people.where((p) => p.isEmployee).length;
  int get blocked => people.where((p) => !p.active).length;
}
