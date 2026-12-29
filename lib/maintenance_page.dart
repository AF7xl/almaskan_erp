import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'infit_brand.dart';

const _repository = 'AF7xl/almaskan_erp';
final _reportTitle = RegExp(r'^\[ERP CI\] Run [0-9]+ attempt [0-9]+$');

typedef QaCounts = ({int detected, int verified, int waiting, int review});
typedef CiReport = ({int number, String title, String state, QaCounts? qa});

// Only accept the narrow, fixed bot report protocol; never expose its raw body.
QaCounts? parseQaCounts(Object? body) {
  if (body is! String || body.length > 4096) return null;
  final match = RegExp(r'^QA only(?:: known failure signatures:|\. Detected signatures:) (\[[^\n]{0,100}\])\.').firstMatch(body);
  if (match == null) return null;
  try {
    final values = jsonDecode(match.group(1)!);
    const known = {'draft-pdf-timeout','verified-pdf-timeout','statement-selector'};
    if (values is! List || values.any((v)=>v is! String || !known.contains(v)) || values.toSet().length != values.length) return null;
    if (body.startsWith('QA only:')) {
      return (detected:values.length,verified:0,waiting:values.length,review:0);
    }
    final status = RegExp(r'Browser journey verification: (success|failure|cancelled|skipped)\. Component and PDF verification: (success|failure|cancelled|skipped)\. Draft QA candidate publication: (success|failure|cancelled|skipped)\.').firstMatch(body);
    if (status == null) return null;
    final verified = values.where((v)=>v=='statement-selector' ? status.group(1)=='success' : status.group(2)=='success').length;
    return (detected:values.length,verified:verified,waiting:0,review:values.length-verified);
  } on FormatException { return null; }
}
typedef RuntimeLoader = Future<Map<String, dynamic>> Function(String environment);

/// Keep fixed-format bot reports only, including closed reports.
List<CiReport> parseMaintenanceIssues(Object? payload) {
  if (payload is! List) throw const FormatException('Invalid issue list');
  final result = <CiReport>[];
  for (final item in payload) {
    if (item is! Map || item.containsKey('pull_request')) continue;
    final title = item['title'], number = item['number'], user = item['user'];
    if (title is! String || !_reportTitle.hasMatch(title) ||
        number is! int || number <= 0 || user is! Map ||
        user['login'] != 'github-actions[bot]') { continue; }
    final state = switch (item['state']) {
      'open' => 'open',
      'closed' => item['state_reason'] == 'not_planned' ? 'not_planned' : 'closed',
      _ => 'unknown',
    };
    result.add((number: number, title: title, state: state, qa: parseQaCounts(item['body'])));
  }
  return result;
}

Future<List<CiReport>> loadMaintenanceIssues() async {
  final client = http.Client();
  try {
    final uri = Uri.https('api.github.com', '/repos/$_repository/issues',
        {'state':'all','per_page':'100','sort':'created','direction':'desc'});
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers['Accept'] = 'application/vnd.github+json';
    final response = await client.send(request).timeout(const Duration(seconds:10));
    if (response.statusCode != 200) throw StateError('Report feed unavailable');
    final bytes = <int>[];
    await for (final part in response.stream.timeout(const Duration(seconds:10))) {
      if (bytes.length + part.length > 1024 * 1024) throw const FormatException('Report feed too large');
      bytes.addAll(part);
    }
    return parseMaintenanceIssues(jsonDecode(utf8.decode(bytes)));
  } finally { client.close(); }
}

class MaintenancePage extends StatefulWidget {
  const MaintenancePage({super.key, this.load = loadMaintenanceIssues, this.loadRuntime});
  final Future<List<CiReport>> Function() load;
  final RuntimeLoader? loadRuntime;
  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  late Future<List<CiReport>> feed;
  late Future<Map<String,dynamic>> runtime;
  String environment = 'production';
  String status = 'all';
  String ciStatus = 'all';
  static const green = Color(0xff126a4b);
  static const orange = Color(0xff996300);
  static const red = Color(0xffb33a3a);
  static const blue = Color(0xff2563a8);

  @override
  void initState() {
    super.initState();
    feed = widget.load();
    runtime = runtimeLoad();
  }

  Future<Map<String,dynamic>> runtimeLoad() async =>
      widget.loadRuntime == null ? {'state':'not_configured'} :
      await widget.loadRuntime!(environment);

  void refresh() => setState(() { feed = widget.load(); runtime = runtimeLoad(); });

  Future<void> open(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode:LaunchMode.externalApplication)) throw StateError('Unavailable');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('Unable to open the report. Check your browser.')));
      }
    }
  }

  void openGitHub([int? number]) => open(Uri.https('github.com',
      number == null ? '$_repository/issues' : '$_repository/issues/$number'));
  void openSentry([String? id]) => open(Uri.https('infitbooks.sentry.io',
      id != null && RegExp(r'^\d{1,30}$').hasMatch(id) ? '/issues/$id/' : '/issues/',
      id == null ? {'project':'4512626756288592'} : null));

  Widget panel(Widget child) => Container(
    padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:InfitBrand.line),
      borderRadius:BorderRadius.circular(14)),child:child);

  Widget metric(String name, String value, String note, Color color, {VoidCallback? onTap}) =>
    InkWell(onTap:onTap,borderRadius:BorderRadius.circular(14),child:panel(
      Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(name,style:TextStyle(color:color,fontWeight:FontWeight.w700)),
        const SizedBox(height:6),
        Text(value,style:const TextStyle(fontSize:28,fontWeight:FontWeight.w800)),
        Text(note,style:const TextStyle(fontSize:12,color:InfitBrand.muted)),
      ])));

  Widget tiles(List<Widget> children) => LayoutBuilder(builder:(context,c) {
    final columns = c.maxWidth >= 840 ? 3 : c.maxWidth >= 520 ? 2 : 1;
    final width = (c.maxWidth - (columns - 1) * 12) / columns;
    return Wrap(spacing:12,runSpacing:12,children:[
      for (final child in children) SizedBox(width:width,child:child),
    ]);
  });

  String runtimeState(Map r) {
    if (r['state'] == 'resolved') return 'resolved';
    if (r['state'] == 'archived') return 'archived';
    if (r['state'] != 'open') return 'unknown';
    return switch(r['repair']) {
      'blocked' => 'blocked',
      'proposed' => 'proposed',
      'reported' => 'reported',
      'investigated' => 'investigated',
      _ => 'open',
    };
  }
  String stateLabel(String state) => switch(state) {
    'resolved' => 'Marked resolved',
    'archived' => 'Archived / deferred',
    'blocked' => 'Repair blocked',
    'proposed' => 'Fix proposed',
    'reported' => 'Fix reported',
    'investigated' => 'Cause identified',
    'open' => 'Needs investigation',
    'closed' => 'Closed report',
    'not_planned' => 'Closed without repair',
    _ => 'Status unknown',
  };
  Color stateColor(String state) => switch(state) {
    'resolved' || 'closed' => green,
    'blocked' || 'not_planned' => red,
    'proposed' || 'investigated' || 'reported' => blue,
    _ => orange,
  };
  String nextAction(String state) => switch(state) {
    'resolved' || 'reported' => 'Confirm the fix passed tests and is deployed.',
    'proposed' => 'Review the proposed repair and test results.',
    'blocked' => 'A repair blocker was reported. Developer attention required.',
    'investigated' => 'Review the cause and proposed next steps.',
    'archived' => 'Review why the issue was deferred.',
    _ => 'Review the issue and determine the cause.',
  };
  String operationLabel(Object? operation) {
    if (operation is! String || operation.isEmpty) return 'Application error';
    final spaced = operation.replaceAllMapped(RegExp(r'[A-Z]'),(m)=>' ${m[0]!.toLowerCase()}');
    return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
  }
  String date(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'Unknown';
    final uae = parsed.toUtc().add(const Duration(hours:4));
    return '${uae.toIso8601String().substring(0,16).replaceFirst('T',' ')} UAE';
  }
  Widget badge(String label, Color color) => Container(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
    decoration:BoxDecoration(color:color.withAlpha(20),borderRadius:BorderRadius.circular(20)),
    child:Text(label,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w600)));

  Widget runtimeDashboard(Map<String,dynamic> data) {
    if (data['state'] != 'available') {
      return panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        badge('Not connected',orange),const SizedBox(height:8),
        const Text('Customer error statistics are not connected yet. Open Sentry to see actual reports. No counts are estimated.'),
      ]));
    }
    if (data['environment'] != environment || data['issues'] is! List) {
      return panel(const Text('Customer error statistics are unavailable. Refresh to try again.'));
    }
    final reports = (data['issues'] as List).whereType<Map>().toList();
    int count(String s) => reports.where((r)=>runtimeState(r)==s).length;
    final occurrencesKnown = reports.every((r)=>r['occurrences'] is int);
    final occurrences = reports.fold<int>(0,(sum,r)=>sum+(r['occurrences'] is int ? r['occurrences'] as int : 0));
    final open = reports.where((r)=>r['state']=='open').length;
    final shown = reports.where((r)=>status=='all'||runtimeState(r)==status).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Last refreshed: ${date(data['fetched_at'])} · Last 14 days, latest 100 matching issue groups',
        style:const TextStyle(color:InfitBrand.muted,fontSize:12)),
      const SizedBox(height:12),
      tiles([
        metric('Issues detected','${reports.length}','Distinct reported problems',blue,onTap:()=>setState(()=>status='all')),
        metric('Error occurrences',occurrencesKnown?'$occurrences':'—','Provider counts for displayed issues',blue),
        metric('Marked resolved','${count('resolved')}','Deployment verification separate',green,onTap:()=>setState(()=>status='resolved')),
        metric('Still open','$open','Includes proposed fixes and blocked repairs',orange),
        metric('Fix proposed','${count('proposed')}','Open repair pull request',blue,onTap:()=>setState(()=>status='proposed')),
        metric('Repair blocked','${count('blocked')}','Reported blocker; needs developer',red,onTap:()=>setState(()=>status='blocked')),
        metric('Cause identified','${count('investigated')}','Investigation progress',blue,onTap:()=>setState(()=>status='investigated')),
        metric('Archived / deferred','${count('archived')}','Not proof of a fix',orange,onTap:()=>setState(()=>status='archived')),
        metric('Verified deployed fixes','—','No deployment evidence connected',InfitBrand.muted),
      ]),
      const SizedBox(height:10),
      const Text('A reported blocker is not proof a bug is impossible to fix. Counts reflect Sentry’s returned reports, not all possible errors. Occurrence counts may include earlier events.'),
      const SizedBox(height:16),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final s in ['all','open','proposed','reported','investigated','blocked','resolved','archived','unknown'])
          ChoiceChip(label:Text(s=='all'?'All issues':stateLabel(s)),selected:status==s,
            onSelected:(_)=>setState(()=>status=s)),
      ]),
      const SizedBox(height:12),
      if(shown.isEmpty)panel(const Text('No matching reported issues in this snapshot.'))
      else for(final r in shown) Padding(padding:const EdgeInsets.only(bottom:10),child:panel(
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:8,runSpacing:5,crossAxisAlignment:WrapCrossAlignment.center,children:[
            badge(stateLabel(runtimeState(r)),stateColor(runtimeState(r))),
            Text('Priority: ${r['priority']??'unknown'}'),
          ]),
          const SizedBox(height:8),
          Text(operationLabel(r['operation']),style:Theme.of(context).textTheme.titleMedium),
          Text('${r['reference']} · ${r['category']??'Error'} · ${r['occurrences']??'Unknown'} occurrences'),
          Text('First seen: ${date(r['first_seen'])}'),
          Text('Last seen: ${date(r['last_seen'])}'),
          const SizedBox(height:8),Text(nextAction(runtimeState(r))),
          TextButton.icon(onPressed:()=>openSentry(r['id']?.toString()),icon:const Icon(Icons.open_in_new),label:const Text('View investigation')),
        ]))),
    ]);
  }

  Widget ciDashboard(List<CiReport> reports) {
    int count(String s)=>reports.where((r)=>r.state==s).length;
    final shown=reports.where((r)=>ciStatus=='all'||r.state==ciStatus);
    final qa=reports.map((r)=>r.qa).whereType<QaCounts>().toList();
    int total(int Function(QaCounts) pick)=>qa.fold(0,(sum,value)=>sum+pick(value));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Recognized reports within the latest 100 public GitHub issues (open and closed). A report may cover multiple test failures.'),
      const SizedBox(height:12),
      tiles([
        metric('Reports detected','${reports.length}','Automated test reports',blue,onTap:()=>setState(()=>ciStatus='all')),
        metric('Open reports','${count('open')}','Require investigation',orange,onTap:()=>setState(()=>ciStatus='open')),
        metric('Closed reports','${count('closed')+count('not_planned')}','Closure does not confirm a repair',green),
        metric('Closed without repair','${count('not_planned')}','Marked not planned',red,onTap:()=>setState(()=>ciStatus='not_planned')),
      ]),
      if (qa.isNotEmpty) ...[
        const SizedBox(height:16),
        const Text('Automated QA repair results'),
        const Text('Counts are reported test cases, not unique production bugs. A successful retest is not a deployed fix.'),
        tiles([
          metric('Detected test failures','${total((q)=>q.detected)}','Known failure signatures',blue),
          metric('Retest verified','${total((q)=>q.verified)}','Passed correction checks',green),
          metric('Waiting for retest','${total((q)=>q.waiting)}','Verification in progress',orange),
          metric('Needs investigation','${total((q)=>q.review)}','Not verified as repaired',red),
        ]),
      ],
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final s in ['all','open','closed','not_planned','unknown'])
          ChoiceChip(label:Text(s=='all'?'All reports':stateLabel(s)),selected:ciStatus==s,onSelected:(_)=>setState(()=>ciStatus=s)),
      ]),
      if(shown.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('No matching reports in this snapshot.'))
      else for(final report in shown) Card(child:ListTile(
        leading:Icon(Icons.bug_report_outlined,color:stateColor(report.state)),
        title:Text('Test report #${report.number}'),
        subtitle:Text('${stateLabel(report.state)} · ${report.title}'),
        trailing:const Icon(Icons.open_in_new),onTap:()=>openGitHub(report.number))),
    ]);
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xfff4f7f4),
    appBar:AppBar(title:const Text('Bugs & errors'),actions:[
      IconButton(tooltip:'Refresh reports',onPressed:refresh,icon:const Icon(Icons.refresh)),
    ]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1120),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        Text('Software health',style:Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height:6),
        const Text('See detected problems, repair progress and what still needs attention.'),
        const SizedBox(height:24),
        Text('Customer and application errors',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
          for(final e in ['production','staging','local','internal'])
            ChoiceChip(label:Text(switch(e){'production'=>'Live customers','staging'=>'Staging test','local'=>'Local test',_=>'Internal'}),
              selected:environment==e,onSelected:(_){if(environment!=e)setState((){environment=e;status='all';runtime=runtimeLoad();});}),
          OutlinedButton.icon(onPressed:()=>openSentry(),icon:const Icon(Icons.open_in_new),label:const Text('Open Sentry')),
        ]),
        const SizedBox(height:12),
        FutureBuilder<Map<String,dynamic>>(future:runtime,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          if(snapshot.hasError||!snapshot.hasData)return panel(const Text('Customer error feed unavailable. Open Sentry or refresh. No counts are estimated.'));
          return runtimeDashboard(snapshot.data!);
        }),
        const SizedBox(height:28),
        Text('Automated software tests',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:12),
        FutureBuilder<List<CiReport>>(future:feed,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          if(snapshot.hasError||!snapshot.hasData)return panel(const Text('Report feed unavailable. Check GitHub directly.'));
          return ciDashboard(snapshot.data!);
        }),
        const SizedBox(height:8),
        OutlinedButton.icon(onPressed:()=>openGitHub(),icon:const Icon(Icons.open_in_new),label:const Text('Open GitHub reports')),
        const SizedBox(height:24),
        panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('How repairs work',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:8),
          const Text('1. Detect and record the problem.\n2. Investigate and propose a fix.\n3. Run automated tests and review the change.\n4. Verify the approved deployment.'),
          const SizedBox(height:8),
          const Text('Sentry and GitHub send alerts according to your notification settings. This dashboard does not merge code or deploy changes. A zero count does not certify software health.'),
        ])),
      ]))),
  );
}
