import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;

import '../data/game_content.dart';
import '../riot/riot_accounts.dart';

/// Browsers can't load the Discord SDK, so the web app has no phone status.
class DiscordMobile extends ChangeNotifier {
  DiscordMobile._();
  static final DiscordMobile instance = DiscordMobile._();

  bool presenceHere = false;
  bool linked = false;
  bool expired = false;
  String user = '';
  String status = 'Not available in the browser';
  VoidCallback? onLinked;
  Future<void> Function()? onLinkRequest;
  static bool serviceSide = false;

  bool get androidBackground => false;
  bool get available => false;

  Future<void> resume() async {}
  Future<void> link([BuildContext? context]) async {}
  Future<void> unlink() async {}
  Future<void> start(RiotAccounts riot, GameContent content) async {}
  Future<void> stop() async {}
  Future<void> settingsChanged() async {}
  Future<void> update() async {}
}
