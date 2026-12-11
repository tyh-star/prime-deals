import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current time. Overridden in tests so countdowns are deterministic.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

String _two(int n) => n.toString().padLeft(2, '0');

/// `2026-12-11 14:05`, in the device's time zone.
String formatDateTime(DateTime time) {
  final t = time.toLocal();
  return '${t.year}-${_two(t.month)}-${_two(t.day)} '
      '${_two(t.hour)}:${_two(t.minute)}';
}

/// `14:59`, or `1:02:03` past an hour. Negative durations show `00:00`.
String formatRemaining(Duration remaining) {
  if (remaining.isNegative) return '00:00';
  final h = remaining.inHours;
  final m = remaining.inMinutes % 60;
  final s = remaining.inSeconds % 60;
  return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '${_two(m)}:${_two(s)}';
}
