import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solar_plant/core/backend_service.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

// What a standard AES library (not this app's code) produces for the same text, key and IV. The Polycab
// portals check these values, so the app's own AES must match them byte for byte.
const _signFull = 'CBsIByro6WI3SnMPFgURxV+c46hn56DTjA1pxxugPTHH9rtxjRBVTS3mItg9N5wys0LMslrMh3eJhqSRXNxKUPzoHSmPPfW5RcVwXgkyKyRSYQxoUvU+KSTLhEf+sL4/';
const _signLogin = 'CBsIByro6WI3SnMPFgURxYHrx+WvEd/81Sj2iWX2cePs0h0GGds+vStYLOwPf2HFWLKvt5xztz57yZwBoe9n1TjXnxOW/1mS4W1klrH7KpvoYXnZ877CDw2Ufot2m9RD';
const _signGroup = 'tS0/CHlcrKmNnp9ahrZej2Y4wgVMyzSz13hRPY9fFlRaJj7W84EpjOhRv/7gsE1deeG7vciolLsB0x72DvoRhQ==';
const _pwdCipher = 'Dg3zW3rMWJHfN7Dw60Vt+elGcQc+zex+k8ZTCwvJQUhM5NyKAgggNpHwjrcPEEjv';

const _pv = 'pv.polycabmonitoring.com';
const _pro = 'pro.polycabmonitoring.com';

Map<String, dynamic> _body(http.Request r) => (jsonDecode(r.body) as Map).cast<String, dynamic>();

/// The Monitoring portal (pv) for a customer account with two plants.
http.Client _monitoring({bool goodPassword = true, List<String>? paths}) => MockClient((req) async {
      paths?.add('${req.url.host}${req.url.path.split('/').last}');
      if (req.url.host != _pv) return http.Response('', 500);
      final b = _body(req);
      final path = req.url.path;
      if (path.endsWith('/Inverterapi/UserLogin_v1') || path.endsWith('/Inverterapi/UserLogin')) {
        expect(b['MemberID'], 'info@genesis.in');
        expect(b['Password'], 'secret');
        expect(b['sign'], _signLogin, reason: 'the login is signed the way the portal checks it');
        expect(req.headers['Origin'], 'https://$_pv');
        if (!goodPassword) return _json({'status': 'fail'});
        return _json({'status': 'ok', 'MemberAutoID': '55', 'token': 'TOK'});
      }
      if (path.endsWith('/Inverterapi/GroupList')) {
        expect(b['sign'], _signGroup);
        expect(req.headers['Authorization'], 'TOK');
        return _json({
          'AllGroupList': [
            {'AutoID': '9', 'GoodsTypeName': 'Polycab plant one', 'GoodsKWP': 5, 'CurrPac': 3200, 'EToday': 14500, 'InverterStatus': {'Green': 1}},
            {'AutoID': '10', 'GoodsTypeName': 'Polycab plant two', 'GoodsKWP': 10},
            {'AutoID': '9', 'GoodsTypeName': 'a repeat of plant one'},
          ],
        });
      }
      if (path.endsWith('/Inverterapi/GroupDetailList')) {
        return _json({
          'AllInverterList': [
            {'GoodsID': 'PSIS5K0001', 'ModelName': 'PSIS-5K'}
          ]
        });
      }
      return _json({'status': 'ok', 'data': []});
    });

/// The installer's Operation portal (pro): it lists the installer's customers, and each customer's plants.
http.Client _installer() => MockClient((req) async {
      final path = req.url.path;
      if (req.url.host == _pro && path.endsWith('/v2/operationAes256/login')) {
        return _json({'status': 'success', 'token': 'OSS'});
      }
      if (req.url.host == _pro && path.endsWith('/v2/operationAes256/terminaluserinfo')) {
        final page = _body(req)['Page'];
        return _json({
          'data': page == 1
              ? [
                  {'MemberID': 'cust1', 'MemberAutoID': '301'}
                ]
              : [],
        });
      }
      if (req.url.host == _pro && path.endsWith('/Inverterapi/GroupList')) {
        expect(_body(req)['MemberAutoID'], '301');
        expect(req.headers['Authorization'], 'OSS');
        return _json({
          'AllGroupList': [
            {'AutoID': '41', 'GoodsTypeName': 'Customer villa', 'GoodsKWP': 3, 'CurrPac': 1000, 'EToday': 5000},
          ],
        });
      }
      if (req.url.host == _pv && (path.endsWith('/UserLogin_v1') || path.endsWith('/UserLogin'))) return _json({'status': 'fail'});
      return _json({'status': 'ok', 'data': []});
    });

Future<({bool ok, InverterSnapshot? snapshot, String? error})> _sync(http.Client c) => http.runWithClient(
      () => BackendService.syncInverter(
        rawBaseUrl: '',
        config: InverterConfig(authMode: 'website', brand: 'polycab', username: 'info@genesis.in'),
        password: 'secret',
      ),
      () => c,
    );

void main() {
  group('Polycab request signing', () {
    test('the app signs a request exactly as a standard AES-256-CBC library does', () {
      expect(
        BackendService.polycabSignPayload({'MemberID': 'info@genesis.in', 'PassWord': 'P@ss word', 'type': '1', 'remember': false, 'skip': '', 'list': [1, 2]}),
        _signFull,
        reason: 'fields are sorted, empty and true/false fields left out, a list written as "Array"',
      );
    });

    test('a customer password the installer portal hands over is read back', () {
      expect(BackendService.polycabDecryptMemberPwd(_pwdCipher), 'Secret#123');
      expect(BackendService.polycabDecryptMemberPwd('not base64 at all'), isNull);
    });
  });

  group('Polycab sync', () {
    test('a customer account signs in on the Monitoring portal and lists every plant', () async {
      final calls = <String>[];
      final r = await _sync(_monitoring(paths: calls));
      expect(r.ok, true, reason: r.error);
      final snap = r.snapshot!;
      expect(snap.brand, 'polycab');
      expect(snap.plantName, 'Polycab plant one');
      expect(snap.stations.map((s) => s.id).toList(), ['9', '10'], reason: 'a plant listed twice is kept once');
      final first = snap.stations.first;
      expect((first.kwp, first.liveKw, first.todayKwh), (5.0, 3.2, 14.5));
      expect((snap.currentKw, snap.todayKwh, snap.ratedKw), (3.2, 14.5, 5.0));
      expect(snap.model, 'PSIS-5K');
      expect(snap.serial, 'PSIS5K0001');
      expect(snap.specs['Portal'], _pv);
      expect(calls.any((c) => c.contains('GroupDetailList')), true);
    });

    test("an installer's login lists the plants of the customers it looks after", () async {
      final r = await _sync(_installer());
      expect(r.ok, true, reason: r.error);
      final snap = r.snapshot!;
      expect(snap.brand, 'polycab');
      expect(snap.plantName, 'Customer villa (cust1)');
      expect(snap.stations.map((s) => s.id).toList(), ['41']);
      expect(snap.specs['Portal'], _pro);
    });

    test('a refused login says so', () async {
      final r = await _sync(_monitoring(goodPassword: false));
      expect(r.ok, false);
      expect(r.error, contains('login failed'));
    });
  });

  group('inverter makes', () {
    test('only Solis and Polycab are offered, the other makes stay out of the list', () {
      final offered = kInverterBrands.where((b) => kOfferedInverterBrands.contains(b.$1)).map((b) => b.$2).toList();
      expect(offered, ['SolisCloud', 'Polycab']);
    });

    test('a plant saved under the old Polycab id still opens as Polycab', () {
      expect(InverterConfig.fromJson({'brand': 'polygun'}).brand, 'polycab');
      expect(InverterSnapshot.fromJson({'brand': 'polygun'}).brand, 'polycab');
      expect(InverterConfig.fromJson({'brand': 'soliscloud'}).brand, 'soliscloud');
    });
  });
}
