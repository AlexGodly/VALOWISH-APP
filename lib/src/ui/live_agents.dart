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

  Future<String?> _pickAgent(BuildContext context, String current) {
    final s = AppScope.of(context);
    final own = ownedAgents(s);
    final agents = [...DiscoverData.instance.agents]..sort((a, b) => a.name.compareTo(b.name));
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('PICK AN AGENT', style: VText.d(22, weight: FontWeight.w900)),
            const SizedBox(height: 10),
            Flexible(
              child: GridView.count(
                crossAxisCount: 5,
                shrinkWrap: true,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 0.8,
                children: [
                  InkWell(
                    onTap: () => Navigator.pop(c, ''),
                    child: Container(
                      decoration: ShapeDecoration(color: VColors.panel2, shape: cutShape(cut: 6)),
                      alignment: Alignment.center,
                      child: Text('NONE', style: VText.b(11, weight: FontWeight.w800)),
                    ),
                  ),
                  for (final a in agents)
                    Opacity(
                      opacity: own.contains(a.id.toLowerCase()) ? 1 : 0.4,
                      child: InkWell(
                        onTap: () => Navigator.pop(c, a.id.toLowerCase()),
                        child: Container(
                          decoration: ShapeDecoration(
                            color: VColors.panel2,
                            shape: cutShape(cut: 6, side: BorderSide(color: a.id.toLowerCase() == current ? VColors.red : Colors.transparent)),
                          ),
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
          ]),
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
        final def = p.get<String>('insta.agent');
        Widget agentChip(String id) => Row(mainAxisSize: MainAxisSize.min, children: [
              if (agentIcon(id).isNotEmpty) SizedBox(width: 26, height: 26, child: webImage(agentIcon(id))),
              const SizedBox(width: 6),
              Text(agentName(id), style: VText.b(13, weight: FontWeight.w700)),
              const Icon(Icons.unfold_more, size: 16, color: VColors.muted),
            ]);
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InfoSwitch(
              icon: Icons.bolt,
              title: 'Instalocker',
              info: 'When agent select starts, VALOWISH picks your agent for that map (or your default agent) and locks it. Works while VALOWISH is open, on any tab. Needs "Disable risky features" off.',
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
              title: Text('Default agent', style: VText.b(14, weight: FontWeight.w700)),
              subtitle: const Text('For every map without its own agent', style: TextStyle(fontSize: 11, color: VColors.muted)),
              trailing: agentChip(def),
              onTap: () async {
                final v = await _pickAgent(context, def);
                if (v != null) p.put('insta.agent', v);
              },
            ),
            const Divider(),
            Text('AGENT PER MAP', style: VText.m(10)),
            for (final m in maps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: SizedBox(width: 56, height: 32, child: CutClip(cut: 5, child: webImage(m.listImage.isNotEmpty ? m.listImage : m.splash, fit: BoxFit.cover))),
                title: Text(m.name, style: VText.b(13, weight: FontWeight.w700)),
                trailing: agentChip(per[m.url] ?? ''),
                onTap: () async {
                  final v = await _pickAgent(context, per[m.url] ?? '');
                  if (v != null) await Instalocker.setMap(m.url, v);
                },
              ),
          ]),
        );
      },
    );
  }
}
