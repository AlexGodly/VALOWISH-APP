// The skin page (ValoVault style, with VALOWISH's tools): a big render on the
// edition's glow, real price, wishlist, the bundle, "Calculate", variants and
// upgrade levels with their videos, and how often it was in your shop.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../data/store_prefs.dart';

import '../data/app_data.dart';
import '../data/discover_data.dart';
import '../data/bridge.dart';
import '../data/pass_book.dart';
import '../data/catalog.dart';
import '../data/prices.dart';
import '../data/shop_history.dart';
import '../data/bundle_book.dart';
import '../data/store_sightings.dart';
import '../engine/engine.dart' show fmt;
import '../platform/media_cache.dart';
import 'bundle_page.dart';
import 'collection_tools.dart';
import 'collection_actions.dart';
import 'custom_lists.dart';
import 'plan_screen.dart' show VpCalculator;
import 'cosmetics.dart';
import 'discover_screen.dart' show AgentPage;
import 'ratings_view.dart';
import 'theme.dart';
import 'valo_tools.dart';
import 'who_buys_panel.dart';
import 'widgets.dart';
import 'net_image.dart';
import 'premium_tabs.dart';

Future<void> openSkin(BuildContext context, String id) {
  final it = AppScope.of(context).catalog.item(id);
  if (it.kind == 'bundles') return openBundle(context, id);
  // Agents open their agent page (mastery, rewards, abilities), wherever you tap them.
  if (it.kind == 'agents') {
    final a = DiscoverData.instance.agent(it.uuid);
    if (a != null) return Navigator.of(context).push(MaterialPageRoute(builder: (_) => AgentPage(agent: a)));
  }
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => SkinPage(id: id), settings: const RouteSettings(name: 'Skin')));
}

/// Inline video works on Android, iOS, Mac and Windows; on Linux it opens in the browser.
bool get inlineVideo => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows);

Future<void> playVideo(BuildContext context, String url, {String title = ''}) async {
  if (url.isEmpty) return;
  if (!inlineVideo) {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => VideoScreen(url: url, title: title)));
}

class SkinPage extends StatefulWidget {
  const SkinPage({super.key, required this.id});
  final String id;
  @override
  State<SkinPage> createState() => _SkinPageState();
}

class _SkinPageState extends State<SkinPage> {
  int chroma = 0, view = 0;

  /// The pictures one item has: a skin's render, or a player card's banner, card and icon.
  static List<(String, String)> _views(Item it, String render) {
    switch (it.kind) {
      case 'playercards':
        return [
          if (it.hero.isNotEmpty) ('Banner', it.hero),
          if (it.icon.isNotEmpty) ('Card', it.icon),
          if (it.small.isNotEmpty) ('Icon', it.small),
          if (it.hero.isEmpty && it.icon.isEmpty && it.small.isEmpty) ('Picture', ''),
        ];
      case 'sprays':
        return [('Spray', it.icon), if (it.hero.isNotEmpty) ('Animated', it.hero)];
      default:
        return [('Render', render)];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('bundles');
      final it = s.catalog.item(widget.id);
      final d = s.data;
      final c = itemColor(it);
      final price = priceOf(d, it);
      final custom = customPriceOf(d, it);
      final owned = d.owns(it.id);
      final ch = it.chromas.isEmpty ? null : it.chromas[chroma.clamp(0, it.chromas.length - 1)];
      final render = ch != null && ch.render.isNotEmpty ? ch.render : it.icon;
      final bundle = s.catalog.bundleFor(it);
      final rot = PriceBook.instance.inRotation(it.id);
      final line = s.catalog.line(it).where((x) => x.id != it.id).toList();
      final rank = d.priority.indexOf(it.id);
      final source = custom != null ? 'your price' : PriceBook.instance.source(it.id);
      final views = _views(it, render);
      final shown = views[view.clamp(0, views.length - 1)];
      Widget art(double height) => DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, 0.1), radius: 0.9, colors: [c.withValues(alpha: 0.45), VColors.bg])),
            child: Column(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: shown.$2.isEmpty
                        ? const Muted('NO ARTWORK')
                        : webImage(shown.$2, fit: BoxFit.contain, cacheWidth: 1400, errorBuilder: (_, __, ___) => Art(it, height: height * 0.5)),
                  ),
                ),
              ),
              if (views.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(spacing: 6, children: [
                    for (var i = 0; i < views.length; i++)
                      PremiumChip(label: Text(views[i].$1.toUpperCase()), selected: i == view, onSelected: (_) => setState(() => view = i)),
                  ]),
                ),
            ]),
          );
      final compare = IconButton(
        tooltip: 'Compare',
        icon: const Icon(Icons.compare_arrows),
        onPressed: () async {
          final other = await pickItems(context, title: 'Compare with', kinds: const ['skins'], max: 2, weapon: it.weapon, already: {it.id});
          if (other != null && other.isNotEmpty && context.mounted) openCompare(context, [it.id, ...other]);
        },
      );
      final share = IconButton(
        tooltip: 'Copy',
        icon: const Icon(Icons.ios_share),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: '${it.name} · ${it.edition.isEmpty ? '' : '${it.edition} · '}${priceLabel(d, it)}'));
          toast(context, 'Copied');
        },
      );
      final details = <Widget>[
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                EditionChip(it, size: 12),
                if (it.weapon.isNotEmpty) TagChip(it.weapon),
                if (rot == true) const TagChip('In rotation', color: VColors.green),
                if (rot == false) const TagChip('Not in rotation · Limited', color: VColors.violet),
                if (owned) const TagChip('Owned', color: VColors.green, filled: true),
                if (rank >= 0) TagChip('Priority #${rank + 1}', color: VColors.red),
              ]),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Flexible(child: Text(it.name.toUpperCase(), style: VText.d(30, weight: FontWeight.w900))),
                _copy(context, it.name, 'Name copied'),
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                if (price != null) Padding(padding: const EdgeInsets.only(right: 6), child: webImage(currencyIconUrl(Currency.vp), width: 22, height: 22, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                Flexible(child: Text(price != null ? '${fmt(price)} VP' : priceLabel(d, it), style: VText.d(28, color: price != null ? VColors.red : VColors.muted, weight: FontWeight.w900))),
                if (price != null) _copy(context, '${fmt(price)} VP', 'Price copied'),
              ]),
              Wrap(spacing: 10, runSpacing: 2, children: [
                if (source.isNotEmpty) Text(source.toUpperCase(), style: VText.m(9)),
                if (it.kind == 'skins' && (it.levels.length > 1 || it.chromas.length > 1))
                  Builder(builder: (context) {
                    final book = PriceBook.instance;
                    final have = s.data.isRiotProfile ? s.riot.ownedUpgrades : const <String>{};
                    final left = book.rpToMax(it, have: have) ?? 0;
                    final all = book.rpToMax(it) ?? 0;
                    return Tooltip(
                      message: '${book.rpVariants ? 'Levels and variants' : 'Levels only'}${book.rpEstimated(it) ? ' · standard costs (10 RP a level, 15 RP a variant) until Riot\'s price list is read' : ' · Riot\'s prices'}',
                      child: Text('${book.rpEstimated(it) ? '≈ ' : ''}${fmt(left)} RP to max${owned && left < all ? ' · ${fmt(all - left)} done' : ''}', style: VText.m(10, color: VColors.text)),
                    );
                  }),
              ]),
              if (it.chromas.length > 1) ...[
                const SizedBox(height: 18),
                Text('Variants', style: VText.d(18, weight: FontWeight.w900)),
                const Muted('Unlocked at the last upgrade level', size: 11),
                const SizedBox(height: 8),
                SizedBox(
                  height: 64,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: it.chromas.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (c2, i) {
                      final x = it.chromas[i];
                      final on = i == chroma;
                      return GestureDetector(
                        onTap: () => setState(() => chroma = i),
                        onLongPress: x.video.isEmpty ? null : () => playVideo(context, x.video, title: x.name),
                        onSecondaryTap: x.video.isEmpty ? null : () => playVideo(context, x.video, title: x.name),
                        child: Container(
                          width: 64,
                          decoration: ShapeDecoration(color: VColors.panel, shape: cutShape(cut: 8, side: BorderSide(color: on ? c : VColors.line, width: on ? 2 : 1))),
                          padding: const EdgeInsets.all(6),
                          child: x.swatch.isEmpty ? Center(child: Text('${i + 1}', style: VText.d(18))) : webImage(x.swatch, errorBuilder: (_, __, ___) => Center(child: Text('${i + 1}'))),
                        ),
                      );
                    },
                  ),
                ),
                if (ch != null) Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Expanded(child: Text(ch.name, style: VText.b(12, color: VColors.muted))),
                    if (ch.video.isNotEmpty) TextButton.icon(onPressed: () => playVideo(context, ch.video, title: ch.name), icon: const Icon(Icons.play_arrow), label: const Text('Play')),
                  ]),
                ),
              ],
              if (it.levelInfo.length > 1 || it.levelInfo.any((l) => l.video.isNotEmpty)) ...[
                const SizedBox(height: 18),
                Text('Upgrade levels', style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(height: 6),
                for (var i = 0; i < it.levelInfo.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Panel(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                      child: Row(children: [
                        SizedBox(width: 30, child: Text('${i + 1}', style: VText.d(22, color: c, weight: FontWeight.w900))),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Level ${i + 1}', style: VText.d(16, weight: FontWeight.w800)),
                          Muted(_levelKind(it.levelInfo[i].kind, i), size: 11),
                        ])),
                        if (it.levelInfo[i].video.isNotEmpty)
                          IconButton.filled(
                            tooltip: 'Play',
                            onPressed: () => playVideo(context, it.levelInfo[i].video, title: '${it.name} · Level ${i + 1}'),
                            icon: const Icon(Icons.play_arrow),
                          )
                        else
                          const Padding(padding: EdgeInsets.all(12), child: Muted('NO VIDEO', size: 10)),
                      ]),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              _ActionRow(item: it, price: price, chroma: ch?.id),
              // 39.0: which of your accounts should buy it.
              WhoBuysPanel(item: it),
              // Agents and flexes aren't sold in your daily store, Night Market or bundles.
              if (it.kind != 'bundles' && it.kind != 'agents' && it.kind != 'flex' && it.kind != 'flexes') ...[
                const SizedBox(height: 16),
                _InMyStores(item: it),
              ],
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (!lockerLocked(s)) _toggle(d, 'owned', it.id, 'OWNED', 'MARK OWNED', Icons.check),
                _toggle(d, 'favorites', it.id, 'FAVORITE', 'FAVORITE', Icons.star),
                if (!owned) _toggle(d, 'priority', it.id, 'IN PRIORITY', 'ADD TO PRIORITY', Icons.format_list_numbered),
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit, size: 18),
                  label: Text(custom != null ? 'My price ${fmt(custom)}' : 'Set my price'),
                  onPressed: () async {
                    final v = await askText(context, title: 'Your price (VP)', initial: custom == null ? '' : '$custom', hint: 'Empty = real price', number: true);
                    if (v == null) return;
                    d.setCustomPrice(it.id, v.trim().isEmpty ? null : num.tryParse(v.trim()));
                  },
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('Add to plan'),
                  onPressed: () {
                    final n = d.addToPlan([it.id]);
                    toast(context, n == 0 ? 'Already in your buying plan' : 'Added to your buying plan');
                  },
                ),
              ]),
              const SizedBox(height: 12),
              Text('Notes', style: VText.m(10)),
              const SizedBox(height: 4),
              NoteBox(key: ValueKey('note-${it.id}'), id: it.id, data: d),
              if (bundle != null) ...[
                const SizedBox(height: 16),
                _BundleRow(bundle: bundle),
              ],
              const SizedBox(height: 12),
              _Calculate(price: price, vp: d.vp, owned: owned, item: it),
              const SizedBox(height: 12),
              RatingSection(key: ValueKey('rate-${it.id}'), id: it.id),
              if (line.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text('Same line', style: VText.d(18, weight: FontWeight.w900)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 150,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: line.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (c2, i) => SizedBox(width: 170, child: CosmeticCard(item: line[i], onTap: () => openSkin(context, line[i].id))),
                  ),
                ),
              ],
]; 
      final wide = MediaQuery.sizeOf(context).width >= 1000;
      if (wide) {
        // Desktop: the artwork on the left, everything else beside it.
        return Scaffold(
          backgroundColor: VColors.bg,
          floatingActionButton: FloatingActionButton(
          heroTag: 'quick-${it.id}',
          tooltip: 'Quick actions',
          shape: cutShape(cut: 16, side: const BorderSide(color: VColors.white24)),
          onPressed: () => showQuickActions(context, it, chroma: ch?.id),
          child: const Icon(Icons.bolt, size: 28),
        ),
          appBar: AppBar(title: Text(it.name.toUpperCase(), style: VText.d(20, weight: FontWeight.w900)), actions: [if (it.kind == 'skins') compare, IconButton(tooltip: 'More', icon: const Icon(Icons.more_horiz), onPressed: () => showItemActions(context, it)), share]),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 6, child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 24), child: art(520))),
                Expanded(flex: 5, child: ListView(padding: const EdgeInsets.fromLTRB(8, 8, 24, 110), children: details)),
              ]),
            ),
          ),
        );
      }
      return Scaffold(
        backgroundColor: VColors.bg,
        floatingActionButton: FloatingActionButton(
          heroTag: 'quick-${it.id}',
          tooltip: 'Quick actions',
          shape: cutShape(cut: 16, side: const BorderSide(color: VColors.white24)),
          onPressed: () => showQuickActions(context, it, chroma: ch?.id),
          child: const Icon(Icons.bolt, size: 28),
        ),
        body: CustomScrollView(slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: views.length > 1 ? 360 : 300,
            backgroundColor: VColors.bg,
            title: Text(it.name.toUpperCase(), style: VText.d(18, weight: FontWeight.w900)),
            actions: [if (it.kind == 'skins') compare, IconButton(tooltip: 'More', icon: const Icon(Icons.more_horiz), onPressed: () => showItemActions(context, it)), share],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: SafeArea(child: Padding(padding: const EdgeInsets.only(top: 48), child: art(300))),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
            sliver: SliverList.list(children: details),
          ),
        ]),
      );
    });
  }

  static String _levelKind(String kind, int i) {
    if (i == 0) return 'Base skin';
    return switch (kind.toLowerCase()) {
      'vfx' => 'Visual effects',
      'animation' => 'Animation',
      'finisher' => 'Finisher',
      'killbanner' => 'Kill banner',
      'killcounter' => 'Kill counter',
      'soundeffects' || 'audio' => 'Sound effects',
      'transformation' => 'Transformation',
      'inspectandkill' => 'Inspect and kill effect',
      'attackerdefenderswap' => 'Attacker / defender swap',
      'topframe' => 'Top frame',
      'randomizer' => 'Randomizer',
      '' => 'Upgrade',
      _ => kind,
    };
  }

  static Widget _copy(BuildContext context, String text, String done) => IconButton(
        tooltip: 'Copy',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.copy_outlined, size: 20, color: VColors.muted),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: text));
          toast(context, done);
        },
      );

  Widget _toggle(AppData d, String bucket, String id, String on, String off, IconData icon) {
    final has = d.ids(bucket).contains(id);
    return has
        ? FilledButton.icon(onPressed: () => d.toggle(bucket, id), icon: Icon(icon, size: 18), label: Text(on))
        : OutlinedButton.icon(onPressed: () => d.toggle(bucket, id), icon: Icon(icon, size: 18), label: Text(off));
  }
}

/// The VP calculator (with the price) or RP calculator (with the RP to max) for one item.
void openItemCalc(BuildContext context, Item it, String mode) {
  final s = AppScope.of(context);
  final book = PriceBook.instance;
  final have = s.data.isRiotProfile ? s.riot.ownedUpgrades : const <String>{};
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      backgroundColor: VColors.bg,
      appBar: AppBar(title: Text(mode == 'rp' ? 'RP for ${it.name.toUpperCase()}' : 'VP for ${it.name.toUpperCase()}')),
      body: VpCalculator(initialMode: mode, initialNeed: mode == 'need' ? priceOf(s.data, it) : null, initialRp: mode == 'rp' ? (book.rpToMax(it, have: have) ?? 0) : null),
    ),
  ));
}

/// The floating Quick actions: every option of the skin page in one sheet.
Future<void> showQuickActions(BuildContext context, Item it, {String? chroma}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: VColors.bg2,
    builder: (c) => Live(builder: (c, s) {
      final d = s.data;
      final owned = d.owns(it.id), wanted = d.wishlist.contains(it.id), fav = d.favorites.contains(it.id), prio = d.priority.contains(it.id);
      final custom = customPriceOf(d, it);
      final price = priceOf(d, it);
      final upgradable = it.kind == 'skins' && (it.levels.length > 1 || it.chromas.length > 1);
      final bundle = s.catalog.bundleFor(it);
      void close(VoidCallback run) {
        Navigator.pop(c);
        run();
      }

      Widget act(IconData icon, String label, VoidCallback? onTap, {bool on = false, bool keep = false}) =>
          SizedBox(width: 96, child: VTool(icon: icon, label: label, size: 50, on: on, onTap: onTap == null ? null : (keep ? onTap : () => close(onTap))));
      Widget group(String title, List<Widget> items) => Padding(
            padding: const EdgeInsets.only(top: 10),
            child: VPanel(title: title, padding: const EdgeInsets.fromLTRB(10, 10, 10, 4), child: Wrap(spacing: 2, runSpacing: 2, children: items)),
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              SizedBox(width: 72, height: 34, child: Art(it, height: 34)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.d(18, weight: FontWeight.w900)),
                Text(priceLabel(d, it), style: VText.m(10, color: VColors.gold)),
              ])),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: ShapeDecoration(color: VColors.red, shape: cutShape(cut: 6)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.bolt, size: 14, color: VColors.white),
                  const SizedBox(width: 4),
                  Text('Quick actions', style: VText.m(9, color: VColors.white, spacing: 1.5)),
                ]),
              ),
            ]),
            group('YOUR LISTS', [
              act(owned ? Icons.check_circle : (wanted ? Icons.favorite : Icons.favorite_border), owned ? 'Owned' : (wanted ? 'On wishlist' : 'Wishlist'), owned ? null : () => d.toggle('wishlist', it.id), on: wanted && !owned, keep: true),
              act(fav ? Icons.star : Icons.star_border, fav ? 'Favorite' : 'Favorite', () => d.toggle('favorites', it.id), on: fav, keep: true),
              if (!owned) act(Icons.format_list_numbered, prio ? 'In priority' : 'Priority', () => d.toggle('priority', it.id), on: prio, keep: true),
              if (!lockerLocked(s)) act(owned ? Icons.inventory_2 : Icons.inventory_2_outlined, owned ? 'In Locker' : 'Mark owned', () => d.toggle('owned', it.id), on: owned, keep: true),
              act(Icons.build, 'Add to Custom', () => showAddToCustom(context, it, chroma: chroma)),
              act(Icons.leaderboard_outlined, 'Tier list', () => addToTierList(context, [it.id])),
            ]),
            group('MONEY', [
              act(Icons.calculate, 'VP calculator', () => openItemCalc(context, it, 'need')),
              act(Icons.tune, 'RP calculator', upgradable ? () => openItemCalc(context, it, 'rp') : null),
              act(Icons.playlist_add, 'Add to plan', () {
                final n = d.addToPlan([it.id]);
                showAppToast(n == 0 ? 'Already in your buying plan' : 'Added to your buying plan');
              }),
              act(Icons.edit, custom != null ? 'My price ${fmt(custom)}' : 'Set my price', () async {
                final v = await askText(context, title: 'Your price (VP)', initial: custom == null ? '' : '$custom', hint: 'Empty = real price', number: true);
                if (v == null) return;
                d.setCustomPrice(it.id, v.trim().isEmpty ? null : num.tryParse(v.trim()));
              }),
            ]),
            group('MORE', [
              if (it.kind == 'skins')
                act(Icons.compare_arrows, 'Compare', () async {
                  final other = await pickItems(context, title: 'Compare with', kinds: const ['skins'], max: 2, weapon: it.weapon, already: {it.id});
                  if (other != null && other.isNotEmpty && context.mounted) openCompare(context, [it.id, ...other]);
                }),
              if (bundle != null) act(Icons.inventory_2_outlined, 'Open bundle', () => openBundle(context, bundle.id)),
              act(Icons.sticky_note_2_outlined, 'Note', () async {
                final v = await askText(context, title: 'Note for ${it.name.toUpperCase()}', initial: d.noteFor(it.id));
                if (v != null) d.setNote(it.id, v);
              }),
              act(Icons.copy_outlined, 'Copy name', () {
                Clipboard.setData(ClipboardData(text: it.name));
                showAppToast('Name copied');
              }),
              act(Icons.sell_outlined, 'Copy price', price == null ? null : () {
                Clipboard.setData(ClipboardData(text: '${fmt(price)} VP'));
                showAppToast('Price copied');
              }),
              act(Icons.ios_share, 'Share', () {
                Clipboard.setData(ClipboardData(text: '${it.name}${it.edition.isEmpty ? '' : ' · ${it.edition}'} · ${priceLabel(d, it)}'));
                showAppToast('Copied: paste it anywhere to share');
              }),
              act(Icons.checklist, 'Select more', () => Selection.instance.start(context, [it.id])),
            ]),
          ]),
        ),
      );
    }),
  );
}

/// The round shortcuts under the price: wishlist, VP calculator, RP calculator, Add to Custom.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.item, required this.price, this.chroma});
  final Item item;
  final num? price;
  final String? chroma;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.data;
    final it = item;
    final owned = d.owns(it.id);
    final wanted = d.wishlist.contains(it.id);
    final upgradable = it.kind == 'skins' && (it.levels.length > 1 || it.chromas.length > 1);
    void calc(String mode) => openItemCalc(context, it, mode);

    Widget btn(IconData icon, String label, VoidCallback? onTap, {bool on = false}) => Expanded(child: VTool(icon: icon, label: label, onTap: onTap, on: on));
    return VPanel(
      title: 'Tools',
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        btn(owned ? Icons.check_circle : (wanted ? Icons.favorite : Icons.favorite_border), owned ? 'Owned' : (wanted ? 'On wishlist' : 'Add to wishlist'),
            owned ? null : () {
              d.toggle('wishlist', it.id);
              toast(context, wanted ? 'Removed from your wishlist' : 'Added to your wishlist');
            }, on: wanted && !owned),
        btn(Icons.calculate, 'VP calculator', () => calc('need')),
        btn(Icons.tune, 'RP calculator', upgradable ? () => calc('rp') : null),
        btn(Icons.build, 'Add to Custom', () => showAddToCustom(context, it, chroma: chroma)),
      ]),
    );
  }
}

/// "In my stores": how often you were offered this item (daily store, Night
/// Market, featured bundles), when last, and the lowest price you saw.
class _InMyStores extends StatefulWidget {
  const _InMyStores({required this.item});
  final Item item;
  @override
  State<_InMyStores> createState() => _InMyStoresState();
}

class _InMyStoresState extends State<_InMyStores> {
  bool all = false;

  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _day(Sighting x, {bool year = false}) => '${_m[x.day.month - 1]} ${x.day.day}${year ? ', ${x.day.year}' : ''}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ShopHistory.instance, BundleBook.instance]),
      builder: (context, _) {
        final s = AppScope.of(context);
        final riot = s.data.isRiotProfile ? s.riot.active : null;
        if (riot != null) ShopHistory.instance.load(riot.puuid);
        BundleBook.instance.load();
        final x = storeSightings(s.data, s.catalog, widget.item, puuid: riot?.puuid);
        final recent = x.within(90);
        final low = x.lowest;
        Widget tile(IconData icon, Color c, String value, String label) => Expanded(child: VStat(icon: icon, color: c, value: value, label: label));
        final acc = widget.item.kind != 'skins';
        String unit(Sighting y) => y.where == 'accessory' ? 'KC' : 'VP';
        String where(Sighting y) => switch (y.where) {
              'accessory' => 'ACCESSORY STORE',
              'night' => 'NIGHT MARKET',
              'bundle' => 'BUNDLE${y.bundle == null ? '' : ' · ${s.catalog.item(y.bundle!).name.toUpperCase()}'}',
              _ => 'DAILY STORE',
            };
        Color whereColor(String w) => switch (w) { 'night' => VColors.violet, 'bundle' => VColors.gold, 'accessory' => VColors.green, _ => VColors.red };
        final shown = all ? x.all : x.all.take(5).toList();
        return VPanel(title: 'In my stores', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tile(Icons.storefront_outlined, VColors.red, '${recent.length} time${recent.length == 1 ? '' : 's'}', 'Seen in 90 days'),
            const SizedBox(width: 8),
            tile(Icons.calendar_today_outlined, const VColor(0xFF4AA3DF), x.last == null ? 'Never' : _day(x.last!), 'Last seen'),
            const SizedBox(width: 8),
            tile(Icons.track_changes, VColors.gold, low == null ? '—' : '${fmt(low.price!)} ${unit(low)}', 'Lowest price'),
          ]),
          if (x.all.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Muted(riot == null && s.data.storeChecks.isEmpty
                  ? 'Not seen yet. VALOWISH records your daily store, Night Market, bundles and accessory store each time you open your store with a Riot account (or record it in Daily Store Check).'
                  : acc
                      ? 'Not in your accessory store or bundles since VALOWISH started recording them.'
                      : 'Not in your daily store, Night Market or bundles since VALOWISH started recording them.', size: 11),
            )
          else ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in acc ? const [('accessory', 'ACCESSORY STORE'), ('bundle', 'BUNDLES')] : const [('daily', 'DAILY STORE'), ('night', 'NIGHT MARKET'), ('bundle', 'BUNDLES')])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(border: Border.all(color: whereColor(w.$1).withValues(alpha: 0.5))),
                  child: Text('${w.$2} · ${x.count(w.$1)}', style: VText.m(10, color: VColors.text)),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(border: Border.all(color: VColors.line)),
                child: Text('First seen ${_day(x.first!, year: true).toUpperCase()}', style: VText.m(10, color: VColors.text)),
              ),
            ]),
            const SizedBox(height: 8),
            for (final y in shown)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
                decoration: BoxDecoration(color: VColors.panel2, border: Border(left: BorderSide(color: whereColor(y.where), width: 3), bottom: const BorderSide(color: VColors.line))),
                child: Row(children: [
                  const SizedBox(width: 10),
                  SizedBox(width: 92, child: Text(_day(y, year: true).toUpperCase(), style: VText.m(10, color: VColors.text))),
                  Expanded(child: Text(where(y), style: VText.d(14, weight: FontWeight.w800, color: whereColor(y.where)))),
                  if (y.was != null && y.price != null && y.was! > y.price!) ...[
                    Text(fmt(y.was!), style: VText.m(10).copyWith(decoration: TextDecoration.lineThrough)),
                    const SizedBox(width: 6),
                  ],
                  Text(y.price == null ? '—' : '${fmt(y.price!)} ${unit(y)}', style: VText.d(15, weight: FontWeight.w900, color: VColors.gold)),
                  if (y.off != null) Padding(padding: const EdgeInsets.only(left: 6), child: Text('−${y.off}%', style: VText.m(10, color: VColors.green))),
                ]),
              ),
            if (x.all.length > 5)
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => all = !all),
                  icon: Icon(all ? Icons.expand_less : Icons.expand_more),
                  label: Text(all ? 'Show less' : 'Show all ${x.all.length}'),
                ),
              ),
          ],
        ]));
      },
    );
  }
}

class _BundleRow extends StatelessWidget {
  const _BundleRow({required this.bundle});
  final Item bundle;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: VColors.panel,
      shape: cutShape(cut: 12, side: const BorderSide(color: VColors.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openBundle(context, bundle.id),
        child: SizedBox(
          height: 86,
          child: Stack(fit: StackFit.expand, children: [
            if (bundle.icon.isNotEmpty) Opacity(opacity: 0.55, child: webImage(bundle.icon, fit: BoxFit.cover, cacheWidth: 900, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [VColors.bg.withValues(alpha: 0.9), Colors.transparent]))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Bundle', style: VText.m(10, color: VColors.red)),
                  Text(bundle.name.toUpperCase(), style: VText.d(22, weight: FontWeight.w900)),
                ])),
                const Text('View bundle', style: TextStyle(fontWeight: FontWeight.w800)),
                const Icon(Icons.chevron_right),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Calculate extends StatelessWidget {
  const _Calculate({required this.price, required this.vp, required this.owned, required this.item});
  final Item item;
  final num? price;
  final num vp;
  final bool owned;
  @override
  Widget build(BuildContext context) {
    if (owned) return const SizedBox.shrink();
    final p = price;
    final String text;
    final Color color;
    if (p == null) {
      final label = noPriceLabel(item);
      // Battle pass, limited, standard skins and accessories have no store price.
      if (label != 'Price unknown') {
        if (label.isEmpty) return const SizedBox.shrink();
        text = label.endsWith("'s weapon")
            ? "$label: an agent gear or mastery reward from ${label.replaceAll("'s weapon", '')}, not sold in the store."
            : switch (label) {
          'Battle pass skin' => 'Battle pass skin: it comes from a battle pass, not the store${PassBook.instance.passOf(item.id) == null ? '' : ' (${PassBook.instance.passOf(item.id)})'}.',
          'Limited edition' => 'Limited edition: no longer sold in the store.',
          'Not sold' => 'Not sold in the store (a battle pass, contract or event reward).',
          _ => 'Standard skin: every player has it.',
        };
        color = VColors.violet;
      } else {
        text = 'Price unknown: set your own price to see if you can afford it.';
        color = VColors.muted;
      }
    } else if (vp <= 0) {
      text = 'Set your VP balance (Plan) to see if you can buy it.';
      color = VColors.muted;
    } else if (vp >= p) {
      text = 'You have enough VP · ${fmt(vp - p)} VP left after buying';
      color = VColors.green;
    } else {
      text = 'You need ${fmt(p - vp)} more VP';
      color = VColors.amber;
    }
    return Panel(
      accent: color,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Icon(Icons.calculate_outlined, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: VText.b(13, color: color == VColors.muted ? VColors.text : color, weight: FontWeight.w700))),
      ]),
    );
  }
}

/// Full-screen player: play/pause, −5 / +5 seconds, seek bar.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.url, this.title = ''});
  final String url, title;
  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _ctl;
  VideoPlayerController get _c => _ctl!;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  /// Streams first, like before; the downloaded copy plays when streaming fails (offline).
  Future<void> _open({bool offline = false}) async {
    final file = offline ? await MediaCache.instance.videoFor(widget.url) : null;
    if (!mounted) return;
    if (offline && file == null) {
      setState(() => _error = 'This video could not be played. Are you online? Download demo videos in Settings → Offline to watch them offline.');
      return;
    }
    final old = _ctl;
    old?.removeListener(_tick);
    setState(() {
      _error = null;
      _ctl = offline ? VideoPlayerController.file(file!) : VideoPlayerController.networkUrl(Uri.parse(widget.url));
    });
    old?.dispose();
    _c.addListener(_tick);
    try {
      await _c.initialize();
      if (!mounted) return;
      _c.setLooping(true);
      await _c.setVolume(_volume);
      _c.play();
      setState(() {});
    } catch (_) {
      if (!mounted) return;
      if (!offline) {
        await _open(offline: true);
      } else {
        setState(() => _error = 'This video could not be played.');
      }
    }
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctl?.removeListener(_tick);
    _ctl?.dispose();
    super.dispose();
  }

  double get _volume => StorePrefs.instance.on('video.muted') ? 0 : StorePrefs.instance.get<int>('video.volume') / 100;

  Future<void> _setVolume(int percent, {bool? muted}) async {
    await StorePrefs.instance.put('video.volume', percent.clamp(0, 100));
    if (muted != null) await StorePrefs.instance.put('video.muted', muted);
    await _c.setVolume(_volume);
    if (mounted) setState(() {});
  }

  void _seek(int seconds) {
    final t = _c.value.position + Duration(seconds: seconds);
    _c.seekTo(t < Duration.zero ? Duration.zero : t);
  }

  static String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (_ctl == null) return const Scaffold(backgroundColor: VColors.black, body: Center(child: CircularProgressIndicator()));
    final v = _c.value;
    return Scaffold(
      backgroundColor: VColors.black,
      appBar: AppBar(backgroundColor: VColors.black, title: Text(widget.title.toUpperCase(), style: VText.d(16))),
      body: Column(children: [
        Expanded(
          child: Center(
            child: _error != null
                ? Muted(_error!)
                : !v.isInitialized
                    ? const CircularProgressIndicator()
                    : AspectRatio(aspectRatio: v.aspectRatio, child: GestureDetector(onTap: () => v.isPlaying ? _c.pause() : _c.play(), child: VideoPlayer(_c))),
          ),
        ),
        if (v.isInitialized)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(children: [
                VideoProgressIndicator(_c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: VColors.red)),
                Row(children: [
                  Text(_t(v.position), style: VText.m(11)),
                  const Spacer(),
                  IconButton(onPressed: () => _seek(-5), icon: const Icon(Icons.replay_5, color: VColors.white)),
                  IconButton.filled(onPressed: () => v.isPlaying ? _c.pause() : _c.play(), icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow)),
                  IconButton(onPressed: () => _seek(5), icon: const Icon(Icons.forward_5, color: VColors.white)),
                  const Spacer(),
                  Text(_t(v.duration), style: VText.m(11)),
                ]),
                // Volume: mute button and a meter (remembered, quiet by default).
                Row(children: [
                  Builder(builder: (_) {
                    final muted = StorePrefs.instance.on('video.muted');
                    final vol = StorePrefs.instance.get<int>('video.volume');
                    return IconButton(
                      tooltip: muted ? 'Unmute' : 'Mute',
                      onPressed: () => _setVolume(vol == 0 ? 35 : vol, muted: !muted),
                      icon: Icon(muted || vol == 0 ? Icons.volume_off : vol < 50 ? Icons.volume_down : Icons.volume_up, color: VColors.white),
                    );
                  }),
                  Expanded(
                    child: Slider(
                      value: StorePrefs.instance.on('video.muted') ? 0 : StorePrefs.instance.get<int>('video.volume').toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      label: '${StorePrefs.instance.get<int>('video.volume')}%',
                      onChanged: (x) => _setVolume(x.round(), muted: false),
                    ),
                  ),
                  SizedBox(width: 40, child: Text(StorePrefs.instance.on('video.muted') ? 'Mute' : '${StorePrefs.instance.get<int>('video.volume')}%', style: VText.m(10))),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}
