import 'package:flutter/material.dart';

/// Says once, over the first screen, what happened to local storage at this
/// launch. Lives inside the app (not in `main`): a callback scheduled next to
/// `runApp` can run before the messenger exists and the notice is lost.
class StorageNoticeHost extends StatefulWidget {
  const StorageNoticeHost({
    super.key,
    required this.notice,
    required this.child,
  });

  /// Null: nothing happened.
  final String? notice;
  final Widget child;

  @override
  State<StorageNoticeHost> createState() => _StorageNoticeHostState();
}

class _StorageNoticeHostState extends State<StorageNoticeHost> {
  @override
  void initState() {
    super.initState();
    final notice = widget.notice;
    if (notice == null) return;
    // After this frame the first screen's Scaffold is registered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 10)),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
