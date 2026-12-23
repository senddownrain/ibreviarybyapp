import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:mybrev_flutter/discovery/discovery_context.dart';
import 'package:mybrev_flutter/discovery/discovery_providers.dart';
import 'package:mybrev_flutter/discovery/discovery_state.dart';
import 'package:mybrev_flutter/discovery/tour/tour_anchor_finder.dart';
import 'package:mybrev_flutter/discovery/tour/tour_host.dart';
import 'package:mybrev_flutter/review/app_review_controller.dart';

/// Section roots that are menus: the calm screens where a system sheet is
/// least intrusive. `/readings` and `/bible` show the text itself, so they
/// count as reading.
const Set<String> kReviewRootPaths = {'/hours', '/prayers'};

/// Counts a day of use on start and on every return to the app and, after the person comes back from a text
/// to a section root and the screen stays still for [idle], asks the
/// controller for the system review sheet. All timing is here; the numbers
/// are in `AppReviewPolicy`.
class AppReviewHost extends ConsumerStatefulWidget {
  const AppReviewHost({
    super.key,
    required this.child,
    this.idle = const Duration(seconds: 4),
  });

  final Widget child;
  final Duration idle;

  @override
  ConsumerState<AppReviewHost> createState() => _AppReviewHostState();
}

class _AppReviewHostState extends ConsumerState<AppReviewHost>
    with WidgetsBindingObserver {
  GoRouter? _router;
  Timer? _timer;
  bool _leftRoot = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _recordUse();
  }

  /// A session that stays in memory for days still counts each of them.
  void _recordUse() => unawaited(
    ref.read(appReviewControllerProvider).recordUse().catchError((Object e) {
      debugPrint('[Review] use not recorded: $e');
    }),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _recordUse();
    } else {
      _timer?.cancel();
    }
  }

  /// The idle time is counted from the last touch or scroll.
  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent || event is PointerScrollEvent) {
      _timer?.cancel();
    }
    if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerScrollEvent) {
      _arm();
    }
  }

  void _arm() {
    _timer?.cancel();
    if (!_leftRoot || !kReviewRootPaths.contains(_path)) return;
    _timer = Timer(widget.idle, _tryRequest);
  }

  /// The invitation, the tour or a hint came up: this return from a text is
  /// spent on learning the app, never on a rating.
  void _onDiscovery() {
    _leftRoot = false;
    _timer?.cancel();
  }

  /// Off where the discovery box is not open; then nothing of it can show.
  bool get _discoveryOnScreen {
    if (!ref.read(tourEnabledProvider)) return false;
    final coordinator = ref.read(discoveryCoordinatorProvider).valueOrNull;
    return coordinator != null &&
        (coordinator.automaticBlocked || coordinator.presented != null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRoute);
      _router = router;
      _router?.routerDelegate.addListener(_onRoute);
    }
  }

  String? get _path {
    final router = _router;
    if (router == null) return null;
    final match = router.routerDelegate.currentConfiguration.last;
    return match is ImperativeRouteMatch
        ? match.matches.uri.path
        : router.routerDelegate.currentConfiguration.uri.path;
  }

  void _onRoute() {
    _timer?.cancel();
    final path = _path;
    if (path == null) return;
    if (!kReviewRootPaths.contains(path)) {
      _leftRoot = true;
      return;
    }
    _arm(); // only after coming back from a text
  }

  bool _calm() {
    if (!mounted) return false;
    if (!appIsForeground) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return false;
    if (!kReviewRootPaths.contains(_path)) return false;
    if (_discoveryOnScreen) return false;
    // The host sits in the shell's scaffold; loading and sheets show there.
    final shell = context.findAncestorStateOfType<ScaffoldState>()?.context;
    if (shell != null && hasVisibleSheetOrSpinner(shell)) return false;
    if (!ref.read(tourEnabledProvider)) return true;
    final tour = ref.read(discoveryStateProvider).value?.tourStatus;
    return tour != TourStatus.inProgress;
  }

  Future<void> _tryRequest() async {
    if (!_calm()) return;
    try {
      final asked = await ref
          .read(appReviewControllerProvider)
          .maybeRequest(calm: _calm);
      if (asked) _leftRoot = false;
    } catch (error) {
      debugPrint('[Review] automatic request skipped: $error');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _router?.routerDelegate.removeListener(_onRoute);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(tourEnabledProvider)) {
      ref.listen<TourStatus?>(
        discoveryStateProvider.select((state) => state.valueOrNull?.tourStatus),
        (previous, next) {
          if (previous != null && previous != next) _onDiscovery();
        },
      );
    }
    return widget.child;
  }
}
