String money(dynamic paise) {
  final p = (paise as num? ?? 0).toInt();
  return '₹${p ~/ 100}.${(p.abs() % 100).toString().padLeft(2, '0')}';
}

String indianTime(String value) {
  final t = DateTime.parse(value)
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)} IST';
}
