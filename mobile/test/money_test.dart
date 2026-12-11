import 'package:flutter_test/flutter_test.dart';
import 'package:prime_deals/money.dart';

void main() {
  group('formatCents', () {
    test('formats whole and fractional amounts', () {
      expect(formatCents(0), r'$0.00');
      expect(formatCents(5), r'$0.05');
      expect(formatCents(50), r'$0.50');
      expect(formatCents(100), r'$1.00');
      expect(formatCents(12999), r'$129.99');
    });

    test('groups thousands', () {
      expect(formatCents(99999), r'$999.99');
      expect(formatCents(100000), r'$1,000.00');
      expect(formatCents(123456789), r'$1,234,567.89');
      // Largest order total the backend accepts (32-bit int).
      expect(formatCents(2147483647), r'$21,474,836.47');
    });

    test('negative amounts', () {
      expect(formatCents(-150), r'-$1.50');
      expect(formatCents(-5), r'-$0.05');
    });

    test('no floating-point drift', () {
      // 0.1 + 0.2 != 0.3 in doubles; in cents it is exact.
      expect(formatCents(10 + 20), r'$0.30');
      // 1.15 * 100 == 114.99999999999999 as a double.
      expect(formatCents(115), r'$1.15');
    });
  });
}
