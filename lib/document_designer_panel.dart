import 'incident_monitor.dart';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'document_archive.dart';
import 'document_design.dart';
import 'document_editor_shell.dart';
import 'invoice_pdf.dart';
import 'lpo_pdf.dart';
import 'pdf_export_dialog.dart';
import 'quotation_pdf.dart';
import 'payment_pdf.dart';

import 'document_design_store.dart';
export 'document_design_store.dart' show validLetterheadPreview;

Map<String,dynamic> designSample(String kind,Map company)=> {
  'kind':kind,'quote_number':'PREVIEW-QTN','invoice_number':'PREVIEW-INV',
  'created_at':'2026-12-15','company_snapshot':company,
  'customer_snapshot':{'name':'Sample customer LLC','address':'Sample address, UAE'},
  'project_snapshot':{'name':'Sample fit-out project'},
  'subject':kind=='tax_invoice'?'Advance Amount':'SAMPLE — Interior fit-out works',
  'lines':[{'line_no':1,'description':'Gypsum ceiling installation including framing and finishing','quantity':10,'unit':'SQM','rate':100,'gross_fils':100000,'charge_fils':100000}],
  'subtotal_fils':100000,'net_fils':100000,'vat_fils':5000,'total_fils':105000,
  'notes':'PREVIEW ONLY — not an issued document.',
  if(kind=='tax_invoice')...{'billing_mode':'tax_percent','installment_percent':'30','taxable_base_fils':100000,'net_fils':30000,'vat_fils':1500,'total_fils':31500},
};

Map<String,dynamic> designOrderSample(Map company)=> {
  'direction':'issued','status':'recorded','reference':'PREVIEW-LPO','revision':1,'order_date':'2026-12-15',
  'counterparty':'Sample supplier','description':'PREVIEW ONLY — Supply gypsum materials',
  'issuer_snapshot':company,'project_name':'Sample project',
  'items':[{'description':'Gypsum board','quantity':5,'unit':'NOS','rate':20,'amount_fils':10000}],
  'net_fils':10000,'vat_fils':500,
};

class DocumentDesignerPanel extends StatefulWidget{
  const DocumentDesignerPanel({super.key,required this.companyId});
  final int companyId;
  @override
  State<DocumentDesignerPanel> createState()=>_DocumentDesignerPanelState();
}
class _DocumentDesignerPanelState extends State<DocumentDesignerPanel>{
  String kind='quotation';
  DocumentDesign design=DocumentDesign.classic;
  Map<String,Map<String,dynamic>> saved={};
  Map<String,dynamic> company={'legal_name':'Your Company LLC','address':'United Arab Emirates'};
  Map<String,Uint8List> assets={};
  Uint8List? letterhead;
  String? letterheadPath;
  bool letterheadReady=false;
  bool loading=true,busy=false,storageReady=false;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    setState((){loading=true;error=null;storageReady=false;letterheadReady=false;});
    try{
      final client=Supabase.instance.client;
      final base=await client.from('erp_company').select('legal_name,address,trn,phone,email,bank_name,bank_account_name,bank_account_number,iban,bank_branch').eq('id',widget.companyId).single();
      final paths=await client.rpc('erp_current_document_assets',params:{'p_company':widget.companyId});
      final logoPath=paths is Map?paths['logo']:null;
      final images=<String,Uint8List>{};
      if(logoPath is String&&logoPath.isNotEmpty)images['logo']=await client.storage.from('erp-company-assets').download(logoPath);
      if(!mounted)return;
      setState((){company=Map<String,dynamic>.from(base);assets=images;});
      final rows=await client.from('erp_document_designs').select().eq('company_id',widget.companyId);
      if(!mounted)return;
      saved={for(final row in rows)row['kind'].toString():row};
      // Fail closed if the schema or access is unavailable: never save a
      // partial preference that silently drops a previously saved header.
      await client.from('erp_document_designs').select('letterhead_path').eq('company_id',widget.companyId).limit(1);
      letterheadReady=true;
      if(!mounted)return;
      await loadSelection(kind);
      if(mounted)setState(()=>storageReady=true);
    }catch(failure, stack){
      reportFailure(ErpOperation.designLoad, failure, stack);
      if(mounted)setState(()=>error='Could not load your designs. Refresh before saving.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> loadSelection(String key) async{
    final path=saved[key]?['letterhead_path'] as String?;
    final image=path==null?null:await readLetterhead(path,widget.companyId);
    if(!mounted)return;
    setState((){kind=key;design=readDesign(key);letterhead=image;letterheadPath=path;});
  }
  Future<void> selectKind(String key) async{
    setState((){loading=true;error=null;storageReady=false;});
    try{
      await loadSelection(key);
      if(mounted)setState(()=>storageReady=letterheadReady);
    }
    catch(failure, stack){
      reportFailure(ErpOperation.designLoad, failure, stack);
      if(mounted)setState(()=>error='Could not load saved letterhead. Refresh before editing or saving.');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  String newLetterheadPath(){
    final random=Random.secure();
    final b=List<int>.generate(16,(_)=>random.nextInt(256));
    b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
    final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
    return '${widget.companyId}/letterhead/${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}.png';
  }
  DocumentDesign readDesign(String key){
    final row=saved[key];
    return row==null?DocumentDesign.classic:DocumentDesign.fromSnapshot({'version':1,'preset':row['preset'],'accent':row['accent']});
  }
  bool get paymentLayout=>kind=='receipt'||kind=='statement';
  CommercialDocument get sample=>kind=='lpo'?SupplierLpoDocument(designOrderSample(company),design:design):CommercialDocument(designSample(kind,company),invoice:kind=='invoice'||kind=='tax_invoice',design:design);
  Future<Uint8List> render() async{
    final pdfAssets=DocumentAssets(logo:assets['logo']==null?null:pw.MemoryImage(assets['logo']!),letterhead:letterhead==null?null:pw.MemoryImage(letterhead!));
    if(kind=='receipt')return buildReceiptVoucher({'company_snapshot':company,'customer_snapshot':{'name':'Sample customer LLC'},'receipt_number':'PREVIEW-RV','received_date':'2026-12-15','method':'cash','amount_fils':105000,'notes':'PREVIEW ONLY — not an issued receipt'},[{'invoice_number':'PREVIEW-INV','amount_fils':100000}],assets:pdfAssets,design:design);
    if(kind=='statement')return buildOutstandingStatementPdf(company,{'name':'Sample customer LLC','address':'Sample address'},'Sample project','2026-12-15',[{'invoice_number':'PREVIEW-INV','project':'Sample project','invoice_fils':105000,'received_fils':50000,'balance_fils':55000}],assets:pdfAssets,design:design);
    if(kind=='lpo')return buildSupplierLpoPdf(designOrderSample(company),assets:pdfAssets,design:design);
    final row=designSample(kind,company);
    return kind=='invoice'||kind=='tax_invoice'?buildInvoicePdf(row,assets:pdfAssets,design:design):buildQuotationPdf(row,assets:pdfAssets,design:design);
  }
  Future<void> pickLetterhead() async{
    setState((){busy=true;error=null;});
    try{
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['png'],withData:true);
      if(picked==null||!mounted)return;
      final bytes=picked.files.single.bytes;
      if(bytes==null||!validLetterheadPreview(bytes)){
        setState(()=>error='Choose a PNG header banner under 2 MB, 300–3000 px wide, with a width-to-height ratio between 3:1 and 12:1.');
        return;
      }
      final codec=await ui.instantiateImageCodec(bytes);
      try{final frame=await codec.getNextFrame();frame.image.dispose();}finally{codec.dispose();}
      if(mounted)setState((){letterhead=bytes;letterheadPath=null;});
    }catch(failure, stack){
      reportFailure(ErpOperation.designLoad, failure, stack);
      if(mounted)setState(()=>error='Unable to open header image.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> previewPdf() async{
    setState((){busy=true;error=null;});
    try{final bytes=await render();if(!isPdfBytes(bytes))throw StateError('PDF invalid');if(mounted)await showPdfExport(context,'PREVIEW-$kind-${design.preset.name}.pdf',bytes);}
    catch(failure, stack){
      reportFailure(ErpOperation.designPreview, failure, stack);
      if(mounted)setState(()=>error='Preview could not be rendered. Try the classic design.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> save() async{
    if(busy||!storageReady||(letterhead!=null&&!letterheadReady)||!documentDesignExportsEnabled)return;
    setState((){busy=true;error=null;});
    try{
      final bytes=await render();
      if(!isPdfBytes(bytes)||bytes.length>15728640)throw StateError('Invalid preview');
      final client=Supabase.instance.client;
      if(letterhead!=null&&letterheadPath==null){
        final path=newLetterheadPath();
        await client.storage.from('erp-company-assets').uploadBinary(path,letterhead!,fileOptions:const FileOptions(contentType:'image/png',upsert:false,cacheControl:'0'));
        if(!mounted)return;
        letterheadPath=path;
      }
      final table=client.from('erp_document_designs');
      final prior=saved[kind];
      final payload={'preset':design.preset.name,'accent':design.accentHex,'revision':(prior?['revision'] as int? ?? 0)+1,if(letterheadReady)'letterhead_path':letterheadPath};
      final result=prior==null?await table.insert({...payload,'company_id':widget.companyId,'kind':kind}).select().single():await table.update(payload).eq('company_id',widget.companyId).eq('kind',kind).eq('revision',prior['revision']).select().single();
      if(!mounted)return;
      setState(()=>saved[kind]=result);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Design saved. Existing documents are unchanged.')));
    }catch(failure, stack){
      reportFailure(ErpOperation.designSave, failure, stack);
      if(mounted)setState(()=>error='Save not confirmed. Refresh before retrying; another user may have changed this design.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>EditorPanel(title:'Document designer',description:'Customize your documents. Preview a sample before saving.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(loading||busy)const LinearProgressIndicator(),
    if(error!=null)Padding(padding:const EdgeInsets.all(8),child:Text(error!)),

    const SizedBox(height:12),
    DropdownButtonFormField<String>(value:kind,decoration:const InputDecoration(labelText:'Document type'),items:[for(final e in designKinds.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy||loading?null:(v){if(v!=null)selectKind(v);}),
    const SizedBox(height:12),
    Text('Layout',style:Theme.of(context).textTheme.titleMedium),
    Wrap(spacing:8,runSpacing:8,children:[for(final p in DocumentDesign.presets)ChoiceChip(label:Text(p.preset.name),selected:design.preset==p.preset,onSelected:busy||loading?null:(_)=>setState(()=>design=p.withAccent(design.accentHex)))]),
    const SizedBox(height:12),
    Text('Brand colour',style:Theme.of(context).textTheme.titleMedium),
    Wrap(spacing:8,runSpacing:8,children:[
      for(final entry in DocumentDesign.palette.entries)ChoiceChip(
        avatar:CircleAvatar(backgroundColor:Color(0xFF000000|entry.value)),
        label:Text(entry.key),selected:design.accentHex==entry.value,
        onSelected:busy||loading?null:(_)=>setState(()=>design=design.withAccent(entry.value)),
      ),
    ]),
    const SizedBox(height:16),
    if(paymentLayout)const Text('Receipt and statement presets control colours and tables; their existing accounting layouts stay fixed.')
    else ...[
    Text(letterheadReady?'Optional: use your own branded header instead of the separate logo.':'Custom letterhead preview. Saving is currently unavailable.'),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:busy||loading?null:pickLetterhead,icon:const Icon(Icons.image_outlined),label:Text(letterhead==null?'Upload PNG letterhead':'Replace letterhead')),
      if(letterhead!=null)TextButton(onPressed:busy?null:()=>setState((){letterhead=null;letterheadPath=null;}),child:const Text('Remove letterhead')),
    ]),
    if(letterhead!=null)Text(letterheadReady?'Preview your letterhead, then save.':'Header selected for preview only. Export a sample to review it.'),
    ],
    const SizedBox(height:16),
    if(!loading&&!busy&&!documentDesignExportsEnabled)
      const Padding(padding:EdgeInsets.only(bottom:10),child:Text('Design saving is not enabled in this version. You can still preview and export samples.'))
    else if(!loading&&!busy&&(!storageReady||(letterhead!=null&&!letterheadReady)))
      const Padding(padding:EdgeInsets.only(bottom:10),child:Text('Your saved designs could not be loaded. Refresh before saving.')),
    Wrap(spacing:8,runSpacing:8,children:[
      FilledButton.icon(onPressed:busy||loading||!storageReady||(letterhead!=null&&!letterheadReady)||!documentDesignExportsEnabled?null:save,icon:const Icon(Icons.save_outlined),label:const Text('Save design')),
      OutlinedButton.icon(onPressed:busy||loading?null:previewPdf,icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Export actual sample PDF')),
      TextButton(onPressed:busy||loading?null:()=>setState((){design=DocumentDesign.classic;letterhead=null;letterheadPath=null;}),child:const Text('Reset to classic')),
      TextButton(onPressed:busy||loading?null:load,child:const Text('Refresh')),
    ]),
    const SizedBox(height:16),
    const Text('Layout preview · actual page breaks appear in the exported sample PDF.'),
    const SizedBox(height:8),
    if(paymentLayout)const Text('Export the actual sample PDF to review this document layout.')
    else LayoutBuilder(builder:(context,c)=>FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.topCenter,child:CommercialPreviewSheet(doc:sample,assets:{...assets,if(letterhead!=null)'letterhead':letterhead!}))),
  ]));
}
