// VALOWISH 43.0: the page every minigame is played on. The scene (what you look
// at) fills the left of a big window with the answers beside it; on a phone it
// sits on top, and a whole round fits without scrolling.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/catalog.dart';
import '../data/discover_data.dart';
import '../data/perf.dart';
import 'cosmetics.dart' show itemColor;
import 'minigames_screen.dart' show MiniOpt, MiniQ, confirmLeaveRun;
import 'minigames_v30.dart' show Shake;
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';

/// A number at the top of a game.
class GStat {
  const GStat(this.label, this.value, {this.color = VColors.white, this.hot = false});
  final String label, value;
  final Color color;

  /// Worth a look right now: little time left, a long combo.
  final bool hot;
}

/// How tall the picture in a scene can be.
class SceneRoom extends InheritedWidget {
  const SceneRoom({super.key, required this.height, required super.child});
  final double height;
  static double of(BuildContext context, double usual) => context.dependOnInheritedWidgetOfExactType<SceneRoom>()?.height ?? usual;
  @override
  bool updateShouldNotify(SceneRoom old) => old.height != height;
}

/// A picture as tall as the scene allows, [most] at most.
Widget inScene(Widget Function(double height) build, {double usual = 130, double most = 340, double part = 1}) => Builder(builder: (context) => build((SceneRoom.of(context, usual) * part).clamp(40, most).toDouble()));

/// A map behind each game, never one that could be an answer on screen.
String _sceneArt(String id) {
  final l = DiscoverData.instance.maps.where((m) => m.splash.isNotEmpty && m.sites.isNotEmpty).toList();
  return l.isEmpty ? '' : l[id.codeUnits.fold<int>(7, (a, b) => a * 31 + b).abs() % l.length].splash;
}

class GameStage extends StatelessWidget {
  const GameStage({
    super.key,
    required this.id,
    required this.title,
    required this.tint,
    required this.scene,
    this.goal = '',
    this.stats = const [],
    this.steps,
    this.step = 0,
    this.stepCount = 0,
    this.time,
    this.side,
    this.below,
    this.feedback,
    this.loading = false,
    this.canLeave = true,
    this.onLeave,
    this.keys = const {},
    this.mapBehind = true,
    this.actions = const [],
    this.sceneShare = 0.36,
    this.bare = false,
  });
  final String id, title;

  /// What to do, in a line under the title.
  final String goal;
  final Color tint;
  final List<GStat> stats;

  /// How each finished round went (null: no right or wrong), the round you are
  /// on and how many there are.
  final List<bool?>? steps;
  final int step, stepCount;

  /// The time left, 0 to 1.
  final double? time;
  final Widget scene;

  /// Beside the scene in a big window, under it on a phone.
  final Widget? side;

  /// Always under the scene.
  final Widget? below;
  final Widget? feedback;
  final bool loading, canLeave, mapBehind;
  final VoidCallback? onLeave;
  final Map<LogicalKeyboardKey, VoidCallback> keys;
  final List<Widget> actions;

  /// How much of a phone's height the scene takes when there are answers under it.
  final double sceneShare;

  /// The scene draws its own frame.
  final bool bare;

  Widget _statsRow(bool wide) => Row(mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max, children: [
        for (final (i, x) in stats.indexed) ...[
          if (i > 0) Container(width: 1, height: 30, margin: EdgeInsets.symmetric(horizontal: wide ? 16 : 0), color: VColors.line),
          if (wide) _stat(x, wide) else Expanded(child: _stat(x, wide)),
        ],
      ]);

  Widget _stat(GStat x, bool wide) => Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 160),
          style: VText.d(x.hot ? (wide ? 30 : 27) : (wide ? 26 : 23), weight: FontWeight.w900, color: x.color),
          child: Text(x.value, maxLines: 1),
        ),
        Text(x.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12, color: VColors.muted)),
      ]);

  Widget _steps() => Row(children: [
        for (var i = 0; i < stepCount; i++)
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              height: i == step ? 8 : 6,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
              transform: Matrix4.skewX(-0.35),
              color: i < (steps?.length ?? 0)
                  ? switch (steps![i]) { true => VColors.green, false => VColors.red, _ => tint }
                  : i == step
                      ? VColors.white
                      : VColors.white.withValues(alpha: 0.14),
            ),
          ),
      ]);

  Widget _time() => TweenAnimationBuilder<double>(
        tween: Tween(end: time!.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 900),
        builder: (context, v, _) => Container(
          height: 7,
          alignment: Alignment.centerLeft,
          transform: Matrix4.skewX(-0.35),
          color: VColors.white.withValues(alpha: 0.14),
          child: FractionallySizedBox(widthFactor: v, heightFactor: 1, child: ColoredBox(color: v < 0.2 ? VColors.red : tint)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final art = mapBehind && !liteEffects ? _sceneArt(id) : '';
    return PopScope(
      canPop: canLeave,
      onPopInvokedWithResult: (did, _) async {
        if (did || !await confirmLeaveRun(context) || !context.mounted) return;
        onLeave?.call();
        // The page lets go once it has been told.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.pop(context);
        });
      },
      child: HdArt(
        child: CallbackShortcuts(
          bindings: {for (final e in keys.entries) SingleActivator(e.key): e.value},
          child: Focus(
            autofocus: keys.isNotEmpty,
            child: LayoutBuilder(builder: (context, all) {
              final wide = all.maxWidth >= 900 && all.maxHeight >= 460;
              return Scaffold(
                appBar: AppBar(
                  titleSpacing: 0,
                  title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(23, weight: FontWeight.w900)),
                    if (goal.isNotEmpty) Text(goal, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(12.5, color: VColors.muted)),
                  ]),
                  actions: [
                    if (wide && stats.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 22), child: _statsRow(true)),
                    ...actions,
                    const SizedBox(width: 6),
                  ],
                ),
                body: Stack(children: [
                  if (art.isNotEmpty)
                    Positioned.fill(child: Opacity(opacity: 0.16, child: webImage(art, fit: BoxFit.cover, cacheWidth: 1280))),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(-0.4, -0.5), radius: 1.1, colors: [tint.withValues(alpha: 0.17), VColors.bg.withValues(alpha: 0.35), VColors.bg])),
                    ),
                  ),
                  if (loading) _wait() else wide ? _wide(context) : _phone(context),
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _wait() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: tint)),
          const SizedBox(height: 14),
          Text('Getting the game ready', style: VText.b(14, color: VColors.muted)),
        ]),
      );

  Widget _bar() => Column(mainAxisSize: MainAxisSize.min, children: [
        if (stepCount > 0) _steps(),
        if (time != null) _time(),
      ]);

  Widget _scene() => bare
      ? scene
      : Container(
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            shape: cutShape(cut: 20, side: BorderSide(color: tint.withValues(alpha: 0.6), width: 1.3)),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(tint.withValues(alpha: 0.2), const Color(0xF0141A22)), const Color(0xE60E131A)]),
          ),
          child: scene,
        );

  Widget _wide(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _bar(),
              const SizedBox(height: 18),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(flex: 6, child: _scene()),
                  if (side != null) ...[
                    const SizedBox(width: 22),
                    Expanded(
                      flex: 5,
                      child: LayoutBuilder(
                        builder: (context, box) => SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: box.maxHeight),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [side!, if (feedback != null) feedback!]),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
              if (below != null) ...[const SizedBox(height: 16), below!],
              if (side == null && feedback != null) feedback!,
            ]),
          ),
        ),
      );

  Widget _phone(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final foot = math.max(16.0, MediaQuery.paddingOf(context).bottom + 10);
        final top = [
          if (stats.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 10), child: _statsRow(false)),
          if (stepCount > 0 || time != null) Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 12), child: _bar()),
        ];
        if (side == null) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ...top,
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: _scene())),
            Padding(padding: EdgeInsets.fromLTRB(14, 12, 14, foot), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (below != null) below!, if (feedback != null) feedback!])),
          ]);
        }
        return ListView(padding: EdgeInsets.only(bottom: foot), children: [
          ...top,
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: SizedBox(height: (box.maxHeight * sceneShare).clamp(190.0, 420.0), child: _scene())),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side!, if (below != null) ...[const SizedBox(height: 12), below!], if (feedback != null) feedback!]),
          ),
        ]);
      });
}

/// The question over its picture. The picture gets all the room that is left.
class GameScene extends StatelessWidget {
  const GameScene({super.key, required this.question, required this.child, this.reveal, this.right = true});
  final String question;
  final Widget child;

  /// What the answer was, over the foot of the scene once it is known.
  final String? reveal;
  final bool right;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final big = box.maxHeight > 400;
        return Stack(children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, big ? 24 : 14, 18, big ? 22 : 12),
              child: Column(children: [
                Text(question, textAlign: TextAlign.center, style: VText.d(big ? 34 : 23, weight: FontWeight.w900)),
                SizedBox(height: big ? 16 : 8),
                Expanded(child: LayoutBuilder(builder: (context, room) => Center(child: SceneRoom(height: room.maxHeight, child: child)))),
              ]),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c),
              child: reveal == null
                  ? const SizedBox(width: double.infinity)
                  : Container(
                      key: ValueKey(reveal),
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(18, 11, 18, 12),
                      decoration: BoxDecoration(color: Color.alphaBlend((right ? VColors.green : VColors.red).withValues(alpha: 0.26), const Color(0xF50E131A)), border: Border(top: BorderSide(color: right ? VColors.green : VColors.red, width: 2))),
                      child: Row(children: [
                        Icon(right ? Icons.check_circle : Icons.cancel, color: right ? VColors.green : VColors.red, size: 22),
                        const SizedBox(width: 10),
                        Expanded(child: Text(reveal!, maxLines: 4, overflow: TextOverflow.ellipsis, style: VText.b(big ? 15 : 13.5, weight: FontWeight.w600))),
                      ]),
                    ),
            ),
          ),
        ]);
      });
}

/// A quote or a description in a scene, always whole.
class SceneText extends StatelessWidget {
  const SceneText(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final room = SceneRoom.of(context, 160);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620),
      child: SingleChildScrollView(child: Text(text, textAlign: TextAlign.center, style: VText.b(room > 280 ? 21 : text.length > 190 ? 14 : 16, weight: FontWeight.w500, height: 1.5))),
    );
  }
}

/// 43.0: the answers of a question, in the shape that suits them: two pictures
/// to compare, faces, pictures, or lines of text.
class AnswerBoard extends StatelessWidget {
  const AnswerBoard({super.key, required this.q, required this.picked, required this.onPick, required this.tint});
  final MiniQ q;

  /// -1 until you answer.
  final int picked;
  final ValueChanged<int> onPick;
  final Color tint;

  static bool isDuel(MiniQ q) => q.grid && q.options.length == 2;

  @override
  Widget build(BuildContext context) => Shake(
        on: picked >= 0 && picked != q.answer,
        child: LayoutBuilder(builder: (context, box) {
          final n = q.options.length, w = box.maxWidth;
          if (isDuel(q)) return _duel(context, box);
          if (!q.grid) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < n; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 9), child: _line(i)),
            ]);
          }
          final many = n > 6;
          final across = many ? (w / 84).floor().clamp(4, 9) : 2;
          final gap = many ? 7.0 : 11.0, size = (w - gap * (across - 1)) / across;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (var i = 0; i < n; i++) SizedBox(width: size - 0.01, height: many ? size + 22 : (size * 0.82).clamp(116.0, 236.0), child: _face(i, many)),
          ]);
        }),
      );

  (bool right, bool mine, bool done) _state(int i) => (i == q.answer, i == picked, picked >= 0);

  Widget _frame(int i, Widget child, {double cut = 12}) {
    final (right, mine, done) = _state(i);
    final c = !done ? VColors.white.withValues(alpha: 0.13) : right ? VColors.green : mine ? VColors.red : VColors.line;
    return Semantics(
      button: true,
      label: q.options[i].label,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: done && !right && !mine ? 0.4 : 1,
        child: Material(
          color: done && right ? const Color(0xFF12382E) : done && mine ? const Color(0xFF3B1820) : const Color(0xF0171E27),
          shape: cutShape(cut: cut, side: BorderSide(color: c, width: done && (right || mine) ? 2 : 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: done ? null : () => onPick(i), hoverColor: tint.withValues(alpha: 0.16), child: child),
        ),
      ),
    );
  }

  Widget _mark(int i, {double size = 30}) {
    final (right, mine, done) = _state(i);
    final shown = done && (right || mine);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(color: shown ? (right ? VColors.green : VColors.red) : tint.withValues(alpha: 0.22), shape: cutShape(cut: size * 0.22, side: BorderSide(color: shown ? Colors.transparent : tint.withValues(alpha: 0.75)))),
      child: shown ? Icon(right ? Icons.check : Icons.close, size: size * 0.6, color: VColors.black) : Text('${i + 1}', style: VText.d(size * 0.52, weight: FontWeight.w900, color: VColors.white)),
    );
  }

  Widget _line(int i) {
    final o = q.options[i];
    return _frame(
      i,
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 9, 15, 9),
          child: Row(children: [
            _mark(i),
            const SizedBox(width: 13),
            if (o.image.isNotEmpty) ...[
              SizedBox(width: 38, height: 38, child: o.round ? ClipOval(child: webImage(o.image, fit: BoxFit.cover, filterQuality: FilterQuality.high)) : webImage(o.image, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
              const SizedBox(width: 12),
            ],
            Expanded(child: Text(o.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(16.5, weight: FontWeight.w700, height: 1.25))),
          ]),
        ),
      ),
    );
  }

  Widget _picture(MiniOpt o, {bool many = false}) => o.portrait.isNotEmpty && !many
      ? LayoutBuilder(
          builder: (context, box) => ClipRect(
            child: OverflowBox(
              maxWidth: box.maxHeight * 2.1,
              maxHeight: box.maxHeight * 2.1,
              alignment: const Alignment(0, -0.82),
              child: webImage(o.portrait, fallbacks: [o.image], fit: BoxFit.contain, filterQuality: FilterQuality.high, cacheHeight: 900),
            ),
          ),
        )
      : o.round && many
          ? webImage(o.image, fit: BoxFit.cover, filterQuality: FilterQuality.high)
          : Padding(padding: EdgeInsets.all(many ? 4 : 12), child: webImage(o.image, fit: BoxFit.contain, filterQuality: FilterQuality.high));

  Widget _face(int i, bool many) {
    final o = q.options[i];
    final name = Text(o.label, textAlign: many ? TextAlign.center : TextAlign.start, maxLines: many ? 1 : 2, overflow: TextOverflow.ellipsis, style: VText.b(many ? 12 : 14.5, weight: FontWeight.w700, height: 1.15));
    if (many) {
      return _frame(i, Column(children: [Expanded(child: SizedBox(width: double.infinity, child: _picture(o, many: true))), SizedBox(height: 22, child: Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: name)))]), cut: 8);
    }
    return _frame(
      i,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: ColoredBox(color: tint.withValues(alpha: 0.09), child: _picture(o))),
        Padding(padding: const EdgeInsets.fromLTRB(9, 8, 9, 9), child: Row(children: [_mark(i, size: 24), const SizedBox(width: 9), Expanded(child: name)])),
      ]),
    );
  }

  Widget _duel(BuildContext context, BoxConstraints box) {
    // Skins and guns are wide, so a phone puts one over the other.
    final tall = box.maxWidth < 620;
    Widget one(int i) {
      final o = q.options[i];
      final Item? it = o.item;
      final (_, _, done) = _state(i);
      return Expanded(
        child: _frame(
          i,
          Container(
            decoration: BoxDecoration(gradient: RadialGradient(radius: 0.9, colors: [(it == null ? tint : itemColor(it)).withValues(alpha: 0.26), Colors.transparent])),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => Center(
                    child: it != null
                        ? Art(it, height: room.maxHeight.clamp(40, 300).toDouble())
                        : SizedBox(height: room.maxHeight.clamp(40, 250).toDouble(), child: webImage(o.image, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _mark(i, size: 26),
                const SizedBox(width: 10),
                Flexible(child: Text(o.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.d(tall ? 20 : 24, weight: FontWeight.w900))),
              ]),
              if (o.value.isNotEmpty)
                AnimatedSize(duration: const Duration(milliseconds: 180), child: done ? Padding(padding: const EdgeInsets.only(top: 4), child: Text(o.value, style: VText.d(20, weight: FontWeight.w900, color: VColors.gold))) : const SizedBox(width: double.infinity)),
            ]),
          ),
          cut: 18,
        ),
      );
    }

    final vs = SizedBox(
      width: tall ? double.infinity : 56,
      height: tall ? 26 : double.infinity,
      child: Center(child: Text('or', style: VText.d(21, weight: FontWeight.w900, color: VColors.muted))),
    );
    final kids = [one(0), vs, one(1)];
    return tall ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids) : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids);
  }
}

/// The main button of a game, as wide as its column.
class GameButton extends StatelessWidget {
  const GameButton(this.label, {super.key, required this.onTap, required this.color, this.icon});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final ink = color.computeLuminance() > 0.35 ? VColors.black : VColors.white;
    return FilledButton(
      style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: ink, padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 20), shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(11), bottomLeft: Radius.circular(11)))),
      onPressed: onTap,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
        Text(label, style: VText.d(19, weight: FontWeight.w900, color: onTap == null ? VColors.muted : ink)),
      ]),
    );
  }
}

/// The number keys pick answers.
Map<LogicalKeyboardKey, VoidCallback> answerKeys(int n, ValueChanged<int> pick) => {
      for (final (i, k) in const [
        LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
      ].indexed)
        if (i < n) k: () => pick(i),
    };

/// A face to pick, with its name. [mark]: right or wrong once it's known.
class FaceTile extends StatelessWidget {
  const FaceTile(this.image, this.name, {super.key, this.mark, this.onTap, this.big = false});
  final String image, name;
  final bool? mark;
  final VoidCallback? onTap;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final c = mark == null ? VColors.white.withValues(alpha: 0.13) : mark! ? VColors.green : VColors.red;
    return Opacity(
      opacity: mark == false ? 0.4 : 1,
      child: Material(
        color: Color.alphaBlend(mark == null ? Colors.transparent : c.withValues(alpha: 0.24), const Color(0xF0171E27)),
        shape: cutShape(cut: big ? 12 : 8, side: BorderSide(color: c, width: mark == null ? 1.2 : 2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: mark == null ? onTap : null,
          child: Column(children: [
            Expanded(child: webImage(image, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
            Padding(padding: EdgeInsets.fromLTRB(3, 1, 3, big ? 8 : 4), child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(big ? 14.5 : 12, weight: FontWeight.w700, height: 1.2))),
          ]),
        ),
      ),
    );
  }
}
