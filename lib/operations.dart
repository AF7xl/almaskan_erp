import 'demo_data.dart';

DateTime uaeToday() => DateTime.now().toUtc().add(const Duration(hours: 4));

String dayKey(DateTime date) => '${date.year}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}';

int? parseFils(String value) {
  final m = RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').firstMatch(value.trim());
  if (m == null) return null;
  final parts = value.trim().split('.');
  return int.parse(parts[0]) * 100 + (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

class Operations {
  final lpoOverrides = <String,String>{};
  String? lpo(Job job) {
    final value = lpoOverrides[job.id] ?? job.lpo;
    return value == null || value.isEmpty ? null : value;
  }
}
