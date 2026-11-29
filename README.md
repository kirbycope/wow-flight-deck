# Flight Deck

A World of Warcraft: Forever addon that deals you into a poker roguelike whenever you take a flight
path. The window opens on takeoff, and your run is saved when you land. It picks up again on your
next flight, after a logout, or after a `/reload`.

## Playing

Each run is eight **antes** of three **legs**: a Short Hop, a Long Haul and a Storm Front. Every
leg sets a target score. You get four hands and three discards to reach it, and a hand of eight
cards from a 52-card deck.

- Click up to five cards, then **Play Hand** or **Discard**.
- A hand scores **Chips x Mult**. The poker hand you make sets the base, and each card that counts
  toward the hand adds its own chips (2 to 10 face value, 10 for a face card, 11 for an Ace).
  Kickers outside the hand add nothing.
- Clearing a leg pays silver: 3, 4 or 5 for the leg, plus 1 per unused hand, plus 1 interest for
  every 5 silver you already hold (up to 5).
- Between legs a **layover shop** sells two trinkets and a Flight Manual. Rerolling costs 5 silver
  and goes up by 1 each time.
- **Trinkets** are passive bonuses, and you can hold five. They fire in slot order, so put the
  flat +Mult ones before the xMult ones. Shift-click a trinket to sell it for half its price.
- A **Flight Manual** raises one poker hand a level. Hover **Hand levels** to see every hand's
  current base.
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

Targets are 300, 800, 2000, 5000, 11000, 20000, 35000 and 50000 for the Short Hop of each ante, x1.5
for the Long Haul and x2 for the Storm Front. A-2-3-4-5 counts as a straight, and a run that wraps
past the Ace does not.

There are 18 trinkets, listed in [FlightDeck/Trinkets.lua](FlightDeck/Trinkets.lua).

## Animation

The table moves like a card table:

- **Dealing.** Cards fly from the deck pile at the top right, face down, and flip over as they land.
  The count under the deck ticks down as each card leaves it.
- **Picking.** A selected card lifts and gets a gold edge, and the card under the mouse rises a little.
- **Discards.** Discarded cards fly off the right edge and fade, the rest of the hand closes the gap,
  and replacements are dealt in.
- **Sorting.** Cards slide to their new places instead of jumping.
- **Playing.** The cards slide up to the table and the kickers dim. Then the hand scores one beat at
  a time, in the order the rules apply it. Each scoring card hops and shows its "+10". A grounded
  card shakes. Each trinket that fires bounces in its slot and shows "+3 Mult", "+40 Chips" or
  "x2 Mult". The Chips x Mult readout on the left updates on every beat. The total pops up, the
  score counts up to it, and the played cards are swept away.
- **Between legs.** A banner marks a cleared leg and the silver counts up. The shop's items slide
  in, and a bought trinket flies into its slot in the bag. A Flight Manual flies to the
  **Hand levels** button. Taking off for the next leg shows its name, or the storm and what it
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
- **Endings.** A lost hand drops off the table under a "Grounded" banner. A won run lands under
  "Smooth landing!"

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
| `/flightdeck stats` | Flights, runs, wins, best ante, best hand |
| `/flightdeck reset` | Put the window back in the middle of the screen |

Drag the window to move it. Escape closes it.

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
| `FlightDeck/Anim.lua` | The tween engine: one driver frame whose OnUpdate runs only while something moves |
| `FlightDeck/Fire.lua` | The fire: a particle emitter with its own frame, shown only while it burns |
| `FlightDeck/UI.lua` | The window. Each card on the table has its own frame, bound to that card |
| `FlightDeck/Core.lua` | Flight events, SavedVariables (`FlightDeckDB`), slash command |
| `FlightDeck/Media/` | Suit icons (`tools/make_suits.py`), flame and glow particles (`tools/make_fire.py`) |
| `tests/` | The test suite and a stub of the WoW API |

`Logic.Score` records every change to chips and mult as a step, in order. The window replays
those steps, so the animation shows exactly what the rules did.

The run is plain data and lives directly in `FlightDeckDB.run`. Trinkets in the run are stored as
`{ id = "..." }`, and their effects are looked up from `Trinkets.lua`.

## Tests

```sh
luajit tests/run_tests.lua
```

LuaJIT speaks Lua 5.1, the same dialect as WoW. The suite covers hand evaluation, scoring and
trinket order, storms, the whole run flow and shop, and checks that a saved run has no shared
tables or functions. It also plays 300 full runs with a greedy player. Then it loads every file in
the TOC into a WoW API stub and drives a real flight through the events: takeoff, card clicks, a
played hand, the shop, selling, a loss and a new run. The stub runs a simulated clock at 30 frames
a second, so every animation plays to the end in the tests. They check that each card ends up face
up in its place, that no frame is left over from a played or discarded card, and that the score
counts up to the real total. A whole leg is also played at fast and instant speed. The fire tests
check the heat thresholds, that an emitter burns out and hides itself after it is stopped, and
that a hand lights the fire on the beat that crosses the target and not before.

The stub checks the addon's own logic and wiring, not Blizzard's widgets, so a change to the window
still needs a look in game.

CI runs them on every push and pull request (`.github/workflows/tests.yml`).

## Releasing

`.github/workflows/release.yml` cuts a release whenever a pull request is merged into `main`, or by hand
from the Actions tab (Release, Run workflow, with a patch, minor or major bump). It runs the tests, tags
the next `v*` version and runs [BigWigs' packager](https://github.com/BigWigsMods/packager), which writes
the version into the toc in place of `@project-version@`, zips the addon and publishes a GitHub release
with a changelog built from the commits.

The addon sits one folder down, in `FlightDeck/`, so `.pkgmeta` packages the repository as `FlightDeck`
and moves that folder's files up to the top of it. The zip holds one `FlightDeck/` folder with the toc,
the Lua, `Media/`, README, LICENSE and CREDITS, and leaves out `tests/` and `tools/`.

The same run uploads to CurseForge once two things are set up:

1. The project's ID in `FlightDeck/FlightDeck.toc` as `## X-Curse-Project-ID: <id>` (shown on the
   project's page on CurseForge, under About Project).
2. A CurseForge API token (CurseForge account settings, API Tokens) saved as the repository secret
   `CF_API_KEY`: `gh secret set CF_API_KEY -R kirbycope/wow-flight-deck`.

Without them the release still goes to GitHub and the CurseForge step is skipped.

## Licence

MIT, see [LICENSE](LICENSE). Credits are in [CREDITS.md](CREDITS.md).
