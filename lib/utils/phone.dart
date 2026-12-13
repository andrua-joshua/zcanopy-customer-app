/// Normalizes Ugandan mobile numbers to the +256 form the payment rail
/// (iotec / Mobile Money) expects. Returns null when the digits do not look
/// like a valid MSISDN. Accepts 07XXXXXXXX, 01XXXXXXXX, 2567XXXXXXXX,
/// +2567XXXXXXXX and 00256… variants.
String? normalizeUgandaPhone(String? raw) {
  var digits = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00256')) digits = digits.substring(5);
  if (digits.startsWith('256')) digits = digits.substring(3);
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length != 9) return null;
  if (!digits.startsWith('7') && !digits.startsWith('1')) return null;
  return '+256$digits';
}
