# ME Network

An ME storage network for Factorio 2.1 (its releases up to 0.5.5 are for 2.0), inspired by Applied Energistics 2: ME blocks joined by cables, storage cells
in drives that keep their contents, a terminal as the hub, interfaces and buses for items and fluids, storage buses on
chests and tanks,
autocrafting with encoded patterns and crafting CPUs, level maintainers, and fluids. On the mod portal:
[ME Network](https://mods.factorio.com/mod/me-network) (`me-network`).

**Discord:** questions, help and release news in the [Gregtorio & ME Network server](https://discord.gg/bfkwAanSD8), shared with
[Gregtorio Continued](https://github.com/Rykon00/Gregtorio).

It was made in [Gregtorio Continued](https://github.com/Rykon00/Gregtorio) (issues #68, #38, #80) and became a mod of
its own in Gregtorio issue #83. On its own it uses vanilla recipes and technologies; Gregtorio Continued depends on it
and puts it on its GregTech tiers (its `prototypes/120-fork-me-network-compat.lua`, through the API below). Issue
numbers in the code and in `docs/` before 0.1.0 are Gregtorio's.

The player guide is `docs/AE2.md`, the design record `docs/ME-REWORK.md`, the data-stage API for other mods
`docs/API.md`, the measured cost at megabase size `docs/PERFORMANCE.md`. The licenses of every part: `docs/LICENSES.md`. The design note of the wireless terminal (issue #153, built by issues #205 to #211) is `docs/ME-WIRELESS.md`.

**Old saves:** since 0.5.1 a save is converted only from ME Network 0.5.0 on (issue #146). A save of an older version
(ME Network 0.1.0 to 0.3.x, or Gregtorio Continued 0.4.x and older) is refused with a message when it loads; load it
once with ME Network 0.5.0, save it, then update (`docs/AE2.md`, "Old saves"). A save of 0.5.0 or later loads with
every later version: **save migrations are never removed** (issue #777, `CONTRIBUTING.md`).

## Layout

The repository root is the mod itself. The folder `ae2-textures/` is a second mod, ME Network - AE2 Textures
(`me-network-ae2-textures`, CC BY-NC-SA 3.0, issue #239), built into a zip of its own, which ME Network requires
(issue #325); see "License".

| Path | Contents |
|---|---|
| `data.lua` | refuses to load next to Gregtorio Continued before 0.5.0 (which contains this network itself), then loads the prototypes |
| `prototypes/api.lua` | the data-stage API `ME_NETWORK` (`docs/API.md`): items, recipes and technologies of this mod, replacing and removing recipes, setting technologies, the molecular assembler |
| `prototypes/network.lua` | cable and underground cable, controller, drive, storage components and cells (items with tags), housing, ME chest (issue #229: one cell, its own terminal and power), ME IO Port (issue #386), ME Quantum Bridge (issue #385: an electric energy interface of its own, technology `me-quantum-bridge`), ME Wireless Link (issue #384, technology `me-wireless-link`), interface, import, export and storage bus, terminal, the hidden old drive items, mod-data `fork-me-network`, technologies `me-network`, `me-storage-64k`, `me-storage-256k` |
| `prototypes/autocrafting.lua` | pattern provider, pattern terminal, interface terminal (issue #336), blank and encoded pattern, molecular assembler, the crafting blocks of the multiblock crafting CPUs (issue #6), level maintainer, circuit interface, toggle buses and level emitter (issue #355), mod-data `fork-me-autocraft`, technologies `me-autocrafting`, `me-level-emitter` (issue #679), `me-automation`, `me-co-processing`, `me-quantum-crafting` |
| `prototypes/fluids.lua` | fluid cells, the ME Interface's fluid sides, the hidden old fluid drive items, mod-data `fork-me-fluids`, technologies `me-fluid-storage`, `me-fluid-storage-256k` |
| `prototypes/wired.lua`, `prototypes/connector.lua` | issue #628: the blocks that take circuit wires themselves (the buses and the pattern provider are display panels; the old simple entities stay hidden as `<name>-legacy`, `migrations/me-network-wired-hosts.json` renames them in saves); the old hidden circuit connector of issue #412, kept for saves and blueprints |
| `prototypes/paste.lua` | issue #519: the settings paste of every block, one table: which block pastes onto which (`additional_pastable_entities`, `allow_copy_paste`) and the module of its handler in `scripts/`; `data.lua` applies it, `devcheck check` compares it with the final prototypes and the handlers. Issue #527: the blocks the game cannot paste for a player (`KEYS`: the ME Quantum Bridge and the ME Wireless Link) and the custom inputs of the mod's copy and paste keys (`INPUTS`) |
| `data-final-fixes.lua` | removes the recipes (also another mod's) that make an item this mod no longer makes (`ME_NETWORK.removed`); unlocks a crafting block recipe that no technology unlocks any more (issue #6); lets every crafting machine paste its settings onto the ME Interface, the import, export and storage bus (`additional_pastable_entities`, the targets in `prototypes/paste.lua`) |
| `settings.lua` | the map settings: the scheduler's budgets, the bus speed and the idle limits (issue #5, `docs/PERFORMANCE.md`) |
| `control.lua` | the event registrations of every module, the one `on_tick` handler (the scheduler), `on_init` (with the hand-over from Gregtorio) and `on_configuration_changed` (saves before 0.5.0 refused, graph rebuild, modules) |
| `scripts/fork-me-network.lua` | the core: cable graph, networks and their controller, storage cells and the storage API, the drive, partitions and priorities, external cells (storage buses), the cable router; remote interface `gregtorio-me-network` |
| `scripts/fork-me-schedule.lua` | the scheduler: queues of due units, budgets per tick, intervals, idle limits, the settings (issue #5) |
| `scripts/fork-me-stats.lua` | the command `/me-stats`: members, block states, the scheduler's counters of the last minute (issue #38, part 3) |
| `scripts/fork-me-io.lua` | ME Interface (items, and fluids through its four sides) and import/export buses (items and fluids), their scheduled visits; `gregtorio-me-io` |
| `scripts/fork-me-connector.lua`, `scripts/fork-me-wired.lua` | the circuit condition of the buses, the ME Interface and the pattern provider on their own wires (issues #412, #628: the checks, the condition, old connectors handing over), their logistic network condition (issue #639) and the export and import bus's filters from the circuit (issue #780: the check that compares the wires' signals with the last set); the old buses and providers of a save or a blueprint replaced by the wired ones, their state moved to the new unit numbers (`M.rekey` of the modules) |
| `scripts/fork-me-targets.lua` | what a bus works with: the entity types and inventories of the import, export and storage bus, the tile in front, fluid boxes |
| `prototypes/cards.lua` | the upgrade cards (issue #17) and where they go (mod-data `fork-me-network` `cards`: the card slots and limits of each block, `N.card_rules()`), the ME Cell Workbench, technology `me-upgrade-cards` |
| `scripts/fork-me-workbench.lua` | the ME Cell Workbench (issue #17, part 3): one storage cell, its partition and its card slots in a script inventory, the copy mode; no network member; `gregtorio-me-workbench` |
| `scripts/fork-me-cardslots.lua` | the card slots of a block (a script inventory the window shows, the clicks, blueprints, mining): the storage bus's and, since issue #110, the import and export bus's |
| `scripts/fork-me-storagebus.lua`, `scripts/fork-me-fluid-storagebus.lua` | the storage bus: its item side (a chest, logistic chest or cargo wagon) and its fluid side (a tank's fluid segment) as network storage; `gregtorio-me-storagebus`, `gregtorio-me-fluid-storagebus` (the old remote, on the storage bus) |
| `scripts/fork-me-logistic-storagebus.lua` | issue #506: the ME Logistic Storage Bus, a vanilla logistic network as network storage (the storage bus's record and window, its own visits, claims and engine calls); issue #530: the ME-owned logistic chests it leaves alone (`owned_source`, `owned_changed`); through `gregtorio-me-storagebus` |
| `scripts/fork-me-logistic-interface.lua` | issue #531: the ME Logistic Interface, three hidden logistic chests on its tile (offer, request, accept), the loop guard per logistic network, its queue and budget; its window is in `scripts/fork-me-windows.lua`; `gregtorio-me-logistic-interface` |
| `scripts/fork-me-qbridge.lua` | the ME Quantum Bridge (issue #385) and the ME Wireless Link (issue #384: same surface, a range, a drain growing with the distance): frequencies, the pairs and their power (checked in the network's slow step); a link is a graph edge of `scripts/fork-me-network.lua` (`set_qlink`, `storage.fork_me_net.qlink`) between two members on any surface; `gregtorio-me-qbridge` |
| `scripts/fork-me-factorissimo.lua` | the ME Cable through a factory port of Factorissimo 3 (the optional mod `factorissimo-2-notnotmelon`): the ports are asked from its remote interface `factorissimo`, the two cables of a port are linked by a factory port link of `scripts/fork-me-network.lua` (`set_flink`, `unset_flink`, `storage.fork_me_net.flink`; a cable may have several), the ports are kept in `storage.fork_me_factorissimo` and looked at when a cable is built, when a factory building is built or removed, and from a queue and in turn in the slow step, each with a budget; `me-network-factorissimo` |
| `scripts/fork-me-ioport.lua` | the ME IO Port (issue #386): a cell emptied into the network or filled from it, its cell and card slots, its queue and budget in the scheduler; `gregtorio-me-ioport` |
| `scripts/fork-me-mirror.lua` | parametrised blueprints (issue #781): the filters and thresholds of the buses, the level emitters and the circuit interface are mirrored into the block's own engine field of a blueprint (display panel records, an inactive combinator section), where the game replaces parameters, and read back into the tags when the block or its ghost is built; `gregtorio-me-mirror` |
| `scripts/fork-me-pasteover.lua` | a blueprint or copy pasted over ME blocks that stand there already: they take the settings of its tags before the paste (`on_pre_build`, issue #383); `gregtorio-me-pasteover` |
| `scripts/fork-me-cableshape.lua` | the shape of ME Cable from blueprints (issue #670): the cables under a paste take their shape from the graph again on the next tick, cable ghosts show the shape they will have when built (a queue shaped on the next tick, their neighbours on every change); `storage.fork_me_cableshape`, `gregtorio-me-cableshape` |
| `scripts/fork-me-highlight.lua` | the network highlighted while a player hovers a member (issue #699): a walk through the graph from it, at most 200 steps a tick, draws the cables within 64 x 40 tiles as purple lines (one per straight run) and the underground cables with the pipe-to-ground's visualization, for that player only; `storage.fork_me_highlight`, `gregtorio-me-highlight` |
| `scripts/fork-me-place.lua` | what a surface is called in windows and messages (issue #713): Space Exploration's zone name through its remote interface (guarded, kept per surface for 600 ticks in `storage`), a spaceship's display name, else the surface's name; `N.place.name(surface)`, `N.place.gps(position, surface)` |
| `scripts/fork-me-move.lua` | blocks another mod moves and surfaces that go (issue #703, Space Exploration): a clone whose source a script destroys in the same tick is a move, and each module's `M.on_moved` hands what the block holds to the clone (cells, patterns, cards, slot inventories) before the source leaves; a crafting job that runs then is carried to the CPU at the new place with its machine leases and the links of the blocks that asked for it (issue #704: `M.on_moved`, `M.carry_links`, `M.on_machine_cloned` and `M.after_move` of `fork-me-autocraft.lua`, the last at the start of the next tick); the members of a surface that is deleted or cleared leave first; the remote interface `me-network-space-exploration` (Space Exploration's question before it deletes a zone's surface) |
| `prototypes/compat/` | the compatibility files this mod carries itself: `krastorio2.lua` (issue #598), `space-exploration-early.lua` (from `data.lua`: its procedural technology pass, building in space) and `space-exploration.lua` (from `data-updates.lua`: recipes and science tiers, issue #703), `common.lua` (the stand-in swaps both use) |
| `scripts/fork-me-bpturn.lua` | settings per side that live in a tag turn with a rotated or flipped blueprint (issue #790: the fluid sides of the ME Interface, a container the game moves but cannot turn): `on_pre_build` remembers the placement per player and tick (`storage.fork_me_bpturn`), the build events of that tick turn the tags of the block or its ghost through `turners` (`fork_io.turn_interface_tags`), and `fork-me-pasteover.lua` uses the same table for a paste over a standing block; a ghost under the paste turns in `on_blueprint_settings_pasted` (issue #795); `gregtorio-me-bpturn` |
| `scripts/fork-me-undo.lua` | undo (Ctrl+Z) of a removed ME block keeps its settings (issue #796): the tags a blueprint of the block would carry (`tags_of`, the blueprint hooks asked for one entity) are taken when a player mines or marks it and set on the `removed-entity` action of the player's undo stack a tick later, when the record exists (`storage.fork_me_undo`); the game puts them on the ghost; `gregtorio-me-undo` |
| `scripts/fork-me-cableturn.lua` | turned blueprints over ME blocks whose direction does not show (issues #673, #674: ME Cable, the drive and the others of `AGNOSTIC_KINDS` / `AGNOSTIC_NAMES`): while a blueprint with such a block is held, those blocks and their ghosts around the player take the direction they will land with (counted per blueprint item from the rotate and flip keys), so the game does not refuse the paste; new blueprints store them as north; `storage.fork_me_cableturn`, `gregtorio-me-cableturn` |
| `scripts/fork-me-cabledrag.lua` | ME Cable dragged across an obstacle becomes a pair of ME Underground Cables, like belts (on_pre_build's `created_by_moving`, a gap between two cables of one drag); undo and redo of such a drag are the game's own (issue #830): the ends are created for the dragging player (`player` and `undo_index` of `create_entity`) and so are actions of his undo item, and the pair is made at his next build (or 30 ticks later), because destroying a drag's newest entity makes the game start a new undo item; a blueprint placed with super-force over a cable line is bridged the same way (issue #831): the cables the paste marks are collected in its tick (`on_pre_build` with `build_mode` superforced, `on_marked_for_deconstruction`) and on the next tick each straight run between two standing cables gets an underground pair for the robots (`M.bridge_marked`: the end cable marked, a ghost of the end over it, both added to the paste's undo item); `storage.fork_me_cabledrag`, `gregtorio-me-cabledrag` |
| `scripts/fork-me-p2p.lua` | issue #629: the ME P2P Tunnels (items, fluids): frequencies (one input, any outputs, `storage.fork_me_p2p`), the outputs that carry (in the input's network, derived on change), the machines a pattern provider reaches through them (`fork-me-autocraft.lua`, `EXT.tunnel_views`); settings paste, memory card, blueprints, clones; issue #633: tunnels on their own (a hidden chest or tank on an input's tile, the queue `p2p`); `gregtorio-me-p2p` |
| `scripts/fork-me-ghostwin.lua`, `scripts/fork-me-standin.lua` | issue #659: the ME window of a ghost: a stand-in of the block on the hidden surface `me-network-ghost-staging`, built from the ghost's tags and written back into them by the blueprint hooks (`storage.fork_me_ghostwin`); the frequency blocks skip stand-ins (`fork-me-standin.lua`); `gregtorio-me-ghostwin` |
| `scripts/fork-me-memorycard.lua` | issue #561: the ME Memory Card (a selection tool): select copies an ME block's blueprint tags onto the card (`storage.fork_me_memcard`, per item number), alt-select pastes them onto every block of that name through the paste-over path (a provider's patterns through #558's fill order); `gregtorio-me-memorycard` |
| `scripts/fork-me-paste-keys.lua` | issue #527: settings paste of the blocks of `prototypes/paste.lua`'s `KEYS` by the mod's copy and paste keys (custom inputs linked to the game's controls): the copied block per player, the source's paste handler called as the game's event calls it; `gregtorio-me-paste-keys` |
| `scripts/fork-me-recipe-paste.lua` | a crafting machine's recipe pasted onto an ME Interface, import, export or storage bus (issue #12); `gregtorio-me-recipe-paste` |
| `scripts/fork-me-terminal.lua`, `fork-me-gui.lua`, `fork-me-windows.lua` | the terminal (hub window), the shared GUI and the windows of every block (issue #639: with the circuit and logistic network panel right of the window); `gregtorio-me-terminal`, `gregtorio-me-gui` |
| `scripts/fork-me-patternterm.lua` | the ME Pattern Terminal (issue #130): the pattern editor window and the block's blank and output slots; `gregtorio-me-pattern-terminal` |
| `scripts/fork-me-monitor.lua` | the ME Storage, Conversion and Throughput Monitor (issue #353): the resource and amount drawn on their face (a queue with a budget in the autocrafting step), their window, the conversion monitor's store and take, the throughput rate |
| `scripts/fork-me-ifaceterm.lua` | the ME Interface Terminal (issue #336): the window that lists the network's pattern providers and ME Interfaces (search, machine filter, pages; patterns in and out, rename, locate, open a block's window through it); `gregtorio-me-interface-terminal` |
| `prototypes/wireless.lua`, `scripts/fork-me-wireless.lua` | the wireless terminal (issues #153, #205 to #211): ME Wireless Access Point and Wireless Boosters, the Wireless ME Terminal item and its hotkey, the ME Charger, the equipment module; the wireless window is the terminal's (or the pattern terminal's) with the access point as its entity; mod-data `fork-me-network` `wireless`, technology `me-wireless`; `gregtorio-me-wireless` |
| `scripts/fork-me-picker.lua` | the mod's own item and fluid picker (groups, search, qualities, green check; issue #94), used by the ME Cell Workbench |
| `scripts/fork-me-names.lua` | the names of items and fluids in each player's language (requested from the client a few per tick), so the search of the picker and the terminal finds an item by the name it shows (issue #295) |
| `scripts/fork-me-autocraft.lua`, `fork-me-patterns.lua` | providers with encoded patterns, planner (with the bytes of a job), jobs, the multiblock CPUs (groups of crafting blocks kept up to date on build and removal), the pattern items; `gregtorio-me-autocraft` |
| `scripts/fork-me-circuit.lua` | level maintainer and circuit interface; `gregtorio-me-circuit` |
| `scripts/fork-me-toggle.lua` | ME Toggle Bus and ME Inverted Toggle Bus: the checks of their condition (issue #355); `gregtorio-me-toggle` |
| `scripts/fork-me-emitter.lua` | ME Level Emitter, its window (issue #355); `gregtorio-me-emitter` |
| `scripts/fork-me-fluids.lua` | the fluid calls of the other modules; `gregtorio-me-fluids` |
| `scripts/fork-me-handover.lua` | takes the ME state of a Gregtorio Continued save once (Gregtorio issue #83) |
| `graphics/` | sprites, icons and technology icons (`tools/gen_ae2_sprites.py`), GPLv3/LGPL-3.0; `graphics/item-group/me-network.png` is the icon of the tab "ME Network" (issue #474: a copy of the ME Controller's icon until a drawn one replaces it, #475) |
| `ae2-textures/` | the second mod, `me-network-ae2-textures` (issue #239), CC BY-NC-SA 3.0, nothing of it is GPL: its `info.json` (depends on `me-network`), `overrides.lua` (which sprites of this mod it replaces, by prototype name) and `data-final-fixes.lua` (sets them, one file or layer at a time), locale, changelog, license file, `README.md`, `MANIFEST.tsv` and in `graphics/` the AE2-derived images; never in the me-network zip (`ae2-textures/README.md`, `docs/LICENSES.md`) |
| `locale/en/me-network.cfg` | English names and texts |
| `tools/devcheck/` | headless test harness: static checks and the runtime tests, on vanilla and with Gregtorio, and the benchmark (`bench`, `docs/PERFORMANCE.md`) (`tools/devcheck/README.md`) |
| `tools/build.py` | builds `dist/me-network_<version>.zip` (without `ae2-textures/`) and `dist/me-network-ae2-textures_<version>.zip` (`ae2-textures/` alone) and fails when a zip breaks the license split (`--portal` for the mod portal, `--install` into the mods folder) |
| `tools/release_textures.py`, `tools/portal_upload.sh` | the release workflow's texture mod version check (is `ae2-textures/` new since the last release tag, and its version unused; a texture-only release under the tag `me-network-ae2-textures-vX.Y.Z`, issue #245) and its mod portal upload of each zip to its own page (issue #243) |
| `.discord/server.yml` | this mod's category on the Discord server (channels, forum tags), applied by `.github/workflows/discord.yml` with the tool of https://github.com/Rykon00/gregtorio-me-network_discord-bot; a pull request that only changes `.discord/` is merged and applied automatically |
| `tools/dev_link.py` | links the repository into the Factorio mods folder, and `ae2-textures/` as `me-network-ae2-textures`, both without a version in the link name so a version bump keeps them valid (issue #328; an old `me-network-ae2-textures_<version>` link is replaced; `--no-textures` leaves it out) |
| `tools/check_syntax.py` | Lua syntax check (`--loaded`: only the files the mod loads) |
| `tools/gen_ae2_sprites.py` | the sprites and icons (GT5-Unofficial casings, screens, circuit boards, memory chips and GUI signs + Pillow) |
| `tools/upstream_icons.py`, `tools/upstream-icon-hashes.tsv` | the hashes of the 17 icons taken over from Gregtorio 0.1.9 until 0.5.2 and the guard that `devcheck check` runs: no file under `graphics/` and not `thumbnail.png` may have one (issue #238) |
| `tools/import_ae2_textures.py`, `tools/ae2_manifest.py` | the only way AE2 graphics get into `ae2-textures/graphics/` and the texture mod's `thumbnail.png` (copied from an AE2 checkout, recorded in the manifest; issue #500 the thumbnail from AE2-Unofficial's logo), and the guard of the texture mod that `devcheck check` runs |
| `tools/ae2_blocks.py` | makes the texture mod's block pictures, working strips and cube icons from AE2 block faces in `ae2-textures/graphics/` (issue #260, look B of #236), recorded with `--mark-changed`; reads and writes only that folder |
| `tools/scale_ae2_icons.py` | scales the AE2 item icons in `ae2-textures/graphics/` from 16 px to the size of the icon they replace (nearest neighbour, recorded with `--mark-changed`; issue #247), after swapping some colours of the icons that stand in for items AE2-Unofficial lacks (fluid cells #250, interface capacity card #251), and the texture mod's thumbnail from 640 to 144 px (issue #500); reads and writes only that folder and the thumbnail |

The names (`fork-me-*.lua`, the storage keys `fork_me_*`, the remote interfaces `gregtorio-me-*`, every prototype
name) are kept from Gregtorio Continued: saves find their entities and items by name, the state of a Gregtorio save is
taken over without conversion, and other mods and the tests call the interfaces by these names.

## With Gregtorio Continued

Gregtorio Continued 0.5.0 and later depends on this mod. A save of an older Gregtorio with an ME network is taken over
when it is loaded with both mods: cells with their items and fluids, patterns, running jobs, maintainers and every
setting (`scripts/fork-me-handover.lua`). Loading this mod next to Gregtorio Continued before 0.5.0 is refused with a
message (both would run the same network).

## Workflow

```bash
python tools/dev_link.py                        # once: the working copy (and the texture mod) is loaded by Factorio
python tools/devcheck/devcheck.py setup         # once (see tools/devcheck/README.md)
python tools/devcheck/devcheck.py all           # before every pull request: RESULT: OK
python tools/devcheck/devcheck.py all --with-gregtorio ../Gregtorio
python tools/devcheck/devcheck.py migrate --from-ref v0.5.11  # a save of an older version (changes to saved state)
python tools/devcheck/devcheck.py bench         # script time, throughput and latencies at 100, 1000 and 5000 endpoints
```

Releases: `CONTRIBUTING.md`.

## License

This repository holds two mods with two licenses (issue #239; every origin is listed in `docs/LICENSES.md`):

| Mod | Folder | License | Contents |
|---|---|---|---|
| **ME Network** (`me-network`) | the repository root, without `ae2-textures/` | **GPLv3** (`LICENSE`), like Gregtorio Continued, where this network was made; its GT5-Unofficial graphics **LGPL-3.0** | the code, the locale, the graphics, the docs and the tools |
| **ME Network - AE2 Textures** (`me-network-ae2-textures`) | `ae2-textures/` | **CC BY-NC-SA 3.0** (`ae2-textures/LICENSE-CC-BY-NC-SA-3.0.txt`), nothing of it GPL | graphics taken from Applied Energistics 2 (© AlgorithmX2 et al., in today's AE2 also © 2020 Ridanisaurus Rid), with their attribution and manifest, and the code that puts them in place: [`ae2-textures/README.md`](ae2-textures/README.md) |

The two are built into two zips (`tools/build.py`), and no zip contains both licenses; each has its own page on the mod
portal ([me-network](https://mods.factorio.com/mod/me-network),
[me-network-ae2-textures](https://mods.factorio.com/mod/me-network-ae2-textures)), and the release workflow uploads
each zip to its own page only, the texture mod's when its version is new (issue #243). **me-network requires the texture mod**
(issue #325): its `info.json` has `~ me-network-ae2-textures`, a dependency without a load order (the texture mod
depends on me-network and loads after it, so an optional or ordered one would be a cycle); its code never names it.
The texture mod replaces sprites by prototype name. Gregtorio Continued depends on me-network and gets the texture
mod through it.

What CC BY-NC-SA 3.0 means for the texture mod, in short:

- **BY:** every image in it names its author, its source, the license and whether it was changed (`MANIFEST.tsv`).
- **NC:** it may not be used commercially, by us or by anyone who takes it; me-network itself has no NC part.
- **SA:** a changed version of a file in it stays CC BY-NC-SA 3.0.
- Origins are never mixed in one image: the texture mod replaces one file or layer of a sprite at a time.

The graphics of me-network are generated by `tools/gen_ae2_sprites.py` from
[GT5-Unofficial](https://github.com/GTNewHorizons/GT5-Unofficial) by GTNewHorizons (LGPL-3.0: machine casings and
screens; for the upgrade cards its circuit boards, circuits, an SMD chip and the signs of its machine GUI buttons; for
the storage components its circuit boards and memory chips) and shapes drawn with Pillow; the ME cable, the drive's cell
bays, the bus plates and arrows and the ME Cell Workbench are drawn by the script or derived from those sprites, and
`thumbnail.png` is put together from them (a drive and a terminal). The script never reads AE2 graphics. The texture
mod holds no graphics yet: which sprites it replaces by AE2's is decided per asset group (issue #236).

As far as the maintainer knows, me-network uses no graphics of the original Gregtorio and none of Applied Energistics 2. Older
releases (0.1.0 to 0.5.2) contain 17 icons in `graphics/icons/` that were taken over from the original Gregtorio 0.1.9
by Damien Reave and look like Applied Energistics 2's art; issue #238 replaced them by icons the script draws, and
`devcheck.py check` fails on a file with the bytes of one of them (`tools/upstream-icon-hashes.tsv`).

The network follows the design of [Applied Energistics 2](https://github.com/AppliedEnergistics/Applied-Energistics-2)
(code LGPL-3.0, © 2013 - 2020 AlgorithmX2 et al.). Its rules and ideas are written anew here for Factorio; where a
function is a port of AE2's code, a comment at the function names the source. Files with ported code:
`scripts/fork-me-emitter.lua` (issue #443: how the advanced level emitter joins its rows, from GTNewHorizons'
[Applied-Energistics-2-Unofficial](https://github.com/GTNewHorizons/Applied-Energistics-2-Unofficial),
`src/main/java/appeng/parts/automation/PartAdvancedLevelEmitter.java`, LGPL-3.0, © 2013 - 2015 AlgorithmX2 et al.);
`scripts/fork-me-viewcells.lua` (issue #440: how the view cells' lists are joined, from the same checkout's
`src/main/java/appeng/util/prioitylist/MergedPriorityList.java`, LGPL-3.0, © 2013 - 2015 AlgorithmX2 et al.).
