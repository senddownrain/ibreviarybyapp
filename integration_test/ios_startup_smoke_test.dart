import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mybrev_flutter/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS startup reaches the app shell', (tester) async {
    expect(const bool.fromEnvironment('PRIEST_USE_EMULATORS'), isTrue);
    app.main();

    final dock = find.byKey(const Key('app-dock-full'));
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (dock.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(dock, findsOneWidget);
  });
}
