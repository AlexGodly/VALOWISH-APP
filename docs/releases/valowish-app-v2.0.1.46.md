# VALOWISH 2.0.1.46

## Artwork
- **Fixed pictures not showing.** The new loader added in 1.8.11 could hang and never show a picture. Pictures now load exactly like before 1.8.11, with Flutter's own loader.
- The offline copy is used only when the internet can't give the picture; pictures you see online are saved for offline use in the background
- Background downloads can no longer hang: each one gives up after 45 seconds

## Store
- The Daily Store's Grid / Detailed switch is icons only, like the Night Market and Accessories
- In every switch the selected option is now **solid red with a white icon**, so you can always see which one is on
- **Accessories:** the number of offers and the **total in Kingdom Credits** on their own line, like the Daily Store's VP total (plus the total for what you don't own yet)
