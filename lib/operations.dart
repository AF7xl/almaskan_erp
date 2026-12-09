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
class Driver {
  final String id, name;
  const Driver(this.id, this.name);
}
class Shift {
  final String workerId, jobId, day, driverId;
  final bool present;
  final int rate;
  const Shift(this.workerId, this.jobId, this.day, this.present, this.rate, this.driverId);
  int get cost => present ? rate : 0;
}
class Operations {
  final workers = const [
    Worker('EMP-001', 'Sample worker 1', 'Gypsum installer', 9000),
    Worker('EMP-002', 'Sample worker 2', 'Ceiling technician', 10000),
    Worker('EMP-003', 'Sample worker 3', 'Helper', 6500),
  ];
  final shifts = <Shift>[];
  final drivers = const [Driver('DRV-001', 'Sample driver 1'), Driver('DRV-002', 'Sample driver 2')];
  final driverAssignments = <String, String>{};
  final assignments = <String, String>{};
  final lpoOverrides = <String, String>{};
  String? lpo(Job job) {
    final value = lpoOverrides[job.id] ?? job.lpo;
    return value == null || value.isEmpty ? null : value;
  }
  String assignment(String worker, String day) => assignments['$worker|$day'] ?? '';
  String assignedDriver(String worker, String day) => driverAssignments['$worker|$day'] ?? '';
  Shift? attendance(String worker, String day) {
    for (final shift in shifts) {
      if (shift.workerId == worker && shift.day == day) return shift;
    }
    return null;
  }
  String driverName(String id) {
    for (final driver in drivers) {
      if (driver.id == id) return driver.name;
    }
    return 'Not assigned';
  }
  // A marked roster is locked in the preview. Production corrections need an audit trail.
  bool assign(String worker, String day, String job, String driverId) {
    if (!workers.any((w) => w.id == worker) || attendance(worker, day) != null) return false;
    if (job.isNotEmpty && !drivers.any((d) => d.id == driverId)) return false;
    assignments['$worker|$day'] = job;
    driverAssignments['$worker|$day'] = job.isEmpty ? '' : driverId;
    return true;
  }
  bool markByDriver(String driverId, String workerId, String day, bool present) {
    final job = assignment(workerId, day);
    if (job.isEmpty || assignedDriver(workerId, day) != driverId ||
        !drivers.any((d) => d.id == driverId)) {
      return false;
    }
    final worker = workers.firstWhere((w) => w.id == workerId);
    final previous = attendance(workerId, day);
    if (previous != null && previous.driverId != driverId) return false;
    shifts.removeWhere((s) => s.workerId == workerId && s.day == day);
    shifts.add(Shift(workerId, job, day, present, previous?.rate ?? worker.dailyRate, driverId));
    return true;
  }
  int labour([String? job]) => shifts.where((s) => job == null || s.jobId == job)
      .fold(0, (sum,s) => sum + s.cost);
}
