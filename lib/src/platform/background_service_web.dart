// Web stand-in for background_service_io.dart: browsers have no background service.
class BackgroundService {
  static bool get supported => false;
  static void initPort() {}
  static Future<bool> apply({required bool hasAccounts}) async => false;
  static void screen({required bool visible, String account = '', String friend = ''}) {}
  static Future<bool> get running async => false;
  static void discordChanged({bool unlinked = false}) {}
  static Future<void> hideNotification() async {}
  static Future<void> discordLink() async {}
}
