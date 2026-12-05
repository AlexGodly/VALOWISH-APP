import 'package:flutter/material.dart';

import '../data/bridge.dart';
import '../data/catalog.dart';
import 'skin_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Search the skin catalog and pick one (store offers, adding to lists).
Future<String?> pickSkin(BuildContext context, {String title = 'PICK A SKIN'}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VColors.bg,
    builder: (c) => FractionallySizedBox(heightFactor: 0.92, child: _SkinPicker(title: title)),
  );
}

class _SkinPicker extends StatefulWidget {
  const _SkinPicker({required this.title});
  final String title;
  @override
  State<_SkinPicker> createState() => _SkinPickerState();
}

class _SkinPickerState extends State<_SkinPicker> {
  String q = '';
  String weapon = '';

  @override
  Widget build(BuildContext context) {
    return Live(builder: (context, s) {
      s.catalog.ensure('skins');
      final query = q.trim().toLowerCase();
      final pool = s.catalog.kind('skins').where((x) => !x.isDefault && (weapon.isEmpty || x.weapon == weapon));
      final res = query.isEmpty && weapon.isEmpty ? <Item>[] : pool.where((x) => '${x.name} ${x.weapon}'.toLowerCase().contains(query)).take(80).toList();
      return Padding(
        padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Heading(widget.title, size: 18)), IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
          const SizedBox(height: 8),
          TextField(autofocus: true, decoration: const InputDecoration(hintText: 'Type the skin name, e.g. Mystbloom Operator', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => q = v)),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final w in ['', ...s.catalog.weapons])
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(w.isEmpty ? 'ALL' : w.toUpperCase()), selected: weapon == w,
                    onSelected: (_) => setState(() => weapon = w))),
            ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: !s.catalog.has('skins')
                ? Center(child: s.catalog.error != null ? Muted(s.catalog.error!) : const CircularProgressIndicator())
                : res.isEmpty
                    ? Center(child: Muted(query.isEmpty && weapon.isEmpty ? 'Start typing or pick a weapon.' : 'No skin matches that.'))
                    : ListView.separated(
                        itemCount: res.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (c, i) {
                          final x = res[i];
                          final wanted = s.data.wishlist.contains(x.id) || s.data.priority.contains(x.id);
                          return InkWell(
                            onTap: () => Navigator.pop(context, x.id),
                            child: Panel(padding: const EdgeInsets.all(8), child: Row(children: [
                              SizedBox(width: 96, child: Art(x, height: 40)),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(x.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Muted('${x.weapon} · ${x.edition.isEmpty ? '—' : x.edition} · ${priceLabel(s.data, x)}', size: 11),
                              ])),
                              if (wanted) const Icon(Icons.favorite, color: VColors.red, size: 18),
                              if (s.data.owned.contains(x.id)) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle, color: Color(0xFF508A87), size: 18)),
                            ])),
                          );
                        },
                      ),
          ),
        ]),
      );
    });
  }
}

/// Opens the skin page (kept for older call sites).
Future<void> showSkin(BuildContext context, String id) => openSkin(context, id);
