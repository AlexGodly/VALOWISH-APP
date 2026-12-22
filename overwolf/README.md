# VALOWISH Live: the Overwolf add-on (optional, Windows)

VALOWISH shows every player in your match without this add-on: real names (streamer mode too), agents, ranks, peaks, levels, parties and skins, plus the round score, and the full scoreboard the moment the match ends.

VALORANT keeps a few numbers inside the game while you play: kills, deaths, assists, credits, guns, shields and ult points. Overwolf reads them with Riot's approval. This add-on passes them on to the VALOWISH Live board:

- **On this PC.** VALOWISH on the same PC gets the board straight away, at `127.0.0.1`. Nothing leaves the computer.
- **On your phone.** Your phone gets it through your private live code. The board is passed along a Supabase Realtime broadcast, and nothing is stored.

It reads nothing from the game's memory and changes nothing in VALORANT: it only uses Overwolf's game events.

## Install

1. Install [Overwolf](https://www.overwolf.com/) on your Windows PC.
2. Download `VALOWISH-<version>-Overwolf-addon.zip` from the latest release (or the website's Overwolf section) and unzip it into a folder.
3. Load it in Overwolf. While the add-on isn't on the Overwolf store yet, Overwolf only loads unpacked add-ons for developer accounts: request developer access at <https://dev.overwolf.com>. Once you have it, go to Overwolf → Settings → About → Development options → **Load unpacked extension** and pick the unzipped folder.
4. Start VALORANT. The add-on starts with the game; its dock button opens a small status window.

## Live code

With VALOWISH open on the same PC, the add-on fills in the code by itself. Otherwise, copy it from VALOWISH → Settings → Live board add-on and paste it into the add-on's status window. Only your own devices, signed in to your VALOWISH account, have this code.

## What each device sees

| | This PC | Your phone |
|---|---|---|
| Kills / deaths / assists for everyone | ✓ | ✓ |
| Credits | your team (what the game shows you) | same |
| Gun and shield | what the game's scoreboard shows | same |
| Ult points | ✓ | ✓ |
| Your ping | ✓ | ✓ |
