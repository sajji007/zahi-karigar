# Licensing: how it works and how to issue a licence

## For Zahi Tech

### The idea
- Zahi Tech holds one **private signing key** in the License Generator, on its own PC only.
- Every Zahi Karigar build contains only the matching **public key** (`ZK_LICENSE_PUBKEYS`). A public key can check a
  licence but cannot make one, so copying the app gives nobody the power to create licences.
- A licence is a small text file (`.zkl`, format `ZKL1`) holding who it is for, the device code, the type, dates and
  features, signed with Ed25519. Changing even one character makes the app refuse it.
- Everything works offline. No server, no internet check.

### Licence types
| Type | Expiry |
|---|---|
| Trial | Built into the app: 30 days from first setup, no file needed. A trial file (default 14 days) can also be issued. |
| Fixed number of days | You choose 1 to 3650 days |
| Monthly | One month from the issue date |
| Annual | One year from the issue date |
| Lifetime | Never |

Features: **Everything**, or a selection of Inventory, Staff and payroll, More than one user, Reports, Google Drive backup,
Quotations. Maximum users: 0 means no limit.

### Issuing a licence (License Generator)
1. The customer opens **Settings → Licence** in Zahi Karigar and sends you the **device code** (looks like `K7QM-2HXA-9PZT-4RBC`, has a copy button).
2. In the License Generator: unlock with the passphrase, open **Issue licence**, fill in the name, phone, device code,
   type and features, and press **Sign and save licence**. The generator checks the new file against its own key before saving.
3. The file is saved in `issued\` and recorded in `issued_licenses.jsonl` (the register). **Save a copy** puts it anywhere else.
4. Send the `.zkl` file to the customer (WhatsApp, email, USB).
5. The customer opens **Settings → Licence → Activate or renew**, chooses the file (or pastes its text). The app shows the result straight away.

Renewal or moving to a new phone/PC: issue a new licence with the new device code and put the old licence id in
**Replaces licence**. "Any device" licences work everywhere they are copied; use them only for your own testing.

**Check a file** tells you whether any `.zkl` file was signed by your key and is unchanged.

### Looking after the key
- Create the key once. The generator refuses to replace an existing key file.
- Use a long passphrase (at least 10 characters) and write it down somewhere safe. There is no way to recover it.
- **Signing key → Save a backup copy** to a USB drive kept somewhere safe. The backup is still locked by the passphrase.
- Never put the key file in the app, in a repository, in a shared or cloud folder, or on a customer's PC.
- The generator locks itself after 15 minutes without use.
- If the key is ever stolen: create a new key, build new app versions that trust both keys for a while
  (`KID_NEW:KEY_NEW;KID_OLD:KEY_OLD`), reissue licences with the new key, then drop the old key in a later build.

## For the customer (what the app does)
- **Trial**: full use for 30 days.
- **Active licence**: full use. A warning appears 7 days before expiry.
- **Grace**: 3 days after expiry the app still works fully, with a warning.
- **Expired / no licence**: the app becomes **read-only**. Nothing is deleted. You can open, search, print and export
  everything, make backups and restore, but you cannot add or change records until a new licence is activated.
- **Wrong device**: a licence for another device code is refused.
- **Clock moved back**: if the phone or PC date is more than 48 hours behind the latest date the app has seen, the app
  goes read-only until the date is corrected. This stops simple date tricks; it cannot stop every possible trick on a
  device that is never online (see KNOWN_LIMITATIONS.md).
