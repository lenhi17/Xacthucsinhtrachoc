import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:demo/main.dart';

void main() {
  testWidgets('AnTamApp builds smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const AnTamApp());
    await tester.pump();

    expect(find.text('AnTâm'), findsOneWidget);
  });
}