// Live → agent select (5.0): every agent like the game's grid. Tap to hover
// an agent, hold to lock it. Agents you don't own are greyed with a lock.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../data/store_prefs.dart';
import '../riot/instalocker.dart';
import '../riot/party.dart';
import '../riot/riot_client.dart';
import 'net_image.dart';
import 'theme.dart';
import 'widgets.dart';

/// The agents this Riot account can play.
Set<String> ownedAgents(AppScope s) => {
      ...kFreeAgents,
      for (final x in s.riot.ownedExtras) if (x.startsWith('agents:')) x.substring(7).toLowerCase(),
    };

class AgentSelectGrid extends StatefulWidget {
  const AgentSelectGrid({super.key, required this.matchId, required this.current, required this.locked});
  final String matchId, current;
  final bool locked;
  @override
  State<AgentSelectGrid> createState() => _AgentSelectGridState();
}

class _AgentSelectGridState extends State<AgentSelectGrid> {
  String busy = '';

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    DiscoverData.instance.ensureAgents().then((_) {
      if (mounted) setState(() {});
    });
    final s = AppScope.of(context);
    if (s.riot.ownedExtras.isEmpty) s.riot.loadOwnedExtras(s.catalog);
  }

  Future<void> _go(String id, {required bool lock}) async {
    final s = AppScope.of(context);
    if (StorePrefs.instance.on('risky.off')) {
      toast(context, 'Picking agents is a risky feature. Turn off "Disable risky features" in Settings → Live to use it.');
      return;
    }
    setState(() => busy = id);
    try {
      final api = PartyApi(s.riot.client);
      await api.selectAgent(s.riot.active!, widget.matchId, id);
      if (lock) await api.lockAgent(s.riot.active!, widget.matchId, id);
    } catch (e) {
      if (mounted) toast(context, e is RiotException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    final own = ownedAgents(s);
    if (agents.isEmpty) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: Muted(widget.locked ? 'Your agent is locked in.' : 'Tap to hover an agent, hold to lock.', size: 13)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / 86).floor().clamp(4, 8);
        return GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.78,
          children: [
            for (final a in agents)
              Builder(builder: (context) {
                final id = a.id.toLowerCase();
                final has = own.contains(id);
                final cur = widget.current.toLowerCase() == id;
                return Opacity(
                  opacity: has ? 1 : 0.4,
                  child: Material(
                    color: cur ? VColors.amber.withValues(alpha: 0.16) : VColors.panel,
                    shape: cutShape(cut: 8, side: BorderSide(color: cur ? (widget.locked ? VColors.green : VColors.amber) : VColors.line, width: cur ? 2 : 1)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: !has || widget.locked || busy.isNotEmpty ? null : () => _go(a.id, lock: false),
                      onLongPress: !has || widget.locked || busy.isNotEmpty ? null : () => _go(a.id, lock: true),
                      onSecondaryTap: !has || widget.locked || busy.isNotEmpty ? null : () => _go(a.id, lock: true),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(children: [
                          Expanded(
                            child: Stack(children: [
                              Positioned.fill(child: webImage(a.icon)),
                              if (!has) const Positioned(right: 0, bottom: 0, child: Icon(Icons.lock, size: 14, color: VColors.red)),
                              if (busy == a.id) const Positioned.fill(child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
                            ]),
                          ),
                          const SizedBox(height: 4),
                          Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(11, weight: FontWeight.w700)),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
          ],
        );
      }),
    ]);
  }
}

/// Settings → Live → Instalocker: on/off, default agent, per-map agents, delay.
class InstalockerSettings extends StatefulWidget {
  const InstalockerSettings({super.key});
  @override
  State<InstalockerSettings> createState() => _InstalockerSettingsState();
}

class _InstalockerSettingsState extends State<InstalockerSettings> {
  @override
  void initState() {
    super.initState();
    DiscoverData.instance.ensureAgents().then((_) {
      if (mounted) setState(() {});
    });
    DiscoverData.instance.ensureMaps().then((_) {
      if (mounted) setState(() {});
    });
  }

  /// Edit an agent queue: tap agents to add them in order, drag to reorder.
  Future<List<String>?> _editQueue(BuildContext context, String title, List<String> start) {
    final s = AppScope.of(context);
    final own = ownedAgents(s);
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    AgentInfo? byId(String id) => agents.where((a) => a.id.toLowerCase() == id).firstOrNull;
    final q = [...start];
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.88),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: VText.d(22, weight: FontWeight.w900)),
                const Muted('Tap agents to add them in order. If the first is already locked by a teammate, the next one is used. Drag to reorder.', size: 11),
                const SizedBox(height: 10),
                if (q.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Muted('No agent: the Instalocker skips this.', size: 12))
                else
                  SizedBox(
                    height: 74,
                    child: ReorderableListView(
                      scrollDirection: Axis.horizontal,
                      buildDefaultDragHandles: true,
                      onReorder: (a, b) => set(() {
                        final x = q.removeAt(a);
                        q.insert(b > a ? b - 1 : b, x);
                      }),
                      children: [
                        for (var i = 0; i < q.length; i++)
                          Padding(
                            key: ValueKey(q[i]),
                            padding: const EdgeInsets.only(right: 6),
                            child: Container(
                              width: 64,
                              decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6, side: BorderSide(color: i == 0 ? VColors.red : VColors.line))),
                              padding: const EdgeInsets.all(4),
                              child: Stack(children: [
                                Column(children: [
                                  Expanded(child: webImage(byId(q[i])?.icon ?? '')),
                                  Text('${i + 1}. ${byId(q[i])?.name ?? 'Agent'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9, weight: FontWeight.w700)),
                                ]),
                                Positioned(
                                  right: -6,
                                  top: -6,
                                  child: IconButton(
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 14,
                                    onPressed: () => set(() => q.removeAt(i)),
                                    icon: const Icon(Icons.close, color: VColors.muted),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Flexible(
                  child: GridView.count(
                    crossAxisCount: 5,
                    shrinkWrap: true,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 0.8,
                    children: [
                      for (final a in agents)
                        Opacity(
                          opacity: own.contains(a.id.toLowerCase()) ? (q.contains(a.id.toLowerCase()) ? 0.35 : 1) : 0.3,
                          child: InkWell(
                            onTap: q.contains(a.id.toLowerCase()) ? null : () => set(() => q.add(a.id.toLowerCase())),
                            child: Container(
                              decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6)),
                              padding: const EdgeInsets.all(4),
                              child: Column(children: [
                                Expanded(child: webImage(a.icon)),
                                Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: VText.b(9)),
                              ]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  TextButton(onPressed: () => set(q.clear), child: const Text('CLEAR')),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(c, q), child: const Text('SAVE')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: StorePrefs.instance,
      builder: (context, _) {
        final p = StorePrefs.instance;
        final dd = DiscoverData.instance;
        String agentName(String id) => dd.agents.where((a) => a.id.toLowerCase() == id).firstOrNull?.name ?? (id.isEmpty ? 'None' : 'Agent');
        String agentIcon(String id) => dd.agents.where((a) => a.id.toLowerCase() == id).firstOrNull?.icon ?? '';
        final per = Instalocker.perMap();
        final maps = [...dd.maps]..sort((a, b) => a.name.compareTo(b.name));
        final def = Instalocker.defaults;
        // The queue as small agent icons, first one first.
        Widget agentChip(List<String> ids) => Row(mainAxisSize: MainAxisSize.min, children: [
              if (ids.isEmpty) Text('None', style: VText.b(13, color: VColors.muted)),
              for (final id in ids.take(4))
                Padding(padding: const EdgeInsets.only(left: 3), child: SizedBox(width: 24, height: 24, child: agentIcon(id).isEmpty ? const SizedBox() : webImage(agentIcon(id)))),
              if (ids.length > 4) Text(' +${ids.length - 4}', style: VText.b(11, color: VColors.muted)),
              if (ids.length == 1) Padding(padding: const EdgeInsets.only(left: 6), child: Text(agentName(ids.first), style: VText.b(13, weight: FontWeight.w700))),
              const Icon(Icons.unfold_more, size: 16, color: VColors.muted),
            ]);
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InfoSwitch(
              icon: Icons.bolt,
              title: 'Instalocker',
              info: 'When agent select starts, VALOWISH picks the first agent of your queue for that map (or your default queue) that no teammate has locked, and locks it. Works while VALOWISH is open, on any tab. Needs "Disable risky features" off.',
              value: p.on('insta.on'),
              onChanged: (v) => p.put('insta.on', v),
            ),
            if (p.on('insta.on') && p.on('risky.off'))
              const Padding(padding: EdgeInsets.only(bottom: 6), child: Muted('It won\'t run while "Disable risky features" is on.', size: 11)),
            InfoSwitch(
              icon: Icons.lock_outline,
              title: 'Lock the agent',
              info: 'On: pick and lock. Off: only hover the agent, so you can still change your mind.',
              value: p.on('insta.lock'),
              onChanged: (v) => p.put('insta.lock', v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_outlined, color: VColors.muted),
              title: Text('Delay: ${(p.get<int>('insta.delay') / 1000).toStringAsFixed(1)} s', style: VText.b(14, weight: FontWeight.w700)),
              subtitle: Slider(
                value: p.get<int>('insta.delay').toDouble().clamp(0, 5000),
                min: 0,
                max: 5000,
                divisions: 50,
                onChanged: (v) => p.put('insta.delay', v.round()),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline, color: VColors.muted),
              title: Text('Default agents', style: VText.b(14, weight: FontWeight.w700)),
              subtitle: const Text('In order, for every map without its own', style: TextStyle(fontSize: 11, color: VColors.muted)),
              trailing: agentChip(def),
              onTap: () async {
                final v = await _editQueue(context, 'DEFAULT AGENTS', def);
                if (v != null) await Instalocker.setDefaults(v);
              },
            ),
            const Divider(),
            Text('AGENTS PER MAP · IN ORDER', style: VText.m(10)),
            for (final m in maps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: SizedBox(width: 56, height: 32, child: CutClip(cut: 5, child: webImage(m.listImage.isNotEmpty ? m.listImage : m.splash, fit: BoxFit.cover))),
                title: Text(m.name, style: VText.b(13, weight: FontWeight.w700)),
                trailing: agentChip(per[m.url] ?? const []),
                onTap: () async {
                  final v = await _editQueue(context, m.name.toUpperCase(), per[m.url] ?? const []);
                  if (v != null) await Instalocker.setMap(m.url, v);
                },
              ),
          ]),
        );
      },
    );
  }
}
