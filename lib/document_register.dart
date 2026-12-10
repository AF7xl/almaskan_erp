import 'package:flutter/material.dart';
import 'document_editor_shell.dart';

/// Filters are display-only; actions and revision/billing checks always use
/// the complete project-scoped records, not the filtered subset.
List<T> filterDocuments<T>(List<T> rows,String search,String status,{
  required String Function(T) searchable,required String Function(T) state,
}){
  final query=search.trim().toLowerCase();
  return rows.where((r)=>(status=='all'||state(r)==status)&&searchable(r).toLowerCase().contains(query)).toList();
}

class DocumentRegisterToolbar extends StatelessWidget{
  const DocumentRegisterToolbar({super.key,required this.title,required this.description,required this.createLabel,required this.total,required this.visible,required this.search,required this.status,required this.statuses,required this.onSearch,required this.onStatus,required this.onRefresh,required this.onCreate,this.disabled=false});
  final String title,description,createLabel,status;
  final int total,visible;
  final TextEditingController search;
  final Map<String,String> statuses;
  final ValueChanged<String> onSearch,onStatus;
  final VoidCallback onRefresh,onCreate;
  final bool disabled;
  @override
  Widget build(BuildContext context)=>EditorPanel(title:title,description:description,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(spacing:10,runSpacing:10,children:[
      FilledButton.icon(onPressed:disabled?null:onCreate,icon:const Icon(Icons.add),label:Text(createLabel)),
      OutlinedButton.icon(onPressed:disabled?null:onRefresh,icon:const Icon(Icons.refresh),label:const Text('Refresh')),
    ]),
    const SizedBox(height:16),
    TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:'Search document number or subject',suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'Clear document search',onPressed:(){search.clear();onSearch('');},icon:const Icon(Icons.close))),onChanged:onSearch),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      for(final e in statuses.entries)ChoiceChip(showCheckmark:false,label:Text(e.value),selected:status==e.key,onSelected:(_)=>onStatus(e.key)),
    ]),
    const SizedBox(height:12),
    Text('Showing $visible of $total documents',style:Theme.of(context).textTheme.bodySmall),
  ]));
}
