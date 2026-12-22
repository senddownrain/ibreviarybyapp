import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/discovery/discovery_context.dart';
import 'package:mybrev_flutter/discovery/discovery_coordinator.dart';
import 'package:mybrev_flutter/discovery/discovery_providers.dart';
import 'package:mybrev_flutter/discovery/discovery_storage.dart';
import 'package:mybrev_flutter/discovery/hint_definition.dart';
import 'package:mybrev_flutter/discovery/ui/anchor_finder.dart';
import 'package:mybrev_flutter/discovery/ui/coachmark.dart';
import 'package:mybrev_flutter/discovery/ui/integrated_presenter.dart';
import 'package:mybrev_flutter/widgets/loading/app_load_states.dart';

/// What a screen knows right now, handed to [DiscoveryHintHost].
class DiscoveryProbe {
  const DiscoveryProbe({
    this.ready = true,
    this.facts = const {},
    this.anchors = const {},
    this.invoke = const {},
    this.actions = const {},
    this.chromeAnchors = const {},
    this.blockedBy = const [],
  });

  /// False while the screen's own data is loading.
  final bool ready;
  final Map<String, Object?> facts;

  /// Existing `Key`s of the real controls, by hint anchor id.
  final Map<String, List<Key>> anchors;

  /// Key of the control that «Паказаць» presses, by hint ID.
  final Map<String, Key> invoke;

  /// What «Паказаць» does when no single control carries the tap (a route
  /// change), by hint ID. Wins over [invoke].
  final Map<String, VoidCallback> actions;

  /// Anchor IDs of app chrome (the dock) that lives inside the safe-area
  /// padding the screen reserves; they only have to be on the screen.
  final Set<String> chromeAnchors;

  /// Keys that, once mounted, mean another surface is active (selection
  /// palette, dialog, …): no hint is shown.
  final List<Key> blockedBy;
}

typedef DiscoveryProbeBuilder =
    DiscoveryProbe Function(
      BuildContext context,
      WidgetRef ref,
      ScrollMetrics? metrics,
      Set<String> candidates,
    );

/// Binds one screen to the discovery engine. Everything the person sees comes
/// from `DiscoveryCoordinator.request`; this widget only reports facts and
/// keeps the screen calm (no scroll, keyboard, route change or sheet).
class DiscoveryHintHost extends ConsumerStatefulWidget {
  const DiscoveryHintHost({
    super.key,
    required this.screenId,
    required this.probe,
    required this.child,
    this.inline,
    this.dwell = const Duration(milliseconds: 1500),
    this.settle = const Duration(milliseconds: 1200),
  });

  final String screenId;
  final DiscoveryProbeBuilder probe;
  final Widget child;

  /// Inside a panel the hint is drawn in this slot instead of the overlay.
  final ValueNotifier<HintDefinition?>? inline;

  /// How long the screen must be on view before a hint may appear.
  final Duration dwell;

  /// How long the content must stand still after a scroll.
  final Duration settle;

  @override
  ConsumerState<DiscoveryHintHost> createState() => _DiscoveryHintHostState();
}

class _DiscoveryHintHostState extends ConsumerState<DiscoveryHintHost>
    with WidgetsBindingObserver {
  DiscoveryCoordinator? _coordinator;
  Animation<double>? _animation;
  int? _visit;
  Timer? _settle;
  Timer? _quota;
  bool _scrolling = false;
  bool _settled = false;
  bool _lastBlocked = false;
  final _loads = <BuildContext>{};
  ScrollMetrics? _metrics;
  DiscoveryProbe _lastProbe = const DiscoveryProbe();
  HintSurface? _surface;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_attach());
  }

  Future<void> _attach() async {
    try {
      // Hints need their own box; where Hive was not started (previews,
      // widget tests of other screens) the host stays silent.
      final storage = ref.read(discoveryStorageProvider);
      if (storage is HiveDiscoveryStorage && !Hive.isBoxOpen(storage.boxName)) {
        return;
      }
      final coordinator = await ref.read(discoveryCoordinatorProvider.future);
      if (!mounted) return;
      if (coachOf(coordinator.presenter) == null) return;
      _coordinator = coordinator;
      _syncVisit();
    } catch (error) {
      debugPrint('[Discovery] host disabled: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animation?.removeStatusListener(_onTransition);
    _leave();
    super.dispose();
  }

  bool get _onView {
    final route = ModalRoute.of(context);
    final routeReady =
        (route?.isCurrent ?? true) &&
        (route?.animation?.status ?? AnimationStatus.completed) ==
            AnimationStatus.completed;
    return routeReady && TickerMode.valuesOf(context).enabled;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (_animation != animation) {
      _animation?.removeStatusListener(_onTransition);
      _animation = animation?..addStatusListener(_onTransition);
    }
    // Register the keyboard and branch dependencies even while hidden.
    MediaQuery.viewInsetsOf(context);
    TickerMode.valuesOf(context);
    _syncVisit();
  }

  void _onTransition(AnimationStatus _) => _syncVisit();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncVisit();

  void _syncVisit() {
    final coordinator = _coordinator;
    if (!mounted || coordinator == null) return;
    if (!_onView || !appIsForeground) {
      _leave();
      return;
    }
    _visit ??= coordinator.beginVisit(widget.screenId);
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      _interrupt();
    } else if (!_settled && _settle == null) {
      _schedule(widget.dwell);
    }
  }

  void _interrupt() {
    _settle?.cancel();
    _settle = null;
    _quota?.cancel();
    _settled = false;
  }

  void _schedule(Duration delay) {
    _interrupt();
    if (_visit == null || _scrolling || _loads.isNotEmpty || _surface != null) {
      return;
    }
    _settle = Timer(delay, () {
      _settle = null;
      if (mounted) setState(() => _settled = true);
    });
  }

  void _leave() {
    _interrupt();
    _scrolling = false;
    _lastBlocked = false;
    final visit = _visit;
    final surface = _surface;
    final presenter = _presenter;
    if (surface != null) presenter?.unbind(surface);
    _surface = null;
    if (visit != null) _coordinator?.endVisit(visit);
    _visit = null;
  }

  CoachmarkPresenter? get _presenter {
    final presenter = _coordinator?.presenter;
    return presenter == null ? null : coachOf(presenter);
  }

  bool _fullyOnScreen(Rect rect, {bool chrome = false}) {
    final media = MediaQuery.of(context);
    final size = media.size;
    if (chrome) {
      return rect.width > 0 &&
          rect.height > 0 &&
          rect.left >= 0 &&
          rect.right <= size.width &&
          rect.top >= media.viewPadding.top &&
          rect.bottom <= size.height - media.viewPadding.bottom;
    }
    return rect.width > 0 &&
        rect.height > 0 &&
        rect.left >= 0 &&
        rect.right <= size.width &&
        rect.top >= media.padding.top &&
        rect.bottom <= size.height - media.padding.bottom;
  }

  // Read only relevant providers during build. Their changes wake the host
  // when data arrives. Geometry is checked once, after this frame's layout.
  void _considerHints() {
    final coordinator = _coordinator;
    final visit = _visit;
    if (!_settled ||
        coordinator == null ||
        visit == null ||
        _scrolling ||
        _loads.isNotEmpty ||
        !_onView ||
        !appIsForeground ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return;
    }
    if (!ref.watch(discoveryStateProvider).hasValue) return;
    final candidates = coordinator.candidates(visit, widget.screenId);
    _quota?.cancel();
    if (candidates.retry case final delay?) {
      _quota = Timer(delay, () => setState(() {}));
    }
    if (candidates.ids.isEmpty) return;
    final probe = widget.probe(context, ref, _metrics, candidates.ids);
    if (!probe.ready) return;
    final possible = <String>{
      for (final id in candidates.ids)
        if (coordinator.catalog.byId(id) case final hint?)
          if (probe.anchors.containsKey(hint.anchorId) &&
              hint.requirements.every(
                (r) =>
                    probe.facts.containsKey(r.key) &&
                    r.test(probe.facts[r.key]),
              ))
            hint.anchorId,
    };
    if (possible.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_settled ||
          _visit != visit ||
          !_onView ||
          !appIsForeground ||
          coordinator.automaticBlocked ||
          !coordinator.isCurrentVisit(visit, widget.screenId)) {
        return;
      }
      _show(coordinator, visit, probe, possible);
    });
  }

  void _show(
    DiscoveryCoordinator coordinator,
    int visit,
    DiscoveryProbe probe,
    Set<String> possible,
  ) {
    final presenter = _presenter;
    if (presenter == null) return;
    final elements = findAnchorElements(
      context,
      {...probe.blockedBy, for (final id in possible) ...probe.anchors[id]!},
      shell: {
        for (final id in possible)
          if (probe.chromeAnchors.contains(id)) ...probe.anchors[id]!,
      },
    );
    _lastBlocked = probe.blockedBy.any(elements.containsKey);
    if (_lastBlocked) return;
    final rects = <String, Rect>{};
    for (final id in possible) {
      Rect? union;
      for (final key in probe.anchors[id]!) {
        final rect = anchorRect(elements[key]);
        if (rect == null ||
            !_fullyOnScreen(rect, chrome: probe.chromeAnchors.contains(id))) {
          union = null;
          break;
        }
        union = union == null ? rect : union.expandToInclude(rect);
      }
      if (union != null) rects[id] = union;
    }
    if (rects.isEmpty) return;
    final context_ = DiscoveryContext(
      screenId: widget.screenId,
      visitId: visit,
      status: DiscoveryDataStatus.ready,
      anchors: rects.keys.toSet(),
      facts: probe.facts,
    );
    if (coordinator.peek(context_).isNone) return;
    _quota?.cancel();
    _lastProbe = probe;
    final surface = HintSurface(
      context: context,
      anchors: probe.anchors,
      initialRects: rects,
      inline: widget.inline,
      canSnooze: (hint) => coordinator.policy.canSnooze(
        hint,
        coordinator.repository.state.record(hint.id),
      ),
      onResponse: _onResponse,
    );
    presenter.bind(surface);
    _surface = surface;
    unawaited(
      coordinator.request(context_).then((result) {
        if (!result.presented && identical(_surface, surface)) {
          presenter.unbind(surface);
          _surface = null;
        }
      }),
    );
  }

  Future<void> _onResponse(HintDefinition hint, HintResponse response) async {
    final coordinator = _coordinator;
    if (coordinator == null) return;
    final invokeKey = _lastProbe.invoke[hint.id];
    final action = _lastProbe.actions[hint.id];
    await coordinator.respond(hint.id, response);
    if (response == HintResponse.acted && action != null) {
      if (mounted && _surface != null) action();
      return;
    }
    if (response == HintResponse.acted &&
        invokeKey != null &&
        mounted &&
        _surface != null) {
      invokeAnchor(context, invokeKey);
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    _metrics = notification.metrics;
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      if (!_scrolling) {
        _scrolling = true;
        _interrupt();
        if (_surface != null) _presenter?.dismiss();
      }
    } else if (notification is ScrollEndNotification) {
      _scrolling = false;
      _schedule(widget.settle);
    }
    return false;
  }

  /// Using the real control counts as having learned the hint.
  void _onPointerUp(PointerUpEvent event) {
    final presenter = _presenter;
    final shown = presenter?.shown;
    if (shown == null && _lastBlocked) {
      _schedule(widget.settle);
    }
    final rect = presenter?.shownAnchorRect;
    if (shown == null || rect == null || !rect.contains(event.position)) {
      return;
    }
    unawaited(_coordinator?.respond(shown.id, HintResponse.acted));
  }

  @override
  Widget build(BuildContext context) {
    _considerHints();
    final child = widget.inline == null
        ? NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: widget.child,
          )
        : widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: _onPointerUp,
      child: NotificationListener<AppLoadingChanged>(
        onNotification: (event) {
          if (event.loading) {
            _loads.add(event.source);
          } else {
            _loads.remove(event.source);
          }
          _schedule(widget.dwell);
          return false;
        },
        child: _HintInlineScope(
          inline: widget.inline,
          host: this,
          child: child,
        ),
      ),
    );
  }
}

class _HintInlineScope extends InheritedWidget {
  const _HintInlineScope({
    required this.inline,
    required this.host,
    required super.child,
  });

  final ValueNotifier<HintDefinition?>? inline;
  final _DiscoveryHintHostState host;

  @override
  bool updateShouldNotify(_HintInlineScope old) => inline != old.inline;
}

/// Where a panel draws the hint of its [DiscoveryHintHost]; empty otherwise.
class HintInlineSlot extends StatelessWidget {
  const HintInlineSlot({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_HintInlineScope>();
    final inline = scope?.inline;
    if (scope == null || inline == null) return const SizedBox.shrink();
    return ValueListenableBuilder<HintDefinition?>(
      valueListenable: inline,
      builder: (context, hint, _) {
        if (hint == null) return const SizedBox.shrink();
        final host = scope.host;
        final coordinator = host._coordinator;
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: HintCard(
            hint: hint,
            canSnooze:
                coordinator != null &&
                coordinator.policy.canSnooze(
                  hint,
                  coordinator.repository.state.record(hint.id),
                ),
            onResponse: (response) => host._onResponse(hint, response),
          ),
        );
      },
    );
  }
}
