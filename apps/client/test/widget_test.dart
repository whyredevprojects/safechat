import 'package:flutter_test/flutter_test.dart';
import 'package:safechat/src/screens/onboarding.dart';
import 'package:flutter/material.dart';

void main() {
  testWidgets('onboarding renders phone entry', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: OnboardingScreen(onLoggedIn: (_) async {})),
    );
    expect(find.text('Verify your phone number'), findsOneWidget);
    expect(find.text('Send code'), findsOneWidget);
  });
}
