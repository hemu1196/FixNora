import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixnora/core/config/formatters.dart';
import 'package:fixnora/core/widgets/password_input.dart';

void main() {
  test('Integer paise display preserves cents', () {
    expect(money(74901), '₹749.01');
    expect(money(0), '₹0.00');
  });
  testWidgets('Password is hidden and visibility toggle works', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PasswordInput(controller: c, label: 'Password'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'SecretPass123');
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, true);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, false);
    expect(c.text, 'SecretPass123');
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, true);
  });
  testWidgets('Password input remains usable at phone width', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: PasswordInput(
              controller: TextEditingController(),
              label: 'Confirm password',
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Show password'), findsOneWidget);
  });
}
