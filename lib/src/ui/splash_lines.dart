// VALOWISH 38.0: what the loading screen says: a few random lines from a match,
// different at every start.
import 'dart:math' as math;

const kSplashLines = [
  'Shooting bots in the Range',
  'Flanking A',
  'Rotating to B',
  'Planting the Spike',
  'Defusing the Spike, 0.1 s left',
  'Buying a Vandal',
  'Arguing Vandal or Phantom',
  'Asking for a drop',
  'Saving for the next round',
  'Holding an off angle',
  'Peeking mid',
  'Checking corners',
  'Clearing every cubby on Bind',
  'Waiting for the teleporter',
  'Riding the ropes on Icebox',
  'Opening the doors on Lotus',
  'Listening for footsteps',
  'Walking so nobody hears',
  'Jiggle peeking long',
  'Lining up a post-plant molly',
  'Throwing a flash at my own team',
  'Smoking the wrong choke',
  'Healing the Jett who dashed in',
  'Reviving someone in the open',
  'Setting up a Killjoy corner',
  'Recalling the turret',
  'Hiding a trapwire',
  'Sending the drone first',
  'Revealing three on A',
  'Walling off mid',
  'Updrafting for no reason',
  'Missing an Operator shot',
  'Hitting a one-tap through smoke',
  'Going for the knife kill',
  'Losing to a Classic right click',
  'Force buying Sheriffs',
  'Calling eco, watching everyone buy',
  'Inspecting the knife mid-fight',
  'Spraying the wall for luck',
  'Dancing on the Spike',
  'Typing "nt"',
  'Saying "last one is one-shot"',
  'Clutching a 1v3',
  'Getting the ace, minus one kill',
  'Taking the ult orb',
  'Waiting for one more ult point',
  'Calling a timeout',
  'Switching sides',
  'Going to overtime',
  'Warming up in Deathmatch',
  'Changing crosshair again',
  'Lowering sensitivity by 0.01',
  'Blaming the ping',
  'Refreshing the daily store',
  'Hoping for a knife in the store',
  'Peeking at the Night Market',
  'Counting VP one more time',
  'Finishing weekly missions',
  'Grinding the Battle Pass',
  'Queueing one last game',
  'Instalocking a duelist',
  'Filling as controller',
  'Picking up the enemy\'s Operator',
  'Lurking alone on C',
];

/// The last line, once everything is ready.
const kSplashDone = ['Round start', 'Good luck, have fun', 'Match found', 'Let\'s go', 'Buy phase is over', 'Gates are down'];

/// This start's lines, and when each one shows (milliseconds).
class SplashFeed {
  SplashFeed(int bootMs, [math.Random? random]) {
    final r = random ?? math.Random();
    lines = [...kSplashLines]..shuffle(r);
    done = kSplashDone[r.nextInt(kSplashDone.length)];
    // At least four lines however fast it loads, each long enough to read.
    final pace = (bootMs / 5).clamp(380, 1500).toInt();
    var t = 0;
    for (var i = 0; i < lines.length; i++) {
      at.add(t);
      t += pace + r.nextInt(pace ~/ 2 + 1);
    }
  }
  late final List<String> lines;
  late final String done;
  final List<int> at = [];

  /// The line that shows after [ms].
  int index(int ms) {
    var i = 0;
    while (i + 1 < at.length && at[i + 1] <= ms) {
      i++;
    }
    return i;
  }
}
