import '../core/ids.dart';
import '../core/permissions.dart';
import 'base.dart';

/// Editable English/Urdu message templates and WhatsApp links. Messages are
/// only ever opened in WhatsApp (or the share sheet) for the user to review
/// and send by hand — there is no automatic or bulk sending.
class MessageService extends Service {
  MessageService(super.ctx);

  static const keys = [
    'booking_confirmation', 'technician_assigned', 'quotation', 'job_completed', 'invoice',
    'payment_received', 'payment_reminder', 'warranty_expiry', 'next_service', 'feedback_request',
  ];

  Future<String> template(String key, String lang) async {
    final r = await db.query('message_templates', where: 'key = ? AND lang = ?', whereArgs: [key, lang]);
    if (r.isNotEmpty) return r.first['body'] as String;
    final en = await db.query('message_templates', where: 'key = ? AND lang = ?', whereArgs: [key, 'en']);
    return en.isEmpty ? '' : en.first['body'] as String;
  }

  Future<void> saveTemplate(String key, String lang, String body) async {
    requireWritable(Perm.settings);
    await db.rawInsert('INSERT OR REPLACE INTO message_templates(key, lang, body, updated_at) VALUES(?,?,?,?)', [key, lang, body, now]);
    await audit(db, 'template.update', 'template', '$key/$lang');
  }

  static String render(String body, Map<String, String?> vars) =>
      body.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => vars[m.group(1)!] ?? m.group(0)!);

  Future<String> build(String key, String lang, Map<String, String?> vars) async {
    final business = await db.query('settings', where: "key IN ('business_name','mobile')");
    final b = {for (final r in business) r['key'] as String: r['value'] as String?};
    return render(await template(key, lang), {
      'business': b['business_name'], 'business_phone': b['mobile'],
      for (final e in vars.entries) if (e.value != null && e.value!.isNotEmpty) e.key: e.value,
    });
  }

  /// wa.me link (official click-to-chat). Opens WhatsApp with the text
  /// filled in; the user presses Send themselves.
  static Uri? whatsappUri(String? phone, String text) {
    final n = whatsappNumber(phone);
    if (n == null) return null;
    return Uri.parse('https://wa.me/$n?text=${Uri.encodeComponent(text)}');
  }

  Future<void> log({String? templateKey, String? customerId, String? phone, required String body, required String channel}) async {
    await db.insert('message_log', {
      'id': newId(), 'template_key': templateKey, 'customer_id': customerId, 'phone': phone, 'body': body,
      'channel': channel, 'created_by': userId, 'created_at': now,
    });
  }

  /// Messages the user opened in WhatsApp (newest first).
  Future<List<Map<String, Object?>>> history({int limit = 200}) => db.rawQuery(
      'SELECT m.*, c.name AS customer_name FROM message_log m LEFT JOIN customers c ON c.id = m.customer_id '
      'ORDER BY m.created_at DESC LIMIT $limit');

  /// Placeholders each template understands.
  static const placeholders = {
    'booking_confirmation': ['business', 'business_phone', 'customer', 'date', 'job_no'],
    'technician_assigned': ['customer', 'job_no', 'technician', 'technician_phone', 'business'],
    'quotation': ['amount', 'business', 'customer', 'quote_no', 'valid_until'],
    'job_completed': ['amount', 'balance', 'business', 'customer', 'job_no'],
    'invoice': ['amount', 'balance', 'business', 'customer', 'date', 'invoice_no', 'paid'],
    'payment_received': ['amount', 'balance', 'business', 'customer', 'receipt_no'],
    'payment_reminder': ['balance', 'business', 'customer'],
    'warranty_expiry': ['business', 'business_phone', 'customer', 'date', 'item'],
    'next_service': ['business', 'customer', 'date', 'item'],
    'feedback_request': ['business', 'customer', 'job_no'],
  };
}
