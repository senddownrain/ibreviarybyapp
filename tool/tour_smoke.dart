// Isolated visual smoke of the product tour: the real TourHost, dock and «⋯»
// button, in-memory storage, no Firebase.
//
//   flutter build web -t tool/tour_smoke.dart
//
// Query: ?step=0 (invitation) or 1…6 (that step alone), &theme=dark, &scale=2,
// &width=320.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/discovery/discovery.dart';
import 'package:mybrev_flutter/discovery/tour/tour_host.dart';
import 'package:mybrev_flutter/discovery/tour/tour_steps.dart';
import 'package:mybrev_flutter/main.dart' show buildAppTheme;
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/theme/app_theme.dart';
import 'package:mybrev_flutter/theme/app_theme_preference.dart';
import 'package:mybrev_flutter/widgets/app_navigation_dock.dart';
import 'package:mybrev_flutter/widgets/app_overflow_menu.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';
import 'package:mybrev_flutter/widgets/data_loading_notice.dart';

void main() => runApp(
  ProviderScope(
    overrides: [
      tourEnabledProvider.overrideWithValue(true),
      discoveryStorageProvider.overrideWithValue(MemoryDiscoveryStorage()),
    ],
    child: const _SmokeApp(),
  ),
);

class _Shell extends ChangeNotifier implements TourShell {
  @override
  AppBranch branch = AppBranch.hours;

  @override
  Listenable get changes => this;

  @override
  bool get atBranchRoot => true;

  @override
  bool get dockVisible => true;

  @override
  void selectBranch(AppBranch next) {
    branch = next;
    notifyListeners();
  }
}

class _SmokeApp extends ConsumerStatefulWidget {
  const _SmokeApp();

  @override
  ConsumerState<_SmokeApp> createState() => _SmokeAppState();
}

class _SmokeAppState extends ConsumerState<_SmokeApp> {
  final _shell = _Shell();
  final _page = GlobalKey();
  final _query = Uri.base.queryParameters;

  late bool _loading;

  int get _step => int.tryParse(_query['step'] ?? '') ?? 0;

  @override
  void initState() {
    super.initState();
    final delay = int.tryParse(_query['loading'] ?? '') ?? 0;
    _loading = delay > 0;
    if (_loading) {
      Future<void>.delayed(Duration(milliseconds: delay), () {
        if (mounted) setState(() => _loading = false);
      });
    }
    if (_step > 0) _open();
  }

  Future<void> _open() async {
    await ref.read(discoveryRepositoryProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted) ref.read(tourRequestProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    final dark = _query['theme'] == 'dark';
    const preference = AppThemePreference.system;
    final schemes = AppPalette.schemesFor(preference);
    final width = double.tryParse(_query['width'] ?? '');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(
        dark ? schemes.darkTheme : schemes.theme,
        preference: preference,
      ),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final size = Size(width ?? media.size.width, media.size.height);
        return Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
              data: media.copyWith(
                size: size,
                textScaler: TextScaler.linear(
                  double.tryParse(_query['scale'] ?? '') ?? 1,
                ),
              ),
              child: child!,
            ),
          ),
        );
      },
      home: KeyedSubtree(
        key: _page,
        child: TourHost(
          shell: _shell,
          // One step at a time: its card reads «1 з 1».
          steps: _step > 0 ? [defaultTourSteps[_step - 1]] : defaultTourSteps,
          child: _loading
              ? const Scaffold(
                  body: Center(
                    child: DataLoadingNotice(label: 'Адкрываем тэксты'),
                  ),
                )
              : _FakeScreens(shell: _shell),
        ),
      ),
    );
  }
}

class _FakeScreens extends StatelessWidget {
  const _FakeScreens({required this.shell});

  final _Shell shell;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shell,
    builder: (context, _) => Scaffold(
      extendBody: true,
      appBar: AppBar(
        actions: [
          if (shell.branch == AppBranch.hours)
            IconButton(
              key: const Key('hours-calendar-action'),
              onPressed: () {},
              icon: const Icon(Icons.calendar_month),
            ),
          const AppOverflowMenu(),
        ],
      ),
      body: Column(
        children: [
          if (shell.branch == AppBranch.hours)
            const ListTile(
              key: Key('hours-hour-laudes'),
              title: Text('Ютрань'),
            ),
          if (shell.branch == AppBranch.readings)
            const ListTile(
              key: Key('readings-alternatives-control'),
              title: Text('Літургічны дзень'),
              trailing: Icon(Icons.edit_outlined),
            ),
        ],
      ),
      bottomNavigationBar: AppNavigationDock(
        activeBranch: shell.branch,
        mode: ReaderChromeMode.full,
        seasonColor: Theme.of(context).colorScheme.primary,
        onSelect: shell.selectBranch,
        onExpand: () {},
      ),
    ),
  );
}
