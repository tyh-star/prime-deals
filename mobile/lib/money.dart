/// Money is always an `int` number of cents. It is never converted to a
/// `double`, so there is no floating-point rounding anywhere in the app.
///
/// Formats like the web frontend (`en-CA`, CAD): `12999` → `$129.99`,
/// `123456789` → `$1,234,567.89`, `-150` → `-$1.50`.
String formatCents(int cents) {
  final negative = cents < 0;
  final abs = negative ? -cents : cents;
  final dollars = abs ~/ 100;
  final remainder = abs % 100;

  final digits = dollars.toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }

  final minor = remainder.toString().padLeft(2, '0');
  return '${negative ? '-' : ''}\$$grouped.$minor';
}
