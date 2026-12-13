import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A small stand-in for the Zahi Karigar online server, enough to test the
/// app's "Online orders" screen without the internet.
class FakeMarket {
  final calls = <http.Request>[];
  String token = 'tok_abcdefghijklmnopqrstuvwxyz012345';
  bool down = false;
  /// Changes the next /me/updates answer reports (after the first look).
  List<Map<String, dynamic>> pending = [];
  int waiting = 1;
  final areaRequests = <Map<String, dynamic>>[];
  Map<String, dynamic> booking = {
    'id': 'b1', 'booking_no': 'ZK-1001', 'status': 'requested',
    'category': {'id': 'cat-electrician', 'name_en': 'Electrician', 'name_ur': 'الیکٹریشن'},
    'area': {'id': 'area-kpt-city', 'name_en': 'Khairpur Tamewali (city)', 'name_ur': 'خیرپور ٹامیوالی (شہر)'},
    'address': 'Near Jamia Masjid', 'problem': 'Fan not working', 'preferred_time': 'Today evening',
    'customer_offer_minor': 150000, 'karigar_quote_minor': null, 'agreed_minor': null, 'final_minor': null,
    'customer': {'id': 'u-c', 'name': 'Bilal', 'phone': null},
    'karigar': {'id': 'u-k', 'name': 'Akram'},
    'can': ['quote', 'accept', 'reject'], 'messages': <Object>[],
  };

  Map<String, dynamic> get me => {
        'id': 'u-k', 'role': 'karigar', 'name': 'Akram', 'phone': '+923001112233',
        'profile': {'business_name': 'Akram Electric', 'status': 'approved', 'available': true, 'commission_due_minor': 0},
      };

  http.Response _j(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

  late final MockClient client = MockClient((req) async {
    calls.add(req);
    if (down) throw http.ClientException('no internet');
    final path = req.url.path;
    final body = req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map<String, dynamic>;
    if (path == '/api/auth/login') {
      if (body['password'] != 'good-pass-1') return _j({'error': 'wrong_login', 'message': 'x'}, 401);
      return _j({'token': token, 'expires_at': '2027-02-10T00:00:00Z', 'user': me});
    }
    if (req.headers['authorization'] != 'Bearer $token') return _j({'error': 'unauthorized'}, 401);
    if (path == '/api/auth/logout') return _j({'ok': true});
    if (path == '/api/me') return _j({'user': me});
    if (path == '/api/me/updates') {
      final since = req.url.queryParameters['since'];
      final items = since == null ? <Map<String, dynamic>>[] : [...pending];
      if (since != null) pending = [];
      return _j({'now': '2026-12-13T10:0${calls.length % 10}:00.000Z', 'waiting': waiting, 'items': items});
    }
    if (path == '/api/me/area-requests' && req.method == 'GET') return _j({'area_requests': areaRequests});
    if (path == '/api/me/area-requests' && req.method == 'POST') {
      if (areaRequests.length >= 3) return _j({'error': 'too_many_area_requests', 'message': 'x'}, 400);
      areaRequests.insert(0, {...body, 'id': 'ar${areaRequests.length}', 'status': 'open'});
      return _j({'area_request': areaRequests.first}, 201);
    }
    if (path == '/api/bookings') return _j({'bookings': [booking], 'page': 1, 'more': false});
    if (path == '/api/bookings/b1') return _j({'booking': booking});
    if (path == '/api/bookings/b1/action') {
      if (body['action'] == 'accept') {
        booking = {
          ...booking, 'status': 'confirmed', 'agreed_minor': booking['customer_offer_minor'], 'can': ['start', 'complete', 'cancel'],
          'customer': {'id': 'u-c', 'name': 'Bilal', 'phone': '+923004445566'},
        };
      }
      return _j({'booking': booking});
    }
    if (path == '/api/bookings/b1/link') {
      booking = {...booking, 'local_job_ref': body['local_job_ref']};
      return _j({'booking': booking});
    }
    if (path == '/api/bookings/b1/messages') return _j({'ok': true});
    return _j({'error': 'not_found'}, 404);
  });
}
