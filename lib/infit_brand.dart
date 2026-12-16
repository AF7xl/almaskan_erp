import 'package:flutter/material.dart';

/// Product branding only. Customer-issued documents retain their own identity.
abstract final class InfitBrand {
  static const name='InfitBooks';
  static const forest=Color(0xFF102D27);
  static const green=Color(0xFF126A4B);
  static const lime=Color(0xFFC5F49C);
  static const paper=Color(0xFFF6F8F4);
  static const ink=Color(0xFF172B24);
  static const muted=Color(0xFF52655D);
  static const line=Color(0xFFDCE5DD);
}

/// Crisp scalable interpretation of the approved two-piece slanted i symbol.
class InfitMark extends StatelessWidget {
  const InfitMark({super.key,this.size=34,this.dark=false});
  final double size;
  final bool dark;
  @override
  Widget build(BuildContext context)=>SizedBox(width:size,height:size,child:CustomPaint(painter:_MarkPainter(dark)));
}
class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas,Size size){
    canvas.save();
    canvas.scale(size.width/64,size.height/64);
    final stem=Path()..moveTo(8,59)..lineTo(19,29)
      ..quadraticBezierTo(22,22,30,22)..lineTo(46,22)
      ..lineTo(35,52)..quadraticBezierTo(32,59,24,59)..close();
    final dot=Path()..moveTo(24,17)..lineTo(28,8)
      ..quadraticBezierTo(30,3,36,3)..lineTo(56,3)
      ..lineTo(52,12)..quadraticBezierTo(50,17,44,17)..close();
    canvas.drawPath(stem,Paint()..color=dark?Colors.white:InfitBrand.forest);
    canvas.drawPath(dot,Paint()..color=dark?InfitBrand.lime:const Color(0xFF78B923));
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate)=>oldDelegate.dark!=dark;
}
class InfitWordmark extends StatelessWidget {
  const InfitWordmark({super.key,this.dark=false,this.size=25});
  final bool dark;
  final double size;
  @override
  Widget build(BuildContext context)=>FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Row(mainAxisSize:MainAxisSize.min,children:[
    InfitMark(size:size*1.3,dark:dark),const SizedBox(width:6),
    Text.rich(TextSpan(text:'infit',style:TextStyle(fontFamily:'PlusJakartaSans',fontSize:size,fontWeight:FontWeight.w900,letterSpacing:-1.1,color:dark?Colors.white:InfitBrand.forest),
      children:[TextSpan(text:'books',style:TextStyle(color:dark?InfitBrand.lime:InfitBrand.green))])),
  ]));
}
