import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/pdf_export_dialog.dart';
void main(){
  test('Excel and attachment names preserve file extension safely',(){
    expect(exportFilename('Report.xlsx','xlsx'),'Report.xlsx');
    expect(exportFilename('Expenses','xlsx'),'Expenses.xlsx');
    expect(exportFilename('Drawing','png'),'Drawing.png');
    expect(exportFilename('../Report','xlsx'),isNull);
    expect(exportFilename('CON','pdf'),isNull);
  });
}
