// VALORANT server status per region: Current and Recently resolved issues and
// maintenance, refresh, and a link to Riot's status page.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/server_status.dart';
import 'theme.dart';
import 'widgets.dart';

void openServerStatus(BuildContext context, {String? region}) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ServerStatusScreen(region: region), settings: const RouteSettings(name: 'Server status')));

String _ago(DateTime? t) {
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// The server-status button: a dot when your region has an issue.
class ServerStatusButton extends StatefulWidget {
  const ServerStatusButton({super.key});
  @override
  State<ServerStatusButton> createState() => _ServerStatusButtonState();
}

class _ServerStatusButtonState extends State<ServerStatusButton> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final region = s.riot.active?.region ?? 'eu';
    ServerStatus.instance.load(region);
    return ListenableBuilder(
      listenable: ServerStatus.instance,
      builder: (context, _) {
        final issue = ServerStatus.instance.hasIssue(region);
        return IconButton(
          tooltip: issue ? 'Server status: an issue in ${kStatusRegions[region] ?? region}' : 'Server status',
          onPressed: () => openServerStatus(context, region: region),
          icon: Badge(
            isLabelVisible: issue,
            backgroundColor: VColors.gold,
            smallSize: 9,
            child: Icon(Icons.dns_outlined, color: issue ? VColors.gold : null),
          ),
        );
      },
    );
  }
}

class ServerStatusScreen extends StatefulWidget {
  const ServerStatusScreen({super.key, this.region, this.embedded = false});
  final String? region;
  /// Inside another page (Profile): no app bar, room for the dock.
  final bool embedded;
  @override
  State<ServerStatusScreen> createState() => _ServerStatusScreenState();
}

class _ServerStatusScreenState extends State<ServerStatusScreen> {
  late String region = widget.region ?? 'eu';
  bool resolvedTab = false;

  @override
  void initState() {
    super.initState();
    ServerStatus.instance.load(region);
  }

  @override
  Widget build(BuildContext context) {
    final mine = AppScope.of(context).riot.active?.region;
    final actions = <Widget>[
        IconButton(tooltip: 'Riot\'s status page', icon: const Icon(Icons.open_in_new), onPressed: () => launchUrl(Uri.parse(kRiotStatusPage), mode: LaunchMode.externalApplication)),
        ListenableBuilder(
          listenable: ServerStatus.instance,
          builder: (context, _) => IconButton(
            tooltip: 'Refresh',
            onPressed: ServerStatus.instance.loading(region) ? null : () => ServerStatus.instance.load(region, force: true),
            icon: ServerStatus.instance.loading(region) ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
          ),
        ),
    ];
    final body = ListenableBuilder(
        listenable: ServerStatus.instance,
        builder: (context, _) {
          final st = ServerStatus.instance.of(region);
          final list = resolvedTab ? (st?.resolved ?? const []) : (st?.current ?? const []);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, widget.embedded ? 160 : 60), children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final r in kStatusRegions.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: ServerStatus.instance.hasIssue(r.key) ? const Icon(Icons.warning_amber_rounded, size: 16, color: VColors.gold) : null,
                          label: Text('${r.key.toUpperCase()}${r.key == mine ? ' · YOU' : ''}'),
                          selected: region == r.key,
                          onSelected: (_) {
                            setState(() => region = r.key);
                            ServerStatus.instance.load(r.key);
                          },
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
                _Summary(region: region, st: st, loading: ServerStatus.instance.loading(region)),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: Text('CURRENT · ${st?.current.length ?? 0}')),
                    ButtonSegment(value: true, label: Text('RECENTLY RESOLVED · ${st?.resolved.length ?? 0}')),
                  ],
                  selected: {resolvedTab},
                  onSelectionChanged: (v) => setState(() => resolvedTab = v.first),
                ),
                const SizedBox(height: 10),
                if (st == null)
                  const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
                else if (list.isEmpty)
                  Panel(child: Row(children: [
                    Icon(resolvedTab ? Icons.history : Icons.check_circle, color: resolvedTab ? VColors.muted : VColors.green),
                    const SizedBox(width: 10),
                    Expanded(child: Text(resolvedTab ? 'Nothing resolved in the last 7 days.' : 'No issues or maintenance in ${kStatusRegions[region]}.', style: VText.b(13))),
                  ]))
                else
                  for (final it in list) Padding(padding: const EdgeInsets.only(bottom: 8), child: _ItemCard(item: it)),
                const SizedBox(height: 10),
                Muted('From Riot\'s public status feed, the one status.riotgames.com shows.${st?.fetchedAt == null ? '' : ' Updated ${_ago(st!.fetchedAt)}.'}', size: 11),
              ]),
            ),
          );
        },
      );
    if (widget.embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(children: [Expanded(child: Text('SERVER STATUS', style: VText.d(22, weight: FontWeight.w900))), ...actions]),
        ),
        Expanded(child: body),
      ]);
    }
    return Scaffold(appBar: AppBar(title: const Text('SERVER STATUS'), actions: actions), body: body);
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.region, required this.st, required this.loading});
  final String region;
  final RegionStatus? st;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    final issues = st?.current.where((x) => !x.maintenance).length ?? 0;
    final maint = st?.current.where((x) => x.maintenance).length ?? 0;
    final ok = st != null && st!.current.isEmpty;
    final color = st == null ? VColors.muted : ok ? VColors.green : issues > 0 ? VColors.red : VColors.gold;
    return Panel(
      accent: color,
      child: Row(children: [
        Icon(ok ? Icons.verified : Icons.warning_amber_rounded, color: color, size: 34),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((kStatusRegions[region] ?? region).toUpperCase(), style: VText.m(11)),
          Text(
            st == null ? (loading ? 'CHECKING…' : '—') : ok ? 'ALL SYSTEMS NORMAL' : [if (issues > 0) '$issues ISSUE${issues == 1 ? '' : 'S'}', if (maint > 0) '$maint MAINTENANCE'].join(' · '),
            style: VText.d(22, color: color, weight: FontWeight.w900),
          ),
          if (st?.error != null) Text(st!.error!, style: VText.b(11, color: VColors.muted)),
        ])),
      ]),
    );
  }
}

class _ItemCard extends StatefulWidget {
  const _ItemCard({required this.item});
  final StatusItem item;
  @override
  State<_ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<_ItemCard> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final color = it.resolved ? VColors.green : it.maintenance ? VColors.gold : VColors.red;
    final shown = open ? it.updates : it.updates.take(1).toList();
    return Panel(
      accent: color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 6, runSpacing: 4, children: [
          _Tag(it.maintenance ? 'MAINTENANCE' : 'INCIDENT', color),
          if (it.severity.isNotEmpty && !it.maintenance) _Tag(it.severity.toUpperCase(), VColors.muted),
          if (it.status.isNotEmpty) _Tag(it.status.replaceAll('_', ' ').toUpperCase(), VColors.muted),
          if (it.resolved) _Tag('RESOLVED ${_ago(it.resolvedAt).toUpperCase()}', VColors.green),
          for (final p in it.platforms) _Tag(p.toUpperCase(), VColors.muted),
        ]),
        const SizedBox(height: 6),
        Text(it.title.isEmpty ? 'Untitled notice' : it.title, style: VText.d(18, weight: FontWeight.w800)),
        if (it.created != null) Muted('Started ${_ago(it.created)}', size: 11),
        for (final u in shown)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 3, height: 34, color: VColors.line),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u.text, style: VText.b(13)),
                if (u.at != null) Muted(_ago(u.at), size: 10),
              ])),
            ]),
          ),
        if (it.updates.length > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => open = !open),
              icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
              label: Text(open ? 'FEWER UPDATES' : 'ALL ${it.updates.length} UPDATES'),
            ),
          ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(border: Border.all(color: color.withValues(alpha: 0.6))),
        child: Text(text, style: VText.m(9, color: color)),
      );
}
