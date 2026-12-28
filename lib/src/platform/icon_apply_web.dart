import 'dart:convert';

import 'package:web/web.dart' as web;

import '../ui/app_icon.dart';

const places = ['browser'];

final _own = <(web.HTMLLinkElement, String, String)>[];

Future<void> put(String place, String name, {required bool first}) async {
  if (name.isEmpty && first) return;
  if (_own.isEmpty) {
    final all = web.document.querySelectorAll('link[rel~="icon"]');
    for (var i = 0; i < all.length; i++) {
      final l = all.item(i) as web.HTMLLinkElement;
      _own.add((l, l.href, l.type));
    }
  }
  final url = name.isEmpty ? '' : 'data:image/png;base64,${base64Encode(await iconPixels(64))}';
  for (final (l, href, type) in _own) {
    l.type = name.isEmpty ? type : 'image/png';
    l.href = name.isEmpty ? href : url;
  }
}
