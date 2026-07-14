import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moling_app/main.dart';
import 'package:moling_app/presentation/paper_screen.dart';

void main() {
  testWidgets('App shows paper screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: MolingApp()));
    expect(find.byType(PaperScreen), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
