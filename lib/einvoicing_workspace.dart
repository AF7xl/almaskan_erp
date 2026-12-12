import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'erp_theme.dart';
import 'wafeq_sandbox_connection.dart';
import 'einvoice_readiness.dart';
import 'commercial_document_format.dart';

typedef EInvoiceReadinessLoader=Future<List<Map<String,dynamic>>> Function(int companyId);

// User-session read only. Explicit company scope and database RLS both apply.
// Deliberately does not fetch credentials, documents, expense data or send data to an ASP.
Future<List<Map<String,dynamic>>> loadEInvoiceReadiness(int companyId) async =>
  await Supabase.instance.client.from('erp_invoices')
    .select('id,company_id,invoice_number,status,kind,billing_mode,issued_at,supply_date,company_snapshot,customer_snapshot,net_fils,vat_fils,total_fils,lines')
    .eq('company_id',companyId).eq('status','issued')
    .order('issued_at',ascending:false).order('id').limit(100);

class EInvoicingWorkspace extends StatefulWidget {
  const EInvoicingWorkspace({super.key,required this.companyId,this.loader=loadEInvoiceReadiness,this.connectionCall=callSandboxConnection});
  final int companyId;
  final EInvoiceReadinessLoader loader;
  final SandboxConnectionCall connectionCall;
  @override
  State<EInvoicingWorkspace> createState()=>_EInvoicingWorkspaceState();
}
class _EInvoicingWorkspaceState extends State<EInvoicingWorkspace>{
  late Future<List<Map<String,dynamic>>> future;
  late WafeqSandboxController connection;
  int tab=0;
  void setup(){
    future=widget.loader(widget.companyId);
    connection=WafeqSandboxController(companyId:widget.companyId,call:widget.connectionCall);
    connection.refresh();
  }
  @override
  void initState(){super.initState();setup();}
  @override
  void didUpdateWidget(covariant EInvoicingWorkspace oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.connectionCall!=widget.connectionCall){
      connection.dispose();
      tab=0;
      setup();
    }else if(oldWidget.loader!=widget.loader){
      future=widget.loader(widget.companyId);
    }
  }
  @override
  void dispose(){connection.dispose();super.dispose();}
  void refresh()=>setState(()=>future=widget.loader(widget.companyId));
  Widget panel(Widget child)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:child));
  @override
  Widget build(BuildContext context)=>ListenableBuilder(listenable:connection,builder:(context,_)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    panel(Wrap(spacing:12,runSpacing:8,children:[
      ChoiceChip(key:const ValueKey('einvoice-dashboard-tab'),avatar:const Icon(Icons.dashboard_outlined,size:18),label:const Text('Dashboard'),selected:tab==0,onSelected:(_)=>setState(()=>tab=0)),
      ChoiceChip(key:const ValueKey('einvoice-connection-tab'),avatar:const Icon(Icons.link,size:18),label:const Text('ASP Connection'),selected:tab==1,onSelected:(_)=>setState(()=>tab=1)),
    ])),
    const SizedBox(height:12),
    if(tab==1)WafeqSandboxConnection(controller:connection)
    else ...[
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:12,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.link,color:ErpStyle.brand,size:26),
        Text('Wafeq ASP',style:Theme.of(context).textTheme.titleLarge),
        WafeqConnectionBadge(controller:connection),
      ]),
      const SizedBox(height:8),
      const Text('Sandbox only • Production submission disabled'),
      if(connection.state=='authorized')Text(connection.apiLabel,style:TextStyle(color:connection.apiVerified?const Color(0xFF167548):ErpStyle.muted,fontWeight:FontWeight.w700)),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:()=>setState(()=>tab=1),icon:const Icon(Icons.settings_outlined),label:const Text('Manage connection')),
        OutlinedButton.icon(onPressed:connection.busy?null:connection.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh status')),
      ]),
      if(connection.message!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(connection.message!)),
    ])),
    const SizedBox(height:12),
    WafeqSampleValidation(controller:connection),
    const SizedBox(height:12),
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.shield_outlined,color:ErpStyle.brand,size:30),
        Text('E-invoicing readiness',style:Theme.of(context).textTheme.titleLarge),
        const Chip(label:Text('Read-only preparation')),
      ]),
      const SizedBox(height:8),
      const Text('Wafeq is our first sandbox provider. No invoice data is sent outside the ERP by this readiness module.'),
      const SizedBox(height:12),
      const Text('Production submission is disabled.'),
    ])),
    const SizedBox(height:16),
    panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,runSpacing:8,children:[
        Text('Outgoing invoice readiness',style:Theme.of(context).textTheme.titleLarge),
        OutlinedButton.icon(onPressed:refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh checks')),
      ]),
      const SizedBox(height:8),
      const Text('Review the latest 100 issued documents from the selected company. This is a preliminary data check, not UAE compliance validation or submission history.'),
      const SizedBox(height:12),
      FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,state){
        if(state.connectionState!=ConnectionState.done)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
        if(state.hasError)return const Text('Unable to load issued invoices. Verify company access and retry.');
        final rows=(state.data??[]).where((r)=>r['company_id']==widget.companyId&&r['status']=='issued').map(EInvoiceReadiness.new).toList();
        if(rows.isEmpty)return const Text('No issued invoices found for this company.');
        final needs=rows.where((r)=>r.gaps.isNotEmpty).length;
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Wrap(spacing:8,runSpacing:8,children:[
            Chip(label:Text('${rows.length} reviewed')),
            Chip(label:Text('$needs with data gaps')),
            const Chip(label:Text('All require scope review')),
          ]),
          const SizedBox(height:12),
          for(final row in rows)ExpansionTile(
            key:ValueKey(row.invoice['id']),
            title:Text('${row.number}  •  ${row.buyerName}'),
            subtitle:Text('${row.taxInvoice?'Tax invoice':'Invoice'} | AED ${docMoney(row.invoice['total_fils'])} | ${row.gaps.isEmpty?'Basic checks passed':'Data gaps found'}'),
            childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
            expandedCrossAxisAlignment:CrossAxisAlignment.start,
            children:[
              const Text('Saved invoice data',style:TextStyle(fontWeight:FontWeight.bold)),
              if(row.gaps.isEmpty)const Text('No gaps found in these preliminary checks.'),
              for(final gap in row.gaps)Text('• $gap'),
              const SizedBox(height:12),
              const Text('Required before submission',style:TextStyle(fontWeight:FontWeight.bold)),
              for(final review in row.reviews)Text('• $review'),
            ],
          ),
        ]);
      }),
    ])),
    const SizedBox(height:12),
    panel(const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Other e-invoicing workflows',style:TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
      SizedBox(height:8),
      Text('Incoming supplier invoices and electronic credit notes are future milestones. Sandbox delivery status is shown on the saved sample.'),
    ])),
    ],
  ]));
}
