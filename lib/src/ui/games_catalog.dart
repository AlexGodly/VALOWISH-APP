// VALOWISH 46.0: the word games, puzzles and VALORANT puzzles of the day.
import 'package:flutter/material.dart';

import '../data/discover_data.dart';
import '../games/game_files.dart';
import 'games_lore.dart';
import 'games_puzzles.dart';
import 'games_valorant.dart';
import 'games_words.dart';
import 'minigames_guess.dart' show AgentWordle;
import 'minigames_screen.dart' show MiniGameDef, ensureMiniData;
import 'puzzle_page.dart';
import 'theme.dart';
import 'widgets.dart';

final _f = GameFiles.instance;

/// Waits for the agents, maps or skins a game is made from.
Widget _ready<T>(List<T> Function(AppScope s) get, Widget Function(List<T> l) build) => Live(builder: (context, s) {
      ensureMiniData(s);
      final l = get(s);
      return l.length < 4 ? const Center(child: CircularProgressIndicator(strokeWidth: 3)) : build(l);
    });

final kPuzzles = <String, PuzzleDef>{
  for (final p in [
    PuzzleDef('five', const ['Find the five-letter word in six tries.', 'Green: the letter is in the right place. Amber: it is in the word, somewhere else. Grey: it isn\'t in the word.', 'Every guess has to be a real word.'], (r) => PuzzleLoad(load: _f.five, builder: (x) => FiveLetters(r, x))),
    PuzzleDef('meaning', const ['Find the secret word by its meaning.', 'Every guess gets a number: 1 is the word itself, 2 the closest word to it, and so on.', 'Words are close when they are used in the same places: "bread" is near "butter".', 'A hint gives you a word twice as close as your best one.'], (r) => PuzzleLoad(load: _f.meanings, builder: (x) => WarmerWords(r, x))),
    PuzzleDef('groups', const ['Sort 16 words into four groups of four that share something.', 'Pick four words and submit. Four mistakes end it.', 'Some words look like they belong in two groups. Each has one place only.'], (r) => PuzzleLoad(load: () => _f.json('groups.json'), builder: (Map x) => FourGroups(r, x)), levels: const [('mixed', 'Everything'), ('sports', 'Sports')]),
    PuzzleDef('theme', const ['Find the words of the theme. Together they fill the whole board.', 'Drag from letter to letter in any direction, or tap them one by one.', 'One word names the theme and goes from one side of the board to the other. It turns gold.', 'Every three other words you find earn a hint.'], (r) => PuzzleLoad(load: () async {
      final j = await _f.json('strands.json'), w = await _f.words();
      return j == null || w == null ? null : (j, w);
    }, builder: ((Map, WordBook) x) => HiddenTheme(r, x.$1, x.$2))),
    PuzzleDef('bee', const ['Make words from the seven letters, as often as you like.', 'Every word has the middle letter and four letters or more.', 'Longer words are worth more, and a word with all seven letters 7 extra.', 'Reach Genius to solve it.'], (r) => PuzzleLoad(load: () => _f.json('bee.json'), builder: (Map x) => Honeycomb(r, x))),
    PuzzleDef('square', const ['Use every letter around the square in as few words as you can.', 'Two letters next to each other in a word can\'t be on the same side.', 'Each word starts with the last letter of the one before.'], (r) => PuzzleLoad(load: () async {
      final j = await _f.json('box.json'), w = await _f.words();
      return j == null || w == null ? null : (j, w);
    }, builder: ((Map, WordBook) x) => LetterSquare(r, x.$1, x.$2))),
    PuzzleDef('cross', const ['Fill the grid from the clues.', 'Tap a square twice to go across or down.', 'Help can mark wrong letters, or show a letter or a word.'], (r) => PuzzleLoad(load: () => _f.json('cross.json'), builder: (Map x) => Crossword(r, x)), levels: const [('mini', 'Mini'), ('midi', 'Midi'), ('full', 'Full')]),
    PuzzleDef('sudoku', const ['Every row, column and box of nine has the numbers 1 to 9 once.', 'Notes remember what could go in a square.', 'Every sudoku has one solution.'], SudokuGame.new, levels: const [('easy', 'Easy'), ('medium', 'Medium'), ('hard', 'Hard')]),
    PuzzleDef('domino', const ['Lay every domino on the board so each coloured area is right.', 'A number: the dots in the area add up to it. = all the same, ≠ all different, < less than, > more than.', 'Tap a domino to turn it, drag it or tap the board to lay it down.'], DominoLogic.new, levels: const [('easy', 'Easy'), ('medium', 'Medium'), ('hard', 'Hard')]),
    PuzzleDef('tiles', const ['Every tile has a frame, a shape and a middle.', 'Go from tile to tile: each has to share something with the one you are on. What they share is lifted away.', 'Clear the board without breaking the run.'], TileMatch.new),
    PuzzleDef('wordle', const ['Guess the agent in six tries.', 'Every guess shows whether the role, gender, origin and year are right.', 'Amber: the origin is on the same continent, or the year is one off.'], (r) => AgentWordle(run: r)),
    PuzzleDef('decode', const ['An agent\'s picture, cut up and mixed.', 'You have four tries. After each miss more pieces go home.'], (r) => _ready((_) => playableAgents(), (List<AgentInfo> l) => ScrambledAgent(r, l))),
    PuzzleDef('mapslice', const ['A small piece of a map. Which one is it?', 'You have three tries, and see more after each miss.'], (r) => _ready((_) => DiscoverData.instance.maps.where((m) => m.splash.isNotEmpty && m.sites.isNotEmpty).toList()..sort((a, b) => a.id.compareTo(b.id)), (List<MapInfo> l) => MapSlice(r, l))),
    PuzzleDef('closeup', const ['A close-up of a weapon skin. Which one is it?', 'You have four tries. A miss shows more of it, then its weapon, edition and the start of its name.'], (r) => _ready((s) => s.catalog.kind('skins').where((x) => !x.isDefault && x.known && x.weapon.isNotEmpty && x.icon.isNotEmpty && x.weapon != 'Melee').toList()..sort((a, b) => a.id.compareTo(b.id)), (l) => SkinCloseUp(r, l))),
    PuzzleDef('dots', const ['An agent made of turning dots. Who is it?', 'You have five tries, and more dots after each miss. Drag to turn it yourself.'], (r) => _ready((_) => playableAgents(), (List<AgentInfo> l) => DotAgent(r, l))),
  ])
    p.id: p,
};

void openPuzzle(BuildContext c, String id) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => PuzzlePage(kPuzzles[id]!)));

MiniGameDef _p(String id, String title, String sub, IconData icon, String section) => MiniGameDef(id, title, sub, icon, VColors.red, section, mode: 'daily', open: (c) => openPuzzle(c, id));

final kPuzzleGames = <MiniGameDef>[
  _p('five', 'Five Letters', 'Find the word in six tries', Icons.grid_on, 'Words'),
  _p('meaning', 'Warmer Words', 'Find the secret word by its meaning', Icons.local_fire_department, 'Words'),
  _p('groups', 'Four Groups', 'Sort 16 words into four groups', Icons.dashboard_outlined, 'Words'),
  _p('theme', 'Hidden Theme', 'Fill the board with the words of a theme', Icons.gesture, 'Words'),
  _p('bee', 'Honeycomb', 'Seven letters, as many words as you can', Icons.hive_outlined, 'Words'),
  _p('square', 'Letter Square', 'Use every letter in as few words as you can', Icons.crop_square, 'Words'),
  _p('cross', 'Crossword', 'Mini, midi and full size', Icons.table_chart_outlined, 'Words'),
  _p('sudoku', 'Sudoku', 'Easy, medium and hard', Icons.grid_3x3, 'Puzzles'),
  _p('domino', 'Domino Logic', 'Lay the dominoes so every area is right', Icons.view_agenda_outlined, 'Puzzles'),
  _p('tiles', 'Tile Match', 'Keep matching without breaking the run', Icons.extension_outlined, 'Puzzles'),
  _p('wordle', 'Agent of the Day', 'Role, gender, origin and year: who is it?', Icons.person_search, 'VALORANT dailies'),
  _p('decode', 'Scrambled Agent', 'Who is in the mixed up picture?', Icons.broken_image_outlined, 'VALORANT dailies'),
  _p('mapslice', 'Map of the Day', 'Which map is this small piece from?', Icons.map_outlined, 'VALORANT dailies'),
  _p('closeup', 'Weapon of the Day', 'Name the skin from a close-up', Icons.center_focus_strong, 'VALORANT dailies'),
  _p('dots', 'Dot Agent', 'An agent made of turning dots', Icons.blur_on, 'VALORANT dailies'),
  MiniGameDef('ranking', 'Agent Ranking', 'Rank every agent, and see what everyone thinks', Icons.leaderboard_outlined, VColors.gold, 'VALORANT dailies', mode: 'ranking', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AgentRanking()))),
  MiniGameDef('lore', 'Agent Relations', 'Who knows whom, and the story so far', Icons.hub_outlined, VColors.gold, 'VALORANT dailies', mode: 'explore', open: (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AgentLore()))),
];
