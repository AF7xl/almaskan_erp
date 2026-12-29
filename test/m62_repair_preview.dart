import 'package:flutter/material.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main() => runApp(MaterialApp(
  theme: buildErpTheme(),
  home: Scaffold(body: Center(child: Card(
    child: Padding(padding: const EdgeInsets.all(24),
      child: Text('Synthetic maintenance preview: ${ErpStyle.radius}')),
  ))),
));
