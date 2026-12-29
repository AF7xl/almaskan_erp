import 'package:flutter/material.dart';
import 'infit_brand.dart';

/// Shared visual language. Keep financial/business logic outside this layer.
abstract final class ErpStyle {
  static const brand = InfitBrand.green;
  static const sidebar = Color(0xFF102B36);
  static const navy = Color(0xFF183E4B);
  static const selected = Color(0xFF285463);
  static const canvas = Color(0xFFF3F6F9);
  static const mint = Color(0xFFD9F2DE);
  static const cool = Color(0xFFEAF1EF);
  static const banner = LinearGradient(colors:[sidebar,navy,Color(0xFF20594F)],
    begin:Alignment.topLeft,end:Alignment.bottomRight);
  static const ink = InfitBrand.ink;
  static const muted = InfitBrand.muted;
  static const line = Color(0xFFDDE5E3);
  static const radius = 12.0;
  static const pageWidth = 1680.0;
  static const sidebarWidth = 244.0;
  static const railWidth = 76.0;
  static const desktopBreakpoint = 960.0;
  static const s8 = 8.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s24 = 24.0;
  static const s32 = 32.0;
}

ThemeData buildErpTheme(){
  final scheme=ColorScheme.fromSeed(seedColor:ErpStyle.brand).copyWith(
    primary:ErpStyle.brand,onPrimary:Colors.white,secondary:ErpStyle.navy,secondaryContainer:ErpStyle.mint,onSecondaryContainer:ErpStyle.ink,
    surface:Colors.white,onSurface:ErpStyle.ink,onSurfaceVariant:ErpStyle.muted,
    outline:ErpStyle.line,outlineVariant:ErpStyle.line,
    surfaceContainerLowest:Colors.white,surfaceContainerLow:const Color(0xFFF7FAF9),
    surfaceContainer:ErpStyle.cool,
  );
  final base=ThemeData(useMaterial3:true,fontFamily:'PlusJakartaSans',colorScheme:scheme,scaffoldBackgroundColor:ErpStyle.canvas);
  const border=OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(10)),borderSide:BorderSide(color:ErpStyle.line));
  final buttonShape=RoundedRectangleBorder(borderRadius:BorderRadius.circular(10));
  return base.copyWith(
    textTheme:base.textTheme.copyWith(
      headlineLarge:const TextStyle(fontSize:30,fontWeight:FontWeight.w800,letterSpacing:-0.7,color:ErpStyle.ink),
      headlineMedium:const TextStyle(fontSize:25,fontWeight:FontWeight.w700,letterSpacing:-0.4,color:ErpStyle.ink),
      headlineSmall:const TextStyle(fontSize:22,fontWeight:FontWeight.w700,color:ErpStyle.ink),
      titleLarge:const TextStyle(fontSize:19,fontWeight:FontWeight.w700,color:ErpStyle.ink),
      titleMedium:const TextStyle(fontSize:16,fontWeight:FontWeight.w700,color:ErpStyle.ink),
      bodyLarge:const TextStyle(fontSize:15,height:1.45,color:ErpStyle.ink),
      bodyMedium:const TextStyle(fontSize:14,height:1.4,color:ErpStyle.ink),
      bodySmall:const TextStyle(fontSize:12,height:1.4,color:ErpStyle.muted),
      labelLarge:const TextStyle(fontSize:14,fontWeight:FontWeight.w700),
    ).apply(fontFamily:'PlusJakartaSans'),
    dividerColor:ErpStyle.line,
    dividerTheme:const DividerThemeData(color:ErpStyle.line,thickness:1,space:1),
    cardTheme:CardThemeData(color:Colors.white,surfaceTintColor:Colors.transparent,elevation:0,margin:const EdgeInsets.symmetric(vertical:6),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(ErpStyle.radius),side:const BorderSide(color:ErpStyle.line))),
    dialogTheme:DialogThemeData(backgroundColor:Colors.white,surfaceTintColor:Colors.transparent,
      elevation:12,shadowColor:const Color(0x29102D27),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),side:const BorderSide(color:ErpStyle.line)),
      titleTextStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:20,fontWeight:FontWeight.w700,color:ErpStyle.ink,letterSpacing:-.4),
      contentTextStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:14,height:1.55,color:ErpStyle.ink),
      actionsPadding:const EdgeInsets.fromLTRB(20,8,20,20)),
    snackBarTheme:SnackBarThemeData(backgroundColor:ErpStyle.sidebar,contentTextStyle:const TextStyle(fontFamily:'PlusJakartaSans',color:Colors.white,fontSize:13,height:1.4),
      behavior:SnackBarBehavior.floating,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(9)),elevation:6),
    popupMenuTheme:PopupMenuThemeData(color:Colors.white,surfaceTintColor:Colors.transparent,elevation:8,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(9),side:const BorderSide(color:ErpStyle.line)),
      textStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:13,color:ErpStyle.ink)),
    dropdownMenuTheme:DropdownMenuThemeData(
      menuStyle:MenuStyle(backgroundColor:const WidgetStatePropertyAll(Colors.white),
        surfaceTintColor:const WidgetStatePropertyAll(Colors.transparent),
        elevation:const WidgetStatePropertyAll(6),
        shape:WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius:BorderRadius.circular(10),side:const BorderSide(color:ErpStyle.line)))),
      textStyle:const TextStyle(fontSize:14,fontWeight:FontWeight.w600,color:ErpStyle.ink),
      inputDecorationTheme:const InputDecorationTheme(filled:true,fillColor:Colors.white,border:border,enabledBorder:border),
    ),
    bottomSheetTheme:const BottomSheetThemeData(backgroundColor:Colors.white,surfaceTintColor:Colors.transparent,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(16)))),
    tooltipTheme:TooltipThemeData(decoration:BoxDecoration(color:ErpStyle.sidebar,borderRadius:BorderRadius.circular(6)),
      textStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:12,color:Colors.white)),
    appBarTheme:const AppBarTheme(backgroundColor:Colors.white,foregroundColor:ErpStyle.ink,surfaceTintColor:Colors.transparent,elevation:0),
    inputDecorationTheme:const InputDecorationTheme(
      filled:true,fillColor:Colors.white,
      contentPadding:EdgeInsets.symmetric(horizontal:14,vertical:15),
      labelStyle:TextStyle(color:ErpStyle.muted,fontSize:13),
      border:border,enabledBorder:border,
      focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(10)),borderSide:BorderSide(color:ErpStyle.brand,width:1.6)),
    ),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      minimumSize:const Size(48,44),padding:const EdgeInsets.symmetric(horizontal:18,vertical:12),shape:buttonShape,
      textStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:14,fontWeight:FontWeight.w700))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      minimumSize:const Size(44,42),padding:const EdgeInsets.symmetric(horizontal:15,vertical:10),shape:buttonShape,side:const BorderSide(color:ErpStyle.line))),
    textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(
      minimumSize:const Size(40,40),padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),shape:buttonShape)),
    listTileTheme:const ListTileThemeData(contentPadding:EdgeInsets.symmetric(horizontal:16,vertical:4),minVerticalPadding:10),
    dataTableTheme:const DataTableThemeData(
      headingRowColor:WidgetStatePropertyAll(ErpStyle.cool),
      headingTextStyle:TextStyle(fontFamily:'PlusJakartaSans',color:ErpStyle.muted,fontWeight:FontWeight.w700,fontSize:12),
      dataTextStyle:TextStyle(fontFamily:'PlusJakartaSans',color:ErpStyle.ink,fontSize:14),
      headingRowHeight:48,dataRowMinHeight:54,dataRowMaxHeight:96,
      horizontalMargin:20,columnSpacing:28,dividerThickness:1,
    ),
    chipTheme:base.chipTheme.copyWith(
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(9)),
      side:const BorderSide(color:ErpStyle.line),
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
      selectedColor:ErpStyle.mint,
      labelStyle:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:13,fontWeight:FontWeight.w700,color:ErpStyle.ink),
    ),
    scrollbarTheme:const ScrollbarThemeData(radius:Radius.circular(8),thickness:WidgetStatePropertyAll(7)),
  );
}

/// A consistent, responsive page introduction. No financial state is inferred.
class ErpPageBanner extends StatelessWidget {
  const ErpPageBanner({super.key,required this.title,required this.description,this.detail,this.icon});
  final String title,description;
  final Widget? detail;
  final IconData? icon;
  @override
  Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(gradient:ErpStyle.banner,borderRadius:BorderRadius.circular(ErpStyle.radius)),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:Colors.white,letterSpacing:-.6)),
        const SizedBox(height:7),
        Text(description,style:const TextStyle(fontSize:13,height:1.4,color:Color(0xFFD7E6E4))),
        if(detail!=null)...[const SizedBox(height:8),detail!],
      ])),
      if(icon!=null)...[const SizedBox(width:12),Container(width:42,height:42,
        decoration:BoxDecoration(color:const Color(0x22FFFFFF),borderRadius:BorderRadius.circular(12)),
        child:Icon(icon,color:InfitBrand.lime,size:22))],
    ]),
  );
}

