// The per-store display switches (Daily Store, Night Market, Accessories):
// ratings on offers (off by default) and wished marks (on by default).
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import 'theme.dart';

/// A small menu with the display switches of one store.
class StoreDisplayMenu extends StatelessWidget {
  const StoreDisplayMenu({super.key, required this.scope, this.color});
  final String scope;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = StorePrefs.instance;
    return PopupMenuButton<String>(
      tooltip: 'What to show on offers',
      icon: Icon(Icons.visibility_outlined, color: color),
      onSelected: (k) => p.put(k, !p.on(k)),
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, height: 30, child: Text('SHOW ON OFFERS', style: VText.m(10))),
        CheckedPopupMenuItem(value: 'rate.$scope', checked: p.on('rate.$scope'), enabled: p.on('rate.show') && p.on('rate.cards'), child: const Text('Ratings')),
        CheckedPopupMenuItem(value: 'wish.$scope', checked: p.on('wish.$scope'), child: const Text('Wished items')),
      ],
    );
  }
}

/// Whether wished items get their mark in [scope].
bool showWished(String scope) => StorePrefs.instance.on('wish.$scope');
