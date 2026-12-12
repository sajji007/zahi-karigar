// Zahi Tech License Generator — command-line version.
//
//   dart run zahi_license:zkl init  --key zahi_signing.key
//   dart run zahi_license:zkl issue --key zahi_signing.key --licensee "Ali Electric" \
//       --device K7QM-2HXA-9PZT-4RBC --type annual --out ali.zkl
//   dart run zahi_license:zkl verify --pub <base64> --file ali.zkl
//
// The passphrase is read from the ZKL_PASSPHRASE environment variable or
// asked on the terminal. Keep the .key file and passphrase offline.
import 'dart:convert';
import 'dart:io';

import 'package:zahi_license/zahi_license.dart';

String _arg(List<String> a, String name, [String? def]) {
  final i = a.indexOf('--$name');
  if (i >= 0 && i + 1 < a.length) return a[i + 1];
  if (def != null) return def;
  stderr.writeln('Missing --$name');
  exit(64);
}

String _pass() {
  final env = Platform.environment['ZKL_PASSPHRASE'];
  if (env != null && env.isNotEmpty) return env;
  stdout.write('Passphrase: ');
  stdin.echoMode = false;
  final p = stdin.readLineSync() ?? '';
  stdin.echoMode = true;
  stdout.writeln();
  return p;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stdout.writeln('Commands: init, issue, verify, pubkey');
    exit(64);
  }
  switch (args.first) {
    case 'init':
      final path = _arg(args, 'key');
      if (File(path).existsSync()) {
        stderr.writeln('$path already exists. Refusing to overwrite a signing key.');
        exit(1);
      }
      final kp = await SigningKeys.generate();
      await File(path).writeAsString(await SigningKeys.exportEncrypted(kp, _pass()));
      final pub = await SigningKeys.publicKeyBase64(kp);
      stdout.writeln('Key created: $path');
      stdout.writeln('Key id: ${await SigningKeys.keyId(pub)}');
      stdout.writeln('Public key (put in the app build): ${await SigningKeys.keyId(pub)}:$pub');
    case 'pubkey':
      final (_, kid, pub) = await SigningKeys.importEncrypted(File(_arg(args, 'key')).readAsStringSync(), _pass());
      stdout.writeln('$kid:$pub');
    case 'issue':
      final (kp, kid, _) = await SigningKeys.importEncrypted(File(_arg(args, 'key')).readAsStringSync(), _pass());
      final type = _arg(args, 'type', 'annual');
      final device = _arg(args, 'device');
      if (!isValidDeviceCode(device)) {
        stderr.writeln('Device code must look like ABCD-EFGH-JKLM-NPQR');
        exit(64);
      }
      final from = DateTime.now().toUtc();
      final days = int.tryParse(_arg(args, 'days', '30'));
      final data = LicenseData(
        licenseId: newLicenseId(),
        licensee: _arg(args, 'licensee'),
        phone: _arg(args, 'phone', ''),
        type: type,
        features: _arg(args, 'features', '*').split(','),
        deviceCode: device,
        issuedAt: from,
        validFrom: from,
        expiresAt: expiryFor(type, from, days: days),
        maxUsers: int.parse(_arg(args, 'max-users', '0')),
        supersedes: _arg(args, 'supersedes', '').isEmpty ? null : _arg(args, 'supersedes'),
      );
      final out = _arg(args, 'out');
      await File(out).writeAsString(await signLicense(data, kp, kid));
      final reg = File(_arg(args, 'registry', 'issued_licenses.jsonl'));
      await reg.writeAsString('${registryLine(data, keyId: kid)}\n', mode: FileMode.append);
      stdout.writeln('Licence ${data.licenseId} written to $out (expires ${data.expiresAt ?? 'never'})');
    case 'verify':
      final pubArg = _arg(args, 'pub');
      final kid = pubArg.contains(':') ? pubArg.split(':').first : await SigningKeys.keyId(pubArg);
      final pub = pubArg.contains(':') ? pubArg.split(':').last : pubArg;
      final d = await verifyLicense(File(_arg(args, 'file')).readAsStringSync(), {kid: pub});
      stdout.writeln(const JsonEncoder.withIndent('  ').convert(d.toJson()));
    default:
      stderr.writeln('Unknown command');
      exit(64);
  }
}
