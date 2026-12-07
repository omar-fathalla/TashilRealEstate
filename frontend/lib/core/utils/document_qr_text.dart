/// TAQ-379: what a receipt or tax-invoice QR code holds. There is no online verification page
/// yet, so the QR carries a plain-text summary of the printed document and no link that could
/// open a page which does not exist.
String documentQrText({
  required String title,
  required String number,
  required String reference,
  required num total,
  required String countryCode,
  required DateTime date,
}) {
  final currency = countryCode == 'AE' ? 'AED' : 'EGP';
  String two(int v) => v.toString().padLeft(2, '0');
  final day = '${date.year}-${two(date.month)}-${two(date.day)}';
  final amount = total == total.roundToDouble() ? total.round().toString() : total.toStringAsFixed(2);
  return 'Tashil Aqar $title\n'
      'No: $number\n'
      'Ref: $reference\n'
      'Total: $amount $currency\n'
      'Country: $countryCode\n'
      'Date: $day';
}
