import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'project.dart';

/// What staff read when the company server cannot be reached. Plain words, no technical text.
const String kServerAway = 'The company server is not answering right now. Please try again in a few minutes. Your work is safe on this phone and will go across by itself.';

/// What went wrong when talking to the laptop server. [status] 0 means the server could not be reached.
class ServerException implements Exception {
  final int status;
  final String code;
  final String message;

  /// The technical reason (for example "HandshakeException"), kept for the office. Never shown to staff.
  final String detail;
  const ServerException(this.status, this.code, this.message, [this.detail = '']);
  bool get offline => status == 0;
  /// The server knows who you are but you may not use the app (not registered, switched off).
  bool get notAllowed => status == 403 && (code == 'not_registered' || code == 'deactivated');
  @override
  String toString() => message;
}

/// "192.168.1.20:4000" -> "http://192.168.1.20:4000"; trailing slashes removed.
String normalizeServerUrl(String v) {
  var s = v.trim();
  if (s.isEmpty) return '';
  if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// The phone's side of the laptop server API. Every call carries the Firebase ID token.
class ServerClient {
  final String Function() baseUrl;
  final Future<String?> Function({bool force}) token;
  final http.Client _http;
  ServerClient({required this.baseUrl, required this.token, http.Client? client}) : _http = client ?? http.Client();

  Future<http.Response> _send(String method, String path, String? tok, Object? body, Duration timeout) async {
    final base = normalizeServerUrl(baseUrl());
    if (base.isEmpty) throw const ServerException(0, 'no_server', 'The server address is not set. Open Settings and enter it.');
    try {
      final req = http.Request(method, Uri.parse('$base$path'));
      if (tok != null) req.headers['Authorization'] = 'Bearer $tok';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      final streamed = await _http.send(req).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ServerException(0, 'timeout', kServerAway);
    } on FormatException {
      throw const ServerException(0, 'bad_address', 'The server address is not valid.');
    } catch (e) {
      // Staff see one plain sentence. The technical reason is only kept for the office (see ServerException.detail).
      var why = e.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (why.length > 110) why = '${why.substring(0, 110)}...';
      throw ServerException(0, 'offline', kServerAway, why);
    }
  }

  Future<http.Response> _call(String method, String path, {Object? body, Duration timeout = const Duration(seconds: 25)}) async {
    String? tok;
    try {
      tok = await token(force: false);
    } catch (_) {
      throw const ServerException(0, 'offline', 'Could not refresh your sign-in. Check your internet connection.');
    }
    if (tok == null) throw const ServerException(401, 'sign_in_required', 'Please sign in again.');
    var res = await _send(method, path, tok, body, timeout);
    if (res.statusCode == 401) {
      // the token may simply have expired: get a fresh one once
      try {
        tok = await token(force: true);
      } catch (_) {
        tok = null;
      }
      if (tok != null) res = await _send(method, path, tok, body, timeout);
    }
    return res;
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

  Future<Map<String, dynamic>> _json(http.Response res) async {
    if (res.statusCode < 200 || res.statusCode >= 300) throw _error(res);
    try {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is Map) return j.cast<String, dynamic>();
    } catch (_) {}
    throw const ServerException(502, 'bad_reply', 'The server sent something unexpected. Is the address right?');
  }

  /// Who am I, the office position and the hierarchy.
  Future<Map<String, dynamic>> session() async => _json(await _call('GET', '/api/session'));

  /// Pushes local changes and pulls everything changed since [since].
  Future<Map<String, dynamic>> sync({required int since, required Map<String, List<Map<String, dynamic>>> push}) async =>
      _json(await _call('POST', '/api/sync', body: {'since': since, 'push': push}, timeout: const Duration(seconds: 60)));

  /// The signed-in customer's own project status (the leads that carry their mobile number).
  Future<List<ProjectInfo>> myProjects() async {
    final j = await _json(await _call('GET', '/api/my-project'));
    final l = j['projects'];
    return l is List ? l.whereType<Map>().map((e) => ProjectInfo.fromJson(e.cast<String, dynamic>())).where((p) => p.id.isNotEmpty).toList() : <ProjectInfo>[];
  }

  Future<String> quoteNumber() async {
    final j = await _json(await _call('POST', '/api/quote-number', body: <String, dynamic>{}));
    final n = (j['number'] as String?) ?? '';
    if (n.isEmpty) throw const ServerException(502, 'bad_reply', 'The server did not send a quotation number.');
    return n;
  }

  /// [name] is `profile` or `att-<attendance id>`.
  Future<void> putPhoto(String name, Uint8List bytes) async {
    await _json(await _call('PUT', '/api/photo/$name', body: {'dataBase64': base64Encode(bytes)}, timeout: const Duration(seconds: 90)));
  }

  Future<Uint8List?> getPhoto(String mobile, String name) async {
    final res = await _call('GET', '/api/photo/$mobile/$name', timeout: const Duration(seconds: 40));
    if (res.statusCode == 404) return null;
    if (res.statusCode < 200 || res.statusCode >= 300) throw _error(res);
    return res.bodyBytes;
  }

  /// The checklists of documents for every state, and the revision they belong to.
  Future<Map<String, dynamic>> docLists() async => _json(await _call('GET', '/api/doc-lists'));

  /// Uploads one document of a lead. [docId] is made on the phone, so sending it again replaces the same file.
  Future<void> putLeadDoc({required String leadId, required String docId, required String key, required String fileName, required Uint8List bytes}) async {
    await _json(await _call('PUT', '/api/lead-doc/$leadId/$docId', body: {'key': key, 'fileName': fileName, 'dataBase64': base64Encode(bytes)}, timeout: const Duration(seconds: 120)));
  }

  /// Removes one document of a lead (a document the server no longer has counts as removed).
  Future<void> deleteLeadDoc({required String leadId, required String docId}) async {
    await _json(await _call('DELETE', '/api/lead-doc/$leadId/$docId'));
  }

  /// The file of a document (the owner's, or any employee's for a manager). Null when the server does not have it.
  Future<Uint8List?> getLeadDoc(String owner, String leadId, String docId) async {
    final res = await _call('GET', '/api/lead-doc/$owner/$leadId/$docId', timeout: const Duration(seconds: 120));
    if (res.statusCode == 404) return null;
    if (res.statusCode < 200 || res.statusCode >= 300) throw _error(res);
    return res.bodyBytes;
  }

  /// Manager only: the inverter plants all managers share, with the portal logins.
  Future<Map<String, dynamic>> plants() async => _json(await _call('GET', '/api/plants'));

  /// Manager only: adds a plant (or updates the plant [id]). The same portal login is never listed twice.
  Future<Map<String, dynamic>> savePlant({String id = '', required String label, required Map<String, dynamic> cfg, String password = '', String apiSecret = ''}) async {
    final body = {'label': label, 'cfg': cfg, 'password': password, 'apiSecret': apiSecret};
    final j = await _json(await _call(id.isEmpty ? 'POST' : 'PUT', id.isEmpty ? '/api/plants' : '/api/plants/$id', body: body));
    final p = j['plant'];
    if (p is! Map) throw const ServerException(502, 'bad_reply', 'The server sent something unexpected.');
    return p.cast<String, dynamic>();
  }

  /// Manager only: removes a plant for every manager.
  Future<void> deletePlant(String id) async {
    await _json(await _call('DELETE', '/api/plants/$id'));
  }

  /// Manager only: records of the whole team.
  Future<List<Map<String, dynamic>>> team(String kind, {String status = '', String day = '', int limit = 300}) async {
    final q = <String, String>{if (status.isNotEmpty) 'status': status, if (day.isNotEmpty) 'day': day, 'limit': '$limit'};
    final path = Uri(path: '/api/team/$kind', queryParameters: q).toString();
    final j = await _json(await _call('GET', path));
    final items = j['items'];
    return items is List ? items.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Map<String, dynamic>>[];
  }

  /// Manager only: approve / reject a leave or a tour bill (or mark a bill reimbursed).
  Future<void> decide({required String kind, required String owner, required String id, required String status, String note = ''}) async {
    await _json(await _call('POST', '/api/team/decide', body: {'kind': kind, 'owner': owner, 'id': id, 'status': status, 'note': note}));
  }

  /// Veera on the laptop server (real AI). Throws a [ServerException] with code `veera_ai_off` when no key is set there.
  /// The server decides from the sign-in whether this is the employee or the customer assistant, and says which it was.
  /// For staff the answer may also carry a [quotation] request that the AI prepared (the server has checked it).
  Future<({String reply, String role, Map<String, dynamic>? quotation})> veera(String message, List<({bool fromUser, String text})> history) async {
    final j = await _json(await _call('POST', '/api/veera', body: {
      'message': message,
      'history': [for (final h in history) {'from': h.fromUser ? 'user' : 'veera', 'text': h.text}],
    }, timeout: const Duration(seconds: 70)));
    final q = j['quotation'];
    return (reply: '${j['reply'] ?? ''}', role: '${j['role'] ?? ''}', quotation: q is Map ? q.cast<String, dynamic>() : null);
  }

  void close() => _http.close();
}
