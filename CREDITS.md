# Credits

- **Suit icons** (`FlightDeck/Media/{spade,heart,club,diamond}.tga`): drawn by `tools/make_suits.py` for this addon. MIT, like the rest of the repository.
- **Fire particles** (`FlightDeck/Media/{flame,glow}.tga`): drawn by `tools/make_fire.py` for this addon. MIT.
- **Trinket, manual and addon list icons**: World of Warcraft's own icon textures, referenced by path from the game client (`Interface\Icons\...`). Nothing from the client is copied into this repository.
- **Fonts and button art**: the client's own UI templates (`UIPanelButtonTemplate`, `UIPanelCloseButton`, the tooltip border).
- **wasmoon** (<https://github.com/ceifa/wasmoon>, by ceifa, MIT): Lua 5.4 compiled to WebAssembly,
  which runs the addon in the browser demo. Loaded at run time from jsDelivr (`wasmoon@1.16.0`,
  pinned with a subresource integrity hash in `web/index.html`), not copied into this repository.
- **Icons in the browser demo and the screenshot tool**: the same World of Warcraft icons, Blizzard
  Entertainment's, loaded by file name from Wowhead's icon CDN (`wow.zamimg.com`). The demo loads
  them in the visitor's browser and the screenshot tool caches them in the git-ignored
  `tools/screenshot/.cache/`. None are committed or deployed.

The game itself is original: its rules, trinkets, storms and names were written for this addon.
