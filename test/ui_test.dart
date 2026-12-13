import 'package:carcheck/obd/obd_service.dart';
import 'package:carcheck/obd/simulator_transport.dart';
import 'package:carcheck/ui/diagnostics_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('diagnostics screen shows codes from the simulator', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ObdService service;
    await tester.runAsync(() async {
      service = ObdService(
        SimulatorTransport(responseDelay: const Duration(milliseconds: 1)),
      );
      await service.connect();
    });
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: DiagnosticsScreen(service: service),
      ),
    );
    await settle(tester);
    expect(find.text('چراغ چک روشن است'), findsOneWidget);

    await tester.tap(find.text('کدهای خطا'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text('P0420'), findsOneWidget);

    await tester.tap(find.text('داده زنده'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شروع خواندن'));
    await settle(tester);
    expect(find.text('دور موتور'), findsOneWidget);
    await tester.tap(find.text('توقف'));
    await tester.pump();
    await settle(tester);
  });
}

/// Lets the simulator answer: its replies run on timers in both the fake
/// test clock and the real event loop.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
  }
}
