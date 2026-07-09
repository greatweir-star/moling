import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:t04_ink_poc/main.dart';

void main() {
  testWidgets('Ink app renders paper page', (WidgetTester tester) async {
    await tester.pumpWidget(const InkApp());
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
  });

  testWidgets('Drink button disabled when empty', (WidgetTester tester) async {
    await tester.pumpWidget(const InkApp());
    final drinkButton = find.widgetWithIcon(FloatingActionButton, Icons.auto_fix_high);
    expect(drinkButton, findsOneWidget);
    // 没有笔画时，onPressed 为 null，按钮应被禁用。
    final button = tester.widget<FloatingActionButton>(drinkButton);
    expect(button.onPressed, isNull);
  });
}
