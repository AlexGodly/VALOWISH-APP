# VALOWISH 11.0.2.68

## Discord status on Android
- One Discord connection per phone. VALOWISH used to open two (the app and its background service), which made it close a few seconds after opening, kept knocking your status off Discord, and lost the link when you came back from Discord.
- The background service now does everything: linking, connecting and showing your status. The app shows what it's doing.
- Social: Find a player now sits right after Requests.
- Discord status: party size shows on one line next to where you are ("In the lobby · Party 2/5"), and only when you're in a party.
- Discord status: the VALORANT picture in the lobby is now sharp (full size, on a dark tile with a red glow).
- Linking keeps working while you're in Discord's app, even if Android closes VALOWISH's screen, and brings you back to VALOWISH once you press Authorize (if your phone allows it; otherwise switch back yourself, the link is already done).
- Link Discord starts the background service if it wasn't running. A linked Discord status keeps it running.
