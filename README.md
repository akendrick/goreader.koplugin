# GOReader (beta) for KOReader

**A Go (weiqi / baduk) plugin for KOReader, built for e-ink readers. Version 0.2.8-beta.**

> **BETA WARNING.** This is beta software. It is tested on a Kobo Elipsa 2E and a Kobo Forma and on a desktop test set, and on
> nothing else. Expect rough edges, and keep a copy of your saved games (the `.goreader` and `GOReader` folders) before you
> update. It changes how KOReader opens Go books (see *Go books* below); **Settings > Use GOReader for all Go Books** turns that off.
> Please report problems at https://github.com/akendrick/goreader.koplugin/issues.

Mainly a Go playing and recording app, with online play on OGS and an interactive Go book reader.
Written and tested on a Kobo Forma; other KOReader devices may work but are untested.

## What it does

A home screen of tiles (open it from KOReader's main menu, first entry: **GOReader**):

* **Play**
  * **SGF editor**: record a game being played on a real board, saved after every move.
  * **vs Player**: two people play face to face on the reader (Black's controls upside-down at the top).
  * **vs Computer**: play GNU Go (9x9, 13x13, 19x19, handicap, 10 levels).
* **OGS** (online-go.com)
  * **Play**: sign in, see your games, find a game (quick match), play with a CONFIRM MOVE step, pass, resign, undo, count, one-tap chat messages.
  * **Watch**: browse and watch live games (19x19 first), with chat.
  * **Chat**: read a chat room.
* **Saved games**: thumbnails of your games (about move 40, players and result), with a review screen: variations, comments, your own notes. On the Elipsa each game shows marks (AI review, lines played out, commented game, pro game, your own tags); press and hold for the details and the tags; filter by tag from the funnel icon; tick several games and delete them together; sort by player, AI review, played out or a tag.
  On the Kobo Elipsa 2E: up to 30 games a page (six across, five down), the players' names over each board with the final score under it, sorting (recently
  added, analysed games first, game date, name, most moves), a compact list, and swipes to turn pages. **Receive games** (Settings > More) takes
  games sent from a phone with the LocalSend plugin. The Elipsa calls this page KIFU.
* **Go books**: interactive diagrams in Go books (see below), shown as a grid of covers.
* **Try moves** (Dragon Go Server on the Kobo Elipsa 2E): play out as many lines as you like before choosing your move.
  A tall bar goes back to your move. The lines are lettered (A, B, C) and shown as a tree you can zoom (pinch) and move (two
  fingers); a box for each line chooses it. Their stones on the board are grey so they cannot be mistaken for the game's. A game
  waiting for the opponent can be played out too, to think ahead. The lines are always saved, in the game's own file under Saved games.
* **Settings**: Wi-Fi networks, screen refresh, button pause, keep awake, quick messages, optional features.

Optional features, off until switched on in **Settings > Optional features**:
**Dragon Go Server** (your games, play with a confirm step) and the **Joseki dictionary** (experimental beta).

## Online pages on the Kobo Elipsa 2E

The Dragon Go Server and OGS pages have a Wi-Fi switch at the top and their own menu in the corner, with **GOReader →** for the
main menu. Home leaves for KOReader's main page.

* **Dragon Go Server:** your current games, with a bar above them when there are messages (invitations, game results, private
  messages). Read, reply, accept or decline, mark as read and delete; board diagrams in messages are drawn. The menu has Mail,
  Past games (view, or save to KIFU) and Add game (open games you can join).
* **OGS:** your running games as boards; the menu has Find a game, Watch, Chat, Past games and Sign in or out.

If games will not load, **Settings > More > Connection test** says what is wrong with the network and keeps the report in
`.goreader/network-report.txt`.

## ZenOS

With [ZenOS](https://github.com/xZenLabs/zen-os) installed, GOReader offers a **GOReader** widget for ZenOS's Home page: turn
it on under **Zen Settings > Home > Widgets**. It shows GOReader's home tiles in a row; a tap opens one and leaving it comes
back to ZenOS. Choose what is on it under GOReader's **Settings > ZenOS widget** (shown when ZenOS is installed). GOReader also puts two icons (a Go board, a book with stones) in KOReader's `icons` folder for ZenOS's navbar
and launcher buttons.

## Go books

Tap a diagram in a Go book from gobooks.com and it becomes interactive: step through, play the moves,
answer the quizzes. Books are found anywhere in the library by what is inside them. An original EPUB is
turned into a prepared copy the first time you open it (your original is never changed); the first open
takes a while and later opens are quick. In a book, tap the top-right corner, or open the menu, to leave it.

Open a Go book from KOReader's file browser, its history or ZenOS and it opens here, with its diagrams live: there is no folder
to copy books into, and nothing is moved. Prepared copies are kept in a hidden folder (`.goreader/books`). The Go books page lists
what GOReader has found. If a scan finds none, it says which folders it looked in and how many EPUB files it saw in each.
Settings > Use GOReader for all Go Books turns the automatic opening off.
On a large screen (Kobo Elipsa 2E), a Go book open in GOReader shows GOReader's menu icon in a corner of each page; a tap on it opens the menu over the page. Settings > Go book corner chooses the corner or turns it off. With it on, each book you open is checked once by looking inside it for Go diagrams, and a Go book gets a prepared copy the first time, so those first opens can take longer (the answer is remembered; game files are not scanned).

## Install

1. Download the zip from the latest release (or this repository) and copy the **`goreader.koplugin`** folder to
   `koreader/plugins/` on your device.
2. Restart KOReader. **GOReader** is the first entry in the main menu.

On a Kobo the folder is `/mnt/onboard/.adds/koreader/plugins/goreader.koplugin`.

GOReader keeps its files in a hidden folder, `.goreader/` on the reader (`/mnt/onboard/.goreader` on a Kobo): saved
games, prepared books, settings, the engine. KOReader and the Kobo do not list it, and a KOReader update does not
touch it. Saved passwords are kept separately, in a hidden file in KOReader's settings folder.
To add games over USB, copy `.sgf` files into the visible `GOReader/import` folder (GOReader creates it); they are
moved into your saved games the next time you open Saved games. An older `GOReader/` folder from a previous version
is moved into the hidden folder automatically.

### Optional extras

* **GNU Go** for *vs Computer*: put an ARM build of the `gnugo` program at `.goreader/bin/gnugo`.
* **Kogo's Joseki Dictionary** for the joseki screen: put `kjd.sgf` at `.goreader/joseki/kjd.sgf`. It is not
  included here; check its terms of use.

## Status

Beta. It works on the author's device, but plenty is new: expect rough edges. Please report problems with the
KOReader log (`crash.log`) if something fails.

Not included yet: Go problems (tsumego, shelved) and other languages.

## License

GOReader is free software under the **GNU Affero General Public License v3.0** (see [LICENSE](LICENSE)),
the same license as KOReader. Copyright (C) 2026 akendrick.

Kogo's Joseki Dictionary and GNU Go are separate works with their own terms and are not part of this repository.

## For developers

See [DEVELOPMENT.md](DEVELOPMENT.md). The code is pure Lua (LuaJIT-compatible) with the game logic separate from
the KOReader screens, and is covered by a test suite that runs without a device.
