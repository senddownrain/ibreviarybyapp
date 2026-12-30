// Synthetic native UI states in Chrome. No Firebase, Hive or device storage.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/dev/prayer_formatting_harness.dart';
import 'package:mybrev_flutter/providers/liturgical_provider.dart';
import 'package:mybrev_flutter/providers/local_prayers_provider.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/providers/priest_access_provider.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/screens/prayer_detail_screen.dart';
import 'package:mybrev_flutter/services/priest_access_gateway.dart';
import 'package:mybrev_flutter/services/priest_access_storage.dart';
import 'package:mybrev_flutter/services/protected_catalog_storage.dart';
import 'package:mybrev_flutter/theme/reader.dart';
import 'package:mybrev_flutter/widgets/priest_access_settings_section.dart';

void main() {
  final params = Uri.base.queryParameters;
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('Налады')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const PriestAccessSettingsSection(),
              const Divider(),
              TextButton(
                onPressed: () => context.push('/prayers/prayer/sample'),
                child: const Text('Адкрыць малітву'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/prayers/prayer/:id',
        builder: (_, state) =>
            PrayerDetailScreen(prayerId: state.pathParameters['id']!),
      ),
    ],
  );
  runApp(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FormattingSettings.new),
        liturgicalSeasonColorProvider.overrideWithValue(Colors.indigo),
        localPrayersProvider.overrideWith(FormattingLocals.new),
        prayersContentProvider.overrideWith((ref) async {}),
        protectedCatalogStorageProvider.overrideWithValue(MemoryCatalog()),
        priestAccessStorageProvider.overrideWithValue(_Record()),
        priestAccessGatewayProvider.overrideWithValue(_Offline()),
        priestAccessProvider.overrideWith((ref) {
          final controller = PriestAccessController(
            ref.read(priestAccessGatewayProvider),
            ref.read(priestAccessStorageProvider),
            offlineStorage: ref.read(protectedCatalogStorageProvider),
          );
          controller.initialize();
          return controller;
        }),
      ],
      child: ReaderTypographyScope(
        useSystemFonts: true,
        child: MaterialApp.router(
          routerConfig: router,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: params.containsKey('dark')
                ? Brightness.dark
                : Brightness.light,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                double.tryParse(params['scale'] ?? '') ?? 1,
              ),
            ),
            child: child!,
          ),
        ),
      ),
    ),
  );
}

class MemoryCatalog implements ProtectedCatalogStorage {
  ProtectedCatalogSnapshot? current = ProtectedCatalogSnapshot(
    'device',
    ['priest'],
    '["legacy",null,null,true]',
    PrayerAccessContent(
      {
        'sample': {
          'title': 'Малітва',
          'text': 'У цішыні.\n\n' * 40,
          'priestOnly': true,
        },
      },
      {
        'collection': {
          'name': 'Зборнік',
          'priestOnly': true,
          'comment': {'content': 'Тлумачэнне'},
        },
      },
    ),
  );
  @override
  Future<ProtectedCatalogSnapshot?> read({bool staging = false}) async =>
      staging ? null : current;
  @override
  Future<void> write(
    ProtectedCatalogSnapshot value, {
    bool staging = false,
  }) async {
    if (!staging) current = value;
  }

  @override
  Future<void> delete({bool stagingOnly = false}) async {
    if (!stagingOnly) current = null;
  }
}

class _Offline implements PriestAccessGateway {
  @override
  Future<String?> restoreSession() async => 'device';
  @override
  Future<PriestDeviceGrant?> grant(String uid) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    throw const PriestAccessException('OFFLINE');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Offline');
}

class _Record implements PriestAccessStorage {
  @override
  Future<Map<String, dynamic>> read() async => {'verifiedUid': 'device'};
  @override
  Future<void> write(Map<String, dynamic> data) async {}
}
