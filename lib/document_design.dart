import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';

/// Only tested, bounded presentation settings. No editable coordinates,
/// financial fields, or identity fields are exposed to the designer.
enum DocumentPreset { classic, modern, minimal, corporate, traditional }
enum DocumentLogoAlignment { left, right, center }
enum DocumentTableStyle { filled, ruled, bordered }

class DocumentDesign {
  const DocumentDesign._(this.preset,this.accentHex,this.logoAlignment,this.tableStyle,this.accentTitle);
  final DocumentPreset preset;
  final int accentHex;
  final DocumentLogoAlignment logoAlignment;
  final DocumentTableStyle tableStyle;
  final bool accentTitle;
  static const classic=DocumentDesign._(DocumentPreset.classic,0xC52527,DocumentLogoAlignment.left,DocumentTableStyle.filled,false);
  static const modern=DocumentDesign._(DocumentPreset.modern,0x214F79,DocumentLogoAlignment.right,DocumentTableStyle.filled,true);
  static const minimal=DocumentDesign._(DocumentPreset.minimal,0x333333,DocumentLogoAlignment.left,DocumentTableStyle.ruled,true);
  static const corporate=DocumentDesign._(DocumentPreset.corporate,0x23594B,DocumentLogoAlignment.left,DocumentTableStyle.bordered,true);
  static const traditional=DocumentDesign._(DocumentPreset.traditional,0x694927,DocumentLogoAlignment.center,DocumentTableStyle.bordered,true);
  static const presets=[classic,modern,minimal,corporate,traditional];
  /// The permitted brand colour must be dark enough for white header text.
  static bool validAccent(int hex){
    if(hex<0||hex>0xFFFFFF)return false;
    return Color(0xFF000000|hex).computeLuminance()<=0.1833;
  }
  DocumentDesign withAccent(int hex){
    if(!validAccent(hex))throw ArgumentError('Choose a darker brand colour for readable PDF text.');
    return DocumentDesign._(preset,hex,logoAlignment,tableStyle,accentTitle);
  }
  Color get accent=>Color(0xFF000000|accentHex);
  PdfColor get pdfAccent=>PdfColor.fromHex(accentHex.toRadixString(16).padLeft(6,'0'));
  bool get filled=>tableStyle==DocumentTableStyle.filled;
  bool get bordered=>tableStyle==DocumentTableStyle.bordered;
  Map<String,Object> toSnapshot()=>{'version':1,'preset':preset.name,'accent':accentHex};
  /// Future snapshot readers must never infer a style from current settings.
  /// Unknown versions and invalid values keep the legacy layout.
  static DocumentDesign fromSnapshot(Object? data){
    if(data is! Map||data['version']!=1)return classic;
    final matched=presets.where((p)=>p.preset.name==data['preset']);
    if(matched.isEmpty)return classic;
    final hex=data['accent'];
    if(hex is! int||!validAccent(hex))return classic;
    return matched.first.withAccent(hex);
  }
}
