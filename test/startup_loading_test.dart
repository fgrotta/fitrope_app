import 'dart:async';
import 'package:fitrope_app/main.dart';
import 'package:fitrope_app/pages/welcome/splash_screen.dart';
import 'package:fitrope_app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final verified in [true, false, null]) {
    testWidgets('single initial redirect after logo for session $verified',
        (tester) async {
      final original = Map.of(routes);
      addTearDown(() {
        routes
          ..clear()
          ..addAll(original);
      });
      final opened = <String>[];
      routes[SPLASH_ROUTE] =
          (_) => SplashScreen(sessionVerified: () async => verified);
      for (final route in [WELCOME_ROUTE, PROTECTED_ROUTE]) {
        routes[route] = (_) {
          opened.add(route);
          return Text(route);
        };
      }
      await tester.pumpWidget(const MyApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(opened, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(opened, isNotEmpty);
      await tester.pumpAndSettle();
      expect(opened, [verified == true ? PROTECTED_ROUTE : WELCOME_ROUTE]);
      expect(appNavigatorKey.currentState!.canPop(), isFalse);
    });
  }
  testWidgets('waits for late auth and never redirects after disposal',
      (tester) async {
    final auth = Completer<bool?>();
    await tester.pumpWidget(MaterialApp(
        home: SplashScreen(sessionVerified: () => auth.future),
        routes: {PROTECTED_ROUTE: (_) => const Text('Ready')}));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    auth.complete(true);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
