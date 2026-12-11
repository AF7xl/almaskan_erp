import 'package:flutter/material.dart';
import 'service_catalog.dart';

/// Matches all typed words across the service name and full description.
List<ServiceRow> matchingServices(Iterable<ServiceRow> services,String query){
  final normalized=query.trim().toLowerCase();
  if(normalized.isEmpty)return const [];
  final words=normalized.split(RegExp(r'\s+'));
  final matches=services.where((s){
    final text='${s['name']} ${s['description']}'.toLowerCase();
    return words.every(text.contains);
  }).toList();
  int priority(ServiceRow s)=>s['name'].toString().toLowerCase().startsWith(normalized)?0:1;
  matches.sort((a,b){
    final order=priority(a).compareTo(priority(b));
    return order==0?a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase()):order;
  });
  return matches.take(8).toList();
}

class ServiceDescriptionField extends StatefulWidget{
  const ServiceDescriptionField({super.key,this.fieldKey,required this.controller,required this.services,required this.onSelected,required this.onChanged,this.enabled=true,this.label='Description',this.maxLines=3});
  final Key? fieldKey;
  final TextEditingController controller;
  final List<ServiceRow> services;
  final ValueChanged<ServiceRow> onSelected;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final String label;
  final int maxLines;
  @override
  State<ServiceDescriptionField> createState()=>_ServiceDescriptionFieldState();
}
class _ServiceDescriptionFieldState extends State<ServiceDescriptionField>{
  final focus=FocusNode();
  @override
  void dispose(){focus.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints)=>RawAutocomplete<ServiceRow>(
    textEditingController:widget.controller,focusNode:focus,
    displayStringForOption:(s)=>s['description'].toString(),
    optionsBuilder:(value)=>widget.enabled?matchingServices(widget.services,value.text):const <ServiceRow>[],
    onSelected:(service){if(widget.enabled)widget.onSelected(service);},
    fieldViewBuilder:(context,controller,focusNode,submit)=>TextField(
      key:widget.fieldKey,controller:controller,focusNode:focusNode,enabled:widget.enabled,maxLines:widget.maxLines,
      decoration:InputDecoration(labelText:widget.label,alignLabelWithHint:widget.maxLines>1),
      onChanged:widget.onChanged,onSubmitted:(_)=>submit(),
    ),
    optionsViewBuilder:(context,select,options)=>Align(alignment:Alignment.topLeft,child:Material(
      elevation:5,borderRadius:BorderRadius.circular(10),clipBehavior:Clip.antiAlias,
      child:SizedBox(width:constraints.maxWidth,child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:250),
        child:ListView.builder(padding:EdgeInsets.zero,shrinkWrap:true,itemCount:options.length,itemBuilder:(context,index){
          final service=options.elementAt(index);
          final highlighted=AutocompleteHighlightedOption.of(context)==index;
          return InkWell(onTap:()=>select(service),child:Container(
            color:highlighted?Theme.of(context).colorScheme.primary.withValues(alpha:.08):null,
            padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(service['name'].toString(),style:const TextStyle(fontWeight:FontWeight.w700)),
              Text(service['description'].toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall),
              Text('${service['unit']} · AED ${serviceRateText(service)}',style:Theme.of(context).textTheme.bodySmall),
            ]),
          ));
        }),
      )),
    )),
  ));
}
