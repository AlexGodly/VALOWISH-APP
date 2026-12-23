# VALOWISH 11.0.1.68

## Where things are
- Find a player is now a tab in Social, next to VALOWISH.
- The tracker.gg-style stats are now Advanced stats in Profile, next to Statistics. The bottom bar is back to its usual tabs.

## Discord status
- Phones: fixed "The Discord link expired" coming back. VALOWISH now keeps Discord's access token (it lasts about a week) and reuses it, instead of refreshing the link every time the app or the background service starts. Two refreshes at once used to break the link. If the link really expires, there's a "Link Discord again" button.
- With VALOWISH open on your PC and your phone, there's one status: the PC's wins, and your phone steps back while the PC shows it (it takes over again when the PC stops). This needs your VALOWISH account on both.
- PC: VALOWISH's status is tied to the VALORANT game itself, and sent again every 15 seconds, so VALORANT's plain status no longer keeps replacing it.
- Where you are is now the first line: In the lobby (or away), In queue with a queue timer, Match found · game starting, Agent select, In a match with the score, or Setting up a custom game. The mode, map and your rank or agent are on the second line.
- In the lobby the big picture is VALORANT's official logo, in full size.
- PC: Discord status is on by default and "Playing VALOWISH" now shows whenever VALOWISH runs on your computer, also behind other windows or in the tray. It used to disappear as soon as you clicked another window.
