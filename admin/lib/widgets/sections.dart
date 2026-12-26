import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../store.dart';
import '../ui/widgets/kit.dart';

/// A flat card. Unlike [Box] it draws no blurred shadows, so long pages scroll smoothly.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final Gradient? gradient;
  final VoidCallback? onTap;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.accent, this.gradient, this.onTap});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: accent == null ? BorderSide.none : BorderSide(color: accent!.withValues(alpha: 0.55)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: gradient == null ? C.card : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: gradient == null ? null : BoxDecoration(gradient: gradient),
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      ),
    );
  }
}

/// One part of a page that the owner can open, close, move and hide.
class Section {
  final String id, title;
  final IconData icon;

  /// Shown at the right of the title, also while the section is closed.
  final Widget? trailing;

  /// Built only while the section is open.
  final WidgetBuilder builder;
  final bool open;

  /// The body brings its own cards (older panels): it is shown below the title, not inside a card.
  final bool bare;

  /// The tab of the page it belongs to (pages without tabs: 0).
  final int group;
  const Section(this.id, this.title, this.icon, this.builder, {this.trailing, this.open = true, this.bare = false, this.group = 0});
}

class SectionCard extends StatelessWidget {
  final Section s;
  final Layout layout;
  const SectionCard(this.s, this.layout, {super.key});

  @override
  Widget build(BuildContext context) {
    final open = layout.isOpen(s.id, s.open);
    final head = Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          layout.setOpen(s.id, !open);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
          child: Row(children: [
            Expanded(child: Text(s.title, style: tTitle.copyWith(fontSize: 18, color: open ? C.text : C.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (s.trailing != null) ...[const SizedBox(width: 8), s.trailing!],
            const SizedBox(width: 4),
            AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: Icon(Icons.expand_more, color: C.muted, size: 22),
            ),
          ]),
        ),
      ),
    );
    final body = AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: !open
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: s.bare ? const EdgeInsets.only(top: 12) : const EdgeInsets.fromLTRB(18, 2, 18, 18),
              child: SizedBox(width: double.infinity, child: Builder(builder: s.builder)),
            ),
    );
    if (s.bare) {
      return Column(children: [Panel(padding: EdgeInsets.zero, child: head), body]);
    }
    return Panel(padding: EdgeInsets.zero, child: Column(children: [head, body]));
  }
}

/// The sections the owner wants to see, in the owner's order. Cards off the screen are not built.
class SectionList extends StatelessWidget {
  final Layout layout;
  final List<Section> sections;
  final List<Widget> header;
  final Future<void> Function() onRefresh;

  /// Only the sections of this tab are shown.
  final int group;

  /// Stays at the top while the page scrolls (the tabs), [pinnedHeight] high.
  final Widget? pinned;
  final double pinnedHeight;
  final ScrollController? controller;
  const SectionList(
      {super.key,
      required this.layout,
      required this.sections,
      required this.onRefresh,
      this.header = const [],
      this.group = 0,
      this.pinned,
      this.pinnedHeight = 60,
      this.controller});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: layout,
        builder: (context, _) {
          final by = {for (final s in sections) s.id: s};
          final show = [
            for (final id in layout.arrange([for (final s in sections) s.id]))
              if (!layout.hidden.contains(id) && by[id]!.group == group) by[id]!
          ];
          final hidden = sections.where((s) => layout.hidden.contains(s.id)).length;
          return RefreshIndicator(
            onRefresh: onRefresh,
            child: CustomScrollView(
              controller: controller,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
                  sliver: SliverList(delegate: SliverChildListDelegate(header)),
                ),
                if (pinned != null) SliverPersistentHeader(pinned: true, delegate: _Pinned(pinned!, pinnedHeight)),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                  sliver: SliverList.builder(
                    itemCount: show.length + 1,
                    itemBuilder: (context, k) {
                      if (k < show.length) return SectionCard(show[k], layout, key: ValueKey(show[k].id));
                      return Center(
                        child: TextButton.icon(
                          onPressed: () => customise(context, layout, sections),
                          icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                          label: Text(hidden == 0 ? 'Arrange sections' : 'Arrange sections · $hidden hidden'),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _Pinned extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;
  _Pinned(this.child, this.height);
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrink, bool over) => ColoredBox(color: over || shrink > 0 ? C.bg : Colors.transparent, child: child);
  @override
  bool shouldRebuild(_Pinned old) => old.child != child || old.height != height;
}

/// Show or hide sections, and drag them into another order.
Future<void> customise(BuildContext context, Layout layout, List<Section> sections) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: ListenableBuilder(
            listenable: layout,
            builder: (context, _) {
              final by = {for (final s in sections) s.id: s};
              final ids = layout.arrange([for (final s in sections) s.id]);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text('Arrange sections', style: tTitle),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('Switch a section off to hide it. Drag the handle to move it.', style: tSmall),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(children: [
                    TextButton(onPressed: () => layout.setAllOpen(ids, true), child: const Text('Open all')),
                    TextButton(onPressed: () => layout.setAllOpen(ids, false), child: const Text('Close all')),
                    TextButton(onPressed: layout.reset, child: const Text('Reset')),
                  ]),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: ids.length,
                    onReorder: (from, to) {
                      final l = [...ids];
                      final x = l.removeAt(from);
                      l.insert(to > from ? to - 1 : to, x);
                      layout.setOrder(l);
                    },
                    itemBuilder: (context, i) {
                      final s = by[ids[i]]!;
                      return SwitchListTile(
                        key: ValueKey(s.id),
                        value: !layout.hidden.contains(s.id),
                        onChanged: (v) => layout.setHidden(s.id, !v),
                        title: Text(s.title, style: tBody),
                        secondary: ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(Icons.drag_indicator, color: C.muted, semanticLabel: 'Move ${s.title}'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );

/// A list that starts short: "Show more" adds the rest in steps.
class MoreList<T> extends StatefulWidget {
  final List<T> items;
  final int step;
  final Widget Function(T) row;
  const MoreList(this.items, this.row, {super.key, this.step = 6});
  @override
  State<MoreList<T>> createState() => _MoreListState<T>();
}

class _MoreListState<T> extends State<MoreList<T>> {
  late int count = widget.step;

  @override
  Widget build(BuildContext context) {
    final left = widget.items.length - count;
    return Column(children: [
      for (final x in widget.items.take(count)) widget.row(x),
      if (left > 0)
        TextButton(onPressed: () => setState(() => count += widget.step * 3), child: Text('Show more ($left)')),
    ]);
  }
}

/// Small coloured key: "● Driving".
class LegendDot extends StatelessWidget {
  final Color color;
  final String text;
  const LegendDot(this.color, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 4, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(text, style: tSmall),
      ]);
}

/// "Update the server" note for features that need the newer script.
class NeedServer extends StatelessWidget {
  final String what;
  final int version;
  const NeedServer(this.what, {super.key, this.version = 7});
  @override
  Widget build(BuildContext context) => Hint(
      '$what needs EcoSafar server version $version. Paste the new script in script.google.com and deploy a new version.',
      color: C.warn,
      icon: Icons.system_update_alt);
}
