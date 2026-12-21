import 'package:flutter/material.dart';

/// Resolve controls and blockers together. Only dock controls can live
/// outside the current screen. Never pick up another branch's controls.
Map<Key, Element> findAnchorElements(
  BuildContext root,
  Set<Key> keys, {
  Set<Key> shell = const {},
}) {
  final found = <Key, Element>{};
  final missing = {...keys};
  void visit(Element element) {
    if (missing.isEmpty) return;
    final widget = element.widget;
    if (widget is Offstage && widget.offstage ||
        widget is Visibility && !widget.visible) {
      return;
    }
    final key = widget.key;
    if (key != null && missing.remove(key)) found[key] = element;
    if (missing.isNotEmpty) element.visitChildren(visit);
  }

  (root as Element).visitChildren(visit);
  missing.retainAll(shell);
  if (missing.isNotEmpty) {
    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }
  return found;
}

Rect? anchorRect(Element? element) {
  final box = element?.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

Rect? findAnchorRect(BuildContext root, Key key) =>
    anchorRect(findAnchorElements(root, {key}, shell: {key})[key]);

/// Runs the tap handler of the control that carries [key].
bool invokeAnchor(BuildContext root, Key key) {
  final widget = findAnchorElements(root, {key})[key]?.widget;
  final VoidCallback? onPressed = switch (widget) {
    ButtonStyleButton() => widget.onPressed,
    IconButton() => widget.onPressed,
    _ => null,
  };
  if (onPressed == null) return false;
  onPressed();
  return true;
}
