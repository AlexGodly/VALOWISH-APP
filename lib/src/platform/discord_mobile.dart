// VALOWISH 10.0: Discord status on phones. Discord's official way is its Social
// SDK with account linking; until that SDK is part of the build, phones explain
// it and the computer apps show your status through the Discord app.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class DiscordMobile extends ChangeNotifier {
  DiscordMobile._();
  static final DiscordMobile instance = DiscordMobile._();

  /// Whether this build can link Discord on this phone.
  bool get available => false;
  bool linked = false, androidBackground = false;
  String user = '';
  String status = 'Discord status on phones needs Discord\'s Social SDK in VALOWISH. On your PC it already works through the Discord app.';

  Future<void> link(BuildContext context) async {}
  Future<void> unlink() async {}
  Future<void> settingsChanged() async {}
}
