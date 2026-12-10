import 'package:flutter/material.dart';

/// Shared visual language. Keep financial/business logic outside this layer.
abstract final class ErpStyle {
  static const brand = Color(0xFF651E30);
  static const sidebar = Color(0xFF321822);
  static const selected = Color(0xFF75364A);
  static const canvas = Color(0xFFF5F6F8);
  static const ink = Color(0xFF27232A);
  static const muted = Color(0xFF706B76);
  static const line = Color(0xFFE3E1E6);
  static const radius = 14.0;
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
    primary:ErpStyle.brand,onPrimary:Colors.white,
    surface:Colors.white,onSurface:ErpStyle.ink,onSurfaceVariant:ErpStyle.muted,
    outline:ErpStyle.line,outlineVariant:ErpStyle.line,
    surfaceContainerLowest:Colors.white,surfaceContainerLow:const Color(0xFFF9F8FA),
    surfaceContainer:const Color(0xFFF1F0F3),
  );
  final base=ThemeData(useMaterial3:true,fontFamily:'Lato',colorScheme:scheme,scaffoldBackgroundColor:ErpStyle.canvas);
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
    ),
    dividerColor:ErpStyle.line,
    dividerTheme:const DividerThemeData(color:ErpStyle.line,thickness:1,space:1),
    cardTheme:CardThemeData(color:Colors.white,surfaceTintColor:Colors.transparent,elevation:0,margin:const EdgeInsets.symmetric(vertical:6),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(ErpStyle.radius),side:const BorderSide(color:ErpStyle.line))),
    dialogTheme:DialogThemeData(backgroundColor:Colors.white,surfaceTintColor:Colors.transparent,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)),titleTextStyle:const TextStyle(fontSize:21,fontWeight:FontWeight.w700,color:ErpStyle.ink)),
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
      textStyle:const TextStyle(fontSize:14,fontWeight:FontWeight.w700))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      minimumSize:const Size(44,42),padding:const EdgeInsets.symmetric(horizontal:15,vertical:10),shape:buttonShape,side:const BorderSide(color:ErpStyle.line))),
    textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(
      minimumSize:const Size(40,40),padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),shape:buttonShape)),
    listTileTheme:const ListTileThemeData(contentPadding:EdgeInsets.symmetric(horizontal:16,vertical:4),minVerticalPadding:10),
    dataTableTheme:const DataTableThemeData(
      headingRowColor:WidgetStatePropertyAll(Color(0xFFF4F3F6)),
      headingTextStyle:TextStyle(color:ErpStyle.muted,fontWeight:FontWeight.w700,fontSize:12),
      dataTextStyle:TextStyle(color:ErpStyle.ink,fontSize:14),
      headingRowHeight:48,dataRowMinHeight:54,dataRowMaxHeight:96,
      horizontalMargin:20,columnSpacing:28,dividerThickness:1,
    ),
    chipTheme:base.chipTheme.copyWith(
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(9)),
      side:const BorderSide(color:ErpStyle.line),
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
      selectedColor:const Color(0xFFF3E5EA),
      labelStyle:const TextStyle(fontSize:13,fontWeight:FontWeight.w700,color:ErpStyle.ink),
    ),
    scrollbarTheme:const ScrollbarThemeData(radius:Radius.circular(8),thickness:WidgetStatePropertyAll(7)),
  );
}
