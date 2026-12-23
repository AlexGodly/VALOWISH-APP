// 12.0: "Apply to my account": puts a crosshair in the Riot account's crosshair
// list and makes it the one in use. When the game's 15 slots are full, you pick
// the slot to swap out (pinned slots are never swapped), or VALOWISH replaces
// the least used one if you set it to.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/crosshair.dart';
import '../data/crosshair_library.dart';
import '../data/game_settings.dart';
import '../data/game_settings_service.dart';
import '../riot/riot_client.dart';
import 'crosshair_view.dart';
import 'theme.dart';
import 'widgets.dart';

Future<bool> applyCrosshair(BuildContext context, String name, Crosshair x) async {
  final s = AppScope.of(context);
  final a = s.riot.active;
  if (a == null || a.needsSignIn) {
    toast(context, 'Sign in with a Riot account to use crosshairs on it.');
    return false;
  }
  final store = GameSettingsStore.instance;
  final settings = await store.load(s.riot.client, a, fresh: true);
  if (!context.mounted) return false;
  if (settings == null) {
    toast(context, store.errorOf(a.puuid) ?? 'Couldn\'t read the account\'s settings.');
    return false;
  }
  final there = store.slotOf(a.puuid, x.code);
  int? replace;
  if (there < 0 && settings.crosshairs.length >= kGameCrosshairSlots) {
    final pins = await store.pins(a.puuid);
    final p = await SharedPreferences.getInstance();
    final lib = CrosshairLibrary(s.data);
    final free = [for (var i = 0; i < settings.crosshairs.length; i++) if (!pins.contains(i)) i];
    if (free.isEmpty) {
      if (context.mounted) toast(context, 'All 15 slots are pinned. Unpin one in In-game settings first.');
      return false;
    }
    if (p.getBool(GameSettingsStore.replaceLeastUsedKey) == true) {
      int used(int i) => lib.find(settings.crosshairs[i].crosshair.code)?.used ?? 0;
      free.sort((a, b) => used(a).compareTo(used(b)));
      replace = free.first;
    } else {
      if (!context.mounted) return false;
      replace = await pickSlotToReplace(context, settings, pins);
      if (replace == null) return false;
    }
  }
  if (!context.mounted) return false;
  final ok = await confirm(
    context,
    title: 'USE "${name.toUpperCase()}"?',
    ok: 'USE IT',
    message: there >= 0
        ? 'It\'s already slot ${there + 1} on ${a.riotId}: VALOWISH makes it the one in use.'
        : replace != null
            ? 'It replaces "${settings.crosshairs[replace].name}" (slot ${replace + 1}) on ${a.riotId}. That one stays in your VALOWISH library.'
            : 'It\'s added to ${a.riotId}\'s crosshairs (slot ${settings.crosshairs.length + 1} of 15) and used.'
                '\n\nVALOWISH backs up your settings first. If VALORANT is open, restart it to see the change.',
  );
  if (!ok || !context.mounted) return false;
  try {
    await store.apply(s.riot.client, a, name, x, replace: replace);
    // Whatever goes in the game is also kept in your library.
    final lib = CrosshairLibrary(s.data);
    lib.add(name, x.code);
    lib.markUsed(x.code);
    if (context.mounted) toast(context, '"$name" is your crosshair on ${a.riotId}');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, e is RiotException ? e.message : 'Couldn\'t change the crosshair: $e');
    return false;
  }
}

/// Lets you choose which of the 15 game crosshairs to swap out.
Future<int?> pickSlotToReplace(BuildContext context, GameSettings s, Set<int> pins) => showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VColors.panel,
      builder: (context) {
        final list = s.crosshairs;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (context, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 16, 16, 30), children: [
            Text('ALL 15 SLOTS ARE FULL', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Muted('Pick the one to replace. It stays in your VALOWISH library, so you can put it back anytime. Pinned slots can\'t be replaced.', size: 12),
            const SizedBox(height: 12),
            for (var i = 0; i < list.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Opacity(
                  opacity: pins.contains(i) ? 0.45 : 1,
                  child: Material(
                    color: VColors.panel2,
                    shape: cutShape(cut: 8, side: const BorderSide(color: VColors.line)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: pins.contains(i) ? null : () => Navigator.pop(context, i),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(children: [
                          SizedBox(width: 88, height: 56, child: CrosshairView(crosshair: list[i].crosshair, zoom: 2, radius: 6)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(list[i].name, style: VText.b(14, weight: FontWeight.w800)),
                              Text('SLOT ${i + 1}${i == s.crosshairInUse ? ' · IN USE' : ''}${pins.contains(i) ? ' · PINNED' : ''}', style: VText.m(9)),
                            ]),
                          ),
                          Icon(pins.contains(i) ? Icons.push_pin : Icons.swap_horiz, color: pins.contains(i) ? VColors.gold : VColors.muted),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        );
      },
    );
