// 13.0: VALORANT's chat commands and chat shortcuts, in plain English.
// status: 'confirmed' (works today), 'older' (from older patch notes or guides,
// may have changed), 'unconfirmed' (reported by players, not by Riot).

class GameCommand {
  const GameCommand(this.name, this.command, this.category, this.what, this.how, this.result,
      {this.aka = const [], this.modes = const ['Every mode with chat'], this.needs = const [], this.notes = const [], this.status = 'confirmed', this.example = ''});
  final String name, command, category, what, result, status, example;
  final List<String> how, aka, modes, needs, notes;
}

const kCommandCategories = ['Chat', 'Votes', 'Crosshair', 'Match', 'Shortcuts'];
const kCommandStatus = {
  'confirmed': 'Works today',
  'older': 'From older patch notes',
  'unconfirmed': 'Reported by players',
};

const kGameCommands = <GameCommand>[
  // ---------------------------------------------------------------- Chat
  GameCommand('All chat', '/all', 'Chat', 'Sends a message to everyone in the match, both teams.',
      ['Press Enter to open chat.', 'Type /all, a space, then your message.', 'Press Enter to send.'], 'Both teams see your message.',
      aka: ['Shift + Enter opens all chat directly'], example: '/all gg wp', notes: ['All chat can be turned off in Settings › Social, for you or for everyone.']),
  GameCommand('Team chat', '/team', 'Chat', 'Sends a message to your team only.',
      ['Press Enter to open chat.', 'Type /team (or /t), a space, then your message.', 'Press Enter.'], 'Only your team sees it.', aka: ['/t'], example: '/team rotate B'),
  GameCommand('Party chat', '/party', 'Chat', 'Sends a message to the players in your party only.',
      ['Press Enter to open chat.', 'Type /party (or /p), a space, then your message.', 'Press Enter.'], 'Only your party sees it, not the rest of your team.', aka: ['/p'], example: '/p want to play another?'),
  GameCommand('Whisper', '/whisper', 'Chat', 'Sends a private message to one player.',
      ['Press Enter to open chat.', 'Type /whisper (or /w), the player\'s name, then your message.', 'Press Enter.'], 'Only that player sees it.',
      aka: ['/w'], example: '/w Alex#Godly nice clutch', notes: ['In the lobby you can also press Tab and type a friend\'s name to start a private chat.']),
  GameCommand('Reply', '/r', 'Chat', 'Replies to the last player who whispered you.', ['Type /r and your message.', 'Press Enter.'], 'Your reply goes to the last whisper.',
      status: 'unconfirmed', example: '/r thanks!'),

  // ---------------------------------------------------------------- Votes
  GameCommand('Surrender vote', '/ff', 'Votes', 'Starts a vote for your team to surrender the match.',
      ['Type /ff, /surrender or /concede in chat.', 'Your team votes with /yes (F5) or /no (F6).'], 'If enough of your team votes yes, the match ends as a loss.',
      aka: ['/surrender', '/concede'], modes: ['Competitive', 'Unrated', 'Swiftplay', 'Premier'],
      needs: ['The vote opens from a certain round on, and you can\'t start a new one right after a failed vote.'],
      notes: ['How many yes votes are needed depends on how many players are left (usually everyone, or all but one).']),
  GameCommand('Vote yes', '/yes', 'Votes', 'Votes yes in an open surrender or remake vote.', ['While a vote is open, type /yes or press F5.'], 'Your yes vote counts.', aka: ['F5']),
  GameCommand('Vote no', '/no', 'Votes', 'Votes no in an open surrender or remake vote.', ['While a vote is open, type /no or press F6.'], 'Your no vote counts.', aka: ['F6']),
  GameCommand('Remake vote', '/remake', 'Votes', 'Starts a vote to cancel the match when a teammate is missing at the start.',
      ['If a teammate has left or disconnected early on, type /remake.', 'Your team votes with /yes or /no.'], 'If it passes, the match ends with no loss of rank (RR) for your team; the player who left is penalised.',
      modes: ['Competitive', 'Unrated', 'Swiftplay', 'Premier'], needs: ['A teammate must be missing.', 'Only available in the first rounds of the match.']),

  // ---------------------------------------------------------------- Crosshair
  GameCommand('Copy crosshair', '/cc', 'Crosshair', 'Copies the crosshair of the player you\'re spectating into a new profile.',
      ['While you spectate someone (after dying, or as a spectator in a custom game), type /cc.', 'Open Settings › Crosshair to find the new profile.'], 'Their crosshair is saved as a new profile you can use.',
      aka: ['/crosshair copy'], notes: ['You can also copy a crosshair from the scoreboard in some modes.', 'Save it to your VALOWISH crosshair library to keep it across accounts.']),

  // ---------------------------------------------------------------- Match
  GameCommand('Tactical timeout', '/timeout', 'Match', 'Asks for your team\'s tactical timeout in a tournament custom game.',
      ['In a custom game with Tournament Mode on, type /timeout.'], 'The game pauses for your team\'s timeout at the next buy phase.', modes: ['Custom Game (Tournament Mode)'], status: 'older'),
  GameCommand('Spectator all chat', '/all', 'Match', 'Lets spectators of a custom game read and write in all chat.',
      ['While spectating a custom game, type /all and your message.'], 'Spectators can talk in all chat.', modes: ['Custom Game'], needs: ['You must be a spectator in a custom game.'], status: 'older'),

  // ---------------------------------------------------------------- Shortcuts
  GameCommand('Open team chat', 'Enter', 'Shortcuts', 'Opens chat to your team.', ['Press Enter in a match.'], 'The chat box opens on team chat.'),
  GameCommand('Open all chat', 'Shift + Enter', 'Shortcuts', 'Opens chat straight on all chat.', ['Press Shift + Enter in a match.'], 'The chat box opens on all chat.'),
  GameCommand('Switch chat channel', 'Tab', 'Shortcuts', 'Switches the chat box between channels, or picks a friend to whisper.',
      ['Open chat, then press Tab.'], 'The channel changes (team, party, all), or a friend is picked.'),
  GameCommand('Heart', 'Alt + 3', 'Shortcuts', 'Types a heart ♥ in chat.', ['Hold Alt and press 3 on the number pad.'], 'A ♥ appears in your message.', status: 'unconfirmed', notes: ['Uses Windows Alt codes, so it needs a number pad.']),
  GameCommand('Spade', 'Alt + 6', 'Shortcuts', 'Types a spade ♠ in chat.', ['Hold Alt and press 6 on the number pad.'], 'A ♠ appears in your message.', status: 'unconfirmed', notes: ['Uses Windows Alt codes, so it needs a number pad.']),
];
