import 'package:flutter/material.dart';
import 'erp_theme.dart';
import 'infit_assistant.dart';

/// Full-page document composition shell. The summary stays visible on wide
/// screens; both panels scroll independently, and actions are always reachable.
class DocumentEditorShell extends StatelessWidget{
  const DocumentEditorShell({super.key,required this.title,required this.main,required this.summary,required this.onCancel,required this.onSave,this.onReview,this.subtitle='',this.busy=false,this.dirty=false,this.error,this.saveLabel='Save draft',this.idleLabel='Draft · Not issued',this.backLabel='Back to project'});
  final String title,subtitle,saveLabel,idleLabel,backLabel;
  final Widget main,summary;
  final VoidCallback onCancel,onSave;
  final VoidCallback? onReview;
  final bool busy,dirty;
  final String? error;
  @override
  Widget build(BuildContext context)=>GuideScreen(label:title,child:Scaffold(
    appBar:AppBar(
      automaticallyImplyLeading:false,
      leading:IconButton(tooltip:backLabel,onPressed:busy?null:onCancel,icon:const Icon(Icons.arrow_back)),
      toolbarHeight:72,
      actions:[IconButton(tooltip:'Infit Assistant',onPressed:()=>showInfitAssistant(context,module:title),icon:const Icon(Icons.support_agent)),const SizedBox(width:8)],
      title:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleLarge),
        if(subtitle.isNotEmpty)Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall),
      ]),
      bottom:const PreferredSize(preferredSize:Size.fromHeight(1),child:Divider(height:1)),
    ),
    body:LayoutBuilder(builder:(context,c){
      final split=c.maxWidth>=1160;
      final padding=split?24.0:16.0;
      return Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1800),child:split?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:SingleChildScrollView(key:const ValueKey('document-main-scroll'),padding:EdgeInsets.all(padding),child:main)),
        SizedBox(width:328,child:SingleChildScrollView(key:const ValueKey('document-summary-scroll'),padding:const EdgeInsets.fromLTRB(0,24,24,24),child:summary)),
      ]):SingleChildScrollView(key:const ValueKey('document-main-scroll'),padding:EdgeInsets.all(padding),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[main,const SizedBox(height:20),summary]))));
    }),
    bottomNavigationBar:SafeArea(top:false,child:Container(
      padding:EdgeInsets.symmetric(horizontal:MediaQuery.sizeOf(context).width<400?12:20,vertical:12),
      decoration:const BoxDecoration(color:Colors.white,border:Border(top:BorderSide(color:ErpStyle.line))),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(busy)const LinearProgressIndicator(),
        if(error!=null)Padding(padding:const EdgeInsets.only(bottom:8),child:Text(error!,maxLines:4,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.red))),
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
          Text(dirty?'Unsaved changes':idleLabel,style:const TextStyle(color:ErpStyle.muted,fontSize:12)),
          Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
            TextButton(onPressed:busy?null:onCancel,child:const Text('Cancel')),
            if(onReview!=null)OutlinedButton.icon(onPressed:busy?null:onReview,icon:const Icon(Icons.visibility_outlined,size:18),label:const Text('Preview')),
            GuideHighlight(task:guideTopic(title)?.id??'',child:FilledButton.icon(onPressed:busy?null:onSave,icon:const Icon(Icons.save_outlined,size:18),label:Text(busy?'Saving…':saveLabel))),
          ]),
        ]),
      ]),
    )),
  ));
}

class EditorPanel extends StatelessWidget{
  const EditorPanel({super.key,required this.title,required this.child,this.description=''});
  final String title,description;
  final Widget child;
  @override
  Widget build(BuildContext context)=>Container(
    padding:EdgeInsets.all(MediaQuery.sizeOf(context).width<400?16:20),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(ErpStyle.radius)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(title,style:Theme.of(context).textTheme.titleLarge),
      if(description.isNotEmpty)...[const SizedBox(height:6),Text(description,style:Theme.of(context).textTheme.bodySmall)],
      const SizedBox(height:20),child,
    ]),
  );
}
