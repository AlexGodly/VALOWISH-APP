// People by username: their picture and background anywhere, and one tap to
// their profile (36.0: one profile, nothing to choose).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/rewards.dart';
import '../data/multiplayer.dart' show isBot, kMpBots;
import '../data/people.dart';
import '../data/tcg_book.dart' show cardItem, TcgBook, tcgGameOf;
import 'collectors.dart' show collectorPic, BgImage, bgArt, parseBg;
import 'profile_page.dart' show openProfile;
import 'theme.dart';
import 'widgets.dart';

/// 41.0: each bot in Multiplayer has its own colour.
Color botColor(String name) {
  const all = [0xFF3E8E7E, 0xFFB4553F, 0xFF4F5FB0, 0xFF9A7B2E, 0xFF7B4FA3, 0xFF3B83A8, 0xFFA34A72, 0xFF5F8A3C];
  final i = kMpBots.indexWhere((b) => 'bot:${b.toLowerCase()}' == name);
  return Color(all[i < 0 ? 0 : i % all.length]);
}

/// Someone's picture by username.
class PersonPic extends StatelessWidget {
  const PersonPic(this.username, {super.key, this.size = 44, this.border, this.pfp = ''});
  final String username, pfp;
  final double size;
  final Color? border;
  @override
  Widget build(BuildContext context) => isBot(username)
      ? Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: botColor(username), border: Border.all(color: border ?? VColors.lineHi, width: 1.5)),
          child: Icon(Icons.smart_toy, size: size * 0.6, color: Colors.white),
        )
      : ListenableBuilder(
        listenable: People.instance,
        builder: (context, _) => collectorPic(AppScope.of(context), pfp.isNotEmpty ? pfp : People.instance.pfp(username), size: size, border: border),
      );
}

/// A saved background ("id@x,y,zoom") as a picture.
Widget bgOf(BuildContext context, String raw) {
  final s = AppScope.of(context), bg = parseBg(raw);
  if (bg.id.isEmpty) return const SizedBox.shrink();
  if (bg.id.startsWith('tcg:')) TcgBook.instance.ensure(tcgGameOf(bg.id));
  if (bg.id.contains(':') && !bg.id.startsWith('tcg:')) s.catalog.ensure(bg.id.split(':').first);
  final it = cardItem(s.catalog, bg.id);
  return it.known && bgArt(it).isNotEmpty ? BgImage(item: it, url: bgArt(it), bg: bg) : const SizedBox.shrink();
}

/// Opens someone's profile, on a tab when you came from there.
Future<void> openPerson(BuildContext context, String username, {String tab = ''}) async {
  if (isBot(username)) return;
  if (cleanUser(username).toLowerCase() != AppScope.of(context).cloud.username.toLowerCase()) Rewards.instance.player(cleanUser(username));
  await openProfile(context, cleanUser(username), tab: tab);
}

/// Whose profile a Riot account opens ('' when they aren't on VALOWISH or keep
/// it to themselves). Asked once per account.
final Map<String, Future<String>> _owners = {};
Future<String> riotOwner(String puuid) => _owners.putIfAbsent(puuid, () async {
      try {
        return '${await Supabase.instance.client.rpc('vw_riot_owner', params: {'riot_puuid': puuid}) ?? ''}';
      } catch (_) {
        _owners.remove(puuid);
        return '';
      }
    });
