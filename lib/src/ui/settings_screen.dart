import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/perf.dart';
import 'admin_screen.dart' show AdminState, AdminSettings, AppSettings;
import 'settings_index.dart';
import 'window_settings.dart';
import '../platform/app_window.dart' show AppWindow, GraphicsCard;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/json_util.dart';
import '../data/store_prefs.dart';
import 'activity_history.dart';
import 'store_experience.dart';
import '../platform/crash_log.dart';
import '../platform/media_cache.dart';
import '../platform/notifications.dart';
import '../platform/updater.dart';
import 'error_codes_screen.dart' show openErrorCodes;
import 'profile_screen.dart' show AccountScreen, CloudCard;
import 'alerts_screen.dart';
import 'profiles.dart';
import 'discord_settings.dart' show DiscordSettings;
import '../data/live_board.dart';
import 'live_board_view.dart' show kOverwolfAddonUrl, kOverwolfAddonDownload;
import 'social_notify_settings.dart' show SocialNotifySettings;
import 'offline_screen.dart';
import 'riot_screens.dart';
import 'server_status_screen.dart';
import 'bundle_editor.dart';
import 'backup_screen.dart';
import 'live_agents.dart' show InstalockerSettings;
import '../riot/riot_chat.dart';
import 'card_shop.dart' show MinigameSettings;
import 'look_settings.dart' show LookPicker;
import 'riot_link_ui.dart' show RiotLinkSwitch;
import 'tab_editor.dart' show openTabEditor, openTabPresets, TabsOffSwitch;
import '../data/tab_layout.dart' show TabLayout;
import 'theme.dart';
import 'ui_scale.dart';
import 'widgets.dart';
import 'streak_alert_switches.dart';
import 'ui_sfx.dart';

/// 18.0.1: Settings search jumps to a section: opens it and scrolls to it.
class SettingsJump {
  static String open = '';
  static final Map<String, GlobalKey> keys = {};
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.jump});

  /// A section to open on.
  final String? jump;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 7, vsync: this);
  final searchC = TextEditingController();
  bool searching = false;
  String q = '';

  @override
  void initState() {
    super.initState();
    final e = kSettingsIndex.where((x) => x.$1 == widget.jump).firstOrNull;
    if (e != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go(e);
      });
    }
  }

  @override
  void dispose() {
    tabs.dispose();
    searchC.dispose();
    super.dispose();
  }

  List<(String, int, String, String)> _results() {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final admin = AdminState.instance.isAdmin;
    final hits = <((String, int, String, String), int)>[];
    for (final e in kSettingsIndex) {
      if (e.$1 == 'admin' && !admin) continue;
      if (e.$1 == 'discord' && kIsWeb) continue;
      if (e.$1 == 'window' && !AppWindow.supported) continue;
      final title = e.$3.toLowerCase(), hay = '$title | ${e.$4}';
      if (!words.every(hay.contains)) continue;
      hits.add((e, words.every(title.contains) ? 0 : 1));
    }
    hits.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final h in hits) h.$1];
  }

  /// The words around the first match, for the result's second line.
  String _snippet(String kw) {
    final w = q.toLowerCase().trim().split(RegExp(r'\s+')).first;
    for (final part in kw.split(' | ')) {
      if (part.contains(w)) return part.length > 90 ? '${part.substring(0, 90)}…' : part;
    }
    return '';
  }

  void _go((String, int, String, String) e) {
    setState(() {
      searching = false;
      q = '';
      searchC.clear();
    });
    SettingsJump.open = e.$1;
    tabs.animateTo(e.$2);
    void tryScroll(int n) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = SettingsJump.keys[e.$1]?.currentContext;
        if (c != null && c.mounted) {
          SettingsJump.open = '';
          Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic, alignment: 0.02);
        } else if (n > 0) {
          Future.delayed(const Duration(milliseconds: 120), () => tryScroll(n - 1));
        }
      });
    }

    tryScroll(12);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results();
    return Scaffold(
        appBar: AppBar(
          title: searching
              ? TextField(
                  controller: searchC,
                  autofocus: true,
                  decoration: const InputDecoration(hintText: 'Search settings', border: InputBorder.none, isDense: true),
                  onChanged: (v) => setState(() => q = v),
                  onSubmitted: (_) {
                    if (results.isNotEmpty) _go(results.first);
                  },
                )
              : const Text('SETTINGS'),
          actions: [
            IconButton(
              tooltip: searching ? 'Close search' : 'Search settings',
              icon: Icon(searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                searching = !searching;
                q = '';
                searchC.clear();
              }),
            ),
          ],
          bottom: TabBar(controller: tabs, isScrollable: true, tabAlignment: TabAlignment.start, tabs: const [
            Tab(icon: Icon(Icons.person_outline, size: 18), text: 'ACCOUNT'),
            Tab(icon: Icon(Icons.storefront_outlined, size: 18), text: 'STORE'),
            Tab(icon: Icon(Icons.sports_esports_outlined, size: 18), text: 'MINIGAMES'),
            Tab(icon: Icon(Icons.sensors, size: 18), text: 'LIVE'),
            Tab(icon: Icon(Icons.forum_outlined, size: 18), text: 'SOCIAL'),
            Tab(icon: Icon(Icons.phone_android, size: 18), text: 'APP'),
            Tab(icon: Icon(Icons.info_outline, size: 18), text: 'ABOUT'),
          ]),
        ),
        body: searching && q.trim().isNotEmpty
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: results.isEmpty
                      ? const Padding(padding: EdgeInsets.all(24), child: Muted('No setting matches that. Try another word.'))
                      : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
                          for (final e in results)
                            Card(
                              color: VColors.panel,
                              child: ListTile(
                                leading: const Icon(Icons.tune, color: VColors.red),
                                title: Text(e.$3, style: VText.d(16, weight: FontWeight.w900)),
                                subtitle: Text([const ['ACCOUNT', 'STORE', 'MINIGAMES', 'LIVE', 'SOCIAL', 'APP', 'ABOUT'][e.$2], _snippet(e.$4)].where((x) => x.isNotEmpty).join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: VText.b(11, color: VColors.muted)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _go(e),
                              ),
                            ),
                        ]),
                ),
              )
            : Live(builder: (context, s) {
          final r = s.riot;
          var n = 0;
          // Not lazy, and the scroll offset is kept per tab: sections no longer
          // rebuild while you scroll, so the page stops jumping back up.
          Widget page(List<Widget> children) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: SingleChildScrollView(
                    key: PageStorageKey('settings-page-${n++}'),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  ),
                ),
              );
          return TabBarView(controller: tabs, children: [
            page([
              SettingsSection(id: 'account', title: 'VALOWISH ACCOUNT', icon: Icons.cloud_outlined, initiallyOpen: true, children: [
                  Panel(
                    accent: s.cloud.user == null ? VColors.amber : VColors.green,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(s.cloud.user == null ? Icons.cloud_off_outlined : Icons.cloud_done_outlined, color: s.cloud.user == null ? VColors.amber : VColors.green),
                      title: Text(s.cloud.user == null ? 'Not logged in' : (s.cloud.displayName.isNotEmpty ? s.cloud.displayName : s.cloud.username), style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(s.cloud.user == null
                          ? 'Your data is only on this device. Log in or create a free account to keep it everywhere.'
                          : '${s.cloud.displayName.isNotEmpty ? '@${s.cloud.username}\n' : ''}Every profile, Riot accounts included, is kept in the cloud.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountScreen())),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListenableBuilder(
                    listenable: StorePrefs.instance,
                    builder: (context, _) => Panel(
                      child: InfoSwitch(
                        icon: Icons.switch_account_outlined,
                        title: 'Show the VALOWISH profile in the account switcher',
                        info: 'The VALOWISH profile keeps lists that belong to no Riot account. Off (default): the switcher only lists your Riot accounts, and the VALOWISH profile is only used when no Riot account is added. You can still open it here any time.',
                        value: StorePrefs.instance.on('profile.showValowish'),
                        onChanged: (v) async {
                          await StorePrefs.instance.put('profile.showValowish', v);
                          // Hidden while you're on it: go back to your first Riot account.
                          if (!v && s.data.profileId.isEmpty && s.riot.accounts.isNotEmpty) await activateProfile(s, s.riot.accounts.first.puuid);
                        },
                      ),
                    ),
                  ),
                  if (s.data.profileId.isNotEmpty && !StorePrefs.instance.on('profile.showValowish'))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.person_outline, size: 18),
                        label: const Text('OPEN THE VALOWISH PROFILE'),
                        onPressed: () => activateProfile(s, ''),
                      ),
                    ),
                  if (kIsWeb)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.history, size: 18),
                        label: const Text('USE THE LEGACY WEBSITE'),
                        onPressed: () => launchUrl(Uri.parse('https://alexgodly.github.io/VALOWISH/legacy/'), webOnlyWindowName: '_self'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  const CloudCard(),
              ]),
              SettingsSection(id: 'riot', title: 'RIOT ACCOUNTS', icon: Icons.switch_account_outlined, initiallyOpen: false, children: [
                  const Panel(child: RiotLinkSwitch()),
                  const SizedBox(height: 8),
                  Panel(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.report_problem_outlined, color: VColors.amber),
                      title: const Text('VALORANT error codes', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('What a VAL or VAN error means and how to fix it (also in Discover)'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openErrorCodes(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.accounts.isEmpty ? 'No Riot account' : '${r.accounts.length} Riot account${r.accounts.length == 1 ? '' : 's'} on this device',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        Muted(r.accounts.isEmpty
                            ? 'Optional: fills in your store, VP and Locker.'
                            : [for (final a in r.accounts) '${a.riotId}: ${riotAccountState(s, a).status.toLowerCase()}'].join('\n'), size: 11),
                      ])),
                      FilledButton(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RiotAccountsScreen(), settings: const RouteSettings(name: 'Riot accounts'))),
                        child: const Text('MANAGE'),
                      ),
                    ]),
                    if (s.data.isRiotProfile) ...[
                      const Divider(height: 22),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: r.allowRiotEdits,
                        onChanged: (v) => r.setOptions(allowRiotEdits: v),
                        title: const Text('Edit Riot account data', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: const Text('Off: your Locker always matches what the account owns. Wishlist, Priority, favorites, plans and notes can always be edited.',
                            style: TextStyle(fontSize: 11, color: VColors.muted)),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.restart_alt, size: 18),
                          label: const Text('RESET TO MY RIOT ACCOUNT'),
                          onPressed: r.busy || !riotLive(s)
                              ? null
                              : () async {
                                  if (!await confirm(context, title: 'RESET TO YOUR RIOT ACCOUNT?', ok: 'RESET',
                                      message: 'Your Locker and VP become exactly what ${s.data.profileName} has in VALORANT. Skins you added or removed by hand are undone. Wishlist, Priority and everything else stay.')) {
                                    return;
                                  }
                                  final msg = await r.resetToAccount(s.data, s.catalog);
                                  if (context.mounted) toast(context, msg);
                                },
                        ),
                      ),
                    ],
                  ])),
              ]),
              // 18.0: only admins see this (one check per session, signed-in users only).
              ListenableBuilder(
                listenable: AdminState.instance,
                builder: (context, _) {
                  AdminState.instance.check(AppScope.of(context));
                  if (!AdminState.instance.isAdmin) return const SizedBox.shrink();
                  return const SettingsSection(id: 'admin', title: 'ADMIN', icon: Icons.admin_panel_settings_outlined, initiallyOpen: true, children: [Panel(child: AdminSettings())]);
                },
              ),
              SettingsSection(id: 'backup', title: 'BACKUP', icon: Icons.backup_outlined, initiallyOpen: false, children: [
                  Panel(child: Column(children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(s.cloud.user == null ? Icons.cloud_off_outlined : Icons.cloud_done_outlined, color: s.cloud.user == null ? VColors.amber : VColors.green),
                      title: const Text('Cloud backup', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          s.cloud.user == null
                              ? 'Log in to your VALOWISH account to keep every profile in the cloud: lists, rules, plans, loadouts, presets, purchases and shop history. Never your password or Riot tokens.'
                              : 'On: every change is saved to your VALOWISH account, so another phone, PC or the website gets it back when you log in.',
                          style: const TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    if (s.cloud.user != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.schedule, color: VColors.muted),
                        title: const Text('Last backup', style: TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Text(() {
                          final t = DateTime.tryParse(s.cloud.lastSync);
                          if (t == null) return '—';
                          final d = DateTime.now().toUtc().difference(t);
                          return d.inMinutes < 1 ? 'just now' : d.inHours < 1 ? '${d.inMinutes}m ago' : d.inDays < 1 ? '${d.inHours}h ago' : '${d.inDays}d ago';
                        }(), style: VText.b(12, color: VColors.muted)),
                      ),
                    if (s.cloud.user != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.sync, color: VColors.muted),
                        title: const Text('Sync now', style: TextStyle(fontWeight: FontWeight.w700)),
                        onTap: () async {
                          await s.cloud.syncNow();
                          if (context.mounted) toast(context, 'Synced');
                        },
                      ),
                  ])),
                  const SizedBox(height: 8),
                  Panel(child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.backup_outlined, color: VColors.red),
                    title: const Text('Backups', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Save, restore, share or import all your VALOWISH data, and set automatic backups: how often, one file or a new one each time, and where.', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
                  )),
              ]),
            ]),
            page([
              SettingsSection(id: 'store', title: 'DAILY STORE', icon: Icons.storefront, initiallyOpen: true, children: [
                  Panel(child: Column(children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: StorePrefs.instance.strategy,
                      onChanged: (v) => StorePrefs.instance.set(strategy: v),
                      title: const Text('Strategy', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Purchase rules, recommendations and buy/skip calls. Off: a plain store with your offers', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: StorePrefs.instance.badges,
                      onChanged: StorePrefs.instance.strategy ? (v) => StorePrefs.instance.set(badges: v) : null,
                      title: const Text('Badges on offers', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('BUY NOW, HIGH PRIORITY, SKIP… on each offer in the Daily Store', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: StorePrefs.instance.revealFor('daily'),
                      onChanged: (v) => StorePrefs.instance.put('reveal.daily', v ? 'tap' : 'off'),
                      title: const Text('Click to reveal: Daily Store', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Offers start face down and turn over when you tap them', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: StorePrefs.instance.revealFor('night'),
                      onChanged: StorePrefs.instance.on('reveal.same') ? null : (v) => StorePrefs.instance.put('reveal.night', v ? 'tap' : 'off'),
                      title: const Text('Click to reveal: Night Market', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('With the game\'s Night Market animation', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.style_outlined, color: VColors.red),
                      title: const Text('Store Experience', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Card reveal, prices and ownership, share picture, wishlist hints', style: TextStyle(fontSize: 11, color: VColors.muted)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openStoreExperience(context),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history, color: VColors.red),
                      title: const Text('Activity history', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Every collection change, with undo and redo', style: TextStyle(fontSize: 11, color: VColors.muted)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openActivityHistory(context),
                    ),
                  ])),
              ]),
              SettingsSection(id: 'bundles', title: 'BUNDLE EDITING', icon: Icons.inventory_2_outlined, initiallyOpen: false, children: [
                  Live(builder: (context, s) {
                    final d = s.data;
                    final edited = asMap(d.db['bundleContents']).entries.where((e) => e.value is List && (e.value as List).isNotEmpty).length;
                    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: bundleEditingOn(d),
                        onChanged: (v) => setBundleEditing(d, v),
                        title: const Text('Edit bundles', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: const Text('Adds EDIT BUNDLE to every bundle page: set its contents (skins, buddies, cards, sprays, titles, flexes), each item\'s price, what\'s included free, and the bundle price. Synced with the website.', style: TextStyle(fontSize: 11, color: VColors.muted)),
                      ),
                      if (edited > 0)
                        Row(children: [
                          Expanded(child: Text('$edited BUNDLE${edited == 1 ? '' : 'S'} EDITED BY YOU', style: VText.m(10))),
                          TextButton(
                            onPressed: () async {
                              if (!await confirm(context, title: 'RESET ALL BUNDLE EDITS?', message: 'Every bundle goes back to the contents and prices VALOWISH found. This can\'t be undone.', ok: 'RESET', danger: true)) return;
                              d.db['bundleContents'] = <String, dynamic>{};
                              d.db['bundleEdits'] = <String, dynamic>{};
                              d.save();
                            },
                            child: const Text('RESET ALL'),
                          ),
                        ]),
                    ]));
                  }),
              ]),
              SettingsSection(id: 'notifications', title: 'NOTIFICATIONS AND STORE ALERTS', icon: Icons.notifications_outlined, initiallyOpen: false, children: [
                  const SocialNotifySettings(),
                  const SizedBox(height: 8),
                  const StreakAlertSwitches(),
                  const SizedBox(height: 8),
                  ListenableBuilder(
                    listenable: AppNotifications.instance,
                    builder: (context, _) {
                      final n = AppNotifications.instance;
                      if (!n.supported) return const Panel(child: Muted('Notifications are available on Android, iOS and Windows.', size: 12));
                      return Panel(child: Column(children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: n.isOn('update'),
                          onChanged: (v) => n.setOn('update', v),
                          title: const Text('New version', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('When a new VALOWISH version is out', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                        Builder(builder: (context) {
                          final accounts = AppScope.of(context).riot.accounts;
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 6, bottom: 2),
                              child: Text('Store alerts', style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            const Text('Daily Store, Premium skins, wishlist, Night Market, new bundles and a reminder, chosen per Riot account.',
                                style: TextStyle(fontSize: 11, color: VColors.muted)),
                            if (accounts.isEmpty)
                              const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Muted('Sign in with Riot to get store alerts.', size: 11)),
                            for (final a in accounts)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: const Icon(Icons.notifications_active_outlined, color: VColors.red),
                                title: Text(a.riotId),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => openAlertSettings(context, a.puuid),
                              ),
                          ]);
                        }),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: n.isOn('patch'),
                          onChanged: (v) => n.setOn('patch', v),
                          title: const Text('VALORANT patch notes', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('When new game patch notes are out', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: n.isOn('mailbox'),
                          onChanged: (v) => n.setOn('mailbox', v),
                          title: const Text('Mailbox', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('When Riot sends a new message to your VALORANT mailbox (report feedback, notices). Checked in the background about once an hour, so it can come later', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: n.isOn('news'),
                          onChanged: (v) => n.setOn('news', v),
                          title: const Text('News & announcements', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('Messages from VALOWISH about new features and important changes. Sent rarely', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: n.isOn('reset'),
                          onChanged: (v) => n.setOn('reset', v),
                          title: const Text('Store reset', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text('Every day when your VALORANT store gets new offers (00:00 UTC)', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                        Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: n.test, child: const Text('SEND A TEST NOTIFICATION'))),
                      ]));
                    },
                  ),
              ]),
            ]),
            page([
              SettingsSection(id: 'minigames', title: 'MINIGAMES', icon: Icons.sports_esports_outlined, initiallyOpen: false, children: const [Panel(child: MinigameSettings())]),
            ]),
            page([
              SettingsSection(id: 'instalock', title: 'INSTALOCKER', icon: Icons.bolt, initiallyOpen: false, children: const [InstalockerSettings()]),
              SettingsSection(id: 'live', title: 'LIVE GAME', icon: Icons.sensors, initiallyOpen: false, children: [
                  ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => Panel(child: Column(children: [
                      InfoSwitch(
                        icon: Icons.sensors,
                        title: 'Auto-detect game & party',
                        info: 'While Live is open, VALOWISH asks Riot every few seconds whether you are in a lobby, agent select or a match. Off: nothing refreshes by itself; pull down to refresh.',
                        value: StorePrefs.instance.on('live.autoDetect'),
                        onChanged: (v) => StorePrefs.instance.put('live.autoDetect', v),
                      ),
                      InfoSwitch(
                        icon: Icons.open_in_new,
                        title: 'Open game automatically',
                        info: 'When a match starts (agent select), VALOWISH jumps to Live by itself. Only while the app is open and Auto-detect is on.',
                        value: StorePrefs.instance.on('live.openGame'),
                        onChanged: (v) => StorePrefs.instance.put('live.openGame', v),
                      ),
                      InfoSwitch(
                        icon: Icons.bar_chart,
                        title: 'Live match score',
                        info: "During a match VALOWISH connects to Riot's chat and reads the round score your game shares, live in the Game view. Off: no score and no chat connection for it; friends and chat keep working.",
                        value: StorePrefs.instance.on('live.score'),
                        onChanged: (v) => StorePrefs.instance.put('live.score', v),
                      ),
                      InfoSwitch(
                        icon: Icons.visibility_outlined,
                        title: 'Show hidden players',
                        info: 'Players who hide their name (streamer mode) show their real Riot ID, rank, profile and loadout, marked STREAMER MODE. Off: they show as their agent, like in the game.',
                        value: StorePrefs.instance.on('live.reveal'),
                        onChanged: (v) => StorePrefs.instance.put('live.reveal', v),
                      ),
                      InfoSwitch(
                        icon: Icons.trending_up,
                        title: 'Show peak rank in game details',
                        info: 'Every player shows their peak rank and its icon next to their current rank, in Live, your party and matches.',
                        value: StorePrefs.instance.on('live.peakRank'),
                        onChanged: (v) => StorePrefs.instance.put('live.peakRank', v),
                      ),
                      InfoSwitch(
                        icon: Icons.phone_android,
                        title: 'Match notification',
                        info: 'A notification when a match is found (agent select starts) while VALOWISH is open on another tab.',
                        value: StorePrefs.instance.on('live.notify'),
                        onChanged: (v) => StorePrefs.instance.put('live.notify', v),
                      ),
                  ]))),
              ]),
              SettingsSection(id: 'overwolf', title: 'LIVE BOARD & ADD-ON', icon: Icons.extension_outlined, initiallyOpen: false, children: [
                  ListenableBuilder(
                    listenable: Listenable.merge([LiveBoard.instance, StorePrefs.instance]),
                    builder: (context, _) {
                      final code = s.cloud.user == null ? '' : liveCode(s.data);
                      final use = StorePrefs.instance.on('addon.use');
                      return Panel(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (kAddonBeta)
                            const _BetaLocked(icon: Icons.leaderboard_outlined, title: 'Board in a match')
                          else
                          InfoSwitch(
                            icon: Icons.leaderboard_outlined,
                            title: 'Board in a match',
                            info: 'A Board tab next to Players & parties during a match, like the game\'s Tab screen: both teams in frag order with agent, rank and level. Off: just the players.',
                            value: StorePrefs.instance.on('live.board'),
                            onChanged: (v) => StorePrefs.instance.put('live.board', v),
                          ),
                          if (kAddonBeta) ...[
                            const _BetaLocked(icon: Icons.extension_outlined, title: 'Use the Overwolf add-on'),
                            const _BetaLocked(icon: Icons.campaign_outlined, title: 'Add-on notice on the board'),
                            const Padding(padding: EdgeInsets.only(top: 6), child: Muted('The match board and the Overwolf add-on are currently in beta, so they\'re off for everyone for now. They will come back in a later update.', size: 11)),
                          ] else ...[
                          InfoSwitch(
                            icon: Icons.extension_outlined,
                            title: 'Use the Overwolf add-on',
                            info: 'Windows: the free VALOWISH add-on for Overwolf sends live kills, deaths, assists, credits, guns, shields and ult points to the board, on this PC and on your phone. Off: VALOWISH doesn\'t listen for it.',
                            value: use,
                            onChanged: (v) => StorePrefs.instance.put('addon.use', v),
                          ),
                          InfoSwitch(
                            icon: Icons.campaign_outlined,
                            title: 'Add-on notice on the board',
                            info: 'A card under the board that explains the add-on while it isn\'t sending numbers.',
                            value: StorePrefs.instance.on('addon.notice'),
                            onChanged: (v) => StorePrefs.instance.put('addon.notice', v),
                          ),
                          ],
                          if (use && !kAddonBeta) ...[
                            const Divider(height: 24),
                            Row(children: [
                              Icon(LiveBoard.instance.addonConnected ? Icons.check_circle : Icons.radio_button_unchecked,
                                  size: 16, color: LiveBoard.instance.addonConnected ? VColors.green : VColors.muted),
                              const SizedBox(width: 8),
                              Text(LiveBoard.instance.addonConnected ? 'ADD-ON CONNECTED TO THIS PC' : 'ADD-ON NOT CONNECTED YET',
                                  style: VText.m(10, color: LiveBoard.instance.addonConnected ? VColors.green : VColors.muted, spacing: 1)),
                            ]),
                            const SizedBox(height: 10),
                            Text('YOUR LIVE CODE', style: VText.m(10, color: VColors.muted, spacing: 2)),
                            const SizedBox(height: 4),
                            if (code.isEmpty)
                              const Muted('Log in to your VALOWISH account to get your code: it links the add-on to your phone.', size: 12)
                            else
                              Row(children: [
                                Expanded(child: SelectableText(code, style: VText.d(22, weight: FontWeight.w900, spacing: 2))),
                                IconButton(
                                  tooltip: 'Copy',
                                  icon: const Icon(Icons.copy, size: 18),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: code));
                                    toast(context, 'Live code copied');
                                  },
                                ),
                              ]),
                            const SizedBox(height: 4),
                            const Muted('With VALOWISH open on the same PC the add-on picks the code up by itself. Keep it private: it lets a device follow your matches.', size: 11),
                            const SizedBox(height: 12),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              FilledButton.icon(
                                onPressed: () => launchUrl(Uri.parse(kOverwolfAddonDownload), mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.download, size: 18),
                                label: Text('DOWNLOAD ADD-ON $kAppVersionLabel'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => launchUrl(Uri.parse(kOverwolfAddonUrl), mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.format_list_numbered, size: 18),
                                label: const Text('HOW TO INSTALL'),
                              ),
                            ]),
                          ],
                        ]),
                      );
                    },
                  ),
              ]),
              if (!kIsWeb) SettingsSection(id: 'discord', title: 'DISCORD STATUS', icon: Icons.discord, initiallyOpen: false, children: const [DiscordSettings()]),
            ]),
            page([
              SettingsSection(id: 'social', title: 'FRIENDS & CHAT', icon: Icons.forum_outlined, initiallyOpen: false, children: const [_KeepChats()]),
              SettingsSection(id: 'safety', title: 'SAFETY', icon: Icons.shield_outlined, initiallyOpen: false, children: [
                  ListenableBuilder(listenable: StorePrefs.instance, builder: (context, _) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      InfoSwitch(
                        icon: Icons.shield_outlined,
                        title: 'Disable risky features',
                        info: 'Turns off everything that acts in your game for you: picking and locking an agent, the Instalocker, leaving a match, starting or stopping the queue, changing the queue, ready, custom game and The Range. Party code, invites and open/closed stay on. Ranks, players and matches stay visible.',
                        value: StorePrefs.instance.on('risky.off'),
                        onChanged: (v) => StorePrefs.instance.put('risky.off', v),
                      ),
                      const Muted('Riot does not officially support controlling the game from another device. Use these at your own risk.', size: 10),
                      const Divider(height: 20),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.devices_other, color: VColors.muted),
                        title: const Text('Platform', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: const Text('Which queues and modes Live shows: PC or console', style: TextStyle(fontSize: 11, color: VColors.muted)),
                        trailing: DropdownButton<bool>(
                          value: StorePrefs.instance.on('platform.console'),
                          items: const [DropdownMenuItem(value: false, child: Text('PC')), DropdownMenuItem(value: true, child: Text('Console'))],
                          onChanged: (v) => StorePrefs.instance.put('platform.console', v ?? false),
                        ),
                      ),
                  ]))),
              ]),
            ]),
            page([
              // 33.0: themes and your own tabs.
              SettingsSection(id: 'look', title: 'THEME', icon: Icons.palette_outlined, initiallyOpen: true, children: const [LookPicker()]),
              SettingsSection(id: 'tabs', title: 'YOUR TABS', icon: Icons.view_carousel_outlined, initiallyOpen: true, children: [
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Muted('Move, add and hide tabs, make main tabs of your own, and switch between layouts with presets.', size: 12),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final p in TabLayout.pages)
                        ActionChip(label: Text(p == 'main' ? 'DOCK & SIDEBAR' : p.toUpperCase()), onPressed: () => openTabEditor(context, p)),
                      ActionChip(avatar: const Icon(Icons.dashboard_customize_outlined, size: 17, color: VColors.gold), side: const BorderSide(color: VColors.gold), label: const Text('PRESETS'), onPressed: () => openTabPresets(context)),
                    ]),
                  ]),
                ),
              ]),
              // 27.0: every sound, each with its own switch.
              SettingsSection(id: 'sounds', title: 'SOUNDS', icon: Icons.volume_up_outlined, initiallyOpen: false, children: [
                ListenableBuilder(
                  listenable: StorePrefs.instance,
                  builder: (context, _) => Panel(
                    child: Column(children: [
                      for (final k in UiSfx.kinds)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: StorePrefs.instance.on(k.$1),
                          onChanged: (v) => StorePrefs.instance.put(k.$1, v),
                          title: Text(k.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(k.$3, style: const TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                      const SizedBox(height: 6),
                      Row(children: [
                        TextButton.icon(onPressed: () { for (final k in UiSfx.kinds) { StorePrefs.instance.put(k.$1, true); } }, icon: const Icon(Icons.volume_up, size: 18), label: const Text('ALL ON')),
                        TextButton.icon(onPressed: () { for (final k in UiSfx.kinds) { StorePrefs.instance.put(k.$1, false); } }, icon: const Icon(Icons.volume_off, size: 18), label: const Text('ALL OFF')),
                      ]),
                    ]),
                  ),
                ),
              ]),
              SettingsSection(id: 'performance', title: 'PERFORMANCE', icon: Icons.speed, initiallyOpen: true, children: [
                ListenableBuilder(
                  listenable: StorePrefs.instance,
                  builder: (context, _) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('PERFORMANCE MODE', style: VText.m(10, color: VColors.text)),
                    const Muted('How much of your device VALOWISH may use.', size: 11),
                    const SizedBox(height: 4),
                    for (final o in [
                      ('auto', 'Auto', 'Balanced and optimized for this device. Recommended.'),
                      ('potato', 'Potato ${deviceWord(context)}', 'For older devices: the least memory and CPU, lighter pictures, no decorative animations or page transitions. Smooth on anything.'),
                      ('nasa', 'NASA ${deviceWord(context)}', 'For powerful devices: keeps many more pictures in memory and loads sharper art, so scrolling back is instant. Uses much more memory.'),
                      if (fullPowerPossible) ('full', 'Full power', 'VALOWISH takes whatever it needs, up to a fifth of the memory you say this computer has. Every tab is ready before you open it, and pictures stay loaded in full quality.'),
                    ])
                      RadioListTile<String>(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: o.$1,
                        groupValue: perfMode(),
                        onChanged: (v) => StorePrefs.instance.put('perf.mode', v!),
                        title: Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(o.$3, style: const TextStyle(fontSize: 11, color: VColors.muted)),
                      ),
                    if (perfMode() == 'full') const FullPowerRam(),
                    const Muted('Applies right away. Minigames can be turned off below to use even less.', size: 10),
                    const Divider(height: 22),
                    const TabsOffSwitch(),
                  ])),
                ),
                if (GraphicsCard.supported) const Padding(padding: EdgeInsets.only(top: 8), child: GraphicsCardPicker()),
              ]),
              // 34.0: computers only.
              if (AppWindow.supported) SettingsSection(id: 'window', title: 'WINDOW', icon: Icons.desktop_windows_outlined, initiallyOpen: true, children: const [WindowSettings()]),
              SettingsSection(id: 'interface', title: 'INTERFACE', icon: Icons.aspect_ratio, initiallyOpen: true, children: [
                  ListenableBuilder(
                    listenable: StorePrefs.instance,
                    builder: (context, _) => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('GUI SCALE', style: VText.m(10, color: VColors.text)),
                      const Muted('How big everything is, like Minecraft\'s GUI scale. Auto makes the computer app the size of the phone app.', size: 11),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final o in kUiScales)
                          ChoiceChip(
                            label: Text(o.$1 == 'auto' ? 'AUTO' : '${o.$2} · ${(double.parse(o.$1) * 100).round()}%'),
                            selected: StorePrefs.instance.get<String>('ui.scale') == o.$1,
                            onSelected: (_) => StorePrefs.instance.put('ui.scale', o.$1),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      const _ScaleSlider(),
                      const SizedBox(height: 14),
                      Text('LOADING SCREEN AT LAUNCH', style: VText.m(10, color: VColors.text)),
                      const SizedBox(height: 6),
                      for (final o in const [
                        ('default', 'Default', 'The full VALOWISH loading screen.'),
                        ('fast', 'Accelerated', 'The same loading screen, the bar moves much faster.'),
                        ('instant', 'Instant', 'No loading screen: the app opens as soon as it\'s ready.'),
                      ])
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: o.$1,
                          groupValue: StorePrefs.instance.get<String>('launch.loading'),
                          onChanged: (v) => StorePrefs.instance.put('launch.loading', v!),
                          title: Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(o.$3, style: const TextStyle(fontSize: 11, color: VColors.muted)),
                        ),
                      const Muted('Applies the next time you open VALOWISH.', size: 10),
                    ])),
                  ),
              ]),
              SettingsSection(id: 'reminders', title: 'REMINDERS', icon: Icons.lightbulb_outline, initiallyOpen: false, children: [
                  Panel(child: Column(children: [
                    FutureBuilder<SharedPreferences>(
                      future: SharedPreferences.getInstance(),
                      builder: (c, snap) {
                        final p = snap.data;
                        final until = p?.getInt('valowish_account_note_until') ?? 0;
                        return StatefulBuilder(builder: (c, set) => SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: until <= DateTime.now().millisecondsSinceEpoch,
                              onChanged: p == null ? null : (v) async {
                                await p.setInt('valowish_account_note_until', v ? 0 : 8640000000000000);
                                set(() {});
                              },
                              title: const Text('"No VALOWISH account" note', style: TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: const Text('The note at the top when you aren\'t signed in (shows again after a restart)', style: TextStyle(fontSize: 11, color: VColors.muted)),
                            ));
                      },
                    ),
                  ])),
              ]),
              SettingsSection(id: 'offline', title: 'OFFLINE & STORAGE', icon: Icons.offline_pin_outlined, initiallyOpen: false, children: [
                  Panel(
                    padding: EdgeInsets.zero,
                    child: ListenableBuilder(
                      listenable: MediaCache.instance,
                      builder: (context, _) {
                        final st = MediaCache.instance.stats;
                        return ListTile(
                          leading: const Icon(Icons.offline_pin_outlined, color: VColors.red),
                          title: const Text('Offline & storage', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(st == null ? 'Artwork and demo videos for offline use' : 'Artwork and videos kept on this device: ${formatBytes(st.total)}',
                              style: const TextStyle(fontSize: 11, color: VColors.muted)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openOfflineScreen(context),
                        );
                      },
                    ),
                  ),
              ]),
              SettingsSection(id: 'catalog', title: 'GAME CATALOG', icon: Icons.dataset_outlined, initiallyOpen: false, children: [
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s.catalog.kind('skins').length} skins loaded', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const Muted('From valorant-api.com (unofficial, public). Refreshed automatically every 18 hours.', size: 11),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: s.catalog.isLoading('skins') ? null : () async {
                        await s.catalog.ensure('skins', force: true);
                        if (context.mounted) toast(context, s.catalog.error ?? 'Catalog refreshed');
                      },
                      child: Text(s.catalog.isLoading('skins') ? 'REFRESHING…' : 'REFRESH NOW'),
                    ),
                  ])),
              ]),
              SettingsSection(id: 'updates', title: 'UPDATES', icon: Icons.system_update_outlined, initiallyOpen: true, children: [
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('Version $kAppVersionLabel', style: const TextStyle(fontWeight: FontWeight.w800))),
                      s.updater.checking
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : OutlinedButton(onPressed: () => s.updater.check(), child: const Text('CHECK FOR UPDATES')),
                    ]),
                    if (s.updater.message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Muted(s.updater.message!)),
                    if (s.updater.available)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: FilledButton.icon(
                          onPressed: () => launchUrl(Uri.parse(s.updater.url), mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: Text('DOWNLOAD ${s.updater.latestName.toUpperCase()}'),
                        ),
                      ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: s.updater.popupOn,
                      onChanged: (v) => s.updater.setOptions(popup: v),
                      title: const Text('Update popup', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Shows as soon as a new version is out, and again on every launch and check until you update', style: TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: s.updater.autoUpdate,
                      onChanged: (v) => s.updater.setOptions(auto: v),
                      title: const Text('Update automatically', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(!kIsWeb && Platform.isAndroid
                          ? 'Downloads the new version by itself and opens the installer (Android asks you to confirm the install)'
                          : 'On this device the popup takes you to the download; automatic install works on Android', style: const TextStyle(fontSize: 11, color: VColors.muted)),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Check for updates', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final o in kUpdateEvery)
                            ChoiceChip(label: Text(o.$2), selected: s.updater.every == o.$1, onSelected: (_) => s.updater.setOptions(everyMinutes: o.$1)),
                        ]),
                      ),
                    ),
                    Muted('Checks on every launch${s.updater.every == 0 ? ', and every 15 minutes while VALOWISH is open' : ' when it\'s due, and while VALOWISH is open'}.${s.updater.lastChecked == null ? '' : ' Last check: ${_clockOf(s.updater.lastChecked!)}.'}', size: 11),
                  ])),
              ]),
            ]),
            page([
              SettingsSection(id: 'about', title: 'ABOUT', icon: Icons.info_outline, initiallyOpen: true, children: [
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('VALOWISH', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 2)),
                    Muted('Version $kAppVersionLabel · matches website v$kWebsiteVersion'),
                    const SizedBox(height: 4),
                    const Muted('By Alex Godly. Unofficial fan project — not affiliated with or endorsed by Riot Games.', size: 11),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton(onPressed: () => launchUrl(Uri.parse(kWebsiteUrl), mode: LaunchMode.externalApplication), child: const Text('OPEN WEBSITE')),
                      OutlinedButton(onPressed: () => launchUrl(Uri.parse('$kRepoUrl/releases/latest'), mode: LaunchMode.externalApplication), child: const Text('LATEST RELEASE')),
                    ]),
                    // 18.0.1: the Discord server (admins change the link in Admin › App settings).
                    ListenableBuilder(
                      listenable: AppSettings.instance,
                      builder: (context, _) {
                        AppSettings.instance.load();
                        final url = AppSettings.instance.discord;
                        if (url.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: ShapeDecoration(
                              shape: cutShape(cut: 12, side: BorderSide(color: const VColor(0xFF5865F2).withValues(alpha: 0.6))),
                              gradient: LinearGradient(colors: [const VColor(0xFF5865F2).withValues(alpha: 0.2), VColors.panel2]),
                            ),
                            child: Row(children: [
                              const Icon(Icons.discord, color: VColor(0xFF5865F2), size: 30),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('JOIN THE DISCORD', style: VText.d(18, weight: FontWeight.w900)),
                                const Muted('News, updates, help and the VALOWISH community.', size: 11),
                              ])),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(backgroundColor: const VColor(0xFF5865F2)),
                                onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.open_in_new, size: 16),
                                label: const Text('JOIN'),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: ShapeDecoration(
                        shape: cutShape(cut: 12, side: BorderSide(color: const VColor(0xFF29ABE0).withValues(alpha: 0.6))),
                        gradient: LinearGradient(colors: [const VColor(0xFF29ABE0).withValues(alpha: 0.18), VColors.panel2]),
                      ),
                      child: Row(children: [
                        const Icon(Icons.local_cafe, color: VColor(0xFF29ABE0), size: 30),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('SUPPORT VALOWISH', style: VText.d(18, weight: FontWeight.w900)),
                          const Muted('VALOWISH is free. If it helps you, you can buy me a coffee on Ko-fi.', size: 11),
                        ])),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const VColor(0xFF29ABE0)),
                          onPressed: () => launchUrl(Uri.parse('https://ko-fi.com/alexgodly'), mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.favorite, size: 16),
                          label: const Text('DONATE'),
                        ),
                      ]),
                    ),
                  ])),
              ]),
              SettingsSection(id: 'servers', title: 'VALORANT SERVERS', icon: Icons.dns_outlined, initiallyOpen: false, children: [
                  Panel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: const Icon(Icons.dns_outlined, color: VColors.red),
                      title: const Text('Server status', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Riot\'s live issues and maintenance for each region', style: TextStyle(fontSize: 11, color: VColors.muted)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openServerStatus(context, region: AppScope.of(context).riot.active?.region),
                    ),
                  ),
              ]),
              SettingsSection(id: 'crashes', title: 'CRASH REPORTS', icon: Icons.bug_report_outlined, initiallyOpen: false, children: [
                  ListenableBuilder(
                    listenable: CrashLog.instance,
                    builder: (context, _) {
                      final n = CrashLog.instance.entries.length;
                      return Panel(child: Row(children: [
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(n == 0 ? 'No crashes recorded' : '$n report${n == 1 ? '' : 's'} on this device', style: const TextStyle(fontWeight: FontWeight.w800)),
                          const Muted('Kept only on this device. Copy one into a bug report if VALOWISH misbehaves.', size: 11),
                        ])),
                        OutlinedButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrashReportsScreen())),
                          child: const Text('VIEW'),
                        ),
                      ]));
                    },
                  ),
              ]),
              const SizedBox(height: 16),
              const Panel(child: Muted('Your data is saved on this device and, when you log in (Profile), synced with the VALOWISH website account.', size: 11)),
              const SizedBox(height: 8),
              const Center(child: Text('ALEX GODLY', style: TextStyle(color: VColors.muted, fontSize: 10, letterSpacing: 3))),
            ]),
          ]);
        }),
    );
  }
}

/// A settings section that folds open and closed (remembered on this device).
class SettingsSection extends StatefulWidget {
  static Future<void> preload() async => _SettingsSectionState.prefs ??= await SharedPreferences.getInstance();
  const SettingsSection({super.key, required this.id, required this.title, required this.icon, required this.children, this.initiallyOpen = false});
  final String id, title;
  final IconData icon;
  final List<Widget> children;
  final bool initiallyOpen;
  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  /// Read once at startup, so sections open in their saved state without a jump.
  static SharedPreferences? prefs;
  late bool open = SettingsJump.open == widget.id || (prefs?.getBool('settings.open.${widget.id}') ?? widget.initiallyOpen);

  @override
  void initState() {
    super.initState();
    if (prefs != null) return;
    SharedPreferences.getInstance().then((p) {
      prefs = p;
      final v = p.getBool('settings.open.${widget.id}');
      if (v != null && v != open && mounted) setState(() => open = v);
    });
  }

  void _toggle() {
    setState(() => open = !open);
    SharedPreferences.getInstance().then((p) => p.setBool('settings.open.${widget.id}', open));
  }

  @override
  Widget build(BuildContext context) {
    if (SettingsJump.open == widget.id && !open) open = true;
    return Padding(
      key: SettingsJump.keys.putIfAbsent(widget.id, GlobalKey.new),
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: ShapeDecoration(
          color: VColors.panel.withValues(alpha: 0.6),
          shape: cutShape(cut: 12, side: BorderSide(color: open ? VColors.red.withValues(alpha: 0.45) : VColors.line)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(children: [
                Icon(widget.icon, size: 20, color: open ? VColors.red : VColors.muted),
                const SizedBox(width: 10),
                Expanded(child: Text(widget.title, style: VText.d(17, weight: FontWeight.w900))),
                AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: const Icon(Icons.expand_more, color: VColors.muted)),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children))
                : const SizedBox(width: double.infinity),
          ),
        ]),
      ),
    );
  }
}

class CrashReportsScreen extends StatelessWidget {
  const CrashReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CrashLog.instance,
      builder: (context, _) {
        final log = CrashLog.instance;
        return Scaffold(
          appBar: AppBar(title: const Text('CRASH REPORTS'), actions: [
            if (log.entries.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: log.entries.map((e) => e.report()).join('\n\n────────\n\n')));
                  if (context.mounted) toast(context, 'All reports copied');
                },
                child: const Text('COPY ALL'),
              ),
            if (log.entries.isNotEmpty)
              IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirm(context, title: 'CLEAR CRASH REPORTS?', ok: 'CLEAR', message: 'Deletes every saved report on this device.')) log.clear();
                },
              ),
          ]),
          body: log.entries.isEmpty
              ? const Center(child: Muted('Nothing here. VALOWISH has not crashed on this device since 1.5.'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  itemCount: log.entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final e = log.entries[i];
                    return Panel(
                      accent: e.closed ? VColors.red : VColors.amber,
                      child: Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text(e.closed ? 'CLOSED UNEXPECTEDLY' : 'ERROR', style: VText.d(16, weight: FontWeight.w900, color: e.closed ? VColors.red : VColors.amber)),
                          subtitle: Muted('${e.at.toLocal().toString().substring(0, 16)} · ${e.version}${e.screen.isEmpty ? '' : ' · ${e.screen}'}\n${e.message}', size: 11),
                          children: [
                            Align(alignment: Alignment.centerLeft, child: SelectableText(e.report(), style: VText.m(10, color: VColors.text))),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () async {
                                  await Clipboard.setData(ClipboardData(text: e.report()));
                                  if (context.mounted) toast(context, 'Report copied');
                                },
                                icon: const Icon(Icons.copy, size: 16),
                                label: const Text('COPY'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}


String _clockOf(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  final now = DateTime.now();
  final today = t.year == now.year && t.month == now.month && t.day == now.day;
  return '${today ? 'today' : '${t.day}/${t.month}'} ${two(t.hour)}:${two(t.minute)}';
}


/// Keep Riot chats on this device (8.0).
class _KeepChats extends StatefulWidget {
  const _KeepChats();
  @override
  State<_KeepChats> createState() => _KeepChatsState();
}

class _KeepChatsState extends State<_KeepChats> {
  bool? on;
  @override
  void initState() {
    super.initState();
    RiotChat.keepChats().then((v) => mounted ? setState(() => on = v) : null);
  }

  @override
  Widget build(BuildContext context) => Panel(
        child: InfoSwitch(
          icon: Icons.save_outlined,
          title: 'Keep chats on this device',
          info: 'Your Riot conversations stay in Inbox after you close the app, saved only on this device (never in the cloud), up to 500 messages per chat. Off: only what Riot still has shows up, and the saved chats are deleted from this device.',
          value: on ?? true,
          onChanged: on == null
              ? null
              : (v) async {
                  if (!v && !await confirm(context, title: 'DELETE SAVED CHATS?', message: 'Turning this off deletes the chats saved on this device.', ok: 'TURN OFF', danger: true)) return;
                  await RiotChat.instance.setKeepChats(v);
                  if (mounted) setState(() => on = v);
                },
        ),
      );
}


/// Any GUI scale from 60% to 150% (8.0). It applies when you let go, so the
/// screen doesn't jump around while you drag.
class _ScaleSlider extends StatefulWidget {
  const _ScaleSlider();
  @override
  State<_ScaleSlider> createState() => _ScaleSliderState();
}

class _ScaleSliderState extends State<_ScaleSlider> {
  double? drag;
  @override
  Widget build(BuildContext context) {
    final v = drag ?? uiScaleValue().clamp(0.6, 1.5);
    return Row(children: [
      Text('${(v * 100).round()}%', style: VText.d(18, weight: FontWeight.w900)),
      Expanded(
        child: Slider(
          value: v,
          min: 0.6,
          max: 1.5,
          divisions: 18,
          label: '${(v * 100).round()}%',
          onChanged: (x) => setState(() => drag = x),
          onChangeEnd: (x) {
            StorePrefs.instance.put('ui.scale', x.toStringAsFixed(2));
            setState(() => drag = null);
          },
        ),
      ),
      TextButton(onPressed: () => StorePrefs.instance.put('ui.scale', '1.0'), child: const Text('RESET')),
    ]);
  }
}

/// 17.0: what to call this device in the performance modes.
String deviceWord(BuildContext context) {
  final p = Theme.of(context).platform;
  final mobile = !kIsWeb && (p == TargetPlatform.android || p == TargetPlatform.iOS);
  if (!mobile) return 'PC';
  return MediaQuery.sizeOf(context).shortestSide >= 600 ? 'Tablet' : 'Mobile';
}

/// 21.0.2: a locked setting while the add-on is in beta.
class _BetaLocked extends StatelessWidget {
  const _BetaLocked({required this.icon, required this.title});
  final IconData icon;
  final String title;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: 0.6,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(icon, size: 20, color: VColors.muted),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: VText.b(14, weight: FontWeight.w700))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: VColors.amber.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10), border: Border.all(color: VColors.amber.withValues(alpha: 0.6))),
              child: Text('CURRENTLY IN BETA', style: VText.b(9, weight: FontWeight.w900, color: VColors.amber)),
            ),
            const SizedBox(width: 10),
            const Icon(Icons.lock, size: 18, color: VColors.muted),
            const SizedBox(width: 6),
            const Switch(value: false, onChanged: null),
          ]),
        ),
      );
}
