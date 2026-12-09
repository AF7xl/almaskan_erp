import 'demo_data.dart';

DateTime uaeToday() => DateTime.now().toUtc().add(const Duration(hours: 4));

String dayKey(DateTime date) => '${date.year}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}';

int? parseFils(String value) {
  final m = RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').firstMatch(value.trim());
  if (m == null) return null;
  final parts = value.trim().split('.');
  return int.parse(parts[0]) * 100 + (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

class Worker {
  final String id, name, trade;
  final int dailyRate;
  const Worker(this.id, this.name, this.trade, this.dailyRate);
}
class Shift {
  final String workerId, jobId, day;
  final bool present;
  final int rate;
  const Shift(this.workerId, this.jobId, this.day, this.present, this.rate);
  int get cost => present ? rate : 0;
}
class Operations {
  final workers = const [
    Worker('EMP-001', 'Sample worker 1', 'Gypsum installer', 9000),
    Worker('EMP-002', 'Sample worker 2', 'Ceiling technician', 10000),
    Worker('EMP-003', 'Sample worker 3', 'Helper', 6500),
  ];
  final shifts = <Shift>[];
  final assignments = <String, String>{};
  final lpoOverrides = <String, String>{};
  String? lpo(Job job) => lpoOverrides[job.id] ?? job.lpo;
  String assignment(String worker, String day) => assignments['$worker|$day'] ?? '';
  void assign(String worker, String day, String job) => assignments['$worker|$day'] = job;
  void mark(Worker worker, String day, String job, bool present) {
    shifts.removeWhere((s) => s.workerId == worker.id && s.day == day);
    shifts.add(Shift(worker.id, job, day, present, worker.dailyRate));
  }
  int labour([String? job]) => shifts.where((s) => job == null || s.jobId == job)
      .fold(0, (sum,s) => sum + s.cost);
}
