import 'dart:convert';

import '../core/errors.dart';
import 'marketplace_service.dart';
import 'settings_service.dart';

/// The customer side of Zahi Karigar: find a karigar, send a request, agree a
/// rate, chat and rate the work. Everything here is online, through the same
/// server as the karigar's "Online orders". A customer has no local business
/// data, so no local login is needed; the online login is kept on this device.
class CustomerMarketService {
  final SettingsService settings;
  final MarketplaceService market;
  CustomerMarketService(this.settings, this.market);

  static const kToken = 'cust_token', kUser = 'cust_user', kArea = 'cust_area';
  Map<String, dynamic>? _meta;

  Future<Map<String, dynamic>> _call(String method, String path, {Object? body, bool auth = true}) =>
      market.callAs(kToken, method, path, body: body, auth: auth);

  Future<bool> isLoggedIn() async => ((await settings.get(kToken)) ?? '').isNotEmpty;

  /// The logged-in customer as saved on this device (id, name, email, phone).
  Future<Map<String, dynamic>> savedUser() async {
    final v = await settings.get(kUser);
    if (v == null || v.isEmpty) return {};
    try {
      return (jsonDecode(v) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> _save(Map<String, dynamic> r) async {
    final user = (r['user'] as Map?)?.cast<String, dynamic>() ?? {};
    await settings.putSystem(kToken, r['token'] as String?);
    await settings.putSystem(kUser, jsonEncode({for (final k in ['id', 'name', 'email', 'phone']) k: user[k]}));
    return user;
  }

  static void _checkEmail(String email) {
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email.trim())) throw ValidationException('Email address does not look right');
  }

  /// Email is optional for customers: name, mobile number and a password are enough.
  Future<Map<String, dynamic>> signUp({required String name, String email = '', required String phone, required String password}) async {
    if (name.trim().length < 2) throw ValidationException('Please write your name');
    if (email.trim().isNotEmpty) _checkEmail(email);
    if (phone.trim().isEmpty) throw ValidationException('Please write your mobile number');
    if (password.length < 8) throw ValidationException('Password must be at least 8 characters');
    final r = await _call('POST', '/auth/register', auth: false, body: {
      'role': 'customer', 'name': name.trim(), if (email.trim().isNotEmpty) 'email': email.trim(), 'phone': phone.trim(), 'password': password,
    });
    return _save(r);
  }

  /// [login] is an email address or a phone number.
  Future<Map<String, dynamic>> logIn({required String login, required String password}) async {
    final id = login.trim();
    if (id.isEmpty || password.isEmpty) throw ValidationException('Email and password are required');
    final byEmail = id.contains('@');
    try {
      final r = await _call('POST', '/auth/login', auth: false,
          body: {'role': 'customer', if (byEmail) 'email': id else 'phone': id, 'password': password});
      return await _save(r);
    } on MarketplaceException catch (e) {
      if (byEmail && e.code == 'wrong_login') {
        throw MarketplaceException('wrong_login', MarketplaceService.errorTexts['wrong_login_email']!);
      }
      rethrow;
    }
  }

  Future<void> logOut() async {
    try {
      if (await isLoggedIn()) await _call('POST', '/auth/logout', body: {});
    } on MarketplaceException {
      // Forget the login here even when offline.
    }
    await settings.putSystem(kToken, null);
  }

  Future<Map<String, dynamic>> me() async {
    final r = await _call('GET', '/me');
    final user = (r['user'] as Map).cast<String, dynamic>();
    await settings.putSystem(kUser, jsonEncode({for (final k in ['id', 'name', 'email', 'phone']) k: user[k]}));
    return user;
  }

  Future<Map<String, dynamic>> updateProfile({String? name, String? email}) async {
    if (email != null && email.trim().isNotEmpty) _checkEmail(email);
    final r = await _call('PATCH', '/me', body: {if (name != null) 'name': name.trim(), if (email != null) 'email': email.trim()});
    final user = (r['user'] as Map).cast<String, dynamic>();
    await settings.putSystem(kUser, jsonEncode({for (final k in ['id', 'name', 'email', 'phone']) k: user[k]}));
    return user;
  }

  Future<void> changePassword(String oldPassword, String newPassword) async {
    if (newPassword.length < 8) throw ValidationException('Password must be at least 8 characters');
    await _call('POST', '/me/password', body: {'old_password': oldPassword, 'new_password': newPassword});
  }

  /// Services and areas. Kept in memory after the first load.
  Future<Map<String, dynamic>> meta({bool refresh = false}) async {
    if (_meta != null && !refresh) return _meta!;
    _meta = await _call('GET', '/meta', auth: false);
    return _meta!;
  }

  Future<String?> savedArea() => settings.get(kArea);
  Future<void> saveArea(String? id) => settings.putSystem(kArea, id);

  Future<List<Map<String, dynamic>>> search({String? category, String? area, String? q}) async {
    final qp = <String, String>{
      if (category != null && category.isNotEmpty) 'category': category,
      if (area != null && area.isNotEmpty) 'area': area,
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
    };
    final r = await _call('GET', '/karigars${qp.isEmpty ? '' : '?${Uri(queryParameters: qp).query}'}', auth: false);
    return [for (final k in (r['karigars'] as List? ?? const [])) (k as Map).cast<String, dynamic>()];
  }

  Future<Map<String, dynamic>> karigar(String id) =>
      _call('GET', '/karigars/${Uri.encodeComponent(id)}', auth: false);

  Future<Map<String, dynamic>> sendRequest({required String karigarId, required String categoryId, required String areaId,
      required String address, required String problem, String? preferredTime, String? offerRupees}) async {
    if (address.trim().isEmpty) throw ValidationException('Please write your address');
    if (problem.trim().isEmpty) throw ValidationException('Please write what work you need');
    final r = await _call('POST', '/bookings', body: {
      'karigar_id': karigarId, 'category_id': categoryId, 'area_id': areaId, 'address': address.trim(), 'problem': problem.trim(),
      if (preferredTime != null && preferredTime.trim().isNotEmpty) 'preferred_time': preferredTime.trim(),
      if (offerRupees != null && offerRupees.trim().isNotEmpty) 'offer': offerRupees.trim().replaceAll(',', ''),
    });
    return (r['booking'] as Map).cast<String, dynamic>();
  }

  /// filter: open, closed or all.
  Future<List<Map<String, dynamic>>> requests({String filter = 'all'}) async {
    final r = await _call('GET', '/bookings?filter=$filter');
    return [for (final b in (r['bookings'] as List? ?? const [])) (b as Map).cast<String, dynamic>()];
  }

  Future<Map<String, dynamic>> request(String id) async {
    final r = await _call('GET', '/bookings/${Uri.encodeComponent(id)}');
    return (r['booking'] as Map).cast<String, dynamic>();
  }

  /// accept_quote, counter (with [rupees]) or cancel (with [note]).
  Future<Map<String, dynamic>> act(String id, String action, {String? rupees, String? note}) async {
    const allowed = ['accept_quote', 'counter', 'cancel'];
    if (!allowed.contains(action)) throw ValidationException('Unknown action');
    final r = await _call('POST', '/bookings/${Uri.encodeComponent(id)}/action', body: {
      'action': action,
      if (rupees != null && rupees.trim().isNotEmpty) 'amount': rupees.trim().replaceAll(',', ''),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return (r['booking'] as Map).cast<String, dynamic>();
  }

  Future<void> sendMessage(String id, String text) async {
    if (text.trim().isEmpty) throw ValidationException('Required');
    await _call('POST', '/bookings/${Uri.encodeComponent(id)}/messages', body: {'text': text.trim()});
  }

  Future<void> review(String id, int stars, String? comment) async {
    if (stars < 1 || stars > 5) throw ValidationException('Choose 1 to 5 stars');
    await _call('POST', '/bookings/${Uri.encodeComponent(id)}/review',
        body: {'stars': stars, if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim()});
  }

  Future<void> complain(String id, String text) async {
    if (text.trim().length < 5) throw ValidationException('Please write what went wrong');
    await _call('POST', '/bookings/${Uri.encodeComponent(id)}/complaint', body: {'text': text.trim()});
  }
}
