import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/errors.dart';
import '../core/permissions.dart';
import 'base.dart';
import 'customer_service.dart';
import 'job_service.dart';
import 'settings_service.dart';

/// Error from the Zahi Karigar online server, or from the network.
/// What changed online since the last check.
class MarketUpdates {
  final int waiting;
  final List<Map<String, dynamic>> items;
  const MarketUpdates(this.waiting, this.items);
}

class MarketplaceException extends BusinessException {
  final String code;
  MarketplaceException(this.code, String message) : super(message);
}

/// Optional link to the Zahi Karigar online marketplace (customers find a
/// karigar, agree a rate and book). Nothing here runs until the owner
/// connects an online karigar account; the rest of the app works fully
/// offline without it.
class MarketplaceService extends Service {
  final SettingsService settings;
  final CustomerService customers;
  final JobService jobs;
  /// Replaced in tests with a fake client.
  http.Client Function() clientFactory;

  MarketplaceService(super.ctx, this.settings, this.customers, this.jobs, {http.Client Function()? clientFactory})
      : clientFactory = clientFactory ?? http.Client.new;

  static const defaultUrl = 'https://karigar.zahi.pk';
  static const _kUrl = 'market_url', _kToken = 'market_token', _kName = 'market_name', _kPhone = 'market_phone';
  static const _kUser = 'market_user_id', _kEmail = 'market_email', _kSince = 'market_since', _kAlerts = 'market_alerts';
  static const _timeout = Duration(seconds: 20);

  /// Friendly English text (translated in the app) for the server's error codes.
  static const errorTexts = {
    'wrong_login': 'Phone number or password is wrong',
    'wrong_login_email': 'Email or password is wrong',
    'email_taken': 'An account with this email already exists. Please log in.',
    'phone_taken': 'An account with this phone number already exists. Please log in.',
    'bad_email': 'Email address does not look right',
    'weak_password': 'Password must be at least 8 characters',
    'wrong_password': 'Current password is wrong',
    'already_requested': 'You already have an open request with this karigar',
    'karigar_unavailable': 'This karigar is not taking requests right now',
    'already_reviewed': 'You already rated this work',
    'too_large': 'Backup is larger than 5 MB',
    'storage_full': 'Online backup space is full right now. Your data is safe on this device. Please tell Zahi Tech.',
    'busy': 'Another backup upload is still running. Try again later.',
    'locked': 'Too many wrong tries. Please wait 15 minutes and try again.',
    'blocked': 'This online account is blocked. Please contact Zahi Karigar support.',
    'unauthorized': 'Your online login has ended. Please connect again.',
    'wrong_status': 'That step is not possible now. Please refresh.',
    'changed': 'This request changed just now. Please refresh.',
    'network': 'Could not reach the online server. Check your internet and try again.',
    'missing_note': 'Please give a reason',
    'bad_amount': 'Rate must be more than zero',
    'no_offer': 'The customer did not offer a rate. Send your rate instead.',
    'too_many_area_requests': 'You already asked for 3 areas. Please wait until the team adds them.',
    'already_requested_area': 'You already asked for this area',
  };

  Future<String> serverUrl() async => (await settings.get(_kUrl)) ?? defaultUrl;
  Future<bool> isConnected() async => ((await settings.get(_kToken)) ?? '').isNotEmpty;
  Future<String?> accountName() => settings.get(_kName);
  Future<String?> accountPhone() => settings.get(_kPhone);
  Future<String?> accountEmail() => settings.get(_kEmail);

  static String cleanUrl(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    final uri = Uri.tryParse(u);
    final local = uri != null && (uri.host == 'localhost' || uri.host == '127.0.0.1' || uri.host == '10.0.2.2');
    if (uri == null || uri.host.isEmpty || !(uri.scheme == 'https' || (uri.scheme == 'http' && local))) {
      throw ValidationException('Server address must start with https://');
    }
    return u;
  }

  /// Calls the server with the login stored under [tokenKey]. The customer
  /// side and cloud backup use this too.
  Future<Map<String, dynamic>> callAs(String tokenKey, String method, String path, {Object? body, bool auth = true, String? base}) =>
      _call(method, path, body: body, auth: auth, base: base, tokenKey: tokenKey);

  Future<Map<String, dynamic>> _call(String method, String path,
      {Object? body, bool auth = true, String? base, String tokenKey = _kToken}) async {
    final url = Uri.parse('${base ?? await serverUrl()}/api$path');
    final headers = <String, String>{'accept': 'application/json'};
    if (body != null) headers['content-type'] = 'application/json';
    if (auth) {
      final t = await settings.get(tokenKey);
      if (t == null || t.isEmpty) throw MarketplaceException('unauthorized', errorTexts['unauthorized']!);
      headers['authorization'] = 'Bearer $t';
    }
    final client = clientFactory();
    http.Response res;
    try {
      final req = http.Request(method, url)..headers.addAll(headers);
      if (body != null) req.body = jsonEncode(body);
      res = await http.Response.fromStream(await client.send(req).timeout(_timeout)).timeout(_timeout);
    } on TimeoutException {
      throw MarketplaceException('network', errorTexts['network']!);
    } on SocketException {
      throw MarketplaceException('network', errorTexts['network']!);
    } on http.ClientException {
      throw MarketplaceException('network', errorTexts['network']!);
    } finally {
      client.close();
    }
    Map<String, dynamic> data;
    try {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      data = d is Map<String, dynamic> ? d : {};
    } catch (_) {
      data = {};
    }
    if (res.statusCode >= 400) {
      final code = (data['error'] as String?) ?? 'server_error';
      if (res.statusCode == 401 && auth) {
        // The session ended on the server; forget it here too.
        await settings.putSystem(tokenKey, null);
        throw MarketplaceException('unauthorized', errorTexts['unauthorized']!);
      }
      throw MarketplaceException(code, errorTexts[code] ?? (data['message'] as String?) ?? 'Something went wrong');
    }
    return data;
  }

  /// Logs in with an online karigar account. Only the owner (settings
  /// permission) can connect the shop.
  /// [login] is the account's email address or phone number.
  Future<Map<String, dynamic>> connect({required String url, String? phone, String? email, required String password}) async {
    requireWritable(Perm.settings);
    final base = cleanUrl(url);
    final id = (email ?? phone ?? '').trim();
    if (id.isEmpty || password.isEmpty) throw ValidationException('Email and password are required');
    final byEmail = id.contains('@');
    Map<String, dynamic> r;
    try {
      r = await _call('POST', '/auth/login',
          body: {'role': 'karigar', if (byEmail) 'email': id else 'phone': id, 'password': password}, auth: false, base: base);
    } on MarketplaceException catch (e) {
      if (byEmail && e.code == 'wrong_login') throw MarketplaceException('wrong_login', errorTexts['wrong_login_email']!);
      rethrow;
    }
    return _saveLogin(base, r);
  }

  /// Makes a new online karigar account from inside the app and connects it.
  Future<Map<String, dynamic>> registerKarigar({required String url, required String name, required String email,
      required String phone, required String password, String? businessName, required List<String> categoryIds,
      required List<String> areaIds, int experienceYears = 0, String? visitFee, String? bio}) async {
    requireWritable(Perm.settings);
    final base = cleanUrl(url);
    if (categoryIds.isEmpty) throw ValidationException('Choose at least one service');
    if (areaIds.isEmpty) throw ValidationException('Choose at least one area');
    final r = await _call('POST', '/auth/register', auth: false, base: base, body: {
      'role': 'karigar', 'name': name.trim(), 'email': email.trim(), 'phone': phone.trim(), 'password': password,
      if (businessName != null && businessName.trim().isNotEmpty) 'business_name': businessName.trim(),
      'category_ids': categoryIds, 'area_ids': areaIds, 'experience_years': experienceYears,
      if (visitFee != null && visitFee.trim().isNotEmpty) 'visit_fee': visitFee.trim().replaceAll(',', ''),
      if (bio != null && bio.trim().isNotEmpty) 'bio': bio.trim(),
    });
    return _saveLogin(base, r);
  }

  /// Public lists of services and areas (no login needed).
  Future<Map<String, dynamic>> meta({String? url}) => _call('GET', '/meta', auth: false, base: url == null ? null : cleanUrl(url));

  Future<Map<String, dynamic>> _saveLogin(String base, Map<String, dynamic> r) async {
    final user = (r['user'] as Map?)?.cast<String, dynamic>() ?? {};
    await settings.putSystem(_kUrl, base);
    await settings.putSystem(_kToken, r['token'] as String?);
    await settings.putSystem(_kName, user['name']?.toString());
    await settings.putSystem(_kPhone, user['phone']?.toString());
    await settings.putSystem(_kEmail, user['email']?.toString());
    await settings.putSystem(_kUser, user['id']?.toString());
    await settings.putSystem(_kSince, null);
    await audit(db, 'market.connect', 'settings', null, {'url': base});
    return user;
  }

  Future<void> disconnect() async {
    requireWritable(Perm.settings);
    try {
      if (await isConnected()) await _call('POST', '/auth/logout', body: {});
    } on MarketplaceException {
      // Forget the login here even if the server can't be reached.
    }
    await settings.putSystem(_kToken, null);
    await audit(db, 'market.disconnect', 'settings', null);
  }

  Future<Map<String, dynamic>> me() async {
    require(Perm.jobsView);
    final r = await _call('GET', '/me');
    final user = (r['user'] as Map).cast<String, dynamic>();
    if (user['id'] != null) await settings.putSystem(_kUser, user['id'].toString());
    return user;
  }

  // ---- Alerts ----

  /// Alerts for new requests are on unless the user turned them off.
  Future<bool> alertsEnabled() async => (await settings.get(_kAlerts)) != '0';
  Future<void> setAlertsEnabled(bool on) => settings.putSystem(_kAlerts, on ? '1' : '0');

  /// Asks the server what customers did since the last check: new requests,
  /// accepted rates, cancellations and messages. The first check after
  /// connecting only sets the starting point and reports nothing.
  Future<MarketUpdates> checkUpdates() async {
    require(Perm.jobsView);
    if (!await isConnected()) return const MarketUpdates(0, []);
    final since = await settings.get(_kSince);
    final r = await _call('GET', '/me/updates${since == null ? '' : '?since=${Uri.encodeQueryComponent(since)}'}');
    if (r['now'] is String) await settings.putSystem(_kSince, r['now'] as String);
    return MarketUpdates((r['waiting'] as num?)?.toInt() ?? 0,
        [for (final i in (r['items'] as List? ?? const [])) (i as Map).cast<String, dynamic>()]);
  }

  // ---- Share link and areas ----

  /// The public link to this karigar's profile, for WhatsApp or a QR code.
  Future<String> shareLink() async {
    var id = await settings.get(_kUser);
    if (id == null || id.isEmpty) id = (await me())['id']?.toString();
    if (id == null || id.isEmpty) throw BusinessException('Could not find your online account');
    return '${await serverUrl()}/k/${Uri.encodeComponent(id)}';
  }

  Future<List<Map<String, dynamic>>> areaRequests() async {
    require(Perm.jobsView);
    final r = await _call('GET', '/me/area-requests');
    return [for (final x in (r['area_requests'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
  }

  /// Asks the Zahi Karigar team to add an area (mohalla or village).
  Future<void> requestArea({required String city, required String name, String? note}) async {
    requireWritable(Perm.jobsEdit);
    if (city.trim().length < 2 || name.trim().length < 2) throw ValidationException('Required');
    await _call('POST', '/me/area-requests', body: {
      'city': city.trim(), 'name': name.trim(),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
  }

  Future<void> setAvailable(bool available) async {
    require(Perm.jobsEdit);
    await _call('PATCH', '/me', body: {'available': available});
  }

  /// filter: new, open, closed or all.
  Future<List<Map<String, dynamic>>> bookings({String filter = 'open'}) async {
    require(Perm.jobsView);
    final r = await _call('GET', '/bookings?filter=$filter');
    return [for (final b in (r['bookings'] as List? ?? const [])) (b as Map).cast<String, dynamic>()];
  }

  Future<Map<String, dynamic>> booking(String id) async {
    require(Perm.jobsView);
    final r = await _call('GET', '/bookings/${Uri.encodeComponent(id)}');
    return (r['booking'] as Map).cast<String, dynamic>();
  }

  /// quote (with [rupees]), accept, reject, start, complete (optional final
  /// [rupees]) or cancel (with [note]).
  Future<Map<String, dynamic>> act(String id, String action, {String? rupees, String? note}) async {
    require(Perm.jobsEdit);
    const allowed = ['quote', 'accept', 'reject', 'start', 'complete', 'cancel'];
    if (!allowed.contains(action)) throw ValidationException('Unknown action');
    final body = <String, Object?>{'action': action};
    if (rupees != null && rupees.trim().isNotEmpty) body['amount'] = rupees.trim().replaceAll(',', '');
    if (note != null && note.trim().isNotEmpty) body['note'] = note.trim();
    final r = await _call('POST', '/bookings/${Uri.encodeComponent(id)}/action', body: body);
    return (r['booking'] as Map).cast<String, dynamic>();
  }

  Future<void> sendMessage(String id, String text) async {
    require(Perm.jobsView);
    if (text.trim().isEmpty) throw ValidationException('Required');
    await _call('POST', '/bookings/${Uri.encodeComponent(id)}/messages', body: {'text': text.trim()});
  }

  /// The local job made from an online booking, if any.
  Future<String?> linkedJob(String bookingId) => settings.get('market_job_$bookingId');

  /// Copies a confirmed online booking into this app as a customer (reused
  /// when the phone number matches) and a visit job, then tells the server
  /// the local job number. Returns the job id.
  Future<String> addToMyJobs(Map<String, dynamic> b) async {
    requireWritable(Perm.jobsCreate);
    final id = b['id'] as String;
    final existing = await linkedJob(id);
    if (existing != null) {
      final j = await db.query('jobs', where: 'id = ?', whereArgs: [existing]);
      if (j.isNotEmpty) return existing;
    }
    if (!['confirmed', 'in_progress', 'completed'].contains(b['status'])) {
      throw BusinessException('Only confirmed bookings can be added to your jobs');
    }
    final c = (b['customer'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = (c['name'] as String?)?.trim().isNotEmpty == true ? c['name'] as String : 'Online customer';
    final phone = c['phone'] as String?;
    final norm = normalizePhone(phone);
    String? customerId;
    if (norm.isNotEmpty) {
      final m = await db.query('customers', where: 'phone_norm = ? AND archived = 0', whereArgs: [norm], limit: 1);
      if (m.isNotEmpty) customerId = m.first['id'] as String;
    }
    final address = b['address'] as String?;
    final area = (b['area'] as Map?)?['name_en'] as String?;
    customerId ??= await customers.create(
        name: name, phone: phone, address: address, city: area, allowDuplicate: true,
        notes: 'From Zahi Karigar online booking ${b['booking_no']}');
    String? categoryId;
    final catName = (b['category'] as Map?)?['name_en'] as String?;
    if (catName != null) {
      final cat = await db.query('service_categories', where: 'LOWER(name_en) = LOWER(?)', whereArgs: [catName], limit: 1);
      if (cat.isNotEmpty) categoryId = cat.first['id'] as String;
    }
    final agreed = (b['agreed_minor'] as num?)?.toInt() ?? 0;
    final jobId = await jobs.create(JobInput(
      customerId: customerId,
      jobType: JobType.visit,
      categoryId: categoryId,
      reportedFault: b['problem'] as String?,
      locationText: address,
      estimatedMinor: agreed < 0 ? 0 : agreed,
      customerInstructions: [
        'Online booking ${b['booking_no']}',
        if ((b['preferred_time'] as String?)?.isNotEmpty == true) 'Time: ${b['preferred_time']}',
      ].join(' · '),
    ));
    await settings.putSystem('market_job_$id', jobId);
    final job = await db.query('jobs', columns: ['job_no'], where: 'id = ?', whereArgs: [jobId]);
    try {
      await _call('POST', '/bookings/${Uri.encodeComponent(id)}/link', body: {'local_job_ref': job.first['job_no']});
    } on MarketplaceException {
      // The local job is saved; telling the server is only a convenience.
    }
    return jobId;
  }
}
