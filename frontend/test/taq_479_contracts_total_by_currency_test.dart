// TAQ-479 (Retest 24 L-mixsum): the Contracts total is grouped by currency, never summed across them.
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/lease_builder/utils/lease_currency_totals.dart';

void main() {
  test('12,000 EGP + 4,000 AED in the AE view are two lines, not "16,000 AED"', () {
    final t = groupMonthlyRentByCurrency([('EGP', 12000), ('AED', 4000)], countryCurrency: 'AED');
    expect(t, {'AED': 4000.0, 'EGP': 12000.0});
    expect(t.keys.first, 'AED');
  });

  test('a single currency still shows one total', () {
    expect(groupMonthlyRentByCurrency([('AED', 4000), ('aed', 1000)], countryCurrency: 'AED'), {'AED': 5000.0});
  });

  test('no active lease shows 0 in the country currency', () {
    expect(groupMonthlyRentByCurrency(const [], countryCurrency: 'EGP'), {'EGP': 0.0});
  });

  test('only foreign-currency leases drop the empty country line', () {
    expect(groupMonthlyRentByCurrency([('EGP', 12000)], countryCurrency: 'AED'), {'EGP': 12000.0});
  });

  test('a blank currency counts in the country currency', () {
    expect(groupMonthlyRentByCurrency([('', 3000), ('AED', 1000)], countryCurrency: 'AED'), {'AED': 4000.0});
  });

  test('the text lists one amount per currency', () {
    final s = formatRentByCurrency({'AED': 4000, 'EGP': 12000}, lang: 'en', label: (c) => c);
    expect(s.contains('AED'), isTrue);
    expect(s.contains('EGP'), isTrue);
    expect(s.contains(' · '), isTrue);
    expect(s.contains('16'), isFalse);
  });
}
