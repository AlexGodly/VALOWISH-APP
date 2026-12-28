// VALOWISH 37.0: someone's VALOWISH picture with a small VALOWISH mark, next to
// Riot players who are on VALOWISH. A tap opens their profile.
import 'package:flutter/material.dart';

import '../data/riot_people.dart';
import '../data/tcg_book.dart' show TcgBook;
import 'collectors.dart' show collectorPic;
import 'profile_page.dart' show openProfile;
import 'theme.dart';
import 'widgets.dart';

/// The picture itself. Nothing at all for someone who isn't on VALOWISH.
class VwMark extends StatelessWidget {
  const VwMark(this.puuid, {super.key, this.size = 32, this.pad = const EdgeInsets.only(right: 9)});
  final String puuid;
  final double size;
  final EdgeInsets pad;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([RiotPeople.instance, TcgBook.instance]),
        builder: (context, _) {
          final p = RiotPeople.instance.of(puuid);
          return p == null ? const SizedBox.shrink() : Padding(padding: pad, child: VwPicture(p, puuid: puuid, size: size));
        },
      );
}

class VwPicture extends StatelessWidget {
  const VwPicture(this.p, {super.key, required this.puuid, this.size = 32});
  final RiotPerson p;
  final String puuid;
  final double size;
  @override
  Widget build(BuildContext context) {
    final mark = (size * 0.44).clamp(14.0, 26.0);
    return Tooltip(
      message: p.name.isEmpty ? 'Open VALOWISH profile' : 'Open ${p.name}\'s VALOWISH profile',
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => openProfile(context, p.link, focus: puuid),
          child: SizedBox(
            width: size + mark * 0.28,
            height: size + mark * 0.28,
            child: Stack(children: [
              collectorPic(AppScope.of(context), p.pfp, size: size, border: VColors.gold),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: mark,
                  height: mark,
                  padding: EdgeInsets.all(mark * 0.19),
                  decoration: ShapeDecoration(color: const Color(0xFF0B0F15), shape: cutShape(cut: mark * 0.24, side: const BorderSide(color: VColors.red, width: 1.2))),
                  child: Image.asset('assets/branding/valowish-mark-256.png', filterQuality: FilterQuality.medium),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Above a finished match: how many of its players are on VALOWISH, and who.
class VwLobby extends StatelessWidget {
  const VwLobby(this.puuids, {super.key});

  /// Everyone else in the match.
  final List<String> puuids;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([RiotPeople.instance, TcgBook.instance]),
        builder: (context, _) {
          final mine = AppScope.of(context).data.riotProfiles;
          final seen = <String>{};
          final l = [
            for (final id in puuids)
              if (!mine.containsKey(id))
                if (RiotPeople.instance.of(id) case final p? when seen.add(p.link)) (id, p),
          ];
          if (l.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              accent: VColors.red,
              padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${l.length} player${l.length == 1 ? '' : 's'} here use${l.length == 1 ? 's' : ''} VALOWISH', style: VText.d(18, weight: FontWeight.w900)),
                    Text([for (final x in l.take(4)) x.$2.name].where((x) => x.isNotEmpty).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                  ]),
                ),
                for (final x in l.take(4)) Padding(padding: const EdgeInsets.only(left: 6), child: VwPicture(x.$2, puuid: x.$1, size: 40)),
              ]),
            ),
          );
        },
      );
}
