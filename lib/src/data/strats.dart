// Strat Roulette: strategies and modifiers written for VALOWISH.
// Round types: pistol, eco, half, full, any. Difficulty 1 (easy) to 5 (chaos).

class Strat {
  const Strat(this.title, this.description, this.difficulty, this.round, this.tags, {this.weapon, this.custom = false});
  final String title, description;
  final int difficulty;
  final String round;
  final List<String> tags;
  /// The weapon everyone uses, when the strat decides it (a weapon name, or a
  /// category: sidearms, smgs, shotguns, rifles, snipers, heavy, melee).
  final String? weapon;
  final bool custom;

  Map<String, dynamic> toJson() => {'title': title, 'description': description, 'difficulty': difficulty, 'round': round, 'tags': tags, 'weapon': weapon};
  factory Strat.fromJson(Map j) => Strat('${j['title'] ?? ''}', '${j['description'] ?? ''}', (j['difficulty'] as num?)?.toInt() ?? 2,
      '${j['round'] ?? 'any'}', [for (final t in (j['tags'] as List? ?? const [])) '$t'], weapon: j['weapon'] == null ? null : '${j['weapon']}', custom: true);
}

class Modifier {
  const Modifier(this.title, this.description);
  final String title, description;
}

const kRoundTypes = {'any': 'Any round', 'pistol': 'Pistol', 'eco': 'Eco', 'half': 'Half buy', 'full': 'Full buy'};

const kStrats = <Strat>[
  // Pistol rounds
  Strat('Sheriff Only', 'Everyone buys a Sheriff and nothing else. One tap or go home.', 3, 'pistol', ['Aim', 'Economy'], weapon: 'Sheriff'),
  Strat('Ghost Squad', 'Silenced Ghosts only, walk everywhere and take the site without making a sound.', 2, 'pistol', ['Stealth'], weapon: 'Ghost'),
  Strat('Shorty Ambush', 'Shorties and full shields. Hold the tightest corners you can find and wait.', 2, 'pistol', ['Close range'], weapon: 'Shorty'),
  Strat('Frenzy Rush', 'Frenzies, light shields, and a five-man run at the same site. Spray and pray.', 2, 'pistol', ['Rush', 'Fun'], weapon: 'Frenzy'),
  Strat('Classic Enjoyers', 'Keep the Classic, buy all your abilities and win the round with utility.', 2, 'pistol', ['Utility', 'Economy'], weapon: 'Classic'),
  Strat('Bandit Gang', 'Bandits only. Hit heads and talk like you\'re robbing a train.', 3, 'pistol', ['Aim'], weapon: 'Bandit'),
  Strat('Right Click Only', 'Classic right click only. You may not left click this round.', 3, 'pistol', ['Close range', 'Fun'], weapon: 'Classic'),
  Strat('Save Every Credit', 'Buy nothing. Win with the Classic and your free ability.', 4, 'pistol', ['Economy', 'Aim'], weapon: 'Classic'),
  // Eco rounds
  Strat('Knife Rush', 'Everyone runs the same site with knives out. No guns, no regrets.', 4, 'eco', ['Melee', 'Fun'], weapon: 'Melee'),
  Strat('Marshal Snipers', 'Marshals for everyone. Hold long angles and never peek twice.', 3, 'eco', ['Aim', 'Long range'], weapon: 'Marshal'),
  Strat('Stinger Swarm', 'Stingers and no shields. Rush through the closest choke together.', 2, 'eco', ['Rush'], weapon: 'Stinger'),
  Strat('Bucky Corner Club', 'Buckies only. Every player holds a corner, nobody peeks.', 2, 'eco', ['Close range', 'Patience'], weapon: 'Bucky'),
  Strat('Steal Their Guns', 'Buy nothing. Get a pick, take the gun and pass it to a teammate.', 4, 'eco', ['Teamwork', 'Economy'], weapon: 'Classic'),
  Strat('Anti-Eco Bait', 'Show yourselves on one site with noise, then rotate all five to the other.', 3, 'eco', ['Teamwork', 'Mind games']),
  Strat('Judge Jury', 'Judges for whoever can afford one, Shorties for the rest. Close range only.', 2, 'eco', ['Close range'], weapon: 'shotguns'),
  Strat('Spectre Stack', 'Everyone on one site with Spectres. Defend it like your rank depends on it.', 2, 'eco', ['Defense'], weapon: 'Spectre'),
  // Half buys
  Strat('Outlaw Duo', 'Two Outlaws hold the main angles, the rest play support with Spectres.', 3, 'half', ['Long range', 'Teamwork']),
  Strat('Ares Wall', 'Ares for everyone. Spray through every smoke and wall you see.', 2, 'half', ['Wallbang', 'Fun'], weapon: 'Ares'),
  Strat('Guardian Range', 'Guardians only. Play the longest angles on the map.', 3, 'half', ['Aim', 'Long range'], weapon: 'Guardian'),
  Strat('Bulldog Burst', 'Bulldogs, ADS only, burst fire only. Old school tactical shooter.', 3, 'half', ['Aim'], weapon: 'Bulldog'),
  Strat('Shotgun Retake', 'Give up the site on purpose, then retake it together with shotguns.', 3, 'half', ['Teamwork', 'Close range'], weapon: 'shotguns'),
  // Full buys
  Strat('Operator Party', 'Everyone buys an Operator. Five snipers, one site, zero spray.', 4, 'full', ['Aim', 'Long range'], weapon: 'Operator'),
  Strat('Odin Siege', 'Odins for all. Hold one angle each and spray the second you hear anything.', 2, 'full', ['Wallbang', 'Fun'], weapon: 'Odin'),
  Strat('Vandal Discipline', 'Vandals, crouch-tap only, no spraying past five bullets.', 3, 'full', ['Aim'], weapon: 'Vandal'),
  Strat('Phantom Smoke Party', 'Phantoms and every smoke you have, all used at once on the entry.', 2, 'full', ['Utility'], weapon: 'Phantom'),
  Strat('One Of Each', 'Every player buys a different weapon class. No two the same.', 2, 'full', ['Fun']),
  Strat('Fake Execute', 'Use all utility on one site, then everyone walks to the other site.', 3, 'full', ['Mind games', 'Utility']),
  Strat('Default Then Go', 'Spread out, take map control, then everyone hits the same site at 0:40.', 2, 'full', ['Teamwork']),
  Strat('Lurker Party', 'Everyone lurks alone. No two players on the same part of the map.', 3, 'full', ['Stealth', 'Fun']),
  Strat('The Slow Push', 'Walk only. Nobody runs until the spike is planted.', 3, 'full', ['Stealth', 'Patience']),
  Strat('Plant Then Hide', 'Plant as fast as you can and everyone hides somewhere strange on site.', 2, 'full', ['Fun', 'Post-plant']),
  // Any round
  Strat('Mid Control', 'Win mid first. Nobody touches a site until your team owns mid.', 2, 'any', ['Teamwork']),
  Strat('Ninja Defuse', 'Defense: let them plant, stay hidden, and defuse while they look elsewhere.', 4, 'any', ['Stealth', 'Mind games']),
  Strat('Spawn Peek', 'Peek their spawn at the start of the round. Bold, loud, probably dumb.', 3, 'any', ['Aim', 'Fun']),
  Strat('Rotate Every 20', 'Every 20 seconds the whole team swaps to another site or lane.', 4, 'any', ['Teamwork', 'Fun']),
  Strat('Callout Captain', 'One player is captain. Nobody moves until the captain says so.', 2, 'any', ['Teamwork']),
  Strat('Ability Only Kills', 'You can only score kills with abilities. Guns are for cover fire.', 5, 'any', ['Utility', 'Fun']),
  Strat('Last Alive Clutch', 'Four players hold one angle together; the fifth plays the round alone.', 3, 'any', ['Teamwork', 'Clutch']),
  Strat('No Comms', 'Nobody talks this round. Pings only.', 3, 'any', ['Teamwork', 'Fun']),
  Strat('Bait And Switch', 'Two players make noise on one site, three take the other in silence.', 2, 'any', ['Mind games']),
  Strat('Stack A', 'All five defend or attack A. B does not exist.', 2, 'any', ['Teamwork']),
  Strat('Stack B', 'All five defend or attack B. A does not exist.', 2, 'any', ['Teamwork']),
  Strat('Train Formation', 'Move as one line, single file, holding the back of the player in front.', 3, 'any', ['Teamwork', 'Fun']),
  Strat('Retake Only', 'Defense: nobody holds a site. Wait together and retake after the plant.', 3, 'any', ['Teamwork', 'Post-plant']),
  Strat('Hold Hands', 'Pair up. Partners stay within touching distance the whole round.', 2, 'any', ['Teamwork', 'Fun']),
  Strat('Crouch Walk', 'Everyone crouch walks the entire round. Silent but painfully slow.', 4, 'any', ['Stealth', 'Fun']),
  Strat('Jump Spot Party', 'Each player finds a boost or jump spot and plays from up there.', 3, 'any', ['Fun']),
  Strat('Ult Round', 'Save ultimates until everyone has one, then use them all in the same 10 seconds.', 3, 'any', ['Utility']),
  Strat('Flashes First', 'Nobody peeks without a flash or a teammate\'s flash first.', 2, 'any', ['Utility', 'Teamwork']),
  Strat('Sound Only', 'No info calls by sight. Call only what you hear.', 3, 'any', ['Fun']),
  Strat('Late Execute', 'Do nothing until 0:25. Then hit a site with everything you have.', 3, 'any', ['Patience']),
  Strat('Fastest Plant', 'Run straight to the closest site. Spike down before 1:30 on the clock.', 2, 'any', ['Rush']),
  Strat('Swap Guns', 'Buy, then drop your gun for the player on your right and use theirs.', 2, 'any', ['Fun', 'Teamwork']),
  Strat('The Wall', 'Defense: everyone holds the same choke shoulder to shoulder.', 2, 'any', ['Defense', 'Teamwork']),
  Strat('Spike Escort', 'The spike carrier is a VIP. Everyone else stays in front of them.', 2, 'any', ['Teamwork']),
  Strat('Long Range Only', 'Only take fights at long range. Back off from anything close.', 3, 'any', ['Long range', 'Patience']),
  Strat('Close Range Only', 'Only take fights up close. Never peek a long angle.', 3, 'any', ['Close range']),
  Strat('Info Before Bullets', 'Every fight must start with info: a drone, a dart, a recon, or a sound.', 3, 'any', ['Utility', 'Teamwork']),
  Strat('Copycat', 'Everyone copies the movement of the player in front, jump for jump.', 4, 'any', ['Fun']),
  Strat('Hide And Seek', 'Defense: hide around the site and stay silent until they\'re on top of you.', 3, 'any', ['Stealth', 'Mind games']),
];

const kModifiers = <Modifier>[
  Modifier('Knife Last Kill', 'The last kill of the round has to be with a knife.'),
  Modifier('No Ultimate', 'Ultimates are off this round, even if you have one.'),
  Modifier('No Abilities', 'Guns only. Keep your utility in your pocket.'),
  Modifier('Walk Only', 'No running at all this round.'),
  Modifier('No Reloading', 'One magazine. When it\'s empty, switch weapons.'),
  Modifier('Jump Before Shooting', 'Jump once before every fight.'),
  Modifier('Crouch Spray Only', 'You can only shoot while crouching.'),
  Modifier('No Minimap', 'Pretend the minimap is broken. No looking.'),
  Modifier('Callouts In Rhymes', 'Every callout has to rhyme.'),
  Modifier('Heads Only Hype', 'Only headshot kills count; body kills buy everyone a sorry.'),
  Modifier('Silent Plant', 'Whoever plants can\'t say anything until the round ends.'),
  Modifier('Pistol Finish', 'Switch to your pistol after your first kill.'),
  Modifier('One Utility Each', 'Each player can use one ability this round. Choose wisely.'),
  Modifier('Spin Before Peek', 'Do a full 360 before every peek.'),
  Modifier('Team Captain Picks Guns', 'One player buys for the whole team.'),
  Modifier('Stay Together', 'Nobody can be more than a few meters from a teammate.'),
  Modifier('Spray Only', 'No tapping. Full spray every time you shoot.'),
  Modifier('Backwards Walk', 'Walk backwards whenever you move between areas.'),
  Modifier('Two Lives', 'The first player to die calls for everyone else.'),
  Modifier('No Peeking Twice', 'Peek an angle once. Never repeek it.'),
  Modifier('Utility First', 'Use one ability before your first shot.'),
  Modifier('Hold W', 'Once you leave spawn, you can only move forward.'),
  Modifier('Echo Callouts', 'Repeat every callout a teammate gives.'),
  Modifier('Drop For A Friend', 'Whoever has the most credits drops a gun for someone.'),
  Modifier('Night Mode', 'Turn your brightness all the way down.'),
];
