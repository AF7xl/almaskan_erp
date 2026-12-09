import 'package:flutter/material.dart';

enum ErpRole {
  admin, supervisor, driver, employee;

  static ErpRole? parse(Object? value) {
    for (final role in values) {
      if (role.name == value) return role;
    }
    return null;
  }

  String get label => switch (this) {
    ErpRole.admin => 'Administrator',
    ErpRole.supervisor => 'Supervisor',
    ErpRole.driver => 'Driver',
    ErpRole.employee => 'Employee',
  };
}

enum ErpModule {
  dashboard('Dashboard', Icons.dashboard_outlined),
  projects('Projects', Icons.folder_outlined),
  customers('Customers', Icons.groups_outlined),
  finance('Finance', Icons.account_balance_wallet_outlined),
  expenses('Expenses', Icons.receipt_long_outlined),
  workforce('Workforce', Icons.badge_outlined),
  documents('Documents', Icons.description_outlined),
  reports('Reports', Icons.bar_chart_outlined),
  settings('Settings', Icons.settings_outlined),
  assignments('Site assignments', Icons.calendar_month_outlined),
  attendance('Attendance', Icons.fact_check_outlined),
  schedule('My schedule', Icons.today_outlined),
  myAttendance('My attendance', Icons.event_available_outlined);

  const ErpModule(this.label, this.icon);
  final String label;
  final IconData icon;
}

List<ErpModule> modulesFor(ErpRole role) => switch (role) {
  ErpRole.admin => const [
    ErpModule.dashboard, ErpModule.projects, ErpModule.customers,
    ErpModule.finance, ErpModule.expenses, ErpModule.workforce,
    ErpModule.documents, ErpModule.reports, ErpModule.settings,
    ErpModule.assignments, ErpModule.attendance,
  ],
  ErpRole.supervisor => const [
    ErpModule.projects, ErpModule.assignments, ErpModule.attendance,
  ],
  ErpRole.driver => const [ErpModule.schedule, ErpModule.attendance],
  ErpRole.employee => const [ErpModule.schedule, ErpModule.myAttendance],
};

class LiveWorkspace extends StatefulWidget {
  const LiveWorkspace({
    super.key, required this.displayName, required this.role,
    required this.companyName, required this.onSignOut,
    required this.onRefreshAccess,
  });
  final String displayName, companyName;
  final ErpRole role;
  final Future<void> Function() onSignOut, onRefreshAccess;
  @override
  State<LiveWorkspace> createState() => _LiveWorkspaceState();
}

class _LiveWorkspaceState extends State<LiveWorkspace> {
  ErpModule? selected;

  Widget navigation(BuildContext context, ErpModule current, {bool close = false}) {
    return ColoredBox(color: const Color(0xFF501425), child: SafeArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(padding: EdgeInsets.all(22), child: Text('AL MASKAN',
          style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: 1.2))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child:
          Text(widget.role.label.toUpperCase(), style: const TextStyle(color: Color(0xFFF2D5DE), fontSize: 11, letterSpacing: 1))),
        const SizedBox(height: 14),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final item in modulesFor(widget.role))
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selected: item == current,
              selectedTileColor: const Color(0xFF853749),
              leading: Icon(item.icon, color: Colors.white70),
              title: Text(item.label, style: const TextStyle(color: Colors.white)),
              onTap: () {
                if (close) Navigator.pop(context);
                setState(() => selected = item);
              },
            ),
        ])),
        Padding(padding: const EdgeInsets.all(16), child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: widget.onSignOut, icon: const Icon(Icons.logout),
          label: const Text('Sign out'))),
      ]),
    ));
  }

  String description(ErpModule module) => switch (module) {
    ErpModule.schedule => widget.role == ErpRole.driver
        ? 'Your assigned workers and sites for today and tomorrow will appear here.'
        : 'Your assigned site, driver and attendance schedule will appear here.',
    ErpModule.attendance => 'Attendance for authorized workers will be enabled in the workforce milestone.',
    ErpModule.myAttendance => 'Your attendance history will be available as read-only records.',
    ErpModule.assignments => 'Supervisor and admin site and driver allocation will be enabled in the workforce milestone.',
    ErpModule.projects || ErpModule.customers => 'Live customer and project records will be enabled in the next milestone.',
    _ => 'This module is not connected to live business records yet.',
  };

  @override
  Widget build(BuildContext context) {
    final modules = modulesFor(widget.role);
    final current = modules.contains(selected) ? selected! : modules.first;
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      return Scaffold(
        appBar: wide ? null : AppBar(title: const Text('Al Maskan ERP')),
        drawer: wide ? null : Drawer(child: Builder(
          builder: (drawerContext) => navigation(drawerContext, current, close: true))),
        body: Row(children: [
          if (wide) SizedBox(width: 232, child: navigation(context, current)),
          Expanded(child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 28 : 16),
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(current.label, style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 8),
                Text(widget.companyName),
                const SizedBox(height: 18),
                Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.verified_user_outlined, color: Color(0xFF501425), size: 32),
                    const SizedBox(height: 12),
                    Text('Welcome, ${widget.displayName}', style: Theme.of(context).textTheme.titleLarge),
                    Text('Company role: ${widget.role.name}'),
                    const SizedBox(height: 12),
                    const Text('Live authentication enabled. No sample financial records are shown in this workspace.'),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: widget.onRefreshAccess, child: const Text('Verify access again')),
                  ],
                ))),
                const SizedBox(height: 16),
                Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(current.icon, color: const Color(0xFF853749)),
                    const SizedBox(height: 12),
                    Text(description(current)),
                    const SizedBox(height: 8),
                    const Text('Not available yet', style: TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ))),
              ]),
            )),
          )),
        ]),
      );
    });
  }
}
