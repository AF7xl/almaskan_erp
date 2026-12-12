import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/private_document_viewer.dart';
void main(){
  testWidgets('private image opens inside app with zoom and download controls',(tester)async{
    final bytes=Uint8List.fromList(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aY0kAAAAASUVORK5CYII='));
    await tester.pumpWidget(MaterialApp(home:PrivateDocumentViewer(name:'plan.png',extension:'png',bytes:bytes,mimeType:'image/png')));
    expect(find.text('plan.png'),findsOneWidget);
    expect(find.byTooltip('Download file'),findsOneWidget);
    expect(find.byType(InteractiveViewer),findsOneWidget);
    await tester.tap(find.byTooltip('Zoom in'));await tester.pump();
    await tester.tap(find.byTooltip('Fit to window'));await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
