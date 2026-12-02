import 'package:flutter/material.dart';

import '../data/app_data.dart';
import '../data/catalog.dart';
import '../data/cloud.dart';
import '../platform/updater.dart';
import '../riot/riot_accounts.dart';
import '../engine/engine.dart' show fmt;
import 'theme.dart';

/// Gives every screen the app's data, catalog and cloud sync.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.data, required this.catalog, required this.cloud, required this.cloudAvailable,
      required this.riot, required this.updater, required super.child});
  final AppData data;
  final Catalog catalog;
  final CloudSync cloud;
  final RiotAccounts riot;
  final Updater updater;
  final bool cloudAvailable;

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;
  @override
  bool updateShouldNotify(AppScope old) => false;
}

/// Rebuilds when data, catalog or sync status change.
class Live extends StatelessWidget {
  const Live({super.key, required this.builder});
  final Widget Function(BuildContext context, AppScope s) builder;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(listenable: Listenable.merge([s.data, s.catalog, s.cloud, s.riot, s.updater]), builder: (c, _) => builder(c, s));
  }
}

String vpText(num? v) => v == null ? '? VP' : '${fmt(v)} VP';

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text('// ${text.toUpperCase()}', style: const TextStyle(color: VColors.red, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w600));
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.accent});
  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: VColors.panel,
          border: Border(
            left: BorderSide(color: accent ?? VColors.line, width: accent != null ? 3 : 1),
            top: const BorderSide(color: VColors.line),
            right: const BorderSide(color: VColors.line),
            bottom: const BorderSide(color: VColors.line),
          ),
        ),
        padding: padding,
        child: child,
      );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.size = 22, this.color});
  final String text;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(),
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: 1.2, height: 1.05, color: color ?? VColors.text));
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 12});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: VColors.muted, fontSize: size, height: 1.4));
}

class Badge2 extends StatelessWidget {
  const Badge2(this.label, this.color, {super.key, this.small = false});
  final String label;
  final Color color;
  final bool small;
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: small ? 6 : 10, vertical: small ? 3 : 5),
        color: color,
        child: Text(label, style: TextStyle(color: const Color(0xFF0B0F14), fontWeight: FontWeight.w900, fontSize: small ? 10 : 12, letterSpacing: 1)),
      );
}

class Art extends StatelessWidget {
  const Art(this.item, {super.key, this.height = 90, this.fit = BoxFit.contain});
  final Item item;
  final double height;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final fallback = SizedBox(height: height, child: const Center(child: Text('ARTWORK UNAVAILABLE', style: TextStyle(color: VColors.muted, fontSize: 10, letterSpacing: 1))));
    if (item.icon.isEmpty) return fallback;
    return SizedBox(
      height: height,
      child: Image.network(item.icon, fit: fit, errorBuilder: (_, __, ___) => fallback,
          loadingBuilder: (c, child, p) => p == null ? child : SizedBox(height: height, child: const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))),
    );
  }
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String ok = 'CONFIRM', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
      content: Text(message),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r == true;
}

Future<String?> askText(BuildContext context, {required String title, String initial = '', String hint = '', bool number = false}) async {
  final ctl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: VColors.panel,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
      content: TextField(controller: ctl, autofocus: true, keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(c, v)),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('CANCEL')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('SAVE')),
      ],
    ),
  );
  return r;
}
