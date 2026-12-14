# GOReader: developer notes

The plugin: a UI-independent core (`core/`, `engine/`, `services/`: plain Lua, 5.1 / LuaJIT compatible, tested on a desktop)
and the KOReader screens (`ui/`, `app/`, `book/`). `main.lua` is the entry point; `icons/` holds the pictures used outside it.

## Layout

```
goreader/
  core/
    sgf.lua        parse / write / tree; turn detection incl. handicap and PL
    rules.lua      legality, ko / superko, captures, undo, handicap, scoring
    game.lua       a game in progress: rules + SGF kept in step, save / load
    tryout.lua     trying moves from a game: lettered lines, back to the start, marks
    sgflines.lua   tried lines inside a game's SGF: keep them, strip them, read them back
    session.lua    play-vs-computer controller (turns, pass, resign, undo, scoring)
    problems.lua   Go problems from SGF; right/wrong, hint, solution
    joseki.lua     joseki dictionary navigation in any corner, sandbox
    analysis.lua   AI review data in the SGF (GA/GV), mistakes, suggestions
    ogsgame.lua    an OGS game: gamedata/move/clock/phase -> Game, clocks, result
    ogsplay.lua    play or watch one OGS game: stage/confirm moves, resync, chat
    chat.lua       game and room chat store: cleaning, mute, rate limit
    room.lua       one OGS chat room: roster, topic, throttled redraws
  engine/
    gtp.lua        GTP scripts, response parsing, one-shot process runner
    engines.lua    Pachi, GNU Go and generic adapters (same interface)
    remote.lua     KataGo over https via server/katago_broker.py
  services/
    storage.lua    library outside the plugin folder, atomic writes, import
    settings.lua   validated settings, separate token storage
    library.lua    list / sort / filter / page saved games (9 per page)
    json.lua       dependency-free JSON
    dgs.lua        Dragon Go Server client (HTTP transport injected)
    websocket.lua  RFC 6455 client in pure Lua (socket injected)
    ogs.lua        OGS realtime protocol (frames, ids, ping, per-game events)
    paths.lua      where files are: /mnt/onboard on a Kobo, else KOReader's home folder
  ui/              screens: game screen, grids, tiles, icon strips, diagram view, ZenOS widget
  app/             one module per part of the menu (DGS, OGS, saved games, notes, ...), and zen.lua (ZenOS)
  book/            Go books: finding, preparing, covers
```

Outside the plugin: `server/` (KataGo broker, Python), `tools/` (engine
matches, annotate), `OGS_RESEARCH.md`, `GOREADER_PLAN.md`.

Require as `require("goreader.core.game")` etc. Coordinates everywhere:
`col 1..N` left to right, `row 1..N` top to bottom, colours `"B"` / `"W"`.

## On the reader

GOReader opens from KOReader's main menu (first entry) and shows a 4x4 grid of tiles. Play
(SGF editor, vs Player, vs Computer), OGS (Play, Watch, Chat), Dragon Go Server, Saved games,
Go books, Joseki and Settings. Every exit goes up one level.

On a Kobo Elipsa 2E a larger layout is used (`app/device_profile.lua`): icon strips, Settings, Wi-Fi and LocalSend ("Receive
games") in the home header, Go Notes, up to 30 saved games a page, and in a Dragon Go Server game a bottom row of start, back,
replay the last 5, pass or resign, chat, forward and latest. With ZenOS installed there is a widget for its Home page
(**Settings > ZenOS widget** chooses what is on it).

In an OGS game, **Replay** (watchers and finished games; **More** while playing) steps through the moves
from the beginning, or the last 20 or 10 moves, with Pause/Play, Back, Next and Live; **Save** writes the game to
Saved games to play out variations later. In a Dragon Go Server game, **Chat** shows earlier comments and sends a
message with your next move or as a private message; **+** on the DGS list shows open games to join.

**Try moves** (Kobo Elipsa 2E; DGS): choose a point, then **PLAY OUT**. That move becomes line **A**. **MY MOVE** goes back to
the position you are deciding from, and your next first move is line **B**, and so on. The tree under the board shows every line;
tap a move to go there. **! ?** marks a move; **CHOOSE A** takes that line's first move back to the game, where it still has to be
confirmed (nothing is sent from Try moves). **More** holds pass, note, line name, save as SGF and delete all. Stones that are not
part of the game are **grey** on the board, here and when you step into a variation in Saved games (the tree itself is black and white). The lines last until the game moves on,
or for good with **Auto-save variations** (below). The Forma keeps its earlier play-out board.

Settings (second-level tiles; values in `GOReader/settings.json`):

* **Wi-Fi** opens the network list.
* **Auto-save variations** (`tryout.autosave`, off by default; the Elipsa): every line tried in Try moves is written into the
  game's own file in Saved games (`dgs-<opponent>-<id>.sgf`, one file a game). New lines are added to it, new downloads of the
  game keep them, deleted lines stay deleted, and after a restart their letters are back on the board. A tried move that is then
  really played becomes the game's move. In the file a tried move carries the private SGF property `GRP` (its line's letter:
  `GRL`); other programs show it as an ordinary variation.
* **ZenOS widget** (`zen.hidden`; only with ZenOS installed): which home tiles GOReader's widget on ZenOS's Home shows.
* **Saved games** choices are in the View pop-up on that page: order (`library.sort`), games a page (`library.per_page`, 1 to
  30) and rows in the list (`library.list_per_page`, 12 to 30), on the Elipsa.
* **Screen refresh** (`view.ogs_refresh_every`, 0-100, default 10): OGS games refresh only what
  changed on a move, with a full flashing refresh every N moves (1 = every move, 0 = never).
* **Button pause** (`view.ogs_button_pause`, off or 0.5-5 s, default 1): in a live OGS game the
  buttons are ignored from CONFIRM MOVE until the server returns the move, and this long after.
  Reload always works.
* **Keep awake** (`ogs.keep_awake`, default on): while a live OGS game is open the reader does not go
  to sleep (so Wi-Fi stays connected); it signals activity once a minute and sleeps as usual after you leave.
* **Quick messages** (`ogs.quick_replies`): the one-tap OGS chat messages; create, edit, delete,
  or go back to the standard set.
* **Forget sign-ins**: removes the saved Dragon Go Server and OGS names and passwords. They are kept in a hidden
  file in KOReader's settings folder, not in the GOReader folder.
* **Connection test**: a step-by-step report of reaching OGS.

Files live in a hidden folder, `/mnt/onboard/.goreader` (not listed by KOReader or the Kobo): `games/` (saved games,
including Dragon Go Server games as `dgs-<opponent>-<id>.sgf`), `books/` (prepared Go books), `joseki/kjd.sgf`,
`problems/`, `bin/gnugo`, `settings.json`, `dgs-index.json`, `booklist.json`, `bookcache.json`. The saved passwords are
in KOReader's settings folder (`goreader_secrets.json`). Games to import are dropped in the visible
`/mnt/onboard/GOReader/import` folder. An older `/mnt/onboard/GOReader` folder is moved into the hidden one at start-up.

## Using it

```lua
local Game    = require("goreader.core.game")
local Engines = require("goreader.engine.engines")
local Storage = require("goreader.services.storage")

local game   = Game.new{ size = 9, handicap = 0, black = "You", white = "Pachi" }
local engine = Engines.pachi{ level = 5, path = "/mnt/onboard/GOReader/bin/pachi" }

local ok, why = game:play(5, 5)                 -- human move; false + reason if illegal
local m = engine:genmove(game:position(), game:to_move())
if m.kind == "move" then game:play(m.col, m.row)
elseif m.kind == "pass" then game:pass()
else game:resign() end

local dead  = engine:dead_stones(game:position())   -- at the end
local score = game:finish(dead)                      -- writes RE into the SGF
Storage.new():save_game(game:to_sgf(), "You vs Pachi 2026-10-15")
```

`Game:undo(n)`, `Game:resign(color)`, `Game.from_sgf(text)` (replays the main
line through the rules and reports `move N: reason` for an illegal move).

## Engine interface

Any engine (local process, remote KataGo, OGS) only has to provide:

| method | returns |
|---|---|
| `genmove(position, color)` | `{kind="move",col,row}` / `{kind="pass"}` / `{kind="resign"}` or `nil, err` |
| `dead_stones(position)` | list of `{col,row}` or `nil, err` |
| `final_score(position)` | `{winner, text}` or `nil, err` |
| `describe()` | label for the UI |

`position` is `Game:position()`: `{size, komi, setup={B,W}, moves, to_move}`.

Local engines run in one-shot mode: a fresh process per request is fed a
complete GTP script (`gtp.lua`), so there are no long-lived pipes to hang.

## Strength

Calibration (`tools/calibrate.sh`, results in `tools/out/summary.txt`), 9x9
against GNU Go level 10: GNU Go 1/3/5/7 score 25/38/38/48 %. Pachi at its
500-playout minimum already scores 92 %, and more playouts do not change that,
so Pachi cannot be made weaker by playouts alone. For a 9 kyu the default
opponent is GNU Go; Pachi is the strong option. Device speed (playouts per
second on the Forma) is still unmeasured. `Engines.PACHI_PLAYOUTS` stays a
placeholder until then.

## Tests

```
lua tests/run.lua          # from the repository root; 397 tests
python3 server/test_broker.py      # broker
bash tools/selftest_annotate.sh    # broker + annotate tool end to end
```

`tests/fake_engine.lua` is a tiny GTP engine used to test the process path
without Pachi installed.

## Known data issues found while building this

* `gobook.koplugin/sgf/9x9-beginner.sgf` has coordinates outside a 9x9 board
  (move 34 onward); GoBook silently ignored them. GOReader reports it.
* `gobook.koplugin/sgf/ear-reddening-1846.sgf` is inconsistent at move 215
  (a move on a point holding a live stone); a hand-typed record.
* All 15 real DGS games in `~/Downloads` (3,174 moves) replay cleanly.
