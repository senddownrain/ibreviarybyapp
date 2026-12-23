import 'package:flutter/material.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';

const _page = AppRouteDescriptor(
  id: 'bible.plans.page',
  branch: AppBranch.bible,
  defaultChromeMode: ReaderChromeMode.full,
  topChromeOwner: TopChromeOwner.legacy,
);
const _reader = AppRouteDescriptor(
  id: 'bible.plans.reader',
  branch: AppBranch.bible,
  defaultChromeMode: ReaderChromeMode.compact,
  topChromeOwner: TopChromeOwner.reader,
);

var _opened = 0;

/// Opens on the navigator of the Bible branch. No plan, run or day ever
/// becomes a part of an address: the shell gets only an ordinal number, which
/// it needs for the navigation dock and Back.
Future<T?> openBiblePlanPage<T>(
  BuildContext context,
  Widget page, {
  bool reader = false,
}) => Navigator.of(context).push<T>(_route<T>(context, page, reader));

/// The same instead of the current page: Back skips the page that was left.
Future<void> replaceBiblePlanPage(BuildContext context, Widget page) =>
    Navigator.of(
      context,
    ).pushReplacement<void, void>(_route<void>(context, page, false));

Route<T> _route<T>(BuildContext context, Widget page, bool reader) {
  // Absent only in isolated previews and tests, which have no dock.
  final shell = context
      .getInheritedWidgetOfExactType<AppRouteEntryScope>()
      ?.controller;
  if (shell == null) return MaterialPageRoute<T>(builder: (_) => page);
  final entry = AppRouteEntry(
    id: 'bible.plans.${++_opened}',
    descriptor: reader ? _reader : _page,
  );
  return MaterialPageRoute<T>(
    settings: RouteSettings(arguments: entry),
    builder: (_) =>
        AppRouteEntryAdapter(entry: entry, controller: shell, child: page),
  );
}
