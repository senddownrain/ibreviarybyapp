// B9 (FL-05): the launch notice really appears over the first screen, also
// when that screen comes from the router.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/widgets/storage_notice_host.dart';

void main() {
  Widget app(String? notice) => MaterialApp.router(
    routerConfig: GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('first screen')),
        ),
      ],
    ),
    builder: (context, child) =>
        StorageNoticeHost(notice: notice, child: child!),
  );

  testWidgets('shown once when something happened', (tester) async {
    await tester.pumpWidget(app('NOTICE'));
    await tester.pumpAndSettle();
    expect(find.text('first screen'), findsOneWidget);
    expect(find.text('NOTICE'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('NOTICE'), findsNothing);
  });

  testWidgets('silent on a healthy launch', (tester) async {
    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
