# Flight Deck

A World of Warcraft: Forever addon that deals you into a poker roguelike whenever you take a flight
path. The window opens on takeoff, and your run is saved when you land. It picks up again on your
next flight, after a logout, or after a `/reload`.

## Playing

Each run is eight **antes** of three **legs**: a Low Glide, a High Pass and a Storm Front. Every
leg sets a target score. You get four hands and three discards to reach it, and a hand of eight
cards from a 52-card deck.

- Click up to five cards, then **Play Hand** or **Discard**.
- Drag a card to put it somewhere else in your hand. The order holds until the next draw, which
  sorts the hand again by rank or suit, whichever you last picked.
- A hand scores **Chips x Mult**. The poker hand you make sets the base, and each card that counts
  toward the hand adds its own chips (2 to 10 face value, 10 for a face card, 11 for an Ace).
  Kickers outside the hand add nothing.
- Clearing a leg pays silver: 3, 4 or 5 for the leg, plus 1 per unused hand, plus 1 interest for
  every 5 silver you already hold (up to 5). Press **Cash out** to collect it.
- Between legs you stop at a **roost**, whose shop sells two trinkets and a Tome. **Next Leg**
  leaves it. Rerolling costs 5 silver
  and goes up by 1 each time. The shop remembers the last six trinkets it offered and keeps them
  off the shelf, so a reroll or the next roost always shows something new. Common trinkets turn
  up most, uncommon ones less, and rare ones (Black Lotus, Flight Master's Whistle, Hearthstone,
  Scrying Mirror) least.
- **Trinkets** are passive bonuses, and you can hold five. They fire in slot order, so put the
  flat +Mult ones before the xMult ones: drag a trinket to another slot to change the order, in a
  leg or in the shop. Click a trinket to pick it out, then its **Sell** button to sell it for half its
  price, in a leg or in the shop. Shift-click sells at once.
- A **Tome** raises one poker hand a level. Hover **Hand levels** to see every hand's
  current base.
- **Options**, beside Hand levels, works in a leg and in the shop. It opens the Card Backs board,
  and **New Run** starts over after asking once. The furthest ante the abandoned run reached still
  counts toward unlocking card backs.
- Every **Storm Front** brings a storm. Some ground a suit or the face cards: those cards still
  make the hand but score nothing. Headwind costs a hand, and Downdraft takes away your discards.

| Hand | Base | Per level |
| --- | --- | --- |
| Straight Flush | 100 x 8 | +40 / +4 |
| Four of a Kind | 60 x 7 | +30 / +3 |
| Full House | 40 x 4 | +25 / +2 |
| Flush | 35 x 4 | +15 / +2 |
| Straight | 30 x 4 | +30 / +3 |
| Three of a Kind | 30 x 3 | +20 / +2 |
| Two Pair | 20 x 2 | +20 / +1 |
| Pair | 10 x 2 | +15 / +1 |
| High Card | 5 x 1 | +10 / +1 |

Targets are 300, 800, 2000, 5000, 11000, 20000, 35000 and 50000 for the Low Glide of each ante, x1.5
for the High Pass and x2 for the Storm Front. A-2-3-4-5 counts as a straight, and a run that wraps
past the Ace does not.

There are 25 trinkets, listed in [FlightDeck/Trinkets.lua](FlightDeck/Trinkets.lua). The four
suit gems each pay a different way: the Ruby Pendant gives +3 Mult a scored Heart, the Topaz
Band +30 Chips a scored Diamond, the Jade Idol x1.5 Mult when two or more Clubs score, and the
Shadowgem Shard +4 Mult for each Spade left in your hand. Only one gem is ever on the shelf, and
after one has been offered the others stay away for a few rolls. The **Scrying Mirror** copies
the trinket in the slot to its right, so where you put it matters.

### Legacy unlocks

One trinket is earned in the game rather than found. The **Cartographer's Spyglass** (+4 Mult for
each different suit among the scored cards) never turns up in the shop until the account has
completed either of two Legacy achievements: **Explore Eastern Kingdoms** (62353) or **Explore
Kalimdor** (62355). Each asks for every map of that continent uncovered on a single character, but
the Legacy system is account-wide, so once one character has it, the Spyglass is in the pool on all
of them. Earning one in flight prints a line in chat saying the Spyglass can now appear, and its
tooltip names the achievements that open it.

Any trinket can be gated the same way by giving it `legacy = { achievement ids }` and an `unlock`
line in `Trinkets.lua`. The rules ask `Logic.isUnlocked`, which `Core.lua` answers from
`GetAchievementInfo`, so the tests and the web demo, which have no achievements, see such trinkets
as locked. The web demo's `shop-legacy` scenario shows the Spyglass in stock.

## The look

Each screen has its own layout, built for what it has to say.

- **In a leg,** the left panel is the leg's card. A bar in the leg's colour (blue, violet or
  crimson, the same as the deck) names it, beside a token with its crest or its storm. A plate
  under it reads "Score at least" with the target and what the leg pays. Below that are the leg
  score; the hand you have picked over a blue Chips block and a red Mult block; your hands and
  discards; your silver; and the ante and leg you are on.
- **Clearing a leg** brings up the **Cash Out** board: the leg you beat and what it paid, your
  unused hands, and interest, each with its silver. The silver is not yours until you press
  **Cash out**, which counts it into your purse and opens the shop.
- **The shop** is the one screen with a marquee. A **SHOP** sign ringed with lamps hangs at the
  top of the left panel, over "Stock up before you fly!" and the next leg and its target. The
  items stand on the shop's boards, each with its price on a tab above it.
- **A run's end** washes the window red for "Grounded" or gold for "Journey's End". A board on top
  lists your best hand, your most played hand, the cards you played and discarded, the items you
  bought, the times you rerolled, and the ante and legs you reached. It also shows the leg or storm
  that grounded you, or the last one you landed after.

Banners on the table ("Leg cleared", the storm warnings) and the Card Backs board are plain dark
boards with a gilt edge, so nothing but the shop competes with the SHOP sign.

## Card backs

Click the deck, open **Options** and pick **Card Backs** (the way in from the shop, where the
deck is covered), or type `/flightdeck backs` to choose the design on your card backs. Each is a
flight master's mount: its crest in a gilt medallion, over its own pattern, in a gilt frame. The
design is yours to pick, but **the colour always shows the leg**: sky blue for a Low Glide, dusk
violet for a High Pass, crimson for a Storm Front. So the deck tells you how hard the leg is at a
glance, whichever design is on it.

| Design | Unlocked by |
| --- | --- |
| Gryphon Roost | Yours from the start |
| Wind Rider | Reaching ante 2 |
| Bat Rider | Reaching ante 4 |
| Night Owl | Reaching ante 6 |
| Black Dragonflight | Winning a run |

A design unlocks the moment the run reaches its ante, and the shop says so. Abandoning a run
with New Run keeps that ante, so the design stays open. The choice is saved with
the rest of `FlightDeckDB`.

## Animation

The table moves like a card table:

- **Dealing.** Cards fly from the deck pile at the top right, face down, and flip over as they land.
  The count under the deck ticks down as each card leaves it.
- **Picking.** A selected card lifts and gets a gold edge, and the card under the mouse rises a little.
- **Dragging.** A dragged card grows a little, follows the cursor and leans the way it is moving.
  The other cards slide aside to open a gap where it would land, and it settles into that gap when
  you let go. A dragged trinket does the same along the trinket row. A press that never moves far
  enough to start a drag is an ordinary click.
- **Discards.** Discarded cards fly off the right edge and fade, the rest of the hand closes the gap,
  and replacements are dealt in.
- **Sorting.** Cards slide to their new places instead of jumping.
- **Playing.** The cards slide up to the table and the kickers dim. Then the hand scores one beat at
  a time, in the order the rules apply it. Each scoring card hops, rocks side to side about its centre, and shows its "+10". A grounded
  card shakes. Each trinket that fires bounces in its slot and shows "+3 Mult", "+40 Chips" or
  "x2 Mult". The Chips x Mult readout on the left updates on every beat. The total pops up, the
  score counts up to it, and the played cards are swept away.
- **Between legs.** The cards go back to the deck and the Cash Out board springs up. Pressing it
  counts the silver into your purse and the board fades. Then the SHOP sign drops in and its lamps
  light one by one before they chase. The shop's boards fade in over the felt and its items slide
  in, and a bought trinket flies into its slot in the bag. The lamps chase again on every buy and
  reroll. A Tome flies to the
  **Hand levels** button. Pressing **Next Leg** in the shop shows the leg's name, or the storm and what it
  does, before the deal.
- **Fire.** When the running Chips x Mult reaches the leg's target, the readout catches fire,
  on the beat that crosses it. The further past the target the hand climbs, the hotter it burns,
  and the fire never cools during a hand:

  | Hand scores | Fire |
  | --- | --- |
  | 1x the target | orange flames |
  | 2x | taller and faster |
  | 4x | white-hot |
  | 10x | blue |

  When the total lands, a burst of the same fire flares under it and the card table shakes, harder
  the hotter the hand. The flames are particles: soft tongues drawn with additive blending that
  rise, sway and cool from yellow to red, with embers above and a glow and scorch below.
- **Endings.** A lost hand drops off the table, then the red wash and the run's stats board fade
  in. A won run fades in the gold wash and its board.

Clicks are ignored while cards are moving. `/flightdeck speed fast` halves every animation, and
`/flightdeck speed instant` turns them off.

## Commands

| Command | Does |
| --- | --- |
| `/flightdeck` or `/fdeck` | Show or hide the window, in the air or on the ground |
| `/flightdeck new` | Throw away the current run and deal a new one |
| `/flightdeck auto` | Turn opening on takeoff on or off |
| `/flightdeck land` | Turn closing on landing on or off |
| `/flightdeck speed normal\|fast\|instant` | How fast the cards move |
| `/flightdeck backs` | Choose a card back (clicking the deck does the same) |
| `/flightdeck stats` | Flights, runs, wins, best ante, best hand |
| `/flightdeck reset` | Put the window back in the middle of the screen |

Drag the window to move it. Escape closes it.

The minimap button is off until you turn it on: Options, AddOns, Flight Deck, **Show minimap
button**. Left-click opens or closes the deck, right-click opens that options page, and dragging moves it round
the edge of the map. The setting and the button's position are saved in `FlightDeckDB`.
Its icon, like the one in the AddOns list, is the CurseForge avatar.

## Install

Download `FlightDeck-<version>-forever.zip` from the
[latest release](https://github.com/kirbycope/wow-flight-deck/releases/latest) and unzip it into
`World of Warcraft\_forever_\Interface\AddOns\`, so the toc ends up at
`AddOns\FlightDeck\FlightDeck.toc`. Then restart the game client, because the client only finds new
addon folders when it starts up.

From a clone, copy or link the `FlightDeck` folder into
`/Applications/World of Warcraft/_forever_/Interface/AddOns/` instead:

```sh
tools/install.sh          # symlink, so edits here are live on the next /reload
tools/install.sh --copy   # or copy the files
```

Do not link while the CurseForge app manages Flight Deck. When it installs an update it deletes the
old folder, and through a link that deletes the clone's own `FlightDeck/Media/`. Use `--copy`, or
leave updates to the app.

Set `WOW_ADDONS` to install somewhere else. The TOC targets interface 16001, the WoW Forever client.

## How flights are detected

Taking a flight path fires `PLAYER_CONTROL_LOST`, and a moment later `UnitOnTaxi("player")` turns
true. The addon checks the taxi flag 0.5 and 2 seconds after losing control, so a stun or fear never
opens the deck. `PLAYER_CONTROL_GAINED` checks again for the landing. `PLAYER_ENTERING_WORLD` covers a
`/reload` or login in the middle of a flight.

## Layout

| Path | What |
| --- | --- |
| `FlightDeck/Logic.lua` | The rules: deck, hand evaluation, scoring, legs, shop. No WoW API, so it runs in plain Lua 5.1 |
| `FlightDeck/Trinkets.lua` | Trinket definitions |
| `FlightDeck/CardBacks.lua` | Card back designs, the leg colours and what unlocks each design |
| `FlightDeck/Anim.lua` | The tween engine: one driver frame whose OnUpdate runs only while something moves |
| `FlightDeck/Fire.lua` | The fire: a particle emitter with its own frame, shown only while it burns |
| `FlightDeck/UI.lua` | The window. Each card on the table has its own frame, bound to that card |
| `FlightDeck/Core.lua` | Flight events, SavedVariables (`FlightDeckDB`), slash command |
| `FlightDeck/Minimap.lua` | The minimap button and its checkbox in Options, AddOns (the client's Settings API). Cross-Faction Translator, WoDoom and IWIN carry the same code |
| `FlightDeck/Media/` | Suit icons (`tools/make_suits.py`), flame and glow particles (`tools/make_fire.py`), card back layers: frame, patterns and medallion (`tools/make_backs.py`), the card face and its edge (`tools/make_cards.py`), and the AddOns list and minimap button icons (`tools/make_icon.py`, from the CurseForge avatar `tools/card-joker.svg`) |
| `tests/` | The test suite and a stub of the WoW API |
| `web/` | The browser demo: the page, the renderer and the Lua bridge (see below) |
| `tools/screenshot.py`, `tools/screenshot/` | Draws the window to a PNG without the game (see below) |
| `tools/build_web.py`, `tools/web_smoke_test.py` | Builds the demo site, and plays it in headless Chromium |

`Logic.Score` records every change to chips and mult as a step, in order. The window replays
those steps, so the animation shows exactly what the rules did.

The run is plain data and lives directly in `FlightDeckDB.run`. Trinkets in the run are stored as
`{ id = "..." }`, and their effects are looked up from `Trinkets.lua`. `run.recent` holds the ids
the shop offered lately. A run saved by an older version (a different `RUN_VERSION`) is not
loaded; a new run starts in its place.

## Tests

```sh
luajit tests/run_tests.lua
```

LuaJIT speaks Lua 5.1, the same dialect as WoW. The suite covers hand evaluation, scoring and
trinket order, storms, the whole run flow and shop, and checks that a saved run has no shared
tables or functions. It also plays 300 full runs with a greedy player. Then it loads every file in
the TOC into a WoW API stub and drives a real flight through the events: takeoff, card clicks, a
played hand, dragging a card and a trinket into new places, the shop, selling, a loss and a new
run. The stub runs a simulated clock at 30 frames
a second, so every animation plays to the end in the tests. They check that each card ends up face
up in its place, that no frame is left over from a played or discarded card, and that the score
counts up to the real total. A whole leg is also played at fast and instant speed. The fire tests
check the heat thresholds, that an emitter burns out and hides itself after it is stopped, and
that a hand lights the fire on the beat that crosses the target and not before.

The stub checks the addon's own logic and wiring, not Blizzard's widgets, so a change to the window
still needs a look in game.

CI runs them on every push and pull request (`.github/workflows/tests.yml`).

## Play it in a browser

**<https://timothycope.com/wow-flight-deck/>** runs the addon without the game. The page loads
the addon's own Lua files, unchanged, into the WoW API stub the tests use, and runs them in
[wasmoon](https://github.com/ceifa/wasmoon), which is Lua 5.4 compiled to WebAssembly. It steps the
stub's clock once per animation frame and draws the window from the frame tree, so every animation,
tooltip, storm and the fire play out as the addon codes them. Clicks, drags, hovers, shift-click, Escape and
slash commands typed in the chat box go back to the addon, and **Take a flight** and **Land** fire
the same events as a flight path. Your run is kept in the browser's local storage, the way the
client keeps `FlightDeckDB`.

**Jump to** loads a set scenario from `web/scenarios.lua`. Scenarios are not saved.

| Scenario | Shows |
| --- | --- |
| `shop` | The first roost: an empty trinket bag, two trinkets and a Tome, 9 silver |
| `shop-busy` | Ante 4: three trinkets held, one item sold, one too dear, the reroll priced up |
| `shop-legacy` | Explore Kalimdor earned, so the Cartographer's Spyglass is in stock |
| `shop-mirror` | A Scrying Mirror copying the Gryphon Feather beside it, with a Hearthstone and a Kobold Candle in stock |
| `shop-rich` | 40 silver to spend, for buying and rerolling freely |
| `play` | A hand on the table with two cards picked |
| `play-fire` | Five cards picked against a target of 6, so playing them burns blue |
| `play-storm` | A Storm Front leg with three trinkets |
| `play-high` | A High Pass leg, so the deck is violet, with the Wind Rider back |
| `cash-out` | A Low Glide just cleared, with the Cash Out board up |
| `options` | The Options board open in the shop |
| `backs` | The Card Backs board: three designs open, the Bat Rider in use |
| `end-won` | All eight antes cleared |
| `end-lost` | Grounded on a Storm Front |

To add one, call `add("name", "Title", function(ns, wow) ... end)` in `web/scenarios.lua`. It gets
the freshly loaded addon and the stub, can change the run however it likes, and must leave the
window open.

To run the page locally:

```sh
../.venv/bin/python3 tools/build_web.py --serve           # http://localhost:8000
../.venv/bin/python3 tools/web_smoke_test.py              # play it in headless Chromium
```

| File | Does |
| --- | --- |
| `web/index.html` | The page |
| `web/play.js` | Loads the Lua into wasmoon, runs the clock, and passes input in and frames out |
| `web/bridge.lua` | The Lua side of that: boards a flight, steps, clicks, chat, saving |
| `web/frames.lua` | Extends the stub to record anchors, colours, fonts, layers, backdrops and the tooltip, and serialises the window as JSON |
| `web/render.js` | Lays the JSON out the way the client resolves anchors, and draws it in frame-level and draw-layer order |
| `tools/build_web.py` | Builds `_site/`: the page, the Lua under `lua/`, and the TGAs converted to PNG under `media/` |
| `tools/web_smoke_test.py` | Opens the deck, hovers, plays a hand, drags a card to the end of the hand, opens the Card Backs board, cashes out a leg, opens Options in the shop, buys a trinket, checks the Scrying Mirror's tooltip and closes the window with real input, and checks each step |

`.github/workflows/pages.yml` runs the tests, builds the site, plays it with the smoke test, and
deploys it on every push to `main`.

Some of it is approximated. Blizzard's red panel button, the close button and the tooltip border are
drawn in CSS. The text uses Optima, or the nearest serif font, in place of Friz Quadrata, which the
client keeps in a format browsers cannot read. Item icons load from Wowhead's icon CDN by file name.
The addon's own suit and flame textures are white shapes, filled with their vertex colour as in the
client. Layout, spacing, colour, alpha, text wrapping, animation timing and the game itself are the
addon's own. Fonts and Blizzard's widgets still need a look in game.

## Screenshots without the game

`tools/screenshot.py` draws each scenario to a PNG, for checking a layout without opening a browser:

```sh
../.venv/bin/python3 tools/screenshot.py                # every scenario, into screenshots/
../.venv/bin/python3 tools/screenshot.py shop --open    # one, then open it
../.venv/bin/python3 tools/screenshot.py --list
```

It runs the scenario under LuaJIT at instant speed. `tools/screenshot/dump.lua` prints the frame tree
through `web/frames.lua`, the page's renderer draws it, and headless Chromium captures it at 2x. A
render takes about a second. Icons are cached in `tools/screenshot/.cache/`. Pass `--font` with a TTF
to draw the text in another font. A region the renderer cannot place, or a texture it cannot find,
prints a warning and is drawn as a magenta stripe.

Both tools need LuaJIT, plus Pillow and Playwright with its Chromium. On the Mac, the venv in the
GitHub folder has both. The tests dump every scenario and drive the bridge (start, click, play,
save and restore, chat, Escape), so a change to `UI.lua` that breaks the demo fails CI.

## Releasing

`.github/workflows/release.yml` cuts a release whenever a pull request is merged into `main`, or by hand
from the Actions tab (Release, Run workflow, with a patch, minor or major bump). It runs the tests, tags
the next `v*` version and runs [BigWigs' packager](https://github.com/BigWigsMods/packager), which writes
the version into the toc in place of `@project-version@`, zips the addon and publishes a GitHub release
with a changelog built from the commits.

The addon sits one folder down, in `FlightDeck/`, so `.pkgmeta` packages the repository as `FlightDeck`
and moves that folder's files up to the top of it. The zip holds one `FlightDeck/` folder with the toc,
the Lua, `Media/`, README, LICENSE and CREDITS, and leaves out `tests/`, `tools/` and the browser demo in `web/`.

The same run uploads to [CurseForge](https://www.curseforge.com/) as project 1842458, the
`## X-Curse-Project-ID` line in `FlightDeck/FlightDeck.toc`. That needs a CurseForge API token
(CurseForge account settings, API Tokens) saved as the repository secret `CF_API_KEY`:
`gh secret set CF_API_KEY -R kirbycope/wow-flight-deck`. Without the secret the release still goes to
GitHub and the CurseForge step is skipped.

## Licence

MIT, see [LICENSE](LICENSE). Credits are in [CREDITS.md](CREDITS.md).
