import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixnora/main.dart';
import 'package:fixnora/core/security/validators.dart';
import 'package:fixnora/core/config/formatters.dart';
import 'package:fixnora/models/profile.dart';

void main() {
  test(
    'Registration validation rejects malformed identity and weak passwords',
    () {
      expect(Validators.email('wrong'), isNotNull);
      expect(Validators.email('a@example.com'), isNull);
      expect(Validators.mobile('1234567890'), isNotNull);
      expect(Validators.mobile('9876543210'), isNull);
      for (final password in [
        'short',
        'alllowercase123!',
        'UPPERCASE123!',
        'NoDigitsHere!',
        'NoSymbols123',
      ]) {
        expect(Validators.password(password), isNotNull);
      }
      expect(Validators.password('GoodPass!234'), isNull);
    },
  );
  test('Roles are exactly the three permitted application roles', () {
    expect(AppRole.values.map((v) => v.name), [
      'customer',
      'technician',
      'admin',
    ]);
    expect(
      () => Profile({
        'id': 'x',
        'full_name': 'Test',
        'mobile': '9876543210',
        'role': 'business_admin',
        'suspended': false,
      }),
      throwsArgumentError,
    );
  });
  test('Currency and IST rendering are independent of device time zone', () {
    expect(money(74901), '₹749.01');
    expect(indianTime('2026-11-30T20:00:00Z'), '01/12/2026 01:30 IST');
  });
  testWidgets(
    'Missing cloud configuration fails closed without local backend login',
    (tester) async {
      await tester.pumpWidget(const FixNora());
      expect(
        find.textContaining('cloud configuration is missing'),
        findsOneWidget,
      );
      expect(find.text('Sign in'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    },
  );
}
