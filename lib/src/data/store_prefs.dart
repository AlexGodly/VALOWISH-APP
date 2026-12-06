// Daily Store display choices on this device: the strategy feature as a whole,
// and the buying badges on the offers on their own.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorePrefs extends ChangeNotifier {
  StorePrefs._();
  static final StorePrefs instance = StorePrefs._();

  /// Strategy (presets, recommendations, buy/skip calls). Off = a plain store.
  bool strategy = true;
  /// The BUY NOW / SKIP / … badges on each offer.
  bool badges = true;

  bool get showBadges => strategy && badges;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    strategy = p.getBool('valowish_store_strategy') ?? true;
    badges = p.getBool('valowish_store_badges') ?? true;
    notifyListeners();
  }

  Future<void> set({bool? strategy, bool? badges}) async {
    if (strategy != null) this.strategy = strategy;
    if (badges != null) this.badges = badges;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool('valowish_store_strategy', this.strategy);
    await p.setBool('valowish_store_badges', this.badges);
  }
}
