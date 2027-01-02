// VALOWISH 46.0: every table game: who can play, how it goes, and how to set it up.
import 'boards.dart';
import 'cards.dart';
import 'discs.dart';
import 'game_files.dart';
import 'party.dart';
import 'races.dart';
import 'table_game.dart';

/// What some games need before they can start.
class BoardStuff {
  const BoardStuff({this.words, this.agents = const {}});
  final WordBook? words;
  final Map<String, Map<String, String>> agents;
}

class BoardInfo {
  const BoardInfo(this.id, this.title, this.sub, this.section, this.seats, this.make, this.how, {this.worth = 2, this.words = false, this.agents = false, this.talk = false, this.goal = 'points', this.coop = false, this.local = true});
  final String id, title, sub, section;

  /// How many can sit down.
  final List<int> seats;
  final TableGame Function(int seats, int seed, BoardStuff stuff) make;
  final List<String> how;

  /// How long it takes, 1 to 4: longer games pay more.
  final int worth;
  final bool words, agents, talk, coop, local;

  /// What the score counts.
  final String goal;

  /// The fewest seats that fit [n] people.
  int fit(int n) => seats.firstWhere((s) => s >= n, orElse: () => seats.last);
}

const _b = 'Board games', _c = 'Card games', _p = 'Party games', _d = 'Duels and arcade';

final kBoards = <String, BoardInfo>{
  for (final i in [
    BoardInfo('chess', 'Chess', 'The classic, with every rule', _b, const [2], (n, s, x) => Chess(s), const ['Take turns moving a piece. Trap the other king to win.', 'Tap a piece to see where it can go.', 'A pawn that reaches the other side becomes the piece you pick.'], worth: 4, goal: ''),
    BoardInfo('checkers', 'Checkers', 'Jump over every piece of the other side', _b, const [2], (n, s, x) => Checkers(s), const ['Move one square diagonally forward. Jump over a piece to take it.', 'You have to take when you can, and keep jumping.', 'A piece that reaches the other side moves both ways.'], worth: 3, goal: 'pieces'),
    BoardInfo('reversi', 'Reversi', 'Turn the board your colour', _b, const [2], (n, s, x) => Reversi(s), const ['Put a disc so that the other colour is caught between two of yours: those turn over.', 'No such place? The other side goes again.', 'The most discs at the end win.'], goal: 'discs'),
    BoardInfo('four', 'Four in a Row', 'Drop discs, connect four', _b, const [2], (n, s, x) => FourInARow(s), const ['Drop a disc in a column.', 'Four in a row wins: across, down or diagonally.'], worth: 1, goal: ''),
    BoardInfo('boxes', 'Dots and Boxes', 'Draw the last line of a box', _b, const [2, 3, 4], (n, s, x) => DotsBoxes(n, s), const ['Draw a line between two dots.', 'Close a box and it is yours, and you go again.', 'The most boxes win.'], goal: 'boxes'),
    BoardInfo('mancala', 'Mancala', 'Sow your stones around the board', _b, const [2], (n, s, x) => Mancala(s), const ['Pick one of your pits: its stones go one by one around the board.', 'End in your store to go again.', 'End in an empty pit of yours to take the stones across from it.'], goal: 'stones'),
    BoardInfo('go', 'Go', 'Surround more of the board', _b, const [2], (n, s, x) => GoGame(s), const ['Place stones on the crossings. Stones with no free point next to them are taken.', 'Stones and the land they surround count. White gets 6 and a half extra for going second.', 'When nothing is left to win, pass. Two passes end the game.'], worth: 3, goal: 'half points'),
    BoardInfo('sea', 'Sea Battle', 'Find and sink the other fleet', _b, const [2], (n, s, x) => SeaBattle(s), const ['Shuffle your fleet until you like it, then say you\'re ready.', 'Shoot at a square. A hit lets you shoot again.', 'Sink all five ships to win.'], goal: 'sunk'),
    BoardInfo('backgammon', 'Backgammon', 'Race your checkers home', _b, const [2], (n, s, x) => Backgammon(s), const ['Move your checkers by what the dice show. Doubles count twice.', 'A point with two or more checkers is safe. A single one can be hit and starts over.', 'With all of yours in your home, take them off. The first with none left wins.'], worth: 3, goal: 'off'),
    BoardInfo('ludo', 'Ludo', 'Get all four home first', _b, const [2, 3, 4], (n, s, x) => Ludo(n, s), const ['A six brings a piece out and lets you roll again.', 'Land on someone to send them back. Stars are safe.', 'The first with all four pieces home wins.'], worth: 3, goal: ''),
    BoardInfo('dominoes', 'Dominoes', 'Match the ends, to 100 points', _b, const [2, 3, 4], (n, s, x) => Dominoes(n, s), const ['Lay a tile that matches one end of the line. Draw when you can\'t.', 'Out of tiles first? You get the dots everyone else still holds.', 'The first to 100 wins.'], worth: 3, goal: 'points'),
    BoardInfo('conquest', 'Hex Conquest', 'Take the map with your dice', _b, const [2, 3, 4, 5], (n, s, x) => Conquest(n, s), const ['Attack a neighbour with a land that has two dice or more. The higher roll wins.', 'End your turn to get new dice: one for every land in your biggest group.', 'Own the map, or the most of it after 25 rounds.'], worth: 3, goal: 'lands'),
    BoardInfo('corner', 'Corner Blocks', 'Your pieces only touch at the corners', _b, const [2, 3, 4], (n, s, x) => CornerBlocks(n, s), const ['Every new piece touches one of yours at a corner, and never along a side.', 'Pick a piece, turn or flip it, and put it on the board.', 'The most squares covered win.'], worth: 3, goal: 'squares'),
    BoardInfo('mines', 'Minesweepers', 'One minefield, everyone looks for mines', _b, const [2, 3, 4], (n, s, x) => Minefield(n, s), const ['Here you want the mines. Each one you find is a point and another turn.', 'A number tells how many mines are around it.', 'The most mines win.'], goal: 'mines'),
    BoardInfo('dice', 'Dice Party', 'Three rolls for the best line', _b, const [2, 3, 4, 5, 6], (n, s, x) => DiceParty(n, s), const ['Roll up to three times. Tap the dice you want to keep.', 'Then write it in one line of your card. Each line counts once.', '63 or more in the top six lines gives 35 extra.'], goal: 'points'),
    BoardInfo('bingo', 'Bingo', 'Shout first when your line is full', _b, const [2, 3, 4, 5, 6, 7, 8], (n, s, x) => Bingo(n, s), const ['A ball comes every few seconds and is marked on your card.', 'Press Bingo the moment you have it: one line, then two lines, then the whole card.', 'Only the first to press gets the points.'], worth: 1, goal: 'points'),
    BoardInfo('tycoon', 'Tycoon', 'Buy, build and collect rent', _b, const [2, 3, 4], (n, s, x) => Tycoon(n, s), const ['Roll, and buy the places you land on. Others pay you rent there.', 'Own a whole colour to build houses: the rent goes up fast.', 'Be worth 4,000 first, or be the last one with money.'], worth: 4, goal: 'worth'),
    //
    BoardInfo('ocho', 'Ocho', 'Match the colour or the number', _c, const [2, 3, 4, 5, 6], (n, s, x) => Ocho(n, s), const ['Play a card of the same colour or number. Draw one when you can\'t.', 'Skip, turn around, +2 and wild cards change everything.', 'Out of cards? You get the points everyone holds. First to 200.'], worth: 3, goal: 'points'),
    BoardInfo('holdem', 'Hold\'em', 'Poker with play chips', _c, const [2, 3, 4, 5, 6, 7, 8], (n, s, x) => Holdem(n, s), const ['Two cards each, five on the table: the best five win the pot.', 'Call, raise or fold. The blinds go up as you play.', 'The chips are only for this game. The last one with chips wins.'], worth: 4, goal: 'chips'),
    BoardInfo('gin', 'Gin Rummy', 'Sets, runs and a well-timed knock', _c, const [2], (n, s, x) => GinRummy(s), const ['Take a card from the deck or the pile, then put one down.', 'Group your hand in sets of three or four, or runs of one suit.', 'Knock with 10 points or less outside your groups. None at all is gin: 25 extra.'], worth: 3, goal: 'points'),
    BoardInfo('gofish', 'Go Fish', 'Ask for the cards you need', _c, const [2, 3, 4, 5], (n, s, x) => GoFish(n, s), const ['Ask someone for a rank you have. They give you all of theirs, and you ask again.', 'Nothing there? Go fish: draw a card.', 'Four of a kind is a book. The most books win.'], goal: 'books'),
    BoardInfo('hearts', 'Hearts', 'Take no hearts, and not the queen', _c, const [4], (n, s, x) => Hearts(s), const ['Play a card of the suit that was led. The highest takes the trick.', 'Every heart is a point and the queen of spades 13, and you don\'t want them.', 'All of them in one round gives everyone else 26 instead. The fewest points win.'], worth: 3, goal: ''),
    BoardInfo('spades', 'Spades', 'Bid your tricks with a partner', _c, const [4], (n, s, x) => Spades(s), const ['You play with the one across from you. Say how many tricks you will take.', 'Follow the suit that was led. Spades beat everything.', 'Make your bid together for 10 points a trick. First team to 250.'], worth: 3, goal: ''),
    BoardInfo('cribbage', 'Cribbage', 'Fifteens, pairs and runs to 61', _c, const [2], (n, s, x) => Cribbage(s), const ['Put two cards in the crib, which is the dealer\'s.', 'Lay cards up to 31: 15, 31, pairs and runs give points.', 'Then the hands are counted. First to 61.'], worth: 3, goal: 'points'),
    BoardInfo('truco', 'Truco', 'Three cards and a lot of bluffing', _c, const [2, 4], (n, s, x) => Truco(n, s), const ['Win two of three tricks. Four play in two teams.', 'Say "Truco" to raise what the hand is worth. The others accept, raise or run.', 'The ace of swords is highest, then the ace of clubs, the 7 of swords and the 7 of coins, then 3, 2, 1, 12…'], goal: 'points'),
    BoardInfo('bigtwo', 'Big Two', 'Get rid of your cards, and 2 is the highest', _c, const [2, 3, 4], (n, s, x) => BigTwo(n, s), const ['Beat what is on the table with the same number of cards: one, two, three, or a hand of five.', 'Pass when you can\'t. When everyone passes, the last one starts again.', 'The fewest cards left are best, over three rounds.'], goal: ''),
    BoardInfo('bluff', 'Bluff', 'Lie about your cards, and get away with it', _c, const [3, 4, 5, 6], (n, s, x) => Bluff(n, s), const ['Put down one to four cards face down as the rank that is asked. True or not.', 'Think it\'s a lie? Call it. Whoever was wrong takes the whole pile.', 'The first without cards wins.'], worth: 3, goal: ''),
    BoardInfo('zombie', 'Old Zombie', 'Don\'t be left with the zombie', _c, const [2, 3, 4, 5, 6], (n, s, x) => OldZombie(n, s), const ['Draw a card from the next player. Pairs leave your hand.', 'The zombie has no pair. Whoever holds it at the end loses.'], worth: 1, goal: ''),
    BoardInfo('legions', 'Card Legions', 'Take the field with your cards', _c, const [2], (n, s, x) => Legions(s), const ['Put a card on the field. Each side has a strength.', 'A stronger side takes the card next to it.', 'The most cards at the end win the round. Best of three.'], goal: ''),
    //
    BoardInfo('werewolf', 'Werewolf', 'Find the wolves before they find you', _p, const [5, 6, 7, 8], (n, s, x) => Werewolf(n, s), const ['At night the wolves pick someone, the seer looks at someone and the doctor protects someone.', 'By day everyone talks and votes someone out.', 'The village wins without wolves, the wolves when they are as many as the rest.'], talk: true, goal: ''),
    BoardInfo('society', 'Secret Society', 'Spies among you: who breaks the missions?', _p, const [5, 6, 7, 8], (n, s, x) => Society(n, s), const ['The leader picks a team, and everyone votes on it.', 'The team decides in secret: a spy can make the mission fail.', 'Three missions that work win it for the society, three that fail for the spies.'], talk: true, goal: ''),
    BoardInfo('island', 'Castaways', 'Gather, share, steal, and don\'t get voted off', _p, const [4, 5, 6, 7, 8], (n, s, x) => Island(n, s), const ['Every day: fish, explore, give food or steal it. People remember.', 'Every evening the camp votes someone off.', 'The last two are judged by everyone who left.'], talk: true, goal: ''),
    BoardInfo('blank', 'Fill the Blank', 'The funniest answer wins the round', _p, const [3, 4, 5, 6, 7, 8], (n, s, x) => RockCard(n, s), const ['Everyone plays an answer card for the prompt.', 'The judge doesn\'t know whose is whose, and picks the best one.', 'The judge changes every round. First to 5.'], goal: 'points'),
    BoardInfo('bigq', 'Big Questions', 'Silly answers to deep questions', _p, const [3, 4, 5, 6, 7, 8], (n, s, x) => DeepThoughts(n, s), const ['Everyone writes an answer to the question.', 'Then everyone picks a favourite that isn\'t their own.', 'Each vote is a point, over five questions.'], goal: 'votes'),
    BoardInfo('draw', 'Draw and Guess', 'One draws, the others guess', _p, const [2, 3, 4, 5, 6, 7, 8], (n, s, x) => DrawTogether(n, s), const ['Pick a word and draw it. No letters!', 'The others type what they think it is. The faster, the more points.', 'Everyone draws in turn.'], goal: 'points'),
    BoardInfo('which', 'Which Agent?', 'Yes or no questions until you know', _p, const [2], (n, s, x) => GuessWho(s, x.agents.keys.toList()..sort(), x.agents), const ['Both of you have a secret agent.', 'Ask one thing a turn: role, origin, year and more. Agents that don\'t fit go dark.', 'Say who it is when you\'re sure. A wrong guess costs your turn.'], agents: true, goal: ''),
    BoardInfo('dungeon', 'Dungeon Tales', 'Together through seven rooms', _p, const [1, 2, 3, 4], (n, s, x) => DungeonTales(n, s), const ['You all play together. Every hero has a skill of their own.', 'Everyone picks what to do, then the heroes act, then the monsters.', 'After each room you pick a find. Beat the boss in room seven.'], goal: '', coop: true, worth: 3),
    //
    BoardInfo('words', 'Word Board', 'Cross words, collect the bonuses', _d, const [2, 3, 4], (n, s, x) => WordBoard(n, s, x.words!), const ['Make words that cross the ones on the board.', 'Coloured squares count a letter or the whole word two or three times.', 'All seven letters at once give 50 extra.'], words: true, worth: 4, goal: 'points'),
    BoardInfo('words2', 'Quick Words', 'A smaller word board, a faster game', _d, const [2, 3, 4], (n, s, x) => WordBoard(n, s, x.words!, n: 11), const ['Make words that cross the ones on the board.', 'Coloured squares count a letter or the whole word two or three times.', 'All seven letters at once give 50 extra.'], words: true, worth: 3, goal: 'points'),
    BoardInfo('monsters', 'Monster Match', 'Match gems, charge your monsters', _d, const [2], (n, s, x) => MatchMonsters(s), const ['Swap two gems to make three in a row. Two swaps a turn, and four or more gives one more.', 'Every gem charges the monster of its colour.', 'Tap a charged monster to attack. Bring the other side to zero.'], goal: 'life'),
    BoardInfo('brawl', 'Tank Brawl', 'Plan your move, then everyone fires at once', _d, const [2, 3, 4, 5, 6], (n, s, x) => Brawlbots(n, s), const ['Everyone plans at the same time: where to drive, and where to shoot.', 'Then all tanks drive, and all fire.', 'The edge starts to burn after a while. The last tank wins.'], goal: ''),
    BoardInfo('blitz', 'Lane Blitz', 'Send the right units down the lane', _d, const [2], (n, s, x) => BlitzLeague(s), const ['You get energy every round. Pick a unit to send, or save up.', 'Your units walk and fight by themselves.', 'Break the other base to win.'], worth: 1, goal: 'base'),
    BoardInfo('pool', 'Eight Ball', 'Pocket your seven, then the black one', _d, const [2], (n, s, x) => Pool(s), const ['Drag back from the white ball to aim, and let go to shoot.', 'The first ball pocketed decides who has the full ones and who the striped ones.', 'Then the black one. Too early, or with a foul, loses the game.'], worth: 3, goal: 'balls'),
    BoardInfo('carrom', 'Carrom', 'Flick the striker, pocket the discs', _d, const [2, 3, 4], (n, s, x) => Carrom(n, s), const ['Slide the striker along your line, then drag back to aim.', 'White discs are 20, black ones 10, the red queen 50.', 'Pocket one to go again. First to 160.'], goal: 'points'),
    BoardInfo('slide', 'Slide Discs', 'Land in the rings, knock the others out', _d, const [2, 3, 4], (n, s, x) => SlideDiscs(n, s), const ['Slide your disc at the rings on the other side.', 'What counts is where discs are at the end of the round, so knock the others away.', 'Three discs each, four rounds.'], goal: 'points'),
    BoardInfo('soccer', 'Table Soccer', 'Flick your caps, score three', _d, const [2], (n, s, x) => TableSoccer(s), const ['Drag back from one of your caps and let go to flick it.', 'One flick a turn. First to three goals.'], goal: 'goals'),
  ])
    i.id: i,
};

/// Minigames that are new in 46.0 and that an older VALOWISH can't open.
bool newGame(String key) => key.startsWith('mini:') && (kBoards.containsKey(key.substring(5)) || _new.contains(key.substring(5)));
const _new = {'five', 'meaning', 'groups', 'theme', 'bee', 'square', 'cross', 'sudoku', 'domino', 'tiles', 'decode', 'mapslice', 'closeup', 'dots', 'bowling', 'golf', 'archery', 'skee', 'darts', 'hoops', 'cups', 'bounce', 'bubbles', 'plox', 'pairs', 'wordbox'};
