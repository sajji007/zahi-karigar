/// Zahi Tech offline licensing.
///
/// A licence file is JSON: {"format":"ZKL1","kid":..,"payload":base64(json),"sig":base64(ed25519)}.
/// The private signing key only ever lives in the License Generator on Zahi
/// Tech's own computer. Customer apps contain only public keys.
library;

export 'src/license.dart';
export 'src/device_code.dart';
export 'src/keys.dart';
export 'src/issue.dart';
