// VALOWISH 33.0: My Gear, Tier lists, Bundles, Skin lines, Loadouts, My Lists
// and Rate everything, each as a tab of its own: inside Collection, in the dock
// or sidebar if you add it there, and on the website in its own browser tab.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bundle_page.dart' show OwnedBundlesPage;
import 'collection_tools.dart' show LoadoutsScreen, TierListsScreen;
import 'custom_lists.dart' show CustomListsScreen;
import 'my_gear_screen.dart' show MyGearScreen;
import 'rate_queue.dart' show RateEverythingScreen;
import 'skin_lines.dart' show SkinLinesPage;
import 'theme.dart';

const kToolPages = [
  ('mygear', 'My Gear', Icons.checkroom),
  ('tierlists', 'Tier lists', Icons.leaderboard_outlined),
  ('bundleprog', 'Bundles', Icons.inventory_2_outlined),
  ('skinlines', 'Skin lines', Icons.collections_bookmark_outlined),
  ('loadouts', 'Loadouts', Icons.view_quilt_outlined),
  ('lists', 'My Lists', Icons.playlist_add_check),
  ('rate', 'Rate everything', Icons.star_rate_outlined),
];

bool isToolPage(String id) => kToolPages.any((t) => t.$1 == id);

/// One of the pages, living inside the tabs instead of on top of them.
class ToolPage extends StatelessWidget {
  const ToolPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final page = switch (id) {
      'mygear' => const MyGearScreen(),
      'tierlists' => const TierListsScreen(),
      'bundleprog' => const OwnedBundlesPage(),
      'skinlines' => const SkinLinesPage(),
      'loadouts' => const LoadoutsScreen(),
      'lists' => const CustomListsScreen(),
      _ => const RateEverythingScreen(),
    };
    final t = Theme.of(context);
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      child: Theme(
        data: t.copyWith(scaffoldBackgroundColor: Colors.transparent, appBarTheme: t.appBarTheme.copyWith(toolbarHeight: 46, backgroundColor: Colors.transparent)),
        child: page,
      ),
    );
  }
}

/// The website: the page alone in a new browser tab.
class OpenAlone extends StatelessWidget {
  const OpenAlone(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => !kIsWeb
      ? const SizedBox.shrink()
      : IconButton(
          tooltip: 'Open in a new browser tab',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.open_in_new, size: 18),
          onPressed: () => launchUrl(Uri.base.replace(queryParameters: {'open': id}, fragment: ''), webOnlyWindowName: '_blank'),
        );
}
