import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fieldos_mobile/core/theme.dart';
import 'package:fieldos_mobile/core/ui.dart';

void main() {
  testWidgets('tabs on the navy app bar are white, not the on-page navy', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildFieldOsTheme(Brightness.light),
      home: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const AppBarTitle('Sample site: quality, safety and security'),
            bottom: const AppBarTabs(tabs: [Tab(text: 'One'), Tab(text: 'Two')]),
          ),
        ),
      ),
    ));
    Color? colorOf(String label) {
      final ctx = tester.element(find.text(label));
      return DefaultTextStyle.of(ctx).style.color;
    }

    expect(colorOf('One'), Colors.white);
    expect(colorOf('Two'), Colors.white70);
  });
}
