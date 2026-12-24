// In-game settings: since 12.0 this opens Game settings (Profile › Game settings).
// Backups made by earlier versions on this device are moved into the new list.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../data/game_settings_service.dart';
import 'crosshair_library_screen.dart' show CrosshairLibraryScreen;

class InGameSettingsScreen extends StatefulWidget {
  const InGameSettingsScreen({super.key});
  @override
  State<InGameSettingsScreen> createState() => _InGameSettingsScreenState();
}

class _InGameSettingsScreenState extends State<InGameSettingsScreen> {
  @override
  void initState() {
    super.initState();
    migrateOldSettingsBackups();
  }

  @override
  Widget build(BuildContext context) => const CrosshairLibraryScreen(tab: 'account');
}

/// Moves backups kept by 1.8–11.x (a file on this device) into Game settings › Backups.
Future<void> migrateOldSettingsBackups() async {
  if (kIsWeb) return;
  try {
    final f = File('${(await getApplicationSupportDirectory()).path}/ingame_settings_backups_v1.json');
    if (!await f.exists()) return;
    final list = jsonDecode(await f.readAsString()) as List;
    final store = GameSettingsStore.instance;
    await store.loadBackups();
    for (final j in list.whereType<Map>()) {
      final b = SettingsBackup.fromJson(j);
      if (b != null && !store.backups.any((x) => x.blob == b.blob)) await store.addBackup(b);
    }
    await f.rename('${f.path}.moved');
  } catch (_) {}
}
