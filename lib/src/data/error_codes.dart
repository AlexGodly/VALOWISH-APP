// 13.0: VALORANT (VAL) and Riot Vanguard (VAN) error codes: what each means and
// how to fix it, written for VALOWISH from Riot's support articles.

class ErrorCode {
  const ErrorCode(this.code, this.family, this.type, this.title, this.meaning, this.steps, {this.flags = const [], this.sort = 0});
  /// As the game shows it ("43", "8–21", "VAN 9003", "VAN: RESTRICTION: 1").
  final String code;
  /// 'VAL', 'VAN' or 'ISSUE' (a problem with no code).
  final String family;
  /// Connection, Client, Server, Vanguard, Account, Security, System.
  final String type;
  final String title, meaning;
  final List<String> steps;
  /// restart · admin · bios · caution · ticket · wait
  final List<String> flags;
  final num sort;
}

const kErrorTypes = ['Connection', 'Client', 'Server', 'Vanguard', 'Security', 'System', 'Installation', 'Account'];
const kErrorFamilies = [('VAL', 'VALORANT (VAL)'), ('VAN', 'Vanguard (VAN)'), ('ISSUE', 'Common problems')];
const kErrorFlags = {
  'restart': 'Restart required',
  'admin': 'Administrator rights needed',
  'bios': 'BIOS / UEFI change',
  'caution': 'Take care',
  'ticket': 'May need Riot Support',
  'wait': 'Riot\'s side: wait',
};

const kValSource = 'https://support.riotgames.com/en-us/valorant/performance/error-codes-and-solutions-in-valorant';
const kVanSource = 'https://support.riotgames.com/en-us/riot/performance/vanguard-error-codes';
const kRiotStatus = 'https://status.riotgames.com/valorant';
const kRiotTicket = 'https://support-valorant.riotgames.com/hc/en-us/requests/new';

// Steps used by many codes.
const _restartBoth = 'Close VALORANT and the Riot Client completely (also from the system tray), then open them again.';
const _restartClient = 'Close the Riot Client completely (right-click its icon in the system tray › Exit), then open it again.';
const _restartPc = 'Restart your PC. Vanguard only starts with Windows, so a restart fixes many of these.';
const _status = 'Check Riot\'s server status (status.riotgames.com) or @VALORANT on X for an outage.';
const _ticketIf = 'If it keeps happening, send a ticket to Riot Support with the code.';
const _vgcAuto = 'Press Win + R, type services.msc, find "vgc", open it and set Startup type to Automatic, then press Start (or restart the PC).';
const _reinstallVan = 'Reinstall Vanguard: Settings › Apps › Riot Vanguard › Uninstall, restart the PC, then open VALORANT (it installs Vanguard again) and restart once more.';
const _cleanBoot = 'Try a clean boot: Win + R › msconfig › Services › Hide all Microsoft services › Disable all, restart, and try again (turn them back on after).';
const _reinstallGame = 'As a last resort, uninstall VALORANT and Vanguard and install them fresh.';
const _winUpdate = 'Install every Windows update (Settings › Windows Update), then restart.';
const _time = 'Make sure Windows has the right date, time and time zone (Settings › Time & language › Set time automatically).';
const _firewall = 'Allow VALORANT and the Riot Client through Windows Firewall (and any antivirus firewall).';
const _vpn = 'Turn off any VPN or proxy and try again.';

const kErrorCodes = <ErrorCode>[
  // ---------------------------------------------------------------- VAL
  ErrorCode('0', 'VAL', 'Connection', 'Connection error', 'The game lost its connection to Riot.', [_restartBoth, _vpn, _status], sort: 0),
  ErrorCode('1', 'VAL', 'Connection', 'Connection error', 'The game lost its connection to Riot.', [_restartBoth, _vpn, _status], sort: 1),
  ErrorCode('4', 'VAL', 'Account', 'Invalid display name', 'Your Riot ID isn\'t accepted (for example it breaks the name rules).',
      ['Change your Riot ID on your Riot account page (account.riotgames.com › Riot ID).', 'Restart the Riot Client and sign in again.'], sort: 4),
  ErrorCode('5', 'VAL', 'Account', 'Signed in on another device', 'Your account is already in use somewhere else.',
      ['Sign out of every device where you use this account (other PCs, phones signed in to the Riot Client).', 'Change your password if you don\'t know that device.', _restartClient], sort: 5),
  ErrorCode('7', 'VAL', 'Account', 'Couldn\'t connect to the session service', 'Often a suspension on your account; sometimes a problem on Riot\'s side.',
      ['Check the email linked to your Riot account for a suspension notice.', _status, _ticketIf], flags: ['ticket'], sort: 7),
  ErrorCode('8–21', 'VAL', 'Client', 'Riot Client problem', 'Something went wrong inside the Riot Client.', [_restartClient, _ticketIf], sort: 8),
  ErrorCode('29', 'VAL', 'Connection', 'Network issue', 'Usually a firewall blocking VALORANT.', [_firewall, _vpn, _restartBoth], flags: ['admin', 'caution'], sort: 29),
  ErrorCode('31', 'VAL', 'Client', 'Couldn\'t get your player name', 'The client couldn\'t load your name information.', [_restartClient], sort: 31),
  ErrorCode('33', 'VAL', 'Client', 'Riot Client closed', 'The Riot Client process ended while the game needed it.', [_restartClient], sort: 33),
  ErrorCode('38', 'VAL', 'Connection', 'Connection error', 'The game couldn\'t connect to the platform.', [_restartBoth, _status], sort: 38),
  ErrorCode('39', 'VAL', 'Server', 'Servers unavailable', 'Riot\'s servers are down, often for maintenance.', ['Wait and try again later.', _status], flags: ['wait'], sort: 39),
  ErrorCode('43', 'VAL', 'System', 'System timed out', 'A request took too long.', [_restartClient, _status], sort: 43),
  ErrorCode('44', 'VAL', 'Vanguard', 'Vanguard didn\'t start', 'Riot Vanguard isn\'t running.', [_restartPc, _vgcAuto, _reinstallVan], flags: ['restart', 'admin'], sort: 44),
  ErrorCode('45', 'VAL', 'Vanguard', 'Vanguard needs a restart', 'Vanguard was installed or updated and needs your PC to restart.', [_restartPc, _reinstallVan], flags: ['restart'], sort: 45),
  ErrorCode('46', 'VAL', 'Server', 'Platform downtime', 'Planned maintenance.', ['Wait for maintenance to end.', _status], flags: ['wait'], sort: 46),
  ErrorCode('49', 'VAL', 'Client', 'Chat didn\'t start', 'Text chat couldn\'t start.', [_restartClient], sort: 49),
  ErrorCode('50', 'VAL', 'Client', 'Voice chat didn\'t start', 'Voice chat couldn\'t start.', [_restartClient, 'Check that your microphone is allowed for apps in Windows privacy settings.'], sort: 50),
  ErrorCode('51', 'VAL', 'Client', 'Couldn\'t create a party', 'The party service didn\'t answer.', [_restartClient, _status], sort: 51),
  ErrorCode('52', 'VAL', 'Client', 'Couldn\'t load player skill', 'Your rank or skill information didn\'t load.', [_restartClient, _status, _ticketIf], sort: 52),
  ErrorCode('53', 'VAL', 'Client', 'Riot Client chat problem', 'The client\'s chat service failed.', [_restartClient, _status, _ticketIf], sort: 53),
  ErrorCode('54', 'VAL', 'Client', 'Content service error', 'Game content couldn\'t load.', [_restartClient], sort: 54),
  ErrorCode('55', 'VAL', 'Client', 'Repair manager failed (ApplicationRepairManagerInitFailure)', 'A client component didn\'t start.', [_restartClient, _status, _ticketIf], sort: 55),
  ErrorCode('56', 'VAL', 'Client', 'Legal info failed (LegalInfoInitFailure)', 'The client couldn\'t load the legal agreements.', [_restartClient, _status, _ticketIf], sort: 56),
  ErrorCode('57', 'VAL', 'Client', 'Player affinity failed (PlayerAffinityInitFailure)', 'The client couldn\'t pick your region or server.', [_restartClient, _status, _ticketIf], sort: 57),
  ErrorCode('58', 'VAL', 'Account', 'Sign-in check failed (RSOValidationFailure)', 'Your sign-in couldn\'t be confirmed.', ['Sign out of the Riot Client and sign in again.', _restartClient, _ticketIf], sort: 58),
  ErrorCode('59', 'VAL', 'Server', 'Login queue failed (LoginQueueFetchTokenFailure)', 'The login queue didn\'t answer.', [_restartClient, _status], sort: 59),
  ErrorCode('60', 'VAL', 'Client', 'Patch start failed (PatchInitFailure)', 'Something failed while the game was starting.', [_restartClient, 'Repair the game from the Riot Client (VALORANT › three dots › Repair).'], sort: 60),
  ErrorCode('61', 'VAL', 'Account', 'Account suspended', 'This account is banned from VALORANT.', ['Check your email for the reason and length.', 'If you think it\'s a mistake, send a ticket to Riot Support.'], flags: ['ticket'], sort: 61),
  ErrorCode('62', 'VAL', 'Connection', 'No servers to ping (NoGamepodsToPingFailure)', 'Your PC couldn\'t reach any game server.', [_restartClient, _firewall, _vpn, _ticketIf], sort: 62),
  ErrorCode('63', 'VAL', 'Client', 'Removed by an administrator (ManagerDeleted)', 'A client service was stopped.', [_restartClient], sort: 63),
  ErrorCode('64', 'VAL', 'Client', 'Session didn\'t load (SessionFetchFailure)', 'Your game session couldn\'t load.', [_restartClient], sort: 64),
  ErrorCode('65', 'VAL', 'Client', 'Patch info didn\'t load (PatchAvailabilityInitFailure)', 'The client couldn\'t check for updates.', [_restartClient], sort: 65),
  ErrorCode('66', 'VAL', 'Client', 'Content index didn\'t load (ContentIndexInitFailure)', 'The list of game content didn\'t load.', [_restartClient], sort: 66),
  ErrorCode('67', 'VAL', 'Client', 'Friends info didn\'t load (ChatFriendMetadataInitFailure)', 'Your friends list didn\'t load.', [_restartBoth, _ticketIf], sort: 67),
  ErrorCode('68', 'VAL', 'Client', 'Owned content didn\'t load (CapEntitlementsFetchError)', 'Your skins and items didn\'t load.', [_restartClient, _status, _ticketIf], sort: 68),
  ErrorCode('69', 'VAL', 'Client', 'Wallet didn\'t load (CapWalletsFetchError)', 'Your VP, Radianite and Kingdom Credits didn\'t load.', [_restartClient, _status, _ticketIf], sort: 69),
  ErrorCode('70', 'VAL', 'Client', 'Store didn\'t load (StoreOffersFetchError)', 'The store offers didn\'t load.', [_restartClient, _status, _ticketIf], sort: 70),
  ErrorCode('128', 'VAL', 'Vanguard', 'Connection error, relaunch', 'Vanguard lost its connection or failed a check.', [_restartPc, _reinstallVan, _ticketIf], flags: ['restart'], sort: 128),
  ErrorCode('138', 'VAL', 'System', 'Running in a virtual machine', 'VALORANT doesn\'t run inside virtual machines.', ['Install VALORANT and Vanguard on a normal Windows install, not a virtual machine.'], sort: 138),
  ErrorCode('152', 'VAL', 'Account', 'Hardware ban (HWID)', 'This PC is banned, usually for about 4 months.', ['Reinstalling or restarting won\'t remove it.', 'If you think it\'s a mistake, send a ticket to Riot Support.'], flags: ['ticket'], sort: 152),

  // ---------------------------------------------------------------- VAN (Vanguard)
  ErrorCode('VAN -117', 'VAN', 'Vanguard', 'Vanguard missing', 'Vanguard isn\'t running and the client closes.', [_restartPc, _reinstallVan, _cleanBoot, _reinstallGame], flags: ['restart', 'admin'], sort: -117),
  ErrorCode('VAN -104', 'VAN', 'Connection', 'Connection error', 'Vanguard couldn\'t stay connected.', [_restartPc, _time, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: -104),
  ErrorCode('VAN -102', 'VAN', 'Connection', 'Can\'t reach VALORANT servers', 'Vanguard couldn\'t connect; restart and reconnect.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: -102),
  ErrorCode('VAN -101', 'VAN', 'System', 'PC below requirements', 'This PC or Windows doesn\'t meet VALORANT\'s requirements.', ['Check VALORANT\'s minimum requirements and use a PC and Windows version that meet them.', _winUpdate], sort: -101),
  ErrorCode('VAN -100', 'VAN', 'Connection', 'Connection error', 'Vanguard couldn\'t confirm it\'s ready.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: -100),
  ErrorCode('VAN -92', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard had trouble starting or staying connected.', [_restartPc, _time, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: -92),
  ErrorCode('VAN -83', 'VAN', 'Vanguard', 'Vanguard service didn\'t start', 'The vgc service couldn\'t start.', [_restartPc, _vgcAuto, _reinstallVan], flags: ['restart', 'admin'], sort: -83),
  ErrorCode('VAN -81', 'VAN', 'Vanguard', 'Service didn\'t start', 'Vanguard\'s service failed to start.', [_restartPc, _vgcAuto, _reinstallVan, _reinstallGame], flags: ['restart', 'admin'], sort: -81),
  ErrorCode('VAN -79', 'VAN', 'Vanguard', 'Vanguard not ready', 'Vanguard couldn\'t confirm it was ready.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: -79),
  ErrorCode('VAN -72', 'VAN', 'Vanguard', 'Vanguard not ready', 'Vanguard had trouble starting.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: -72),
  ErrorCode('VAN -1', 'VAN', 'Installation', 'Vanguard couldn\'t start or uninstall', 'Vanguard, or a service it needs, isn\'t available; it can also show when Vanguard can\'t be uninstalled.', [_restartPc, 'Uninstall Riot Vanguard from Settings › Apps (if it refuses, restart and try again).', _reinstallVan, _vgcAuto], flags: ['restart', 'admin'], sort: -1),
  ErrorCode('VAN 0', 'VAN', 'Vanguard', 'Startup error', 'Vanguard couldn\'t confirm your PC is ready.', [_winUpdate, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: 1000),
  ErrorCode('VAN 6', 'VAN', 'Connection', 'Connection error', 'Vanguard couldn\'t confirm your PC is ready.', [_restartBoth, _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1006),
  ErrorCode('VAN 25', 'VAN', 'Security', 'Trust check failed', 'A Windows startup or trust check failed.', ['Put Windows security settings back to default (Windows Security › App & browser control and Device security).', _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart', 'caution'], sort: 1025),
  ErrorCode('VAN 57', 'VAN', 'Vanguard', 'Vanguard not running', 'The vgc service is off.', [_vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart', 'admin'], sort: 1057),
  ErrorCode('VAN 59', 'VAN', 'Client', 'Can\'t talk to the Riot Client', 'Vanguard and the Riot Client lost each other.', ['Fully close the Riot Client and open it again.', _reinstallVan, _reinstallGame], sort: 1059),
  ErrorCode('VAN 68', 'VAN', 'Connection', 'Connection lost', 'The session dropped while starting or playing.', [_restartPc, _time, _vgcAuto, 'If you have a Killer network card, turn off "Killer Network Service" in services.msc.', _reinstallVan], flags: ['restart'], sort: 1068),
  ErrorCode('VAN 84', 'VAN', 'Vanguard', 'Startup error', 'Vanguard couldn\'t confirm your PC is ready.', [_winUpdate, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: 1084),
  ErrorCode('VAN 128', 'VAN', 'Security', 'Trust check failed', 'Vanguard failed a system trust check.', ['Put Windows security settings back to default.', 'Turn off kernel debug dumps if you set them up (System › Advanced › Startup and Recovery).', _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart', 'caution'], sort: 1128),
  ErrorCode('VAN 133', 'VAN', 'Vanguard', 'Startup error', 'Vanguard couldn\'t confirm your PC is ready.', [_winUpdate, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: 1133),
  ErrorCode('VAN 135', 'VAN', 'Vanguard', 'Startup error', 'Vanguard couldn\'t confirm your PC is ready.', [_winUpdate, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: 1135),
  ErrorCode('VAN 138', 'VAN', 'System', 'Virtual machine', 'The game is running in a virtual machine.', ['Use a normal Windows install.', _reinstallVan, _firewall], sort: 1138),
  ErrorCode('VAN 140', 'VAN', 'Client', 'Game, client and Vanguard can\'t connect', 'A startup or connection problem between them.', [_winUpdate, 'Remove compatibility-mode settings from the Riot Client shortcut (Properties › Compatibility).', _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1140),
  ErrorCode('VAN 148', 'VAN', 'Vanguard', 'Internal error', 'Something failed during a start or check.', [_winUpdate, 'Run the Riot Client as administrator.', _vgcAuto, _cleanBoot, _reinstallVan], flags: ['restart', 'admin'], sort: 1148),
  ErrorCode('VAN 152', 'VAN', 'Account', 'Hardware ban (HWID)', 'This PC is banned.', ['Reinstalling or restarting won\'t remove it.', 'Riot Support can review it if you think it\'s a mistake.'], flags: ['ticket'], sort: 1152),
  ErrorCode('VAN 185', 'VAN', 'Connection', 'Session problem', 'The session or connection failed.', ['Unplug USB devices you don\'t need.', 'Sign out of other devices.', 'Fully close the Riot Client.', _restartPc, _reinstallVan], flags: ['restart'], sort: 1185),
  ErrorCode('VAN 193', 'VAN', 'Client', 'Can\'t talk to the Riot Client', 'Trouble starting or connecting to the client.', ['Close any extra Riot Client windows.', _restartPc, _vgcAuto, 'Delete C:\\Program Files\\Riot Vanguard\\Logs\\vgkbootstatus.dat if it exists, then restart.', _reinstallVan], flags: ['restart', 'admin'], sort: 1193),
  ErrorCode('VAN 1067', 'VAN', 'Vanguard', 'Unexpected startup error', 'Vanguard gave up during a start or system check, often because of TPM or Secure Boot.', [_winUpdate, 'Unplug USB devices you don\'t need.', 'Run the Riot Client as administrator.', _vgcAuto, _cleanBoot, _reinstallVan], flags: ['restart', 'admin'], sort: 2067),
  ErrorCode('VAN 2266', 'VAN', 'Vanguard', 'Startup error', 'Vanguard couldn\'t confirm your PC is ready.', [_winUpdate, _vgcAuto, _reinstallVan, _cleanBoot], flags: ['restart'], sort: 3266),
  ErrorCode('VAN 9001', 'VAN', 'Security', 'TPM 2.0 is off', 'Vanguard needs TPM 2.0 (on Windows 11) and doesn\'t see it.',
      ['Check with Win + R › tpm.msc.', 'Turn on TPM in your BIOS/UEFI: Intel PTT or AMD fTPM.', 'Save, restart the PC.'], flags: ['bios', 'restart', 'caution'], sort: 10001),
  ErrorCode('VAN 9002', 'VAN', 'Security', 'Exploit Protection is off', 'Windows Exploit Protection (for example Control Flow Guard) is turned off.',
      ['Windows Security › App & browser control › Exploit protection settings: set every system setting to "Use default (On)".', 'Under Program settings, remove entries for Riot programs.', 'Restart the PC.'], flags: ['admin', 'restart'], sort: 10002),
  ErrorCode('VAN 9003', 'VAN', 'Security', 'Secure Boot is off', 'Vanguard needs Secure Boot (on Windows 11).',
      ['Check with Win + R › msinfo32 › "Secure Boot State".', 'Turn on Secure Boot in your BIOS/UEFI (the PC must boot in UEFI mode, not Legacy/CSM).', 'Save, restart the PC.'], flags: ['bios', 'restart', 'caution'], sort: 10003),
  ErrorCode('VAN 9004', 'VAN', 'System', 'Windows too old', 'Vanguard needs Windows 10 20H1 or newer.', [_winUpdate], flags: ['restart'], sort: 10004),
  ErrorCode('VAN 9005', 'VAN', 'Security', 'VBS needs TPM 2.0 and UEFI', 'Virtualization-based Security is on, but TPM 2.0 or UEFI firmware is missing.',
      ['Turn on TPM 2.0 and Secure Boot in your BIOS/UEFI (UEFI mode).', 'Turn on Memory Integrity: Windows Security › Device security › Core isolation.', 'Restart the PC.'], flags: ['bios', 'restart', 'caution'], sort: 10005),
  ErrorCode('VAN 9006', 'VAN', 'System', 'Windows too old', 'This Windows version is no longer supported by Vanguard.', [_winUpdate], flags: ['restart'], sort: 10006),
  ErrorCode('VAN 9051', 'VAN', 'Vanguard', 'Internal error', 'Vanguard closed to start fresh.', [_restartPc, _reinstallVan], flags: ['restart'], sort: 10051),
  ErrorCode('VAN 9090', 'VAN', 'Security', 'TPM didn\'t start', 'TPM 2.0 is there but failed to start.', ['Turn on (or turn off and on) TPM in your BIOS/UEFI.', 'Restart the PC.'], flags: ['bios', 'restart'], sort: 10090),
  ErrorCode('VAN 9100', 'VAN', 'System', 'Virtual machine', 'The game is running in a virtual machine.', ['Use a normal Windows install.', _reinstallVan], sort: 10100),
  ErrorCode('VAN 9101', 'VAN', 'Security', 'Verification blocked', 'A driver, device or background program blocks Vanguard\'s checks.', ['Update your drivers (graphics, chipset, storage).', 'Unplug USB devices you don\'t need.', _cleanBoot, 'Make sure Windows is unmodified and its security features are on.', _winUpdate], flags: ['restart', 'caution'], sort: 10101),
  ErrorCode('VAN: RESTRICTION', 'VAN', 'Security', 'Restriction: update or security setting', 'Not a ban: Windows needs an update or a security feature the message names.',
      ['Update Windows to build 19045 or newer (build 26100 needs Windows 11).', 'Or turn on the feature it names: TPM 2.0, Secure Boot, Memory Integrity or IOMMU.', 'Restart the PC.'], flags: ['restart', 'bios'], sort: 20000),
  ErrorCode('VAN: RESTRICTION: 1', 'VAN', 'Security', 'Secure Boot can\'t be verified', 'Vanguard couldn\'t confirm Secure Boot.', ['Turn on Secure Boot in your BIOS/UEFI.', 'If it still shows, update your motherboard BIOS.'], flags: ['bios', 'restart', 'caution'], sort: 20001),
  ErrorCode('VAN: RESTRICTION: 3', 'VAN', 'System', 'Game not on the Windows drive', 'VALORANT must be installed on the internal drive with Windows.', ['Uninstall VALORANT and install it again on the internal Windows drive.'], sort: 20003),
  ErrorCode('VAN: RESTRICTION: 4', 'VAN', 'Security', 'Secure Boot setup can\'t be verified', 'Vanguard couldn\'t confirm your Secure Boot setup.', ['Turn on Secure Boot in your BIOS/UEFI.', 'Restart the PC.'], flags: ['bios', 'restart'], sort: 20004),
  ErrorCode('VAN: RESTRICTION: 5', 'VAN', 'Security', 'Memory Integrity can\'t be verified', 'Vanguard needs Memory Integrity.', ['Windows Security › Device security › Core isolation › turn on Memory Integrity.', 'Restart the PC.'], flags: ['restart'], sort: 20005),
  ErrorCode('VAN: Incompatible Software', 'VAN', 'Security', 'Incompatible software', 'A program or driver breaks Vanguard\'s rules; the message names the file.',
      ['Uninstall the program the message names, or remove the .sys driver it names.', _vpn, 'Try another DNS (for example 1.1.1.1).', _reinstallVan], flags: ['caution', 'restart'], sort: 20100),
  ErrorCode('VAN: Incompatible OEM Driver', 'VAN', 'Security', 'Incompatible driver', 'A driver fails Vanguard\'s security rules; the message names it.',
      ['Update the driver it names from your PC or motherboard maker (for example a storage or Wi-Fi driver).', 'Restart the PC.'], flags: ['restart'], sort: 20101),
  ErrorCode('VAN: STATUS_VMD_9001', 'VAN', 'Security', 'Intel VMD / RST storage driver', 'A problem with the Intel VMD or Rapid Storage driver.', ['Install the compatible Intel VMD/RST driver Riot links to.', 'Restart the PC.'], flags: ['restart', 'caution'], sort: 20102),
  ErrorCode('VAN: STATUS_SB_POLICY', 'VAN', 'Security', 'Secure Boot policy can\'t be verified', 'Your Secure Boot keys aren\'t as expected.', ['In your BIOS/UEFI, reset Secure Boot keys to factory defaults.', 'Restart the PC.'], flags: ['bios', 'restart', 'caution'], sort: 20103),
  // More VAN codes players see.
  ErrorCode('VAN 1', 'VAN', 'Connection', 'Can\'t reach VALORANT servers', 'Vanguard lost the connection; restart and reconnect.', [_restartBoth, _restartPc, _vgcAuto], flags: ['restart'], sort: 1001),
  ErrorCode('VAN 61', 'VAN', 'Account', 'Restricted for cheating', 'This account or PC is restricted for scripting or cheating.', ['Check your email for the details.', 'Riot Support can review it if you think it\'s a mistake.'], flags: ['ticket'], sort: 1061),
  ErrorCode('VAN 81', 'VAN', 'Connection', 'Can\'t reach VALORANT servers', 'Vanguard couldn\'t connect; restart and reconnect.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1081),
  ErrorCode('VAN 92', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard had trouble staying connected.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1092),
  ErrorCode('VAN 102', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard couldn\'t connect.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1102),
  ErrorCode('VAN 104', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard couldn\'t stay connected.', [_restartPc, _time, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1104),
  ErrorCode('VAN 134', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard couldn\'t confirm your PC is ready.', [_restartPc, _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1134),
  ErrorCode('VAN 136', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard couldn\'t confirm your PC is ready.', [_restartPc, _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1136),
  ErrorCode('VAN 137', 'VAN', 'Vanguard', 'Vanguard connection error', 'Vanguard couldn\'t confirm your PC is ready.', [_restartPc, _winUpdate, _vgcAuto, _reinstallVan], flags: ['restart'], sort: 1137),

  // ---------------------------------------------------------------- Common problems (no code)
  ErrorCode('Game crashes', 'ISSUE', 'Client', 'VALORANT crashes or closes to the desktop', 'The game closes by itself during loading or a match.',
      ['Update your graphics driver (NVIDIA, AMD or Intel) and Windows.', 'Repair VALORANT from the Riot Client (VALORANT › three dots › Repair).', 'Turn off overclocks and overlays (Discord, GeForce Experience, MSI Afterburner).', _cleanBoot, _restartPc], flags: ['restart'], sort: 30000),
  ErrorCode('Can\'t update or launch', 'ISSUE', 'Installation', 'Stuck updating, or won\'t launch', 'Often an antivirus (for example Avast or AVG) blocking Riot Client files.',
      ['Add the Riot Games folder to your antivirus exceptions, or turn it off while updating.', 'Repair VALORANT from the Riot Client.', 'Run the Riot Client as administrator.', _restartPc], flags: ['restart', 'caution'], sort: 30001),
  ErrorCode('Something unusual happened', 'ISSUE', 'Client', 'Failed to launch: something unusual happened', 'The Riot Client couldn\'t finish starting the game.',
      [_restartClient, 'Repair VALORANT from the Riot Client.', 'Run the Riot Client as administrator.', _reinstallVan], flags: ['restart'], sort: 30002),
  ErrorCode('vgk.sys', 'ISSUE', 'System', 'vgk.sys crashes on Intel 13th / 14th gen', 'Blue screens or crashes naming vgk.sys on some Intel 13th and 14th generation CPUs, caused by CPU instability.',
      ['Update your motherboard BIOS to the newest version (it includes Intel\'s microcode fix).', 'Use Intel\'s default power settings in the BIOS and turn off overclocks.', _restartPc], flags: ['bios', 'restart', 'caution'], sort: 30003),
  ErrorCode('Unsupported operating system', 'ISSUE', 'System', 'Unsupported Windows version', 'The Riot Client doesn\'t support this Windows version.', [_winUpdate, 'VALORANT needs 64-bit Windows 10 or 11.'], flags: ['restart'], sort: 30004),
];

/// Finds codes by what the person typed: "43", "van 9003", "9003", "restriction"…
List<ErrorCode> searchErrorCodes(String q) {
  final s = q.trim().toLowerCase().replaceAll('val ', '').replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return kErrorCodes;
  final n = int.tryParse(s.replaceAll('van', '').trim());
  return [
    for (final e in kErrorCodes)
      if (e.code.toLowerCase() == s ||
          e.code.toLowerCase().replaceAll('van ', '') == s.replaceAll('van ', '') ||
          (n != null && e.code == '8–21' && n >= 8 && n <= 21) ||
          '${e.code} ${e.title} ${e.meaning} ${e.type}'.toLowerCase().contains(s))
        e,
  ];
}
