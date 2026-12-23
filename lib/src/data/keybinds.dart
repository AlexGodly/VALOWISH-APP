// 12.0: names for VALORANT's key bindings. The game stores actions and keys by
// their engine names ("EquipPrimaryWeapon", "ThumbMouseButton"); these turn them
// into what you see in the game's settings, grouped the same way.

const kBindGroups = ['Movement', 'Equipment', 'Abilities', 'Communication', 'Spectate', 'Interface', 'Other'];

/// Actions we know by name: engine name → (label, group).
const kBindActions = <String, (String, String)>{
  'MoveForward': ('Move forward / back', 'Movement'),
  'MoveRight': ('Strafe left / right', 'Movement'),
  'Walk': ('Walk', 'Movement'),
  'Crouch': ('Crouch', 'Movement'),
  'Jump': ('Jump', 'Movement'),
  'Fire': ('Fire', 'Equipment'),
  'AltFire': ('Alternate fire', 'Equipment'),
  'Reload': ('Reload', 'Equipment'),
  'EquipPrimaryWeapon': ('Equip primary weapon', 'Equipment'),
  'EquipSecondaryWeapon': ('Equip secondary weapon', 'Equipment'),
  'EquipMeleeWeapon': ('Equip melee weapon', 'Equipment'),
  'EquipBomb': ('Equip spike', 'Equipment'),
  'EquipSpike': ('Equip spike', 'Equipment'),
  'UseObject': ('Use object', 'Equipment'),
  'DropEquippable': ('Drop item', 'Equipment'),
  'Inspect': ('Inspect weapon', 'Equipment'),
  'CycleUp': ('Cycle weapon up', 'Equipment'),
  'CycleDown': ('Cycle weapon down', 'Equipment'),
  'UseLastWeapon': ('Use last weapon', 'Equipment'),
  'Ability1': ('Ability 1', 'Abilities'),
  'Ability2': ('Ability 2', 'Abilities'),
  'Grenade': ('Grenade ability', 'Abilities'),
  'Ultimate': ('Ultimate', 'Abilities'),
  'Ping': ('Ping', 'Communication'),
  'PingWheel': ('Ping wheel', 'Communication'),
  'RadioCommands': ('Radio commands', 'Communication'),
  'RadioWheel': ('Radio wheel', 'Communication'),
  'TeamVoice': ('Team voice (push to talk)', 'Communication'),
  'PartyVoice': ('Party voice (push to talk)', 'Communication'),
  'VoicePartyPTTAction': ('Party voice (push to talk)', 'Communication'),
  'VoiceTeamPTTAction': ('Team voice (push to talk)', 'Communication'),
  'ToggleChat': ('Chat', 'Communication'),
  'TeamChat': ('Team chat', 'Communication'),
  'AllChat': ('All chat', 'Communication'),
  'Spray': ('Spray', 'Communication'),
  'SprayWheel': ('Spray wheel', 'Communication'),
  'Scoreboard': ('Scoreboard', 'Interface'),
  'Map': ('Map', 'Interface'),
  'ToggleMouseCursor': ('Toggle mouse cursor', 'Interface'),
  'ToggleMinimapZoom': ('Minimap zoom', 'Interface'),
  'Menu': ('Menu', 'Interface'),
  'SpectateNext': ('Next player', 'Spectate'),
  'SpectatePrevious': ('Previous player', 'Spectate'),
};

/// A readable label for any action, known or not ("VoicePartyPTTAction" → "Voice party PTT action").
String bindLabel(String action) {
  final k = kBindActions[action];
  if (k != null) return k.$1;
  final words = action
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp(r'(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])'), (_) => ' ')
      .trim()
      .split(RegExp(r'\s+'));
  if (words.isEmpty) return action;
  return [words.first, for (final w in words.skip(1)) w.length > 1 && w == w.toUpperCase() ? w : w.toLowerCase()].join(' ');
}

/// Which group an action belongs to (known names first, then by what it says).
String bindGroup(String action) {
  final k = kBindActions[action];
  if (k != null) return k.$2;
  final a = action.toLowerCase();
  if (RegExp('move|walk|crouch|jump|strafe').hasMatch(a)) return 'Movement';
  if (RegExp('fire|reload|equip|weapon|drop|inspect|use|cycle').hasMatch(a)) return 'Equipment';
  if (RegExp('ability|grenade|ultimate|signature').hasMatch(a)) return 'Abilities';
  if (RegExp('ping|voice|ptt|chat|radio|spray|talk|comm').hasMatch(a)) return 'Communication';
  if (RegExp('spectat|camera|observer').hasMatch(a)) return 'Spectate';
  if (RegExp('score|map|cursor|menu|hud|screenshot').hasMatch(a)) return 'Interface';
  return 'Other';
}

/// Keys as the game names them → what the game shows.
const _kKeyNames = <String, String>{
  'LeftMouseButton': 'Left click',
  'RightMouseButton': 'Right click',
  'MiddleMouseButton': 'Wheel click',
  'ThumbMouseButton': 'Mouse 4',
  'ThumbMouseButton2': 'Mouse 5',
  'MouseScrollUp': 'Wheel up',
  'MouseScrollDown': 'Wheel down',
  'SpaceBar': 'Space',
  'LeftShift': 'Left Shift',
  'RightShift': 'Right Shift',
  'LeftControl': 'Left Ctrl',
  'RightControl': 'Right Ctrl',
  'LeftAlt': 'Left Alt',
  'RightAlt': 'Right Alt',
  'CapsLock': 'Caps Lock',
  'Enter': 'Enter',
  'Tab': 'Tab',
  'Escape': 'Esc',
  'BackSpace': 'Backspace',
  'Tilde': '`',
  'Hyphen': '-',
  'Equals': '=',
  'LeftBracket': '[',
  'RightBracket': ']',
  'Backslash': '\\',
  'Semicolon': ';',
  'Apostrophe': "'",
  'Comma': ',',
  'Period': '.',
  'Slash': '/',
  'Insert': 'Insert',
  'Delete': 'Delete',
  'Home': 'Home',
  'End': 'End',
  'PageUp': 'Page Up',
  'PageDown': 'Page Down',
  'Up': '↑',
  'Down': '↓',
  'Left': '←',
  'Right': '→',
  'None': '',
  'Zero': '0',
  'One': '1',
  'Two': '2',
  'Three': '3',
  'Four': '4',
  'Five': '5',
  'Six': '6',
  'Seven': '7',
  'Eight': '8',
  'Nine': '9',
};

String keyLabel(String key) {
  if (_kKeyNames.containsKey(key)) return _kKeyNames[key]!;
  final num = RegExp(r'^NumPad(\w+)$').firstMatch(key);
  if (num != null) return 'Num ${_kKeyNames[num.group(1)] ?? num.group(1)}';
  return key;
}

bool isMouseKey(String key) => key.contains('Mouse');

/// Keys to pick from when rebinding, by row.
const kKeyPickerRows = <(String, List<String>)>[
  ('Mouse', ['LeftMouseButton', 'RightMouseButton', 'MiddleMouseButton', 'ThumbMouseButton', 'ThumbMouseButton2', 'MouseScrollUp', 'MouseScrollDown']),
  ('Numbers', ['One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Zero']),
  ('Letters', ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', 'Z', 'X', 'C', 'V', 'B', 'N', 'M']),
  ('Modifiers', ['LeftShift', 'LeftControl', 'LeftAlt', 'SpaceBar', 'Tab', 'CapsLock', 'Enter', 'BackSpace', 'Tilde', 'RightShift', 'RightControl', 'RightAlt']),
  ('Function', ['F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12']),
  ('Other', ['Up', 'Down', 'Left', 'Right', 'Insert', 'Delete', 'Home', 'End', 'PageUp', 'PageDown', 'Comma', 'Period', 'Slash', 'Semicolon', 'Apostrophe', 'LeftBracket', 'RightBracket', 'Hyphen', 'Equals', 'Backslash']),
];
