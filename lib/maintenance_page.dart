import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _repository = 'AF7xl/almaskan_erp';
final _reportTitle = RegExp(r'^\[ERP CI\] Run [0-9]+ attempt [0-9]+$');

/// Only public CI issue identifiers and fixed-format titles are retained.
/// No ERP credentials, customer records or session tokens are sent.
List<({int number,String title})> parseMaintenanceIssues(Object? payload) {
  if (payload is! List) throw const FormatException('Invalid issue list');
  final result=<({int number,String title})>[];
  for (final item in payload) {
    if (item is! Map || item.containsKey('pull_request')) continue;
    final title=item['title'], number=item['number'], user=item['user'];
    if (title is! String || !_reportTitle.hasMatch(title) ||
        number is! int || number<=0 || item['state']!='open' ||
        user is! Map || user['login']!='github-actions[bot]') { continue; }
    result.add((number:number,title:title));
  }
  return result;
}

Future<List<({int number,String title})>> loadMaintenanceIssues() async {
  final client=http.Client();
  try {
    final uri=Uri.https('api.github.com','/repos/$_repository/issues',
        {'state':'open','per_page':'100','sort':'created','direction':'desc'});
    final request=http.Request('GET',uri)..followRedirects=false;
    request.headers['Accept']='application/vnd.github+json';
    final response=await client.send(request).timeout(const Duration(seconds:10));
    if (response.statusCode!=200) throw StateError('Report feed unavailable');
    final bytes=<int>[];
    await for (final part in response.stream.timeout(const Duration(seconds:10))) {
      if (bytes.length+part.length>1024*1024) throw const FormatException('Report feed too large');
      bytes.addAll(part);
    }
    return parseMaintenanceIssues(jsonDecode(utf8.decode(bytes)));
  } finally {
    client.close();
  }
}

class MaintenancePage extends StatefulWidget {
  const MaintenancePage({super.key,this.load=loadMaintenanceIssues});
  final Future<List<({int number,String title})>> Function() load;
  @override
  State<MaintenancePage> createState()=>_MaintenancePageState();
}
class _MaintenancePageState extends State<MaintenancePage> {
  late Future<List<({int number,String title})>> feed;
  @override
  void initState(){super.initState();feed=widget.load();}
  Future<void> openGitHub([int? number]) async {
    final path=number==null?'$_repository/issues':'$_repository/issues/$number';
    try {
      final ok=await launchUrl(Uri.https('github.com',path),mode:LaunchMode.externalApplication);
      if (!ok) throw StateError('Unable to open reports');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('Unable to open GitHub. Check your browser.')));
      }
    }
  }
  Future<void> openSentry() async {
    try {
      final ok=await launchUrl(Uri.https('infitbooks.sentry.io','/issues/'),mode:LaunchMode.externalApplication);
      if(!ok)throw StateError('Unable to open Sentry');
    } catch (_) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to open Sentry. Check your browser.')));
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Bugs & errors'),actions:[
      IconButton(tooltip:'Refresh reports',onPressed:()=>setState((){feed=widget.load();}),icon:const Icon(Icons.refresh)),
    ]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:900),
      child:ListView(padding:const EdgeInsets.all(24),children:[
        Text('Software problems from automated tests',style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:8),
        const Text('Shows recognized open CI reports among the latest 100 open public GitHub issues. Not a live customer health or uptime measurement.'),
        const SizedBox(height:16),
        FutureBuilder<List<({int number,String title})>>(future:feed,builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
          if(snapshot.hasError||!snapshot.hasData) {
            return const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('Report feed unavailable. Check GitHub directly.')));
          }
          final reports=snapshot.data!;
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${reports.length} matching open reports',style:Theme.of(context).textTheme.titleLarge),
                const Text('CI reports only; a zero count does not certify system health.'),
              ]))),
            for(final report in reports) Card(child:ListTile(
              leading:const Icon(Icons.bug_report_outlined),
              title:Text('Regression #${report.number}'),
              subtitle:Text(report.title),
              trailing:const Icon(Icons.open_in_new),
              onTap:()=>openGitHub(report.number),
            )),
          ]);
        }),
        OutlinedButton.icon(onPressed:()=>openGitHub(),icon:const Icon(Icons.open_in_new),label:const Text('Open all GitHub issues')),
        const SizedBox(height:20),
        Text('Customer runtime errors',style:Theme.of(context).textTheme.titleMedium),
        const Text('Open your private Sentry project to see customer errors, frequency, affected releases and suggested fixes. This admin screen does not yet read the private Sentry issue feed.'),
        const SizedBox(height:8),
        OutlinedButton.icon(onPressed:openSentry,icon:const Icon(Icons.open_in_new),label:const Text('Open Sentry error reports')),
        const SizedBox(height:20),
        Text('Alert channels',style:Theme.of(context).textTheme.titleMedium),
        const ListTile(leading:Icon(Icons.notifications_outlined),title:Text('GitHub assignment alerts'),subtitle:Text('Regression issues are assigned to the repository owner. Email and mobile delivery depend on GitHub notification settings.')),
        const ListTile(leading:Icon(Icons.monitor_heart_outlined),title:Text('Customer runtime monitoring'),subtitle:Text('Reporting depends on the monitoring configuration of each deployed build. Check Sentry for actual events.')),
        const ListTile(leading:Icon(Icons.auto_fix_high_outlined),title:Text('AI investigation'),subtitle:Text('Open a sanitized report for investigation in ChatGPT or Codex. Proposed repairs must pass tests and deployment approval controls.')),
      ]))),
  );
}

