import 'package:flutter/material.dart';

class ProjectViewerPage extends StatelessWidget {
  const ProjectViewerPage({super.key, required this.workspace,
    required this.onRefresh, required this.onSignOut});
  final Map<String,dynamic> workspace;
  final Future<void> Function() onRefresh, onSignOut;

  @override
  Widget build(BuildContext context) {
    final active=workspace['state']=='active';
    final projects=workspace['projects'] is List
      ? (workspace['projects'] as List).whereType<Map>().toList()
      : <Map>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Project workspace'), actions: [
        IconButton(tooltip:'Refresh access',onPressed:onRefresh,icon:const Icon(Icons.refresh)),
        TextButton(onPressed:onSignOut,child:const Text('Sign out')),
      ]),
      body: Center(child: ConstrainedBox(constraints:const BoxConstraints(maxWidth:900),
        child: ListView(padding:const EdgeInsets.all(24),children:[
          Text(active?'Assigned company projects':'Workspace access restricted',
            style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:8),
          Text(active?'Read-only access to project numbers, names and statuses.':
            'Contact your company administrator to restore access.'),
          const SizedBox(height:16),
          if(active&&projects.isEmpty)const Text('No projects available.'),
          if(active)for(final p in projects)Card(child:ListTile(
            leading:const Icon(Icons.folder_outlined),
            title:Text(p['name']?.toString()??'Project'),
            subtitle:Text(p['project_number']?.toString()??''),
            trailing:Text(p['status']?.toString()??''),
          )),
        ]),
      )),
    );
  }
}
