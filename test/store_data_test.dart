import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:valowish/src/data/app_data.dart';
import 'package:valowish/src/data/bridge.dart';
import 'package:valowish/src/data/catalog.dart';
import 'package:valowish/src/data/prices.dart';
import 'package:valowish/src/data/shop_history.dart';
import 'package:valowish/src/riot/riot_client.dart';
import 'package:valowish/src/ui/cosmetics.dart';

Item _skin(String id, String name, String weapon, {String tier = '60bca009-4182-7998-dee7-b8a2558dc369', String tierName = 'Premium Edition'}) =>
    Item(id: id, kind: 'skins', name: name, weapon: weapon, tier: tier, tierName: tierName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Skin images (no more X)', () {
    test('uses the first level icon first (the skin icon can be a grey X placeholder)', () {
      expect(skinImage({'displayIcon': 'x', 'levels': [{'displayIcon': 'd'}], 'chromas': [{'fullRender': 'b'}]}), 'd');
      expect(skinImage({'displayIcon': 'a', 'chromas': [{'fullRender': 'b'}]}), 'b');
      expect(skinImage({'displayIcon': 'a'}), 'a');
    });
    test('falls back to the first variant, the skin icon, the variant icon, then the weapon', () {
      expect(skinImage({'displayIcon': null, 'chromas': [{'fullRender': 'b', 'displayIcon': 'c'}]}), 'b');
      expect(skinImage({'chromas': [{'fullRender': null, 'displayIcon': 'c'}]}), 'c');
      expect(skinImage({'chromas': [], 'levels': [{'displayIcon': 'd'}]}), 'd');
      expect(skinImage({'chromas': [], 'levels': [{'displayIcon': null}]}, weaponIcon: 'w'), 'w');
    });
  });

  group('Real prices', () {
    final d = AppData();
    final vandal = _skin('v1', 'Reaver Vandal', 'Vandal');
    final bp = Item(id: 'bp1', kind: 'skins', name: 'Battle Vandal', weapon: 'Vandal');

    test('Riot first, then op.gg, never a guess', () {
      PriceBook.instance.seed(riot: {'v1': 1775}, shared: {'v1': 1700, 'x': 875});
      expect(priceOf(d, vandal), 1775);
      PriceBook.instance.seed(shared: {'v1': 1700});
      expect(priceOf(d, vandal), 1700);
      PriceBook.instance.seed();
      expect(priceOf(d, vandal), isNull);
      expect(priceLabel(d, vandal), 'Price unknown');
    });

    test('skins without an edition are not sold', () {
      PriceBook.instance.seed();
      expect(priceLabel(d, bp), 'Not sold');
    });

    test('your own price wins', () {
      PriceBook.instance.seed(riot: {'v1': 1775});
      d.setCustomPrice('v1', 1000);
      expect(priceOf(d, vandal), 1000);
      d.setCustomPrice('v1', null);
      expect(priceOf(d, vandal), 1775);
    });

    test('rotation comes from Riot\'s offer list', () {
      PriceBook.instance.seed();
      expect(PriceBook.instance.inRotation('v1'), isNull);
      final many = {'v1', for (var i = 0; i < 60; i++) 's$i'};
      PriceBook.instance.seed(riot: {'v1': 1775}, rotation: many);
      expect(PriceBook.instance.inRotation('v1'), isTrue);
      expect(PriceBook.instance.inRotation('v2'), isFalse);
      // Today's 4 offers alone never make every other skin "limited".
      PriceBook.instance.seed();
      PriceBook.instance.addRiotPrices({'v1': 1775, 'v3': 875});
      expect(PriceBook.instance.inRotation('v2'), isNull);
    });
  });

  group('List filters and sorting', () {
    final d = AppData();
    final items = [
      _skin('a', 'Zeta Vandal', 'Vandal'),
      _skin('b', 'Alpha Phantom', 'Phantom', tier: '411e4a55-4e59-7757-41f0-86a53f101bb5', tierName: 'Ultra Edition'),
      _skin('c', 'Mid Classic', 'Classic', tier: '12683d76-48d7-84a3-4e09-6985794f0445', tierName: 'Select Edition'),
    ];
    setUp(() => PriceBook.instance.seed(riot: {'a': 1775, 'b': 2475, 'c': 875}, rotation: {'a', 'c', for (var i = 0; i < 60; i++) 'x$i'}));

    test('weapon and tier filters combine', () {
      expect(applyBrowser(items, BrowserPrefs(weapons: {'Vandal', 'Phantom'}), d).map((x) => x.id), ['a', 'b']);
      expect(applyBrowser(items, BrowserPrefs(editions: {'Ultra'}), d).map((x) => x.id), ['b']);
    });

    test('in rotation / not in rotation', () {
      expect(applyBrowser(items, BrowserPrefs(rotation: RotationFilter.inRotation), d).map((x) => x.id), ['a', 'c']);
      expect(applyBrowser(items, BrowserPrefs(rotation: RotationFilter.notInRotation), d).map((x) => x.id), ['b']);
    });

    test('sorting by name, price and weapon, both ways', () {
      expect(applyBrowser(items, BrowserPrefs(sort: SortBy.name), d).map((x) => x.id), ['b', 'c', 'a']);
      expect(applyBrowser(items, BrowserPrefs(sort: SortBy.price, ascending: false), d).map((x) => x.id), ['b', 'a', 'c']);
      expect(applyBrowser(items, BrowserPrefs(sort: SortBy.weapon), d, weaponOrder: ['Classic', 'Phantom', 'Vandal']).map((x) => x.id), ['c', 'b', 'a']);
    });

    test('search matches name, weapon and edition', () {
      expect(applyBrowser(items, BrowserPrefs(), d, query: 'ultra').map((x) => x.id), ['b']);
      expect(applyBrowser(items, BrowserPrefs(), d, query: 'classic').map((x) => x.id), ['c']);
    });

    test('preferences survive saving', () {
      final p = BrowserPrefs.fromJson(BrowserPrefs(mode: ViewMode.list, columns: 4, sort: SortBy.price, ascending: false,
          weapons: {'Vandal'}, editions: {'Ultra'}, rotation: RotationFilter.owned).toJson());
      expect([p.mode, p.columns, p.sort, p.ascending, p.weapons, p.editions, p.rotation, p.filterCount],
          [ViewMode.list, 4, SortBy.price, false, {'Vandal'}, {'Ultra'}, RotationFilter.owned, 2]);
    });
  });

  group('Riot store', () {
    test('reads featured bundles, accessories and the Night Market', () {
      final s = Storefront.parse({
        'SkinsPanelLayout': {
          'SingleItemStoreOffers': [
            {'Cost': {kVpCurrency: 1775}, 'Rewards': [{'ItemTypeID': kSkinLevelType, 'ItemID': 'L1'}]},
          ],
          'SingleItemOffersRemainingDurationInSeconds': 3600,
        },
        'FeaturedBundle': {
          'Bundles': [
            {
              'DataAssetID': 'B-1',
              'Items': [
                {'Item': {'ItemTypeID': kSkinLevelType, 'ItemID': 'S1'}, 'BasePrice': 2675, 'DiscountPercent': 0.33, 'DiscountedPrice': 1792},
                {'Item': {'ItemTypeID': '3f296c07-64c3-494c-923b-fe692a4fa1bd', 'ItemID': 'C1'}, 'BasePrice': 375, 'DiscountedPrice': 0, 'IsPromoItem': true},
              ],
              'TotalBaseCost': {kVpCurrency: 3050},
              'TotalDiscountedCost': {kVpCurrency: 1792},
              'TotalDiscountPercent': 0.41,
              'DurationRemainingInSeconds': 90000,
            },
          ],
        },
        'AccessoryStore': {
          'AccessoryStoreOffers': [
            {'Offer': {'Cost': {kKingdomCurrency: 3000}, 'Rewards': [{'ItemTypeID': 'd5f120f8-ff8c-4aac-92ea-f2b5acbe9475', 'ItemID': 'SP'}]}},
          ],
          'AccessoryStoreRemainingDurationInSeconds': 500000,
        },
        'BonusStore': {
          'BonusStoreOffers': [
            {'Offer': {'Cost': {kVpCurrency: 2175}, 'Rewards': [{'ItemTypeID': kSkinLevelType, 'ItemID': 'N1'}]}, 'DiscountPercent': 40, 'DiscountCosts': {kVpCurrency: 1305}},
          ],
          'BonusStoreRemainingDurationInSeconds': 1000,
        },
      });
      expect(s.daily.single.cost, 1775);
      final b = s.bundles.single;
      expect([b.id, b.price, b.baseTotal, b.discount, b.secondsLeft], ['b-1', 1792, 3050, 41, 90000]);
      expect(b.items.first.discount, 33);
      expect(b.items.last.kind, 'playercards');
      expect(b.items.last.promo, isTrue);
      expect([s.accessories.single.kind, s.accessories.single.cost], ['sprays', 3000]);
      expect([s.nightMarket.single.discountedCost, s.nightMarket.single.discountPercent], [1305, 40]);
      expect(FeaturedBundle.fromJson(b.toJson()).items.length, 2);
    });
  });

  group('Shop History', () {
    const me = 'p1';
    setUp(() => ShopHistory.instance.seed(me, [
          ShopDay(date: '2026-12-01', daily: ['a', 'b', 'c', 'd']),
          ShopDay(date: '2026-12-03', daily: ['a', 'e', 'f', 'g'], how: 'auto'),
          ShopDay(date: '2026-12-05', daily: ['h', 'i', 'j', 'a']),
        ]));

    test('counts how often a skin was in the shop', () {
      final s = ShopHistory.instance.seen(me, 'a');
      expect([s.count, s.last, s.first], [3, '2026-12-05', '2026-12-01']);
      expect(ShopHistory.instance.seen(me, 'a', before: '2026-12-05').count, 2);
      expect(ShopHistory.instance.seen(me, 'zzz').count, 0);
    });

    test('statistics for a period', () {
      final st = ShopHistory.instance.stats(me, from: '2026-12-02', wishlist: {'e', 'h'}, weaponOf: (_) => 'Vandal');
      expect([st.days, st.offers, st.unique, st.wishlistHits, st.hitDays, st.app, st.auto], [2, 8, 7, 2, 2, 1, 1]);
      expect(st.byWeapon['Vandal'], 8);
      expect(st.mostSeen.single.key, 'a');
    });

    test('UTC day keys', () {
      expect(utcDay(DateTime.utc(2026, 12, 5, 23, 59)), '2026-12-05');
    });
  });
}
