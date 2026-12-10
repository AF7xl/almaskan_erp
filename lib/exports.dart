import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'pdf_export_dialog.dart';
import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:pdf/widgets.dart' as pw;
import 'demo_data.dart';

List<int> expenseWorkbook(DemoData data, String start, String end) {
  final book = Excel.createExcel();
  for (final category in ['Admin', 'Material']) {
    final sheet = book['$category expenses'];
    sheet.appendRow([TextCellValue('DEMO ONLY - review before VAT submission')]);
    sheet.appendRow([TextCellValue('Period'), TextCellValue(start), TextCellValue(end)]);
    sheet.appendRow(['Date','Description','Project','Supplier','Supplier TRN','Invoice reference','Net AED','VAT AED','Gross AED','VAT marked recoverable AED'].map(TextCellValue.new).toList());
    for (final c in data.costs.where((c) => c.category == category && c.date.compareTo(start) >= 0 && c.date.compareTo(end) <= 0)) {
      sheet.appendRow([TextCellValue(c.date), TextCellValue(c.title), TextCellValue(data.jobName(c.jobId)),
        TextCellValue(c.supplier), TextCellValue(c.trn), TextCellValue(c.reference),
        DoubleCellValue(c.net / 100), DoubleCellValue(c.vat / 100), DoubleCellValue(c.gross / 100),
        DoubleCellValue(c.recoverable ? c.vat / 100 : 0)]);
    }
  }
  book.delete('Sheet1');
  final bytes = book.encode();
  if (bytes == null) throw StateError('Unable to encode Excel workbook');
  return bytes;
}

Future<void> saveExpenses(DemoData data, String start, String end) async {
  await FileSaver.instance.saveFile(name: 'DEMO-expenses-$start-to-$end',
    bytes: Uint8List.fromList(expenseWorkbook(data,start,end)), fileExtension: 'xlsx',
    mimeType: MimeType.custom, customMimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
}
Future<void> saveStatement(BuildContext context,DemoData data, Client client) async {
  final ids = data.jobs.where((j) => j.clientId == client.id).map((j) => j.id).toSet();
  final invoices = data.docs.where((d) => ids.contains(d.jobId) && d.kind == DocKind.taxInvoice && d.status == 'Issued');
  final receipts = data.receipts.where((r) => ids.contains(r.jobId));
  final billed = invoices.fold<int>(0,(s,d) => s+d.total);
  final received = receipts.fold<int>(0,(s,r) => s+r.amount);
  final pdf = pw.Document();
  pdf.addPage(pw.MultiPage(build: (context) => [
    pw.Text('AL MASKAN - DEMO STATEMENT OF ACCOUNT', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
    pw.Text('Sample only - not valid for issue. All demo records.'),
    pw.SizedBox(height: 12), pw.Text(client.name),
    pw.SizedBox(height: 12), pw.Text('Issued invoices (including VAT)'),
    for (final d in invoices) pw.Text('${d.id} | ${data.jobName(d.jobId)} | ${aed(d.total)}'),
    pw.SizedBox(height: 12), pw.Text('Receipts'),
    for (final r in receipts) pw.Text('${r.id} | ${r.invoiceId} | ${aed(r.amount)}'),
    pw.SizedBox(height: 12), pw.Text('Total billed: ${aed(billed)}'),
    pw.Text('Total received: ${aed(received)}'),
    pw.Text('Outstanding: ${aed(billed-received)}'),
  ]));
  final bytes=await pdf.save();
  if(!context.mounted)return;
  await showPdfExport(context,'DEMO-statement-${client.id}',bytes);
}
