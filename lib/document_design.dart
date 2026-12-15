import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';

/// Only tested, bounded presentation settings. No editable coordinates,
/// financial fields, or identity fields are exposed to the designer.
enum DocumentPreset { classic, modern, minimal, corporate, traditional }
enum DocumentLogoAlignment { left, right, center }
enum DocumentTableStyle { filled, ruled, bordered }

class DocumentDesign {
  const DocumentDesign._(this.preset,this.accentHex,this.logoAlignment,this.tableStyle,this.accentTitle,{this.letterheadPath});
  final DocumentPreset preset;
  final int accentHex;
  final DocumentLogoAlignment logoAlignment;
  final DocumentTableStyle tableStyle;
  final bool accentTitle;
  final String? letterheadPath;
  static const classic=DocumentDesign._(DocumentPreset.classic,0xC52527,DocumentLogoAlignment.left,DocumentTableStyle.filled,false);
  static const modern=DocumentDesign._(DocumentPreset.modern,0x214F79,DocumentLogoAlignment.right,DocumentTableStyle.filled,true);
  static const minimal=DocumentDesign._(DocumentPreset.minimal,0x333333,DocumentLogoAlignment.left,DocumentTableStyle.ruled,true);
  static const corporate=DocumentDesign._(DocumentPreset.corporate,0x23594B,DocumentLogoAlignment.left,DocumentTableStyle.bordered,true);
  static const traditional=DocumentDesign._(DocumentPreset.traditional,0x694927,DocumentLogoAlignment.center,DocumentTableStyle.bordered,true);
  static const presets=[classic,modern,minimal,corporate,traditional];
  static const palette=<String,int>{
    'Red':0xC52527,
    'Maroon':0x812C39,
    'Burgundy':0x701D45,
    'Navy':0x214F79,
    'Royal blue':0x2448AD,
    'Indigo':0x4338A1,
    'Slate blue':0x3F5670,
    'Forest green':0x23594B,
    'Emerald':0x08754D,
    'Teal':0x087276,
    'Olive':0x536127,
    'Charcoal':0x333333,
    'Black':0x151515,
    'Slate':0x475569,
    'Brown':0x694927,
    'Bronze':0x8B552C,
    'Rust':0xA03B20,
    'Purple':0x71368A,
    'Plum':0x613957,
    'Deep pink':0xA22960,
  };
  /// The permitted brand colour must be dark enough for white header text.
  static bool validAccent(int hex){
    if(hex<0||hex>0xFFFFFF)return false;
    return Color(0xFF000000|hex).computeLuminance()<=0.1833;
  }
  DocumentDesign withAccent(int hex){
    if(!validAccent(hex))throw ArgumentError('Choose a darker brand colour for readable PDF text.');
    return DocumentDesign._(preset,hex,logoAlignment,tableStyle,accentTitle,letterheadPath:letterheadPath);
  }
  Color get accent=>Color(0xFF000000|accentHex);
  PdfColor get pdfAccent=>PdfColor.fromHex(accentHex.toRadixString(16).padLeft(6,'0'));
  bool get filled=>tableStyle==DocumentTableStyle.filled;
  bool get bordered=>tableStyle==DocumentTableStyle.bordered;
  Map<String,Object> toSnapshot()=>{'version':1,'preset':preset.name,'accent':accentHex,if(letterheadPath!=null)'letterhead_path':letterheadPath!};
  /// Future snapshot readers must never infer a style from current settings.
  /// Unknown versions and invalid values keep the legacy layout.
  static DocumentDesign fromSnapshot(Object? data){
    if(data is! Map||data['version']!=1)return classic;
    final matched=presets.where((p)=>p.preset.name==data['preset']);
    if(matched.isEmpty)return classic;
    final hex=data['accent'];
    if(hex is! int||!validAccent(hex))return classic;
    final base=matched.first.withAccent(hex);
    final path=data['letterhead_path'];
    return DocumentDesign._(base.preset,base.accentHex,base.logoAlignment,base.tableStyle,base.accentTitle,letterheadPath:path is String?path:null);
  }
}
