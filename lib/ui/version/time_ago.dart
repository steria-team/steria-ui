/// The time since [moment] in words, such as «2 часа назад».
String timeAgo(DateTime moment, {DateTime? now}) {
  final passed = (now ?? DateTime.now()).difference(moment);
  final days = passed.inDays;
  // Also when the clock of the phone is behind.
  if (passed.inMinutes < 1) return 'только что';
  if (passed.inHours < 1) {
    return _ago(passed.inMinutes, 'минуту', 'минуты', 'минут');
  }
  if (days < 1) return _ago(passed.inHours, 'час', 'часа', 'часов');
  if (days < 30) return _ago(days, 'день', 'дня', 'дней');
  if (days < 365) return _ago(days ~/ 30, 'месяц', 'месяца', 'месяцев');
  return _ago(days ~/ 365, 'год', 'года', 'лет');
}

String _ago(int count, String one, String few, String many) {
  final tens = count % 100;
  final word = switch (count % 10) {
    _ when tens >= 11 && tens <= 14 => many,
    1 => one,
    2 || 3 || 4 => few,
    _ => many,
  };
  return '$count $word назад';
}
