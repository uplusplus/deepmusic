import 'package:deepmusic/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settlePastSplash(WidgetTester tester) async {
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('register, navigate core user areas, and log out', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const ProviderScope(
        child: DeepMusicApp(),
      ),
    );
    await settlePastSplash(tester);

    expect(find.text('DeepMusic'), findsWidgets);
    expect(find.text('Sign up'), findsOneWidget);

    await tapAndSettle(tester, find.text('Sign up'));

    final unique = DateTime.now().millisecondsSinceEpoch;
    final email = 'flutter-e2e-$unique@example.com';

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Choose a nickname'),
      'Flutter E2E',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'your@email.com'),
      email,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'At least 6 characters'),
      'Password123',
    );

    await tapAndSettle(tester, find.byType(ElevatedButton).first);

    expect(find.text('Quick Start'), findsOneWidget);
    expect(find.text('Score Library'), findsWidgets);
    expect(find.text('Recent Practice'), findsOneWidget);

    await tapAndSettle(tester, find.text('Connect Piano'));
    expect(find.text('Disconnected'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsWidgets);
    expect(
      find.text(
        'Make sure the digital piano is powered on and Bluetooth or USB OTG is connected.',
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.text('Score Library').first);
    expect(find.text('Score Library'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.byIcon(Icons.history).first);
    expect(find.text('No practice records yet'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.byIcon(Icons.trending_up).first);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(find.text('Best Score'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.text('Scores').last);
    expect(find.text('Score Library'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();
    expect(find.text('Flutter E2E'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);

    await tapAndSettle(tester, find.widgetWithText(OutlinedButton, 'Log out'));
    expect(find.text('Log out of the current account?'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(TextButton, 'Log out'));

    expect(find.text('Sign up'), findsOneWidget);
  });
}
