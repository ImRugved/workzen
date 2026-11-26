import 'package:flutter/material.dart';

/// Bottom navigation body: shows the child at [index] and keeps the others
/// alive. A tab is built the first time it is opened (so the app starts fast)
/// and never rebuilt or slid through when another tab is chosen, so switching
/// is instant, even from the first tab to the last.
///
/// The set of opened tabs is plain bookkeeping inside the widget (no setState):
/// the parent rebuilds this widget whenever the selected tab changes.
class LazyIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  final Set<int> _opened = {};

  @override
  Widget build(BuildContext context) {
    _opened.add(widget.index);
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _opened.contains(i) ? widget.children[i] : const SizedBox.shrink(),
      ],
    );
  }
}
