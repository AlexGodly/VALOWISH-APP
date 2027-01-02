// Riot Messages (4.0.1): your VALORANT mailbox with read more and delete.
import 'package:flutter/material.dart';

import '../riot/mailbox.dart';
import '../riot/riot_client.dart';
import 'theme.dart';
import 'widgets.dart';

class MailboxScreen extends StatelessWidget {
  const MailboxScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Riot messages')), body: const MailboxView());
}

/// The mailbox list on its own (Social → Mail, and the Riot Messages page).
class MailboxView extends StatefulWidget {
  const MailboxView({super.key, this.padding = const EdgeInsets.all(16), this.embedded = false});
  final EdgeInsets padding;
  /// Inside another scrolling page (Social): no scroll of its own.
  final bool embedded;
  @override
  State<MailboxView> createState() => _MailboxViewState();
}

class _MailboxViewState extends State<MailboxView> {
  List<RiotMail>? mails;
  String? error;
  final Set<String> open = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (mails == null && error == null) _load();
  }

  Future<void> _load() async {
    final s = AppScope.of(context);
    final a = s.riot.active;
    if (a == null) return;
    try {
      final l = await MailboxApi(s.riot.client).mails(a);
      if (mounted) setState(() => mails = l);
    } catch (e) {
      if (mounted) setState(() => error = e is RiotException ? e.message : '$e');
    }
  }

  String _date(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = mails;
    final list = ListView(
        padding: widget.padding,
        shrinkWrap: widget.embedded,
        physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
        children: [
          if (widget.embedded)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                  onPressed: () {
                    setState(() {
                      mails = null;
                      error = null;
                    });
                    _load();
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh')),
            ),
          if (error != null) Panel(accent: VColors.amber, child: Text(error!, style: VText.b(13))),
          if (l == null && error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (l != null && l.isEmpty)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: EmptyPlate('No messages. Riot sends report feedback and notices here.'))),
          if (l != null)
            for (final m in l)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: VColors.panel,
                  shape: cutShape(cut: 10, side: BorderSide(color: m.isNew ? VColors.red : VColors.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => open.contains(m.id) ? open.remove(m.id) : open.add(m.id)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(m.isNew ? Icons.mark_email_unread_outlined : Icons.mail_outline, color: m.isNew ? VColors.red : VColors.muted),
                          const SizedBox(width: 10),
                          Expanded(child: Text(m.title, style: VText.d(17, weight: FontWeight.w900))),
                          Text(_date(m.at), style: VText.m(10)),
                        ]),
                        const SizedBox(height: 6),
                        Text(m.body, maxLines: open.contains(m.id) ? null : 2, overflow: open.contains(m.id) ? null : TextOverflow.ellipsis, style: VText.b(13, color: VColors.muted)),
                        const SizedBox(height: 6),
                        Row(children: [
                          TextButton(onPressed: () => setState(() => open.contains(m.id) ? open.remove(m.id) : open.add(m.id)), child: Text(open.contains(m.id) ? 'Show less' : 'Read more')),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              final ok = await confirm(context, title: 'Delete this message?', ok: 'Delete', message: 'It is removed from your Riot mailbox in the game too.');
                              if (!ok || !context.mounted) return;
                              try {
                                await MailboxApi(s.riot.client).delete(s.riot.active!, m);
                                setState(() => mails = [for (final x in mails!) if (x.id != m.id) x]);
                              } catch (e) {
                                if (context.mounted) toast(context, '$e');
                              }
                            },
                            icon: const Icon(Icons.delete_outline, size: 18),
                            label: const Text('Delete'),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ),
              ),
        ]);
    return widget.embedded ? list : RefreshIndicator(onRefresh: _load, child: list);
  }
}
