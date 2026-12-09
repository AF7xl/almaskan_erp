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
  final checkIns = <Shift>[];
  final assignments = <String, String>{};
  final lpoOverrides = <String, String>{};
  String? lpo(Job job) {
    final value = lpoOverrides[job.id] ?? job.lpo;
    return value == null || value.isEmpty ? null : value;
  }
  String assignment(String worker, String day) => assignments['$worker|$day'] ?? '';
  void assign(String worker, String day, String job) => assignments['$worker|$day'] = job;
  void mark(Worker worker, String day, String job, bool present) {
    checkIns.removeWhere((s) => s.workerId == worker.id && s.day == day);
    shifts.removeWhere((s) => s.workerId == worker.id && s.day == day);
    shifts.add(Shift(worker.id, job, day, present, worker.dailyRate));
  }
  bool requestCheckIn(Worker worker, String day) {
    final job = assignment(worker.id, day);
    if (job.isEmpty || shifts.any((s) => s.workerId == worker.id && s.day == day) ||
        checkIns.any((s) => s.workerId == worker.id && s.day == day)) {
      return false;
    }
    checkIns.add(Shift(worker.id, job, day, true, worker.dailyRate));
    return true;
  }
  void approveCheckIn(Shift request) {
    if (!checkIns.contains(request)) return;
    final worker = workers.firstWhere((w) => w.id == request.workerId);
    mark(worker, request.day, request.jobId, true);
  }
  int labour([String? job]) => shifts.where((s) => job == null || s.jobId == job)
      .fold(0, (sum,s) => sum + s.cost);
}
