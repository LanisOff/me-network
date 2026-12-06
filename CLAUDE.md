# Notes for AI agents

- **Language:** everything that ends up on GitHub is English (code, comments, log messages, locale, commits, PRs,
  issues, docs). Chat with the maintainer may be in German.
- Read `CONTRIBUTING.md` and the layout table in `README.md` first. Player guide: `docs/AE2.md`; design record:
  `docs/ME-REWORK.md`; data-stage API for other mods: `docs/API.md`.
- This mod was part of Gregtorio Continued (https://github.com/Rykon00/Gregtorio) until its issue #83 (its
  `docs/SPLIT.md`). Issue numbers in the code and the docs from before 0.1.0 are Gregtorio's. **Never rename** a
  prototype, a storage key (`fork_me_*`, `fork_ae2`) or a remote interface (`gregtorio-me-*`): saves and Gregtorio
  find them by name, and the hand-over of a Gregtorio save copies the tables as they are.
- Prototypes: `data.lua` (guard against Gregtorio before 0.5.0), `prototypes/api.lua` (`ME_NETWORK`: `add_item`,
  `add_recipe`, `add_technology` for this mod; `replace_recipe`, `remove_recipe`, `set_technology`,
  `make_molecular_assembler` for other mods), `network.lua`, `autocrafting.lua`, `fluids.lua`. Recipes and technologies
  here are the standalone ones (vanilla items, vanilla science); Gregtorio replaces them in its
  `prototypes/120-fork-me-network-compat.lua`. A new item or recipe is added with `ME_NETWORK.add_item` /
  `add_recipe` so it is listed in `ME_NETWORK.recipes`; tell Gregtorio's maintainer (its compat file gives it the GT
  recipe). Numbers reach the runtime through the mod-data `fork-me-network`, `fork-me-autocraft`, `fork-me-fluids`.
- Since issue #385 a network can span surfaces: an ME Quantum Bridge link (and since #384 an ME Wireless Link's, on one surface) is a graph edge between two members anywhere
  (`N.set_qlink`, `s.qlink`; since #559 the links of a frequency are a group whose edges are `N.set_wlinks`, `s.wlinks`); code that looks for members by position (the cable router, the wireless range, a grid of
  tiles) must keep to one surface, code that walks a network's members must not assume one.
- Factorissimo 3 (`scripts/fork-me-factorissimo.lua`, the optional mod `factorissimo-2-notnotmelon`): an ME Cable on each
  tile of a factory port is linked by a factory port link (`N.set_flink` / `N.unset_flink`, `s.flink` = unit -> { partner unit =
  the side of the cable picture's arm }; a graph edge through `add_edge` / `remove_edge` like the wireless links', and
  handled wherever `s.wlinks` is; a cable may have several). The ports come from Factorissimo's remote interface (guarded), the records are
  in `storage.fork_me_factorissimo`, and what no event tells (a factory picked up, put down, run or not) is looked at in
  the network's slow step (`N.slow_hooks`): a queue and a few ports in turn, each with a budget per step, never a walk
  over the factories. Test:
  `devcheck.py runtime --with-mod factorissimo-2-notnotmelon --mods-from DIR` (`runtimemod/factorissimo.lua`, skipped
  without the mod; `runtimemod/flink.lua` tests the link without it). `scripts/fork-me-network.lua` is at Lua's limit of
  200 local variables in its main chunk: add a function to `M`, not a new `local`.
- Settings paste: the game raises `on_entity_settings_pasted` only for a pair its prototypes allow, so a block with a
  paste handler in `scripts/` has its row in `prototypes/paste.lua` (targets, `allow_copy_paste`; issue #519), and
  `devcheck check` fails without it. The runtime tests call the handlers directly and never see a missing row. A block the
  game cannot paste for a player (an energy interface with `gui_mode = "none"` says "Not operable": the ME Quantum Bridge
  and the ME Wireless Link, issue #527) is in `KEYS` instead, without `allow_copy_paste`, and the mod's own copy and paste
  keys paste it (`scripts/fork-me-paste-keys.lua`).
- Runtime: `control.lua` registers the build, clone, settings paste, blueprint (also `on_pre_build`: a blueprint pasted
  over blocks that stand there, `scripts/fork-me-pasteover.lua`, issue #383), removal (with an event filter) and
  rotation events of all modules (the graph first on build, last on removal), `on_init` (first the hand-over of a
  Gregtorio save, `scripts/fork-me-handover.lua`, then the terminal's init: state and graph) and
  `on_configuration_changed` (technology effects reset when this mod changed, the graph rebuild, the migrations of
  old Gregtorio networks, the old fluid blocks becoming the unified ones (`scripts/fork-me-unify.lua`, issue #3), the
  modules). The modules use the storage API of `fork-me-network.lua`, never a logistic
  network. Ticks: `on_nth_tick` 60 (terminal step: the network's slow step, drive lights, sweep, the refresh of open
  windows) and one `on_tick` handler in control.lua (issue #5, `scripts/fork-me-schedule.lua`): every interface and
  bus, storage bus (item and fluid side), level maintainer and circuit interface is due at a tick of its own (a queue
  per kind, `rec.due`, a backlog for what does not fit; the ME IO Port has a queue of its own, issue #386, and so has the ME Logistic Storage Bus, issue #506: a visit reads a whole logistic network, and the ME P2P input tunnel that carries on its own, issue #633), crafting jobs are stepped one per tick (each at most every 20
  ticks), one provider rescan every 2 ticks. The budgets and the bus speed are runtime-global map settings
  (`settings.lua`, read through `Sched.setting`): visits per tick (interfaces and buses 16, storage buses 8 per side, IO ports 2,
  maintainers 4), circuit interface updates per second (10), crafting jobs per tick (1), bus speed (256 items, 4000
  fluid per second, times the ticks since the last visit), idle limits (300 and 120 ticks). Never base anything on
  measured time; a new periodic task gets a queue and a budget, not a step of its own. The command `/me-stats` (`scripts/fork-me-stats.lua`,
  issue #38 part 3) prints the scheduler's counters of the last minute and a network's blocks by state: a new queue is added to its `QUEUES` table and
  to the locale (`[me-stats]`). Blocks waiting for a key wake
  through `N.wait_for` / `N.wait_below` (in `storage`, per network); what is derived from the state only (the lookups
  of the storage engine) is kept outside `storage`. Processing patterns catch their
  outputs through the network's insert functions (`N.on_arrival`, no tick). A storage bus is an external cell of the
  storage engine (`N.ext_*`), with an item side and a fluid side (`scripts/fork-me-fluid-storagebus.lua`). Since issue
  #3 the ME Interface, the import, export and storage bus handle items and fluids; the ME Fluid Interface and the ME
  Fluid Import / Export / Storage Bus are hidden prototypes that `scripts/fork-me-unify.lua` replaces (keep them while
  saves may hold them). Since issue #628 the ME Import, Export and
  Storage Bus and the ME Pattern Provider are display panels that take circuit wires (the interface a container with a circuit
  connector); their old simple entities are hidden as `<name>-legacy` (the one approved exception to "never rename a
  prototype": the old ones were renamed by `migrations/me-network-wired-hosts.json`, the wired ones kept the names), and
  `scripts/fork-me-wired.lua` replaces them, moving their state to the new unit number through each module's `M.rekey`. A new
  table keyed by the unit number of a bus or provider needs its line in that module's `rekey`. The entity types the buses work with are in `scripts/fork-me-targets.lua`. The terminal module registers every GUI event and hands it to `fork-me-gui.lua`
  (`dispatch`: actions by the `fork_me_act` tag; the block windows are in `fork-me-windows.lua`).
- Parametrised blueprints (issue #781, `scripts/fork-me-mirror.lua`): the game replaces blueprint parameters only in an
  entity's own engine fields, never in tags, and tells scripts nothing. So an item, fluid or amount of a block's settings
  that a player may want as a parameter is mirrored into such a field of the blueprint entity (`KINDS`: display panel
  records for the buses, an inactive section for the constant combinators) and read back before the build handlers run
  (`mirror.resolve` in `control.lua`, also for ghosts and on `on_blueprint_settings_pasted`). A new block with filters or
  amounts in its tag gets its row in `KINDS` when its prototype has a field for it; the mirror is never left on a block in
  the world. The dialog is the client's: the runtime test (`params.lua`) does the replacement by hand on the blueprint.
- The hand-over (`scripts/fork-me-handover.lua`): the table list and the fingerprint function must stay equal to
  Gregtorio's `scripts/fork-me-handover.lua`. A new storage table that a Gregtorio save could hold cannot appear any
  more (Gregtorio no longer has ME code), so the list is fixed.
- **Space Exploration** (issue #703, `docs/API.md` "Space Exploration"): `prototypes/compat/space-exploration-early.lua`
  (always with it: the technologies out of its procedural pass, every entity allowed in space; a new technology is covered
  through `ME_NETWORK.technologies`, a new entity through its name `me-...` or its item; issue #711: the ME Space Molecular
  Assembler is made there too, a second name of `ME_NETWORK.make_molecular_assembler` and the same runtime kind "assembler") and
  `prototypes/compat/space-exploration.lua` (recipes and tiers, the startup setting). A block that holds items in script
  storage (cells, patterns, cards, slot inventories) needs a `M.on_moved(source, destination)` in its module and its place
  in `move.hooks` of `control.lua` (`scripts/fork-me-move.lua`: a clone whose source a script destroys in the same tick is a
  move, Space Exploration's spaceships), or a flight spills what it holds; a table that names a block by its unit number and must survive a move (a job's
  owner, a link to a job) is carried in that `on_moved` too (issue #704: `M.carry_links` of `fork-me-autocraft.lua` for the
  jobs' side); `devcheck.py se` tests it (and `devcheck.py launch`, issue #706, with a real launch and landing through Space
  Exploration's own functions on a headless server, pinned to its version 0.7.64) and
  `check --base-only --with-mod space-exploration` the data stage (also with `--with-mod Krastorio2`); the general suite
  runs with it as well (`all --with-mod space-exploration`, issue #705).
- A surface is named for the player through `N.place.name(surface)` and a map marker of a message through
  `N.place.gps(position, surface)` (`scripts/fork-me-place.lua`, issue #713: Space Exploration's zone names), never through
  `surface.name` in a caption or a message. A call of another mod's remote interface is always guarded: the mod active, the
  interface and the function there, `pcall`, the answer checked.
- **Test every change** with the headless harness: `python tools/devcheck/devcheck.py setup` once, then
  `python tools/devcheck/devcheck.py all` (vanilla with Space Age and quality) and, for anything Gregtorio could
  notice, `all --with-gregtorio <Gregtorio checkout>`. A third-party mod is loaded with `--with-mod NAME` (issue #591:
  the mod and its required dependencies from the mod portal or `--mods-from DIR`, the maintainer's
  `%APPDATA%\Factorio\mods`): the Krastorio 2 compatibility (issue #598) runs `all --with-mod Krastorio2` and
  `check --base-only --with-mod Krastorio2` as well, and `all --with-mod Krastorio2-spaced-out` (issue #596, with Space Age). `runtime` also saves the test map at tick 500 through a headless
  server (RCON on a free port of 127.0.0.1 per run, issue #612) and checks that the schedule after the load is the unbroken run's: anything that
  decides when a block is visited must live in `storage`. Both must end with `RESULT: OK`; `check --base-only` checks
  without Space Age; `migrate --from-ref v0.6.0` (every kind of block, loaded without `on_configuration_changed` while
  the version number is the same; `--bump` with it) loads a save of an older version with the working copy (for changes to
  saved state or to prototypes that saves hold). `all` ends with `migrate` from `v0.5.11` (issue #777: a save with the old
  drive items in the network, chests, on the ground and a belt; every one must become an ME Drive with its cells, with
  `--with-gregtorio` loaded with Gregtorio added). **Save migrations are never removed** (CONTRIBUTING.md, "Save
  migrations stay"): the hidden old prototypes, `scripts/fork-me-legacy-drives.lua`, the files in `migrations/` and that
  test stay, and the cut-off 0.5.0 (issue #146; a save from before it is refused) is not raised. Since issue #487
  the mod is for Factorio 2.1 (`FACTORIO_VERSION` in `devcheck.py`): a version up to 0.5.5 is for 2.0, so its save is made
  in an unpacked Factorio 2.0 (`migrate --from-ref v0.5.5 --old-factorio DIR`) and `bench --check <2.0 ref>` takes
  `--ref-factorio DIR`; the helper mods run in both (`benchmod/compat.lua`). `check` fails for a prototype key Factorio
  removed (`checkmod/removed-keys.lua`, `tools/devcheck/removed_keys.py`). The runtime tests (`tools/devcheck/runtimemod/control.lua`) name a few Gregtorio machines and
  recipes; without Gregtorio its `data.lua` adds stand-ins with the same names and numbers. See
  `tools/devcheck/README.md`. A change to the runtime's cost (the storage engine, the I/O, autocrafting, the step
  budgets) runs `devcheck.py bench` (script time per tick, throughput, latencies and the service quality of every kind of block
  from the scheduler's counters at 100 to 50 000 endpoints and at the maintainer's size (`--sizes base`, issue #51), `--idle`, `--networks`, `--long`, the build burst, the planner
  scene, `--reference` for inserters and robots, `--profile 1000,5000` for where the time goes) and puts its numbers
  before and after into `docs/PERFORMANCE.md`, measured in turns (`bench --check <ref>` fails a number that is worse
  than the measured noise; the busy interval is only reported, since issue #38 a block is visited when the buffer on
  its other side needs it). A chain of long runs goes into a second work folder (`ME_DEVCHECK_WORK`), never into the
  one a quick test uses.
- Every referenced `__me-network__/...` file must exist (headless Factorio does not load graphics, the real game
  crashes on missing files); `devcheck check` lists missing ones and names missing in `locale/en`.
- **Changelog:** every change to the game adds its player-facing lines to the topmost section of `changelog.txt` (the
  next version, no `Date:` line yet). Do not change `version` in `info.json` or `ae2-textures/info.json` and do not
  add a `Date:`; that is the release pull request into `upstream/release`. The texture mod's version is its own: a
  release attaches and uploads its zip only when `ae2-textures/` changed since the last release tag, and then its
  version must be unused (`tools/release_textures.py`, issue #243). So any change under `ae2-textures/`, even to its
  `README.md`, means a new texture version at the next release.
- **Applied Energistics 2 as a reference:** a checkout of AE2 (https://github.com/AppliedEnergistics/Applied-Energistics-2)
  may lie next to this one (`..\Applied-Energistics-2` on the maintainer's machine). It is read-only: never a worktree,
  never the target of a junction, nothing of it is committed here except what `tools/import_ae2_textures.py` copies
  into `ae2-textures/graphics/` (below); if it is missing, say so in your report and go on.
  Its code is LGPL-3.0 (its API MIT), which GPLv3 can take in. Read it when a design question is open (the storage
  lists, the crafting calculation, the tick management); when a function here is a port of AE2's, say so in a comment
  at the function (`ported from Applied Energistics 2, <its path>, LGPL-3.0, (c) AlgorithmX2 et al.`) and name the file
  in the "License" section of `README.md`. Its textures, models and sounds are CC BY-NC-SA 3.0 (issues #235, #239,
  `docs/LICENSES.md`), so they live in a **second mod**: `ae2-textures/` is ME Network - AE2 Textures
  (`me-network-ae2-textures`, CC BY-NC-SA 3.0, nothing in it is GPL), with its own `info.json`, version, changelog,
  license and manifest; it depends on me-network and replaces sprites by prototype name (`ae2-textures/overrides.lua`,
  applied by its `data-final-fixes.lua`). me-network requires it (issue #325: `~ me-network-ae2-textures` in its `info.json`, a
  dependency without a load order; its code never names it), and Gregtorio, which depends on me-network only, gets it
  through that; the devcheck runs load an empty stand-in of it, the proof run a copy of the real one. AE2 graphics enter this repository **only** through
  `tools/import_ae2_textures.py` into `ae2-textures/graphics/`, with its manifest row (repository, source path, commit,
  SHA-256, author, license, changed); the one exception is the texture mod's `ae2-textures/thumbnail.png` (issue #500:
  AE2-Unofficial's mod logo scaled to 144 x 144, manifest file `thumbnail.png`, the only row whose source may be the
  logo instead of a texture). They are **never in the me-network zip** (`tools/build.py` builds two zips and
  fails when one holds the other's files or license), never traced, never merged into one image with graphics of
  another origin (the texture mod replaces one file or layer of a sprite at a time; a sprite that needs a GT part and
  an AE2 part keeps the GT part as a layer of its own), never given to `tools/gen_ae2_sprites.py` (it stays AE2-free:
  GPLv3/LGPL graphics) and never taken from anything else than an AE2 checkout;
  `..\Applied-Energistics-2-Unofficial`'s textures are the same authors' work under the same license, and the manifest
  records which checkout and commit a file came from. A change to a file there stays in the folder and is recorded with
  `--mark-changed`; a contribution touching `ae2-textures/` is CC BY-NC-SA 3.0 and adds its lines to
  `ae2-textures/changelog.txt`. To make a sprite of me-network replaceable, keep its file name stable (or split it
  into layers); never rename a prototype for it. `devcheck check` fails on an image without a row, a row without an
  image, anything else in the folder, an AE2 file's bytes anywhere else (also in the Gregtorio checkout with
  `--with-gregtorio`) and a zip that breaks the split, and loads the texture mod next to me-network once (a
  throw-away copy with stand-in overrides that must apply). AE2 is Java on Minecraft, so a port is written anew for Lua
  and the Factorio API, tested and measured like any other change; "AE2 does it this way" is no reason by itself, the number is.
  Next to it on that machine, read-only in the same way: `..\Applied-Energistics-2-Unofficial` (GTNewHorizons' fork of
  AE2, the one GT New Horizons plays; where it differs from AE2 and Gregtorio is concerned, it is the one to follow;
  read its own license notes before porting from it), `..\GT5-Unofficial` (what `--gt` takes) and
  `..\GT-New-Horizons-Modpack` (the pack's configs and scripts).
- Graphics: `tools/gen_ae2_sprites.py` (`--gt <GT5-Unofficial checkout>` for everything; `--fluids`, `--r1`,
  `--patterns` and the other switches for parts, see its docstring); it makes the GPLv3/LGPL graphics and never reads
  AE2 graphics. AE2 graphics: `tools/import_ae2_textures.py` into `ae2-textures/graphics/` only (the rule above, and the
  thumbnail); a script that transforms them reads only from `ae2-textures/graphics/` and `ae2-textures/thumbnail.png`
  and writes only into them. The 17 icons of `graphics/icons/` are drawn by
  `--own-icons` (issue #238); until 0.5.2 they were taken over from the original Gregtorio 0.1.9 and looked like AE2's
  art. Never bring those old files back or make anything from them: `devcheck check` fails on a file under `graphics/` or
  `thumbnail.png` with a hash of `tools/upstream-icon-hashes.tsv` (`tools/upstream_icons.py`).
- **Issues and the board:** every open issue of this repository and of its sister repository is on the project board
  "Gregtorio Continued Backlog" (https://github.com/users/Rykon00/projects/1). The board only follows the issue state: a
  closed issue moves to Done and is archived a day later; nothing else moves a card. So the pull request that finishes an
  issue has `Closes #N` in its **description** (a number in the title or "Refs" does not close it); with several pull
  requests for one issue the last one closes it and the others say `Refs #N`. Work that is left over goes into a new
  issue, named in the pull request, so the old one can close. When you start on an issue, set its status on the board to
  "In Progress" if `gh project` works for you (`gh project item-list 1 --owner Rykon00`, then `gh project item-edit`; the
  token needs the scope `project`); if it does not, say so in your report and go on. An issue the maintainer has to do or
  test in the game himself is titled `[Task-Ingame]`, not `[Task]`.
- **Close what is handled:** an issue is closed as soon as it is handled, never left for later, because an open issue
  is a card in Todo that says work is waiting. Whoever handles it closes it, with a comment that names the pull request
  or the reason:
  - work done by a pull request into `main`: `Closes #N` in its description (the rule above);
  - a **release**: the release pull request goes into `upstream/release`, where a closing keyword in the description
    closes nothing. Put `Closes #N` for the release issue into the **message of the release commit** (it reaches `main`
    through the workflow's fast-forward), and after the release check that the issue is closed; close it by hand if
    not;
  - a `[Task-Ingame]` issue: when the maintainer says he tested it (in the chat or in the issue), close it; what he
    found goes into new issues first;
  - an issue that was superseded, became pointless or turned out wrong: close it as "not planned" with the reason and
    the issue that replaces it.
  Before you report, list the open issues (`gh issue list`) and close or name every one your work touched.
- **Local sessions on the maintainer's Windows machine:** `C:\00_Repositories\me-network` is linked into the Factorio mods
  folder, so never switch branches or edit files there. Work in **one** worktree next to it
  (`git worktree add ..\me-network-<topic> -b <branch> origin/main`). Do not add more worktrees to compare versions: use
  `git show <ref>:<path>`, `git diff <ref>` or `devcheck.py ... --from-ref <ref>`; a second checkout that cannot be
  avoided is yours to remove as well. A `.devcheck` may hold junctions (to the Steam install's `data` folder, to the
  mod checkouts): `git worktree remove`, `rm -r` and PowerShell's `Remove-Item -Recurse` follow junctions on Windows
  and empty what they point to. So when your pull request is open, clean up in this order and say so in your report:
  remove every junction under `.devcheck` with `cmd /c rmdir <junction>`, then run `git worktree remove <path>` from
  the linked clone. The branch stays on GitHub; follow-up work makes a new worktree from it.
