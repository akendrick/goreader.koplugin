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
    library.lua    list / sort / filter / page saved games; the marks and details of a game
    gametags.lua   the tags of the saved games and Go books (game_tags.json, book_tags.json beside them)
    bookmeta.lua   the title and author the reader gave a Go book (book_meta.json)
    json.lua       dependency-free JSON
    dgs.lua        Dragon Go Server client (HTTP transport injected)
    websocket.lua  RFC 6455 client in pure Lua (socket injected)
    ogs.lua        OGS realtime protocol (frames, ids, ping, per-game events)
    paths.lua      where files are: /mnt/onboard on a Kobo, else KOReader's home folder
    netreport.lua  the network part of the Connection test: what is wrong between the reader and a server
    ogs_auth.lua   signing in to OGS; the overview, finished games and their SGF
  ui/              screens: game screen, grids, tiles, icon strips, diagram view, game trees (treegestures.lua: pinch and
                   two-finger drag), ZenOS widget
  app/             one module per part of the menu (DGS, OGS, saved games, notes, ...), and zen.lua (ZenOS)
  book/            Go books: finding, preparing, covers
```

Outside the plugin: `server/` (KataGo broker, Python), `tools/` (engine
matches, annotate), `OGS_RESEARCH.md`, `GOREADER_PLAN.md`.

Require as `require("goreader.core.game")` etc. Coordinates everywhere:
`col 1..N` left to right, `row 1..N` top to bottom, colours `"B"` / `"W"`.

## On the reader

GOReader opens from KOReader's main menu (first entry) and shows a grid of tiles. Play
(SGF editor, vs Player, vs Computer), OGS (Play, Watch, Chat), Dragon Go Server, Saved games (**KIFU** on the Elipsa),
Go books, Joseki and Settings. Every exit goes up one level.

On a Kobo Elipsa 2E a larger layout is used (`app/device_profile.lua`): icon strips, Settings and Wi-Fi in the home header, Go Notes, up to 30 saved games a page, and in a Dragon Go Server game a bottom row of start, back,
replay the last 5, pass or resign, chat, forward and latest. With ZenOS installed there is a widget for its Home page
(**Settings > ZenOS widget** chooses what is on it, and on the Handbook plugin's slim "GOReader + Handbook" strip, if installed).

**Section pages** (large layout; `ui/topbar.lua`, "Sections"). Dragon Go Server and OGS pages have a **Wi-Fi** icon in the top
strip (black on, light gray off; a tap switches it) and a corner menu of their own, with **GOReader →** for the main tiles and
Settings. **Home** on these pages leaves GOReader for KOReader's main page; Back still reaches GOReader's home. The frozen Forma
layout has no sections.

* **Dragon Go Server:** the page is your current games. Its menu has **Mail** (with a count), **Past games** (finished games, newest
  first; View, or Save to KIFU) and **Add game** (open games you can join: the DGS interface cannot post an offer or send an
  invitation).
* **OGS:** the OGS tile opens your running games as boards. Its menu has Find a game, Watch, Chat, Past games and Sign in/out.
  Signed out or offline, the page shows at once and asks only when tapped.

**DGS messages** (invitations, game results, private messages): while something is new or unanswered a black bar above the games
says what, and a tap opens the list. A message has Accept / Decline (invitations; each asks first), **Reply**, **Mark as read** (also
**Mark all as read**) and **Delete** (asks first). Board diagrams in messages (Sensei's Library `<igoban SL1>` blocks), territory
marks included, are drawn (`core/dgs_diagram.lua`, `ui/dgs_diagram.lua`).

In an OGS game, **Replay** (watchers and finished games; **More** while playing) steps through the moves
from the beginning, or the last 20 or 10 moves, with Pause/Play, Back, Next and Live; **Save** writes the game to
Saved games to play out variations later. In a Dragon Go Server game, **Chat** shows earlier comments and sends a
message with your next move or as a private message. Open games to join are **Add game** in the DGS menu (the Forma: **+** on the list).

**Try moves** (Kobo Elipsa 2E; DGS): choose a point, then **PLAY OUT**. That move becomes line **A**, and your next first move
is line **B**, and so on. The tree under the board shows every line; tap a move to go there. The tall black bar at the left of the
tree is the game's own position: every line comes out of it, and a tap on it goes back to it. Two fingers dragging on the tree move
it about; pinching zooms it (**More > Reset the tree view** puts it back). The bottom row is `<`, `>`, **! ?** (marks a move),
delete, then the word **CHOOSE:** and a big box for each line tried (A, B, C ...; the line you are in is filled): a tap on a box takes
that line's first move back to the game, where it still has to be confirmed (nothing is sent from Try moves). **More** holds pass,
note, line name, save as SGF and delete all. Stones that are not part of the game are **grey** on the board, here and when you step
into a variation in Saved games (the tree itself is black and white). Every line is saved at once in the game's own file under Saved games
(see below), added to what is already there. A game that is **waiting for the opponent** has **Play out** on its screen as well: the same
board for thinking ahead (their move, then your answers; the row says THINKING AHEAD and there is nothing to choose). If the
opponent then plays a move you tried, your answers to it are there as lines when it is your turn. The Forma keeps its earlier
play-out board.

**Go books open in GOReader from anywhere.** An interactive Go book opened from the file browser, ZenOS or the history is prepared the
first time (a copy is written next to the other prepared books; your original is never changed) and opens with its live diagrams. Books
that are not Go books, prepared copies, and anything opened with "Open with" are left alone. Settings > "Use GOReader for all Go Books" turns it off.

**Go book corner** (Elipsa): a Go book open in GOReader shows GOReader's menu icon (the small board with two stones) in one corner of each page (top right to begin with; Settings >
Go book corner picks another corner or turns it off). A tap on it opens GOReader's menu over the page (its last tile, Exit book, closes the book and returns to KOReader's main page): Play, OGS, Settings and the rest, without
closing the book. Not shown in other books.

**Go books** (Elipsa): the page of books shows upright covers (about 1 to 1.45), the title below each (two lines if it needs them),
then the author (if you gave one) and the file size, and a picture for each tag the book has (a star = favourite, a ribbon = to read,
an open book = reference, a label = your own). **Press and hold** on a book (on the page of covers or in the list) opens a window
over the page with the cover, everything about the file (author, publisher, language, date, ISBN, **the number of interactive
diagrams**, format, size in MB and bytes, whether GOReader has prepared it, how many copies are saved, file, folder, when it
changed, a few words of description), boxes for the tags (inverted when chosen; the plus box makes one of your own), and **Open**,
**Edit...**, **Delete**, **Close**. **Edit** is a second window with the title and author shown for the book (the book file is
not changed; "What the file says" puts them back). **Delete** asks which copy (or all) and asks again. The tags and the edits are
kept in `book_tags.json` and `book_meta.json` beside the books, under a name that is the same for a book and its prepared copy.

**The menu icon** (Elipsa, top right of a page) opens the tiles of the home screen, smaller, in a panel under the icon. Play, OGS
and Settings show their own tiles in the same panel, with a Back tile; a tap outside puts the panel away. Icons, buttons and text
on the Elipsa are sized by one number, `ui_dpi` in `goreader/app/device_profile.lua`.

**Game trees** (Elipsa): the full-screen variation tree of Saved games, Dragon Go Server and Play has the same size of move as Try
moves, and the same two-finger drag and pinch. The Forma's tree is as it was.

**Saved games** (Elipsa): each game carries marks along the bottom of its board: the light bulb with cog wheels (an AI review), a
thought bubble (lines played out in it), two speech bubbles (a **commented game** tag), a figure behind a board (a **pro game**
tag) and a label (a tag of your own). The page has one row of icons along the bottom. The **funnel** opens the tags in a pop-up just
above it (a picture and a name each, inverted when chosen): the page shows only the games that have any of the chosen marks, the
funnel has a frame while a filter is on, **Show all games** clears it and **New tag** makes a tag of your own. The **garbage can**
lets you delete from the same page: tap the boards to put a check mark on them, then **Delete selected games**; one question lists
the games before anything is removed, and **Cancel** or Back leaves them all alone. **Press and hold** on a game (in the page of
boards or in the list) opens a window over the page with the game's board, everything about it (players with ranks, result, date,
board, komi, moves, marks, file), a box for each tag and **New tag**, and large buttons: **Open**, **Delete**, **Close**.
The tags are kept in `game_tags.json` beside the games, never in them. The AI review box can be switched off (and on again) also on a
game an engine has analysed. **Copies:** a game saved more than once (same players, same moves from the start, also when one copy is a
game still going) gets a **Copies** mark (two sheets) and a **Copies (n)** button in its press-and-hold window. That opens the list
of copies, with the one to keep marked (the file Dragon Go Server keeps up to date, else the one that knows most): **Merge** brings
what the others know (comments, an engine's notes, tried lines, variations, tags) into it and deletes them; **Delete the others**
only deletes; **Choose another one to keep** changes which. Both ask first and cannot be undone. **View > Clean up copies** does it
for every such game at once. **Sort by > Same game together** and Copies behind the funnel show them side by side. The View pop-up has **Sort by** (recently added, player, AI
review first, played out first, a tag first, game date, name, most moves) and **Show only** (the same ticks, for the list).

Settings (second-level tiles; values in `.goreader/settings.json`). On the Elipsa they are on two pages: **Game play** (Board coordinates,
Board-side moves, Keep awake, Quick messages, Screen refresh, Button pause) and **More** (ZenOS widget, Forget sign-ins, Connection test, Use GOReader
for all Go Books, **Receive games** (LocalSend, with the plugin)), beside Wi-Fi, Optional features and Go book corner. A tap on an empty point of a KIFU
game asks "Log variations and play it out?"; Yes plays the move into the game's tree (also MORE > Play it out).

* **Wi-Fi** opens the network list.
* **Played-out lines are always saved** (there is no switch; it was Settings > Auto-save variations in 0.2.4-beta): every line tried in
  Try moves, also while a game is waiting for the opponent, is written into the game's own file in Saved games
  (`dgs-<opponent>-<id>.sgf`, one file a game). New lines are added to it, new downloads of the game keep them, deleted lines stay
  deleted, and after a restart their letters are back on the board. A tried move that is then really played becomes the game's move.
  In the file a tried move carries the private SGF property `GRP` (its line's letter: `GRL`); other programs show it as an
  ordinary variation.
* **ZenOS widget** (`zen.hidden`; only with ZenOS installed): which home tiles GOReader's widget on ZenOS's Home shows.
* **Saved games** choices are in the View pop-up on that page: order (`library.sort`: added, player, analysed, played, date, name,
  moves, or `tag:<name>`), what to show (a mark, until you choose all games), games a page (`library.per_page`, 1 to 30) and rows
  in the list (`library.list_per_page`, 12 to 30), on the Elipsa.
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
* **Connection test**: first the network (Wi-Fi, address, gateway, DNS servers, name lookups, a connection to a plain address, the
  DNS servers asked directly; if lookups fail the DNS settings are read again and tried once more), then, when names work, a
  step-by-step report of reaching OGS. Kept in `.goreader/network-report.txt`.

Files live in a hidden folder, `/mnt/onboard/.goreader` (not listed by KOReader or the Kobo): `games/` (saved games,
including Dragon Go Server games as `dgs-<opponent>-<id>.sgf`), `books/` (prepared Go books), `joseki/kjd.sgf`,
`problems/`, `bin/gnugo`, `settings.json`, `game_tags.json`, `dgs-index.json`, `booklist.json`, `bookcache.json`. The saved passwords are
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
lua tests/run.lua          # from the repository root; 1374 tests
bash tools/test_all_screens.sh   # the same on the stub, Forma and Elipsa screen sizes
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
