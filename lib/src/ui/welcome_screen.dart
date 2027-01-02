// First launch: create a VALOWISH account, log in, or continue without one.
// Shown once to new players (not to anyone who already has data or an account).
import 'package:flutter/material.dart';

import '../data/store_prefs.dart';
import 'profile_screen.dart' show CloudCard;
import 'theme.dart';
import 'widgets.dart';

/// Should the welcome screen open? New players only, once.
bool shouldWelcome(AppScope s) {
  if (StorePrefs.instance.on('welcome.done')) return false;
  if (!s.cloudAvailable || s.cloud.user != null) return false;
  final d = s.data;
  final fresh = d.owned.isEmpty && d.wishlist.isEmpty && d.priority.isEmpty && d.favorites.isEmpty && d.purchases.isEmpty && s.riot.accounts.isEmpty;
  if (!fresh) StorePrefs.instance.put('welcome.done', true);
  return fresh;
}

Future<void> showWelcome(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const WelcomeScreen()));

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  /// '' = the three choices · 'signup' · 'login'
  String mode = '';

  void _done() {
    StorePrefs.instance.put('welcome.done', true);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    Widget choice(IconData icon, String title, String sub, Color c, VoidCallback onTap, {bool filled = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: filled ? c : VColors.panel,
            shape: cutShape(cut: 12, side: BorderSide(color: filled ? c : VColors.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Icon(icon, size: 28, color: filled ? VColors.white : c),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: VText.d(20, weight: FontWeight.w900, color: VColors.white)),
                      const SizedBox(height: 2),
                      Text(sub, style: VText.b(12, color: filled ? VColors.white.withValues(alpha: 0.85) : VColors.muted)),
                    ]),
                  ),
                  Icon(Icons.chevron_right, color: filled ? VColors.white : VColors.muted),
                ]),
              ),
            ),
          ),
        );
    return PopScope(
      canPop: mode.isNotEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mode.isEmpty) _done();
      },
      child: Scaffold(
        backgroundColor: VColors.bg,
        appBar: mode.isEmpty ? null : AppBar(leading: BackButton(onPressed: () => setState(() => mode = '')), title: Text(mode == 'signup' ? 'Create account' : 'Log in')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(padding: EdgeInsets.fromLTRB(20, wide ? 60 : 30, 20, 30), children: [
                if (mode.isEmpty) ...[
                  Center(child: Image.asset('assets/branding/valowish-mark-256.png', width: 84, height: 84, errorBuilder: (_, __, ___) => const Icon(Icons.auto_awesome, size: 64, color: VColors.red))),
                  const SizedBox(height: 14),
                  Text('Welcome to VALOWISH', textAlign: TextAlign.center, style: VText.d(32, weight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text('Your VALORANT wishlist, store, collection and stats in one place.', textAlign: TextAlign.center, style: VText.b(14, color: VColors.muted)),
                  const SizedBox(height: 26),
                  choice(Icons.person_add_alt_1, 'CREATE AN ACCOUNT', 'Free. Keeps your lists and plans on every device and on the website.', VColors.red, () => setState(() => mode = 'signup'), filled: true),
                  choice(Icons.login, 'LOG IN', 'Already have a VALOWISH account? Pick up where you left off.', VColors.gold, () => setState(() => mode = 'login')),
                  choice(Icons.phone_android, 'CONTINUE WITHOUT AN ACCOUNT', 'Everything stays on this device. You can create an account later in the VALOWISH tab.', VColors.muted, _done),
                  const SizedBox(height: 8),
                  const Muted('Your Riot account is separate: sign in with Riot later to load your store, Locker and matches.', size: 11),
                ] else ...[
                  Text(mode == 'signup' ? 'Create your account' : 'Welcome back', style: VText.d(26, weight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  CloudCard(key: ValueKey(mode), startSigningUp: mode == 'signup', onSignedIn: _done),
                  const SizedBox(height: 10),
                  TextButton(onPressed: _done, child: const Text('Continue without an account')),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
