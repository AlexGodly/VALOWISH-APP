// VALOWISH 42.0: one look for every tab bar and switch in the app. The part you
// are on is a lit plate that slides to where you tap: red for a page's tabs, a
// tint for the tabs inside them.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'theme.dart';
import 'ui_sfx.dart' show SfxTag;

const _slide = Duration(milliseconds: 240);

/// The bar the plate slides in.
ShapeDecoration tabTrack({bool sub = false, double cut = 11}) => ShapeDecoration(
      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [VColors.panel2, VColors.panel]),
      shape: cutShape(cut: cut, side: BorderSide(color: sub ? VColors.line : VColors.lineHi)),
    );

/// The lit plate behind the open tab.
class TabPlate extends StatelessWidget {
  const TabPlate({super.key, this.sub = false, this.color = VColors.red, this.cut = 8});
  final bool sub;
  final Color color;
  final double cut;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: sub ? [color.withValues(alpha: 0.36), color.withValues(alpha: 0.12)] : [Color.lerp(color, Colors.white, 0.2)!, color, Color.lerp(color, Colors.black, 0.24)!],
          ),
          shape: cutShape(cut: cut, side: sub ? BorderSide(color: color.withValues(alpha: 0.85)) : BorderSide.none),
          shadows: [BoxShadow(color: color.withValues(alpha: sub ? 0.12 : 0.34), blurRadius: sub ? 8 : 14, offset: const Offset(0, 2))],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: cutShape(cut: cut)),
          child: Stack(children: [
            // Light along the top edge, a slanted sheen at the end.
            if (!sub) Positioned(left: 0, right: 0, top: 0, child: Container(height: 1.2, color: Colors.white.withValues(alpha: 0.5))),
            if (!sub) Positioned.fill(child: CustomPaint(painter: _Sheen())),
            if (sub) Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 2.4, color: color)),
          ]),
        ),
      );
}

class _Sheen extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.1);
    for (final (from, w) in const [(26.0, 9.0), (12.0, 4.0)]) {
      final x = size.width - from;
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x + w, 0)
          ..lineTo(x + w - size.height * 0.5, size.height)
          ..lineTo(x - size.height * 0.5, size.height)
          ..close(),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_Sheen old) => false;
}

/// How many are new, or how many there are.
class TabCount extends StatelessWidget {
  const TabCount(this.n, {super.key, this.on = false, this.quiet = false});
  final int n;
  final bool on, quiet;
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 19),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: ShapeDecoration(color: on ? Colors.white.withValues(alpha: quiet ? 0.24 : 1) : (quiet ? VColors.line : VColors.red), shape: cutShape(cut: 4)),
        child: Text(n > 999 ? '${n ~/ 1000}K' : '$n', textAlign: TextAlign.center, style: VText.b(12, weight: FontWeight.w900, color: on ? (quiet ? Colors.white : VColors.red) : (quiet ? VColors.text : Colors.white))),
      );
}

/// A tab: its id, its name, its icon, a number.
class PTab {
  const PTab(this.id, this.label, this.icon, {this.count = 0});
  final String id, label;
  final IconData? icon;
  final int count;
}

/// A page's tabs, or with [sub] the tabs inside one of them. They share the
/// width when there is room, and scroll when there isn't.
class PremiumTabs extends StatefulWidget {
  const PremiumTabs(this.tabs, {super.key, required this.value, required this.onChanged, this.sub = false, this.color = VColors.red, this.fill = true, this.counts = false});
  final List<PTab> tabs;
  final String value;
  final ValueChanged<String> onChanged;
  final bool sub, fill;

  /// The numbers say how many there are, not how many are new.
  final bool counts;
  final Color color;
  @override
  State<PremiumTabs> createState() => _PremiumTabsState();
}

class _PremiumTabsState extends State<PremiumTabs> {
  final _row = GlobalKey(), _scroll = ScrollController();
  final Map<String, GlobalKey> _keys = {};
  Rect? _at;
  bool _moved = false, _more = false, _before = false;
  String? _shown;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _edges() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final p = _scroll.position, more = p.pixels < p.maxScrollExtent - 4, before = p.pixels > 4;
    if (more != _more || before != _before) {
      setState(() {
        _more = more;
        _before = before;
      });
    }
  }

  void _measure() {
    if (!mounted) return;
    final row = _row.currentContext?.findRenderObject(), box = _keys[widget.value]?.currentContext?.findRenderObject();
    Rect? r;
    if (row is RenderBox && box is RenderBox && row.hasSize && box.hasSize) r = box.localToGlobal(Offset.zero, ancestor: row) & box.size;
    // However it got chosen (a button, the first look), the open tab is in view.
    if (_shown != widget.value && box != null && _scroll.hasClients) {
      final first = _shown == null;
      _shown = widget.value;
      _scroll.position.ensureVisible(box, alignment: 0.5, duration: first ? Duration.zero : _slide, curve: Curves.easeOut);
    }
    if (r != _at) {
      setState(() {
        _moved = _at != null;
        _at = r;
      });
    }
    _edges();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final sub = widget.sub, tabs = widget.tabs;
    _keys.removeWhere((k, _) => !tabs.any((t) => t.id == k));
    Widget one(PTab t) {
      final on = widget.value == t.id;
      final c = on ? (sub ? VColors.text : Colors.white) : VColors.muted;
      return KeyedSubtree(
        key: _keys.putIfAbsent(t.id, GlobalKey.new),
        child: Semantics(
          button: true,
          selected: on,
          child: SfxTag(
            'tab',
            child: Material(
              color: Colors.transparent,
              shape: cutShape(cut: 8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => widget.onChanged(t.id),
                child: Container(
                  height: sub ? 38 : 43,
                  padding: EdgeInsets.symmetric(horizontal: sub ? 13 : 15),
                  alignment: Alignment.center,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (t.icon != null) ...[Icon(t.icon, size: sub ? 16.5 : 18, color: on && sub ? widget.color : c), const SizedBox(width: 8)],
                    Flexible(
                      child: AnimatedDefaultTextStyle(
                        duration: _slide,
                        style: VText.d(sub ? 14.5 : 16, weight: FontWeight.w900, spacing: 0.3, color: on ? c : (sub ? VColors.muted : VColors.text)),
                        child: Text(t.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    if (t.count > 0) ...[const SizedBox(width: 8), TabCount(t.count, on: on && !sub, quiet: widget.counts)],
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(sub ? 3 : 4),
      decoration: tabTrack(sub: sub),
      child: LayoutBuilder(builder: (context, c) {
        final share = widget.fill && tabs.isNotEmpty && c.maxWidth.isFinite && c.maxWidth / tabs.length >= (sub ? 118 : 128);
        final body = Stack(children: [
          if (_at != null)
            AnimatedPositioned(
              duration: _moved && !MediaQuery.disableAnimationsOf(context) ? _slide : Duration.zero,
              curve: Curves.easeOutCubic,
              left: _at!.left,
              width: _at!.width,
              top: 0,
              bottom: 0,
              child: IgnorePointer(child: TabPlate(sub: sub, color: widget.color)),
            ),
          Row(key: _row, mainAxisSize: share ? MainAxisSize.max : MainAxisSize.min, children: [for (final t in tabs) share ? Expanded(child: one(t)) : one(t)]),
        ]);
        if (share) return body;
        // 43.0: a shade over each end instead of a mask: some browsers lost the
        // whole bar behind the mask.
        Widget end(bool left) => Positioned(
              left: left ? 0 : null,
              right: left ? null : 0,
              top: 0,
              bottom: 0,
              width: 46,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 160),
                  opacity: (left ? _before : _more) ? 1 : 0,
                  child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: left ? Alignment.centerLeft : Alignment.centerRight, end: left ? Alignment.centerRight : Alignment.centerLeft, colors: [VColors.panel, VColors.panel.withValues(alpha: 0)]))),
                ),
              ),
            );
        return Stack(children: [SingleChildScrollView(controller: _scroll, scrollDirection: Axis.horizontal, child: body), end(true), end(false)]);
      }),
    );
  }
}

/// The same bar for a [TabController] page.
class PremiumTabBar extends StatefulWidget implements PreferredSizeWidget {
  const PremiumTabBar({super.key, this.controller, required this.tabs, this.padding = const EdgeInsets.fromLTRB(12, 2, 12, 8)});
  final TabController? controller;
  final List<(String, IconData?)> tabs;
  final EdgeInsets padding;
  @override
  Size get preferredSize => Size.fromHeight(53 + padding.vertical);
  @override
  State<PremiumTabBar> createState() => _PremiumTabBarState();
}

class _PremiumTabBarState extends State<PremiumTabBar> {
  TabController? _c;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attach();
  }

  @override
  void didUpdateWidget(PremiumTabBar old) {
    super.didUpdateWidget(old);
    _attach();
  }

  void _attach() {
    final c = widget.controller ?? DefaultTabController.maybeOf(context);
    if (c == _c) return;
    _c?.removeListener(_changed);
    _c = c?..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: widget.padding,
        child: PremiumTabs(
          [for (final (i, t) in widget.tabs.indexed) PTab('$i', t.$1, t.$2)],
          value: '${_c?.index ?? 0}',
          onChanged: (v) => _c?.animateTo(int.parse(v)),
        ),
      );
}

/// A switch between a few choices: the same plate, in equal parts. Takes what a
/// SegmentedButton takes.
class PremiumSwitch<T> extends StatelessWidget {
  const PremiumSwitch({super.key, required this.segments, required this.selected, this.onSelectionChanged, this.multiSelectionEnabled = false, this.emptySelectionAllowed = false, this.color = VColors.red, this.compact = false});
  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;
  final bool multiSelectionEnabled, emptySelectionAllowed, compact;
  final Color color;

  void _tap(T v) {
    final on = selected.contains(v);
    if (!multiSelectionEnabled) {
      if (!on) onSelectionChanged!({v});
      if (on && emptySelectionAllowed) onSelectionChanged!({});
      return;
    }
    final next = {...selected};
    on ? next.remove(v) : next.add(v);
    if (next.isNotEmpty || emptySelectionAllowed) onSelectionChanged!(next);
  }

  @override
  Widget build(BuildContext context) {
    final n = segments.length, single = !multiSelectionEnabled && selected.length == 1;
    final at = single ? segments.indexWhere((x) => x.value == selected.first) : -1;
    final dark = ThemeData.estimateBrightnessForColor(color) == Brightness.dark || color == VColors.red;
    final lit = dark ? Colors.white : Colors.black;
    return Opacity(
      opacity: onSelectionChanged == null ? 0.5 : 1,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: tabTrack(cut: 9),
        child: Stack(fit: StackFit.passthrough, children: [
          if (at >= 0)
            Positioned.fill(
              child: AnimatedAlign(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide,
                curve: Curves.easeOutCubic,
                alignment: Alignment(n < 2 ? 0 : -1 + 2 * at / (n - 1), 0),
                child: FractionallySizedBox(widthFactor: 1 / n, heightFactor: 1, child: TabPlate(color: color, cut: 7)),
              ),
            ),
          _EvenRow(children: [
            for (final x in segments)
              Builder(builder: (context) {
                final on = selected.contains(x.value), can = x.enabled && onSelectionChanged != null;
                final c = on ? lit : can ? VColors.muted : VColors.dim;
                Widget w = Material(
                  color: Colors.transparent,
                  shape: cutShape(cut: 7),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: can ? () => _tap(x.value) : null,
                    child: Container(
                      constraints: BoxConstraints(minHeight: compact ? 34 : 39),
                      padding: EdgeInsets.symmetric(horizontal: x.label == null ? 11 : 13, vertical: 5),
                      alignment: Alignment.center,
                      child: IconTheme.merge(
                        data: IconThemeData(color: c, size: 18),
                        child: DefaultTextStyle.merge(
                          style: VText.d(14, weight: FontWeight.w800, spacing: 0.4, color: on ? lit : VColors.text),
                          maxLines: 1,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (x.icon != null) x.icon!,
                              if (x.icon != null && x.label != null) const SizedBox(width: 7),
                              if (x.label != null) x.label!,
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                if (on && !single) w = Stack(fit: StackFit.passthrough, children: [Positioned.fill(child: Padding(padding: const EdgeInsets.all(1), child: TabPlate(color: color, cut: 7))), w]);
                w = Semantics(button: true, selected: on, child: SfxTag('tab', child: w));
                return (x.tooltip ?? '').isEmpty ? w : Tooltip(message: x.tooltip!, child: w);
              }),
          ]),
        ]),
      ),
    );
  }
}

/// Children in equal widths: as wide as the widest needs, or the whole width
/// when that is what it's given.
class _EvenRow extends MultiChildRenderObjectWidget {
  const _EvenRow({required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEvenRow();
}

class _EvenData extends ContainerBoxParentData<RenderBox> {}

class _RenderEvenRow extends RenderBox with ContainerRenderObjectMixin<RenderBox, _EvenData>, RenderBoxContainerDefaultsMixin<RenderBox, _EvenData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EvenData) child.parentData = _EvenData();
  }

  double _most(double Function(RenderBox c) f) {
    var m = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      final v = f(c);
      if (v > m) m = v;
    }
    return m;
  }

  double _each(BoxConstraints c) {
    if (childCount == 0) return 0;
    if (c.hasTightWidth) return c.maxWidth / childCount;
    final w = _most((x) => x.getMaxIntrinsicWidth(double.infinity)).ceilToDouble();
    return (w * childCount).clamp(c.minWidth, c.maxWidth) / childCount;
  }

  double _tall(BoxConstraints c, double w) => _most((x) => x.getMaxIntrinsicHeight(w)).clamp(c.minHeight, c.maxHeight);

  @override
  double computeMinIntrinsicWidth(double height) => _most((x) => x.getMinIntrinsicWidth(height)) * childCount;
  @override
  double computeMaxIntrinsicWidth(double height) => _most((x) => x.getMaxIntrinsicWidth(height)).ceilToDouble() * childCount;
  @override
  double computeMinIntrinsicHeight(double width) => _most((x) => x.getMinIntrinsicHeight(childCount == 0 ? 0 : width / childCount));
  @override
  double computeMaxIntrinsicHeight(double width) => _most((x) => x.getMaxIntrinsicHeight(childCount == 0 ? 0 : width / childCount));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = _each(constraints);
    return constraints.constrain(Size(w * childCount, _tall(constraints, w)));
  }

  @override
  void performLayout() {
    final w = _each(constraints), h = _tall(constraints, w);
    var x = 0.0;
    for (var c = firstChild; c != null; c = childAfter(c)) {
      c.layout(BoxConstraints.tightFor(width: w, height: h));
      (c.parentData! as _EvenData).offset = Offset(x, 0);
      x += w;
    }
    size = constraints.constrain(Size(x, h));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}

/// A filter or a choice among a few: a small plate that lights up. Takes what
/// ChoiceChip and FilterChip take.
class PremiumChip extends StatelessWidget {
  const PremiumChip({super.key, required this.label, required this.selected, this.onSelected, this.avatar, this.showCheckmark, this.visualDensity, this.selectedColor, this.side, this.tooltip});
  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final Widget? avatar;

  /// Without a picture, a check says it's on.
  final bool? showCheckmark;
  final VisualDensity? visualDensity;
  final Color? selectedColor;
  final BorderSide? side;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = (selectedColor ?? VColors.red).withValues(alpha: 1), can = onSelected != null, small = visualDensity == VisualDensity.compact;
    final w = Semantics(
      button: true,
      selected: selected,
      child: Opacity(
        opacity: can ? 1 : 0.45,
        child: Material(
          color: Colors.transparent,
          shape: cutShape(cut: 7, side: BorderSide(color: selected ? c : side?.color ?? VColors.lineHi)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: selected ? [c.withValues(alpha: 0.42), c.withValues(alpha: 0.16)] : const [VColors.panel2, VColors.panel],
              ),
            ),
            child: InkWell(
              onTap: can ? () => onSelected!(!selected) : null,
              child: Stack(alignment: Alignment.center, children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: small ? 11 : 13, vertical: small ? 7 : 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (avatar != null) ...[SizedBox.square(dimension: 18, child: FittedBox(child: IconTheme.merge(data: IconThemeData(color: selected ? VColors.text : VColors.muted), child: avatar!))), const SizedBox(width: 7)]
                    else if (selected && showCheckmark == true) ...[Icon(Icons.check, size: 16, color: c), const SizedBox(width: 6)],
                    Flexible(child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(14, weight: FontWeight.w800, spacing: 0.3, color: selected ? VColors.text : VColors.muted), child: label)),
                  ]),
                ),
                if (selected) Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 2.2, color: c)),
              ]),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}
