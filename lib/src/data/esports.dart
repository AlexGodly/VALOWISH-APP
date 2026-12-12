// Esports items (Champions, VCT events and team capsules), recognised by name
// because Riot's data has no esports flag — the same rules as the website.
import 'catalog.dart';

const Map<String, String> kTeamAbbr = {
  '100T': '100 Thieves', 'C9': 'Cloud9', 'SEN': 'Sentinels', 'NRG': 'NRG', 'EG': 'Evil Geniuses', 'LOUD': 'LOUD', 'FUR': 'FURIA', 'FURIA': 'FURIA',
  'MIBR': 'MIBR', 'KRU': 'KRÜ', 'KRÜ': 'KRÜ', 'LEV': 'Leviatán', 'G2': 'G2 Esports', 'FNC': 'Fnatic', 'TL': 'Team Liquid', 'NAVI': 'NAVI',
  'TH': 'Team Heretics', 'KC': 'Karmine Corp', 'VIT': 'Team Vitality', 'FUT': 'FUT Esports', 'BBL': 'BBL Esports', 'GX': 'GIANTX',
  'M8': 'Gentle Mates', 'APK': 'Apeks', 'PRX': 'Paper Rex', 'DRX': 'DRX', 'T1': 'T1', 'GEN': 'Gen.G', 'GENG': 'Gen.G', 'ZETA': 'ZETA DIVISION',
  'DFM': 'DetonatioN FocusMe', 'GE': 'Global Esports', 'TLN': 'Talon Esports', 'RRQ': 'Rex Regum Qeon', 'TS': 'Team Secret', 'BME': 'BOOM Esports',
  'NS': 'Nongshim RedForce', 'EDG': 'EDward Gaming', 'FPX': 'FunPlus Phoenix', 'BLG': 'Bilibili Gaming', 'JDG': 'JD Gaming', 'AG': 'All Gamers',
  'NOVA': 'Nova Esports', 'TEC': 'Titan Esports Club', 'TE': 'Trace Esports', 'DRG': 'Dragon Ranger Gaming', 'WOL': 'Wolves Esports',
  'XLG': 'Xi Lai Gaming', 'TYL': 'TYLOO', 'TYLOO': 'TYLOO', '2G': '2Game Esports', 'KOI': 'KOI', 'ULF': 'ULF Esports', 'MKOI': 'KOI',
};

const List<String> kTeamNames = [
  '100 Thieves', 'Cloud9', 'Evil Geniuses', 'FURIA', 'MIBR', 'KRÜ', 'Leviatán', 'G2 Esports', 'Fnatic', 'Team Liquid', 'Natus Vincere',
  'Team Heretics', 'Karmine Corp', 'Team Vitality', 'FUT Esports', 'BBL Esports', 'GIANTX', 'Gentle Mates', 'Paper Rex', 'Gen.G',
  'ZETA DIVISION', 'DetonatioN FocusMe', 'Global Esports', 'Talon Esports', 'Rex Regum Qeon', 'Team Secret', 'BOOM Esports',
  'Nongshim RedForce', 'EDward Gaming', 'FunPlus Phoenix', 'Bilibili Gaming', 'JD Gaming', 'All Gamers', 'Nova Esports',
  'Titan Esports Club', 'Trace Esports', 'Dragon Ranger Gaming', 'Wolves Esports', 'Xi Lai Gaming', 'TYLOO', '2Game Esports',
];
const List<String> kTeamCased = ['Sentinels', 'NRG', 'LOUD', 'NAVI', 'DRX', 'T1', 'Apeks'];

final Map<String, String> _memo = {};
final _champ = RegExp(r'\bChampions(?:\s+(20\d\d))?\b', caseSensitive: false);
final _lockin = RegExp(r'LOCK\s*//\s*IN', caseSensitive: false);
final _vct = RegExp(r'\bVCT\s?(\d{2,4})?\s*[x×]\s*([A-Za-zÀ-ÿ0-9.]+)', caseSensitive: false);
final _vctWord = RegExp(r'\bVCT\b');
final _masters = RegExp(r'\bMasters\s+(Tokyo|Madrid|Shanghai|Toronto|Bangkok|Reykjav[ií]k|Berlin|Copenhagen|London|Santiago)\b', caseSensitive: false);
final _gc = RegExp(r'\bGame Changers\b', caseSensitive: false);
final _sol = RegExp(r'Sentinels of Light', caseSensitive: false);

String esportsGroup(Item item) {
  if (item.id.isEmpty) return '';
  final hit = _memo[item.id];
  if (hit != null) return hit;
  final n = item.name;
  var g = '';
  final champ = _champ.firstMatch(n);
  if (champ != null) {
    g = champ.group(1) != null ? 'Champions ${champ.group(1)}' : 'Champions 2021';
  } else if (_lockin.hasMatch(n)) {
    g = 'VCT LOCK//IN';
  } else {
    final vct = _vct.firstMatch(n);
    if (vct != null) {
      final raw = vct.group(2)!;
      g = kTeamAbbr[raw.toUpperCase()] ?? kTeamAbbr[raw] ?? raw;
    } else if (_vctWord.hasMatch(n)) {
      g = 'VCT';
    } else if (_masters.hasMatch(n)) {
      g = RegExp(r'\bMasters\s+\S+', caseSensitive: false).firstMatch(n)![0]!.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
    } else if (_gc.hasMatch(n)) {
      g = 'Game Changers';
    } else {
      final full = kTeamNames.where((t) => RegExp('(^|[^\\w])${RegExp.escape(t)}(\$|[^\\w])', caseSensitive: false).hasMatch(n)).firstOrNull;
      if (full != null) {
        g = full;
      } else if (!_sol.hasMatch(n)) {
        final cased = kTeamCased.where((t) => RegExp('(^|[^\\w])$t(\$|[^\\w])').hasMatch(n)).firstOrNull;
        if (cased != null) g = cased;
      }
    }
  }
  _memo[item.id] = g;
  return g;
}

bool isEsports(Item item) => esportsGroup(item).isNotEmpty;

class EsportsGroup {
  EsportsGroup(this.name, this.items);
  final String name;
  final List<Item> items;
}

/// Champions first (newest year first), then VCT events, then teams A–Z.
List<EsportsGroup> esportsGroups(Iterable<Item> all) {
  final map = <String, List<Item>>{};
  for (final x in all) {
    final g = esportsGroup(x);
    if (g.isEmpty) continue;
    (map[g] ??= []).add(x);
  }
  (int, int) rank(String g) {
    final c = RegExp(r'^Champions (\d{4})').firstMatch(g);
    if (c != null) return (0, -int.parse(c.group(1)!));
    if (RegExp(r'^VCT|^Masters|^Game Changers').hasMatch(g)) return (1, 0);
    return (2, 0);
  }
  final out = [for (final e in map.entries) EsportsGroup(e.key, e.value)];
  out.sort((a, b) {
    final x = rank(a.name), y = rank(b.name);
    if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
    if (x.$2 != y.$2) return x.$2.compareTo(y.$2);
    return a.name.compareTo(b.name);
  });
  return out;
}
