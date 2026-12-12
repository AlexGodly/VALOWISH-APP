# VALOWISH 1.8.8.43 — Store tabs fix

Matches website **v43**.

- **Fixed:** on phones, tapping Daily Store, Bundles, Accessories or Night Market in the row above the dock did nothing. The row could keep the actions of an earlier copy of the page (for example the one built during the loading screen), so taps went nowhere. Tabs above the dock now always use the page you're looking at; this applies to every page with tabs (Store, Collection, Plan, Discover, Profile)
- The Night Market no longer refreshes the store page while it's still drawing it
- **Smoother and lighter:** pages you aren't looking at stop animating (the store cards kept animating in the background, which could make Android close VALOWISH on some phones), and the face-down cards draw their still pattern once instead of on every frame
