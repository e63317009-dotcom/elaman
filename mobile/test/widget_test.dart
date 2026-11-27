import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarttrip_mobile/main.dart';
import 'package:smarttrip_mobile/core/app_router.dart';

void main() {
  setUp(() {
    AppRouter.configure(
      routes: <String, WidgetBuilder>{
        AppRoutes.splash: (_) => const SplashScreen(),
        AppRoutes.home: (_) =>
            const Scaffold(body: Center(child: Text('Home'))),
      },
    );
  });

  testWidgets('SmartTrip Ethiopia splash screen displays its branding', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SmartTripApp());

    expect(find.text('SmartTrip Ethiopia'), findsOneWidget);
    expect(find.text('Your journey, smarter and simpler.'), findsOneWidget);
    expect(find.text('Preparing your journey...'), findsOneWidget);
    expect(find.text('EXPLORE ETHIOPIA WITH CONFIDENCE'), findsOneWidget);
    expect(find.byIcon(Icons.directions_bus_rounded), findsOneWidget);

    // Remove the app before the splash timer can trigger navigation.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1600));
  });
}
