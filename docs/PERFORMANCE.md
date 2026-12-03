# Performance at megabase size (issue #5)

What the ME network costs and moves at size, measured with `python tools/devcheck/devcheck.py bench` (the scenes,
the counting and the profile: `tools/devcheck/README.md`). Every change that touches the runtime adds its numbers
here, before and after.

## Method

* **Scenes.** A synthetic base of N buses and interfaces on one ME network (N = 100, 1000, 5000), built by the
  benchmark mod `tools/devcheck/benchmod/`: import buses on chests (18 % of N), export buses into chests (12 %),
  assembling machines with an export bus on their input and an import bus on their output (10 %), import and export
  buses on tanks (8 % each), ME Interfaces with an item row, fed and emptied by inserters (20 %), ME Interfaces
  importing a tank and exporting into one (10 % each), capacity probes (1 % each: an import and an export bus on a
  warehouse of 800 slots and on a tank of 1 000 000 units, so their target never runs out); storage buses (N / 10, 70 %
  on chests, a fifth of them at priority -10, a tenth at 10 with filters, 30 % on tanks), pattern providers with a
  molecular assembler each (N / 25, 61 recipes, jobs for a quarter of them on quantum CPUs), level maintainers (N / 10,
  stocked), circuit interfaces (N / 50, half of them filtered with 5 keys), drives of 256k cells (N / 50, at least 8) about 70 %
  full (24 raw materials in millions, 855 other item types: every plain item in every quality) and fluid drives.
  At 5000: 19 586 network members, 1000 item cells, 200 fluid cells, 350 storage buses on chests and 150 on tanks,
  37 775 entities. (The first version of this page had a bias in the benchmark's random picks: every circuit
  interface was filtered. The numbers below are from the corrected scenes.)
* **Window.** Ticks 600 to 4200 (60 s). At tick 600 the sources are filled and the sinks emptied, then everything is
  counted; at 4200 it is counted again. The benchmark mod does nothing in between, so `scriptUpdate` of
  `--benchmark-verbose all` is the ME network's time (the two probe ticks and their neighbours are left out).
* **Conservation.** Every item and fluid in the world is counted at both probes (cells, chests, interfaces, machines
  with a craft in progress, inserter hands, job pools, tanks and fluid segments, items on the ground, robots); the
  difference must equal what the machines crafted. Every scene below passed (891 keys in the ME scenes).
* **Latencies** (after the window, ME scene): 20 storage bus chests spread over all of them get an item by script
  (no event, like an inserter): how long until the network counts it; 5 level maintainers lose 10 of their stock:
  how long until each starts a job, and from there until the job hands its first ingredients to a machine.
* **Runs.** Three runs per scene, the median is reported (per value). Headless Factorio 2.0.77 (Steam build) with
  Space Age and quality, on an Intel i7-8700K (6 cores, 12 threads, 3.7 GHz), 32 GB, Windows 10. Running at the same
  time: the Factorio game client (about 0.4 of a core), Spotify, Chrome, Discord, Steam and the Claude desktop app,
  for a while the Raspberry Pi Imager. The worst tick is noisy on this machine (the same scene and code: 74 to 515 ms
  in three runs); the count of ticks over 5 ms and the 99th percentile are steadier.
* **Profile.** One run of the 1000 and 5000 scenes with an instrumented copy of the mod (`bench --profile`): about
  60 functions timed with `LuaProfiler`, inclusive (callees included), single engine calls timed on the scene's
  entities, and the storage API called directly inside the mod. A timed function costs 0.9 to 1.5 µs more per call;
  the totals below include that.
* **Comparisons.** `bench --from-ref <tag>` runs the same scenes against an older version (`git archive`), `--set
  name=value` with other runtime settings (written into `mod-settings.dat` for the run).

## Baseline (0.2.0)

### Script time per tick (ms)

| Scene | N | Average | 99th percentile | Worst tick | Ticks over 5 ms (of 3595) | Lua garbage | Whole update | Save |
|---|---|---|---|---|---|---|---|---|
| ME | 100 | 0.709 | 13.8 | 27.1 | 180 | 0.055 | 0.99 | 1.0 MB |
| ME | 1000 | 0.834 | 16.6 | 46.4 | 215 | 0.066 | 1.19 | 1.3 MB |
| ME | 5000 | **2.675** | 44.8 | **95.0** | 357 | 0.112 | 3.39 | 2.4 MB |
| inserters | 5000 | 0.003 (entities: 0.348) | | | 0 | 0.042 | 0.56 | 1.2 MB |
| robots | 5000 (500 requesters) | 0.002 (entities 0.039, logistics 0.014) | | | 0 | 0.029 | 0.24 | 1.0 MB |

Every tick over 5 ms in the ME scenes is an I/O step (every 15th tick; at 5000 each takes 23 ms on average) or an
autocrafting step (every 20th tick: circuit interfaces, maintainers, jobs, provider rescans; 11 ms at 5000).

### Throughput (per second, over the window)

| | N = 100 | 1000 | 5000 |
|---|---|---|---|
| items, all buses and interfaces | 2082 | 5852 | 11 710 |
| items per endpoint | 20.0 | 5.85 | 2.34 |
| import bus on a chest, per bus | 48.4 | 6.15 | **1.23** |
| export bus into a chest, per bus | 49.5 | 6.14 | 1.23 |
| capacity probe (warehouse), per bus | 59.2 | 6.19 | 1.24 |
| fluid capacity probe (big tank), per bus | 925 | 95 | 19 |
| interface with inserters, per interface (in / out) | 9.0 / 9.0 | 10.0 / 8.2 | 6.9 / 2.5 |
| assembling machine with two buses (out / in) | 0.90 / 1.20 | 1.28 / 1.09 | 0.61 / 0.16 |
| provider machines, crafts | 1.2 | 17.1 | 282 |

* A bus moves 64 items or 1000 fluid units per visit, and all interfaces and buses share 24 visits per 15 ticks: one
  bus gets 59 items/s at N = 100, 6 at 1000 and 1.2 at 5000, exactly as the issue predicted. At 5000 the
  machines of the `pair` slots stand still most of the time, and the inserters of the interfaces wait.
* At N = 100 the sources of the import buses run dry and the sinks fill up within the window (their per-bus numbers
  are below the capacity probes). The fluid interfaces import a whole segment per visit (all 25 000 units of a
  tank at once): their throughput is the volume of the tank, not a rate.
* Native reference (the same counting, full research): **bulk inserter chest to chest 30.0 items/s, fast inserter
  10.0 items/s**, at every N (5000 inserters: 100 000 items/s for 0.35 ms of entity update per tick). Logistic robots
  (requester chests emptied by bulk inserters, providers 26 tiles away, 50 robots per roboport): 6.7 items/s per
  requester with 10 requesters and 50 robots, 0.75 with 500 requesters and 1250 robots (about 0.3 items/s per robot).

### Latencies (s, median / worst of the probes)

| | N = 100 | 1000 | 5000 | Target (5000) |
|---|---|---|---|---|
| storage bus sees a chest change | 0.27 / 0.27 | 1.27 / 2.27 | 5.52 / **10.8** | 2 |
| level maintainer starts a job | 1.02 / 1.68 | 4.35 / 7.68 | 25.0 / **41.7** | 5 |
| the job hands out its first ingredients | 0.33 / 0.33 | 0.33 / 0.67 | 1.00 / 1.33 | |

### Profile

Inclusive milliseconds per tick of the window (µs per call), the largest ones:

| Function | N = 1000 | N = 5000 |
|---|---|---|
| I/O step (`on_nth_tick(15)`) | 0.284 (4267 per step) | **1.508** (22 623 per step) |
| `can_insert_fluid` → `room_for` | 0.115 (671) | **0.899** (3181) |
| interface visit | 0.084 (132) | 0.765 (1195) |
| bus visit | 0.172 (179) | 0.712 (742) |
| `tank_to_network` (interface fluid import) | 0.025 (892) | 0.553 (3979) |
| fluid storage bus `room` (42 calls per tick at 5000) | 0.057 (11) | 0.431 (10) |
| `insert_key` | 0.053 (38) | 0.356 (170) |
| autocrafting step (`on_nth_tick(20)`) | 0.414 (8275 per step) | 0.569 (11 385 per step) |
| circuit interface update (`circuit_step`) | 0.347 (3469) | 0.450 (4501) |
| `network_signals` (the contents list of a circuit interface) | 0.275 (2750) | 0.342 (3422) |
| slow step (`on_nth_tick(60)`: lights, sweep) | 0.025 (1518) | 0.050 (3005) |
| provider rescans (`maintenance`, 8 per step) | 0.039 (776) | 0.036 (722) |

The storage API called directly (µs per call, 1000 / 5000): `count` 0.4 / 0.4; insert 10 and extract 10 of a raw
material 28 / 111; `can_insert` 1000 of it 484 / **2077**; of an item type the network does not hold 245 / 1301;
`can_insert_fluid` 452 / 2197; insert and extract 100 fluid 166 / 840.

Engine calls, µs per call (5000 scene): `get_contents` of a chest of 48 slots 0.3 to 0.9, of 800 slots 20 to 27;
`get_item_count` 0.5 to 0.6; `get_insertable_count` 0.6; `insert` + `remove` 1.3 to 1.5; `find_entities_filtered`
at a position 2 to 3; reading a stack and the checks of `M.storable` 1.9; a fluid box 0.5, its segment id 0.4, the
segment's contents 0.65 (0.64 to 0.74 for a segment of 200 pipes), `insert_fluid` + `remove_fluid` 1.5; writing a
combinator section: 59 µs for 100 signals, 268 for 400, 575 for 700, 935 for 1000 (about 1 µs per signal); a
`remote.call` 2.8. One update of a circuit interface without a filter: 5.4 to 9.5 ms, with 5 filters 1.3 to 1.4 ms.
Building one import bus into the network costs 5.6 ms at 1000 and **28 ms at 5000**, removing it 15 and **90 ms**,
the graph rebuild of `on_configuration_changed` 148 and **807 ms**.

What follows from it:

* **The storage engine is most of the time at 5000, and it is Lua, not engine calls.** `room_for`
  (`can_insert`, `can_insert_fluid`) walks every cell and every storage bus of the network for every call and adds up
  their room: 1350 cells and buses at 5000, 2 to 3 ms per call, linear in the network's size. Of that, 0.43 ms per
  tick are the `room` calls of the 150 fluid storage buses (engine reads of their segments), the rest is Lua
  (`cell_room` per cell). `insert_key` takes the general path as soon as the network has a storage bus or a
  partition (every real network): three passes over every cell of each priority. `extract_key` builds and sorts the
  list of the cells holding the key on every call (a raw material sits in 27 cells at 5000).
* **The engine calls of a visit are cheap** (a bus visit needs 5 to 15 of them, 0.3 to 3 µs each); a visit is
  expensive only through the storage engine. The import bus reads its target slot by slot (`inv[i]` and
  `M.storable` per stack: 2.5 µs per stack; an 800 slot warehouse that is empty at the front costs a scan of every
  empty slot).
* **Spikes come from doing a step's work in one tick**: 24 + 8 + 8 visits in one I/O tick (23 ms at 5000), 8 jobs,
  4 maintainers, 2 circuit interfaces and 8 provider rescans in one autocrafting tick.
* **Circuit interfaces** cost 1.3 to 9.5 ms per update whatever the size: the whole contents list (about 900 types)
  is built with a string parse per key and sorted, also for an interface with 5 filters, and up to 1000 signals are
  written (about 1 µs each in the engine).
* **Building and removing members** recompute the network's totals from every cell (`changed` → `recompute`), and a
  change of the graph has autocrafting rescan every provider; at 5000 a robot placing a blueprint of 20 buses costs
  0.5 s of script time.
* **The slow step** walks every member of the map to find 200 to check (3 ms at 5000) and redraws all lights of
  every drive whose cells changed (every drive that took or gave an item: 10 render objects destroyed and created).
* **Throughput falls with N** because the visits are a fixed number shared by all; the latencies grow the same way.

## Design of the rework (pull request 2), from the profile

(Written before the rework; what was built and why it differs in places: `docs/ME-REWORK.md`, "Scheduler and
performance at size". The results are in the next section.)

In the order of the profile:

1. **Storage engine.** Per network and priority, ordered lists that `insert_key`, `extract_key` and `room_for`
   use instead of walking every cell: the cells partitioned for a key, the cells holding a key (kept sorted, renewed
   only when a cell gains or loses the key), and a pointer to the first cell that can still take a new type (cells
   fill in order; a cell that frees bytes or a type moves the pointer back). Item cells, fluid cells and storage buses
   in separate lists, so an item never looks at a fluid cell. `room_for` stops when it has found the room asked for.
   Adding or removing a member that holds no storage (a bus, an interface, a cable) touches no totals; a drive adds or
   removes its own cells; only a merge or a split recomputes.
2. **Scheduler.** One `on_tick` handler (the mod has none yet), with per-tick lists of due endpoints instead of
   round robin steps: interfaces, import and export buses, storage buses (item and fluid side), level maintainers,
   circuit interfaces, provider rescans and crafting jobs. Each kind has a budget of visits per tick (runtime mod
   settings, defaults from the benchmark), work that does not fit waits for the next tick: no step does all its work
   in one tick any more.
   * **Idle endpoints sleep.** A visit that moved nothing doubles the endpoint's interval up to a limit; a visit that
     moved something keeps it short. An export bus or interface row whose key the network does not hold waits in an
     index by network and key (like `N.on_arrival`) and wakes when the key comes in; a level maintainer wakes when its
     key is taken from the network (and is checked at least every 5 s, for circuit targets and conditions); settings,
     a rotation, a built or removed target wake an endpoint at once. Where the engine has no event (an inserter
     filling a chest, a machine finishing a craft), the back-off has an upper limit: 2 s for storage buses (the
     target), a few seconds for buses.
   * **Throughput that does not fall with the count.** What a visit may move is a rate times the ticks since the
     endpoint's last visit (the rate as a setting, by default the 64 items and 1000 units per 15 ticks a bus had when
     the network was small), limited by what the target holds or takes. A bus visited less often moves more per visit.
   * The import bus reads its target with `get_contents` and moves whole counts of plain items (one storable check per
     item type, cached per prototype like the storage bus does); items with data, damage or durability keep the
     per-stack path.
3. **Autocrafting.** A job start rescans only the providers of the patterns its plan uses, not every provider; a
   graph change rescans only the providers of the networks involved; jobs are stepped one by one over the ticks with
   the same budget of machine operations.
4. **Level maintainers and circuit interfaces.** Maintainers as above (wake by key, budget per tick). A circuit
   interface is written only when its network's contents changed since its last write; one sorted signal list per
   network is shared by its unfiltered interfaces; a filtered interface reads only its keys.
5. **Storage buses on big chests and long segments.** The back-off keeps a chest that does not change from being read
   (`get_contents` of 800 slots: 20 µs); a long fluid segment costs the same as a short one (its contents are one
   engine call).
6. **Render objects and the sweep.** A drive light is recoloured only when its cell's fill state changes and created
   or destroyed only when a cell goes in or out; the sweep walks a list of members in slices instead of the whole map.
7. **Garbage, load time and save size.** No new tables per visit where a reused one does; the scheduler's state is a
   due tick and an interval per endpoint, rebuilt from the records when it is missing (saves of 0.2.0 get it on
   their first tick, without `on_configuration_changed`).

Determinism: every budget is a count of visits or operations, never a measured time; the settings are runtime-global
(the same for every player); profilers exist only in the benchmark's instrumented copy.

## After the rework (0.3.0, pull request 2)

The same scenes and harness, the median of three runs (`bench --reference --profile 1000,5000`), the default
settings. What was built is described in `docs/ME-REWORK.md`, "Scheduler and performance at size".

### Script time per tick (ms), before → after

| N | Average | 99th percentile | Worst tick | Ticks over 5 ms (of 3595) | Lua garbage | Whole update |
|---|---|---|---|---|---|---|
| 100 | 0.709 → **0.227** | 13.8 → 1.93 | 27.1 → 6.8 | 180 → 2 | 0.055 → 0.039 | 0.99 → 0.44 |
| 1000 | 0.834 → **0.779** | 16.6 → 2.51 | 46.4 → 12.1 | 215 → 12 | 0.066 → 0.072 | 1.19 → 1.18 |
| 5000 | 2.675 → **1.262** | 44.8 → 3.28 | 95.0 → 27.4 | 357 → 10 | 0.112 → 0.082 | 3.39 → 2.09 |

The save of the 5000 scene stays 2.4 MB. At 1000 and 5000 the time now buys far more work: every bus of these
scenes has work for the whole window, and all of them get it (below), where 0.2.0 let them wait.

### Throughput (per second), before → after

| | N = 100 | 1000 | 5000 |
|---|---|---|---|
| items, all buses and interfaces | 2082 → 3332 | 5852 → 33 247 | 11 710 → **166 741** |
| items per endpoint | 20.0 → 32.0 | 5.85 → 33.2 | 2.34 → **33.4** |
| capacity probe, import bus (warehouse) | 59.2 → **260** | 6.19 → **267** | 1.24 → **261** |
| capacity probe, export bus (warehouse) | 59.2 → **256** | 6.19 → **256** | 1.24 → **261** |
| fluid capacity probes (big tank), import / export | 925 → 4056 / 4000 | 95 → 4183 / 4009 | 19 → **4075 / 4076** |
| import bus on a steel chest (runs dry: 4800 to 9600 items in 60 s) | 48.4 → 62.2 | 6.15 → 79.1 | 1.23 → 79.6 |
| assembling machine with two buses (out / in) | 0.90 / 1.20 → 0.90 / 1.20 | 1.28 / 1.09 → 0.97 / 1.12 | 0.61 / 0.16 → **0.99 / 1.12** |
| interface with inserters (in / out) | 9.0 / 9.0 → 9.0 / 9.0 | 10.0 / 8.2 → 10.0 / 10.0 | 6.9 / 2.5 → **10.1 / 10.0** |
| provider machines, crafts | 1.2 → 1.2 | 17.1 → 17.3 | 282 → 327 |

* A bus moves its speed, 256 items or 4000 fluid units per second, at every size (the capacity probes): 8.5 bulk
  inserters (30 items/s) or 26 fast inserters (10 items/s) chest to chest, 3.4 pumps (1200 units/s). The steel chests
  of the import and export buses run dry or full within the window at every size, so their numbers and the totals
  are what the chests held, not what the buses could move.
* Machines and the inserters at the interfaces run at their own speed again at 5000 (the assembling machines make
  gears and cable at their rate: 0.99 items/s out, 1.12 in; the fast inserters at the interfaces 10 items/s).
* Native cost for comparison: 5000 inserters move 100 000 items/s for 0.34 ms of entity update per tick (3.4 ns of
  game time per item); the ME scene moves 166 741 items/s (and 1.2 million fluid units/s, 327 crafts/s) for 1.26 ms of
  script time per tick (7.6 ns per item, the fluid and the crafting included). Robots: about 0.3 items/s per robot
  at 26 tiles; one bus does what about 850 such robots do.

### Latencies (s, median / worst), before → after, and the targets

| | N = 100 | 1000 | 5000 | Target (5000) |
|---|---|---|---|---|
| storage bus sees a chest change | 0.27 / 0.27 → 0.02 / 0.02 | 1.27 / 2.27 → 1.07 / 1.15 | 5.52 / 10.8 → **1.33 / 1.72** | 2: met |
| level maintainer starts a job | 1.02 / 1.68 → 0.07 / 0.10 | 4.35 / 7.68 → 0.08 / 0.15 | 25.0 / 41.7 → **0.08 / 0.22** | 5: met |
| the job hands out its first ingredients | 0.33 / 0.33 → 0.02 / 0.02 | 0.33 / 0.67 → 0.13 / 0.15 | 1.00 / 1.33 → 0.07 / 0.87 | |

### Targets of issue #5 (at 5000 buses and interfaces, 500 storage buses, 200 providers, 500 maintainers)

| Target | Before | After | |
|---|---|---|---|
| script time under 2 ms per tick on average | 2.675 | **1.262** | met |
| no tick over 5 ms | 357 ticks, worst 95 ms | 10 ticks, worst 27 ms (99th percentile 3.3 ms) | **not met** (see below) |
| a busy bus moves what a native setup moves, at 100 and at 5000 | 59 → 1.2 items/s | 256 items/s at every size | met (8.5 bulk inserters) |
| storage bus change seen within 2 s | 10.8 s | 1.72 s | met |
| maintainer reacts within 5 s | 41.7 s | 0.22 s | met |

**The worst tick.** What is left over 5 ms, from the worst ticks of single runs at 5000:

* Ticks in which a circuit interface without a filter writes its section: about 900 signals cost about 0.9 ms in the
  engine (linear, about 1 µs per signal: 59 µs for 100, 935 µs for 1000; measured), plus the Lua around it; on a tick
  that is busy anyway this passes 5 ms. A section cannot be changed in part cheaply (setting single slots of a section
  of 900 signals cost milliseconds per changed slot: tried and dropped). The levers are the player's: filters on the
  interfaces, or fewer updates per second (the setting).
* Steps of the Lua garbage collector of 10 to 25 ms in a few ticks per minute (the `luaGarbageIncremental` column of
  the same ticks; 0.2.0 had them too). The rework makes less garbage per moved item (no closures per insert, one
  section per list for unfiltered interfaces, plain items by count) but the engine's own tables (`get_contents`)
  remain.
* The machine: the worst tick of the same code varies between runs by a factor of two to four (other programs, the
  game client). The 99th percentile (3.3 ms) is the steadier number.

So the 5 ms limit is met by 99.7 % of the ticks but not by every tick; in Lua the remaining spikes are the engine
writing a big combinator section and the garbage collector.

### Profile after (5000, inclusive ms per tick, µs per call)

| Function | Before | After |
|---|---|---|
| interfaces and buses (I/O step / `io.M.on_tick`) | 1.508 | 1.065 (16 visits per tick, 62 µs per visit) |
| `room_for` / `can_insert_fluid` | 0.899 (3181) | 0.028 (48; the profile adds about 1 µs per timed call inside) |
| `insert_key` | 0.356 (170) | 0.216 (28, 7.7 calls per tick instead of 2.1) |
| autocrafting with maintainers and circuit interfaces | 0.569 | 0.421 |
| circuit interface update | 0.450 (4501) | 0.128 (850) |

The storage API called directly at 5000 (µs per call, before → after): insert 10 and extract 10 of a raw material
111 → 14; `can_insert` 1000 of it 2077 → 4.7; of an item type the network does not hold 1301 → 3.1; extract into a
chest and back 127 → 19; `can_insert_fluid` 2197 → 18; insert and extract 100 fluid 840 → 43 (the fluid storage
buses' segments, AE2's order: storage buses are emptied first). A circuit interface update without a filter 5.4 to
9.5 ms → 0.9 ms, with 5 filters 1.3 → 0.15 ms. Building one bus into the network 27.6 ms → **0.19 ms**, removing one
90 ms → **0.47 ms**. The graph rebuild of `on_configuration_changed` is unchanged (0.73 to 0.81 s at 5000; once per
mod update).

### Settings

The defaults (`settings.lua`) come from these runs: 16 interface and bus visits per tick already give every bus of
the 5000 scene its full speed through the catch-up (a sweep of 16, 24 and 40 visits per tick moved the same 209 000
items/s in the scene before the random picks were corrected, at 1.4, 2.9 and 2.6 ms per tick on a noisy machine);
more visits only shorten the reaction of busy blocks. The storage bus idle limit of 120 ticks is the latency target.
10 circuit interface updates per second keep the circuit cost at about 0.2 ms per tick with 50 unfiltered
interfaces.

## Upgrade cards and priorities (0.3.0, issue #17)

The scenes have no cards and no interface priority, so this measures what the new code costs a network that does not
use it: the filter checks of the storage engine (blacklist, fuzzy list, overflow destruction), the storage bus visit
and the interface visit with its priority check. The target: no storage call slower.

### Script time per tick (ms, median of three runs, `bench`), before → after

| N | Average | 99th percentile | Worst tick | Ticks over 5 ms | Whole update |
|---|---|---|---|---|---|
| 100 | 0.240 → 0.225 | 2.04 → 1.89 | 7.5 → 6.4 | 4 → 3 | 0.463 → 0.443 |
| 1000 | 0.807 → 0.799 | 2.65 → 2.58 | 11.7 → 10.5 | 14 → 12 | 1.207 → 1.200 |
| 5000 | 1.333 → 1.315 | 3.52 → 3.46 | 25.1 → 24.8 | 10 → 11 | 2.144 → 2.130 |

Throughput (items and fluid per second, per kind of endpoint), the latencies and the conservation check (891 keys, no
difference) are the same to the last digit: 166 741 items and 1 219 697 fluid units per second at 5000, a storage bus
sees a chest change after 1.33 / 1.72 s (median / worst), a level maintainer reacts after 0.08 / 0.22 s.

### Profile: before and after in turns

The first profile after the change showed a storage bus visit about 20 % slower: each item type of a chest went
through two function calls (`shown`, `N.accepts`). A bus or cell without a blacklist or fuzzy list now checks its
whitelist inline, and a bus without filters checks nothing per item (the three-run numbers above are from before that
fix). The machine's noise between two runs of the same code is up to 50 % here, so the profile ran three times for
each version, alternating (`bench --sizes 1000,5000 --runs 1 --profile 1000,5000`, and the same with
`--from-ref c00cad8`); the medians, µs per call:

| | 1000 before | 1000 after | 5000 before | 5000 after |
|---|---|---|---|---|
| storage API: count | 0.52 | 0.40 | 1.41 | 0.40 |
| storage API: insert 10 + extract 10 | 13.2 | 12.3 | 19.2 | 19.8 |
| storage API: can_insert 1000 | 3.19 | 2.96 | 7.20 | 7.26 |
| storage API: can_insert 1000, a new item type | 4.42 | 4.13 | 4.90 | 3.47 |
| storage API: extract_to a chest + insert back | 21.1 | 18.0 | 28.6 | 25.9 |
| storage API: can_insert_fluid 1000 | 3.09 | 3.67 | 26.8 | 26.3 |
| storage API: insert_fluid + extract_fluid 100 | 19.2 | 15.2 | 69.1 | 62.6 |
| `insert_key` (in the scene) | 23.6 | 18.1 | 46.9 | 38.1 |
| `extract_key` | 19.1 | 14.0 | 21.8 | 18.7 |
| `room_for` | 12.2 | 9.9 | 57.5 | 49.0 |
| storage bus visit | 26.6 | 17.7 | 21.4 | 19.2 |
| interface visit (`interface_step`) | 110 | 87 | 119 | 111 |

Every difference is inside the spread of the runs (the single runs are in the pull request); none of the storage
calls got slower. What the code adds per call for a network without cards is a few field reads (`cell.void`,
`cell.deny`, `c.fuzzy`, `ins.void`) and, per interface visit, one look whether any interface of the map has a priority.

### With the Cell Workbench and the cards on cells (pull request 2)

The same scenes (no cell has cards) after both pull requests, `bench` (median of three runs), against the numbers
before issue #17:

| N | Average | 99th percentile | Worst tick | Ticks over 5 ms | Whole update |
|---|---|---|---|---|---|
| 100 | 0.240 → 0.214 | 2.04 → 1.88 | 7.5 → 7.0 | 4 → 3 | 0.463 → 0.411 |
| 1000 | 0.807 → 0.728 | 2.65 → 2.51 | 11.7 → 11.7 | 14 → 13 | 1.207 → 1.044 |
| 5000 | 1.333 → 1.228 | 3.52 → 3.46 | 25.1 → 23.8 | 10 → 18 | 2.144 → 1.964 |

Throughput, latencies and the conservation check are again the same to the last digit. Three more profile pairs in
turns (old version, new version): the storage API calls at 5000 in µs, before → after (medians): count 1.29 → 0.40,
insert + extract 29.7 → 14.9, `can_insert` 7.4 → 6.5, `can_insert` of a new type 4.7 → 3.1, `extract_to` 29.5 → 20.7,
`insert_fluid` + `extract_fluid` 64.3 → 44.3; at 1000 every call within ±1 µs. The spread of single runs of the same
code is larger than any of these differences (the worst tick count of 18 at 5000 is one noisy run of three); the cell
code adds one field read (`cell.eq`) to `cell_room`.

## Crafting CPUs as multiblocks (0.3.0, issue #6)

What issue #6 adds to the runtime: the groups of crafting blocks are kept up to date in the build and removal events
only (`add_block`, `remove_block`, `settle_group`); a job's step asks its group for the network (`group_network`, one
table read and `N.active_of`) instead of its CPU entity; `M.start` and `assign_cpus` pick a CPU (`pick_cpu`,
`groups_in`), which runs only when a job starts or is paused. Nothing runs per tick for a CPU, a block or a monitor.

The scene's CPUs are multiblocks since this issue (`benchmod`: one CPU per job and eight spare, each a row of sixteen
256k crafting storages and three co-processors, as fast as the Quantum CPU; the biggest job of 5000 items needs about
2 MiB); `--from-ref` of an older version builds Quantum CPUs as before. Runs in turns with the version before
(`bench --sizes 1000,5000 --runs 3`, and the same with `--from-ref origin/main`), on a machine with a second Factorio
running (its noise: the same code gave 1.0 and 0.9 ms at 1000, 1.4 and 3.0 ms at 5000 in two series).

### Script time per tick (ms, median of three runs), before → after

| N | Average | 99th percentile | Worst tick | Ticks over 5 ms | Whole update |
|---|---|---|---|---|---|
| 1000 | 0.940 / 0.833 → 0.875 / 0.825 | 3.43 / 2.71 → 3.01 / 2.72 | 14.4 / 12.2 → 12.5 / 15.6 | 14 / 14 → 15 / 10 | 1.369 / 1.253 → 1.297 / 1.244 |
| 5000 | 1.360 / 1.361 → 1.408 / 1.327 | 3.56 / 3.57 → 4.01 / 3.40 | 27.5 / 24.3 → 27.8 / 27.0 | 13 / 15 → 13 / 10 | 2.208 / 2.205 → 2.252 / 2.143 |

(two series each; the first "after" series had two spare CPUs, the second eight.) Throughput, the provider crafts
(17.3 and 327.1 per second) and the conservation check are the same to the last digit; the latencies too (storage
bus 1.07 / 1.33 s, level maintainer 0.08 s, first hand-over of a job 0.13 / 0.07 s). With only two spare CPUs the
maintainer probes waited up to 5 s (their retry) for a free CPU: a job no longer queues behind a busy CPU, so a scene
needs as many free CPUs as jobs it wants to start at once, which the old Quantum CPUs gave with their spare slots.

### Profile (5000, one run, `--profile 5000`)

| Function | Calls in the window (3600 ticks) | Time |
|---|---|---|
| `add_block`, `remove_block`, `settle_group`, `groups_in`, `pick_cpu`, `plan_bytes` | 0 | 0 |
| `group_network` (a job's network, from `job_network`) | 3600 | 9.8 ms (2.7 µs per call) |
| `assign_cpus` | 180 | 2.9 ms |
| `job_step` | 3600 | 582 ms (the jobs' own work, unchanged code path) |

The multiblock costs no script time while nothing is built or removed.

## Round two (issue #38): the extended benchmark and the 0.3.0 baseline

Issue #38 asks for half the script time, no spikes and 50 000 endpoints. Its first pull request changes no runtime
behaviour: it extends the benchmark so that the problem is visible, measures 0.3.0 with it and ranks the levers from
the profile. The only runtime change is the scheduler's counters (below), which cost nothing measurable.

### Method, what is new

* **Sizes.** 20 000 and 50 000 buses and interfaces next to 100, 1000 and 5000 (where the machine stops: below).
* **Service quality.** The scheduler (`scripts/fork-me-schedule.lua`) counts, per queue (interfaces and buses,
  storage buses, fluid storage buses, level maintainers, circuit interfaces; the crafting jobs through their own
  sample): the visits, the units that came due, the backlog left at the end of each tick, and the ticks between two
  visits of the same unit, kept apart by what the visit found: the unit moved all it was allowed to (a **busy**
  block: the budget, not the block, decided when it was served), it moved something, or it found nothing to do
  (**idle**). The record keeps its last visit tick (`rec.vis`); the counters live in the module, never in `storage`
  (they describe one peer's run and decide nothing; the benchmark reads them through the remote
  `gregtorio-me-io.sched_stats`, the in-game diagnostic of part 3 will). The benchmark resets them at the first probe
  and reports them at the second, samples the backlogs every 5 s, and looks at the scene's machines at the second
  probe: working, waiting for ingredients or output full, and the crafts they made against what their speed allowed
  in the window (utilisation). A `pair` machine of the scene (an assembling machine fed and emptied by two buses)
  that is not at 100 % waits for its buses.
* **Idle network** (`bench --idle`): the same scene with every source empty, every sink blocked (a chest full of
  another item, a full tank), no recipe on the machines and no job. What the network costs when nothing moves.
* **Several networks** (`--networks 10,100`): the same blocks on K networks of size / K, one below the other (the
  latency probes and the 855 item types of the variety only in the first; the others hold the raw materials and
  the maintainers' items).
* **Long run** (`--long 30`): one run of 30 minutes at 5000, reported per 5 minutes: script time, the garbage
  collector, the mod's Lua heap (`collectgarbage("count")` through the remote `lua_memory`) and the backlogs.
* **Build burst** (`--burst 1000`, part of every run, after the latency probes): 1000 ME blocks connected to the
  network (364 cables from the spine to a new row, 159 import buses and 159 storage buses on chests, 318 interfaces)
  built in one tick with `raise_built` and removed in one tick with `raise_destroy`, then 1000 plain chests the same
  way (the mod's handlers run for every entity of the map): the time of each loop and the script time of its tick.
* **Open windows**: headless Factorio has no player, so the GUI itself cannot be measured. The profile times what
  each window computes at a refresh instead: the terminal's sorted contents list (`entries`, every 60 ticks while it
  is open, also for the search), the crafting preview, the jobs and cells tabs, and the data of every block window.
* **Planner** (`--planner`, `--with-gregtorio DIR` for GregTech): every enabled recipe of the game with at most 9
  inputs and 6 outputs, whole products without a chance, not recycling and not items with data, as a processing
  pattern (the planner does not care which machine would make it), kept when it is on a shortest path of its main
  product (loops out, alternatives of equal depth in); the raw materials (nothing makes them) in cells. The planner
  is timed on the five deepest items (five plans of 1 and of 100), then one job of 10 is started per target.
* **Load**: the wall time from `Loading map` to the scripts' checksums, and the script time of the first ticks after
  the load, when the queues and the storage engine's lookups come up.
* **Engine's share** (`--engine-share`): the scene with every entity of the mod destroyed after the build and
  nothing registered (the chests, tanks, machines, inserters and power stay). Its whole update, against the normal
  scene's whole update minus its script time, is what the ME entities cost the engine (the interfaces' four hidden
  side tanks each, the controller's power, the lamps of the maintainers and crafting blocks).
* **In turns** (`bench --check <ref>`): the maps of the working copy and of a reference are made once and run
  alternately (ref, working copy, ref, ...), three rounds; every number is compared by its median and fails when the
  working copy is worse by more than the measured noise (the larger spread of the two versions, at least 2 % of the
  reference). Throughput that differs at all is reported: the scheduling changed.
* **Map guard**: every map the harness creates is removed before `--create` and must exist afterwards. Before, a
  Factorio that failed to start would have left the previous run's map for the next step to load: a `migrate` run
  could pass on a stale map. (`setup` also finds the Steam install on Windows now and copies its `bin/` next to a
  config folder of its own, so the harness runs while the game is open.)


### Baseline of 0.3.0 (with the counters), script time per tick (ms)

Three runs per scene, the median per value; the window of 60 s from tick 600. Headless Factorio 2.0.77 (the Steam build's binary) on the i7-8700K of the earlier sections; running at the same time: the Factorio game client, Chrome, Spotify, Steam and the Claude desktop app, so the numbers sit 5 to 10 % above the quieter runs of 0.3.0 (1.26 to 1.33 ms at 5000 then, 1.30 to 1.41 here); the planner scene with Gregtorio and the engine-share rerun at 100 to 5000 ran at the same time in two work folders. The variants are the ME scene with the same blocks: idle (nothing to move), split over 10 and 100 networks, and without the ME entities (the engine's share).

| Scene | N | Average | 99th percentile | Worst tick | Ticks over 5 ms | Lua garbage (avg / worst step) | Whole update | Engine (whole minus script) | Save |
|---|---|---|---|---|---|---|---|---|---|
| ME | 100 | 0.235 | 1.94 | 7.2 | 3 | 0.038 / 2.9 | 0.46 | 0.22 | 1.0 MB |
| idle | 100 | 0.182 | 1.88 | 7.2 | 6 | 0.035 / 1.7 | 0.39 | 0.21 | 1.0 MB |
| 10 networks | 100 | 0.416 | 1.88 | 8.3 | 2 | 0.044 / 4.0 | 0.67 | 0.25 | 1.1 MB |
| 100 networks | 100 | 0.857 | 2.10 | 20.7 | 2 | 0.073 / 29.7 | 1.32 | 0.47 | 2.0 MB |
| without ME entities | 100 | 0.005 | 0.02 | 0.2 | 0 | 0.030 / 0.4 | 0.21 | 0.20 | 1.0 MB |
| ME | 1000 | 0.815 | 2.63 | 12.0 | 11 | 0.081 / 15.4 | 1.25 | 0.44 | 1.3 MB |
| idle | 1000 | 0.371 | 2.30 | 8.1 | 7 | 0.053 / 7.5 | 0.63 | 0.26 | 1.3 MB |
| 10 networks | 1000 | 0.846 | 2.37 | 15.2 | 10 | 0.088 / 18.3 | 1.29 | 0.44 | 1.3 MB |
| 100 networks | 1000 | 0.957 | 2.30 | 22.9 | 2 | 0.083 / 35.7 | 1.46 | 0.50 | 2.1 MB |
| without ME entities | 1000 | 0.005 | 0.02 | 0.2 | 0 | 0.031 / 0.9 | 0.25 | 0.24 | 1.0 MB |
| ME | 5000 | 1.394 | 3.64 | 26.6 | 12 | 0.092 / 39.6 | 2.28 | 0.88 | 2.5 MB |
| idle | 5000 | 0.846 | 2.80 | 23.4 | 8 | 0.094 / 37.8 | 1.38 | 0.54 | 2.4 MB |
| 10 networks | 5000 | 1.019 | 2.74 | 28.9 | 4 | 0.079 / 53.5 | 1.84 | 0.82 | 2.6 MB |
| 100 networks | 5000 | 1.092 | 2.56 | 39.3 | 3 | 0.074 / 33.9 | 1.93 | 0.84 | 3.2 MB |
| without ME entities | 5000 | 0.007 | 0.02 | 0.2 | 0 | 0.041 / 4.9 | 0.53 | 0.52 | 1.3 MB |
| ME | 20000 | 2.948 | 6.45 | 60.8 | 143 | 0.067 / 37.3 | 5.31 | 2.37 | 6.7 MB |
| idle | 20000 | 1.382 | 4.20 | 45.1 | 14 | 0.079 / 84.8 | 2.67 | 1.29 | 6.5 MB |
| without ME entities | 20000 | 0.013 | 0.03 | 0.4 | 0 | 0.057 / 27.3 | 2.13 | 2.11 | 2.1 MB |
| ME | 50000 | 6.782 | 14.97 | 91.5 | 2667 | 0.092 / 69.3 | 11.79 | 5.01 | 15.1 MB |
| 30-minute run | 5000 | 1.074 | 3.06 | 45.1 | 299 | 0.086 / 44.5 | 1.75 | 0.68 | 2.5 MB |

Native reference scenes (the same counting):

| Scene | N | Script avg | Entity update | Logistics | Whole update | Items/s |
|---|---|---|---|---|---|---|
| inserters | 100 | 0.005 | 0.012 | 0.000 | 0.20 | 2000 |
| inserters | 1000 | 0.005 | 0.064 | 0.000 | 0.25 | 20000 |
| inserters | 5000 | 0.007 | 0.352 | 0.000 | 0.59 | 100000 |
| robots | 100 | 0.005 | 0.013 | 0.014 | 0.21 | 66 |
| robots | 1000 | 0.005 | 0.015 | 0.034 | 0.24 | 70 |
| robots | 5000 | 0.005 | 0.045 | 0.015 | 0.26 | 374 |

### Throughput (per second over the window)

| Scene | N | Items/s | per endpoint | Fluid/s | Provider crafts/s | Capacity probe import / export (items/s per bus) | Fluid probe import / export | Interface in / out | Pair machine out / in | Conservation |
|---|---|---|---|---|---|---|---|---|---|---|
| ME | 100 | 3332 | 32.04 | 32778 | 1.2 | 259.55 / 256.00 | 4055.56 / 4000.00 | 9.00 / 9.00 | 0.90 / 1.20 | 891 keys, 0 differ |
| idle | 100 | 0 | 0.00 | 93 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 891 keys, 0 differ |
| 10 networks | 100 | 11731 | 61.74 | 178794 | 12.3 | 257.46 / 166.55 | 4023.06 / 4000.00 | 9.50 / 6.50 | 0.82 / 1.20 | 891 keys, 0 differ |
| 100 networks | 100 | 95511 | 56.18 | 1801684 | 120.5 | 261.87 / 144.17 | 4097.97 / 3994.63 | 9.89 / 5.61 | 0.90 / 1.12 | 891 keys, 0 differ |
| without ME entities | 100 | 18 | 0.17 | 0 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.44 / 0.44 | 0.00 / 0.00 | 28 keys, 0 differ |
| ME | 1000 | 33247 | 33.25 | 248585 | 17.3 | 267.35 / 256.23 | 4183.44 / 4008.56 | 10.00 / 10.01 | 0.97 / 1.12 | 891 keys, 0 differ |
| idle | 1000 | 0 | 0.00 | 1310 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 891 keys, 0 differ |
| 10 networks | 1000 | 34431 | 33.11 | 330662 | 12.3 | 267.47 / 176.32 | 4189.56 / 4010.33 | 8.57 / 7.75 | 0.96 / 1.13 | 891 keys, 0 differ |
| 100 networks | 1000 | 108020 | 56.85 | 1793640 | 120.5 | 258.18 / 153.68 | 4038.88 / 4013.94 | 9.94 / 6.56 | 0.96 / 1.07 | 891 keys, 0 differ |
| without ME entities | 1000 | 89 | 0.09 | 0 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.22 / 0.22 | 0.00 / 0.00 | 31 keys, 0 differ |
| ME | 5000 | 166741 | 33.35 | 1219697 | 327.1 | 260.69 / 260.58 | 4075.33 / 4076.42 | 10.10 / 10.00 | 0.99 / 1.12 | 891 keys, 0 differ |
| idle | 5000 | 0 | 0.00 | 28969 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.00 | 891 keys, 0 differ |
| 10 networks | 5000 | 167644 | 33.53 | 1219974 | 66.5 | 261.29 / 260.43 | 4084.58 / 4077.71 | 10.10 / 10.00 | 0.97 / 1.13 | 891 keys, 0 differ |
| 100 networks | 5000 | 202663 | 36.85 | 2431347 | 120.5 | 260.08 / 147.24 | 4064.28 / 4071.03 | 8.11 / 6.53 | 0.97 / 1.16 | 891 keys, 0 differ |
| without ME entities | 5000 | 337 | 0.07 | 0 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.17 / 0.17 | 0.00 / 0.00 | 31 keys, 0 differ |
| ME | 20000 | 528686 | 26.43 | 3379369 | 1501.5 | 102.10 / 102.74 | 1595.33 / 1605.33 | 9.47 / 5.02 | 1.38 / 0.89 | 891 keys, 0 differ |
| idle | 20000 | 3513 | 0.18 | 63739 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.00 / 0.88 | 0.00 / 0.00 | 891 keys, 0 differ |
| without ME entities | 20000 | 1029 | 0.05 | 0 | 0.0 | 0.00 / 0.00 | 0.00 / 0.00 | 0.13 / 0.13 | 0.00 / 0.00 | 31 keys, 0 differ |
| ME | 50000 | 343455 | 6.87 | 4449231 | 1733.0 | 15.62 / 15.62 | 242.80 / 242.80 | 7.12 / 2.36 | 0.71 / 0.23 | 891 keys, 0 differ |
| 30-minute run | 5000 | 14735 | 2.95 | 83333 | 89.7 | 44.44 / 43.11 | 555.56 / 555.56 | 2.72 / 2.62 | 0.96 / 1.12 | 891 keys, 0 differ |

### Latencies (s, median / worst of the probes)

| Scene | N | Storage bus sees a chest change | Level maintainer starts a job | The job hands out its first ingredients |
|---|---|---|---|---|
| ME | 100 | 0.02 / 0.02 | 0.07 / 0.10 | 0.02 / 0.02 |
| idle | 100 | 0.02 / 0.02 | 0.07 / 0.10 | 0.02 / 0.02 |
| 10 networks | 100 | 0.00 / 0.00 | 0.05 / 0.08 | 0.17 / 0.17 |
| 100 networks | 100 | 1.02 / 1.02 | 0.05 / 0.08 | 1.67 / 1.67 |
| ME | 1000 | 1.07 / 1.15 | 0.08 / 0.15 | 0.13 / 0.15 |
| idle | 1000 | 1.07 / 1.15 | 0.08 / 0.15 | 0.02 / 0.02 |
| 10 networks | 1000 | 1.02 / 1.02 | 0.07 / 0.12 | 0.15 / 0.17 |
| 100 networks | 1000 | 0.00 / 0.00 | 0.05 / 0.08 | 1.67 / 1.67 |
| ME | 5000 | 1.33 / 1.72 | 0.08 / 0.22 | 0.07 / 0.87 |
| idle | 5000 | 1.33 / 1.72 | 0.08 / 0.22 | 0.02 / 0.02 |
| 10 networks | 5000 | 1.03 / 1.08 | 0.08 / 0.18 | 0.80 / 0.82 |
| 100 networks | 5000 | 1.02 / 1.02 | 0.05 / 0.08 | 1.67 / 1.67 |
| ME | 20000 | 1.33 / 2.82 | 3.38 / 60.00 | 0.60 / 60.00 |
| idle | 20000 | 1.33 / 2.82 | 3.38 / 60.00 | 0.02 / 60.00 |
| ME | 50000 | 3.32 / 7.02 | 10.22 / 15.88 | 3.58 / 7.75 |

### Service quality (the scheduler's counters over the window)

Visits and units due per tick, the backlog at the end of a tick (average / longest), and the ticks between two visits of the same block by what the visit found: a busy block moved all it was allowed to (for jobs: the ticks between two steps of a job), an idle one found nothing.

| Scene | N | Queue | Visits per tick | Due per tick | Backlog avg / max | Busy block: interval median / 99th / worst (s), n | Idle block: interval median / 99th / worst (s), n |
|---|---|---|---|---|---|---|---|
| ME | 100 | io | 2.52 | 2.52 | 0.0 / 0 | 0.25 / 0.25 / 1.08, 4016 | 1.08 / 1.08 / 1.08, 2718 |
| ME | 100 | storage_bus | 0.23 | 0.23 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 840 |
| ME | 100 | fluid_storage_bus | 0.10 | 0.10 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 360 |
| ME | 100 | maintainer | 0.05 | 0.05 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 180 |
| ME | 100 | circuit | 0.05 | 0.05 | 0.2 / 1 | 0.10 / 1.10 / 1.10, 110 | - / - / -, 0 |
| ME | 100 | jobs | - | - | 0.0 / 0 | 0.33 / 0.33 / 0.33, 180 | - / - / -, 0 |
| idle | 100 | io | 1.62 | 1.62 | 0.0 / 0 | 1.00 / 1.00 / 1.00, 600 | 1.08 / 1.08 / 1.08, 5244 |
| idle | 100 | storage_bus | 0.23 | 0.23 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 840 |
| idle | 100 | fluid_storage_bus | 0.10 | 0.10 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 360 |
| idle | 100 | maintainer | 0.05 | 0.05 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 180 |
| idle | 100 | circuit | 0.05 | 0.05 | 0.2 / 1 | 0.10 / 1.10 / 1.10, 110 | - / - / -, 0 |
| 10 networks | 100 | io | 7.05 | 7.12 | 0.0 / 0 | 0.25 / 0.25 / 1.98, 20348 | 1.98 / 1.98 / 1.98, 1833 |
| 10 networks | 100 | storage_bus | 0.33 | 0.33 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 1200 |
| 10 networks | 100 | fluid_storage_bus | 0.33 | 0.33 | 0.0 / 0 | - / - / -, 0 | 0.50 / 0.50 / 0.50, 1200 |
| 10 networks | 100 | maintainer | 0.08 | 0.08 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 300 |
| 10 networks | 100 | circuit | 0.17 | 0.17 | 9.8 / 10 | - / - / -, 0 | - / - / -, 0 |
| 10 networks | 100 | jobs | - | - | 0.0 / 0 | 0.33 / 0.33 / 0.33, 1800 | - / - / -, 0 |
| 100 networks | 100 | io | 16.00 | 16.06 | 899.9 / 1191 | 1.17 / 4.72 / 5.23, 38369 | 5.85 / 6.15 / 6.22, 5958 |
| 100 networks | 100 | storage_bus | 0.83 | 0.83 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 3000 |
| 100 networks | 100 | fluid_storage_bus | 0.83 | 0.83 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 3000 |
| 100 networks | 100 | maintainer | 0.68 | 0.68 | 0.0 / 0 | 5.00 / 5.00 / 5.00, 12 | 5.00 / 5.00 / 5.00, 2448 |
| 100 networks | 100 | circuit | 0.17 | 0.17 | 99.8 / 100 | - / - / -, 0 | - / - / -, 0 |
| 100 networks | 100 | jobs | - | - | 0.0 / 0 | 1.67 / 1.67 / 1.67, 3600 | - / - / -, 0 |
| ME | 1000 | io | 13.65 | 13.58 | 102.3 / 527 | 1.00 / 1.53 / 5.53, 22398 | 5.00 / 5.25 / 5.53, 6569 |
| ME | 1000 | storage_bus | 0.58 | 0.58 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 2100 |
| ME | 1000 | fluid_storage_bus | 0.53 | 0.53 | 0.0 / 0 | - / - / -, 0 | 0.95 / 0.95 / 0.95, 1890 |
| ME | 1000 | maintainer | 0.35 | 0.35 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 1260 |
| ME | 1000 | circuit | 0.17 | 0.17 | 11.0 / 11 | 2.10 / 2.10 / 2.10, 540 | - / - / -, 0 |
| ME | 1000 | jobs | - | - | 0.0 / 0 | 0.33 / 0.33 / 0.33, 1800 | - / - / -, 0 |
| idle | 1000 | io | 4.67 | 4.67 | 0.0 / 0 | 1.00 / 1.00 / 1.00, 6000 | 5.00 / 5.00 / 5.00, 10800 |
| idle | 1000 | storage_bus | 0.58 | 0.58 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 2100 |
| idle | 1000 | fluid_storage_bus | 0.53 | 0.53 | 0.0 / 0 | - / - / -, 0 | 0.95 / 0.95 / 0.95, 1890 |
| idle | 1000 | maintainer | 0.35 | 0.35 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 1260 |
| idle | 1000 | circuit | 0.17 | 0.17 | 11.0 / 11 | 2.10 / 2.10 / 2.10, 540 | - / - / -, 0 |
| 10 networks | 1000 | io | 15.04 | 15.24 | 113.3 / 553 | 0.28 / 0.83 / 5.53, 24849 | 5.00 / 5.35 / 5.57, 7787 |
| 10 networks | 1000 | storage_bus | 0.58 | 0.58 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 2100 |
| 10 networks | 1000 | fluid_storage_bus | 0.53 | 0.53 | 0.0 / 0 | - / - / -, 0 | 0.95 / 0.95 / 0.95, 1890 |
| 10 networks | 1000 | maintainer | 0.35 | 0.35 | 0.0 / 0 | 5.00 / 5.00 / 5.00, 108 | 5.00 / 5.00 / 5.00, 1152 |
| 10 networks | 1000 | circuit | 0.17 | 0.17 | 16.6 / 18 | 1.70 / 1.80 / 2.70, 200 | - / - / -, 0 |
| 10 networks | 1000 | jobs | - | - | 0.0 / 0 | 0.33 / 0.33 / 0.33, 1800 | - / - / -, 0 |
| 100 networks | 1000 | io | 16.00 | 16.06 | 1045.4 / 1422 | 1.30 / 5.02 / 5.47, 35664 | 5.97 / 6.35 / 6.40, 6547 |
| 100 networks | 1000 | storage_bus | 0.83 | 0.83 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 3000 |
| 100 networks | 1000 | fluid_storage_bus | 0.83 | 0.83 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 3000 |
| 100 networks | 1000 | maintainer | 0.68 | 0.68 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 2460 |
| 100 networks | 1000 | circuit | 0.17 | 0.17 | 99.8 / 100 | - / - / -, 0 | - / - / -, 0 |
| 100 networks | 1000 | jobs | - | - | 0.0 / 0 | 1.67 / 1.67 / 1.67, 3600 | - / - / -, 0 |
| ME | 5000 | io | 16.00 | 15.47 | 3370.3 / 4669 | 4.47 / 5.58 / 9.27, 29109 | 6.43 / 8.65 / 9.27, 19721 |
| ME | 5000 | storage_bus | 2.92 | 2.92 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 10500 |
| ME | 5000 | fluid_storage_bus | 1.25 | 1.25 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 4500 |
| ME | 5000 | maintainer | 1.68 | 1.68 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 6060 |
| ME | 5000 | circuit | 0.17 | 0.17 | 91.0 / 91 | 10.10 / 10.10 / 10.10, 540 | - / - / -, 0 |
| ME | 5000 | jobs | - | - | 0.0 / 0 | 0.82 / 0.83 / 1.63, 3600 | - / - / -, 0 |
| idle | 5000 | io | 16.00 | 15.16 | 1523.5 / 4136 | 2.18 / 5.05 / 5.22, 12355 | 6.15 / 6.25 / 6.27, 45245 |
| idle | 5000 | storage_bus | 2.92 | 2.92 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 10500 |
| idle | 5000 | fluid_storage_bus | 1.25 | 1.25 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 4500 |
| idle | 5000 | maintainer | 1.68 | 1.68 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 6060 |
| idle | 5000 | circuit | 0.17 | 0.17 | 91.0 / 91 | 10.10 / 10.10 / 10.10, 540 | - / - / -, 0 |
| 10 networks | 5000 | io | 16.00 | 15.47 | 3386.6 / 4670 | 4.48 / 5.57 / 9.15, 29363 | 6.43 / 8.63 / 9.27, 19428 |
| 10 networks | 5000 | storage_bus | 2.92 | 2.92 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 10500 |
| 10 networks | 5000 | fluid_storage_bus | 1.25 | 1.25 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 4500 |
| 10 networks | 5000 | maintainer | 1.68 | 1.68 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 6060 |
| 10 networks | 5000 | circuit | 0.17 | 0.17 | 93.5 / 97 | 10.20 / 10.60 / 10.60, 381 | - / - / -, 0 |
| 10 networks | 5000 | jobs | - | - | 0.0 / 0 | 0.83 / 0.83 / 0.83, 3600 | - / - / -, 0 |
| 100 networks | 5000 | io | 16.00 | 15.52 | 3980.2 / 5165 | 5.15 / 6.08 / 9.52, 23501 | 6.93 / 9.23 / 9.58, 19686 |
| 100 networks | 5000 | storage_bus | 3.33 | 3.33 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 12000 |
| 100 networks | 5000 | fluid_storage_bus | 1.67 | 1.67 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 6000 |
| 100 networks | 5000 | maintainer | 1.68 | 1.68 | 0.0 / 0 | 5.00 / 5.00 / 5.00, 12 | 5.00 / 5.00 / 5.00, 6048 |
| 100 networks | 5000 | circuit | 0.17 | 0.17 | 99.8 / 100 | - / - / -, 0 | - / - / -, 0 |
| 100 networks | 5000 | jobs | - | - | 0.0 / 0 | 1.67 / 1.67 / 1.67, 3600 | - / - / -, 0 |
| ME | 0 | jobs | - | - | 0.0 / 0 | 0.33 / 0.33 / 0.33, 179 | - / - / -, 0 |
| ME | 20000 | io | 16.00 | 15.78 | 19434.8 / 19705 | 20.88 / 21.15 / 21.15, 27503 | 20.78 / 21.23 / 21.60, 12316 |
| ME | 20000 | storage_bus | 8.00 | 8.00 | 440.0 / 440 | - / - / -, 0 | 2.92 / 2.92 / 2.92, 28800 |
| ME | 20000 | fluid_storage_bus | 5.00 | 5.00 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 18000 |
| ME | 20000 | maintainer | 4.00 | 4.00 | 805.0 / 805 | 8.35 / 8.37 / 8.37, 122 | 8.35 / 8.37 / 8.37, 14278 |
| ME | 20000 | circuit | 0.17 | 0.17 | 391.0 / 391 | 40.10 / 40.10 / 40.10, 270 | - / - / -, 0 |
| ME | 20000 | jobs | - | - | 0.0 / 0 | 3.30 / 3.33 / 6.63, 3600 | - / - / -, 0 |
| idle | 20000 | io | 16.00 | 15.19 | 18720.2 / 19559 | 20.48 / 20.75 / 20.83, 4853 | 20.87 / 21.07 / 21.07, 42347 |
| idle | 20000 | storage_bus | 8.00 | 8.00 | 440.0 / 440 | - / - / -, 0 | 2.92 / 2.92 / 2.92, 28800 |
| idle | 20000 | fluid_storage_bus | 5.00 | 5.00 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 18000 |
| idle | 20000 | maintainer | 4.00 | 4.00 | 805.0 / 805 | 8.35 / 8.37 / 8.37, 122 | 8.35 / 8.37 / 8.37, 14278 |
| idle | 20000 | circuit | 0.17 | 0.17 | 391.0 / 391 | 40.10 / 40.10 / 40.10, 270 | - / - / -, 0 |
| ME | 50000 | io | 16.00 | 15.97 | 49669.2 / 49719 | 52.13 / 52.27 / 52.27, 12142 | 52.13 / 52.13 / 52.13, 899 |
| ME | 50000 | storage_bus | 8.00 | 8.00 | 2540.0 / 2540 | - / - / -, 0 | 7.28 / 7.30 / 7.30, 28800 |
| ME | 50000 | fluid_storage_bus | 8.00 | 8.00 | 540.0 / 540 | - / - / -, 0 | 3.12 / 3.13 / 3.13, 28800 |
| ME | 50000 | maintainer | 4.00 | 4.00 | 3805.0 / 3805 | - / - / -, 0 | 20.85 / 20.87 / 20.87, 11795 |
| ME | 50000 | circuit | 0.17 | 0.17 | 991.0 / 991 | - / - / -, 0 | - / - / -, 0 |
| ME | 50000 | jobs | - | - | 0.0 / 0 | 8.30 / 8.33 / 16.63, 3400 | - / - / -, 0 |
| 30-minute run | 5000 | io | 16.00 | 15.97 | 1601.4 / 4669 | 2.52 / 5.32 / 9.27, 590807 | 6.17 / 7.73 / 9.27, 1113142 |
| 30-minute run | 5000 | storage_bus | 2.92 | 2.92 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 315000 |
| 30-minute run | 5000 | fluid_storage_bus | 1.25 | 1.25 | 0.0 / 0 | - / - / -, 0 | 2.00 / 2.00 / 2.00, 135000 |
| 30-minute run | 5000 | maintainer | 1.68 | 1.68 | 0.0 / 0 | - / - / -, 0 | 5.00 / 5.00 / 5.00, 181800 |
| 30-minute run | 5000 | circuit | 0.17 | 0.17 | 91.0 / 91 | 10.10 / 10.10 / 10.10, 16200 | - / - / -, 0 |
| 30-minute run | 5000 | jobs | - | - | 0.0 / 0 | 0.50 / 0.83 / 1.63, 108000 | - / - / -, 0 |

The io backlog sampled every 5 s over the window:

* ME 100, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 18397 kB
* idle 100, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 19144 kB
* 10 networks 100, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 24298 kB
* 100 networks 100, io backlog every 5 s: 1184 1062 1032 867 786 770 843 950 877 801 773; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 99411 kB
* without ME entities 100, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 1553 kB
* ME 1000, io backlog every 5 s: 508 336 126 57 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 37295 kB
* idle 1000, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 38682 kB
* 10 networks 1000, io backlog every 5 s: 513 357 173 74 37 37 39 12 3 8 7; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 37692 kB
* 100 networks 1000, io backlog every 5 s: 1330 1296 1068 1006 1026 1006 1055 979 898 866 936; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 102862 kB
* without ME entities 1000, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 1553 kB
* ME 5000, io backlog every 5 s: 4475 4255 4159 3808 3286 3287 3137 2483 2837 2625 2499; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 110554 kB
* idle 5000, io backlog every 5 s: 3296 1653 1721 1103 1112 1148 1123 1131 1110 1128 1125; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 69412 kB
* 10 networks 5000, io backlog every 5 s: 4474 4277 4167 3837 3308 3325 3136 2506 2876 2597 2507; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 156122 kB
* 100 networks 5000, io backlog every 5 s: 4956 4794 4661 4256 4183 4013 3200 3794 3207 3273 3368; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 156387 kB
* without ME entities 5000, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 1553 kB
* ME 20000, io backlog every 5 s: 19704 19703 19585 19579 19565 19565 19313 19320 19284 19299 18947; storage bus: 440 440 440 440 440 440 440 440 440 440 440; mod heap 293311 kB
* idle 20000, io backlog every 5 s: 19559 19558 19134 19134 19134 19134 18296 18296 18296 18296 17877; storage bus: 440 440 440 440 440 440 440 440 440 440 440; mod heap 326693 kB
* without ME entities 20000, io backlog every 5 s: 0 0 0 0 0 0 0 0 0 0 0; storage bus: 0 0 0 0 0 0 0 0 0 0 0; mod heap 1553 kB
* ME 50000, io backlog every 5 s: 49704 49704 49704 49703 49711 49710 49713 49712 49586 49583 49564; storage bus: 2540 2540 2540 2540 2540 2540 2540 2540 2540 2540 2540; mod heap 1118843 kB
* 30-minute run 5000, io backlog every 5 s: 4475 4255 4159 3808 3286 3287 3137 2483 2837 2625 2499 2663 2604 2592 2609 2613 2625 2589 2602 2623 2593 2602 2622 2600 2593 2617 2607 2591 2611 2622 2588 2595 2598 2555 2570 2595 2566 2572 2586 2568 2567 2581 2570 2558 2579 2583 2560 2576 2597 2533 2485 2460 2433 2410 2424 2408 2415 2420 2414 2415 2409 2416 2409 2384 2382 2354 2359 2366 2356 2358 2372 2362 2365 2362 2359 2368 2363 2358 2361 2357 2363 2360 2361 2365 2362 2359 2361 2360 2362 2364 2224 2033 2075 2004 1967 1985 1800 1486 1464 1493 1489 1479 1476 1479 1480 1474 1476 1475 1480 1476 1476 1479 1474 1477 1477 1476 1474 1476 1476 1475 1475 1477 1478 1479 1471 1458 1449 1447 1448 1449 1449 1450 1448 1444 1449 1456 1453 1450 1447 1449 1450 1453 1450 1450 1450 1450 1450 1448 1451 1452 1454 1453 1452 1452 1450 1452 1453 1454 1452 1451 1451 1451 1452 1452 1452 1451 1453 1452 1452 1453 1451 1452 1451 1451 1451 1451 1450 1453 1452 1448 1445 1451 1451 1449 1452 1450 1448 1446 1450 1449 1455 1453 1334 1083 1096 1121 1123 1121 1124 1120 1125 1120 1120 1122 1120 1122 1121 1120 1120 1120 1120 1124 1124 1120 1121 1120 1121 1125 1120 1120 1120 1122 1120 1120 1120 1120 1120 1120 1121 1123 1120 1120 1121 1123 1121 1124 1120 1125 1120 1120 1122 1120 1122 1121 1120 1120 1120 1120 1124 1124 1120 1121 1120 1121 1125 1120 1120 1120 1122 1120 1120 1120 1120 1120 1120 1121 1123 1120 1120 1121 1123 1121 1124 1120 1125 1120 1120 1122 1120 1122 1121 1120 1120 1120 1120 1124 1124 1120 1121 1120 1121 1125 1120 1120 1120 1122 1120 1120 1120 1120 1120 1120 1121 1123 1120 1120 1121 1123 1121 1124 1120 1125 1120 1120 1122 1120 1122 1121 1120 1120 1120 1120 1124 1124 1120 1121 1120 1121 1125 1120 1120 1120 1122 1120 1120 1120 1120 1120 1120 1121 1123 1120 1120 1121 1123 1121 1124 1120 1125 1120 1120 1122 1120 1122 1121 1120 1120 1120 1120; storage bus: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0; mod heap 79718 kB

### The scene's machines at the end of the window

| Scene | N | Machines | Working | Waiting for ingredients | Output full | Other | Crafts of possible | Utilisation |
|---|---|---|---|---|---|---|---|---|
| ME | 100 | pair (5) | 5 | 0 | 0 | 0 | 450 / 450 | 100.0 % |
| ME | 100 | provider (9) | 0 | 8 | 1 | 0 | 74 / 895 | 8.3 % |
| idle | 100 | pair (5) | 0 | 0 | 0 | 5 | 0 / 0 | 0.0 % |
| idle | 100 | provider (9) | 0 | 9 | 0 | 0 | 0 / 895 | 0.0 % |
| 10 networks | 100 | pair (10) | 10 | 0 | 0 | 0 | 900 / 900 | 100.0 % |
| 10 networks | 100 | provider (25) | 0 | 15 | 10 | 0 | 740 / 1680 | 44.0 % |
| 100 networks | 100 | pair (100) | 100 | 0 | 0 | 0 | 9000 / 9000 | 100.0 % |
| 100 networks | 100 | provider (205) | 100 | 105 | 0 | 0 | 7232 / 9780 | 73.9 % |
| without ME entities | 100 | pair (5) | 0 | 5 | 0 | 0 | 0 / 450 | 0.0 % |
| ME | 1000 | pair (50) | 50 | 0 | 0 | 0 | 4500 / 4500 | 100.0 % |
| ME | 1000 | provider (45) | 9 | 35 | 1 | 0 | 1039 / 5932 | 17.5 % |
| idle | 1000 | pair (50) | 0 | 0 | 0 | 50 | 0 / 0 | 0.0 % |
| idle | 1000 | provider (45) | 0 | 45 | 0 | 0 | 0 / 5932 | 0.0 % |
| 10 networks | 1000 | pair (50) | 50 | 0 | 0 | 0 | 4500 / 4500 | 100.0 % |
| 10 networks | 1000 | provider (45) | 0 | 35 | 10 | 0 | 740 / 1930 | 38.3 % |
| 100 networks | 1000 | pair (100) | 100 | 0 | 0 | 0 | 9000 / 9000 | 100.0 % |
| 100 networks | 1000 | provider (205) | 100 | 105 | 0 | 0 | 7232 / 9780 | 73.9 % |
| without ME entities | 1000 | pair (50) | 0 | 50 | 0 | 0 | 0 / 4500 | 0.0 % |
| ME | 5000 | pair (250) | 250 | 0 | 0 | 0 | 22500 / 22500 | 100.0 % |
| ME | 5000 | provider (205) | 155 | 44 | 6 | 0 | 19625 / 29935 | 65.6 % |
| idle | 5000 | pair (250) | 0 | 0 | 0 | 250 | 0 / 0 | 0.0 % |
| idle | 5000 | provider (205) | 0 | 205 | 0 | 0 | 0 / 29935 | 0.0 % |
| 10 networks | 5000 | pair (250) | 250 | 0 | 0 | 0 | 22500 / 22500 | 100.0 % |
| 10 networks | 5000 | provider (205) | 49 | 155 | 1 | 0 | 3987 / 22405 | 17.8 % |
| 100 networks | 5000 | pair (200) | 200 | 0 | 0 | 0 | 18000 / 18000 | 100.0 % |
| 100 networks | 5000 | provider (205) | 100 | 105 | 0 | 0 | 7232 / 9780 | 73.9 % |
| without ME entities | 5000 | pair (250) | 0 | 250 | 0 | 0 | 0 / 22500 | 0.0 % |
| ME | 20000 | pair (1000) | 1000 | 0 | 0 | 0 | 85512 / 90000 | 95.0 % |
| ME | 20000 | provider (805) | 682 | 70 | 53 | 0 | 90087 / 119842 | 75.2 % |
| idle | 20000 | pair (1000) | 0 | 0 | 0 | 1000 | 0 / 0 | 0.0 % |
| idle | 20000 | provider (805) | 0 | 805 | 0 | 0 | 0 / 119842 | 0.0 % |
| without ME entities | 20000 | pair (1000) | 0 | 1000 | 0 | 0 | 0 / 90000 | 0.0 % |
| ME | 50000 | pair (2500) | 1667 | 0 | 833 | 0 | 125135 / 225000 | 55.6 % |
| ME | 50000 | provider (2005) | 797 | 170 | 1038 | 0 | 103982 / 298808 | 34.8 % |
| 30-minute run | 5000 | pair (250) | 250 | 0 | 0 | 0 | 675000 / 675000 | 100.0 % |
| 30-minute run | 5000 | provider (205) | 79 | 126 | 0 | 0 | 161508 / 898050 | 18.0 % |

### Load and the build burst

| Scene | N | Load (s) | First tick (ms) | Second tick | First second (sum / max) | Burst build 1000 (ms: loop / tick) | Burst remove 1000 | Plain build 1000 | Plain remove 1000 |
|---|---|---|---|---|---|---|---|---|---|
| ME | 100 | 0.14 | 1.4 | 1.8 | 26.5 / 3.4 | 70.8 / 71.0 | 390.4 / 390.9 | 22.3 / 22.4 | 7.5 / 7.6 |
| idle | 100 | 0.14 | 1.4 | 1.7 | 18.7 / 3.4 | 75.4 / 75.5 | 398.8 / 399.3 | 23.6 / 23.7 | 7.4 / 7.5 |
| 10 networks | 100 | 0.14 | 4.1 | 1.7 | 34.9 / 4.1 | 69.9 / 70.1 | 423.9 / 424.5 | 23.0 / 23.2 | 7.6 / 7.7 |
| 100 networks | 100 | 0.16 | 26.9 | 3.1 | 95.3 / 26.9 | 71.1 / 72.0 | 456.1 / 456.9 | 25.9 / 26.6 | 7.6 / 8.6 |
| without ME entities | 100 | 0.14 | 0.0 | 0.0 | 0.3 / 0.0 | - | - | - | - |
| ME | 1000 | 0.14 | 6.7 | 3.6 | 86.8 / 6.7 | 69.7 / 70.4 | 477.5 / 478.2 | 22.4 / 23.1 | 7.5 / 8.0 |
| idle | 1000 | 0.15 | 6.5 | 3.6 | 66.7 / 6.5 | 87.6 / 87.9 | 459.9 / 460.6 | 21.4 / 21.7 | 7.5 / 7.8 |
| 10 networks | 1000 | 0.15 | 9.5 | 2.5 | 83.9 / 9.5 | 72.7 / 73.2 | 495.4 / 496.5 | 23.3 / 24.3 | 7.7 / 8.6 |
| 100 networks | 1000 | 0.18 | 27.5 | 3.6 | 100.2 / 27.5 | 70.8 / 71.6 | 483.1 / 484.0 | 25.8 / 26.8 | 8.4 / 9.2 |
| without ME entities | 1000 | 0.14 | 0.0 | 0.0 | 0.3 / 0.0 | - | - | - | - |
| ME | 5000 | 0.27 | 36.8 | 18.7 | 197.1 / 36.8 | 75.5 / 76.4 | 847.5 / 848.7 | 22.4 / 23.4 | 7.7 / 8.8 |
| idle | 5000 | 0.26 | 35.2 | 17.2 | 133.4 / 35.2 | 72.4 / 73.1 | 734.0 / 734.5 | 25.2 / 25.8 | 7.7 / 8.2 |
| 10 networks | 5000 | 0.26 | 39.4 | 8.4 | 136.0 / 39.4 | 103.7 / 105.2 | 591.3 / 592.2 | 22.6 / 24.0 | 7.1 / 8.0 |
| 100 networks | 5000 | 0.28 | 50.6 | 8.9 | 142.6 / 50.6 | 73.5 / 74.4 | 625.2 / 625.9 | 24.7 / 25.6 | 7.6 / 8.5 |
| without ME entities | 5000 | 0.18 | 0.1 | 0.0 | 0.5 / 0.1 | - | - | - | - |
| ME | 20000 | 1.50 | 161.9 | 93.0 | 577.8 / 161.9 | 80.3 / 81.4 | 1625.5 / 1629.6 | 23.6 / 26.2 | 7.9 / 9.5 |
| idle | 20000 | 1.55 | 149.1 | 83.3 | 365.0 / 149.1 | 87.9 / 89.0 | 1679.9 / 1680.8 | 24.4 / 25.4 | 7.9 / 8.8 |
| without ME entities | 20000 | 0.30 | 0.0 | 0.0 | 0.8 / 0.0 | - | - | - | - |
| ME | 50000 | 12.57 | 477.7 | 255.3 | 1460.0 / 477.7 | 264.7 / 273.1 | 3775.8 / 3782.3 | 23.0 / 27.3 | 7.3 / 14.2 |

### Planner

#### Vanilla with Space Age

* 321 recipes on shortest paths of 345 usable: 243 processing patterns at chests, 78 crafting patterns at machines ({'assembling-machine-2': 3, 'biochamber': 1, 'chemical-plant': 2, 'cryogenic-plant': 1, 'electromagnetic-plant': 1, 'foundry': 2, 'oil-refinery': 1}), 0 with fluids but no machine; 305 items, 18 raw items and 5 raw fluids in stock, deepest tree 9, items per depth [15, 24, 47, 58, 64, 59, 24, 7, 7]; patterns the network cannot use: {'total': 8, 'fluid-box': 8}. Script time of the window with the jobs: 0.276 ms average, 1.38 99th percentile.

| Target (depth) | Amount | Result | Steps | Runs | Missing | Plan (ms) |
|---|---|---|---|---|---|---|
| fusion-generator (9) | 1 | missing | 26 | 8234 | 3 fluid/molten-iron,stone,fluid/fluoroketone-cold | 20.5 |
| fusion-generator (9) | 100 | missing | 26 | 822527 | 3 fluid/molten-iron,stone,fluid/fluoroketone-cold | 15.7 |
| fusion-reactor (9) | 1 | missing | 26 | 40201 | 3 fluid/molten-iron,stone,fluid/fluoroketone-cold | 20.8 |
| fusion-reactor (9) | 100 | missing | 26 | 4019484 | 6 fluid/molten-iron,stone,copper-ore,fluid/ammoniacal-solution | 22.3 |
| fusion-reactor-equipment (9) | 1 | missing | 35 | 69640 | 3 fluid/molten-iron,stone,fluid/fluoroketone-cold | 17.2 |
| fusion-reactor-equipment (9) | 100 | missing | 35 | 6962187 | 8 fluid/molten-iron,stone,copper-ore,fluid/ammoniacal-solution | 23.0 |
| me-256k-crafting-storage (9) | 1 | ok | 20 | 5038 | 0  | 21.1 |
| me-256k-crafting-storage (9) | 100 | ok | 20 | 503588 | 0  | 16.3 |
| promethium-science-pack (9) | 1 | missing | 26 | 171 | 1 stone | 21.6 |
| promethium-science-pack (9) | 100 | missing | 26 | 1498 | 1 stone | 21.6 |

| Job start of 10 | Result | ms |
|---|---|---|
| fusion-generator | missing | 8.9 |
| fusion-reactor | missing | 13.6 |
| fusion-reactor-equipment | missing | 11.5 |
| me-256k-crafting-storage | ok | 6.7 |
| promethium-science-pack | missing | 32.2 |
#### Gregtorio Continued (GregTech recipes)

* 2650 recipes on shortest paths of 3673 usable: 1658 processing patterns at chests, 992 crafting patterns at machines ({'assembling-machine-2': 1, 'bacterial-vat': 1, 'biochamber': 1, 'chemical-plant': 1, 'coke-oven': 1, 'component-assembly-line': 1, 'cryogenic-plant': 1, 'dimensionally-transcendent-plasma-forge': 2, 'electromagnetic-plant': 1, 'ev-alloy-blast-smelter': 4, 'ev-assembling-machine': 9, 'ev-autoclave': 1, 'ev-canning-machine': 3, 'ev-centrifuge': 1, 'ev-chemical-bath': 1, 'ev-circuit-assembler': 3, 'ev-cracker': 1, 'ev-cutting-machine': 2, 'ev-electric-blast-furnace': 6, 'ev-electrolyzer': 3, 'ev-extractor': 6, 'ev-fluid-solidifier': 14, 'ev-greenhouse': 1, 'ev-large-chemical-reactor': 14, 'ev-laser-engraver': 1, 'ev-microverse-projector': 1, 'ev-mixer': 2, 'ev-ore-washer': 3, 'ev-pyrolyse-oven': 1, 'ev-short-distillation-tower': 1, 'ev-tall-distillation-tower': 1, 'ev-vacuum-freezer': 2, 'fluid-nuclear-reactor': 1, 'foundry': 1, 'fusion-reactor-mk1': 1, 'fusion-reactor-mk2': 2, 'fusion-reactor-mk3': 1, 'fusion-reactor-mk4': 1, 'fusion-reactor-mk5': 1, 'godforge': 1, 'iv-alloy-blast-smelter': 1, 'iv-assembling-machine': 1, 'iv-chemical-bath': 1, 'iv-circuit-assembler': 1, 'iv-cutting-machine': 1, 'iv-electric-blast-furnace': 2, 'iv-extractor': 3, 'iv-fluid-shaper': 1, 'iv-industrial-mixer': 1, 'iv-large-chemical-reactor': 2, 'iv-short-distillation-tower': 1, 'iv-tall-distillation-tower': 1, 'large-heat-exchanger': 1, 'luv-assembling-machine': 1, 'luv-assembly-line': 1, 'luv-autoclave': 1, 'luv-circuit-assembly-line': 1, 'luv-electric-blast-furnace': 2, 'luv-extractor': 1, 'luv-fluid-solidifier': 1, 'luv-large-chemical-reactor': 1, 'luv-laser-engraver': 1, 'luv-mixer': 1, 'max-alloy-blast-smelter': 1, 'max-assembling-machine': 2, 'max-electric-blast-furnace': 6, 'max-extractor': 2, 'max-fluid-solidifier': 8, 'max-laser-engraver': 1, 'max-mixer': 1, 'max-vacuum-freezer': 1, 'neutron-activator': 1, 'oil-refinery': 1, 'water-purification-plant': 1, 'zpm-assembly-line': 2}), 0 with fluids but no machine; 2363 items, 193 raw items and 33 raw fluids in stock, deepest tree 32, items per depth [104, 62, 57, 96, 70, 105, 103, 113, 129, 137, 136, 150, 97, 40, 37, 85, 91, 55, 40, 54, 94, 87, 83, 74, 105, 54, 36, 32, 18, 12, 5, 2]; patterns the network cannot use: {'total': 41, 'stack': 18, 'fluid-box': 23}. Script time of the window with the jobs: 0.259 ms average, 1.13 99th percentile.

| Target (depth) | Amount | Result | Steps | Runs | Missing | Plan (ms) |
|---|---|---|---|---|---|---|
| eternity-wire (32) | 1 | missing | 3 | 3 | 2 eternity-dust,fluid/argon | 480.6 |
| eternity-wire (32) | 100 | missing | 3 | 150 | 2 eternity-dust,fluid/argon | 447.8 |
| eternity-ingot (31) | 1 | missing | 2 | 2 | 2 eternity-dust,fluid/argon | 437.4 |
| eternity-ingot (31) | 100 | missing | 2 | 200 | 2 eternity-dust,fluid/argon | 489.8 |
| uxv-assembling-machine (31) | 1 | missing | 5 | 7 | 8 uxv-conveyor-module,fluid/molten-spacetime,fluid/molten-flerovium,fluid/excited-dimensionally-transcendent-crude-catalyst | 489.7 |
| uxv-assembling-machine (31) | 100 | missing | 5 | 360 | 8 uxv-conveyor-module,fluid/molten-spacetime,fluid/molten-flerovium,fluid/excited-dimensionally-transcendent-crude-catalyst | 482.2 |
| uxv-chemical-bath (31) | 1 | missing | 5 | 32 | 9 bronze-ingot,iron-plate,tin-plate,glass-dust | 404.1 |
| uxv-chemical-bath (31) | 100 | missing | 5 | 255 | 9 bronze-ingot,iron-plate,tin-plate,glass-dust | 349.2 |
| uxv-circuit-assembler (31) | 1 | missing | 5 | 7 | 8 uxv-conveyor-module,fluid/molten-spacetime,fluid/molten-flerovium,fluid/excited-dimensionally-transcendent-crude-catalyst | 401.1 |
| uxv-circuit-assembler (31) | 100 | missing | 5 | 360 | 8 uxv-conveyor-module,fluid/molten-spacetime,fluid/molten-flerovium,fluid/excited-dimensionally-transcendent-crude-catalyst | 395.0 |

| Job start of 10 | Result | ms |
|---|---|---|
| eternity-wire | missing | 281.6 |
| eternity-ingot | missing | 254.8 |
| uxv-assembling-machine | missing | 284.0 |
| uxv-chemical-bath | missing | 191.3 |
| uxv-circuit-assembler | missing | 252.4 |

### Long run (30 minutes at 5000)

| Minute | Script avg | 99th | Worst | Ticks over 5 ms | GC avg | Mod heap (kB) | Backlogs io / storage bus / fluid / maintainer / circuit |
|---|---|---|---|---|---|---|---|
| 5 | 1.331 | 3.38 | 37.1 | 59 | 0.093 | 99189 | 2415 / 0 / 0 / 0 / 91 |
| 10 | 1.151 | 3.11 | 36.4 | 51 | 0.091 | 90515 | 1475 / 0 / 0 / 0 / 91 |
| 15 | 1.051 | 2.94 | 38.1 | 49 | 0.084 | 116457 | 1448 / 0 / 0 / 0 / 91 |
| 20 | 0.981 | 2.84 | 45.1 | 47 | 0.081 | 75619 | 1120 / 0 / 0 / 0 / 91 |
| 25 | 0.959 | 2.84 | 35.1 | 44 | 0.087 | 70669 | 1120 / 0 / 0 / 0 / 91 |

At the end of the run: mod heap 79718 kB.

### Profiles


#### Profile at 1000 (inclusive ms per tick of the window, calls per tick, µs per call; wrapper overhead 0.88 µs per call)

| Function | ms per tick | Calls per tick | µs per call |
|---|---|---|---|
| `schedule.M.run` | 1.1455 | 5.00 | 229.1 |
| `io.M.on_tick` | 0.9624 | 1.00 | 962.4 |
| `io.visit` | 0.9167 | 13.65 | 67.2 |
| `io.M.interface_step` | 0.4352 | 4.90 | 88.8 |
| `io.M.bus_step` | 0.3912 | 8.75 | 44.7 |
| `autocraft.M.on_tick` | 0.2821 | 1.00 | 282.1 |
| `circuit.on_tick` | 0.1558 | 1.00 | 155.8 |
| `circuit.visit_circuit` | 0.1372 | 0.17 | 823.2 |
| `network.M.extract_to` | 0.1330 | 5.92 | 22.5 |
| `io.import_items` | 0.1305 | 3.80 | 34.4 |
| `network.insert_key` | 0.1151 | 7.13 | 16.2 |
| `circuit.circuit_step` | 0.1038 | 0.15 | 691.9 |
| `network.M.insert_stack` | 0.1018 | 2.95 | 34.5 |
| `io.interface_sides` | 0.1002 | 4.90 | 20.5 |
| `network.extract_key` | 0.0995 | 7.81 | 12.7 |
| `network.M.active_of` | 0.0937 | 15.16 | 6.2 |
| `io.export_items` | 0.0834 | 2.96 | 28.2 |
| `network.M.insert` | 0.0730 | 2.97 | 24.6 |
| `autocraft.maintenance` | 0.0723 | 0.50 | 144.6 |
| `autocraft.scan_provider` | 0.0701 | 0.50 | 140.1 |
| `io.M.fluid_bus_step` | 0.0658 | 2.77 | 23.8 |
| `autocraft.step_jobs` | 0.0479 | 1.00 | 47.9 |
| `storagebus.M.on_tick` | 0.0424 | 1.00 | 42.4 |
| `autocraft.job_step` | 0.0413 | 0.50 | 82.7 |
| `io.export_side` | 0.0405 | 1.54 | 26.3 |
| `network.M.network_of` | 0.0388 | 17.27 | 2.2 |
| `network.M.extract_fluid` | 0.0383 | 2.25 | 17.0 |
| `network.M.usable` | 0.0378 | 35.58 | 1.1 |
| `network.lookups` | 0.0332 | 15.69 | 2.1 |
| `circuit.signals_of` | 0.0307 | 0.17 | 184.1 |
| `circuit.network_signals` | 0.0304 | 0.02 | 1825.3 |
| `network.M.storable` | 0.0234 | 3.43 | 6.8 |
| `schedule.M.at` | 0.0226 | 15.27 | 1.5 |
| `network.M.insert_fluid` | 0.0221 | 0.73 | 30.2 |
| `fluid-storagebus.M.on_tick` | 0.0184 | 1.00 | 18.4 |
| `autocraft.on_arrival` | 0.0164 | 7.13 | 2.3 |
| `network.M.insert_partial` | 0.0149 | 0.48 | 31.2 |
| `io.target_of` | 0.0148 | 8.75 | 1.7 |
| `storagebus.M.visit` | 0.0130 | 0.58 | 22.3 |
| `network.moved_key` | 0.0129 | 14.94 | 0.9 |

Engine calls and window data (µs per call):

| Call | µs |
|---|---|
| chest48.get_inventory | 0.5 |
| chest48.get_contents | 0.3 |
| inv.get_item_count{name} | 0.6 |
| inv.get_insertable_count{name} | 0.6 |
| inv.insert+remove 10 | 1.4 |
| inv[i] read + valid_for_read | 0.4 |
| find_entities_filtered{position} | 2.3 |
| entity.valid + direction | 0.3 |
| fluidbox[1] read | 2.1 |
| get_fluid_segment_id | 0.4 |
| get_fluid_segment_contents | 0.6 |
| fluidbox.get_capacity | 0.3 |
| insert_fluid+remove_fluid 100 | 1.4 |
| long segment: get_fluid_segment_contents | 0.6 |
| long segment: insert_fluid+remove_fluid 100 | 1.6 |
| chest800.get_contents | 18.8 |
| chest800.get_item_count{name} | 1.9 |
| chest800.get_insertable_count{name} | 1.0 |
| section.filters = 405 signals | 280.6 |
| section.filters = 100 signals (qualities) | 61.6 |
| section.filters = 400 signals (qualities) | 278.9 |
| section.filters = 700 signals (qualities) | 577.2 |
| section.filters = 1000 signals (qualities) | 990.5 |
| storage API: count | 0.5 |
| storage API: insert 10 + extract 10 (iron-plate) | 9.6 |
| storage API: can_insert 1000 (iron-plate) | 2.3 |
| storage API: can_insert 1000 (a new item type) | 3.3 |
| storage API: extract_to a chest 10 + insert back | 14.6 |
| storage API: can_insert_fluid 1000 (water) | 2.3 |
| storage API: insert_fluid 100 + extract_fluid 100 (water) | 13.9 |
| circuit interface update (no filter, remote) | 907.7 |
| circuit interface update (5 filters, remote) | 131.6 |
| remote.call count (empty work) | 3.2 |
| window: terminal entries (all, by count) | 6522.6 |
| window: terminal entries (items, by name) | 7677.7 |
| window: terminal entries (search 'iron') | 2002.6 |
| window: terminal craft preview (100) | 884.4 |
| window: terminal jobs | 81.4 |
| window: terminal cells | 2847.1 |
| window: interface data (get_interface) | 40.4 |
| window: bus data (bus_info) | 9.1 |
| window: storage bus data (info) | 17.3 |
| window: drive data (drive) | 680.3 |
| window: maintainer data (get_maintainer) | 6.2 |
| window: circuit interface data (get_circuit) | 8.4 |
| window: provider data (provider_info) | 126.5 |
| window: crafting CPU data (group_info) | 30.7 |
| window: controller data (network) | 89.3 |
| build one import bus (raise_built) | 157.2 |
| remove one import bus (raise_destroy) | 121.6 |
| graph rebuild (on_configuration_changed) | 193278.0 |

#### Profile at 5000 (inclusive ms per tick of the window, calls per tick, µs per call; wrapper overhead 0.92 µs per call)

| Function | ms per tick | Calls per tick | µs per call |
|---|---|---|---|
| `schedule.M.run` | 1.6242 | 5.00 | 324.8 |
| `io.M.on_tick` | 1.2948 | 1.00 | 1294.8 |
| `io.visit` | 1.2114 | 16.00 | 75.7 |
| `io.M.interface_step` | 0.6325 | 6.68 | 94.7 |
| `autocraft.M.on_tick` | 0.4638 | 1.00 | 463.8 |
| `io.M.bus_step` | 0.4532 | 9.32 | 48.6 |
| `network.insert_key` | 0.2328 | 7.69 | 30.3 |
| `circuit.on_tick` | 0.2211 | 1.00 | 221.1 |
| `network.M.insert_stack` | 0.1750 | 3.91 | 44.8 |
| `autocraft.step_jobs` | 0.1673 | 1.00 | 167.3 |
| `circuit.visit_circuit` | 0.1644 | 0.17 | 986.4 |
| `io.import_items` | 0.1607 | 3.81 | 42.1 |
| `autocraft.job_step` | 0.1602 | 1.00 | 160.2 |
| `io.interface_sides` | 0.1553 | 6.68 | 23.2 |
| `network.M.extract_to` | 0.1494 | 6.48 | 23.1 |
| `circuit.circuit_step` | 0.1290 | 0.15 | 860.3 |
| `storagebus.M.on_tick` | 0.1257 | 1.00 | 125.7 |
| `network.extract_key` | 0.1183 | 7.73 | 15.3 |
| `network.M.active_of` | 0.1174 | 20.68 | 5.7 |
| `io.M.fluid_bus_step` | 0.0871 | 3.50 | 24.9 |
| `io.export_items` | 0.0846 | 2.94 | 28.8 |
| `network.M.insert` | 0.0696 | 1.89 | 36.8 |
| `autocraft.maintenance` | 0.0680 | 0.50 | 136.0 |
| `autocraft.scan_provider` | 0.0658 | 0.50 | 131.7 |
| `storagebus.M.visit` | 0.0598 | 2.92 | 20.5 |
| `network.M.network_of` | 0.0547 | 26.35 | 2.1 |
| `network.M.insert_partial` | 0.0524 | 1.30 | 40.3 |
| `io.export_side` | 0.0520 | 1.88 | 27.6 |
| `network.M.usable` | 0.0473 | 47.88 | 1.0 |
| `network.M.insert_fluid` | 0.0465 | 0.59 | 79.5 |
| `network.M.extract_fluid` | 0.0460 | 2.33 | 19.7 |
| `circuit.visit_maintainer` | 0.0402 | 1.68 | 23.9 |
| `fluid-storagebus.M.on_tick` | 0.0384 | 1.00 | 38.4 |
| `schedule.M.at` | 0.0378 | 22.02 | 1.7 |
| `network.lookups` | 0.0356 | 16.01 | 2.2 |
| `network.M.storable` | 0.0334 | 5.21 | 6.4 |
| `circuit.signals_of` | 0.0327 | 0.17 | 196.4 |
| `circuit.network_signals` | 0.0325 | 0.02 | 1950.1 |
| `network.M.can_insert_fluid` | 0.0265 | 0.59 | 45.2 |
| `fluid-storagebus.M.visit` | 0.0254 | 1.25 | 20.3 |

Engine calls and window data (µs per call):

| Call | µs |
|---|---|
| chest48.get_inventory | 0.6 |
| chest48.get_contents | 0.4 |
| inv.get_item_count{name} | 0.6 |
| inv.get_insertable_count{name} | 3.8 |
| inv.insert+remove 10 | 5.6 |
| inv[i] read + valid_for_read | 2.7 |
| find_entities_filtered{position} | 1.9 |
| entity.valid + direction | 0.3 |
| fluidbox[1] read | 0.5 |
| get_fluid_segment_id | 0.3 |
| get_fluid_segment_contents | 0.6 |
| fluidbox.get_capacity | 0.3 |
| insert_fluid+remove_fluid 100 | 1.4 |
| long segment: get_fluid_segment_contents | 0.6 |
| long segment: insert_fluid+remove_fluid 100 | 1.4 |
| chest800.get_contents | 15.0 |
| chest800.get_item_count{name} | 1.1 |
| chest800.get_insertable_count{name} | 1.1 |
| section.filters = 405 signals | 279.6 |
| section.filters = 100 signals (qualities) | 67.8 |
| section.filters = 400 signals (qualities) | 278.8 |
| section.filters = 700 signals (qualities) | 605.9 |
| section.filters = 1000 signals (qualities) | 989.7 |
| storage API: count | 0.5 |
| storage API: insert 10 + extract 10 (iron-plate) | 14.8 |
| storage API: can_insert 1000 (iron-plate) | 5.8 |
| storage API: can_insert 1000 (a new item type) | 3.4 |
| storage API: extract_to a chest 10 + insert back | 19.8 |
| storage API: can_insert_fluid 1000 (water) | 17.5 |
| storage API: insert_fluid 100 + extract_fluid 100 (water) | 42.3 |
| circuit interface update (no filter, remote) | 973.6 |
| circuit interface update (5 filters, remote) | 109.5 |
| remote.call count (empty work) | 3.1 |
| window: terminal entries (all, by count) | 6828.9 |
| window: terminal entries (items, by name) | 5838.3 |
| window: terminal entries (search 'iron') | 3577.8 |
| window: terminal craft preview (100) | 2812.9 |
| window: terminal jobs | 693.6 |
| window: terminal cells | 14947.8 |
| window: interface data (get_interface) | 41.7 |
| window: bus data (bus_info) | 10.0 |
| window: storage bus data (info) | 17.3 |
| window: drive data (drive) | 562.7 |
| window: maintainer data (get_maintainer) | 6.3 |
| window: circuit interface data (get_circuit) | 4.5 |
| window: provider data (provider_info) | 131.6 |
| window: crafting CPU data (group_info) | 33.4 |
| window: controller data (network) | 461.9 |
| build one import bus (raise_built) | 164.1 |
| remove one import bus (raise_destroy) | 461.0 |
| graph rebuild (on_configuration_changed) | 915500.1 |

#### Profile at 20000 (inclusive ms per tick of the window, calls per tick, µs per call; wrapper overhead 0.85 µs per call)

| Function | ms per tick | Calls per tick | µs per call |
|---|---|---|---|
| `schedule.M.run` | 3.4832 | 5.00 | 696.6 |
| `io.M.on_tick` | 2.8406 | 1.00 | 2840.6 |
| `io.visit` | 2.7352 | 16.00 | 170.9 |
| `io.M.interface_step` | 1.3783 | 6.36 | 216.7 |
| `io.M.bus_step` | 1.1980 | 9.64 | 124.3 |
| `network.insert_key` | 1.1211 | 18.51 | 60.6 |
| `autocraft.M.on_tick` | 0.7208 | 1.00 | 720.8 |
| `network.M.insert_stack` | 0.6515 | 10.08 | 64.6 |
| `io.import_items` | 0.5173 | 3.85 | 134.3 |
| `storagebus.M.on_tick` | 0.3846 | 1.00 | 384.6 |
| `autocraft.step_jobs` | 0.3548 | 1.00 | 354.8 |
| `io.M.fluid_bus_step` | 0.3518 | 3.68 | 95.7 |
| `autocraft.job_step` | 0.3461 | 1.00 | 346.1 |
| `network.extract_key` | 0.3171 | 7.97 | 39.8 |
| `io.interface_sides` | 0.3164 | 6.36 | 49.7 |
| `network.M.extract_to` | 0.2980 | 5.97 | 50.0 |
| `network.M.insert_fluid` | 0.2934 | 1.39 | 210.7 |
| `circuit.on_tick` | 0.2829 | 1.00 | 282.9 |
| `network.M.insert_partial` | 0.2341 | 4.35 | 53.9 |
| `network.M.insert` | 0.2148 | 2.69 | 79.7 |
| `network.extract_order` | 0.1637 | 7.97 | 20.5 |
| `io.export_items` | 0.1616 | 2.90 | 55.7 |
| `storagebus.M.visit` | 0.1611 | 8.00 | 20.1 |
| `network.M.active_of` | 0.1594 | 25.25 | 6.3 |
| `circuit.visit_circuit` | 0.1569 | 0.17 | 941.5 |
| `io.tank_to_network` | 0.1548 | 0.56 | 278.6 |
| `fluid-storagebus.M.on_tick` | 0.1444 | 1.00 | 144.4 |
| `network.M.can_insert_fluid` | 0.1385 | 1.39 | 99.5 |
| `network.room_for` | 0.1260 | 1.40 | 90.3 |
| `circuit.circuit_step` | 0.1206 | 0.15 | 803.9 |
| `network.M.extract_fluid` | 0.1056 | 2.43 | 43.4 |
| `fluid-storagebus.M.visit` | 0.1026 | 5.00 | 20.5 |
| `circuit.visit_maintainer` | 0.0933 | 4.00 | 23.3 |
| `network.M.storable` | 0.0837 | 14.43 | 5.8 |
| `io.export_side` | 0.0819 | 1.59 | 51.4 |
| `network.M.network_of` | 0.0784 | 39.75 | 2.0 |
| `network.holders` | 0.0778 | 19.91 | 3.9 |
| `autocraft.find_crafter` | 0.0748 | 3.31 | 22.6 |
| `network.M.usable` | 0.0745 | 73.99 | 1.0 |
| `autocraft.maintenance` | 0.0719 | 0.50 | 143.9 |

Engine calls and window data (µs per call):

| Call | µs |
|---|---|
| chest48.get_inventory | 0.8 |
| chest48.get_contents | 0.3 |
| inv.get_item_count{name} | 0.6 |
| inv.get_insertable_count{name} | 0.6 |
| inv.insert+remove 10 | 1.7 |
| inv[i] read + valid_for_read | 0.4 |
| find_entities_filtered{position} | 2.1 |
| entity.valid + direction | 0.3 |
| stack: prototype+spoil+item+health+tags (M.storable) | 0.7 |
| fluidbox[1] read | 0.6 |
| get_fluid_segment_id | 0.3 |
| get_fluid_segment_contents | 0.7 |
| fluidbox.get_capacity | 0.3 |
| insert_fluid+remove_fluid 100 | 1.5 |
| long segment: get_fluid_segment_contents | 0.7 |
| long segment: insert_fluid+remove_fluid 100 | 1.5 |
| chest800.get_contents | 15.7 |
| chest800.get_item_count{name} | 1.1 |
| chest800.get_insertable_count{name} | 1.1 |
| section.filters = 405 signals | 305.4 |
| section.filters = 100 signals (qualities) | 68.2 |
| section.filters = 400 signals (qualities) | 298.2 |
| section.filters = 700 signals (qualities) | 628.2 |
| section.filters = 1000 signals (qualities) | 1206.9 |
| storage API: count | 0.4 |
| storage API: insert 10 + extract 10 (iron-plate) | 43.4 |
| storage API: can_insert 1000 (iron-plate) | 26.3 |
| storage API: can_insert 1000 (a new item type) | 4.1 |
| storage API: extract_to a chest 10 + insert back | 44.2 |
| storage API: can_insert_fluid 1000 (water) | 70.4 |
| storage API: insert_fluid 100 + extract_fluid 100 (water) | 160.9 |
| circuit interface update (no filter, remote) | 928.2 |
| circuit interface update (5 filters, remote) | 111.3 |
| remote.call count (empty work) | 2.9 |
| window: terminal entries (all, by count) | 6550.9 |
| window: terminal entries (items, by name) | 7298.5 |
| window: terminal entries (search 'iron') | 2131.4 |
| window: terminal craft preview (100) | 2668.7 |
| window: terminal jobs | 1550.2 |
| window: terminal cells | 57377.9 |
| window: interface data (get_interface) | 46.9 |
| window: bus data (bus_info) | 10.1 |
| window: storage bus data (info) | 17.3 |
| window: drive data (drive) | 592.0 |
| window: maintainer data (get_maintainer) | 6.5 |
| window: circuit interface data (get_circuit) | 5.6 |
| window: provider data (provider_info) | 151.7 |
| window: crafting CPU data (group_info) | 37.6 |
| window: controller data (network) | 3265.8 |
| build one import bus (raise_built) | 163.3 |
| remove one import bus (raise_destroy) | 1982.5 |
| graph rebuild (on_configuration_changed) | 3748020.1 |


### The premise of the issue, checked

The issue was written from the 0.3.0 numbers of this page, not from a measurement of the scheduler. Checked against
the code (`scripts/fork-me-schedule.lua`, `fork-me-io.lua`) and the counters:

* **The budget is a constant.** True: 16 interface and bus visits per tick at every size (the setting), 8 per
  storage bus side, 4 maintainer checks, 10 circuit updates per second, 1 crafting job step per tick. At 100 the
  interfaces and buses need 2.5 visits per tick, at 1000 13.7, at 5000 the budget is used in every tick and
  3370 blocks wait in the backlog on average (4669 at most); at 20 000 19435
  wait, at 50 000 49669. But the time is not constant: 1.394 ms at 5000, 2.948 at
  20 000, 6.782 at 50 000, because a visit does the work of the ticks since the block's last visit (an
  interface handles 8 slots per 15 ticks of waiting, a bus moves 256 items per second of waiting): the budget caps
  the visits, not the work, and the work follows the throughput.
* **"A busy block is served about every 5 s at 5000."** True, and measured for the first time: a block that moved
  all it was allowed to is due again after 15 ticks, but it is visited again after 4.75 s (median),
  5.75 s (99th percentile), 5.85 s at worst; at 1000 after 0.38 / 0.80 s, at 100 after
  the 15 ticks. At 20 000: 20.77 / 21.02 s, at 50 000: 52.03 /
  52.27 s. The reason is the backlog: every block that is due and does not fit waits in **one**
  first-in-first-out list, busy and idle alike, and a wake does nothing for a block already in it (`Sched.wake`
  returns), so the interval of every block is about (the blocks due per tick) / 16, whatever the block does. The
  `pair` machines of the scene still run at 100 % at 5000: the catch-up (a bus moves its speed times
  the ticks since its last visit) hides the interval as long as the chest or machine on the other side holds what
  piles up. At 20 000 they run at 95 %, at 50 000 at 56 %.
* **Where idle blocks go.** They stay in the same queue. A block that found nothing doubles its interval up to the
  idle limit (300 ticks, the setting; never longer than the round robin of 0.2.0 took, `Sched.idle_limit`) and is
  visited at that interval forever, from the same budget: at 5000, 5.5 of the 16 visits per tick find
  nothing to do (34 % of all visits), and the **idle** scene, where nothing can move at all, still
  costs 0.846 ms per tick against 1.394 for the working scene: all 16 visits per tick find nothing,
  the storage buses are read every 2 s whether they changed or not (2.9 reads per tick), the maintainers checked
  every 5 s (1.7 per tick), one provider rescanned every 2 ticks, and the circuit interfaces written in turns.
* **The other budgets saturate too.** At 20 000 the 2000 storage buses are read every 2.92 s (8 reads per
  tick), so a storage bus sees a chest change after up to 2.82 s (the target of issue #5 was 2 s), the
  2000 level maintainers are checked every 8.35 s (4 per tick) with 805 waiting, and
  a maintainer whose stock was taken reacts after 3.38 s (median; one of the five probes not within
  60 s): its wake finds it in the backlog already, where a wake does nothing, and its job needs a free CPU. The 400
  circuit interfaces are each written every 40.10 s.
* **Memory.** The mod's Lua heap is 108 MB at 5000 and 286 MB at 20 000 (the records of the
  blocks, the cells' item tables, the lookups), the save 6.7 MB; the long run below says whether it grows.
* **What the backlog does.** It serialises everything that is due beyond the budget, each unit once, in the order
  the units came due. There is no priority of busy over idle units and none for a woken unit; its length was not
  reported anywhere (the counters do now). The circuit interfaces show the same effect in small: 100 interfaces at
  10 updates per second are each written every 10.10 s (the "at most once per 60 ticks" of the code
  never applies), with 91 of them waiting at any time.
* **Jobs.** One job step per tick, each job at most every 20 ticks, catch-up at most 3 steps' worth: the 50 jobs at
  5000 are stepped every 0.82 s (full speed through the catch-up); at 20 000 the 200 jobs every
  3.30 s, which is 30 % of their speed, at 50 000 the 500 jobs every 8.30 s.
* **Several networks.** The queue is one for the whole map, so 100 networks of 50 blocks have the same service
  interval as one network of 5000 (4.92 s median), but they cost less per tick
  (1.092 against 1.394 ms): the storage engine's lists are shorter in a small network (the
  variety of 855 item types sits in the first network only, which flatters the number a little).

So the issue's first point stands, including its number; what it did not say is that the idle blocks are the ones
spending the budget, and that the lever is not "more visits" but **who gets a visit**: idle blocks must leave the
budget, and the budget must follow the load by a time-free rule.

### What the new scenes show

* **Long run** (30 minutes at 5000): the script time falls from 1.331 ms in the first five minutes to
  0.959 in the last (the scene's sources run dry and more blocks go idle), the backlog shrinks with them,
  the garbage collector's average stays at 0.087 ms and the mod's Lua heap moves between 69 and
  114 MB with the collector's cycles: nothing grows.
* **Planner.** Vanilla with Space Age: 321 recipes as patterns, trees of depth 9, a plan of the deepest
  items costs 20.8 ms (35 steps), and the crafting tab computes such a plan at every refresh of
  its preview. Gregtorio Continued: 2650 recipes at 75 kinds of machines, trees of depth
  32, and a plan of one of the deepest items costs **437.4 ms** although it stops after
  5 steps at materials the scene cannot make (products with a chance, and 41 patterns
  whose machines' fluid boxes do not fit the recipe as the scene placed them): the planner walks every pattern of
  the network and copies the stock per alternative before it finds that out. Every refresh of the crafting tab's
  preview computes such a plan (lever 11).
* **Engine share.** The ME entities cost the engine 0.36 ms per tick at 5000 and 0.25
  at 20 000 (the scene's whole update minus its script time, against the same scene with every ME entity removed
  before anything was registered): the 2000 hidden side tanks of the interfaces in the fluid system, 20 000 electric
  consumers, the lamps.
* **Load.** Loading the 5000 save takes 0.3 s, the 20 000 save 1.5 s, the 50 000 save
  12.6 s (script.dat alone is most of it: the records of every block, the cells' item tables); the first
  tick after the load costs 37 / 162 / 478 ms.
* **50 000.** The machine builds and runs the scene (a minute to build, 15.1 MB save, 1093 MB of
  Lua heap, 2667 of 3595 ticks over 5 ms); a busy block is visited every 52.03 s, the storage buses
  are read every 7.28 s, the maintainers checked every 20.85 s, the 1000 circuit interfaces
  were not all written once in the window, and 833 of the 2500 `pair` machines stand with a full output. This is
  where the constant budget ends; the issue's size target needs lever 2.

### Targets of issue #38, confirmed or corrected

| Target | 0.3.0 measured here | Verdict |
|---|---|---|
| average script time at 5000: at most 0.6 ms | 1.394 ms (the game client and the browser were running: 1.26 to 1.41 in the quieter runs of 0.3.0) | kept: in the profile 68 % of the mod's tick goes to the interface and bus visits, a third of which find nothing (plan 1), and the visit itself has about 20 µs of lookups and table churn to lose (plan 3) |
| average at 20 000 / 50 000: at most 1.5 / 3 ms | 2.948 / 6.782 ms | kept. The constant budget does not bound the time: a visit moves what its block gathered since the last one (the catch-up, up to 600 ticks' worth), so the work per tick follows the throughput of the scene and the per-visit cost grows with the storage engine's lists; the idle variant at 20 000 costs 1.382 ms because the storage buses (2000 at 8 reads per tick) and the maintainers (2000 at 4 checks per tick) saturate their budgets too. The target is read together with the service target: **at most 1.5 ms at 20 000 and 3 ms at 50 000 while no machine of the scenes waits for its bus** |
| idle network at 5000: at most 0.1 ms | 0.846 ms | kept as a direction, corrected to **at most 0.2 ms**: 0.1 ms leaves no room for what has no event: the storage bus reads (500 buses at 2 s are 4 reads per tick of about 20 µs), the maintainers' checks of circuit conditions and the provider rescans |
| 99th percentile at 5000: at most 2 ms | 3.64 ms | kept |
| ticks over 5 ms at 5000, the mod's own time: none | 12 per minute | corrected to **none from the mod's own work**: the Lua garbage collector's steps (up to 40 ms in one tick, `luaGarbageIncremental`) are the engine's scheduling of the collector; less garbage per visit (plan 4) shortens them, the ticks themselves cannot be promised. The mod's own spikes are the section writes of unfiltered circuit interfaces (0.99 ms for 1000 signals in the engine) on a busy tick |
| worst service interval of a busy block at every size: at most 2 s | 5.75 s at 5000, 21.02 s at 20 000, 52.27 s at 50 000 (99th percentiles) | replaced (pull request 2) by what the interval stood for: **no machine in the scenes waits for its bus, a block is visited before the buffer on its other side runs full or empty, and a woken block is visited within a few ticks**. A uniform period for every busy block was built and measured first and dropped: it cost 70 % more script time at 5000 and moved nothing more. The intervals stay a reported measure of the counters |
| machines waiting for their bus: none in the scenes | `pair` machines at 100 / 95 / 56 % | kept |
| cost per moved item: at most 5 ns | **0.50 µs** of script time per moved item at 5000 (fluid and crafting included), against 0.21 µs of entity update per item for the 5000 inserters of the reference scene: 2.4 times. (The 7.6 and 3.4 ns of the 0.3.0 page divided milliseconds per tick by items per second; the ratio was right, the unit was not.) | corrected to **at most 0.33 µs per moved item** (the issue's 5 ns in the same convention: two thirds of today) |
| Lua garbage per tick at 5000: at most half | 0.092 ms | kept |
| a blueprint of 1000 blocks built or removed: no tick over 16 ms | build 75 ms, removal **848 ms** (1000 plain chests: 22 and 8 ms, the mod's handlers included) | kept for the build as a direction (**at most 30 ms**: 1000 events the engine delivers one by one, each with its registration), **corrected for the removal to at most 50 ms**. The removal's problem is one full search of the network per removed cable (plan 5) |
| graph rebuild on a mod update at 5000: at most 0.3 s | 0.92 s | kept |
| an open terminal on the full network: no tick over 2 ms because of it | the sorted contents list behind it costs **6.8 ms** per refresh (every 60 ticks while the window is open), the cells tab 14.9 ms, the crafting preview 2.8 ms; the GUI work on top is not measurable headless | kept for the data side (**at most 0.5 ms per refresh when nothing changed, 2 ms when everything did**); the GUI side is the maintainer's in-game test |
| load: the first ticks after loading | 37 and 19 ms in the first two ticks at 5000, 162 ms at 20 000 | new target: **no tick over 16 ms after a load at 20 000** |
| several networks | 100 networks of 50 cost 1.092 ms against 1.394 for one of 5000 | new target: **no number of the single network gets worse when the same blocks are split over 100 networks** (the per-network tables must stay cheap) |

### The ranked plan

Each lever with its expected gain from the profile, its risk for saves and its order. One lever or one closely
related group per pull request; a lever whose measured gain is under 5 % of the script time is dropped and recorded
here as tried.

| # | Lever | What changes | Expected gain (from the profile) | Risk for saves | Pull request |
|---|---|---|---|---|---|
| 1 | **Idle blocks leave the budget.** A block that found nothing for its idle limit goes to a sleep list: it is polled from a budget of its own (one visit per tick per 300 sleepers, so every sleeper is still seen within its limit) and comes back the moment a wake hits it (its key arrives, a target is built, its settings change). The busy queue keeps the 16 visits for blocks that have work, and a woken block goes to the front of it (today a wake does nothing for a block that already waits in the backlog, so at 20 000 a maintainer reacts after 3.4 s instead of a tick). | The io queue no longer serialises idle and busy blocks: at 5000 5.5 of the 16 visits per tick find nothing today. Busy interval 99th percentile from 5.75 s to about 0.3 s at 5000 while the number of busy blocks stays under 240 (16 per tick times 15 ticks); idle network from 0.846 to about 0.3 ms at 5000 (what is left: storage bus reads, provider rescans, maintainers). | Low: a flag per record and a second list in the module's storage table; a save without them has every block in the busy queue, as today. Behaviour unchanged: the same blocks are visited, idle ones at most as late as their limit. | 2 |
| 2 | **The budget follows the load, time-free.** The blocks that matter are the ones that hit their cap at their last visit (they moved all the budget allowed: the visit, not the chest or machine, limits them); a block that moved less is limited by the other side and loses nothing by waiting longer. Visits per tick = max(setting, ceil(cap hitters / 120)): every cap hitter is served within 2 s whatever the size, the setting stays the floor, and the count is state, not time. The same rule for crafting jobs (steps per tick = max(setting, ceil(active jobs / 20))), for the storage bus reads (reads per tick = max(setting, ceil(buses / idle limit))) and for the maintainers. | Service: cap hitters at a 99th percentile under 2 s and a median under 0.5 s at every size; `pair` machines at 100 % at 20 000 and 50 000; jobs at full speed above 60 jobs; storage buses at their 2 s. Cost: at 20 000 about 2555 blocks hit their cap (21 visits per tick for the 2 s bound: about 3.64 ms at today's 171 µs per visit, less once a visit moves 2 s of items instead of 20 s and with lever 3); at 50 000 3607 blocks (30 visits per tick). | None for saves (counts, no state). It changes when blocks are visited, so throughput numbers of the scenes change: `bench --check` reports it, the conservation check and the runtime tests guard the behaviour. | 2 (with 1) |
| 3 | **The visit itself.** From the profile: `N.active_of` (network lookup plus `usable` with its controller check) per visit and per storage call, `target_of` revalidation, `get_contents` and the per-type `remove`/`insert` of the import bus, `extract_to` with a fresh stack table per call, the `by_count` string key per item type. Cache the network id and the usable flag per tick on the record, build the ItemStackDefinition tables once per module, look up `by_count` by prototype table instead of a concatenated string, and skip the fluid side of a bus whose target has no fluid boxes without a call. | 76 µs per visit in the profile at 5000 (`io.visit` inclusive; about 10 of them are the profiler's own wrappers), 171 at 20 000; the engine calls inside are about a third. Target 35 µs at 5000: about 0.49 ms per tick (a third of the script time). | None (no state). | 3 |
| 4 | **Garbage.** Scratch tables for the engine call arguments (insert, remove, insert_fluid, set_stack), the `extract_to` definition, `get_contents` replaced by `get_item_count` where one key is asked; the holders and extract-order lists kept instead of rebuilt after every index change; the circuit signal list built in place. | GC average 0.092 ms per tick at 5000, the collector's steps of 10 to 25 ms in a few ticks per minute: fewer allocations per visit halve the garbage; the steps' length follows the allocation rate. Measured by `luaGarbageIncremental` and the worst-tick count. | None. | 3 (with 3) or 4 |
| 5 | **Removal and build burst.** A removed cable runs `components()`, a breadth-first search over the whole network, once per cable: 364 cables in one tick are 364 searches of 20 000 nodes (848 ms). Defer the split check: mark the network dirty and resolve it at the first read of the graph (any lookup of a member's network resolves the dirty networks first), never in the next `on_tick`: there is no end-of-tick event, and a removal and a read in the same tick must see the right networks; search from the smaller side first with an early stop when the neighbours meet. Build: the `find_entities_filtered` per neighbour and the per-module registration are kept, the drive LED redraws batched. | Removal of 1000 blocks from 848 ms to the order of the build (75 ms); the build from 75 toward 30 ms. The graph rebuild of `on_configuration_changed` (0.92 s) gets the same single pass. | Medium: the graph code is the one place where a mistake splits or merges networks wrongly; the runtime tests cover join, split, conflict and sweep, and the burst scene checks the conservation after the removal. | 5 |
| 6 | **Provider rescans.** One provider is rescanned every 2 ticks whatever happens (0.068 ms per tick at 5000, idle or not), because a pattern put into a provider raises no event. Rescan a provider at most every 5 s each (the round robin over the providers with a budget that follows their count, as lever 2), and at once when its network changes or a pattern is inserted through the mod's own functions (which already know). | 0.068 ms per tick at every size, most of the idle cost after lever 1. | None (a scan interval per provider in storage, lazily). | 4 |
| 7 | **Circuit interfaces.** The write of a section of 900 signals (about 1 ms in the engine) only when the list changed is in place; what is left is the list build (`network_signals`: parse and sort about 900 keys, 1.95 ms per build) once per network and 60 ticks while anything moves. Keep the list incrementally: the network's `cver` already counts changes; keep the signal entries keyed by resource and re-sort only when a count crossed another (or sort by name once and keep it, the 1000 largest chosen by a running threshold). | 0.221 ms per tick at 5000 (10 writes per second); halving the build saves a tenth of that; the engine's write stays. Spikes: a write on a busy tick passes 5 ms; a smaller default of the signal count would be a behaviour change and is left to the player. | None. | 6 (dropped if under 5 %) |
| 8 | **Windows.** The terminal's `entries` builds and sorts the whole contents list (6.8 ms at 5000) every 60 ticks while the window is open and compares a signature string. Cache the sorted list per network and version (`net.cver`), rebuild only the buttons whose entry changed, bound the refresh to the visible page. | A refresh of an open terminal from 6.8 ms to under 0.5 ms when nothing changed; the GUI side is measured by the maintainer in the game. | None. | 6 |
| 9 | **Load.** The first two ticks after a load cost 37 and 19 ms at 5000, 162 ms at 20 000: the lookups of every network and the signal lists are built at their first use, all in the first tick. Build them per network when that network is first touched (already) but spread the first visits: the queues' first ticks put every unit due within a second instead of the first tick. | No tick over 16 ms after a load at 20 000. | None. | 5 (with 5) |
| 10 | **Engine share.** The ME entities cost the engine 0.36 ms per tick at 5000 (the whole update of the scene without them against the normal scene's whole update minus script): the interfaces' four hidden side tanks each (2000 tanks in the fluid system), the controllers and crafting blocks as electric consumers, the maintainers' and monitors' lamps. Create an interface's side tank only when its side is set (import sides need a tank only while a pipe touches them), make the crafting blocks' power one consumer per CPU. | Up to 0.36 ms of engine time at 5000 that no script lever reaches. | Medium: the side tanks hold fluid in saves; a migration must keep every drop (the fluid test of `migrate` covers it). | 7 (last; dropped if the share is under 0.1 ms) |
| 11 | **Planner.** `make_plan` builds `stock_of(net)` (every plain item of the network) and the pattern index per call, copies the stock for every alternative pattern (`snapshot`) and walks the tree again for each of the five plans a job start makes: 20.8 ms per plan on 321 vanilla patterns, **437.4 ms** on 2650 GregTech patterns, at every refresh of the crafting tab's preview and at every job start of a level maintainer. Keep the plan cached per network version (`cver`), key and amount while nothing changed; take the stock lazily per key; cut the alternatives' copies to the keys they touch. | A preview from 437.4 to a few ms on GregTech when nothing changed, a job start of a maintainer the same; the planner's node limit (3000) and depth limit (40) stay. | None (the plan is a pure function of the state). | 6 (with 7 and 8) |

Order: 1 and 2 together (they are one scheduler change and decide what the later numbers mean), then 3 with 4 (the visit, measured in turns), then 5 with 9 (graph and load), 6, then 7, 8 and 11 (the circuit list, the windows and the planner: what a player with an open window pays), 10 last. Part 3 (the in-game diagnostic) comes after 2, when the counters have their final shape.

## Pull request 2 (issue #38): the scheduler, levers 1 and 2

Measured on the machine of the other sections (i7-8700K, Factorio 2.0.77), the game closed, nothing else running but the
harness. "Before" is `origin/main` (0.3.0 with the counters of pull request 1). All timings are in turns against it, true
medians. The design is in `docs/ME-REWORK.md` ("Levers 1 and 2 of issue #38").

### What was built, and what was dropped

A first build gave every busy block a uniform period (`ceil(busy / 120)` visits per tick, "every busy block within 2 s"). In
turns against main it cost 70 % more script time at 5000 and moved nothing more: most blocks are limited by the machine or
chest on their other side, not by their visits. The target "worst service interval at most 2 s" was the wrong proxy and is
replaced (table "Targets of issue #38") by what it stood for: no machine in the scenes waits for its bus, a block is visited
before the buffer on its other side runs full or empty, a woken block is visited within a few ticks. The intervals stay a
reported measure.

What is in the pull request instead: the next visit of a block with work comes from the headroom on its other side (half of
the time the buffer lasts, the whole time for a block that moved all its speed allowed, between 15 and 600 ticks, from a
least-loaded tick around it); a block blocked on its target's side is probed (one engine call at a growing interval up to the
idle limit); a block blocked on the network's side is parked and woken by the network, with one slow fallback visit about once
a minute that counts the wakes it had to find (below). The budget per tick is what is due between the floor and the ceiling;
the sleepers' share of it, the probes, is capped at the floor, and the sum of visits and probes of a tick stays within the floor
while the busy list does not need more (a probe that wakes its block counts for two; the probes keep half of the floor when the
busy list needs more, they wait longer, they are never starved). So a network of sleepers never costs more per tick than the
budget of 0.3.0. Defaults: interface and bus visits 16 to 32, storage bus reads 8 to 24 (per side), maintainer checks 4 to 12,
job steps 1 to 2 per tick.

### Script time at 5000: the visits alone, and what the job steps cost and bring

Four rounds in turns, the same map. The job ceiling is the only difference between the three working-copy columns: at
ceiling 1 a tick steps one job as main does, so that column is the visits alone.

| N = 5000 | main | visits alone (job ceiling 1) | default (job ceiling 2) | job ceiling 4 |
|---|---|---|---|---|
| script avg (ms) | 1.187 | 1.172 | 1.255 | 1.294 |
| script p99 (ms) | 3.11 | 3.33 | 3.45 | 3.54 |
| ticks over 5 ms | 11.5 | 11 | 9 | 11.5 |
| provider crafts per second | 327.1 | 327.1 | 344.3 | 341.6 |

* The new visits alone are 1 % under main on the average and 7 % over on the 99th percentile. The average cannot fall much
  further here: the busy interfaces and fluid sides have buffers of about 10 s, half of that is 5 s, and main's saturated queue
  already came back after 4.75 s. A probe costs about what an idle visit did (14 µs against about 35 µs, `io.probe` in the
  profile below). The 99th percentile is higher because main visited exactly 16 blocks every tick and the new schedule visits as
  many as are due, 9.6 on average with peaks.
* The job steps follow the running jobs. At ceiling 2 they cost 0.08 ms (7 %) and bring 5.3 % more crafts at the providers;
  at ceiling 4 they cost 0.12 ms and bring less, so the default is 2.
* The average at 5000 is level with main by design of this pull request (it is 6 % over with the job steps); lever 3 (the visit
  itself, 100 µs per interface visit) is what brings it under.

### `bench --check origin/main`, default settings

`bench --check origin/main`, 3 rounds in turns (reference, working copy, reference, ...), true medians, the spread of the rounds in brackets:

| N = 1000 | Before (origin/main) | After | Verdict |
|---|---|---|---|
| script avg ms | 0.723 (0.715 to 0.726) | 0.395 (0.39 to 0.41) | ok |
| script p99 ms | 2.35 (2.31 to 2.37) | 1.98 (1.93 to 1.98) | ok |
| ticks over 5 ms | 9 (7 to 10) | 8 (7 to 9) | ok |
| gc avg ms | 0.0722 (0.0712 to 0.0773) | 0.042 (0.0416 to 0.0427) | ok |
| items/s | 33247 (33247 to 33247) | 33028 (33028 to 33028) | ok |
| fluid/s | 248 585 (248 585 to 248 585) | 239 425 (239 425 to 239 425) | FAIL |
| provider crafts/s | 17 (17 to 17) | 17 (17 to 17) | ok |
| storage bus latency max s | 1.15 (1.15 to 1.15) | 1.15 (1.15 to 1.15) | ok |
| maintainer latency max s | 0.15 (0.15 to 0.15) | 0.0833 (0.0833 to 0.0833) | ok |
| io busy interval p99 ticks | 48.0 (48.0 to 48.0) | 596.0 (596.0 to 596.0) | reported |
| io backlog max | 527 (527 to 527) | 0 (0 to 0) | ok |
| pair machines utilisation | 100 % (100 % to 100 %) | 100 % (100 % to 100 %) | ok |
| burst build ms | 67 (67 to 68) | 66 (65 to 68) | ok |
| burst remove ms | 414 (405 to 415) | 409 (409 to 426) | ok |
| load first tick ms | 6.26 (6.22 to 6.3) | 6.55 (6.41 to 6.59) | ok |

Throughput per kind of endpoint: differs (the scheduling changed).

| N = 5000 | Before (origin/main) | After | Verdict |
|---|---|---|---|
| script avg ms | 1.19 (1.19 to 1.19) | 1.26 (1.24 to 1.26) | FAIL |
| script p99 ms | 3.03 (3 to 3.06) | 3.48 (3.45 to 3.49) | FAIL |
| ticks over 5 ms | 10 (9 to 10) | 11 (10 to 13) | ok |
| gc avg ms | 0.0745 (0.0733 to 0.076) | 0.0834 (0.0744 to 0.0916) | ok |
| items/s | 166741 (166741 to 166741) | 165819 (165819 to 165819) | ok |
| fluid/s | 1 219 697 (1 219 697 to 1 219 697) | 1 201 474 (1 201 474 to 1 201 474) | ok |
| provider crafts/s | 327 (327 to 327) | 344 (344 to 344) | ok |
| storage bus latency max s | 1.72 (1.72 to 1.72) | 1.72 (1.72 to 1.72) | ok |
| maintainer latency max s | 0.217 (0.217 to 0.217) | 0.0833 (0.0833 to 0.0833) | ok |
| io busy interval p99 ticks | 345.0 (345.0 to 345.0) | 615.0 (615.0 to 615.0) | reported |
| io backlog max | 4669 (4669 to 4669) | 429 (429 to 429) | ok |
| pair machines utilisation | 100 % (100 % to 100 %) | 100 % (100 % to 100 %) | ok |
| burst build ms | 69 (68 to 70) | 71 (70 to 129) | ok |
| burst remove ms | 674 (673 to 677) | 596 (593 to 600) | ok |
| load first tick ms | 33.1 (33.0 to 33.4) | 33.4 (32.6 to 33.5) | ok |

Throughput per kind of endpoint: differs (the scheduling changed).

The three script metrics at 5000 are over main by 6 % (average), 15 % (99th percentile) and inside the noise (ticks over 5 ms)
for the reasons above: 0.08 ms of job steps, the probes, and the uneven number of visits per tick. At 1000 the average falls by
45 %, the 99th percentile by 16 % and the ticks over 5 ms are 9 and 8.

`io busy interval p99` is long on purpose now and is reported, not failed. What fails the check instead is a machine of the
scene waiting for its bus (`pair machines utilisation`, 100 % on both sides) and, once a reference version counts them, visits
that arrived at an empty target or a full source (`io starved arrivals`: 3428 in the window at 5000, 10 % of the visits; main
has no counter, so the check cannot compare it yet). Every scene also fails on a missed wake (below): none in any scene.

**The failure at 1000 is not open.** `fluid/s` is 3.8 % under main in the 3600-tick window. The fluid sources of the scene are
finite (`dry sources` in the bench output) and main empties some of them faster in the first minute: per kind, `iface_fout`
moves 49 998 units per second in main and 43 444 here, `cap_fimp` 41 834 and 39 233. Over a window three times as long (three
rounds in turns) the same kinds are 16 667 and 16 461, 40 608 and 40 004, the total 136 200 against 135 400, 0.6 % under main.
So the difference is when the finite stock leaves, not how much moves. (`burst build ms` at 1000 failed once by 7.5 ms over a
noise floor of 7.3 ms; five rounds later it is 69.7 ms in main and 68.8 ms here, and the merge of two networks no longer
touches the waiting tables when there is nothing waiting.)

### Service quality, before and after

| N = 1000 | 0.3.0 (pull request 1 series) | After levers 1 and 2 |
|---|---|---|
| script time per tick, average (ms) | 0.815 | 0.393 |
| 99th percentile (ms) | 2.63 | 1.96 |
| interface and bus visits per tick (busy + probes) | 13.6 | 4.0 |
| io backlog, average | 102 | 0 |
| busy block (moved all it could): interval median (s) | 0.38 | 0.63 |
| busy block: 99th percentile (s) | 0.80 | 9.93 |
| block that moved something: interval median (s) | 1.00 | 3.65 |
| idle block: interval median / limit (s) | 5.00 | 4.47 |
| storage bus reads per tick | 0.58 | 0.58 |
| storage bus sees a chest change, max (s) | 1.15 | 1.15 |
| level maintainer reacts, max (s) | 0.15 | 0.08 |
| job steps: interval of a job (s) | 0.33 | 0.33 |
| provider crafts per second | 17.3 | 17.3 |
| `pair` machines at their speed (%) | 100 | 100 |
| items per second | 33247 | 33028 |

| N = 5000 | 0.3.0 (pull request 1 series) | After levers 1 and 2 |
|---|---|---|
| script time per tick, average (ms) | 1.394 | 1.262 |
| 99th percentile (ms) | 3.64 | 3.49 |
| interface and bus visits per tick (busy + probes) | 16.0 | 18.0 |
| io backlog, average | 3370 | 15 |
| busy block (moved all it could): interval median (s) | 4.75 | 4.83 |
| busy block: 99th percentile (s) | 5.75 | 10.25 |
| block that moved something: interval median (s) | 4.47 | 3.02 |
| idle block: interval median / limit (s) | 6.43 | 4.83 |
| storage bus reads per tick | 2.92 | 2.92 |
| storage bus sees a chest change, max (s) | 1.72 | 1.72 |
| level maintainer reacts, max (s) | 0.22 | 0.08 |
| job steps: interval of a job (s) | 0.82 | 0.42 |
| provider crafts per second | 327.1 | 344.3 |
| `pair` machines at their speed (%) | 100 | 100 |
| items per second | 166741 | 165819 |

| Idle network, N = 1000 | 0.3.0 | After |
|---|---|---|
| script time per tick, average (ms) | 0.371 | 0.274 |
| interface and bus visits per tick | 4.7 | 3.5 |
| probe interval median (s) | 5.00 | 4.83 |
| probe interval 99th percentile (s) | 5.00 | 5.00 |

| Idle network, N = 5000 | 0.3.0 | After |
|---|---|---|
| script time per tick, average (ms) | 0.846 | 0.573 |
| interface and bus visits per tick | 16.0 | 16.1 |
| probe interval median (s) | 6.15 | 5.25 |
| probe interval 99th percentile (s) | 6.25 | 6.45 |


### The idle network against main, in turns

| nothing to move | main | now |
|---|---|---|
| N = 5000: script avg (ms) | 0.740 | 0.577 |
| N = 5000: script p99 (ms) | 2.43 | 2.37 |
| N = 5000: visits and probes per tick | 16.0 | 1.7 + 14.4 |
| N = 20 000: script avg (ms) | 1.233 | 1.243 |
| N = 20 000: script p99 (ms) | 3.86 | 6.56 |
| N = 20 000: ticks over 5 ms | 12 | 83 |
| N = 20 000: visits and probes per tick | 16.0 | 6.7 + 11.7 |

At 20 000 the average is level with main since the probes of a tick are bounded by the floor (before: 7.7 visits plus 16.0
probes per tick, 1.212 ms against 1.562 ms in the maintainer's run). It is not below: the 20 000 idle scene is not idle for
2000 interfaces that keep moving fluid (107 500 units per second against 63 700 in main, whose queue served them every 21 s)
and the first 7700 blocks start in a backlog that the busy list drains at up to the ceiling, which is why the visits and
probes together are 18.4 per tick and not 16. The 99th percentile is the bursts of those interface visits (a fluid interface
visit moves up to 5000 units), 6.6 against 3.9 ms; that is for lever 3 and its acceptance below.

### 20 000

The maintainer's run (Linux, quiet, `bench --check origin/main --sizes 20000`, three rounds) of `af50d1e`:

| N = 20 000 | main | af50d1e |
|---|---|---|
| script avg (ms) | 2.295 | 2.969 |
| script p99 (ms) | 6.65 | 13.77 |
| ticks over 5 ms | 83 | 267 |
| gc avg (ms) | 0.160 | 0.326 |
| items per second | 528 700 | 580 700 |
| `pair` machines (%) | 95.0 | 99.7 |
| provider crafts per second | 1501 | 1535 |
| maintainer reaction, median (s) | 3.38 | 0.05 |

and the same on this machine for the final code (three rounds in turns): script avg 2.668 to 3.583 ms (+34 %), p99 5.70 to
8.25 ms, ticks over 5 ms 72 to 479, gc avg 0.063 to 0.131 ms, items per second 528 700 to 641 500, fluid 3.38 to 4.12 million
per second, `pair` machines 95.0 to 99.99 %, crafts 1501 to 1535, storage bus latency max 2.82 s on both sides (the storage
bus reads are capped at the floor of 8 per tick as in main), the busy interval at the 99th percentile 21.0 s in main and
20.6 s here (the window starts in a backlog of 19 000 blocks that drains at the ceiling). The price at 20 000 (time up by
a third, the 99th percentile and the ticks over 5 ms up, the garbage doubled, for 10 to 20 % more throughput and the machines
at their speed) is accepted for this pull request only because lever 3 follows and has to pay it back (below). The ceiling
sweep of the previous rule (one run each, not quiet; ceilings 24, 32 and 64 gave 4.06, 4.34 and 5.19 ms with `pair` at 100 %)
is not repeated: the default is 32.

### Parked blocks: the wakes, the fallback, the missed-wakes counter

In 0.3.0 the visit every 5 s hid every missed wake; a parked block with a missed wake would stand still for ever, silently.
Two things guard that now.

* `devcheck.py runtime` has a test per park reason and per way it can end (`runtimemod/parking.lua`, 20 small networks, each
  expecting the block to work within a few hundred ticks, far under the fallback of 3600): the key arrives through a storage
  bus whose chest is filled without an event, through a cell put into a drive and through a crafting job's output; room appears
  because another block exports, because some of a key is taken, because a cell is added to a drive, a drive is built and a
  storage bus gets a chest; the network appears (a cable joins a bus, an island with a drive joins, a controller is placed) and
  splits and joins again; the filter of a block is set and changes; the target is replaced and changes its recipe; a level
  maintainer is woken by its key being taken and by its settings. **None of these was broken**: the same test on `af50d1e`
  passes every wake case (the room after a partial extraction was woken at the next slow step there too; it now marks the
  network on every extraction and wakes the waiting blocks at the next slow step, deterministically). What failed on `af50d1e` are the two cases that lose their
  wakes on purpose (`drop_waits`): the block stood still, and nothing said so.
* A parked block is in the probe list with a slow fallback visit, about once in 3600 ticks, spread over 600 ticks either side,
  from the probe budget. A fallback visit that finds work is a missed wake and is counted (`missed` in `sched_stats`, per
  queue). It is 0 in every test and every bench scene (`bench` reports a scene with one as a problem, so `bench --check` fails
  on it); the two deliberate cases show it counts (1 bus, 1 maintainer). The in-game diagnostic of part 3 will show it.

The fallback costs one full visit per parked block per minute, about 40 µs: 100 parked blocks are 0.028 visits per tick,
1.1 µs. The 100-network scene has 201 parked blocks (key absent) at 5500 blocks: 0.056 visits per tick, 2.2 µs. No scene at 5000 or
20 000 has a parked block, so the measured cost of the fallback there is zero; a base with 10 000 buses waiting for items would
pay 2.8 visits per tick, about 0.11 ms.

### Profile at 5000 after the pull request (inclusive ms per tick, µs per call; one run, the profiler adds 0.9 µs per call)

| Function | ms per tick | Calls per tick | µs per call | main |
|---|---|---|---|---|
| `io.visit` | 0.891 | 9.61 | 92.7 | 1.211 ms, 16 calls, 75.7 µs |
| `io.M.interface_step` | 0.552 | 5.67 | 97.4 | 0.633 ms, 6.68 calls, 94.7 µs |
| `io.M.bus_step` | 0.250 | 3.94 | 63.3 | 0.453 ms, 9.32 calls, 48.6 µs |
| `io.probe` | 0.121 | 8.41 | 14.4 | (idle visits inside `io.visit`) |
| `autocraft.step_jobs` | 0.238 | 1.00 | 237.5 | 0.167 ms |
| `circuit.on_tick` | 0.185 | 1.00 | 185.1 | 0.221 ms |
| `circuit.visit_maintainer` | 0 | 0 | | 0.040 ms |

An interface visit costs 97 µs and is 62 % of the visit time.

### What lever 3 has to deliver

The pull request goes through with the script time at 5000 about level with main. Lever 3 with 4 (the visit itself and the
garbage) has to pay it back, starting where these numbers point: a probe costs as much as an empty visit, so the cost is the Lua
around the engine call (the record and target lookup, the network lookup, the scheduling itself), not the call. Acceptance:
`bench --check v0.3.0` green on script average, 99th percentile and ticks over 5 ms at 5000 and at 20 000, with the average at
5000 clearly below 0.3.0 and the idle network at 20 000 not above it; the garbage per tick at 20 000 back to the level of 0.3.0
or below.

## Pull request 3 (issue #38): the burst and what a change of the graph wakes

The maintainer's run of `bench --check origin/main --sizes 5000,20000` on the merged scheduler found two things: removing
1000 blocks at 20 000 took 1341 / 1295 / 1314 ms on main and 3653 / 2999 / 2584 ms with the scheduler (at 5000 it got better,
852 to 574 ms), and the build burst at 5000 once took 344 ms against 64 to 82. The guess was that a change of the graph wakes
every block of the network, so 1000 removals would wake 20 000 blocks each. The counters say otherwise, and what they found
is below.

### What the removal of 1000 blocks costs at 20 000

`bench --profile 20000` with the burst profiled (`DEVCHECK-BENCH-PROF-BURST remove`, new) and the scheduler's wake counter
(`wakes` in `sched_stats`, new):

* **Wakes in the burst: 0.** A removed block never wakes the other blocks of its network: `remove_node_graph` clears the
  node's own waits and the split of a network (the `components()` search of lever 5) wakes only the waiting blocks that moved
  to a new part. The guess is not the cause.
* **`io.drop` scanned the list of all buses and interfaces** (`s.list`, 20 000 entries) to remove one: about 1.5 ms per
  removal, 476 removals of buses in the burst, 0.7 s. It is O(1) now (`Sched.list_remove`, a position map kept beside the
  array, built again once for a save that does not have it).
* **`components()`** is the rest (lever 5, not part of this pull request): one breadth-first search of the network per removed
  cable.
* **Garbage.** The collector's cost follows the memory allocated far more than the live heap (a run with 20 % more live heap
  cost 9 % more in the collector). A burst allocates what its searches and its removals build.

What the scheduler did add, found while looking for the wakes: a block parked for want of a network (`no-network`) was in a
global list (`s.nonet`) that **every** change of any graph walked and woke completely, whatever network it was on. One cable
placed next to a base woke every unconnected block of the map, and the blocks went to sleep again at their next visit. That
wake was real, though it is not the burst's cost (the burst scene has no such blocks). A block parked for want
of a network or of power now waits on its **own** network (`wait_usable`, the same list as the power wait): a change of that
network, or the slow step's look at its power, wakes it, and a change of any other network does not. Units that left a network
are skipped when it fires, a split wakes only the waiters that moved to a new part, and a merge takes the waiters of the other
network along (`net.wunits`, the index of the waiting units by kind). `runtimemod/parking.lua` has the case (21): a lone import
bus without a network and an export bus without a key keep `parked` and their `due` while a cable merges a small network
elsewhere; it fails on the code of pull request 2 and passes now.

### Numbers (quiet machine, game closed, in turns, medians of the rounds)

`bench` of `v0.3.0` against pull request 2 (`ec49624`) and this pull request (`bdba9db`); 5000 with five rounds, 20 000 with
three. The scheduler is the same code in the last two columns for everything but the wakes of the parked blocks: throughput and
the scheduler's counters are equal to the digit, the script time differs by the noise (20 000: 3.84 and 3.76 ms).

| | v0.3.0 | pull request 2 | this pull request |
|---|---|---|---|
| burst remove 1000 at 5000 (ms) | 749 (738 to 761) | 654 (640 to 675) | **463** (453 to 464) |
| burst build 1000 at 5000 (ms) | 73 (70 to 75) | 117 (75 to 136) | **70** (68 to 73) |
| burst remove 1000 at 20 000 (ms) | 1554 (1453 to 1568) | 1851 (1845 to 1876) | **778** (753 to 817) |
| burst build 1000 at 20 000 (ms) | 77 (73 to 89) | 82 (81 to 93) | 79 (78 to 83) |

* The removal at 20 000 is half of 0.3.0 and 42 % of pull request 2; at 5000 it is 62 % of 0.3.0. (The maintainer's Linux run
  saw a slowdown of 2 to 3 times from pull request 2 here, this machine 19 %; the size of the effect differs between the
  machines, the cure is the same: the list scan is gone.)
* The build at 5000 is back to the 68 to 73 ms of 0.3.0 and the spread of 75 to 136 ms is not seen in five rounds. The cause of
  that spread is not nailed down: a bimodal 74 / 125 ms had been seen before, which fits a collector step landing in the
  burst, but this was not shown. It stays in view: the burst is part of every `bench` run.
* The burst at 20 000 is in the series of this branch (`bench --burst 1000` at every size, default).
* `mod heap alive kB` of the pull request 2 column is not comparable (its tree has no collection before the reading).

### Diagnostics added

`bench --profile ... --alloc` also prints the memory every wrapped function allocates (KB per tick, per call; the collector is
stopped in the window: use `--ticks 600`), the wake counter is in the scheduler's snapshot, and the service report shows the
heap alive after a collection (`mod heap alive kB`, report only, not a pass/fail metric).

## Pull request 4 (issue #38): the visit itself and the garbage, lever 3 with 4, first part

What a visit does that it need not, and the tables it builds for nothing. No change of what is moved, to whom, in which
order: the conservation, priority, filter and card tests and the 21 parking cases are unchanged and pass.

### What was changed

* **An interface with nothing at its sides** (no pipe or pump connected, no row that exports a fluid, nothing in its tanks) does
  not look at the sides again until a wake, a new connection or a changed row (`rec.sidle`); its probe skips the tanks too.
* **The walk over the slots** of the chest runs only when something lies in the inventory that no row keeps (one
  `get_contents` call decides): an interface whose rows hold what they hold, or that is empty, has nothing to import.
* **Scratch tables** for what a visit built per call: the keys of the rows, the info of a bus visit, the arguments of
  `get_item_count` and `remove` (the API copies the arguments); `by_count` cached by quality, then name (no string built per
  call), `prototypes.item` checked once per name, the key of a row cached on the row, the drain budget without a closure per
  run, `is_fluid_key` without a substring for the usual item.
* **The share of the headroom a block waits is learned per block** (separate commit, can be dropped): it starts at half of the
  time the other side's buffer lasts, grows by 0.05 after every visit that found its other side served (up to 0.85) and is back
  at half at once after a visit that arrived at an empty target or a full source; an interface counts the tanks of its sides
  too (a side that had run out, a side's tank that was full). It is the record's state (`rec.sh`), the same on every peer.
  Only blocks with a long headroom (below 600 ticks it is clamped) can use it.
* The profile wrap list covers the storage engine (`insert_key`, `put`, `cell_room`, ...).

### `bench --check v0.3.0` (quiet machine, game closed, in turns, medians; 5000: five rounds, 20 000: three)

| N = 5000 | v0.3.0 | pull request 2 | this pull request | without the learned share |
|---|---|---|---|---|
| script avg (ms) | 1.261 / 1.247 | 1.352 | **1.245 / 1.223** | 1.277 |
| script p99 (ms) | 3.271 / 3.153 | 3.655 | 3.577 / 3.435 | 3.496 |
| ticks over 5 ms | 9 | 14 | 11 / 12 | 12 |
| gc avg (ms) | 0.085 / 0.079 | 0.091 | 0.081 / 0.073 | 0.078 |
| items per second | 166 700 | 165 800 | 165 800 | 165 700 |
| `pair` machines (%) | 100 | 100 | 100 | 100 |
| io visits per tick | | 9.61 | 8.86 | 9.67 |

(two numbers in a cell: the two series of the day, the second with the learned share against the variant without it.)

| N = 20 000 | v0.3.0 | pull request 2 | this pull request |
|---|---|---|---|
| script avg (ms) | 2.839 | 3.838 | 3.678 |
| script p99 (ms) | 5.787 | 8.384 | 8.824 |
| ticks over 5 ms | 103 | 573 | 524 |
| gc avg (ms) | 0.066 | 0.103 | 0.095 |
| items per second | 528 700 | 641 500 | 638 400 |
| `pair` machines (%) | 95.0 | 99.99 | 99.7 |
| idle network, script avg (ms) | 1.207 | 1.252 | **1.166** |
| idle network, p99 (ms) / ticks over 5 ms | 3.73 / 13 | 6.51 / 77 | 6.21 / 76 |

The learned share is worth 4 % at 5000 (1.277 to 1.223 ms) and nothing measurable at 20 000, where every block is already
late. It costs starved arrivals: 4277 against 3428 (the interfaces' sides now report them).

### Where the acceptance of lever 3 is not met, and why

The acceptance (`bench --check v0.3.0` green on average, 99th percentile and ticks over 5 ms at 5000 and 20 000, the average at
5000 clearly below 0.3.0, the idle network at 20 000 not above it, garbage at 20 000 at the level of 0.3.0, burst removal not
above 0.3.0) is **met for the idle network (1.166 against 1.207 ms) and the burst (pull request 3, 778 against 1554 ms)**. It is
**not met** for the rest:

* at 5000 the average is 1 to 2 % below 0.3.0, not clearly below; the 99th percentile is 9 % above (3.4 against 3.15 to 3.27).
* at 20 000 the average is 30 % above (3.68 against 2.84 ms), the 99th percentile 52 % above, the ticks over 5 ms five times, the
  garbage 44 %; the network moves 21 % more items and the machines run at their speed (95 to 99.7 %).

What the visit costs is mostly the work: at 5000 the profile (`io.visit` 175 µs per call in the profiled run) is dominated by the
storage engine (`insert_key` 83 µs per call, 8 calls per tick), which moves items, not by the Lua around it. The visit count
per tick at 20 000 is 24.5 (16 in 0.3.0), because the busy list is a standing backlog (6500 blocks late on average) and every
tick runs at the ceiling of 32 less the probes. The 99th percentile and the ticks over 5 ms follow from that: 32 visits of
about 190 µs are over 5 ms before the rest of the script. The per-tick spikes of the idle network at 20 000 are the start: 48
of its 74 ticks over 5 ms lie in the first 200 ticks after the warm-up (the first visit of 7764 blocks at the ceiling); after
that it is one tick in 200 (0.3.0: 24 ticks in 7000, in no pattern).

The next pull request therefore budgets a tick by the work of its visits and not by their count (below).

### What was tried against the 99th percentile at 20 000, and did not help

Each of these was built, tested with `devcheck.py runtime` and measured at 20 000 (quiet machine, three rounds in turns, medians,
v0.3.0 as the reference: avg 2.70 to 2.78 ms, p99 5.6 to 5.75 ms, 65 to 87 ticks over 5 ms, 528 700 items/s, `pair` 95.0 %). None is in
the pull request.

* **A budget by work instead of the count of visits** (deterministic: each visit reports 80 units plus half a unit per item
  it moved, counted; the busy visits above the floor stop once the work of the tick reaches a cap). Cap at 1500, 2200, 3000 and
  5000 with the floor of 16 visits always done: avg 2.98 / 3.09 / 3.13 / 3.20 ms, p99 7.7 / 8.7 / 8.6 / 8.2 ms, ticks over 5 ms
  283 / 273 / 285 / 390, items per second 515k / 545k / 557k / 600k, `pair` 92.6 / 95.2 / 97.3 / 98.6 %. With only one visit
  guaranteed and the cap at 4500, 6000 and 8000: avg 2.70 / 2.88 / 3.26 ms, p99 8.2 / 8.5 / 8.5 ms, over 5 ms 374 / 408 / 460, items
  per second 425k / 529k / 578k, `pair` 86.9 / 93.8 / 96.9 %. The work of a tick was bounded (maximum 5860 units at the cap of 4500, against
  17 950 without it) and the 99th percentile did not move: the ticks over 5 ms are not the ticks with the most items.
* **Where the ticks over 5 ms come from.** Removing one module at a time (20 000, busy): without the interfaces and buses
  v0.3.0 is at 0.78 ms avg, p99 2.66 ms, 2 ticks over 5 ms, this branch at 0.92 ms, 3.69 ms, 23 (what is not I/O costs more here too: job steps, storage bus probes and the
  rest; not split further); with only the interfaces and buses v0.3.0 is at 1.92 ms, p99 4.19 ms, 14
  ticks, this branch at 2.25 ms, 7.27 ms, 115. A log of every visit between ticks 1000 and 1400 shows the cause: the correlation of
  the tick's time with the items moved is -0.08 and with the number of visits 0.14, and the dearest ticks (8.4 to 10.6 ms against a
  median of 4.4 ms) are runs of 24 interface visits that move no item, in the same stretch of ticks (1299 to 1388): **fluid
  interfaces**, which cost about 0.19 ms more per visit than item interfaces (a regression of the tick time on the kinds of its
  visits; the fluid side's tank and storage calls are the likely part, not profiled per visit), come due together
  (the same buffer and interval) and are served in a streak.
* **Strided picks from the backlog** (every other visit of a tick from a deterministic position of the first 8192 entries, so
  kinds mix): p99 8.54 to 8.0 ms, ticks over 5 ms 425 to 382, avg 3.49 to 3.60 ms. Less than the streaks suggest, and the average
  rises: not worth the mechanism.
* **Interface sides do not report starved arrivals** (the report was added with the learned share): p99 8.0 to 8.2 ms, no
  difference.

What is left is the price of the design: at 20 000 the busy list is a standing backlog, the visits that matter are dear (fluid
interfaces), and the machines are served to their speed. Bringing the 99th percentile to 0.3.0's needs a cheaper fluid
interface visit (to be profiled per visit first), or fewer fluid interface visits for the same fluid
(a larger buffer per visit), not a different order. That is a follow-up (a new issue), not a part of this pull request.

## Pull request 5 (issue #38, part 3): the in-game diagnostic `/me-stats`

The command (`scripts/fork-me-stats.lua`, player guide in `docs/AE2.md`, "What the network costs: /me-stats") reads the scheduler's
counters, so a player sees what #5, #38 and #43 measure: members by kind, interfaces and buses busy, probing and parked (and why),
crafting CPUs and jobs, and for the whole map the visits per tick against the budget, the probes, the backlog, the starved arrivals,
the missed wakes, the wakes and the time between two visits of a block with work (median, 99th percentile, longest) over the last
minute. The window is the difference of two copies of the counters, taken every 3600 ticks (`Sched.mark`, once per tick from
`control.lua`; `Sched.window`), so it covers one to two minutes, or everything since the load; the counters are per peer and never
saved. Cost, measured against pull request 4 (quiet machine, three rounds in turns, medians): script average 1.234 against 1.222 ms at
5000 and 3.706 against 3.733 ms at 20 000, 99th percentile 3.44 against 3.50 and 9.60 against 9.53 ms, ticks over 5 ms 10 against 10
and 553 against 558, garbage 0.087 against 0.072 and 0.132 against 0.095 ms: no difference beyond the noise, as the copy is a few
dozen numbers and the interval histograms once a minute. The runtime test `ME stats command test` builds a small network (an export
bus waiting for an absent key, an import bus on an empty chest, an interface), checks the report (members by kind, blocks by
state: one parked for `no-key`, two probing), that the window since the load is the scheduler's own counters and that a window
between two copies is their difference, and logs every line rendered by the engine: `devcheck.py runtime` fails on a missing
locale key or an unfilled parameter.

## Pull request 6 (issue #43): the storage engine's insert and its garbage

Round three starts where the profile of 20 000 pointed (`bench --profile 20000`, inclusive, per tick, profiler overhead 1 µs per call):
`insert_key` was 2.98 ms of the 5.4 ms of `io.visit` (**55 %**), 116 µs per call, with 28 calls of `put` per insert (1.63 ms): every cell
that holds the key was asked for room in the order of the cells, the full ones first, so a network with many full cells of a common
item (a base) paid for all of them at every insert. The fluid interface visit that the 99th percentile of pull request 4 pointed at
is the same cost: `tank_to_network` 392 µs per call, `insert_fluid` 220 µs, `can_insert_fluid` 96 µs (`room_for` walks the same
holders).

### What was changed

* **A cursor per key over the holders** (`first_holder` in `scripts/fork-me-network.lua`): the full internal cells at the front of a
  key's list of holders are skipped for good, until an extraction frees bytes or a type in one of them (`reopen`: the cursors of
  every key that cell holds go back to it if they had passed it, found by a binary search of the sorted list). The order of AE2 is
  the same (the first cell with room, by drive priority and slot): a skipped cell is one that `put` would have refused without a
  trace. Never skipped: a storage bus (its room is the chest's), a cell that destroys overflow. The ranked walk of `insert_key`,
  the plain walk of a network of one priority and `room_for` (its own cursor, partitioned cells counted) use it. A card or a list
  of a cell changing starts every cursor again (`room_gen`). The cursor belongs to the list it was made for and is reused, so it
  makes no garbage. The ranked walk also stops when nothing is left to store.
* **Garbage**: the sorted lists of the engine (`holders`, `extract_order`) without a table per cell and a closure per rebuild
  (module-level comparators, scratch tables); the interface decides whether to walk its slots with `get_item_count()` against
  what its rows hold, not with `get_contents` (a table per item type, per visit).
* **`bench`**: a new metric, `lua alloc KB per tick`: the Lua memory the mod allocates in 300 ticks after the window with the
  collector stopped (deterministic: the same number in every round, no timing noise; the reference needs the remote
  `lua_memory("stop" | "restart")` to be measured: `bench --check` of a ref older than this pull request reports it as `-`). The garbage
  of the window is collected at once afterwards; without that its debt had shown up as a slower build burst.
* Tests: `ME holder cursor test` (a network of one drive and one of two drives of different priority: fill, take 500 out of the
  first cell, take a second key out of it, expect the next insert in the first cell and the room right; checked to fail when the
  reopen is switched off), and every storage, priority, card, partition and conservation test as before.

### Numbers (quiet machine, game closed, in turns, medians; 5000: five rounds, 20 000: three)

| N = 5000 | v0.3.0 | before (#44) | this pull request |
|---|---|---|---|
| script avg (ms) | 1.271 | 1.242 | **1.197** |
| script p99 (ms) | 3.255 | 3.604 | 3.445 |
| ticks over 5 ms | 10 | 13 | 12 |
| gc avg (ms) | 0.083 | 0.071 | 0.081 |
| Lua allocated (KB per tick) | 70.4 | | **67.4** |
| items per second / `pair` machines | 166 700 / 100 % | 165 800 / 100 % | 165 800 / 100 % |
| burst remove / build 1000 (ms) | 743 / 70.5 | 465 / 68.3 | 456 / 68.9 |

| N = 20 000 | v0.3.0 | before (#44) | this pull request |
|---|---|---|---|
| script avg (ms) | 2.815 | 3.698 | **2.811** |
| script p99 (ms) | 6.08 | 9.60 | 6.88 |
| ticks over 5 ms | 97 | 579 | 145 |
| gc avg (ms) | 0.090 | 0.132 | 0.094 |
| Lua allocated (KB per tick) | 97.8 | | 118.9 (21 % more items moved) |
| items per second / `pair` machines | 528 700 / 95.0 % | 638 400 / 99.7 % | 638 400 / 99.7 % |
| burst remove / build 1000 (ms) | 1534 / 79.1 | 786 / 78.0 | 831 / 76.9 |
| idle network, avg (ms) / p99 (ms) / ticks over 5 ms | 1.294 / 3.98 / 15 | 1.242 / 6.75 / 81 | **1.214** / 6.08 / 67 |
| idle network, Lua allocated (KB per tick) | 71.4 | | **53.5** |

The average at 20 000 is back to 0.3.0's while the network moves 21 % more items and the machines run at their speed, 24 % under
pull request 4; the garbage per tick is under 0.3.0's at 5000 and in the idle network, and the same per moved item at 20 000 (0.186 against 0.185 KB per thousand items per second).

### What is still above 0.3.0, and why

`bench --check v0.3.0` (three rounds, 5000 and 20 000) is green on everything but three numbers: the 99th percentile at 5000
(3.484 against 3.197 ms), at 20 000 (6.457 against 5.668 ms) and the ticks over 5 ms at 20 000 (120 against 93). Two causes are
measured. First, what is not I/O: with the interfaces and buses switched off, 0.3.0 runs at 0.340 ms and p99 1.49 ms at 5000, this
code at 0.438 ms and 1.68 ms (the load-following job steps, the default of two per tick, cost 0.07 ms of it and the storage bus probes
0.03 ms; they buy `provider crafts` 327 to 344 and the maintainer reaction 0.22 to 0.08 s). Second, the busy list at 20 000 is a standing
backlog and a tick visits 24 blocks (16 in 0.3.0, and every tick with 24 dear visits is one of the ticks at the top). Neither is a
bug of this change; both are what pull request 2 chose.

## Pull request 8 (issue #43): what is not I/O, the job step

Pull request 6 left `bench --check v0.3.0` red on the 99th percentile (5000 and 20 000) and the ticks over 5 ms (20 000). With the
interfaces and buses switched off 0.3.0 ran at 0.340 ms and a 99th percentile of 1.49 ms at 5000 and the code of pull request 6 at
0.429 ms and 1.61 ms, 36.4 KB of Lua memory per tick against 24 in the same scene without the I/O: the rest of the script, mostly
the load-following job steps (two per tick above 20 running jobs, the default of pull request 2).

### What the profile said (5000, `bench --profile 5000`, inclusive per tick, the profiler adds 0.9 µs per call)
`autocraft.job_step` 146 µs a call, two calls a tick; inside it `step_ingredients` was 7.4 µs a call, ten calls a tick (37 µs of
each step, a quarter of it): for a crafting pattern it reads `proto.ingredients`, which makes a new table of tables at every
access (and garbage with it). `find_crafter` 12 µs, `start_lease` and `close_lease` 29 µs, `job_network` 13 µs make most of the
rest. `circuit.visit_circuit` (1 ms, 0.17 times a tick) and the storage bus visits are as in 0.3.0.

### What was changed
The ingredients and the products of a step's pattern are made once per pattern definition (`step_ingredients`, `step_products` in
`scripts/fork-me-autocraft.lua`: a weak table per load, nothing saved; no caller changes what it gets back). Nothing else: what a job
does, in which order and how often is as it was.

### Numbers (quiet machine, game closed, in turns, medians; 5000: five rounds, 20 000: three)
The interfaces and buses switched off (5000, three rounds): script average 0.429 against 0.345 ms (0.3.0: 0.340), 99th percentile
1.61 against 1.51 ms (0.3.0: 1.49), Lua allocated 36.4 against 24.1 KB per tick.

| | v0.3.0 | before (#46) | this pull request |
|---|---|---|---|
| 5000: script avg (ms) | 1.189 | 1.125 | **1.047** |
| 5000: p99 (ms) / ticks over 5 ms | 3.11 / 11 | 3.22 / 9 | **2.96 / 9** |
| 5000: gc avg (ms) / Lua allocated (KB per tick) | 0.082 / 70.4 | 0.079 / 67.4 | **0.069 / 55.1** |
| 5000: crafts per second / maintainer reaction (s) | 327 / 0.217 | 344 / 0.083 | 344 / 0.083 |
| 20 000: script avg (ms) | 2.700 | 2.685 | **2.588** |
| 20 000: p99 (ms) / ticks over 5 ms | 5.70 / 70 | 6.62 / 107 | 5.92 / 82 |
| 20 000: Lua allocated (KB per tick), items per second | 97.8, 528 700 | 118.9, 638 400 | 102.5, 638 400 |
| 20 000: `pair` machines (%) | 95.0 | 99.7 | 99.7 |
| 20 000 idle: avg (ms) / allocated (KB per tick) | 1.222 / 71.4 | 1.157 / 53.5 | **1.144 / 53.3** |

**`bench --check v0.3.0` at 5000 and 20 000 (three rounds) is green on every number, for the first time in issue #38**: script average
1.253 to 1.095 ms and 2.752 to 2.701 ms, 99th percentile 3.213 to 3.169 ms and 6.029 to 6.201 ms (noise 0.14), ticks over 5 ms 10 to 6 and
102 to 106 (noise 3), gc 0.082 to 0.079 and 0.091 to 0.088 ms; `regressions beyond the noise: 0`.

What remains above 0.3.0 is the idle network at 20 000: its 99th percentile (5.56 against 3.81 ms) and its ticks over 5 ms (52
against 15), the first visits of 7764 blocks after the start (48 of those ticks lie in the first 200 ticks): lever 9 of #43, not
this pull request.

## Pull request 7 (issue #43): removing members from the graph, lever 5

A removed cable or block runs `remove_node_graph`; when the member had two or more neighbours the old code searched the **whole
network** (`components()`, a breadth-first search of every member) to see whether it had split, once per removed member: 1.8 ms
at 20 000 members, 364 times in the removal of 1000 blocks. The profile of the burst at 20 000 (`bench --profile 20000`, the burst
profiled alone): `components` 76 % of the removal, `recompute` of the big network after a split 19 % (35 to 50 ms each: it builds every
cell's index again).

### What was changed

* **`split_parts`** replaces `components()`: a search from each neighbour of the removed member, one member at a time in turns;
  two that meet are one group; a search that runs dry has found a whole part; the search still running when every other has run
  dry is the rest of the network and is not walked to its end (its size is the members left less the parts found). The cost is the
  size of the smaller parts. The largest part still keeps the network and its id (a tie: the part with the smaller first
  neighbour, as before); only when a part that ran dry is larger than the rest is the rest walked to its end, which costs less than
  that part did.
* **No recompute of the rest after a split when no controller left with the parts**: a drive or a storage bus that went with a part
  (or was the member removed) takes its cells out of the rest's index and totals one by one (`release_cells`, the way a removed
  drive always did); the split-off parts are computed (they are small). With a controller among the parts the rest is computed
  again as before.
* Test `ME graph removal test` (`runtimemod/graph.lua`): a grid of 15 x 15 tiles (74 % cables, four drives holding iron) and 70
  removals in a fixed pseudo-random order, 22 of which split a network; after each removal the engine's networks must be the
  connected components of an independent search: one id each and none shared, the same members, the drives, cells and bytes of each,
  and the largest part keeping the id of the network that was split. Checked to fail with the release switched off and with the
  recompute of the rest left out.

### Numbers (quiet machine, game closed, in turns, medians of three rounds)

| Burst of 1000 blocks removed in one tick | v0.3.0 | before (#46) | this pull request |
|---|---|---|---|
| 5000 members (ms) | 743 | 421 | **88** |
| 20 000 members (ms) | 1534 | 780 | **177** |

The build of the same blocks is 67 ms (5000) and 76 ms (20 000), unchanged; the removal was ten times the build and is 2.3 times
now. Script time, p99 and ticks over 5 ms of the steady scene are unchanged (20 000: 2.76 against 2.77 ms, 6.40 against 6.46 ms, 115
against 120 ticks over 5 ms; 5000: 1.12 and 1.12 ms). What is left of the removal: the part networks computed once each, the new
index order the first storage call after a removal builds, and the unregistration of every block with the schedulers.

Not part of this pull request: the build (the `find_entities_filtered` per neighbour), the graph rebuild of
`on_configuration_changed` (0.92 s at 5000) and the first visits after a load (lever 9), and the recompute of a network that two
others merge into (a merge of big networks is rare and was not in the burst).

## Pull request 9 (issue #43): the first tick after a load, the sweep, the graph rebuild (lever 9)

### The first tick and a hitch every 100 seconds
The "load first tick" of the benchmark was 33 ms at 5000 and 147 ms at 20 000 members. A profile of the first ticks
(`bench --profile`, enabled at tick 0) put all of it in the first `slow_step`, and inside it in the sweep over the members (the check
for members removed without an event): it took a list of **all** members, sorted it, and walked 200 of them a second, and took and
sorted a new list when the round was done: 141 ms at 20 000 members, at the first slow step and **every 100 seconds** after. The
sort is the cost (about 7 µs an element in this Lua).

`storage.fork_me_net.nlist` now holds the members in the order they joined; a member that leaves is replaced in it by the last
one (each node keeps its place in `li`); the sweep walks it and, when it finds a member whose entity is gone (`vanish`), looks at the
member that took its place. A save from before has no list: it is made once, sorted, at its first sweep (the cost it had every round).
The rebuild of the graph makes the list from the sorted units. Test: the graph test removes a cable without an event and runs the
slow step (the sweep finds it), and the graph removal test checks after every removal and after the rebuild that the list holds every
member once, at its place (`sweep_list_ok`).

| | before | this pull request |
|---|---|---|
| first tick after the load, 5000 members (ms) | 33.0 | **3.4** |
| first tick after the load, 20 000 members (ms) | 146.6 | **3.7** |
| a round of the sweep at 20 000 members (every 100 s) | 141 ms | none |

### The graph rebuild of `on_configuration_changed`
Phases at 20 000 members (3.9 s in the profile): finding the entities and sorting them 959 ms (the comparator read `unit_number`
twice per comparison), the nodes 1016 ms (nine property reads per member), the neighbours 1191 ms (one `find_entities_filtered` with
the names of all members per member), the components and `recompute` 539 ms, the cable pictures 127 ms. Changed: the unit numbers
are read once and sorted as numbers, a node reads each property once (the prototype's size per name, the force's name per index), the
neighbours come from a grid of the tiles the members cover (the members of the same force whose boxes share an edge, that connect:
what the query found). The graph removal test builds a grid, removes members, and then rebuilds the graph and checks that the
networks are the components of an independent search.

| graph rebuild | before | this pull request |
|---|---|---|
| 5000 members | 827 ms | **541 ms** |
| 20 000 members | 3.41 s | 3.14 s |

At 5000 the rebuild is a third faster; at 20 000 it is hardly faster: the rebuild allocates the nodes of 20 000 members while the
mod's heap is 200 MB alive, and the collector's work for that follows the size of the heap (the phases move, the sum does not). It runs
once, when the mod's version changes, while the save loads; the target of 0.3 s of the plan is not reached and is not pursued.

### A note on the 99th percentile at 20 000
`bench --check v0.3.0` flagged the 99th percentile (6.94 against 5.63 ms) and the ticks over 5 ms (120 against 74) at 20 000 with this
change, and it did not with the previous one. The change touches nothing that runs in a steady tick (a variant with the sweep switched
off has the same numbers), and the slow ticks are the same in number but not in place: the ticks over 5 ms of the 3600 of the window
fall into 300-tick buckets of 3, 13, 40, 26, 45, 9, 4, 7, 2, 5, 5, 0 before (159 in all) and 46, 19, 13, 7, 9, 16, 7, 4, 27, 9, 9, 3 after
(169 in all): the refill of the scene at tick 600 sets the system into a transient of about 2000 ticks, and where in it a few heavy
ticks fall depends on the heap the run started with (a variant that adds the old 141 ms of sorting at tick 0 to the new code moves
the numbers back towards the old ones). The sum is the same; the check, which looks at the 99th percentile of one window, reads the
shift as a regression. It is stated here and not hidden: a window that starts after the transient (the warm-up is 600 ticks, the
transient 2000) would measure the steady tick, which is the same before and after.

## Round four (issues #50 and #51): the maintainer's size

The maintainer's own base is one network of 2158 members (1767 cables, 2 underground cables, 189 interfaces and buses, 184
storage buses, 8 drives, 7 terminals) on Gregtorio Continued. In his game the mod costs 0.13 ms per tick with no window
open, and `/me-stats` showed 46 starved arrivals in 319 visits while the scheduler used about 1 % of its floor (issue #51).
The scenes of 5000 and 20 000 describe bases far beyond that, so round four starts with a scene of his size.

### The scene at the maintainer's size (`bench --sizes base`)

One network of 2158 members: the controller, 1769 cables (a block of cable columns joined to the spine fills the scene's
cable rows up to the count), the 189 interfaces and buses in the mix of the ME scene (34 import buses on chests, 23 export
buses into chests, 9 `pair` machines with their two buses, 15 import and 15 export buses on tanks, 38 interfaces with an
item row and inserters, 19 interfaces importing a tank, 19 exporting into one, 8 capacity probes), 184 storage buses (129
on chests, 55 on tanks), 7 drives of 256k item cells and one of fluid cells, 7 terminals; no pattern providers, level
maintainers, circuit interfaces or crafting CPUs (his network has none), no build burst. It runs with and without
Gregtorio Continued (`--with-gregtorio`). The window is the one of the other scenes; as there, the sources are filled and the
sinks emptied at its start, so the first visits arrive at full sources and empty sinks.

### Pull request 10 (issue #51): starved arrivals and the idle budget

#### What the starved arrivals were

Every starved arrival of the scene was logged with the rule that called it, and a second run polled the other side of every
block in every tick (an instrumented copy, not part of the pull request). On main (6137ad8), in the window of 3600 ticks:

| rule (scripts/fork-me-io.lua) | starved arrivals | in the last 40 s of the window | the other side, polled every tick |
|---|---|---|---|
| export bus, fluid: "it took at least 95 % of the most it ever took" | 499 | 320 | never empty: the bus's speed, not the tank, ended the insert |
| import bus, items: the chest at least 90 % full | 34 | 0 | full from the window's start (the bench fills the sources) |
| export bus, items: the target had run empty | 25 | 0 | emptied at the window's start (the bench empties the sinks) |
| interface side: the tank had run out / was full | 19 + 19 | 0 | the window's start |
| import bus, fluid: a full box | 17 | 0 | the window's start |
| interface row: the row had run empty | 19 | 15 | out for 1 to 26 ticks, 7 in the median |

* **A counting error.** An export bus with a fluid filter that inserts its speed's worth into a big tank or fluid box took
  "the most it ever took" at every visit and was counted as starved at every visit after the second; a starved visit halves
  the next interval and drops the learned share to its floor, so these buses also came back every 15 or 119 ticks. Fixed: the
  bus is starved only when the target's room ended the insert and it took about the most it ever took that way
  (`rec.froom`, a new field of the record, made at the first such insert).
* **The real ones are short.** What remains in steady state are interface rows emptied by inserters, which take in bursts;
  the row had been empty for a tick to half a second. In 11 of the 19 the learned share stood at 0.85; the others sat at the
  cap of 600 ticks with a share of 0.55 to 0.6, where the rate had jumped by more than 40 %. The share alone is not the
  cause.

#### The margin

With the count fixed, the headroom rule still saves visits that a small base has no use for: the scene used 0.46 of at least
16 visits per tick. The second option of the issue (no busy block waits longer than `busy / F` ticks) would bind at 5000 too:
2146 busy blocks at the end of the window, `busy / F` = 134 ticks against a median interval of 293 ticks, nearly twice the
visits there. The cap is therefore a share of the floor, not all of it: a busy block never waits longer than
`n / (F × MARGIN)` ticks (at least 15; `n` the units of the busy list, `F` the floor, `Sched.margin_cap`), so the busy blocks
spend at most `F × MARGIN` visits per tick on margin. The share was measured on the scene (three runs each, medians):

| N = base | script avg (ms) | visits per tick | starved in the window / in its last 40 s |
|---|---|---|---|
| main | 0.104 | 0.46 | 632 / 335 |
| count fixed, no cap | 0.106 | 0.46 | 133 / 15 |
| cap with MARGIN 1/64 (332 ticks) | 0.115 | 0.51 | 129 / 9 |
| cap with MARGIN 1/32 (166 ticks) | 0.133 | 0.76 | 117 / **0** |
| **cap with MARGIN 1/16 (83 ticks)** | **0.162** | **1.27** | 114 / **0** |
| cap with MARGIN 1/4 (21 ticks) | 0.331 | 4.39 | 108 / 0 |

MARGIN is 1/16: twice the share where the scene's starved arrivals end, at most one visit per tick at the default floor of
16, whatever the number of busy blocks. At 5000 the cap is about 2100 ticks and at 20 000 more, beyond the 600 ticks the
headroom rule ever waits, so it changes nothing there. The busy list's count and the floor are state and a map setting: the
same on every peer, and the save and load schedule test passes. The starved arrivals left in the window are the first visits
after the bench fills the sources and empties the sinks; main has them too.

`/me-stats` now says how long the other side had been out at a starved arrival: the visit records the tick it expects its
buffer to run out at the rate it saw (`rec.outt`), and a starved arrival counts `now - outt` (the estimate) or, when that is
negative, "ran out sooner than that rate said". Times under a second are shown in ticks ("median 0.0 s" was a block visited
within a tick or two). The benchmark reports the starved arrivals of the steady part of the window (from 1200 ticks after its
start) as `io starved, steady part`.

#### Numbers (quiet machine, game closed, `bench --check origin/main --sizes base,5000,20000`, three rounds in turns, medians)

| | origin/main | this pull request | verdict |
|---|---|---|---|
| base: script avg (ms) | 0.113 (0.106 to 0.113) | **0.165** (0.162 to 0.165) | +0.052 ms, by design |
| base: script p99 (ms) / ticks over 5 ms | 0.478 / 0 | 0.486 / 0 | ok |
| base: gc avg (ms) | 0.0326 | 0.0331 | ok |
| base: starved arrivals, window / steady part | 632 / 335 | 114 / **0** | |
| base: busy interval p99 (ticks) | 594 | 168 | |
| base: `pair` machines, items/s, fluid/s | 100 %, 6819, 45 790 | 100 %, 6799, 47 590 | |
| 5000: script avg (ms) | 1.190 | 1.199 | ok |
| 5000: p99 (ms) / ticks over 5 ms | 3.643 / 10 | 3.651 / 13 | ok |
| 5000: gc avg (ms) / Lua allocated (KB per tick) | 0.0864 / 55.14 | 0.0871 / 54.97 | ok |
| 5000: starved arrivals, window / steady part | 4538 / 967 | 4383 / 838 | ok |
| 5000: items/s, `pair` machines | 165 800, 100 % | 165 700, 100 % | ok |
| 20 000: script avg (ms) | 2.885 | 2.949 | ok (noise 0.088) |
| 20 000: p99 (ms) / ticks over 5 ms | 7.451 / 164 | 7.142 / 186 | ok |
| 20 000: gc avg (ms) / Lua allocated (KB per tick) | 0.127 / 102.5 | 0.118 / 101.8 | ok |
| 20 000: starved arrivals, window / steady part | 23 220 / 9014 | 21 460 / 7973 | ok |
| 20 000: items/s, fluid/s, `pair` machines | 638 400, 4.12 M, 99.7 % | 638 900, 4.09 M, 99.9 % | ok |

With Gregtorio Continued (`bench --check origin/main --sizes base --with-gregtorio`, three rounds in turns; the `pair` machines
make the first one-ingredient recipes of an assembling machine 2 there, as Gregtorio renames the vanilla four):

| N = base, Gregtorio | origin/main | this pull request |
|---|---|---|
| script avg (ms) | 0.120 | 0.196 (+0.076) |
| script p99 (ms) / ticks over 5 ms | 0.476 / 0 | 0.601 / 0 |
| gc avg (ms) / Lua allocated (KB per tick) | 0.060 / 5.19 | 0.073 / 8.51 |
| starved arrivals, window / steady part | 624 / 333 | 129 / 15 |
| busy interval p99 (ticks) | 594 | 155 |
| items/s, fluid/s, `pair` machines | 4623, 46 320, 67.0 % | 4734, 47 570, 67.0 % |

The 15 starved arrivals left with Gregtorio all come from one interface whose row item the network itself had run out of:
visits between the row running empty and the next arrival found nothing to take, and the visit after an import bus brought
some refilled the row and counted it (polled every tick: out for 5 to 800 ticks). No visit plan helps there; main has the same.
The `pair` machines stand at 67 % in both versions for a reason outside the scheduler (the same in both).

`regressions beyond the noise: 1` (vanilla), the script average at the base size (by design); everything else at 5000 and 20 000 is green. The noise of the machine: the rounds spread by up to 0.007 ms at the base size (6 %), 0.07 ms at 5000 (6 %), 0.09 ms at 20 000 (3 %).

The script time at the maintainer's size rises by 0.05 ms per tick (+46 % of 0.113 ms; in his game 0.13 ms would become
about 0.18 ms), the price of one visit per tick; in return no visit of the scene arrives at a target that had run out. The
`lua alloc KB per tick` of the base scene is negative in both versions (-3.2 and -3.8): the heap shrinks in the 300 ticks
with the mod's collector stopped, so at this size the engine's own collection steps go on and the number says nothing about
the allocation (at 5000 it is the same in every round, as before). That metric needs another method for small scenes: issue
named at the end of round four.

### Pull request 11 (issue #50, lever 11): the planner

#### The premise checked, and the scene fixed first

* **What the 437 ms were.** The planner scene timed plans through the remote `plan`, which rescans every pattern provider of
  the map before it plans (340 providers with Gregtorio). The crafting tab's preview does not rescan. And on Gregtorio its
  plans ended after 2 to 5 steps at keys the network cannot make: the products of the 41 patterns it cannot use as the scene
  places them (an ingredient larger than a machine slot, a fluid box too small: correctly refused), and byproducts. So the
  number was a provider rescan plus a plan that fails early.
* **The scene now** (`tools/devcheck/benchmod`, `planner_stock`): at the first probe every key a pattern needs that no usable
  pattern makes as its main product is stocked (100 000 each in spare drives: 80 items and 41 fluids with Gregtorio, 1 item
  and 4 fluids with vanilla); the targets are the items with the longest chain of usable patterns (Gregtorio: `eternity-wire`
  31, `eternity-ingot` 30, `hot-eternity-ingot`, `uxv-bending-machine`, `uxv-centrifuge` 29; vanilla: 9); each is planned
  through a terminal's crafting preview (the first call is a fresh plan, five more a refresh while nothing changed), once more
  without one stocked key the plan needs (a plan that fails), and at the start of a job of 10, which is cancelled at once.
  The deep Gregtorio plans now complete: 159 to 172 steps, 872 to 1310 nodes; at an amount of 100 two of them run out of a
  fluid and stop at the node limit (3059 nodes).
* **The callers.** The crafting tab's preview at every refresh of an open terminal with a picked item (once a second) and at
  every change of the pick or the amount; every job start (the Craft button, a level maintainer, the remote) plans once, scans
  the providers of the plan's patterns and plans again if one changed; a level maintainer whose start failed tries again
  every 300 ticks, each time with a full plan. In the maintainer's base (no providers, no maintainers) the planner does not run
  at all; with the crafting tab open it runs once a second.

#### What was changed (`scripts/fork-me-autocraft.lua`)

* **The stock is read lazily.** A plan read every plain item and fluid of the network into a table first (thousands of keys in
  a GregTech base); it now reads a key's count when it first asks for it (`base_count`, the same rule: plain items without data
  or quality, and fluids, of a usable network).
* **Alternatives are undone, not copied.** For a key with several patterns the plan copied its whole state (stock, surplus,
  reserve, missing, loops, steps, order) twice per alternative. The alternatives now run on the same tables; while one is
  tried every write is journaled as (table, key, value before) and undone in reverse to where it started. The state after an
  undo is the state the copy held.
* **What a node reads of a pattern is made once per pattern** (weak, per load): its ingredients as keys and amounts, the yield
  of a key; the job steps' cache of #48 is shared. The hot path of a node (surplus, stock, reserve and their journal) is
  written out.
* **Kept plans.** A plan is a pure function of the network's patterns (`ensure_patterns` makes a new table at every change, so
  its identity says whether they changed) and of the stock it read. The planner keeps its last plans per network, key and
  amount with what each key read from storage held (`base`) and how much was asked of it in all, every alternative counted
  (`demand`). A kept plan is given back when the patterns are the same table and every key it read holds the same amount, or
  held and holds at least all that was asked of it (then every take was whole, before and now, and the plan is the one a fresh
  plan would be). A stock below that, a pattern added or removed, a provider or its machine built or removed, the network split,
  joined or without power make a new plan. The CPUs are not part of a plan (the preview reads them every time). A network that
  works keeps changing its counts (`net.cver` changes nearly every tick), so a key per network version would almost never be
  kept; the check per key it read keeps it while there is enough of everything.
* **Where kept plans live.** Outside `storage`, in the module (at most 16 per network). They are derived from the state only: a
  peer that has none (it joined, it loaded) makes the same plan fresh, so every peer acts alike; nothing decides by them that a
  fresh plan would not decide the same way. A caller gets a copy of the plan's tables (a maintainer keeps `missing`, the start
  sets `biggest`).
* The node limit (3000) and the depth limit (40) stay: with the plans now 5 to 12 ms on Gregtorio there is no reason to change
  what a plan finds.

#### The plans are the same

`bench --planner-only --compare-plans origin/main` plans the targets and every n-th item of the chain of usable patterns at
amounts 1 and 37 with both versions (fresh plans) and compares ok, missing, what is taken from storage, the patterns and their
order, runs, loops and bytes: **578 plans of vanilla and 318 of Gregtorio, none differs**. The runtime test `ME kept plans test`
(`runtimemod/plans.lua`) compares every plan through the kept plans with a fresh plan of the same state over 16 cases: the same
state, a key the plan never read, stock above what was asked (kept); stock below it and back, a pattern added and removed, a
provider built and removed, the chest of the patterns removed and built, the network split and joined (dropped); a CPU busy
and free (kept, the preview's `no-free-cpu` follows). With the validity check switched off it fails on 11 of them.

#### Numbers (quiet machine, game closed, `origin/main` and the working copy in turns, three rounds, medians, ms)

| Gregtorio (2650 patterns) | origin/main | this pull request |
|---|---|---|
| fresh plan, deep items that complete (159 to 172 steps) | 52.9 to 144.2 | **3.8 to 6.2** |
| fresh plan stopping at the node limit (x100 of the uxv machines) | 321.8 / 325.0 | **11.1 / 11.8** |
| failing plan (one stocked key withdrawn) | 154.9 to 238.6 | **8.8 to 9.2** |
| a refresh of the preview while nothing changed | 63.1 to 313.6 | **0.10 to 0.14** |
| job start of 10 (plan, provider rescan of its patterns) | 94.9 to 344.8 | 37.9 to 50.2 |
| script time of the window (ms per tick) | 0.256 | 0.245 |

| vanilla (321 patterns) | origin/main | this pull request |
|---|---|---|
| fresh plan (25 to 36 steps) | 0.82 to 3.58 | 0.31 to 1.32 |
| failing plan | 0.84 to 5.45 | 0.26 to 0.78 |
| a refresh of the preview while nothing changed | 0.75 to 3.55 | 0.06 to 0.16 |
| job start of 10 | 6.6 to 17.7 | 6.1 to 9.0 |

`bench --check origin/main --sizes base,5000` (three rounds in turns): green, regressions 0; base 0.1515 against 0.1511 ms,
5000 1.115 against 1.108 ms, p99 3.19 against 3.12 ms, crafts 344.3 per second and the maintainer reaction 0.083 s in both.
The noise of the rounds: up to 0.023 ms at 5000 (2 %); the planner timings of one call spread by up to 30 % between rounds on
the old code (the collector's steps land in them), by up to 10 % on the new.

#### The targets

| Target (prompt for round four) | Result |
|---|---|
| a preview refresh while nothing relevant changed costs nothing measurable | **met**: 0.10 to 0.14 ms with Gregtorio (the preview's CPU list included), 0.06 ms with vanilla |
| a fresh plan of the deepest GregTech item at most 50 ms | **met**: 3.8 to 6.2 ms complete, 11.8 ms at the node limit |
| no tick over 16 ms because of a plan | **met for the plan** (at most 11.8 ms, at the node limit); spreading a plan over ticks is not needed. **Not met for a job start**: 38 to 50 ms with Gregtorio, of which the plan is 4 to 12 ms and the rest the rescan of the providers of the plan's patterns before the start (`rescan_plan`, 160 steps' providers). That rescan is lever 6 (provider rescans) and stays for its own pull request |
| node limit 3000, depth limit 40 | kept |

### Pull request 12 (issue #50, lever 6): the scan of the pattern providers

#### Where the job start's time went

A job start plans, scans the providers of the plan's patterns (`rescan_plan`, so a machine changed since the round robin's last
scan is seen) and plans again if a scan found a change. Timed with profilers in the start of `eternity-wire` (Gregtorio, 160 steps):
the plan 4.7 ms, the scan of its 97 providers (835 pattern slots, 843 machine checks) 48.8 ms, of it `P.normalize` 14.0 ms (a new
clean copy of every slot's pattern at every scan), `target_for` 21.3 ms (the pattern's ingredients and products made anew per
machine, `entity.prototype.crafting_categories` and the recipe prototype read per check, the machine's recipe, input slots and fluid
boxes read once per slot), `P.id_of` 3.1 ms, the four `find_entities_filtered` of the neighbours 2.9 ms and the signature string
of the scan (the slots' ids, machines and reasons concatenated) most of the rest. The round robin rescan (one provider every two
ticks) pays the same per provider.

#### What was changed (`scripts/fork-me-autocraft.lua`)

* **What the scan reads of a pattern alone is kept.** The clean pattern and its id per slot content (weak, per load: a slot's pattern
  is replaced, never changed in place, and `normalize` reads only the prototypes and the item aliases, which do not change while the
  game runs); per pattern its ingredients and products (the cache of #48, now shared with the scan), whether an item ingredient is
  larger than a stack, the number of item ingredients, a fluid ingredient, the recipe's category; per machine prototype its crafting
  categories, fixed recipe and fluid box prototypes; per fluid its default temperature. The scan hands out the same pattern table
  every time, so the planner's and the job steps' caches per pattern keep it as well.
* **A machine is read once per scan.** The scan asks the same machine about every slot of the provider (nine) and nothing changes
  during a scan: a view of the machine reads its type and unit number, and when first asked the set recipe, the input slots, the
  force's recipes and its fluid boxes (each box's prototype, filter, capacity and connections once). `fluid_map`, which the job
  steps use on the entity itself, takes the view unchanged.
* **The scan compares, it does not build a signature.** Whether the scan found something else than the last one (the network, the
  priority, a slot's pattern, its first reason, its machines in order: what the signature string held) is compared with the last
  scan's records; the first reason of a machine that cannot do a pattern is kept with the slot (`why`, also when another machine
  can), the priority as `scanned_priority`. `p.sig` is dropped at the first scan. A save of an older version makes the network's
  patterns once more at its first scan of each provider (the records have no `why` yet), which changes nothing they hold.

#### The scan is the same

* `bench --planner-only --compare-plans origin/main` now also compares what the scan finds at every provider of the planner scene
  (each slot's pattern id, ok, reason and machines) and the network's ignored patterns by reason: **vanilla 578 plans and 38 providers,
  Gregtorio 318 plans and 340 providers, none differs.**
* The runtime test `ME provider scan test` (`runtimemod/scan.lua`, 8 states) puts a provider next to each kind of machine (a
  macerator with its recipe, a chemical reactor with fluid ingredients, a furnace, a chest, a molecular assembler, two chests of one
  product) with patterns for every reason (ok, `category`, `not-researched`, `no-recipe`, `furnace`, `stack`, `fluid-box`,
  `fluid-pipes`, `no-machine`), then changes what only a scan sees, without an event: the macerator's recipe cleared and set, a pipe
  at the reactor's fluid input built and removed, a recipe's research taken and given back, the assembler removed and built again, a
  second chest beside a provider; and a provider's priority. After each change the remote `plan` rescans, and the network's ignored
  patterns and the machines of each pattern (`pattern_targets`, a test remote) must be what `provider_info` (a scan of each provider)
  says; with nothing changed a plan stays kept (no new patterns). The test passes on `origin/main` too (without `pattern_targets`);
  with a comparison that sees only the pattern ids it fails in 5 of the 8 states.

#### Numbers (quiet machine, game closed, `origin/main` and the working copy in turns, three rounds, medians, ms)

| job start of 10 (plan, scan of the plan's providers) | origin/main | this pull request |
|---|---|---|
| Gregtorio, deep items that complete (`eternity-wire`, `eternity-ingot`, `hot-eternity-ingot`) | 36.7 to 37.3 | **12.0 to 13.2** |
| Gregtorio, x10 of the uxv machines (the plan stops at the node limit: about 10 ms of it is the plan) | 47.5 / 48.3 | **20.1 / 20.2** |
| vanilla with Space Age (321 patterns) | 5.7 to 8.5 | **1.6 to 2.0** |

The scan of the 97 providers of the `eternity-wire` start alone: 48.8 ms before, 8.2 ms after (the neighbours' four searches 2.0 ms
of it, the slots 5.5 ms). The fresh plans, the failing plans and the preview's refresh are the same as before within the noise (the planner was not changed).

`bench --check origin/main --sizes base,5000` (three rounds in turns): green, regressions 0. Base 0.1421 against 0.1420 ms (no
providers); 5000 (200 providers, rescanned in the round robin) script avg 1.051 → 1.018 ms, p99 3.05 → 3.03 ms, ticks over 5 ms
7 → 6, garbage collection 0.075 → 0.064 ms, allocation 55.0 → 51.6 KB per tick; crafts, latencies and throughput the same.

#### The targets

| Target | Result |
|---|---|
| no tick over 16 ms because of a job start | **met for every start whose plan completes** (12 to 13 ms with Gregtorio); a start of 10 uxv machines, whose plan stops at the node limit, costs 20 ms, of which about 10 ms is the plan (lever 11, node limit kept) and 9 ms the scan of its 105 providers |
| the scan finds the same | the same plans, provider scans and ignored patterns as `origin/main`; the runtime test |

What is left of the scan is real work: the neighbour search (about 20 µs per provider) and each slot's checks against the live
machine (about 6.6 µs per slot). Scanning fewer providers before a start (only those not scanned for a while) or keeping the
neighbours between scans would no longer see every change at once (a machine's recipe set by hand, a pipe, a machine built by
another mod without an event), so it was not done.

### Pull request 13 (issue #50, lever 8): the terminal's entries and tabs

#### What an open terminal paid

An open terminal refreshes its tab once a second. The storage tab called `entries`: every key of the network parsed
(`N.contents`, two pattern matches and a table per key), its prototype looked up, the list sorted with `table.sort`, then a
signature string of up to 400 entries (`key=count` each) compared with the last one, and when it differed, which in a working
network is every second, the grid cleared and all 400 buttons made again (and an open tooltip closed). The cells tab copied every
cell's whole contents (`drive_info`) to show its fill, types and partition.

#### What was changed

* **`entries` keeps its lists** (`scripts/fork-me-terminal.lua`): per network (weak), search, sort and kind, with the network's
  contents version `net.cver` (every change of an amount counts it up; the circuit interfaces' shared signal list already relies
  on it) and whether the network was usable. Unchanged: the same list is given back. Changed: the entries are made again from
  `net.items` with what each key reads alone kept per key (name, quality, data, whether the prototype exists; per load), put in the
  order of the last list and sorted by an insertion sort, which moves only what changed (more than 4n + 64 moves: `table.sort`).
  The order is a strict total order (ties by key), so the result is the one `table.sort` gives. At most 16 lists per network,
  outside `storage` (derived only).
* **The storage tab sets only what changed.** What the grid shows is kept in `storage` as before (every peer must set the same
  buttons), now as the keys and amounts per button instead of a signature string: a button whose amount changed gets the new
  number (and a fluid its tooltip), a button whose key changed is made again in its place (`G.slot` with an index); a new sort,
  kind or number of buttons builds the grid anew as before. A window of an older version (a signature string) is built anew once.
* **The cells tab reads light** (`N.drives_of(net, true)`, `drive_info(drive, true)`): without the copies of each cell's items and
  cards, which the tab does not show.

#### The entries are the same

The runtime test `ME terminal entries test` (`runtimemod/entries.lua`) compares, every 20 ticks of the whole run (both halves of
the save and load), the entries through the kept lists with entries made from nothing (`fresh`) for every terminal of the map and
every sort, kind and search (12 combinations): 17 952 lists, 32 400 given back unchanged, 1121 sorted again from the last one,
none differs. Its own network changes an amount before every round (ties included). With the check of the contents version
removed it fails at its first round.

The GUI side cannot run headless (no player): the in-place update of the buttons is the maintainer's test in the game.

#### Numbers (quiet machine, game closed, `origin/main` and the working copy in turns, three rounds, medians, µs; ME scene at 5000, 855 item types)

| window probe (a remote call: each line holds the copy of the returned list, about 1.5 ms for the 855 entries) | origin/main | this pull request |
|---|---|---|
| entries (all, by count), first refresh | 4991 | 3912 |
| entries (all, by count), nothing changed | 4813 | **1524** (the copy alone) |
| entries (all, by count), one amount changed | 4885 | 2753 |
| entries (items, by name), first refresh | 4909 | 3788 |
| entries (search 'iron') | 1803 | **220** |
| cells (the light data) | 11 818 | 7386 |

Without the copy, which a window does not make: a refresh of the storage tab while nothing changed from about 3.3 ms to a few µs,
after one amount changed to about 1.25 ms, a first refresh to about 2.4 ms. The GUI work on top shrinks from 400 new buttons per
second to one number per changed amount.

`bench --check origin/main --sizes base,5000` (three rounds in turns): green, regressions 0 (no terminal is open in the scenes).

#### The targets

| Target | Result |
|---|---|
| a refresh of an open terminal under 0.5 ms when nothing changed | **met**: a few µs (the kept list) |
| at most 2 ms when everything changed | **met after a change** (about 1.25 ms: the list is sorted again from the last one); **not met for a list made from nothing** (the first refresh of a window, a new search: about 2.4 ms with 855 types, of which `table.sort` is most) |
| the GUI side | the maintainer's test in the game: an open terminal on a busy network, `show-time-usage` of mod-me-network, and an open tooltip of a slot that must stay open while amounts change |

### Measured and not built (issue #50): lever 7, lever 10, the long window at 20 000

#### Lever 7, the circuit interfaces

The profile at 5000 (100 circuit interfaces, 855 item types, the default of 10 updates per second): `circuit.visit_circuit` 0.152 ms
per tick, 913 µs per call. Of it `circuit_step` 823 µs per call, which is the write of the section (`section.filters` with about 900
signals; the engine probe: 908 µs for 1000), and `network_signals` (the shared sorted list the issue named) 1559 µs per build but
0.02 builds per tick: **0.026 ms per tick, 2.5 % of the script time**, under the 5 % of the rule. The write is the engine's work
(about 0.7 µs per signal). A probe of lighter filter forms (353 item and fluid signals, 50 writes each): with `quality` and
`comparator` 0.250 ms, without `comparator` 0.237 ms (the same section read back), without `quality` 0.221 ms but a different
section (no quality on the signal). So nothing exact makes the write cheaper; its total is bounded by the setting "circuit
interface updates per second" by design. Not built. (Built in issue #420 as "write only what changed": see "The performance
levers of issue #420" below.)

#### Lever 10, the interfaces' side tanks

Every ME Interface has four hidden side tanks, so a pipe can connect at any side (a side imports by default). Measured in turns at
5000 (three rounds, medians), with a temporary change that keeps a side tank only where something is connected, the side exports or
the tank holds fluid (the scene's fluid I/O unchanged: 1 200 401 fluid per second in both, 22 269 idle):

| 5000 | four tanks per interface | only the connected sides | |
|---|---|---|---|
| busy: script / engine / whole update (ms) | 1.026 / 0.662 / 1.688 | 0.997 / 0.601 / 1.598 | whole −5.3 % |
| idle: script / engine / whole update (ms) | 0.520 / 0.330 / 0.851 | 0.495 / 0.264 / 0.759 | whole −11 % |
| save size | 2.6 MB | 2.5 MB | |

(Without any side tank, the scene's fluid I/O included: idle engine 0.324 → 0.234 ms, script 0.52 → 0.33 ms; an upper bound.)

About 5000 unconnected tanks cost the engine 0.06 to 0.07 ms per tick: some 13 ns per tank and tick. The maintainer's base (189
interfaces and buses) would save under 0.01 ms. Tanks only where needed would need a tank at the moment a pipe, pump or tank is
built at a side (the build events), and a migration that removes the empty unconnected tanks of saves; a pipe that another mod
builds by script without an event would no longer connect. Not built (the maintainer's decision, 2026-10-05). (Built in issue
#420 with a fallback for what comes without an event: "The performance levers of issue #420" below.)

#### The long window at 20 000 on this machine

`bench --check v0.3.0 --sizes 20000 --ticks 10800 --burst 0 --runs 3` on main 5244fb1 (game closed, in turns): script avg 2.317 →
2.489 ms (+7.4 %), p99 5.20 → 5.75 ms (+10.5 %), ticks over 5 ms 130 → 174, the collector 0.084 → 0.101 ms (within the noise),
items per second 275 500 → 334 900 (+21.6 %), fluid 1.83 → 2.55 million per second (+39.6 %). Per unit moved main is cheaper
(script ms per 1000 items per second 0.0084 → 0.0074). The Linux machine of issue #50 saw the same direction but +43 % on the 99th
percentile and +35 % on the collector; on this machine the long window is steady (±0.09 ms on p99 between rounds), and what is open
at 20 000 is the ticks over 5 ms (the fluid interface streaks, "What was tried against the 99th percentile at 20 000").

### Issue #56: the window at 20 000 and where the ticks over 5 ms come from

#### Two changes of the benchmark (`tools/devcheck/devcheck.py`)

* **`--check` at 20 000 and more measures 10 800 ticks** unless `--ticks` is given (the maintainer's decision): the refill
  transient of about 2000 ticks after tick 600 is then a small part of the window. 5000 and `base` keep the 3600 ticks, and their
  baselines.
* **The benchmark mod's own sample ticks are left out of the timing**, as the ticks next to the two probes already were: every
  300 ticks inside the window it calls the remote `backlogs` (a walk over every block record with the counts by park and probe
  reason, at 20 000 several ms), and once the scheduler's counters (tick 600 + 1200). Versions without the remote (0.3.0) paid
  nothing there, so `--check v0.3.0` counted about 35 of main's ticks over 5 ms per 10 800 ticks that were the benchmark's.

#### Where the ticks over 5 ms are

One run at 20 000 (10 800 ticks, main 5244fb1), the script time per tick by its phase in 60 ticks (median of the other phases
2.38 ms): ticks with `tick % 6 == 0` are 0.7 ms dearer and hold 137 of the 227 ticks over 5 ms; `tick % 60 == 0` is 2.8 ms
dearer (49 of them); `tick % 300 == 0` held 35 (the benchmark's sample, above). Profilers per part of the tick, by phase (ms per
tick): the circuit interfaces (the hooks of the job step) 0.92 at `% 6`, 0.70 at `% 60`, 0.03 elsewhere: at the default 10
updates per second `Sched.per_second` gives the budget to every 6th tick, and a write is a section of about 900 signals (0.73 ms,
the engine's); the network's slow step (`on_nth_tick` 60) 0.65; the interfaces and buses 1.69 to 1.81 in every phase. The fluid
interface streaks of round three are gone since #46: at 20 000 a fluid side costs 17.6 µs per interface visit on average
(`interface_sides`), `export_side` 40 µs, against 139 µs for a whole interface visit.

**Tried, not kept:** the circuit budget 3 ticks later (`per_second(rate, tick + 3)`), so a write never falls on the slow step's
tick or the CPU assignment's at the default rate. `bench --check origin/main --sizes base,5000,20000` (three rounds in turns):
20 000 avg 2.560 / 2.579 ms, p99 5.39 / 5.40 ms, ticks over 5 ms 175 / 178; no difference. The ticks over 5 ms are the I/O
ticks that a 0.7 ms write lands on, wherever it lands; the write itself cannot be made cheaper exactly ("Measured and not
built", lever 7).

#### Against 0.3.0 now

`bench --check v0.3.0 --sizes 20000 --burst 0 --runs 3` with both changes (main 5244fb1, game closed, in turns): **green**,
regressions 0. Script avg 2.381 → 2.495 ms (+4.8 %), p99 5.33 → 5.44 ms (+2 %), ticks over 5 ms 147 → 162 (+10 %, noise ±28),
the collector 0.097 → 0.124 ms (noise ±0.022), while main moves 21.6 % more items and 39.6 % more fluid per second, makes 7.6 %
more crafts and keeps the `pair` machines at 99.97 % (0.3.0: 98.3 %).

## Round five (issue #59): the storage engine

Profiles of main 6cf2ad0 at 20 000 and at the maintainer's size (`bench --profile`), the levers and their rule in #59.

### Lever 1, storing: measured, under the rule

At 20 000 an insert called `put` 10.4 times (79 817 inserts, 828 066 puts in 3600 ticks). Counted by call site and outcome: 741 849
of them were storage buses partitioned for the key and marked full for it (`cell.full[key]`, until the bus's next read), which `put`
refuses at once; 80 407 stored into a cell that held the key. The refused calls cost about 0.1 ms per tick at 20 000 (without the
profiler's 0.92 µs per call); skipping them without the call would save about 0.07 ms, 3 % of the script time; at the maintainer's
size a few µs. Not built.

### Lever 2, the holder lists (`scripts/fork-me-network.lua`)

The three sorted lists of a key's holders (by cell id for the uniform insert, by rank for the ranked insert and the room count, the
extraction order) were dropped whenever a cell started or stopped holding the key and sorted anew at the next use. At 20 000 the
extraction order alone was sorted 907 times in 3600 ticks over 220 cells on average (98 % of the calls found it kept; a sort cost
about 0.58 ms), the holder lists as often: about 0.24 ms per tick together, 10 % of the script time. At the maintainer's size the lists
hold about ten cells.

* **The lists follow the change in a copy.** A cell that starts holding the key is put in at its place, one that stops is taken
  out, in a copy of the list (no sort): an insert or extraction that walks the old list while a cell starts or stops holding the key
  (both happen inside those walks) walks it to its end unchanged, as when the list was dropped. The order of a list is a strict
  total order of values that change only with the network's order (a cell, a priority, a partition: `net.order_dirty`, new lookups;
  every change of a partition goes through `touch_order` or `ext_touch`), so the copy is the list a sort would make. While the
  lookups are about to be made anew, or for a cell they do not know, a list is dropped as before.
* **The holder cursors (#46) move to the copy**: an entry put in before a cursor sets it back to the entry (it may take the key), an
  entry taken out before it moves it one back.
* **Only a list read since its last change is copied**; one that changes again before anybody reads it is dropped and sorted at
  its next use (a burst of 1000 builds changes lists many times in one tick: with a copy per change the burst build at 20 000 cost
  85.6 → 94.7 ms).

**Tests.** The runtime test `ME holder lists test` (`runtimemod/holderlists.lua`) checks every 10 ticks of the whole run (both
halves of the save and load) every kept list of every network against the list sorted anew from the index and every cursor on a kept
list against its rule (the entries before it are internal cells that cannot take the key, or partitioned ones for the walks that
skip them), through the test remote `check_holder_lists`: 138 rounds, about 4 700 lists. Its own network (one drive of four 1k cells)
puts the cursor behind two full cells and then makes a cell before it a holder: the next plate must go into that cell, not into the
fourth. A copy that puts the cell one place early fails at tick 150; cursors that do not move back fail the case (the next plate goes
into the fourth cell) and the check.

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput per kind of endpoint identical at every size.

| | origin/main | this pull request |
|---|---|---|
| 20 000: script avg / p99 (ms) | 2.565 / 5.54 | **2.441 / 4.86** |
| 20 000: ticks over 5 ms | 165 | **95** |
| 20 000: burst build / remove (ms) | 85.2 / 183.2 | 88.3 / 180.1 |
| 5000: script avg / p99 (ms) | 1.084 / 2.97 | 1.086 / 2.94 |
| base: script avg / p99 (ms) | 0.1499 / 0.419 | 0.1502 / 0.424 |

An earlier series without the rule for unread lists (copies at every change): 20 000 avg 2.462 → 2.407 ms, p99 5.27 → 4.75 ms, ticks
over 5 ms 141 → 89, the burst build 85.6 → 94.7 ms (flagged).

### Lever 3, the job steps (`scripts/fork-me-autocraft.lua`)

At 20 000 the profile of main d27cdae gave `job_step` 244 µs per call, 2 calls per tick; about a third of that was the profiler's
own wrappers (1.83 µs per wrapped call, some 45 per step). With timers around the parts of a step instead (a `LuaProfiler` per part,
3600 ticks, 7200 steps, the same scene), a step cost 141 µs, 0.28 ms per tick (11 % of the script time):

| part of a step | main | this pull request |
|---|---|---|
| finding a machine (`find_crafter`, 15 986 calls) | 407 ms, 25.5 µs per call | **169 ms, 10.6 µs** |
| the leases (30 071, of which about 9 400 were closed) | 237 ms | 239 ms |
| handing over (collecting what the machine holds, `start_lease`) | 167 ms | 151 ms |
| the batch (what the pool holds, one stack, 23 186 times) | 125 ms, 5.4 µs | **70 ms, 3.0 µs** |
| the head (network, CPU, position) | 67 ms | 64 ms |
| closing and the end | 13 ms | 13 ms |
| **per tick** | **0.282 ms** | **0.196 ms** |

The scene's 200 jobs share about 60 patterns with 13 machines each; most steps wait for a machine (7114 of 15 986 searches found
none). The counts of every part (steps, searches, hand-overs, leases) are the same in both versions: the jobs do the same.

* **`find_crafter` reads the step's lists**: it read the recipe prototype's `ingredients` and `products` (a new table of tables at
  every read, 3 and 2 µs) for every free machine it looked at, twice; it uses the job step's cached lists now (`step_ingredients`,
  issue #43), as the processing steps already did.
* **The busy test first**: `s.busy` (a table read) before `e.valid` (an engine call), so a busy machine costs no engine call.
* **The second pass looks at the first pass's finds only**: the first pass walks the targets for a free machine that has the recipe
  and collects the free ones with another recipe on the way; the second pass (switch one of them) walks only those, in the same
  order. A search that found nothing walked every target twice before (13 per pattern in the scene). Nothing the first pass does
  changes a machine the second one looks at (it reads, and it rejects machines that have the recipe), so the machine taken is the same.
* **Stack sizes per item name** (per load, outside `storage`): the batch read `prototypes.item[name].stack_size` for every item
  ingredient and product of every hand-over (about 1 µs each).
* **The job's position** is a new table only when it changed (it was made anew at every step).

What is left is mostly the engine's work: a lease looks at its machine every step (its recipe, its progress, its input; about 5 µs), a
closed lease collects the products and takes the unused ingredients back (about 15 µs), a hand-over inserts the ingredients.

**Below the rule, built on the maintainer's call**: the step time falls by 30 %, the script time at 20 000 by 0.09 ms by the
parts' timers (3.3 %) and 0.10 ms in the benchmark below (4.3 %), under the 5 % of #59;
there are no job steps at the maintainer's size (no crafting CPU in the `base` scene).

**Test.** The runtime test `ME crafter choice test` (`runtimemod/crafter.lua`): one provider with a crafting pattern and three ME
Molecular Assemblers around it, in the order the provider finds its neighbours. A free machine with the recipe is taken before the
first one with another recipe is switched; with none, the first one in that order is switched; one switched off by script is
skipped. A second pass that walks its finds backwards fails case 2.

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput per kind of endpoint identical at every size (the provider crafts too).

| | origin/main | this pull request |
|---|---|---|
| 20 000: script avg / p99 (ms) | 2.352 / 4.74 | **2.251 / 4.38** |
| 20 000: ticks over 5 ms | 87 | **53** |
| 20 000: gc avg (ms) / lua alloc per tick (KB) | 0.104 / 102.9 | 0.084 / 95.4 |
| 20 000: burst build / remove (ms) | 87.0 / 174.6 | 84.7 / 179.0 |
| 5000: script avg / p99 (ms) | 1.009 / 2.83 | 0.978 / 2.78 |
| 5000: lua alloc per tick (KB) | 51.6 | 48.4 |
| base: script avg / p99 (ms) | 0.1447 / 0.392 | 0.1419 / 0.389 |

The whole script time at 20 000 falls by 0.10 ms (4.3 %), a little more than the parts' timers say (7.5 KB
less garbage per tick as well).


### Levers 4 and 5, the storage bus visits and the garbage (`scripts/fork-me-targets.lua`, the storage buses, `fork-me-io.lua`)

Timers around the parts of a storage bus visit (main 2dcb8a8, 3600 ticks, a `LuaProfiler` per part, which adds about 1 µs to each):

| | base | 20 000 |
|---|---|---|
| item side: visits per tick, µs per visit | 1.1, about 15 to 20 | 8, about 20 |
| fluid side | 13 µs per tick | 5 visits per tick, 19 µs each |
| share of the script time | about 27 % | about 11 % |

No part stands out: finding the target, the inventory, `get_contents` (1.7 µs at 20 000), the comparison with the snapshot
(`N.ext_sync`, 4 µs), the scheduler around the visit. Fewer visits would change when the network sees a chest change: not built.

The garbage (`--profile --alloc` with few wrapped functions; every wrapped call adds 0.17 KB of its own): at 20 000 the mod makes
about 95 KB per tick (interface visits about 2 KB each, job steps, the circuit interfaces' signal lists, storage bus visits about
1 KB each), at the maintainer's size about 8 KB, where the collector costs 0.024 ms per tick, 16 % of the script time (its share of
the benchmark mod is not known). What a visit makes is mostly the engine's objects, measured in a probe mod (bytes per call):

| | bytes |
|---|---|
| `entity.fluidbox` | 56 |
| `fluidbox[i]` (a table of the fluid) | 312 |
| `fluidbox.get_fluid_segment_id` (the method object) | 88 |
| `fluidbox.get_fluid_segment_contents` | 232 |
| `entity.get_inventory` | 144 |
| `inventory.get_contents()`, two kinds of items | 888 |
| `{}` / with two keys | 88 / 200 |
| `unit .. ":ext"` (a number's string) | 0 (but 1 µs) |

Built, the cheap part of both levers (the same behaviour):

* **An entity's LuaFluidBox and inventory once per load** (`T.fluidbox`, `T.inventory`: weak tables keyed by the entity object the
  record keeps; an object that turned invalid is made anew; nothing saved): the storage bus's inventory, the interface's side tanks,
  the buses' targets and probes.
* **The snapshot table of a storage bus read is reused** (item and fluid side; `N.ext_sync` only reads it).
* **The fluid side asks for the segment id once per visit** (the claim passes it to the read), and the segment's key `"s<id>"`
  comes from a cache (a number's string costs 1 µs; bounded at 4096 ids), as does an external cell's id `"<unit>:ext"`.

Allocation profile (600 ticks, the collector stopped): at base the scheduled work makes 10.9 → 9.6 KB per tick (−12 %), a storage
bus visit 1.66 → 1.28 KB, a fluid storage bus visit 0.74 → 0.44 KB; the storage buses' time per tick 64 → 55 µs at base and 397 →
347 µs at 20 000 (both with the profiler's wrappers).

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput per kind of endpoint identical at every size.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1432 / 0.394 | **0.1380 / 0.355** |
| base: gc avg (ms) | 0.0246 | 0.0226 |
| 5000: script avg / p99 (ms) | 0.984 / 2.77 | 0.969 / 2.75 |
| 5000: gc avg (ms) / lua alloc per tick (KB) | 0.062 / 48.4 | 0.049 / 44.7 |
| 20 000: script avg / p99 (ms) | 2.263 / 4.43 | **2.203 / 4.38** |
| 20 000: gc avg (ms) / lua alloc per tick (KB) | 0.100 / 95.4 | 0.084 / 86.6 |
| 20 000: mod heap alive (MB) | 249.8 | 260.1 |

The script time falls by 3.6 % at the maintainer's size and 2.7 % at 20 000: under the 5 % of #59, built on the maintainer's call.
The price is memory: the cached objects keep about 10 MB alive at 20 000 (2.6 MB at 5000, 0.15 MB at base), which the collector
walks as well; its time still falls.

## Round six (issue #115): the cost of each visit, the scheduler

### An exclusive profile

`bench --profile` times inclusive: a wrapped call's time contains its callees', and every wrapped call adds about 0.8 µs, which
dominates functions of a few µs. For this round the wrapper was replaced (in the instrumented copy only, a scratchpad script) by
one that keeps a stack: a wrapped callee stops its caller's timer, so each function gets its own time. The top of the list (µs of
own time per call, wrapper overhead of the callees included):

| | base | 20 000 |
|---|---|---|
| `Sched.run` (the queue's own work, 3 or 5 calls per tick) | 6.5 | 7.3 |
| `Sched.at` / `Sched.slot` | 2.2 / 2.2 | 1.8 / 2.6 |
| `interface_step` | 20.5 | 21.1 |
| `insert_key` / `extract_key` | 10.7 / 7.5 | 11.8 / 15.0 |
| `N.storable` (17 calls per tick at 20 000) | 5.2 | 4.6 |

The scheduler's internals (`arrive`, `drain`, `compact`, `visit_one`, `list_of`) are each about 1 µs per call, many calls per
tick. Two of their costs were garbage: `compact` made a new empty table at every drain of a list (9 drains per tick at base, 15 at
20 000, most of the lists empty already) and every tick's list of due units was dropped after it came due.

### Built (the same behaviour)

* **The scheduler empties its lists in place** (`compact`) and keeps up to 64 emptied per-tick lists for the next ticks that need
  one (`M.at`); outside `storage`, a list holds what it held before.
* **`N.storable` reads an item's prototype once per name and load**: the prototype, its class, whether it spoils (a quality scales
  the spoil time, so an item that does not spoil at normal quality spoils at none) and whether a stack of it can be damaged.
  Before, every stack read `stack.prototype` and `get_spoil_ticks` (new objects at every call).
* **`N.insert` and `N.extract_to` ask once per name (per key) whether the item exists** (`prototypes.item[name]` makes a new
  object at every call; the key cache is bounded at 4096 keys).

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput per kind of endpoint identical at every size.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1375 / 0.366 | **0.1335 / 0.353** |
| 5000: script avg / p99 (ms) | 0.992 / 2.77 | **0.942 / 2.68** |
| 5000: lua alloc per tick (KB) | 44.7 | 41.1 |
| 20 000: script avg / p99 (ms) | 2.236 / 4.36 | **2.148 / 4.33** |
| 20 000: ticks over 5 ms | 59 | 49 |
| 20 000: lua alloc per tick (KB) / mod heap alive (MB) | 86.6 / 260.1 | 79.2 / 262.8 |

−2.9 % at base, −5.0 % at 5000, −3.9 % at 20 000; built on the maintainer's call. The emptied lists keep their array part
(about 2.7 MB more heap at 20 000, where the backlogs are long).


### Part 2: the interface's slot walk, full storage buses, the allocation meter

**The interface visit**, timers around its parts (3600 ticks):

| part | base, µs per visit | 20 000, µs per visit |
|---|---|---|
| head (config, network, inventory) | 8.8 | 5.8 |
| the rows (kept items, `N.extract_to`) | 16.8 | 17.2 |
| the walk over the slots | 31.2 | 30.0 |
| the sides | 7.4 | 8.1 |

The walk runs in 77 % of the visits at 20 000 (something no row keeps lies in the interface). It reads every slot: 18 slots,
of which 12 % hold a stack. Its time is the stacks it imports (`N.insert_stack`, 21.7 µs each at 20 000, 30 µs at base) and the empty slots
(about 1 µs each: `inv[i]` and `valid_for_read`), 0.19 ms per tick at 20 000.

* **The walk stops when it has seen every stack** (`count_empty_stacks` once per walk: the rest counts as free without
  reading each slot). The operations limit is checked first at every slot, as before, so `rec.slot` and the free slots
  are the same.
* Reading a stack's quality only for names a row keeps saved nothing measurable: not built.

**Full storage buses in the insert**: at 20 000 an insert called `put` 10.6 times for storage buses partitioned for the key;
10.5 of them were marked full for it (lever 1 of #59). The test is made in the loop now, without the call (only storage buses
are ever marked full, and `put` refused them at once): about 1.3 % at 20 000 on its own.

**The allocation meter.** The benchmark's `lua alloc KB per tick` was the growth of the mod's heap over 300 ticks with the
collector stopped. A probe mod shows that Factorio collects between ticks even then (`collectgarbage("isrunning")` false, the
count falling every 10 ticks), so at a small heap the number was meaningless (−2.9 to 3.7 KB at base, and `bench --check`
failed on it). The mod has a meter now (`Sched.metered`, remote `alloc_meter` of the I/O module, off in a game: one field read per
handler): each of its tick handlers adds what its call allocated, the collector stopped inside the call. Two runs each: base
3.416 / 3.416 KB per tick, 20 000 67.510 / 67.510. A version without the meter reports `heap_kb_per_tick`, which `bench --check`
does not compare (against such a reference the metric is left out).

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput per kind of endpoint and the scheduler's counters identical at every size.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1330 / 0.348 | 0.1314 / 0.345 |
| base: gc avg (ms) | 0.0212 | 0.0196 |
| 5000: script avg / p99 (ms) | 0.924 / 2.66 | 0.910 / 2.67 |
| 20 000: script avg / p99 (ms) | 2.161 / 4.32 | **2.048 / 4.28** |

−1.2 % at base, −1.6 % at 5000, −5.2 % at 20 000. A series of the same code before the meter: base 0.1352 → 0.1305 (−3.5 %), 5000
−3.2 %, 20 000 −6.0 %; the gain at base is within what two series differ by. The allocation metric is not compared here (the
reference has no meter); with the meter: base 3.4 KB per tick, 20 000 67.5.
### Part 3: `reopen` after an extraction

With the exclusive profile of the insert and extract path at 20 000, `reopen` cost 7 µs per call at 15 calls per tick (0.11 ms,
about 5 % of the script time). An extraction that frees bytes of a cell walked every key the cell holds (up to 63) and moved
back the three holder cursors of each that stood behind the cell (#46).

* **The walk only when the cell had no free bytes before** (and no Equal Distribution Card): a cell with a free byte can take
  more of every key it holds (a held key's room is at least a byte's items), so by the cursors' rule (the entries before a cursor
  cannot take its key) no cursor of those keys stands behind it. The new-key position of its group (`first`) is set as before.
  The runtime tests `ME holder lists test` (every kept list and cursor checked against a brute-force rebuild every 10 ticks, 5610
  lists) and `ME holder cursor test` cover it. `reopen` at 20 000: 0.106 → 0.018 ms per tick.

The circuit interface update (0.86 ms per update at 20 000) has no cheap exact lever: the list is built once per network and
shared, the unfiltered section once per list; the cost is the engine's `section.filters` write (about 0.7 µs per signal), and
writing single slots costs more (issue #5).

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput, the scheduler's counters and the allocation (now measured by the meter on both sides) identical.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1312 / 0.344 | 0.1307 / 0.358 |
| 5000: script avg / p99 (ms) | 0.916 / 2.65 | **0.875 / 2.63** |
| 20 000: script avg / p99 (ms) | 2.048 / 4.27 | **1.948 / 4.10** |

−0.4 % at base (cells there rarely run full), −4.5 % at 5000, −4.9 % at 20 000.

### Part 4: the network of a visit by its unit

A fresh exclusive profile after parts 1 to 3 has no single big item left at 20 000: many of 1 to 4 % each (the network look-up of
every visit, the scheduler's internals, the cells' bookkeeping), the job step and the circuit update. `N.network_of(entity)` was
called 43 times per tick at 20 000; each reads the entity's `valid` and `unit_number` from the engine, though the visit knows the
unit and has checked the entity.

* **`N.network_of_unit` / `N.active_of_unit`**: the visits of interfaces and buses (`interface_step`, `bus_step` get the unit
  from the queue) and of the storage buses' item and fluid side look the network up by the unit. Other callers keep the
  entity form.

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput, the scheduler's counters and the allocation identical.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1300 / 0.348 | **0.1268 / 0.332** |
| 5000: script avg / p99 (ms) | 0.874 / 2.60 | 0.863 / 2.61 |
| 20 000: script avg / p99 (ms) | 1.957 / 4.20 | 1.920 / 4.15 |

−2.5 % at base, −1.2 % at 5000, −1.9 % at 20 000.

### Part 5: bound engine methods

A probe mod: every read of an engine object's method (`inv.get_item_count`, `fb.get_fluid_segment_id`, `entity.get_recipe`)
makes a new bound method object, 88 bytes of garbage, and is most of a cheap call's time:

| | µs | bytes |
|---|---|---|
| `inv.get_item_count()` | 0.28 | 88 |
| the same method object kept, called | 0.04 | 0 |
| kept in a table per object, looked up and called | 0.07 | 0 |
| `entity.get_inventory(i)` | 0.68 | 144 |

* **`N.bound(obj)`**: the methods of an engine object the caller keeps (a record's entity or target, `T.inventory`, `T.fluidbox`),
  made once per object and load (weak keys, an ephemeron; methods only, a property read through it would be kept as it was).
  Used in the hot paths: the storage bus read and its handlers (with one reused item spec), the interface's rows, walk and sides,
  the buses' imports, exports, fluids and probes, the fluid storage bus's segment reads, `N.extract_to` into an inventory, and the job
  steps (`get_recipe` of a lease's machine and of the targets, the machine's item counts and contents).
* **A machine's input and output inventory once per load** in the job steps (the same rule as `T.inventory`).

**Numbers** (`bench --check origin/main --sizes base,5000,20000`, three rounds in turns, game closed, 20 000 with 10 800 ticks):
green, regressions 0; throughput, provider crafts and the scheduler's counters identical.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1277 / 0.333 | **0.1251 / 0.327** |
| base: lua alloc per tick (KB) / gc avg (ms) | 3.416 / 0.0199 | **2.094** / 0.0191 |
| 5000: script avg (ms) / lua alloc per tick (KB) | 0.863 / 38.5 | 0.860 / 33.7 |
| 20 000: script avg / p99 (ms) | 1.939 / 4.11 | **1.903 / 4.00** |
| 20 000: ticks over 5 ms | 45 | 38 |
| 20 000: lua alloc per tick (KB) | 70.1 | 55.8 |
| mod heap alive: base / 5000 / 20 000 (MB) | 16.4 / 69.3 / 262.8 | 16.7 / 72.9 / 277.0 |

−2.0 % at base (39 % less garbage), −0.4 % at 5000, −1.9 % at 20 000 (20 % less garbage). The price is memory: the tables of
bound methods keep 0.2 MB alive at base, 3.5 MB at 5000 and 14 MB at 20 000 (reported by the check, not a failure); the collector's
time did not rise.

### Summary of round six

| pull request | what | script avg base | script avg 20 000 |
|---|---|---|---|
| #117 | scheduler lists emptied in place, prototype reads once per name | −2.9 % | −3.9 % |
| #118 | the interface walk stops after the last stack, full storage buses skipped inline, the allocation meter | −1.2 % | −5.2 % |
| #119 | `reopen` walks a cell's keys only when it was full | −0.4 % | −4.9 % |
| #120 | the network of a visit by its unit | −2.5 % | −1.9 % |
| #121 | bound engine methods | −2.0 % (39 % less garbage) | −1.9 % (20 % less garbage) |

Each row is its own `bench --check` series against the main of its day. From the first series to the last: base about 0.1375 →
0.125 ms, 20 000 about 2.24 → 1.90 ms.

Measured and not built:
* Reading a stack's quality only for the names a row keeps (the interface walk): nothing measurable.
* The circuit interface update: the engine's write.
* Skipping a job's lease checks until the earliest finish: not exact; for the maintainer to decide.

Left for issue #122:
* job leases and circuit updates (both need a decision);
* the memory alive;
* the scheduler's internals;
* `insert_key` / `extract_key` own time;
* the remaining engine method calls;
* the fluid side;
* the big edits;
* an exclusive-time option for `bench --profile`.


## Round seven (issue #122): the two levers that change behaviour, the memory, the profiler

The maintainer allowed two levers that are not exact. Both were built and measured; neither is kept.

### Job leases looked at from their earliest finish: no gain

A step looks at each lease's machine (its recipe, progress and input, about 5 µs). The experiment gave a lease the earliest tick
its machine could be done (runs × the recipe's time ÷ the machine's crafting speed now, nine tenths of it). The step left the
lease alone before that tick.

`bench --check origin/main --sizes base,5000,20000`: green, but no gain:

| | origin/main | experiment |
|---|---|---|
| base: script avg (ms) | 0.1269 | 0.1275 |
| 5000: script avg (ms) | 0.858 | 0.848 |
| 20 000: script avg (ms) | 1.908 | 1.927 |

The provider crafts were identical. A job is stepped about every 100 ticks in the 20 000 scene (200 jobs, two steps per tick),
and by then its machines are mostly done: the look is needed when it happens.

The runtime test `ME crafter choice test` kept a case from the experiment (case 4): a player changes the recipe of a machine a
job crafts on, and the job fails with the reason "recipe changed". No test covered that path before.

### Circuit interface updates in sections of 100, a few per tick: slower

An update of an interface with 1000 signals is one write of `section.filters`, about 0.86 ms at 20 000. The experiment changed it:
- it wrote 100 signals per section, two sections per tick, the rest in the next ticks;
- it did not hand a section the engine already held to the engine again;
- the order of the writes depended on storage only, so a loaded game wrote at the same ticks.

`bench --check`, 3 rounds (game closed). Throughput was identical; 4 regressions:

| | origin/main | experiment |
|---|---|---|
| base: script avg (ms) | 0.1272 | 0.1257 |
| 5000: script avg (ms) | 0.868 | **1.174** |
| 20 000: script avg (ms) | 1.900 | **2.178** |
| 20 000: ticks over 5 ms | 36 | 39 |

The likely cause: each section's write makes the engine sum the interface's output again, all sections of it, so ten small writes
cost about ten whole ones. One write of the whole list stays the cheapest. Signals that change less often (an interval that grows
with the number of signals), or fewer signals per interface, would cost less, but the update would be staler: not tried.

### Memory alive at 20 000: measured, no lever

The mod's Lua heap after a full collection in the 20 000 scene: **216 MB** at the first tick after the load (the saved state,
the modules' tables, the entity references) and **277 MB** at the end of the window. The 61 MB in between are the per-load
caches and lookups that fill while the network runs; about 30 MB of them are the engine object caches of rounds five and six.

A walk over `storage` (an experiment, not kept) counted tables, array and hash slots, entity references and string bytes. The
estimate is about 130 MB of raw slots, more with Lua's power-of-two table sizes:

| part of storage | estimate (MB) | what |
|---|---|---|
| `fork_me_net.nodes` | 73 | 80 000 ME nodes (cables mostly), 4 tables each: the node, its neighbours, its tile box, its position |
| `fork_me_io.recs` | 32 | 20 000 interface and bus records |
| `fork_me_net.nets` | 10 | the networks |
| `fork_ae2` | 7 | providers, CPU blocks, maintainers, jobs |
| strings | 9 | |

At the maintainer's size the heap is 16.7 MB (3 MB of storage).

The collector costs 0.06 ms per tick at 20 000 (3 %). Folding a node's box and position into its own fields would save perhaps
20 to 30 MB (a migration of every saved node). The collector's time would fall by a few µs. Not built.

## Round eight (issue #126): measured, nothing built

The small items left after round seven were looked at with the exclusive profile (`bench --profile --exclusive`, #125) of the
state after round seven (8a5acfc). Own time per call and per tick:

| | base | 20 000 |
|---|---|---|
| script time per tick | 0.125 ms | 1.9 ms |
| `interface_step` | 15 µs, 0.0095 ms | 16 µs × 13 = 0.207 ms |
| `job_step` | – | 86 µs × 2 = 0.172 ms |
| `insert_key` | 7.9 µs, 0.0059 ms | 6.9 µs × 22 = 0.153 ms |
| circuit interface update | – | 830 µs × 0.17 = 0.138 ms |
| `extract_key` | 5.1 µs, 0.0048 ms | 7.8 µs × 16 = 0.122 ms |
| `io.visit` | 4.2 µs, 0.0054 ms | 4.3 µs × 24 = 0.104 ms |
| scheduler (`arrive`, `drain`, `slot`, `at`, `run`) | 0.039 ms | 0.33 ms |
| storage bus visit | 10 µs, 0.0112 ms | 8 µs × 8 = 0.066 ms |

The profile is flat: no function above about a tenth of the script time, and the scheduler's own work, the biggest group, is
spread over five functions of about 1 to 9 µs per call. (Each wrapped call adds about 0.5 µs of the wrapper's own cost, so the
small functions read high: the numbers rank, they do not add up to the script time.)

One entry that looked like a lever was not: `config_of` showed 5 µs and 0.43 KB per call in a 600-tick allocation profile at
20 000. A counter showed that its slow path (reading the interface's filters, 18 engine calls) runs once per interface, 2000
times in all, in the first window; the profile's window starts at tick 600 and holds the blocks' first visits. After that
`config_of` returns `rec.config` (52 528 calls in the third window, none of them slow). A short allocation window therefore
also measures the start: `--alloc --ticks 600` is good for the shape of the garbage, not for its rate (the allocation meter
of #118 measures that, 300 ticks after the window).

### Tried, not kept

Three exact changes of the profile's hot spots were built and checked in turns (`bench --check origin/main
--sizes base,5000,20000`, three rounds, game closed; green, throughput identical):
* the storage bus's `plain()` memo keyed by quality then name (no string built per item per visit, 1 µs each), its `item_of(key)`
  result memoised per key (it ran `parse_key`'s pattern matches at every handler call), and the key of a normal quality item
  without a call;
* `list_of` inlined in the scheduler's `arrive` and `drain` (134 calls per tick at 20 000).

| | origin/main | experiment |
|---|---|---|
| base: script avg (ms) | 0.1257 ±0.0006 | 0.1231 ±0.0017 |
| 5000: script avg (ms) | 0.8594 ±0.0015 | 0.8603 ±0.0048 |
| 20 000: script avg (ms) | 1.915 ±0.007 | 1.902 ±0.015 |

The differences are −2.1 %, +0.1 % and −0.7 %, inside the noise at 5000 and 20 000 and at its edge at base. A gain the
measurement cannot tell from the noise is no reason for a cache that has to be kept right: not built.

### Not built, and why

* **ME nodes folded** (box and position into the node's fields): 20 to 30 MB at 20 000, a few µs of collector time, a migration
  of every saved node.
* **The fluid side** (`fluidbox[i]`, 312 bytes per read; a fluid bus step 5 µs, a fluid storage bus visit 7 µs): the fluid
  work of both scenes is small (8 and 5 visits per tick at 20 000, 0.5 at base).
* **The remaining engine method calls** (`start_lease` inserts, `probe_work`, `switch_recipe`, an export bus into a lab):
  each under 1 µs per tick at 20 000.
* **The big edits** (graph rebuild 3.1 s, burst remove of 1000 blocks 174 ms at 20 000): single events, not a cost per tick.

(The folded nodes and the big edits were built in issue #420: "The performance levers of issue #420" below.)


## The pane's slot signature (issue #75)

(Gone since issue #542: the pane is the game's `inventory` element, which costs no Lua work per slot or per inventory change.
The numbers are the record of the mod's pane.)

The inventory pane compares a signature per slot at every refresh (on each inventory change, and once a second with the
quality), and since issue #75 a cell or an encoded pattern adds its `item_number` to it, so a slot that shows a stack's
description notices when the stack was written anew. Measured as the signature work alone, headless (the loop of
`G.update_pane` over the 80 stacks of an inventory: 60 stacks of iron plates, 10 cells and 10 encoded patterns, 2000 runs =
160 000 slot visits, two runs each, `LuaProfiler`; the code is the same expression as the pane's, in a throwaway test):

| | before | after |
|---|---|---|
| 160 000 slot visits (ms) | 317 / 326 | 384 / 394 |
| per slot (µs) | 2.0 | 2.4 |
| per refresh of 80 slots (ms) | 0.16 | 0.19 |

An inventory without items with tags pays one table lookup per slot (`tagged_names`). The description of a stack
(`custom_description`) is read only when a slot is written (a changed signature), about 1 µs a read. The GUI itself needs
a player and is not measured headless.

## The description of a stored item with tags (issue #79)

The terminal's grid shows a stored cell's or pattern's description, read from the json in its key once per key and load
(`G.key_description`, cached). The refresh of unchanged entries (issue #50, lever 8) is untouched and calls nothing new.
Measured headless (`LuaProfiler`, a throwaway test): a plain key costs one `find` for `#` when its button is made, 0.40 µs
(100 000 calls: 40 ms); a key with tags one `helpers.json_to_table` of the json, 26 µs for a cell's 283 characters (10 000
calls: 260 ms), once per key; 200 distinct stored cells and patterns on a full rebuild of the grid cost 5 ms once, building
the 200 buttons costs far more. The GUI itself is not measured headless.


## The storage bus looks again when the network emptied a key (issue #67)

An extraction that takes the last of a key out of a chest behind a storage bus schedules a read of that chest 5 ticks later
(`M.reread`), bounded by `rec.rr` (a re-read that found nothing sets it; no further re-read until a regular read finds
something new). A first version without the bound failed `bench --check origin/main --sizes base,5000` on the storage bus
latency (1.27 to 1.70 s at the maintainer's size, 1.72 to 1.95 s at 5000: the benchmark's chests are drained and never
refilled, so every item type that ran out cost a read the other buses' probes waited for). With the bound:

`bench --check origin/main --sizes base,5000`, three rounds in turns (origin/main at 8534138; the game client, Chrome and
Spotify running, as in the method above), **green, regressions 0**; throughput per kind of endpoint identical:

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.2003 / 0.664 | 0.2004 / 0.675 |
| base: storage bus latency max (s) | 1.267 | 1.267 |
| 5000: script avg / p99 (ms) | 1.224 / 3.70 | 1.209 / 3.35 |
| 5000: ticks over 5 ms | 12 | 8 |
| 5000: storage bus latency max (s) | 1.717 | 1.733 |
| 5000: burst build / remove (ms) | 83.1 / 102.3 | 83.1 / 101.1 |

(One round of each side had a worst tick or p99 far off the others, 91.7 ms for origin/main at base round 3 and 185.7 ms
for the working copy at 5000 round 3: the machine, not the code; the medians and the noise bands ignore them.) The scene's
chests are never refilled, so the bound lets every bus re-read at most once there; the benefit (the next stack after 10
instead of 30 to 120 ticks) is in the runtime test `ME storage bus refill test`, not in the benchmark.

The terminal's follow-up refresh costs one `next()` per tick while no player has taken anything.


## Damaged items on the by-count paths (issue #84)

A stack walk per storage bus visit would read every slot of every chest that holds a belt or a wall, so the walk is paid by the
rare operations: a take of an item that can be damaged (`N.remove_whole`: the walk stops when the count is served), a bus that
found a damaged stack (`rec.dmg`: its visits read the whole counts), an interface row's surplus of such an item. A visit of a
bus without a flagged key adds one field read per item type. `bench --check origin/main --sizes base,5000`, three rounds in
turns: **green, regressions 0**, throughput identical.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1684 / 0.495 | 0.1687 / 0.485 |
| 5000: script avg / p99 (ms) | 1.134 / 3.17 | 1.133 / 3.09 |
| 5000: ticks over 5 ms | 7 | 7 |
| 5000: storage bus latency max (s) | 1.733 | 1.733 |
| 5000: burst build / remove (ms) | 75.6 / 96.0 | 74.1 / 96.4 |

## An import bus with only refused stacks (issue #85)

`import_items` leaves a stack the network refuses itself (`N.refuses_stack`) out of `netfull` and of `held`: one more
call and a subtraction for a refused stack, nothing for any other. `bench --check origin/main --sizes base,5000`, three rounds
in turns (the scenes' sources hold plain items, so the path is not taken there): **green, regressions 0**, throughput
identical.

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1681 / 0.510 | 0.1676 / 0.512 |
| 5000: script avg / p99 (ms) | 1.139 / 3.21 | 1.111 / 3.04 |
| 5000: ticks over 5 ms | 8 | 8 |
| 5000: storage bus latency max (s) | 1.733 | 1.733 |
| 5000: burst build / remove (ms) | 75.5 / 98.8 | 72.2 / 95.8 |


## The Acceleration Card in the buses (issue #110, part 2)

`bus_step` multiplies the items of a visit by `rec.accel` (nil without cards: one `or`) and fills the cards a record wants (one
field read); the storage bus's card code moved into `scripts/fork-me-cardslots.lua` without a change of its hot paths.
`bench --check origin/claude/acceleration-card --sizes base,5000` (part 1 as the reference: the change of this part alone), three
rounds in turns, game client and browser running (a noisy run: the 5000 scene's script average varied from 1.05 to 1.39 ms in both
versions between rounds): **green, regressions 0**; throughput identical.

| | part 1 | part 2 |
|---|---|---|
| base: script avg / p99 (ms) | 0.1567 / 0.427 | 0.1529 / 0.423 |
| 5000: script avg / p99 (ms) | 1.320 / 4.54 | 1.385 / 4.88 |
| 5000: ticks over 5 ms | 24 | 34 |
| 5000: storage bus latency max (s) | 1.733 | 1.733 |


## The terminal and the level maintainer take their power from the network (issue #128)

The visit of a level maintainer reads the network (`N.network_of` and `N.usable`, as `active_of` did) and no longer its own entity's
`status`; a maintainer whose network does not work is parked with `N.wait_usable`; `N.usable` brings the controller's power
draw up to date before its per-tick cache (one field read); the slow step sets the screen of every terminal (one comparison each
once a second, `screens` in `scripts/fork-me-network.lua`; the scene has 7 terminals). `bench --check 34254b2 --sizes base`, three
rounds in turns (the maintainer's size; game client running): **green, regressions 0**, throughput identical. The same check on
the four pull requests together (`claude/me-tasks-all`) is green as well (script average 0.1565 / 0.1599 ms, inside the noise).

| | origin/main | this pull request |
|---|---|---|
| base: script avg / p99 (ms) | 0.1558 / 0.465 | 0.1520 / 0.434 |
| base: ticks over 5 ms | 0 | 0 |
| base: storage bus latency max (s) | 1.267 | 1.267 |
| base: Lua allocation (KB per tick) | 2.094 | 2.131 |
| base: first tick after the load (ms) | 1.02 | 1.77 |

The 0.04 KB per tick more are the screens' sorted list once a second. The first tick after a load was 1.02 and 1.77 ms: the check
calls both inside the noise of that column (the runs' spread was 0.5 ms); the screens are not made in the load but at the first slow
step.

## Fluids keep their temperature (issue #159)

What costs more: one table lookup per insert and per partition check of every key (`alt_key`, the other filter key of
a storage key); a fluid export reads the keys of its fluid (`N.fluid_keys`, kept per network and load) and, at an export
bus, what the target's boxes hold (one `fluidbox[i]` read per box and visit, so nothing is mixed into a box of another
temperature) and, at a crafting machine only, the boxes' recipe filters (`get_filter`, `get_prototype`); a storage bus
on a tank keys its segment by the temperature. Nothing changes for item keys. The bench scenes hold every fluid at its
default temperature, so this measures what the change costs a base without hot fluids; a base with hot steam pays a
type per temperature, like another fluid.

`bench --check origin/main --sizes base,1000,5000`, three rounds in turns each, the maintainer's game client running
(its noise: the reference's own rounds at base spread from 0.165 to 0.401 ms in the third check). Both checks: **green,
regressions 0**; throughput (items and fluid per second), the storage bus and maintainer latencies and the busy interval
identical. The first check measured the code before two small changes (an export bus reads the box filters only at a
crafting machine; a storage bus extraction no longer reads its segment a second time, `count` did it; the filter keys are
cached); the third check is the code of this pull request. A second check in between (same code as the third but
without the filter key cache) flagged "ticks over 5 ms" at 1000 (15 -> 24, noise 8) in a run where every number of both
versions was up to twice its usual size; the third check does not flag it (1 -> 5, noise 7.5).

| | origin/main (1st) | issue #159 (1st) | origin/main (3rd) | issue #159 (3rd) |
|---|---|---|---|---|
| base: script avg / p99 (ms) | 0.1547 / 0.453 | 0.1625 / 0.457 | 0.2224 / 2.357 | 0.2248 / 2.433 |
| base: ticks over 5 ms | 0 | 0 | 0 | 1 |
| base: Lua allocation (KB per tick) | 2.131 | 2.221 | 2.131 | 2.214 |
| 1000: script avg / p99 (ms) | 0.4002 / 2.331 | 0.4185 / 2.327 | 0.3846 / 2.194 | 0.3846 / 2.211 |
| 1000: ticks over 5 ms | 2 | 3 | 1 | 5 |
| 1000: Lua allocation (KB per tick) | 24.51 | 24.69 | 24.50 | 24.68 |
| 5000: script avg / p99 (ms) | 0.9869 / 2.951 | 1.019 / 3.044 | 1.037 / 3.120 | 1.052 / 3.143 |
| 5000: ticks over 5 ms | 6 | 6 | 5 | 6 |
| 5000: Lua allocation (KB per tick) | 33.70 | 33.94 | 33.70 | 33.93 |
| first tick after the load, 5000 (ms) | 9.05 | 8.74 | 9.46 | 9.20 |

The medians of the working copy were 3 to 5 % above main in the first check and 0 to 1.5 % in the third, inside the
noise of both. The 0.08 KB per tick more at base (0.2 KB at 1000 and 5000) are the box reads of the export buses (a
`fluidbox[i]` read makes a table).

## The hint of many fluid temperatures (issue #161)

An import bus or interface side that stored a fluid walks that fluid's keys once (`mix_check`); nothing else of issue
#161 runs per tick. `bench --check origin/main` (origin/main = issue #159 merged), three rounds in turns, the
maintainer's game client running: **green, regressions 0**; throughput, latencies and the allocation identical.

| | origin/main | issue #161 |
|---|---|---|
| base: script avg / p99 (ms) | 0.1453 / 0.378 | 0.1436 / 0.389 |
| 1000: script avg / p99 (ms) | 0.3733 / 2.100 | 0.3710 / 2.096 |
| 5000 (second check): script avg / p99 (ms) | 1.354 / 5.63 | 0.991 / 2.99 |
| Lua allocation base / 1000 / 5000 (KB per tick) | 2.214 / 24.68 / 33.93 | 2.214 / 24.68 / 33.93 |

At 5000 both checks were disturbed by the machine (the reference's rounds 1.02 to 1.81 ms, a worst tick of 223 ms in one
of them; the first check had the same on the working copy's side); the working copy's quiet rounds (0.99 ms) are those of
issue #159's measurement.

## The Pattern Capacity Card (issue #156)

A pattern provider has 9 pattern slots and up to 36 with three Pattern Capacity Cards. What changes at runtime: `scan_provider`
and `rebuild_patterns` loop over the provider's own number of slots (`slots_of(p)`: `p.nslots`, nil for 9) instead of the
constant 9, and the round robin step (`maintenance`) fills a wanted card before it scans. A provider without cards does exactly
what it did. A provider with 36 patterns costs up to four times the work of one with 9 per scan (one `normalized` lookup per
slot, one `target_for` per slot and machine around it: at most 144 checks); the scan visits one provider per 2 ticks round
robin (`PROVIDER_SCAN_TICKS`) and does nothing more when nothing changed, so it is the same bounded work per tick, only a
longer lap. The planner reads the same lists.

Measured with the planner scene (`bench --planner-only --sizes 100 --runs 3 --check origin/main`, three rounds in turns, one
pattern per provider, so it shows that a provider without cards costs the same; it does not fill providers to 36 patterns):

| | origin/main | with the card |
|---|---|---|
| script average ms/tick | 0.2475 ±0.187 | 0.2343 ±0.00645 |
| script 99th percentile ms | 2.255 ±1.9 | 2.158 ±0.0978 |
| ticks over 5 ms | 3 ±38.5 | 1 ±0 |
| Lua alloc KB per tick | 26.79 | 26.79 |
| mod heap kB | 13 640 | 13 650 |
| burst build / remove ms | 171.8 / 76.2 | 166 / 80.8 |

`regressions beyond the noise: 0`. The cost of full 36-pattern providers is reasoned, not measured: the bench scene has no
provider with more than a few patterns.

## The Sticky Card (issue #193)

The insert of a key (`insert_key`) gets a pass before the priority groups when the network has a storage with a Sticky Card
(`c.sticky`, made with the lookups, so nothing is walked when there is none): for each sticky storage one look at the key's
index or its partition. A network without a Sticky Card pays one table test per insert.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have no Sticky Card):

| | origin/main | with the card |
|---|---|---|
| 100: script average / p99 ms | 0.191 / 1.785 | 0.1953 / 1.817 |
| 1000: script average / p99 ms | 0.3492 / 1.975 | 0.3414 / 1.938 |
| Lua alloc KB per tick (100 / 1000) | 26.79 / 24.68 | 26.79 / 24.68 |

`regressions beyond the noise: 0`. The cost with sticky storage is that pass, bounded by the number of sticky storages.

## The level maintainer's screen (issue #254)

The level maintainer was drawn lit all the time (a lamp with a void energy source); like the terminal's (#128), its picture is
now a screen render object that the script sets lit or dark. The bench scenes have a level maintainer per ten buses (500 at
5000, 2000 at 20 000), so the terminal's way of setting the screens (every screen every second, a new sorted list of them each
time, both render objects fetched) did not scale. Three rounds of `bench --check origin/main --sizes 5000,20000` (three rounds
in turns each):

1. Every screen every second (the terminal's way, plus the condition read): at 20 000 the 99th percentile 4.33 -> **7.45 ms** and
   193 ticks over 5 ms (every slow step), the first tick after a load 22.8 -> **42.3 ms**.
2. Only when something changed: all screens are set only when the graph changed (`s.version`, kept as `s.screen_version`) or a
   network's state did (`net.screen_on`); otherwise only the maintainers with a circuit condition switched on are read
   (`s.screen_cond`, none in the scenes); a screen that is right costs one comparison. Steady state at the reference's, but the
   first tick after a load still 23.4 -> **44.0 ms**: the per-load sorted list of the screens (about 7 µs an element, as #43
   found for the sweep) and a scene built before its first slow step got all its screens then.
3. `s.screen_list` in `storage`, kept like `s.nlist` (in the order they came, a screen that goes replaced by the last), and a new
   map has its screens table from the start, so screens are made when their blocks join:

| | origin/main | this pull request |
|---|---|---|
| 5000: script average / p99 ms | 0.9964 / 2.975 | 0.9929 / 2.926 |
| 5000: ticks over 5 ms | 6 | 4 |
| 5000: first tick after the load ms | 8.409 | **4.198** |
| 20 000: script average / p99 ms | 2.09 / 4.349 | 2.12 / 4.345 |
| 20 000: ticks over 5 ms | 49 | 47 |
| 20 000: first tick after the load ms | 23.04 | **7.144** |
| Lua alloc KB per tick (5000 / 20 000) | 33.94 / 55.3 | 33.94 / 55.3 |
| mod heap kB (5000 / 20 000) | 73 220 / 277 600 | 73 420 / 278 400 |

`regressions beyond the noise: 0`. The first tick after a load is faster than before: the terminals' screens are no longer
sorted then either. The heap grows by the maintainers' render objects' records (about 0.4 KB each). A maintainer with a
circuit condition costs one property read a second.

## The ME Interface looks at its idle sides again (issue #313)

An interface with nothing connected to its sides stopped looking at them (`rec.sidle`), and its probe left the tanks out, so
fluid that came without a build event, or room that came without a wake, was never imported. Now an interface that does not
look at its sides looks at its four tanks again: a probed (idle) one at the idle limit, a visited (busy) one every four idle
limits; and an interface whose import side holds fluid that waits for room is visited at least at the idle limit. Measured
with `bench --check origin/main --sizes 5000` (three rounds in turns each) and `--profile 5000 --exclusive`:

1. The tanks in every probe, an idle side pass at the idle limit (with the connections read again): script average
   0.9677 -> 1.005 ms, Lua allocation 33.04 -> **34.65 KB** per tick (the connection lists).
2. Without reading the connections: allocation back to 33.04 KB, but the average still +0.02 .. 0.03 ms over the noise
   (an A/A run of origin/main against itself: 0.9704 / 0.9679, so the difference was real).
3. The profile: `io.interface_sides` 3.97 -> 6.81 us per call (0.0192 -> 0.0330 ms per tick). The bench's interfaces are
   visited less often than the idle limit, so every visit of one that does not look at its sides read its four tanks.
   A busy interface now looks every four idle limits, a probed one at the idle limit (in the probe, not in every probe):

| 5000 | origin/main | this pull request |
|---|---|---|
| script average / p99 ms | 0.9603 / 2.857 | 0.9651 / 2.858 |
| ticks over 5 ms | 4 | 4 |
| gc average ms | 0.0529 | 0.0535 |
| Lua alloc KB per tick | 33.04 | 33.04 |
| throughput (items/s, fluid/s), latencies, io counters | | identical |

`regressions beyond the noise: 0`.

## The ME Interface Terminal (issue #336)

The terminal adds no tick work: its window is refreshed by the refresh of open ME windows (once a second, only while one is
open) and builds the buttons of its visible page only when the page's signature changed. What runs without a window is one
change in the provider rescan (`scan_provider`, one provider every 2 ticks round robin): the entity names of the machines and
chests next to the provider are compared with the ones kept in its record (`p.near`, one `name` read per neighbour, at most
four) and written as a new list only when they changed. The windows' list reads those records and the network's interface
nodes (table reads, no engine call but `valid`).

Measured in turns against origin/main (three rounds each; `bench --planner-only --sizes 100 --runs 3 --check origin/main`, the
planner scene with a provider and a chest per pattern, and `bench --sizes 1000 --runs 3 --check origin/main`):

| | planner scene, origin/main | with the terminal | size 1000, origin/main | with the terminal |
|---|---|---|---|---|
| script average ms/tick | 0.2032 ±0.0032 | 0.2030 ±0.0031 | 0.3779 ±0.0092 | 0.3670 ±0.0131 |
| script 99th percentile ms | 1.850 ±0.034 | 1.828 ±0.010 | 2.069 ±0.047 | 2.059 ±0.047 |
| ticks over 5 ms | 2 ±0.5 | 1 ±1 | 3 ±1 | 3 ±1 |
| Lua alloc KB per tick | 26.67 | 26.67 | 24.32 | 24.32 |
| mod heap kB | 13 890 | 13 960 | 28 420 | 28 490 |
| burst build / remove ms | 141.8 / 77.7 | 143.7 / 74.9 | 408.5 / 87.7 | 378.2 / 84.6 |
| load first tick ms | 1.63 | 1.69 | 3.02 | 3.10 |

`regressions beyond the noise: 0` in both; throughput, crafts and latencies identical. The heap grows by about 70 kB: the
neighbour lists of the providers (written once, then only compared). The allocation per tick is the same, so a rescan that
finds the same neighbours makes no table. The window's own cost is not measured (it needs a player); it is bounded by the
network's providers and interfaces per refresh and six blocks of buttons per page.

## The pattern provider's blocking mode (issue #335)

The mode is checked where a job hands a processing pattern's inputs to a chest anyway (`find_pusher`, the job step): for a
chest target one table lookup of its provider's mode, and with a mode set one `is_empty()` of the chest's inventory per
hand-over attempt. A closed chest is passed by; nothing is queued or polled, the job tries again at its next step (at most
every 20 ticks), as it does for a busy machine. A provider without a mode does what it did.

Measured in turns against the branch it is built on (`origin/docs-drift-340`: main with the ME Interface Terminal, whose
own numbers are above), three rounds each; the planner scene has a provider and a chest per pattern, none with a mode:

| | planner scene, before | with the mode | size 1000, before | with the mode |
|---|---|---|---|---|
| script average ms/tick | 0.2070 ±0.0038 | 0.2047 ±0.0016 | 0.3677 ±0.0024 | 0.3629 ±0.0013 |
| script 99th percentile ms | 1.868 ±0.020 | 1.869 ±0.034 | 2.056 ±0.028 | 2.024 ±0.014 |
| ticks over 5 ms | 2 ±0.5 | 1 ±0 | 3 ±1 | 3 ±1.5 |
| Lua alloc KB per tick | 26.67 | 26.67 | 24.32 | 24.32 |
| mod heap kB | 13 950 | 13 960 | 28 490 | 28 500 |
| burst build / remove ms | 141.6 / 73.6 | 140.6 / 74.7 | 369.9 / 83.4 | 364.0 / 83.7 |
| load first tick ms | 1.63 | 1.66 | 2.95 | 2.90 |

`regressions beyond the noise: 0` in both; throughput and crafts identical. The cost of a chest that stays blocked is one
`is_empty()` per job step of the waiting job; the scenes have no provider in blocking mode, so this is reasoned, not
measured.

## The pattern provider's lock until the result is back (issue #346)

What runs: in `N.on_arrival` (every item or fluid the network's public insert functions take in, the hot path of the import
buses and interfaces) one read of `s.locked`, which is nil while no provider is locked; with locked providers a loop over
them (few: only providers with the lock and a result still to come). In the chest hand-over one more field read
(`p.locked`). No queue, no tick of its own.

Measured in turns against the branch it is built on (`origin/provider-blocking-335`), three rounds each, on an idle machine
(`bench --planner-only --sizes 100 --runs 3 --check origin/provider-blocking-335` and `bench --sizes 1000 --runs 3 --check
origin/provider-blocking-335`):

| | planner scene, before | with the lock | size 1000, before | with the lock |
|---|---|---|---|---|
| script average ms/tick | 0.2106 ±0.0033 | 0.2108 ±0.0022 | 0.3726 ±0.0049 | 0.3691 ±0.0022 |
| script 99th percentile ms | 1.872 ±0.045 | 1.892 ±0.017 | 2.079 ±0.067 | 2.044 ±0.012 |
| ticks over 5 ms | 1 ±0.5 | 2 ±1 | 3 ±0.5 | 3 ±0.5 |
| Lua alloc KB per tick | 26.67 | 26.67 | 24.32 | 24.32 |
| mod heap kB | 13 960 | 13 970 | 28 500 | 28 510 |
| burst build / remove ms | 147.8 / 74.7 | 146.6 / 74.7 | 378.5 / 84.5 | 389.7 / 83.5 |
| load first tick ms | 1.67 | 1.74 | 3.63 | 3.40 |

`regressions beyond the noise: 0` in both; throughput and crafts identical, the allocation per tick the same (the nil check
makes no garbage). A first measurement while the maintainer's game ran on the machine (both versions at about twice their
usual script time) had flagged "ticks over 5 ms: 48 -> 89" at size 1000; the runs above, without the game, show no
difference.

## The level maintainer's rows (issue #351)

What runs: a maintainer's check loops over its rows with a resource (at most 5; with "craft what the circuit asks" over the
signals on its wires, at most 20, read once per check) instead of one resource; each row is the old check (stock read, job
look-up, a start within the same budget of one start per tick). A stocked maintainer registers one wake per row and parks
as before; one with a circuit-bound row or "craft what the circuit asks" is probed every 5 s as a circuit-bound maintainer
was before. The bench scenes keep one row per maintainer, so this measures the cost of the loop and the row tables.

Measured in turns against `main` (`fded898`), three rounds each, on an idle machine (`bench --check fded898`, the default
sizes):

| | size 1000, main | with the rows | size 5000, main | with the rows |
|---|---|---|---|---|
| script average ms/tick | 0.3285 ±0.0051 | 0.3254 ±0.0012 | 0.8861 ±0.0063 | 0.8866 ±0.0147 |
| script 99th percentile ms | 1.891 ±0.032 | 1.869 ±0.006 | 2.639 ±0.023 | 2.645 ±0.079 |
| ticks over 5 ms | 2 ±1 | 2 ±0.5 | 5 ±1 | 3 ±0.5 |
| maintainer latency max s | 0.0833 | 0.0833 | 0.0833 | 0.0833 |
| Lua alloc KB per tick | 24.32 | 24.34 | 33.04 | 33.05 |
| mod heap kB | 28 510 | 28 640 | 73 660 | 74 180 |
| burst build / remove ms | 317.9 / 80.1 | 316.9 / 79.2 | 1508 / 96.0 | 1479 / 95.7 |

`regressions beyond the noise: 0`; throughput per kind of endpoint identical. The heap grows by the row table of each
maintainer (500 at size 5000: about 1 kB each).

## Void cells and the Group Filter Card (issue #354)

A void cell is a cell of no bytes whose spec says `void`: it takes the Overflow Destruction Card's path (`cell.void`,
`voids`), `open_cell` says yes at once and `cell_state` says "room". The Group Filter Card adds one field test to
`accepts` and `cell_room` (`cell.gf`), and to the storage bus's `allowed`. The match itself (scripts/fork-me-groupfilter.lua)
is a table lookup per text and key after its first time; the parsed terms and the results are kept per load, outside
storage, and dropped all at once past 64 texts (a text typed letter by letter).

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have neither):

| | origin/main | with the void cells and the card |
|---|---|---|
| 100: script average / p99 ms | 0.1858 / 1.742 | 0.1861 / 1.758 |
| 1000: script average / p99 ms | 0.3282 / 1.877 | 0.3302 / 1.877 |
| Lua alloc KB per tick (100 / 1000) | 26.67 / 24.32 | 26.67 / 24.32 |

`regressions beyond the noise: 0`.

The filter's cost per visit, measured once in the runtime test's world (a storage bus on a chest with 32 item types,
2000 visits through the remote interface, three rounds; not part of the committed test): about 44 µs a visit with the card
and an empty text (no filter), about 52 µs with the text `iron-*|*-plate&!copper-plate|raw-resource`, so about 0.25 µs per
item type and visit. A new text costs its parse and one match of name, subgroup and group per key the first time.

## Toggle buses and the level emitter (issue #355)

Both are checked by a step hook of the autocrafting step (issue #5's rule, no tick handler of their own), in the order of
their lists, each at most every 10 ticks and at most 8 of each per tick: a toggle bus check reads its lamp's control
behaviour (and its two wire connectors while the condition is switched on), a level emitter visit one count (or the
controllers' energy) and writes its section only when the output changed. A map without them pays two empty list tests per
tick. A toggle bus that switches is unregistered or registered like a removed or built cable (`remove_node_graph`,
`add_node`): its cost is that of a cable removal or placement, the split search of issue #38 (lever 5) included, which the
bench's burst build and burst remove measure.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have neither):

| | origin/main | with the toggle buses and the level emitter |
|---|---|---|
| 100: script average / p99 ms | 0.1895 / 1.733 | 0.1875 / 1.714 |
| 1000: script average / p99 ms | 0.3288 / 1.879 | 0.3286 / 1.907 |
| Lua alloc KB per tick (100 / 1000) | 26.67 / 24.32 | 26.67 / 24.32 |

`regressions beyond the noise: 0`.

## Super Speed and Superluminal Speed Cards (issue #356)

The cards change only the bus's factor, made when its cards change (`on_cards`); a visit computes its item cap as before,
now with a `math.min` against 2 147 483 647 (an engine count is 32 bit). What a visit moves is still bounded by its target and
the network: an export bus with four Superluminal Speed Cards fills a chest in one visit, as one with four Acceleration Cards
does once the chest is smaller than its cap. No new allocation per visit.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have no such cards), run twice:

| | origin/main | with the cards |
|---|---|---|
| 100: script average / p99 ms (second run) | 0.1844 / 1.741 | 0.1852 / 1.724 |
| 1000: script average / p99 ms (second run) | 0.3256 / 1.866 | 0.3256 / 1.888 |
| Lua alloc KB per tick (100 / 1000) | 26.67 / 24.32 | 26.67 / 24.32 |

The first run reported one metric beyond the noise, the gc time at 1000 (0.0308 against 0.0329 ms, with the same Lua
allocation per tick); the second run: `regressions beyond the noise: 0` (gc 0.0325 against 0.0334 ms).

## Autocrafting in every quality (issue #352)

The planner, the jobs and the hand-over read an item's quality from its key (`N.key_of` and `N.parse_key` of the storage
engine); a normal quality item keeps the plain name as its key, so `key_of` returns the name as before and makes no string for
it. A crafting pattern of another quality writes `quality` onto its recipe's item entries once per pattern definition (the
ingredient cache of #43). A machine's recipe test reads its recipe and quality in one call (`has_recipe`).

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes' patterns are normal quality):

| | origin/main | quality-aware autocrafting |
|---|---|---|
| 100: script average / p99 ms | 0.1850 / 1.738 | 0.1885 / 1.741 |
| 1000: script average / p99 ms | 0.3295 / 1.886 | 0.3268 / 1.877 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |
| provider crafts per second | identical | identical |

`regressions beyond the noise: 0`.

## The Group Filter Card on the import and export bus (issue #363)

An import bus with the card asks the group filter for each item of its source (a table lookup per text and key after the
first time, #354). An export bus with the card exports from a list of the network's matching item keys: made from
`net.items` once and kept on the bus, made again only when the network got a key it did not have (`net.kgen`, counted in
`idx_add` when a key's holder set is made: one addition on that path, nothing on the others). A visit tries at most as many
keys of the list as a filter list has (9), from where the last visit stopped, so its cost stays that of a full filter list;
it registers no wait per key: blocked, it is probed (a new key in the network, or the idle limit). Without the card nothing
changes.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have no such card):

| | origin/main | with the card on the buses |
|---|---|---|
| 100: script average / p99 ms | 0.1840 / 1.730 | 0.1836 / 1.728 |
| 1000: script average / p99 ms | 0.3283 / 1.870 | 0.3289 / 1.852 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |

`regressions beyond the noise: 0`.

## An export bus fills a machine to two crafts (issue #382)

An export bus still tops a machine's slot up to a stack of the item. Only when the machine holds a stack already does
the visit (and the probe of a blocked bus) read the machine's recipe (`get_recipe`, once a visit: an engine call that
makes two objects) and what one craft of it uses of the item (`need_of`, a table per recipe, cached per load); the
slot is then filled to two crafts when that is more than the stack. A machine whose slots stay below a stack, a chest
and a lab never make the call.

A first version asked for the recipe whenever the bus could move more than the slot's room to a stack (nearly every
visit of a busy bus): `bench --sizes 100,1000 --runs 3 --check origin/main` reported the gc time at 100 beyond the
noise (0.02741 against 0.03029 ms; Lua alloc 26.68 against 26.70 KB per tick). A second one asked only for items that
some recipe needs more than half a stack of, found once per item and load through `get_recipe_filtered` (a scan that a
game with many recipes pays in one tick); its runs were clean on the allocation but reported a tick over 5 ms more at
100 once. The version kept, three rounds in turns:

| | origin/main | two crafts |
|---|---|---|
| 100: script average / p99 ms | 0.2121 / 1.921 | 0.2216 / 1.986 |
| 1000: script average / p99 ms | 0.3837 / 2.121 | 0.3842 / 2.121 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0` (the 100 rounds of both versions varied by up to 0.012 ms; the scenes' recipes need
less than a stack, so their machines are never filled past one).

## The ME IO Port (issue #386)

A queue of its own (`io_port`) in the one `on_tick` handler, with a budget of its own (map settings, 2 / 8 visits per
tick). With no port on the map the handler reads one table and returns. A port with a cell to move is visited every 15
ticks while it moves all its speed allows (30 when it moves less); a visit reads the cell from its stack, moves at most 16
keys (the fill mode looks at most at 256 of the network's keys, from a sorted list made once per pass) and writes the cell
back. A port without work is parked: no cell, a full output slot, no power, or a network without room (woken by
`N.wait_room`); it costs nothing then but the scheduler's slow fallback visit.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the working copy has #382 to #387 as well;
the scenes have no port):

| | origin/main | with the port |
|---|---|---|
| 100: script average / p99 ms | 0.1922 / 1.779 | 0.1894 / 1.744 |
| 1000: script average / p99 ms | 0.3311 / 1.904 | 0.3309 / 1.863 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.32 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The ME Quantum Bridge (issue #385)

A link is one more graph edge: `add_node` looks up the member's link (`s.qlink`, nil for every member but a linked
bridge), `rebuild` adds the linked pairs after the underground cables, a removed member forgets its link. Joining and
opening register the bridge again (a merge, or a split search of the smaller part, as for a removed cable). The pairs are
checked once a second in the network's slow step: one energy read per bridge. Nothing per tick.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have no bridge, the build burst
registers and removes 1000 members through `add_node` and the removal):

| | origin/main | with the bridge |
|---|---|---|
| 100: script average / p99 ms | 0.2171 / 1.915 | 0.2152 / 1.932 |
| 1000: script average / p99 ms | 0.3884 / 2.155 | 0.3831 / 2.129 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |
| burst build / remove ms (1000) | 403.6 / 87.63 | 404.7 / 86.99 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The ME Wireless Link (issue #384)

The link uses the bridge's graph edge and its pairing in the network's slow step (one energy read per block, a distance
and, for a pair, the drain written once when it changes). Nothing per tick, nothing new in the graph code.

`bench --sizes 100,1000 --runs 3 --check origin/main` (three rounds in turns; the scenes have no link):

| | origin/main | with the link |
|---|---|---|
| 100: script average / p99 ms | 0.2196 / 1.965 | 0.2200 / 2.009 |
| 1000: script average / p99 ms | 0.3943 / 2.250 | 0.3996 / 2.293 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## ME Wireless Link groups (issue #559)

All links of a frequency on a surface are one group; its edges (`s.wlinks`, several per link) are a minimum spanning forest of
the links with power, by distance (Prim's, O(n^2) in the group's size, on the records' saved places: no API call in the
loops). `add_node` and the graph rebuild read one more table per member (nil for every member but a linked link). The slow
step (once a second) reads each link's power and compares the group with its last decision (a string of the units and their
power): nothing else runs while nothing changed. A link built without power (a fresh one) does not decide its group at once:
only its own drain is set (its nearest link in reach), the slow step decides; a burst of n built links costs n^2, not n^3.
A change (a link loses or gets power, changes its frequency, is removed) decides the group again and changes the graph edge by
edge (issue #573: `N.add_edge`, a merge when the two ends are in different networks; `N.remove_edge`, one split search between
its two ends, `split_parts`; the new edges first, so a removed edge mostly finds the other path at once). Before #573 every
link whose edges changed was registered again (the graph's remove and add, as a pair's link did).

**The group itself** (runtime test `wgroup.lua`, a probe logged as `DEVCHECK-RUNTIME-WGROUP-PERF`, `LuaProfiler`, one run; 200
links of one frequency in reach of each other, in a 15 x 14 grid, no other ME block):

| 200 links | time |
|---|---|
| build them (`raise_built`) | 12.4 ms |
| set their frequency, one after the other (no power yet) | 19.3 ms (the first version, deciding the group each time: 868 ms) |
| the slow step, nothing changed | 2.06 ms |
| the slow step after one link lost its power (the group decided again, edges changed) | 35.6 ms |
| one link to another frequency and back (two decisions each) | 77.3 ms |

The first versions read the links' positions through the API in Prim's inner loop: the decision after a power loss took 60.5
ms and the frequency change 135 ms. A group of 20 links decides in well under a millisecond; groups of hundreds of links are
not what the link is for.

**Edge by edge (issue #573).** The same probe, two runtime runs each in turns (origin/main ee45c27, then #573; Factorio 2.1.24):

| 200 links | origin/main | #573 |
|---|---|---|
| build them | 12.4 / 12.7 ms | 17.0 / 12.1 ms |
| set their frequency (no power yet) | 18.3 / 20.0 ms | 25.2 / 21.5 ms |
| the slow step, nothing changed | 2.15 / 2.20 ms | 1.51 / 2.51 ms |
| one link loses its power (decided again) | 65.4 / 66.7 ms | **20.2 / 14.2 ms** |
| one link to another frequency and back | 73.8 / 68.3 ms | **33.6 / 25.9 ms** |

(The first two rows touch no edge: their spread is the noise of one run. The 35.6 ms of the table above was measured on 2.1.23.)
The re-registration was most of the time: a link that lost its power had all its edges and those of the links around it removed
and added again, each a member's removal (a split search) and addition (a find_entities_filtered). Now the dropped link's edges go
after the new edges among the others are in, so the split search between their ends finds the link alone at once (it becomes a
network of its own) and the rest of the group stays one network without a search through it.

The scenes have no link; the member removal now hands its parts to the same `split_off` as the edge removal.
`bench --check origin/main --sizes 100,1000 --runs 3` (three rounds in turns, Factorio 2.1.24):

| | origin/main | #573 |
|---|---|---|
| 100: script average / p99 ms | 0.2853 / 2.659 | 0.2670 / 2.443 |
| 1000: script average / p99 ms | 0.4789 / 2.925 | 0.4516 / 2.683 |
| Lua alloc KB per tick (100 / 1000) | 28.83 / 41.61 | 28.83 / 41.61 |
| burst build / remove ms (1000) | 117.9 / 110.6 | 102.0 / 93.27 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

**The scenes** have no link; `bench --check origin/main --sizes 100,1000 --runs 3` (three rounds in turns):

| | origin/main | #559 |
|---|---|---|
| 100: script average / p99 ms | 0.2406 / 2.238 | 0.2395 / 2.146 |
| 1000: script average / p99 ms | 0.4166 / 2.424 | 0.4193 / 2.458 |
| Lua alloc KB per tick (100 / 1000) | 28.05 / 25.90 | 28.06 / 25.90 |
| burst build / remove ms (1000) | 94.78 / 89.79 | 92.54 / 90.28 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The ME Molecular Assembler carries the network (issue #560)

The assembler is a member of kind `assembler`: the graph's join, removal, split and rebuild treat it like any other member
(one more name in the members' filter). Its draw is kept in its node (`node.w`, whole watts, so the sums do not depend on
their order): a join or a removal adds or takes it out without the walk over the members (issue #420), a change adds the
difference. The slow step (once a second) walks the assemblers (`s.asm`, their units): per assembler one look at its
network's state (kept for the tick), one status read, and a write only when its draw or its on/off state changed.

**A burst of assemblers** (the bench's new burst step: 1000 blocks, pattern providers and assemblers in a checkerboard, no
cable, built in one tick and removed in one tick; `bench --sizes 1000 --runs 3`, medians, origin/main with the same harness):

| 1000 providers and assemblers | origin/main (the assemblers no members) | #560 |
|---|---|---|
| build (loop) | 72.9 ms | 99.7 ms |
| remove (loop) | 44.4 ms | 97.9 ms |

About 0.1 ms per member, what the other ME blocks cost (the burst of 998 buses, interfaces and cables: 99 to 105 ms).

**The mark of an assembler that is switched off** (issue #743) is a render object on the entity, drawn by that slow step
when it switches the assembler off and destroyed when it switches it on: nothing per tick, and nothing in a step in which
no assembler changes its state (the blinking is the engine's: `blink_interval`). The ids are kept by unit number
(`s.asm_marks`), so the graph's rebuild, which makes every node anew, does not draw a second mark. What a change of
state costs, measured with one network of 2000 assemblers whose controller loses its power and gets it back
(`M.assembler_step` under a LuaProfiler, one run on a quiet machine):

| the step in which 2000 assemblers change | without marks | with a mark each |
|---|---|---|
| switched off | 6.4 ms | 14.6 ms |
| switched on | 4.9 ms | 9.4 ms |
| nothing changes | 3.6 ms | 3.5 ms |

About 4 us to draw a mark and 2 us to destroy one. So that a big network that stops does not hitch, a step draws at
most 250 new marks (`M.ASM_MARK_STEP`, about 1 ms): 2000 assemblers are marked within 8 seconds. Marks are removed at
once, so no working assembler keeps one. (Later runs with the cap were on a busier machine, their unchanged step three
times as dear; they show the marks arriving 250 a step and no number worth a table. The runtime test counts them.)

**The scenes** have an assembler next to every pattern provider, members now: `bench --check origin/main --sizes 100,1000
--runs 3` (three rounds in turns):

| | origin/main | #560 |
|---|---|---|
| 100: script average / p99 ms | 0.2483 / 2.200 | 0.2430 / 2.150 |
| 1000: script average / p99 ms | 0.4743 / 2.820 | 0.4731 / 2.659 |
| Lua alloc KB per tick (100 / 1000) | 28.12 / 26.18 | 28.12 / 26.18 |
| burst build / remove ms (1000) | 95.76 / 94.42 | 109.7 / 102.8 (spread ±27 / ±30) |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## Fast machines kept busy (issue #557)

A job hands a machine its work only in its steps (every 20 ticks at most, fewer with many jobs: the map setting "crafting
jobs per tick"), and a hand-over was at most 16 crafts. A machine that crafts 16 in less than a step idled until the next one.
Now `M.machine_batch` gives a machine as many crafts as it makes in two steps (its `crafting_speed`, which has its modules,
quality and Acceleration Cards, against the recipe's time, cached per recipe), at least 16, as far as the pool, its input
slots and its output slot allow; and `M.top_up` adds runs to a crafting lease whose machine still works and has less than half
of that left (the products so far collected and counted as done first). A machine that runs out of work or fills its output
slot (one stack of the product) before the job's next regular step has the job stepped earlier, at three quarters of that time
(`M.note_early`, `job.early` in storage; the step's operations are at least one round's): Gregtorio's molecular assembler
(speed 30, gears stack to 64) makes more than a stack in a step. A step's costs per busy lease: one more read
(`products_finished`) and the speed and recipe time (cached per recipe); per top-up, the inserts a hand-over makes. The default
and the ceiling of "crafting jobs per tick" are unchanged: top-ups and the early steps of the jobs that need them keep the
machines busy without stepping every job more often.

**The test** (`fastcraft.lua`): an ME Molecular Assembler with five Acceleration Cards on a 0.1 s recipe, a job that lasts about
510 ticks at its speed, measured over 300 ticks from 60 ticks after its start. Standalone (2.08 crafts per tick): 38 % busy
with origin/main (16 crafts per 20 ticks), 99 to 100 % now. With Gregtorio (5 crafts per tick): 63 % with the top-ups alone (the
output slot holds 64 gears, a step is 100 crafts), 100 % with the early steps.

`bench --check origin/main --sizes 100,1000 --runs 3` (three rounds in turns; the scenes' providers and assemblers):

| | origin/main | #557 |
|---|---|---|
| 100: script average / p99 ms | 0.2466 / 2.166 | 0.2363 / 2.125 |
| 100: provider crafts per second | 2.317 | 2.500 |
| 1000: script average / p99 ms | 0.4165 / 2.302 | 0.4240 / 2.428 |
| 1000: provider crafts per second | 14.83 | 15.78 |
| Lua alloc KB per tick (100 / 1000) | 28.05 / 25.90 | 28.12 / 26.18 |
| script time per craft (100 / 1000) | 6.39 / 1.69 ms | 5.67 / 1.61 ms |

`regressions beyond the noise: 0`. The scenes' machines craft 6 to 8 % more in the same time at a lower script time per craft
(the script average divided by the crafts per tick).

## Capacity, Fuzzy and Inverter Card on the import and export bus (issue #413)

The filter sets are made when the filters or the cards change, never in a visit: a Capacity Card only makes the set longer
(at most 27 keys, a table lookup per item as before), a Fuzzy Card puts the item names into the import bus's set (one lookup
per item, no quality key) and gives the export bus the rotating key list of the Group Filter Card (made from `net.items` when
the network got a key it did not have, `net.kgen`). An import visit asks one more function per item of its source
(`import_hit`: the filter or text match, turned round by an Inverter Card). Without the cards a bus has the sets of 0.5.4.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the scenes have no such card; the machine was busy
during the 100 rounds of both versions, their spread is large):

| | v0.5.4 | with the cards |
|---|---|---|
| 100: script average / p99 ms | 0.4424 / 5.775 | 0.4580 / 5.821 |
| 1000: script average / p99 ms | 0.4157 / 2.282 | 0.3916 / 2.129 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.32 | 26.68 / 24.34 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The Crafting Card (issue #411)

A block without the card pays one field read (`rec.ccard`) on the paths where a key is missing (an export filter the network
lacks, an interface row it cannot fill), plus one comparison per visit (`rec.cnext`). With the card such a visit asks the
block's last job (a table read, `autocraft.job_running`), then the active jobs of the map for the key and the free CPUs, and
starts at most one job per tick among all buses and interfaces (a plan); a failed start waits 300 ticks (1200 without a
pattern) before that key is tried again.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413 as well; the scenes have
no Crafting Card; the machine was busier than for #413, both versions alike):

| | v0.5.4 | with the card |
|---|---|---|
| 100: script average / p99 ms | 0.3553 / 4.755 | 0.3631 / 4.808 |
| 1000: script average / p99 ms | 0.6349 / 4.929 | 0.6482 / 5.096 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.34 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The circuit connector of the buses and the ME Interface (issue #412)

A bus or interface visit reads one field more (`rec.coff`, which the connector module writes into the block's record when
its condition switches it); an export bus in pulse mode one more. A block without a condition, pulse mode or rows from the
circuit is in no list and costs nothing else. The blocks that have them are checked in a list of their own, at most 16 per
tick, each at most every 10 ticks: a control behavior read and the wire check (and, for rows from the circuit, the signals of
both wires). A block gets its connector when a player first points at it (`on_selected_entity_changed`) or opens its window;
removing a block destroys its connector.

Tried, not kept: making the connector at once in the build handler cost the build burst of 100 blocks 8 to 12 % (141 -> 152,
138 -> 155 ms); making it in on_tick, 4 per tick, for every built block cost the 5000 scene 5 % of its script time (0.918 ->
0.978 ms: its blocks are built with events, and their 5000 connectors were still being made in the measured window), and
made at a block's first visit, the first ticks after a load (1.55 -> 1.89 ms at 100). A visit that asked the module
(`Conn.is_off(e.unit_number)`, a function call and an engine read per visit) cost nothing measurable at 5000 against the
field read, which is kept anyway. The one-run measurements at 5000 per stacked branch (v0.5.4 0.918, #413 0.921, #411 0.934,
#412 0.988 ms) found it; with the connectors made on demand #412 is 0.919.

`bench --sizes 100,1000,5000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413 and #411 as well; the
scenes have no condition):

| | v0.5.4 | with the connector |
|---|---|---|
| 100: script average / p99 ms | 0.2089 / 1.888 | 0.2140 / 1.895 |
| 1000: script average / p99 ms | 0.3715 / 2.025 | 0.3747 / 2.059 |
| 5000: script average / p99 ms | 0.9899 / 2.947 | 0.9840 / 2.844 |
| Lua alloc KB per tick (100 / 1000 / 5000) | 26.68 / 24.34 / 33.05 | 26.68 / 24.32 / 33.07 |
| burst build / remove ms (100) | 152.2 / 75.40 | 155.4 / 77.71 |
| burst build / remove ms (1000) | 415.8 / 85.84 | 400.6 / 85.87 |
| load first tick ms (100 / 1000 / 5000) | 1.642 / 2.975 / 5.406 | 1.749 / 3.000 / 5.426 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## Storage cells above 256k and the Singularity cell (issue #414)

New items and recipes only: a cell's spec is read as for every other cell (the mod-data `cells`), the storage engine's counts
are the same numbers. Nothing per tick.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413, #411 and #412 as well; the
scenes have no such cell):

| | v0.5.4 | with the cells |
|---|---|---|
| 100: script average / p99 ms | 0.1890 / 1.781 | 0.1902 / 1.753 |
| 1000: script average / p99 ms | 0.3346 / 1.901 | 0.3343 / 1.873 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.68 / 24.31 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## Crafting storage above 256k and the crafting accelerators (issue #415)

New crafting blocks with bytes or co-processors (a group's sums, as for the others). A job step now hands over at most
6 x (1 + co-processors), capped by the new map setting "Crafting job operations per step" (1024) instead of 16 co-processors:
the loop of a step spends an operation only on a hand-over (it stops at the first step without a free machine), so a job's
step costs what it hands over, on any CPU; the cap bounds a step of a job with more than 1024 free machines. The scenes'
crafting jobs run on CPUs without co-processors: unchanged.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413, #411, #412 and #414 as
well):

| | v0.5.4 | with the blocks |
|---|---|---|
| 100: script average / p99 ms | 0.1921 / 1.782 | 0.1922 / 1.749 |
| 1000: script average / p99 ms | 0.3352 / 1.882 | 0.3333 / 1.878 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.67 / 24.31 |
| provider crafts per second (100 / 1000) | 1.233 / 17.32 | 1.233 / 17.32 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## The ME Pattern Terminal Ex (issue #416)

A new block of the pattern terminal's kind and a bigger cap on a processing pattern's rows (32 of each). A job's step goes
through a pattern's rows as before; a pattern with more rows costs its rows. Nothing per tick.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413, #411, #412, #414 and #415
as well; the scenes have no such pattern):

| | v0.5.4 | with the Ex |
|---|---|---|
| 100: script average / p99 ms | 0.1899 / 1.766 | 0.1899 / 1.770 |
| 1000: script average / p99 ms | 0.3379 / 1.883 | 0.3369 / 1.881 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.33 | 26.67 / 24.31 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## Fluid wagons on the storage bus (issue #417)

Only a bus on a fluid wagon pays for it: every use of its storage (the visit, the network's count, insert and extract, the
room) checks with one `find_entities_filtered` on the tile in front that the wagon still stands there (as the item side does
for a cargo wagon), and reads the wagon with `get_fluid`. A bus on a tank or a chest takes one field read more (`rec.wagon`).
The scenes have no wagons (the bench builds no track), so the issue's "50 such buses" is not measured; a bus on a wagon costs
about what a bus on a cargo wagon costs.

`bench --sizes 100,1000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy has #413 to #416 as well):

| | v0.5.4 | with the wagons |
|---|---|---|
| 100: script average / p99 ms | 0.1918 / 1.754 | 0.1926 / 1.775 |
| 1000: script average / p99 ms | 0.3371 / 1.890 | 0.3363 / 1.912 |
| Lua alloc KB per tick (100 / 1000) | 26.68 / 24.34 | 26.67 / 24.31 |
| fluid per second (100 / 1000) | 32 650 / 241 000 | 32 650 / 241 000 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`.

## Crafting job merging (issue #418)

A player's request asks each CPU of its network whether its job would take it (`merge_into`: a few field reads per CPU) before
it looks for a free CPU; the terminal's preview does the same for its CPU list. A merge takes the new plan's ingredients and adds
its steps to the job's. Nothing per tick; requests of automation are unchanged.

`bench --sizes 100,1000,5000 --runs 3 --check v0.5.4` (three rounds in turns; the working copy is the whole stack #413 to #418,
with #412's connectors made on demand):

| | v0.5.4 | the stack |
|---|---|---|
| 100: script average / p99 ms | 0.1914 / 1.769 | 0.1917 / 1.768 |
| 1000: script average / p99 ms | 0.3362 / 1.886 | 0.3384 / 1.895 |
| 5000: script average / p99 ms | 0.9103 / 2.688 | 0.9146 / 2.700 |
| Lua alloc KB per tick (100 / 1000 / 5000) | 26.68 / 24.34 / 33.05 | 26.68 / 24.32 / 33.07 |
| load first tick ms (100 / 1000 / 5000) | 1.614 / 2.936 / 5.208 | 1.634 / 2.912 / 5.341 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`. (A first run of this branch flagged the first tick after the load at 100, 1.553 -> 1.813 ms,
noise 0.208; the run again was clean. The planner scene is not measured: `--planner-only` with `--check` measured the plain
scenes, among them 5000, which found the connector's cost of #412.)

## The performance levers of issue #420

The open points of round seven (issue #122, "Not built, and why" above): lever 10 (side tanks), lever 7 (circuit interface
writes), the folded nodes and the big edits, built as the maintainer chose ("built with a fallback", "write only what
changed", "spread the graph rebuild, bundle mass removal, folded nodes"). Measuring them found one more: the burst build.

* **The burst build** (not one of the levers; found while measuring): each block that joins a network marked the
  controller's power dirty, and the first look at the network (`usable`) walked every member to count it again. In the
  bench's burst every storage bus looks at its network when it is built (its first visit): 158 walks of 80 000 members at
  20 000, 7.3 s for 1000 blocks. Now a member that joins or leaves one network without a split adds or takes its own draw
  (`M.power_add`, the same rows as `update_power`; a kind whose draw depends on its state, a crafting block, a split or a
  controller still make the walk). The runtime test compares the kept draw with the walk after builds, removals and a
  rebuild.
* **Lever 10:** a side has its tank only where it is needed (connected, tied to a fluid row, holding fluid). A fluid entity
  built, rotated, pasted onto or set up in its window beside an interface gets the side a tank, kept when it connects; one
  interface every 8 ticks looks at its sides again (`check_tanks`, its place `s.tcur` in storage): the fallback for a pipe a
  script built without an event or a machine whose recipe gave it a fluid box. That look is one `find_entities_filtered` of
  the tile per side without a tank (2 µs), and a tank made and destroyed again where a fluid entity stands that does not
  connect. Older saves lose their empty unconnected tanks in `on_configuration_changed` (`devcheck migrate --from-ref v0.5.4
  --bump`: the fluid before and after the update the same).
* **Lever 7:** a network's new signal list equal to the last one keeps the last one's version (`n`): no interface writes. A
  list that differs in at most `DIFF_MAX` = 3 amounts (the same signals in the same order) names those slots, and an
  interface that wrote the list before writes them with `set_slot`. Measured in the runtime world (20 writes each): a
  `set_slot` costs about 0.16 µs per signal of the section (10 µs in a section of 50 signals, 70 µs in one of 425), the whole
  section 0.6 to 1.2 µs per signal (29 µs and 315 to 510 µs), so one by one pays up to about four slots whatever the size; a
  first version allowed an eighth of the list (112 slots of 900: some 15 ms) and cost ticks over 5 ms. A filtered interface
  writes nothing while its signals are the ones it wrote (`rec.vsig`, a short string: at most 20 filters).
* **Folded nodes:** a node is its own tile box (fields 1 to 4), without the box table and the position table nobody read.
* **The graph rebuild of `on_configuration_changed`:** it keeps the graph the events kept when it was made with the same rules
  and member prototypes (`s.graph_sig`), patching up to 64 (or a sixteenth of the members) that changed without an event
  (`vanish` for those gone, `M.on_built` for those that came); otherwise, and for a save of an older version, the rebuild
  from the map as before. Measured where it went at 20 000 (80 104 members, the phases of one plain run): the map scan 358 ms,
  the nodes 482 ms, the grid and neighbours 1123 ms, the components 339 ms, the networks computed again 97 ms, the cables'
  pictures 116 ms, the screens 50 ms. The kept graph does the scan by count (`count_entities_filtered`), the networks and
  the screens.
* **Mass removal:** at 20 000 the burst removal spent 79 of 170 ms taking the leaving storage buses' cells out of the
  network's cell list, one walk over all cells each; the list now keeps their entries until its next use (`M.cell_ids`: one
  pass for all of them, the order the same as before). The storage bus lists (item and fluid side) remove a bus by its
  place (`Sched.list_remove`, as the I/O list) instead of a walk; the fluid side's "is it listed" by its place too.

`bench --check origin/job-merge-418 --sizes 5000,20000 --runs 3` (three rounds in turns; 20 000 with 10 800 ticks):

| | 5000, before | 5000, #420 | 20 000, before | 20 000, #420 |
|---|---|---|---|---|
| script average ms | 0.9616 ±0.032 | 0.9694 ±0.031 | 2.160 ±0.014 | 2.105 ±0.009 |
| script p99 ms | 2.863 | 2.913 | 4.273 | 4.207 |
| ticks over 5 ms | 3 ±1.5 | 7 ±1 | 49 ±6.5 | 36 ±2 |
| mod heap alive after a collection (MB) | 74.5 | 57.1 | 281.0 | 213.2 |
| burst build ms (1000 blocks) | 1880 | 83.8 | 7271 | 112.9 |
| burst remove ms | 104.0 | 80.6 | 183.6 | 93.8 |
| throughput per kind of endpoint | identical | identical | identical | identical |

The ticks over 5 ms at 5000 were flagged (3 -> 7, noise 3) in that run; with `DIFF_MAX` 3 the run again was clean (4 -> 7,
`regressions beyond the noise: 0`), and once more with the tank fallback switched off for a test: 6 and 6, the reference
itself 3, 4 and 6 in the three checks. So that number is within its noise at 5000; at 20 000 it went down.

One run each of `bench --sizes 5000,20000 --idle --long 10` for the base and the branch (the whole update is the script and
the engine; the engine's part is where lever 10 shows):

| one run | base | #420 |
|---|---|---|
| 5000: script / engine / whole ms | 1.013 / 0.714 / 1.727 | 1.011 / 0.607 / 1.618 |
| 5000 idle: script / engine / whole ms | 0.540 / 0.312 / 0.852 | 0.503 / 0.271 / 0.774 |
| 20 000: script / engine / whole ms | 2.440 / 2.518 / 4.957 | 2.272 / 1.756 / 4.028 |
| 20 000 idle: script / engine / whole ms | 1.048 / 1.141 / 2.189 | 0.982 / 0.576 / 1.558 |
| 20 000, 10 minutes: script avg / p99 / ticks over 5 ms | 1.862 / 4.22 / 156 | 1.779 / 4.22 / 169 |
| 20 000: save MB | 7.4 | 6.6 |
| 20 000: load s | 1.52 | 0.39 |
| 20 000: burst build / remove ms | 8089 / 198 | 113 / 99 |

The graph rebuild probe (one profile run at 20 000, the bench's instrumented copy): before 2.81 s; with #420 0.37 s (the
kept graph, what an update does) and 2.16 s (`rebuild(true)`, from the map: what a change of the graph's rules or the
member prototypes does, now also measured by the bench as "graph rebuild from the map").

`bench --check v0.5.4 --sizes 100,1000,5000 --runs 3` (the last release): 1000 and 5000 green; 100 flagged the script average
(0.2068 -> 0.2400, noise 0.03: rounds of 0.215 to 0.244 against 0.202 to 0.232). `--sizes 100 --runs 5` again: 0.2099
±0.012 -> 0.2157 ±0.009, `regressions beyond the noise: 0`.

| v0.5.4 against #420 (`--runs 3`) | v0.5.4 | #420 |
|---|---|---|
| 1000: script average / p99 ms | 0.3502 / 1.974 | 0.3492 / 1.979 |
| 5000: script average / p99 ms | 0.9451 / 2.837 | 0.9299 / 2.794 |
| mod heap alive kB (100 / 1000 / 5000) | 14 240 / 28 940 / 74 450 | 13 810 / 25 410 / 57 100 |
| burst build ms (100 / 1000 / 5000) | 169.4 / 375.8 / 1973 | 72.4 / 76.3 / 87.7 |
| burst remove ms (100 / 1000 / 5000) | 76.3 / 85.2 / 98.2 | 74.6 / 79.8 / 81.7 |

What is left of the issue's list: the full rebuild from the map is still one pass in one tick (2.2 s at 20 000), now only after
a change of the graph's rules or of the members' prototypes; the remaining fluid-side reads (`fluidbox[i]`, round five) were
not part of the choice.

## The Crafting Card's fluids, hand-over and craft only (issue #426)

A block without the card pays nothing new: the fluid paths read `rec.ccard` where a key is missing (as the item paths did),
an export bus's visit one field more (`rec.conly`). A job that is done asks for a hand-over only when it has an owner and a
waker with a deliverer (`N.deliverers`, the Crafting Card's jobs): one table read per finished job. With the card, a fluid
filter or row that the network lacks reads the target's boxes (`fluid_room`: capacity, filter, contents per box) before it
asks for a job; craft only skips the extraction and asks for a job per filter whose target has room.

`bench --sizes 100,1000 --runs 3 --check ae2-textures-447` (#426 against its base, `main` with #447's textures; three rounds
in turns; the scenes have no Crafting Card):

| | base | #426 |
|---|---|---|
| 100: script average / p99 ms | 0.1925 / 1.769 | 0.1932 / 1.792 |
| 1000: script average / p99 ms | 0.3351 / 1.919 | 0.3390 / 1.910 |
| Lua alloc KB per tick (100 / 1000) | 27.14 / 24.85 | 27.14 / 24.85 |
| load first tick ms (100 / 1000) | 1.625 / 3.092 | 1.643 / 2.955 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`. Against the last release, `bench --sizes 100,1000 --runs 3 --check v0.5.4`: 1000 green;
100 flagged the script average (0.2135 -> 0.2473, noise 0.031, rounds of 0.212 to 0.249) and the garbage collector (0.0313
-> 0.0348), as #420 saw at 100; `--sizes 100 --runs 5 --check v0.5.4` again: 0.1886 ±0.003 -> 0.1909 ±0.004, gc 0.0234 ->
0.0232, `regressions beyond the noise: 0`. The Lua allocation of 27.14 KB per tick at 100 (v0.5.4: 26.68) is `main`'s
already, the same with and without #426.

## The pattern provider's lock by the circuit condition (issue #429)

A hand-over attempt now reads the target's provider (`s.providers[t.prov]`, every target since the scan names it) and its lock
mode: a field read when the provider has no circuit lock. A provider with a circuit mode and its condition on is one more block
in the connector's check list of issue #412 (16 checks per tick, each block at most every 10 ticks); its level is kept in its
record by the check, so the hand-over reads a field. The scenes' providers have no lock.

`bench --sizes 100,1000 --runs 3 --check craft-only-426` (#429 against its base, #426; three rounds in turns; the machine was
busier during this run than during the others, both versions alike, see the 1000 row):

| | #426 | #429 |
|---|---|---|
| 100: script average / p99 ms | 0.2848 / 2.904 | 0.2235 / 1.947 |
| 1000: script average / p99 ms | 0.5155 / 3.666 | 0.5119 / 3.634 |
| Lua alloc KB per tick (100 / 1000) | 27.14 / 24.85 | 27.14 / 24.85 |
| provider crafts per second (100 / 1000) | 1.233 / 17.32 | 1.233 / 17.32 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`. Against the last release, `bench --sizes 100,1000 --runs 5 --check v0.5.4`: 100: 0.2315 ->
0.2413 ms (p99 2.005 -> 2.064), 1000: 0.3683 -> 0.3566 ms (p99 2.048 -> 1.980), `regressions beyond the noise: 0` (the
allocation 26.68 -> 27.14 and 24.34 -> 24.85 KB per tick is `main`'s, see issue #426).

## The ME Advanced Level Emitter (issue #443)

The advanced emitters are records of the level emitters' list and visited by the same step hook and budget (8 per tick, each
at most every 10 ticks); a visit reads one amount per row that has a resource (at most 6) and writes the combinator's section
only when the output changed. A level emitter's visit pays one field read more (`rec.adv`). The scenes have no emitters.

`bench --sizes 100,1000 --runs 3 --check circuit-lock-429` (#443 against its base, #429; three rounds in turns):

| | #429 | #443 |
|---|---|---|
| 100: script average / p99 ms | 0.1907 / 1.744 | 0.1954 / 1.801 |
| 1000: script average / p99 ms | 0.3295 / 1.871 | 0.3348 / 1.910 |
| Lua alloc KB per tick (100 / 1000) | 27.14 / 24.85 | 27.14 / 24.85 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0`. Against the last release, `bench --sizes 100,1000 --runs 5 --check v0.5.4`: 100: 0.1867 ->
0.1904 ms (p99 1.732 -> 1.753), 1000: 0.3691 -> 0.3314 ms (p99 2.026 -> 1.869), `regressions beyond the noise: 0`.

## View Cells (issue #440)

The terminal's storage list is filtered only when it is made anew (the network's contents changed, at most once per refresh
of an open window): a key pays the view filter's test (a few table reads per cell) next to the search. The filter is derived
from the slots' stacks once and kept until they change (by their item numbers). A terminal without view cells pays one nil
check per key of a rebuilt list; nothing runs per tick. The scenes have no open terminals.

`bench --sizes 100,1000 --runs 3 --check adv-emitter-443` (#440 against its base, #443; three rounds in turns):

| | #443 | #440 |
|---|---|---|
| 100: script average / p99 ms | 0.2349 / 2.082 | 0.2392 / 2.070 |
| 1000: script average / p99 ms | 0.4335 / 2.421 | 0.4072 / 2.316 |
| Lua alloc KB per tick (100 / 1000) | 27.14 / 24.85 | 27.14 / 24.85 |
| throughput per kind of endpoint | identical | identical |

`regressions beyond the noise: 0` (both versions slower than in the runs before: the machine was busier). Against the last
release, `bench --sizes 100,1000 --runs 5 --check v0.5.4`: 100: 0.2286 -> 0.2338 ms (p99 2.093 -> 2.130), 1000: 0.4097 ->
0.4076 ms (p99 2.288 -> 2.238), `regressions beyond the noise: 0`.

## The Creative ME Storage Cell (issue #441)

An extraction reads one field more per cell it takes from (`cell.creative`); the chest's take path the same; the insertion
walk and the room look at the spec once more (`spec.creative`) for cells they ask. Nothing per tick. The scenes have no
creative cell.

`bench --sizes 100,1000 --runs 3 --check view-cells-440` (#441 against its base, #440; three rounds in turns):

| | #440 | #441 |
|---|---|---|
| 100: script average / p99 ms | 0.2104 / 1.869 | 0.2076 / 1.871 |
| 1000: script average / p99 ms | 0.3562 / 1.968 | 0.3645 / 2.008 |
| Lua alloc KB per tick (100 / 1000) | 27.14 / 24.85 | 27.14 / 24.85 |
| throughput per kind of endpoint | identical | identical |

That run flagged the script average at 1000 (noise 0.0073: the reference's three rounds were unusually close). Again with five
rounds, `bench --sizes 1000 --runs 5 --check view-cells-440`: 0.3592 ±0.006 -> 0.3582 ±0.002 ms (p99 2.002 -> 1.981),
`regressions beyond the noise: 0`. Against the last release, `bench --sizes 100,1000 --runs 5 --check v0.5.4`: 100: 0.2009 ->
0.2047 ms, 1000: 0.3622 -> 0.3622 ms, `regressions beyond the noise: 0`.

## Items with tags through storage buses and the import bus's wait for room (issue #479)

The storage bus's visit asks `walked(name)` where it asked `worn(name)` (one cached lookup per item type, as before); its
stack walk (`N.whole_counts`, now with `N.plain_stack`) runs only for chests that hold a tool, ammunition, a damaged item
or an item with tags or a label. `N.never_stores` runs only when an insert of an import bus or an IO Port stored nothing,
once per key until the network's lookups change. An import bus whose network has no room is probed on its source
(one `get_item_count` per probe, at the growing interval up to the idle limit) instead of parked: in a base with many such
buses that is a few engine calls per second more, against a bus that no longer waits up to a minute for an item it can store.
The scenes have no item with tags and no full network, so these paths are not taken there.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns): **regressions beyond the noise: 0**, throughput per
kind of endpoint identical.

| | origin/main | this pull request |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.3651 / 2.024 | 0.3604 / 1.998 |
| 1000: ticks over 5 ms | 1 | 1 |
| 1000: Lua alloc KB per tick | 24.85 | 24.85 |
| 1000: burst build / remove (ms) | 77.7 / 85.4 | 80.3 / 80.5 |
| 5000: script avg / p99 (ms) | 0.9431 / 2.802 | 0.9507 / 2.799 |
| 5000: ticks over 5 ms | 5 | 5 |
| 5000: Lua alloc KB per tick | 33.57 | 33.57 |
| 5000: storage bus latency max (s) | 1.733 | 1.733 |
| 5000: burst build / remove (ms) | 83.8 / 82.4 | 82.3 / 82.7 |

## Autocrafting of items with tags (issue #480)

`base_count` asks `prototypes.item[name]` where it asked `plain_item(name)` (once per key and load, as before). The paths
that take items out of a machine or chest (`collect_output`, `take_back_input`, the undo of a hand-over, `switch_recipe`) ask
`with_data(name)` first (one cached lookup per item name); only items with tags or a label then walk the stacks
(`N.count_whole`, `N.remove_whole`), every other item is moved by count as before. The scenes have no item with tags, so the
walk is not taken there.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns; origin/main 0.5.5, this pull request with #481 under
it). Size 1000: **regressions beyond the noise: 0**, throughput per kind of endpoint identical. Size 5000 is incomplete: Steam
updated the Factorio install to 2.1.23 during the last round, so the working copy has two rounds and the harness gave no
verdict (the per-round script times are below); me-network does not load on 2.1 (`factorio_version` 2.0), so the size could
not be measured again.

| | origin/main | this pull request |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.4517 / 2.682 | 0.4509 / 2.567 |
| 1000: ticks over 5 ms | 1 | 2 (noise ±1) |
| 1000: Lua alloc KB per tick | 24.85 | 24.86 |
| 1000: provider crafts per second | 17.32 | 17.32 |
| 1000: burst build / remove (ms) | 90.1 / 96.9 | 90.5 / 92.5 |
| 5000: script avg per round (ms) | 1.101, 1.107, 1.138 | 1.079, 1.125 |
| 5000: script p99 per round (ms) | 3.54, 3.50, 3.55 | 3.35, 3.53 |

## The port to Factorio 2.1 (issue #487)

The fluid code no longer has `LuaFluidBox` (removed in 2.1): every box is read and written through its entity
(`get_fluid`, `set_fluid`, `get_fluid_segment_fluid`, ..., called through `N.bound` like the other hot methods; the
per-load cache of issue #59's lever 4 is gone, an entity's methods need none). A crafting machine's temperature range of
an input comes from its recipe's ingredient instead of the box filter (2.1's filter is the fluid only). The rest of the
port changes names, not work.

`bench --check 0602109 --ref-factorio <Factorio 2.0.77> --sizes 1000,5000` (new in this pull request: the reference, the
last 2.0 `main`, runs in Factorio 2.0.77, the working copy in 2.1.23, in turns, three rounds; the engine differs, so the
check reports every difference and fails none): **no number beyond the noise**, throughput per kind of endpoint
identical.

| | 2.0.77, 0602109 | 2.1.23, this pull request |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.380 / 2.089 | 0.386 / 2.107 |
| 1000: ticks over 5 ms | 2 | 3 (noise ±1) |
| 1000: Lua alloc KB per tick | 24.85 | 25.90 |
| 1000: provider crafts per second | 17.32 | 14.83 |
| 1000: burst build / remove (ms) | 81.2 / 82.2 | 79.6 / 83.1 |
| 5000: script avg / p99 (ms) | 1.003 / 2.948 | 1.022 / 2.966 |
| 5000: ticks over 5 ms | 5 | 5 |
| 5000: Lua alloc KB per tick | 33.59 | 34.26 |
| 5000: mod heap alive (MB) | 57.2 | 57.7 |
| 5000: provider crafts per second | 344.3 | 322.1 |
| 5000: burst build / remove (ms) | 87.2 / 83.0 | 87.0 / 82.6 |

* Script time: within the noise at both sizes (round by round 0.378 to 0.412 against 0.380, and 0.887 to 1.027 against
  0.997 to 1.010 ms).
* Lua allocation: about 1 KB more per tick (+4 % at 1000, +2 % at 5000), not profiled further: the fluid paths make two
  engine calls where 2.0 made one in a few places (a segment's id after `has_fluid_segment`, the capacity of a box with
  and without a segment), and the engine is another one.
* Provider crafts per second: not a change of the network. The scene sorts its pattern recipes by name and gives them to
  the providers in that order; Factorio 2.1 replaced the recipe `wood-processing` by `tree-seed` (the same recipe), so the
  recipes after it moved by one place and other providers got the slower ones. The number of pattern recipes (97) and
  their crafting times are the same in both versions.

## Items with a label (issue #485)

`N.storable` read `stack.label` of an item with tags before (to refuse it) and reads it now to keep it; `label_color` is read
only when there is a label. `N.extract_to` asks `data.label` of a key with data (one table field; plain keys have no data) and
takes the new path (`N.put_labelled`: a slot walk of the target) only for a key with a label. The scenes have no item with
tags, so neither new path is taken there.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns; origin/main 0.5.7): **regressions beyond the noise: 0**,
throughput per kind of endpoint identical.

| | origin/main | this pull request |
|---|---|---|
| 1000: script avg per round (ms) | 0.719, 0.552, 0.423 | 0.550, 0.417, 0.422 |
| 1000: script avg / p99 (ms) | 0.552 / 4.121 | 0.422 / 2.945 |
| 1000: ticks over 5 ms | 23 (noise ±12.5) | 4 |
| 1000: Lua alloc KB per tick | 25.9 | 25.9 |
| 1000: burst build / remove (ms) | 120.5 / 103.6 | 99.3 / 106.2 |
| 5000: script avg per round (ms) | 1.098, 1.089, 1.092 | 1.124, 1.139, 1.092 |
| 5000: script avg / p99 (ms) | 1.092 / 3.858 | 1.124 / 3.947 (noise ±0.023 / ±0.11) |
| 5000: ticks over 5 ms | 10 | 6 |
| 5000: Lua alloc KB per tick | 34.26 | 34.26 |
| 5000: mod heap alive (MB) | 57.73 | 57.74 |
| 5000: provider crafts per second | 322.1 | 322.1 |
| 5000: burst build / remove (ms) | 111.2 / 98.0 | 105.9 / 103.3 |

At 1000 the first rounds were slow on both sides (the machine was busy; the medians differ by the reference's
slower second round), the third rounds are equal (0.42 ms); at 5000 the third rounds are equal (1.092 ms) and the
difference of the first two lies within the noise. The allocation and the heap are the same, as the code taken per tick is.

## The ME Logistic Storage Bus (issue #506)

A queue of its own (`logistic_storage_bus`, budget 1 / 2 visits per tick); with no logistic bus on the map the handler
reads one table and returns. A visit is one `find_logistic_network_by_position`, the claim, one `get_contents` per member
it reads (`"storage"`, and `"providers"` in the provider mode), a loop over the entries and `N.ext_sync` of the
differences. Measured on the maintainer's save (headless, 1048 roboports, 473 storage chests, 764 000 items of 368
kinds): `get_contents("storage")` 0.28 ms, `get_contents("providers")` 0.06 ms, `get_item_count` 0.3 µs, `insert` and
`remove_item` 3 µs, `select_drop_point` 3 µs, `find_logistic_network_by_position` 1.4 µs. A busy logistic network (its
contents change at every visit) is read every 30 ticks, a quiet one every 120.

The bench scene (`bench --logistic 1000`, new): below the ME scene a logistic network of 1000 roboports and 520 storage
chests (500 with two kinds each, 120 kinds the ME scene never uses, 561 520 items; 20 fed by fast inserters, so its
contents change all the time: the busy case) and one ME Logistic Storage Bus on the ME network, built only where the
version has it: `--check origin/main` runs the same scene without the bus as the reference.

`bench --check origin/main --sizes 1000,5000 --logistic 1000` (three rounds in turns):

| | origin/main (no bus) | with the bus |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.534 / 3.83 | 0.524 / 3.63 |
| 1000: ticks over 5 ms | 13 (noise ±16.5) | 9 |
| 1000: gc avg (ms) | 0.046 | 0.050 |
| 1000: Lua alloc KB per tick | 25.90 | 27.21 |
| 1000: burst build / remove (ms) | 106.1 / 118.5 | 131.2 / 130.3 (noise ±16.8 / ±22.7) |
| 5000: script avg / p99 (ms) | 1.296 / 5.46 | 1.223 / 4.83 |
| 5000: ticks over 5 ms | 48 | 33 |
| 5000: Lua alloc KB per tick | 34.26 | 35.57 |
| 5000: mod heap alive (MB) | 57.81 | 57.90 |
| throughput, latencies, crafts, backlogs | | identical |

The script time does not move beyond the noise at either size: a visit every 30 ticks is far below the per-tick spread of
the scene. The one number `--check` reports as worse is the **allocation, +1.31 KB per tick at both sizes**: the table
`get_contents` returns (an entry per kind and member, made by the engine at every call) at a visit every 30 ticks. It is the
price of reading a logistic network and grows with its kinds: on the maintainer's 368 kinds about 4 KB per tick while the
network is busy, about 1 KB per tick while it is quiet (a read every 120 ticks). The collector's time did not change beyond the noise.

`bench --sizes 1000 --logistic 1000 --profile 1000 --exclusive` (each function's own time; the profiler's wrappers add to
small functions):

| function | per call | calls per tick | per tick |
|---|---|---|---|
| `read` (one `get_contents("storage")` of 520 chests, 120 kinds, and the loop) | 416 µs | 0.03 | 0.0139 ms |
| `M.visit` (without `read`, `claim` and `N.ext_sync`) | 22 µs | 0.03 | 0.0007 ms |
| `claim` (`find_logistic_network_by_position`, the claim) | 13 µs | 0.03 | 0.0004 ms |
| `M.on_tick` (the queue: nothing due) | 1.6 µs | 1 | 0.0016 ms |

The queue: 0.03 visits per tick, every visit found a change (the feeders), the interval between two visits 0.50 s (30
ticks) in all 120 visits of the window, no backlog. So a busy logistic network of this size costs about 0.017 ms per tick
on average and about 0.45 ms in the tick of its visit; a quiet one a quarter of that on average.

## The visit of the ME Logistic Storage Bus, halved (issue #509)

The headless check of #507 measured 0.64 ms per visit on the maintainer's hub, 0.30 ms of it the engine's `get_contents`.
The Lua part now builds no string per entry (a two-level key cache, `keys[quality][name]`) and `N.ext_sync` hands a key to
`ext_set` only when its count changed (hundreds of unchanged kinds per visit; every external cell takes this path).

**On a copy of SpaceAge_first-try** (1048 roboports, 486 storage points, 316 kinds shown; the same loaded save for both
versions, three times 50 visits through the remote against 50 bare `get_contents("storage")`; the 49 visits after the
first find no change in that tick, so this is the cost of reading and comparing):

| | origin/main (#508) | #509 |
|---|---|---|
| visit (ms) | 0.443 / 0.526 / 0.463 | 0.349 / 0.349 / 0.366 |
| `get_contents("storage")` alone (ms) | 0.192 / 0.190 / 0.167 | 0.204 / 0.195 / 0.227 |
| **Lua part (ms), median** | **0.296** | **0.145** (49 %) |

**Bench scene** (`bench --logistic 1000 --profile 1000 --exclusive`, 120 kinds, a network that changes at every visit):
`read` (one `get_contents` and the loop) 416 → **176 µs per visit**, 0.0139 → 0.0059 ms per tick.

`bench --check origin/main --sizes 1000,5000 --logistic 1000` (three rounds in turns): **regressions beyond the noise: 0**,
throughput per kind of endpoint identical.

| | origin/main (#508) | #509 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.386 / 2.26 | 0.373 / 2.25 |
| 1000: Lua alloc KB per tick | 27.21 | 27.21 |
| 5000: script avg / p99 (ms) | 0.931 / 2.88 | 0.909 / 2.99 (noise ±1.02) |
| 5000: gc avg (ms) | 0.062 | 0.059 |
| 5000: Lua alloc KB per tick | 35.57 | 35.57 |

The allocation is the engine's result table of `get_contents` and did not change (#506).

## The ME Terminal's quality filter and sort (issue #514)

The terminal's list gets the quality level of each key from the per-key cache it already had (`info_of`, once per key and
load), so a list made anew pays one number field per entry, the filter one comparison per key (only while a quality is
chosen), and the sort one more comparison where two entries of one name tie (before: the key's text). The kept lists keep
their id for "any quality", so nothing changes for a window without the filter; nothing runs per tick.

`bench --check origin/main` (sizes 100, 1000, 5000; three rounds in turns): **regressions beyond the noise: 0**,
throughput per kind of endpoint identical.

| | origin/main (#513) | #514 |
|---|---|---|
| 100: script avg / p99 (ms) | 0.208 / 1.87 | 0.205 / 1.86 |
| 1000: script avg / p99 (ms) | 0.352 / 2.02 | 0.353 / 2.01 |
| 5000: script avg / p99 (ms) | 0.927 / 2.79 | 0.935 / 2.82 |
| Lua alloc KB per tick (100 / 1000 / 5000) | 28.06 / 25.90 / 34.26 | 28.06 / 25.90 / 34.26 |

The window probes (`bench --sizes 1000 --profile 1000`, two runs of each version in turns, µs per call; the bench network
holds every item in every quality, so "≤ normal" keeps about a fifth of the keys; the version before #514 sorts
"quality" by amount and ignores the filter):

| window: terminal entries | origin/main (#513) | #514 |
|---|---|---|
| all, by count (made anew) | 4221 / 4517 | 4873 / 4943 |
| items, by name (made anew) | 4671 / 4270 | 4363 / 4476 |
| all, by quality (made anew) | 4292 / 4454 | 4694 / 4779 |
| all, by count, quality ≤ normal (made anew) | 4228 / 4427 | 1254 / 1159 |
| all, by count, nothing changed | 1921 / 1866 | 1961 / 1880 |
| all, by count, one amount changed (a refresh) | 3946 / 3930 | 3445 / 3586 |

A list made from nothing by amount is up to a tenth slower in these runs (the scene's qualities of one item often hold the
same amount, so their tie goes on to the name and the level), by name it is the same; the refresh of an open window (one
amount changed, the list sorted again from the last one) and a window whose network did not change cost the same as before.

## The ME Logistic Storage Bus skips ME-owned chests (issue #530)

The bus learns which logistic chests belong to the ME network (the hidden chests of the ME Logistic Interface, issue #531)
from a lookup outside `storage` that the owning modules fill. While no owned chest exists, every engine call is the one of
#509; each call of the bus first reads one module-local count (`owned_n == 0`). With owned chests in its logistic network
(looked up once per tick and network: `logistic_network.network_id` of each owned chest), the bus subtracts their contents
from its read and its counts, stores through `select_drop_point` (then `"storage-empty-slot"`, `"storage-empty"`, then the
first 64 storage chests) into a chest that is not owned, and takes through `get_supply_points` from points that are not
owned, but only for an item that an owned chest holds (otherwise `remove_item` as before).

`bench --check origin/main --sizes 1000,5000 --logistic 1000` (three rounds in turns; no owned chest in the scene, so this
is the cost of the empty path): **regressions beyond the noise: 0**, throughput per kind of endpoint identical.

| | origin/main (#529) | #530 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.397 / 2.17 | 0.392 / 2.13 |
| 1000: gc avg (ms) | 0.0373 | 0.0374 |
| 1000: Lua alloc KB per tick | 27.21 | 27.21 |
| 5000: script avg / p99 (ms) | 1.015 / 2.97 | 0.995 / 2.94 |
| 5000: gc avg (ms) | 0.0576 | 0.0592 (noise ±0.0032) |
| 5000: Lua alloc KB per tick | 35.57 | 35.57 |
| burst build / remove at 1000 (ms) | 80.8 / 81.7 | 82.9 / 80.5 (noise ±2.2) |

The path with owned chests is measured with the interface (issue #531), which is the first to own any.

## The ME Logistic Interface (issue #531)

A queue of its own (`logistic_interface`, budget 2 / 8 visits per tick). A visit: `ensure_chests` (three `valid` reads), the
pull of three inventories (an empty one is one `is_empty`), the offer rows (one `get_item_count` per key, `N.extract_to`
for what is missing), the request rows (`N.count_key`, one `get_item_count`, `targeted_items_deliver` only for a row that
still asks, `set_slot` only on a change). An interface that moved nothing doubles its interval up to the idle limit
(300 ticks): a robot's drop raises no event.

**Bench scene** (`bench --logistic N`): 16 ME Logistic Interfaces beside the bus's cable column, each offering 3 kinds of the
logistic network's items (20 each, taken from the storage chests through the bus) and asking for 3 others beyond what the
network holds. The scene has no robots: the offers stay stocked and the requests open, so every visit reads its chests and
works out all its rows; 48 hidden chests are owned (issue #530).

`bench --sizes 1000 --logistic 1000 --profile 1000 --exclusive` (each function's own time):

| function | per call | calls per tick | per tick |
|---|---|---|---|
| `request` (3 rows that ask, the deliveries read) | 23.7 µs | 0.05 | 0.0013 ms |
| `offer` (3 rows stocked) | 18.4 µs | 0.05 | 0.0010 ms |
| `visit` (without the parts listed) | 12.1 µs | 0.05 | 0.0006 ms |
| `M.on_tick` (the queue: nothing due) | 1.2 µs | 1 | 0.0012 ms |
| `pull` (an empty inventory) | 0.65 µs | 0.16 | 0.0001 ms |

So 16 idle interfaces cost about 0.0045 ms per tick (each visited every 320 ticks), 55 µs per visit.

**The bus with owned chests**: the first version grouped the owned chests by asking each one's `logistic_network` once per
tick a bus used it (#530): with 48 owned chests a bus visit cost 112.9 µs of its own (22 µs in #506). Now the owner gives
each chest's network id from its saved record (`rec.lid`): **15.8 µs**. The bus's `read` subtracts the owned storage chests'
contents: 156 µs per visit with 120 kinds (176 µs in #509 without owned chests; the run differs, the subtraction is a
`get_contents` of 16 small chests).

`bench --check origin/main --sizes 1000,5000 --logistic 1000` (three rounds in turns; the reference has neither the
interfaces nor the #530 path with owned chests): **regressions beyond the noise: 0**, throughput per kind of endpoint
identical.

| | origin/main (#530) | #531 (16 interfaces) |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.400 / 2.13 | 0.407 / 2.17 (noise ±0.027 / ±0.14) |
| 1000: gc avg (ms) | 0.0379 | 0.0371 |
| 1000: Lua alloc KB per tick | 27.21 | 27.57 |
| 1000: mod heap alive (MB) | 25.95 | 26.22 |
| 5000: script avg / p99 (ms) | 1.015 / 2.97 | 1.020 / 3.12 (noise ±0.065 / ±0.44) |
| 5000: Lua alloc KB per tick | 35.57 | 35.93 |

The first check, before the bus took the network id from the records and before the visit reused its scratch tables,
failed at 1000 (0.403 → 0.415 ms, +0.73 KB per tick); the allocation is now half of that (the tables `targeted_items_deliver`
and `get_contents` return, which the engine makes).

## The ME Logistic Interface's automatic mode (issue #537)

A scan with a budget of its own (`logistic_demand`, map setting "requests read per tick", 2 requester points per tick), one
logistic network with an automatic block after the other: phase 1 reads the points (`filters`, one `get_item_count` per
filter, `targeted_items_deliver` only for a point with open demand), phase 2 works out each requested key (one
`get_item_count` of the logistic network; what the ME-owned chests hold is read once per pass, one `get_contents` per owned
chest), phase 3 decides in one tick. The point list (`requester_points`) is kept in `storage` and taken again after 600 ticks
or when a requester is built.

**Measured on the maintainer's save** (SpaceAge_first-try, Nauvis; issue #537): 355 requester points, a full read 7–12 ms,
20–35 µs per point. The cost estimated in the issue for 2 points per tick: 0.05–0.07 ms per tick.

**Bench scene** (`bench --logistic N --requesters M`, issue #537): M requester chests beside the roboports, each asking for
10 of an item the logistic network holds (covered), 50 of a raw item of the ME scene (unmet, ME has it) and 100 000 of another
item of the logistic network (unmet, ME lacks it: the ME Logistic Storage Bus of the scene shows the base's chests, which the
automatic mode leaves out). The scene has no robots, so the demand stays and every pass offers the same stock. The 16
interfaces of #531 are built in Automatic mode (the first leads).

`bench --sizes 1000 --logistic 1000 --requesters 400 --profile 1000 --exclusive` (each function's own time):

| function | per call | calls per tick | per tick |
|---|---|---|---|
| `scan_point` (3 filters with open demand, the deliveries read) | 21.0 µs | 1.92 | 0.040 ms |
| `demand_step` (the step, without the parts listed) | 8.9 µs | 1 | 0.009 ms |
| `scan_key` (one key) | 3.1 µs | 0.30 | 0.001 ms |
| `decide` (once per pass, 16 blocks) | 682 µs | 0.005 | 0.003 ms |
| `auto_request` (the asker's visit) | 7.7 µs | 0.23 | 0.002 ms |

`scan_key` first cost 99 µs per key: it counted the 48 owned chests one by one for every key; they are now read once per
pass (`L.owned_contents`). `decide` first cost 850 µs: every key asked all 16 blocks' networks; now each ME network is asked
once per key and blocks are sorted only for a key some network has.

`bench --check origin/main --sizes 1000,5000 --logistic 1000 --requesters 400` (three rounds in turns; the reference has no
automatic mode: its 400 requesters cost nothing):

| | origin/main (#532) | #537 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.424 / 2.16 | 0.482 / 2.25 (noise ±0.021 / ±0.09) |
| 1000: gc avg (ms) | 0.0386 | 0.0440 |
| 1000: Lua alloc KB per tick | 27.56 | 33.59 |
| 5000: script avg / p99 (ms) | 1.015 / 2.91 | 1.084 / 2.98 (noise ±0.020 / ±0.08) |
| 5000: Lua alloc KB per tick | 35.93 | 41.95 |

The check reports these five numbers as regressions: they are the scan's cost, **+0.058 to +0.069 ms per tick**, in the
range the issue estimated (0.05–0.07 ms), and about 3 KB per point read (the tables the engine returns: `filters`,
`targeted_items_deliver`, `position`). Throughput, latencies and the service of every other kind of block are identical. A
base without an automatic block pays nothing (`demand_step` returns after one cached lookup); fewer points per tick (the
setting) lower the cost and lengthen a pass.

## What construction needs, for the automatic mode (issue #538)

`scripts/fork-me-logistic-construction.lua`: entity and tile ghosts, entities marked for upgrade and item request proxies in
a logistic network with an automatic block are records in `storage` (the maintainer's choice: a joining peer must see what
the server counted), added by the build events and `on_marked_for_upgrade`, removed by `on_object_destroyed` and
`on_cancelled_upgrade`. The interface's pass adds the tally of its logistic network to the points' demand (one `pairs` over
the keys at the end of phase 1).

**Measured on the maintainer's save** (SpaceAge_first-try, Nauvis, a copy): 1048 logistic cells; searching each cell's
construction square for ghosts, proxies and upgrades costs 132 µs per cell (138 ms for all of them, about what one count
over the surface cost: 102 ms). So the safety net goes at 10 cells per second (map setting), one quarter of a square per
step: about 0.013–0.04 ms per tick, a full round in about 100 s on Nauvis.

**Bench** (`bench --ghosts N`, new): after the build burst (and after the allocation meter's ticks) N wall ghosts are pasted in
one tick in the logistic network of `--logistic` (with `raise_built`, as a paste raises `on_built_entity` per ghost) and
removed in one tick 60 ticks later. The first version pasted during the allocation meter's ticks when the latency probes
ended early; the meter then counted the rescan of the pasted ghosts (+3.35 KB per tick).

`bench --sizes 1000 --logistic 1000 --requesters 400 --ghosts 5000` (three runs each, median):

| | origin/main (#537) | #538 |
|---|---|---|
| paste of 5000 ghosts: the loop (engine and every handler) | 106.0 ms | 167.6 ms |
| removal of 5000 ghosts: the tick, whole (on_object_destroyed) | 6.5 ms | 18.2 ms |

So a ghost costs about 12 µs in the paste tick and 2.3 µs when it goes. Profile of the paste (`--profile 1000 --exclusive`,
own time per function, the instrumented copy adds about 0.6 µs per wrapped call): `needs_of` 3.7 µs (the item of the
ghost's prototype, cached per name; its quality; its `item_requests`), `lid_of` 3.4 µs
(`find_logistic_networks_by_construction_area`), `track` 2.7 µs (`register_on_object_destroyed`), `put` 1.8 µs, `drop`
0.3 µs.

The safety net: the first version searched a whole square at once and every recorded ghost again (110 ghosts in a square: a
rescan of 185 KB and about 1 ms). Now a recorded ghost is left as it is (what it needs does not change; a proxy's needs are
taken again), upgrades are searched only in a network's first round (`order_upgrade` raises its event whoever calls it), and a
square is searched in four steps: 58.7 µs per quarter in the first round (both searches), 0.039 ms per tick at 10 cells per
second.

`bench --check origin/main --sizes 1000,5000 --logistic 1000 --requesters 400 --ghosts 5000` (three rounds in turns; the
measured window is the first rescan round):

| | origin/main (#537) | #538 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.498 / 2.38 | 0.544 / 2.40 (noise ±0.038 / ±0.15) |
| 1000: Lua alloc KB per tick | 33.59 | 34.70 |
| 5000: script avg / p99 (ms) | 1.118 / 3.11 | 1.103 / 3.01 (noise ±0.050 / ±0.16) |
| 5000: load, first tick (ms) | 5.9 | 7.1 (noise ±0.6) |

The check reports two numbers: the average at 1000 (+0.047 ms; the first round of the working copy was 0.575 ms, the other
two +0.023 and +0.046 ms: the rescan's 0.039 ms per tick) and the first tick after the load at 5000 (+1.2 ms, once). The 99th
percentile, which the whole squares had moved by +0.155 ms at 1000, is within the noise now; throughput and latencies are
identical.

## Crafting jobs hand out their product as it arrives (issue #602)

A job's requested item goes on from its pool at every job step (`M.hand_out`: one read of the pool when nothing came; when
something did, a walk over the job's steps for what later runs still take of it, then the Crafting Card's block or one
`N.insert` into the network) instead of in one flush when the job ends. The work is the same items stored in more, smaller
inserts.

`bench --check origin/main` (three rounds in turns; size 1000 seven rounds), measured while nothing else ran on the machine:

| | origin/main | #602 |
|---|---|---|
| 100: script avg / p99 (ms) | 0.247 / 2.11 | 0.237 / 2.05 (noise ±0.008 / ±0.07) |
| 1000: script avg / p99 (ms) | 0.423 / 2.30 | 0.432 / 2.38 (noise ±0.025 / ±0.19) |
| 1000: ticks over 5 ms | 2 | 3 (noise ±2) |
| 5000: script avg / p99 (ms) | 1.110 / 3.34 | 1.106 / 3.28 (noise ±0.015 / ±0.06) |
| provider crafts per second (100 / 1000 / 5000) | 2.5 / 15.78 / 329.5 | the same |
| Lua alloc KB per tick (100 / 1000 / 5000) | 28.84 / 41.61 / 61.81 | 28.83 / 41.61 / 61.83 |

Throughput, latencies and the crafts are identical; no number is worse than the noise. A first check, run while the game itself
was running on the same machine, had rounds between 0.48 and 0.88 ms at 1000 for both versions and once flagged "ticks over
5 ms" (34 against 51); the quiet seven-round run above shows 2 against 3.

## The ME Terminal's sorts by mod and by tier, rows kept at 0 (issue #602)

- **Tiers** (`scripts/fork-me-sortkeys.lua`): made once when the prototypes can have changed (`on_init`,
  `on_configuration_changed`) and kept in `storage.fork_me_tiers`, so a sort by tier reads a table (the first one in the
  runtime test: 0.09 ms). Making them reads every recipe and technology: about 0.9 s with Gregtorio (29 705 recipes, 701
  technologies; the vanilla game with Space Age far less), paid while the game loads after a mod change. Measured on the way
  (`helpers.create_profiler` in the runtime test with Gregtorio): a walk of `prototypes.recipe` costs about 2.4 µs per entry
  (70 ms for all), `r.products` about 9 to 18 µs per recipe, the effects of one technology about 110 µs (78 ms for all). The
  engine's filters are fast to call (`get_recipe_filtered` with `has-product-item`: 0.07 ms for one item, 0.13 ms for 300;
  `get_technology_filtered` with `unlocks-recipe`: 6 µs) but slow to walk: their result tables cost about 190 µs per entry
  (52 ms for the 279 recipes of 300 items), so a lookup per item through them took 0.23 s for 5 items and 5.9 s for 300 more,
  and a tier per item at the first sort was not an option. Mods are looked up per item at the first sort by mod
  (`prototypes.get_history`), outside storage.
- **Rows kept at 0**: a refresh of the storage grid compares the keys it showed with the network's items (at most 400 lookups)
  and copies the kept list only when a row is kept at 0.

## The wireless refill (issue #603)

A queue of its own (tag `wireless_refill`, `/me-stats`), one record per player who wears the ME Wireless Module. A save
without such a player has no records and the queue costs one table read per tick.

**Bench** (`bench --refill N`, new): an ME Wireless Access Point on the first part's spine and N characters without players
around it, each in modular armour with the module and ten logistic requests (five raw items of the scene, 50 each, which the
network has; five items it never holds); every 300 ticks (a sample tick, outside the timing) the requested items of every
character go into its trash slots, so every visit stores and refills. A version without the refill (a `--check` reference)
gets the same characters, which then do nothing. The characters' inventories count in the conservation check.

Profile (`bench --sizes 100 --refill 100 --profile 100 --exclusive`, one run): 1.06 visits per tick (the floor of one is not
what limits them: 100 players at 120 ticks idle and 30 ticks after a move), a visit's own time 330 µs in the first version,
which read the inventory and the controllers' spare energy for each request. Read once per visit (`get_contents`, the hand,
the energy as a budget of items), it is 169 µs: by sections (`helpers.create_profiler` over 7000 visits) about 36 µs for
the checks (personal logistics, the module, the link, the network, the access point's range), 47 µs for the requester
point's compiled filters, 59 µs for the requests (half of it `N.extract`) and 46 µs for the trash (mostly `N.insert_partial`,
21 µs per stack: the items stored). A visit that finds nothing to do costs about 100 µs. A cache of the compiled filters
was left out: switching a section on or off changes them without `on_entity_logistic_slot_changed`.

`bench --check origin/main` (the scenes without characters, three rounds in turns; other harness runs shared the machine,
so the noise is wide): no regression; script avg 0.496 / 0.929 / 1.21 ms (origin/main) against 0.473 / 1.014 / 1.209 ms at
100 / 1000 / 5000, Lua alloc KB per tick identical (28.84 / 41.61 / 61.81).

`bench --check origin/main --sizes 100,1000 --refill 100` (100 characters, the cost of the feature against a version that
does nothing for them):

| | origin/main | #603 |
|---|---|---|
| 100: script avg / p99 (ms) | 0.297 / 2.42 | 0.688 / 3.83 (noise ±0.11 / ±0.84; rounds 0.49 to 0.70) |
| 1000: script avg / p99 (ms) | 0.482 / 2.83 | 0.629 / 2.74 (rounds 0.62, 0.63 and one of 1.42) |
| Lua alloc KB per tick (100 / 1000) | 28.84 / 41.60 | 36.90 / 50.08 |
| items/s, provider crafts/s | 3326, 2.5 / 33 230, 15.78 | the same |

The check reports the script average at 100 and the allocation at both sizes: the refill's work, about 0.15 ms and 8 KB
(the compiled filters and the inventory contents the engine hands over) per tick for 100 players with ten requests each,
whose items are used up every five seconds. One player costs about a hundredth of it.

## Fluid rows count the side's segment (issue #626)

A side tied to a fluid row reads its segment's fluid (`has_fluid_segment`, `get_fluid_segment_fluid`: two engine calls
more per visit of such a side) and fills it only up to the row's amount; a surplus goes back. `bench --check origin/main
--sizes 1000,5000` (three rounds in turns):

| | origin/main | #626 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.396 / 2.19 | 0.397 / 2.17 |
| 5000: script avg / p99 (ms) | 1.077 / 3.21 | 1.031 / 3.09 |
| Lua alloc KB per tick (1000 / 5000) | 41.61 / 61.83 | 41.71 / 61.79 |
| items/s (1000 / 5000) | 33 230 / 165 700 | 33 270 / 165 100 |
| fluid/s (1000 / 5000) | 241 000 / 1 200 000 | 205 800 / 1 004 000 |

The check fails on fluid/s, as it should: the bench's `iface_fout` endpoints are interface sides piped straight into an
empty storage tank of 25 000 with no consumer. Before, a row of 5000 kept going until the side's own tank held 5000, so
each of them took 30 000 (the bug); now it takes 5000. The drop, about 35 000 per second at 1000 over the 60 s window
(2.1 million; the scene has 100 such sinks, up to 25 000 more each) and five times that at 5000, is that over-fill. Script time and allocation are
within the noise.

## ME P2P tunnels for pattern providers (issue #629)

A provider's rescan now also reads the machines its input tunnels reach. What it costs:

* Which outputs of a frequency carry (in the input's network, of its kind) is derived when a tunnel is built, removed, turned
  or bound, or the ME graph changes (`resolved` in `scripts/fork-me-p2p.lua`), never per visit. The input tunnels that face a
  provider are found by one table lookup of its tile (`facing`); a provider without tunnels pays that lookup and nothing else.
* The machine an output faces is kept in its record and looked for again only when it is gone or the tunnel turned, as a bus
  keeps its target. A neighbour is still found by `find_entities_filtered` at every rescan.
* A provider that reaches machines through tunnels takes one more slot of the round robin rescan per started 4 of them
  (`EXT.rescan_debt`, `storage.fork_ae2.pdebt`): one provider with 64 machines is rescanned every 34 ticks, as often per
  machine as 16 providers with 4 neighbours each (every 32 ticks).

`bench --tunnels-only --idle` (new scene `tunnels`: 64 ME Molecular Assemblers making one crafting pattern, two jobs of it,
three runs, median):

| | 1 provider, 64 machines through tunnels | 16 providers, 4 neighbours each |
|---|---|---|
| script avg / p99 / max (ms), jobs running | 0.047 / 0.68 / 1.34 | 0.075 / 0.47 / 0.95 |
| script avg / p99 / max (ms), idle | 0.031 / 0.65 / 1.14 | 0.059 / 0.28 / 0.57 |
| crafts/s | 120 | 120 |

On average the tunnels cost less: an output's machine is kept, a neighbour is looked for at every rescan. The p99 and the
maximum are higher: a rescan of 64 machines happens at once, every 34 ticks, instead of 16 rescans of 4. That rescan takes
about 0.6 ms (about 10 µs a machine, the same as a neighbour's), with the force's recipe table read once for all of its
views (before: 0.77 ms p99). Both layouts make the same 120 crafts/s: the two jobs' hand-outs per step limit them, not the
providers.

Networks without tunnels: every rescan pays one lookup of the provider's tile and a field per view. `bench --check origin/main
--sizes 1000,5000` (three rounds in turns) passes:

| | origin/main | #629 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.363 / 2.05 | 0.361 / 2.00 |
| 5000: script avg / p99 (ms) | 0.931 / 2.85 | 0.926 / 2.83 |
| Lua alloc KB per tick (1000 / 5000) | 41.71 / 61.79 | 41.71 / 61.79 |
| items/s, provider crafts/s (5000) | 165 100, 329.5 | 165 100, 329.5 |

## The blocks take circuit wires themselves (issue #628)

The ME Import, Export and Storage Bus and the ME Pattern Provider are display panels, the ME Interface a container with a
circuit connector; the hidden connector of issue #412 is gone. A block without a condition, pulse mode, rows from the
circuit or a circuit lock still has no record in the check list and costs nothing per tick, wired or not; a listed block's
check reads its own wires (`get_signal` on red and green, `get_circuit_network` for the wire check) instead of a lamp's
control behavior. The build handler asks one table more (`scripts/fork-me-wired.lua`: is it an old block or its ghost) and
the connector module looks for an old connector's ghost waiting at the block's place only while one waits.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns; the scenes have no condition):

| | origin/main | #628 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.368 / 2.05 | 0.368 / 2.07 |
| 5000: script avg / p99 (ms) | 0.959 / 2.93 | 0.969 / 2.99 (rounds 0.965, 1.016, 0.969) |
| Lua alloc KB per tick (1000 / 5000) | 41.71 / 61.79 | 41.71 / 61.79 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |
| burst build / remove ms (1000) | 82.3 / 79.2 | 86.5 / 81.2 |
| burst build / remove ms (5000) | 89.9 / 84.7 | 95.5 / 79.0 |
| load first tick ms (1000 / 5000) | 3.24 / 6.71 | 3.27 / 7.31 |

No regression beyond the noise; the build burst is about 5 % slower in both sizes (within the noise of the check, ±3 to 4
ms): the engine builds a display panel with its wire connectors where it built a simple entity. `bench --sizes 5000 --idle
--runs 3` of each (one after the other): the idle 5000 scene 0.361 ms (origin/main) against 0.347 ms, p99 1.07 against
1.05, the same.

A save of 0.5.11 is converted once at its first load (every bus and provider built anew and its state moved, the old
connectors handed over, in on_configuration_changed); how long that takes for a large save was not measured.

## ME P2P tunnels on their own (issue #633)

An input tunnel that is no output is a unit of a queue of its own (`p2p`, budget "ME P2P Tunnel visits per tick", at least 2,
at most 8). A visit reads its hidden chest or tank and hands what it holds to the entities the outputs face (kept in the
output's record like a bus's target); one that moved all the bus speed allowed comes back after 10 ticks, one that moved
some after 20, an empty or blocked one is probed at an interval doubling from 30 ticks up to the idle limit.

`bench --carry-only` (new scene `carry`: 40 item lines, a bulk inserter from an infinity chest into the input and four steel
chests as sinks, and 20 fluid lines, an infinity pipe of water into the input and four draining infinity pipes; carried by
the tunnels, or by an import bus and four export buses on a drive):

| | ME P2P tunnels on their own | import bus + 4 export buses |
|---|---|---|
| script avg / p99 / max (ms) | 0.090 / 0.32 / 0.76 | 0.594 / 1.34 / 2.25 |
| items into the sinks per second | 1201 | 1202 |
| visits per tick | p2p 2.10, probes 0.27 | (the io queue) |

One run on a quiet machine. The three-run median, taken while the game itself ran on the same machine, has every number about
three times as high and the same order (0.27 against 1.64 ms avg). The bulk inserters limit both ways to the same item rate;
the fluid is not counted (the sinks drain it). A tunnel visit hands a whole chest or tank over in one go and keeps no stock, a
bus pair moves each item into the network's cells and out again.

`bench --check origin/main --sizes 1000,5000` (the provider's neighbour search and `T.is_me` read one name more; the game ran
on the machine too, so the noise is wide): passes, nothing worse (script avg 1.18 / 0.78 ms at 1000, 3.02 / 3.08 at 5000;
items/s, fluid/s, provider crafts/s and the allocation per tick equal).

## The logistic network condition and the circuit panel (issue #639)

A block connected to the logistic network is one more block in the connector's check list of issue #412 (16 checks per tick,
each block at most every 10 ticks; no tick handler of its own). Its check reads its logistic network's count of the condition's
item (`LuaLogisticNetwork.get_item_count`, with an ItemWithQualityID made once per signal and kept outside `storage`) besides the
circuit condition; the network itself is looked up (`find_logistic_network_by_position`) at most every 300 ticks per block and
kept in the block's record (`lnet`, `lnext`: the save/load check of `devcheck runtime` sees the same checks), at once when it
became invalid. A block without any condition or circuit mode still has no record and costs nothing. The panel is built and
refreshed with the window (once a second, while it is open).

Measured per call on this machine (10 000 calls, headless): `find_logistic_network_by_position` 0.86 µs, `get_item_count` 0.41
µs with a kept id and 0.81 µs with a new table, `get_circuit_network` on both wires 0.70 µs.

`bench --check origin/main --sizes 1000,5000` (the scenes have no condition; three rounds in turns):

| | origin/main | #639 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.371 / 2.08 | 0.370 / 2.05 |
| 5000: script avg / p99 (ms) | 0.933 / 2.83 | 0.927 / 2.85 |
| Lua alloc KB per tick (1000 / 5000) | 41.71 / 61.79 | 41.71 / 61.79 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |
| burst build / remove ms (5000) | 94.2 / 78.0 | 96.2 / 78.0 |

`regressions beyond the noise: 0` (the first tick after the load at 5000, 6.7 against 14.6 ms, is within its noise of ±4 ms).

`bench --check origin/main --sizes 1000,5000 --conditions` (new variant: every import and export bus of the scene, 600 at 1000
and about 3000 at 5000, gets a circuit condition without a wire and, in #639, a logistic condition that holds, "iron plate >= 0",
in the logistic area of unpowered roboports without collision on the buses' tiles, which both versions get; so origin/main
checks the circuit condition of the same list and the difference is the logistic part):

| | origin/main | #639, first version | #639 |
|---|---|---|---|
| 1000: script avg / p99 (ms) | 0.467 / 2.30 | 0.511 / 2.23 (alloc 52.5) | 0.518 / 2.35 |
| 5000: script avg / p99 (ms) | 1.110 / 3.27 | 1.175 / 3.15 (alloc 77.9) | 1.192 / 3.34 |
| Lua alloc KB per tick (1000 / 5000) | 44.47 / 64.54 | 52.50 / 77.92 | 46.73 / 68.59 |
| gc avg ms (1000 / 5000) | 0.042 / 0.061 | 0.048 / 0.058 | 0.042 / 0.063 |
| items/s, fluid/s | 33 270, 205 800 / 165 100, 1 004 000 | the same | the same |

(The origin/main column is of the last run; its script avg was 0.427 and 1.048 ms in the run of the first version, the machine's
noise between runs.) The first version made a table for `get_item_count`, read `prototypes.item` per check and looked the
network up every 120 ticks: 8 to 13 KB more allocation per tick. With the kept ids and the 300 ticks the cost of a check with
both conditions is about 3 to 5 µs more than one with the circuit condition alone: 0.05 ms per tick at 1000 and 0.08 ms at 5000
while every bus has both conditions (the 16 checks per tick are the cost's limit, whatever the number of blocks), 2 to 4 KB of
allocation per tick, the GC the same, the throughput identical. `bench --check` reports these as regressions: they are the price
of the feature where it is used on every bus, not a cost of the scenes without it.

## The status line follows a switch of the condition (issue #664)

The I/O module's off setter (`N.off_setters.io`, called by the connector's checks of issue #412 every time a block is
checked) wakes the block when its off state changes: `Sched.wake` on its own queue, so its next visit (the next tick, through
the queue's budget) writes the status line. Before, an interface or bus with nothing to do was only probed, and a probe never
looks at the condition, so its line kept "Working." after a switch-off. A block whose condition does not change costs what it
cost before (one comparison in the setter); a switch costs one visit of the block, which then parks (off) or works (on).

`bench --check origin/main --sizes 1000,5000` (the scenes have no condition; three rounds in turns):

| | origin/main | #664 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.382 / 2.12 | 0.385 / 2.11 |
| 5000: script avg / p99 (ms) | 1.000 / 3.04 | 0.997 / 2.96 |
| Lua alloc KB per tick (1000 / 5000) | 41.71 / 61.79 | 41.70 / 61.79 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |

`bench --check origin/main --sizes 1000,5000 --conditions` (every import and export bus with a condition that holds; no switch):

| | origin/main | #664 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.480 / 2.19 | 0.485 / 2.23 |
| 5000: script avg / p99 (ms) | 1.123 / 3.12 | 1.147 / 3.26 |
| Lua alloc KB per tick (1000 / 5000) | 46.73 / 68.59 | 46.73 / 68.59 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |

Both: `regressions beyond the noise: 0`. The 5000 working copy of the second run has one slow round (1.211 ms against 1.106 and
1.147; the allocation and the visits are identical), within the noise the check measures.

## Removed circuit interfaces and maintainers leave their queues at once (issue #660)

A removed ME Circuit Interface or ME Level Maintainer was dropped only when its queue came to it (`visit_circuit` /
`visit_maintainer` find the entity invalid): until then it held its place, and for the circuit interfaces that place is one of
the "updates per second" (10) of the whole map. The mining and destroy paths now call `fork-me-circuit.lua` `M.on_removed`, which
drops the record and its queue entry (`Sched.forget`; what the lists still hold of it is a stale entry that `Sched.run` passes
over without counting it against the budget). The runtime map holds 13 to 14 circuit interfaces, more than the budget visits
in their 60-tick interval, so each comes round once per 1.3 to 1.4 s; its circuit test now derives its wait from that (two rounds
and an interval: 216 ticks at 13), and the 8 maintainers and circuit interfaces that the copy-paste test builds and removes in
one tick (before: they stayed, 14 -> 22 circuit interfaces) no longer delay it.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns; the build burst removes 1000 buses and interfaces, no
circuit interface or maintainer, so the numbers measure that the removal paths cost nothing more):

| | origin/main | #660 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.383 / 2.08 | 0.374 / 2.07 |
| 5000: script avg / p99 (ms) | 0.972 / 2.96 | 1.017 / 2.99 |
| Lua alloc KB per tick (1000 / 5000) | 41.70 / 61.79 | 41.71 / 61.79 |
| burst build / remove ms (5000) | 98.0 / 85.9 | 94.7 / 87.5 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |

`regressions beyond the noise: 0` (the 5000 script average differs within its spread of ±0.05 to ±0.08 ms).

## The shape of ME Cable from blueprints and of cable ghosts (issue #670)

A cable ghost now takes the shape it will have when built, and the cables under a paste take their shape from the graph again
(`scripts/fork-me-cableshape.lua`). The costs:

* **A ghost made** (a paste raises one on_built_entity per ghost): the ghost is recorded (its tile box, kind, direction, the
  shape last set; `script.register_on_object_destroyed`) in `storage.fork_me_cableshape.g`, put into a lookup by tile (`IDX`,
  derived, built again on the first use after a load) and queued. On the next tick the queue is shaped, at most 1000 ghosts a
  tick: one `find_entities_filtered` for built members per chunk of the batch (not per ghost: the first version searched per
  ghost, members and ghosts together, and cost 380 ms for the paste below), the ghost neighbours from the lookup. Ghosts of the
  batch get no arm from their neighbours of the batch (they compute their whole shape), and the shape is written only when it
  changes (the last value is kept in the record).
* **A ghost gone** (on_object_destroyed, end of the tick or the next): out of the lookup; the live cable ghosts next to it (the
  lookup; a gone one is skipped, its own event comes) take the arm toward its box, searched for members only when there is one.
* **A member that joins or leaves the graph** (`N.ghost_hook` from add_node and remove_node_graph): nothing while its surface
  has no ME ghost (one table read); else the lookup of the tiles around it, no search.
* **A paste** (on_pre_build): the area its cables land on is noted; on the next tick the built cables and cable ghosts there
  take their shape again (one search each).

**Bench** (`bench --cable-ghosts N`, new): after the build burst N ME Cable ghosts in a square (every ghost has up to four
ghost neighbours) are pasted in one tick (raise_built, as a paste raises on_built_entity per ghost), removed in one tick
(`destroy`, as undo removes them; the removal's on_object_destroyed is in the tick's whole update), pasted again and built in one
tick (revive with raise_revive, as robots build: robots spread this over many ticks). `bench --sizes 1000 --runs 1
--cable-ghosts 5000`, origin/main four runs, the working copy two (the final version), in turns:

| ms (5000 cable ghosts) | origin/main | #670 |
|---|---|---|
| paste: tick script | 112 to 117 | 162 to 168 |
| the tick after the paste (the first 1000 shaped) | 1.4 | 16 to 18 |
| remove: tick script / whole update | 4.4 / 5.5 | 5.8 / 49 |
| build: tick script / whole update | 264 to 280 / 265 to 281 | 361 to 374 / 404 to 418 |

So a 5000-cable paste costs about 50 ms more in its own tick (10 us per ghost: the record) and then about 17 ms on each of the
five ticks after it; the maintainer's whole base has 1767 cables. Without ghosts nothing changes:

`bench --check origin/main` (sizes 100, 1000, 5000, three rounds in turns):

| | origin/main | #670 |
|---|---|---|
| 1000: script avg / p99 (ms) | 0.385 / 2.12 | 0.386 / 2.13 |
| 5000: script avg / p99 (ms) | 1.006 / 3.03 | 1.010 / 3.00 |
| Lua alloc KB per tick (1000 / 5000) | 41.71 / 61.79 | 41.71 / 61.79 |
| burst build / remove ms (5000) | 97.7 / 84.6 | 97.6 / 85.2 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |

`regressions beyond the noise: 0`.

## Turned cable blueprints over ME Cable (issue #673)

**What changed:** a new module, scripts/fork-me-cableturn.lua. While a player holds a blueprint with cable, one
`find_entities_filtered` over the cables within 128 tiles and a direction write for each one that differs: when the
blueprint comes into the cursor, on every rotate or flip key, and after the player moved 32 tiles. Nothing per tick and nothing
for players without such a blueprint (the position event returns at once). `on_player_setup_blueprint` reads and, only when a
cable is stored turned, writes the new blueprint's entities once.

**Measured** (the remote `align` on the server of a real-client test, `helpers.create_profiler`): 16 200 cables within the
radius (every second tile of 180 x 180):

| ms per key | #673 |
|---|---|
| all 16 200 turned | 21.9 |
| none to turn (the search only) | 14.9 to 16.7 |

The bench has no players: none of this runs there.

## Turned blueprints over ME blocks whose direction does not show (issue #674)

**What changed:** the same module now takes the drive and the other direction-agnostic blocks, and their ghosts, so one key costs a
search by 37 names (instead of the cable's one) and a second search by ghost name. Still nothing per tick and nothing for a player
without such a blueprint. A paste with crafting blocks or variation screens costs one more search of the noted area
(`scripts/fork-me-cableshape.lua`), and the variations written back on the next tick.

**Measured** (the remote `align` from `on_init`, headless, `helpers.create_profiler`, three runs): 16 200 cables and 1 800 drives within
the radius (every second tile of 180 x 180, a drive on every ninth odd column):

| ms per key | #673 (cable only) | #674 |
|---|---|---|
| all blocks turned | | 29.5 to 36.5 |
| none to turn (the searches only) | 13.6 to 17.0 | 21.0 to 31.7 |

Measured with 36 names, before the Pattern Provider joined the list. A key is a person pressing it, so this stays a cost of a moment, not of the running base; the bench has no players, none of it runs there.

## The network highlighted on hover (issue #699)

**What changed:** a new module, scripts/fork-me-highlight.lua. While a player hovers a member, the cables of its network within
64 x 40 tiles are drawn in grey (render objects for that player). Nothing runs for a player who hovers nothing of the network;
on_tick reads one field of `storage` while no highlight spreads. The bench has no players, so a hover never runs there.

**How it got cheap** (a probe mod from `on_init`, headless, `helpers.create_profiler`, the hovered cable in the middle of each
network). The first version drew one picture per cable (the pipe's visualization of its shape) after a
`find_entities_filtered` over the area:

| ms per hover, first version | line 1000 | comb 5k | comb 20k | grid 10k |
|---|---|---|---|---|
| cables drawn | 129 | 4 181 | 4 345 | 6 000 (the cap) |
| hover | 1.3 | 47 | 86 | 144 |

About 10 us per render object. One line per straight run of cables instead cut the drawing to 0.05 to 0.2 ms, but finding the
cables still cost about 5 us each, as much with a search of the surface as with a walk through the graph (a pass over the
graph's tables alone costs about 0.75 us per member here, a table insert 0.5 us). So the walk is spread over ticks: at most 200
steps a tick (a step is one member visited or one cable followed along a run), drawing as it goes, so no tick pays more than
the budget, whatever the network's size. The comb: a spine with rows of cables on every second tile (half the tiles are
cable); the grid: every tile is cable (the worst case).

| final version, three runs | line 1000 | comb 1k | comb 5k | comb 20k | comb 45k | grid 10k | grid 40k |
|---|---|---|---|---|---|---|---|
| objects drawn | 1 | 26 | 42 | 42 | 42 | 181 | 210 |
| ticks until drawn | 2 | 10 | 41 | 44 | 44 | 118 | 157 |
| ms in the first tick | 0.7 to 1.0 | 0.8 | 1.0 to 1.9 | 0.7 to 1.4 | 1.0 to 1.3 | 1.0 to 1.8 | 1.4 to 1.9 |
| ms per tick after it (mean) | | 0.7 to 0.9 | 1.0 | 1.0 | 1.0 | 1.3 to 1.4 | 1.4 |
| ms to clear | 0.01 | 0.03 | 0.04 | 0.04 | 0.04 to 0.06 | 0.13 to 0.33 | 0.16 to 0.53 |
| ms for a hover kept (same network, near) | 0.01 | 0.02 | 0.02 to 0.04 | 0.02 to 0.04 | 0.02 | 0.02 to 0.03 | 0.02 to 0.03 |

So a hover costs about 1 ms a tick for under a second in a cable layout like the comb (2 to 2.6 s for a screen full of cable),
the same in a network of 5 000 or 45 000 members. A highlight that is still spreading starts again only when its own network
changes its members: the graph's global version changes with every build anywhere, and in the runtime test, where other
scenes build at the same time, the grid of 900 cables took 70 ticks with that rule and 20 with the network's own count.

`bench --check v0.6.1` (sizes 100, 1000, 5000, three rounds in turns; the maintainer's game ran on the same machine):

| | v0.6.1 | #699 |
|---|---|---|
| 100: script avg / p99 (ms) | 0.344 / 4.00 | 0.340 / 3.54 |
| 1000: script avg / p99 (ms) | 0.569 / 4.36 | 0.574 / 4.26 |
| 5000: script avg / p99 (ms) | 1.578 / 5.95 | 1.542 / 5.80 |
| Lua alloc KB per tick (100 / 1000 / 5000) | 28.92 / 41.71 / 61.79 | the same |
| burst build / remove ms (5000) | 174.3 / 149.6 | 172.9 / 188 (±98) |
| load first tick ms (100 / 1000 / 5000) | 2.05 / 6.65 / 11.41 | 4.13 / 6.02 / 10.30 |
| items/s, fluid/s (5000) | 165 100, 1 004 000 | the same |

That run found one regression beyond the noise, the first tick after the load at size 100 (2.05 -> 4.13 ms, noise 1.81). The
module does nothing on load and nothing in a tick while no highlight spreads (one read of `storage`), and the same number
was lower at 1000 and 5000. `bench --check v0.6.1 --sizes 100 --runs 6` again: 2.15 ±1.03 -> 2.49 ±2.07 ms, script avg 0.270 ->
0.288 ms (±0.07 / ±0.11), `regressions beyond the noise: 0`.

## Space Exploration: many surfaces and a moved ship (issue #708)

Measured first, then decided (the maintainer's order). Machine as above (i7-8700K), Factorio 2.1.24, Space Exploration
0.7.64 with its dependencies (Space Age off, quality on), three runs each, 3600 ticks; `bench --with-mod space-exploration`.

### Does the scheduler walk the surfaces?

By the code: no. Every `pairs(game.surfaces)` of `scripts/` is in `on_configuration_changed`, in a migration, or in the
graph's rebuild and its scan for marked members (`M.rebuild`, `M.keep_graph`, `M.scan_decon`: `on_init` and
`on_configuration_changed`). Nothing in `on_tick` or `on_nth_tick` names a surface: the blocks are visited from their
queues, the 60 tick step walks the networks, the ME Chests and 200 members of the sweep.

By the numbers (script time per tick, ms; the scene "me" at 5000 buses and interfaces, 20 000 members; "idle": nothing to
move; "noent": the same scene without its ME entities, i.e. the other mods' scripts):

| | busy avg | busy p99 | idle avg | idle p99 | noent avg |
|---|---|---|---|---|---|
| vanilla (Space Age, quality) | 0.930 | 2.86 | 0.345 | 1.03 | 0.008 |
| vanilla, 50 outposts on 50 more surfaces | 0.989 | 3.71 | 0.388 | 2.08 | |
| Space Exploration | 1.401 | 13.2 | 0.370 | 1.11 | 0.025 |
| Space Exploration, 20 outposts | 1.327 | 12.9 | 0.425 | 1.46 | |
| Space Exploration, 50 outposts | 1.376 | 13.0 | 0.419 | 2.13 | |

An outpost (`--outposts K`) is a surface of its own with an ME Quantum Bridge, eight cables, an ME Interface and an ME
Storage Bus on a chest, joined to the scene's network by its bridge; with 50 of them one network spans 51 surfaces (52
with Nauvis, plus Space Exploration's own) and has 550 members more. 50 outposts cost 0.04 to 0.06 ms a tick, which is what
their 100 interfaces and storage buses cost on one surface (about 0.8 us per block and tick, the idle scene's rate:
0.345 ms for 20 000 members with 5000 buses and interfaces). 20 and 50 outposts differ by less than the runs do. So the
cost follows the blocks, not the surfaces.

Space Exploration itself costs 0.025 ms a tick in this scene ("noent"); the idle ME scene costs the same with it and
without it (0.345 and 0.370 less its 0.017 more).

### The busy scene with Space Exploration: the Circuit Interface, not the surfaces

The busy scene is 0.47 ms a tick dearer with Space Exploration, with 120 ticks above 5 ms in the window (one every 30
ticks, 12 to 17 ms; vanilla: 7 ticks). The profile (`--profile 1000 --with-mod space-exploration`) names it:

| | ms/tick | calls/tick | us/call |
|---|---|---|---|
| `circuit.visit_circuit` | 0.462 | 0.17 | 2773 |
| `circuit.circuit_step` | 0.306 | 0.15 | 2040 |
| `circuit.network_signals` | 0.154 | 0.02 | 9225 |

The scene stores every item of the game in its drives, and with Space Exploration that is 2900 item types (855 in the
vanilla profile above, where `circuit.visit_circuit` costs 0.94 ms a call). An ME Circuit Interface without a filter writes
the 1000 largest of them as signals, 10 updates a second across all interfaces (the map setting), and its cost grows with
the item types of the network. That is the known cost of an unfiltered Circuit Interface (the sections above), three
times as high in a game with three times the items. It has nothing to do with surfaces; a follow-up issue asks for a
cheaper unfiltered update. Everything else of the profile is as in vanilla.

**Issue #721, the first step.** Two sorts are gone from that path. `network_signals` sorted the order strings of all
signals at every list (2900 strings, a string comparison each); it now keeps the rank of every order string seen so far
(a memo per load, sorted again only when a new one appears) and lays the signals out by rank. `view` picked the 1000
largest of an unfiltered interface by sorting one formatted string per signal; it now sorts the plain amounts, takes the
amount of the last one that fits and keeps the list's order for ties. (The old key was `1e16 - amount` as text; doubles
step by 2 up there, so two amounts one apart could swap places at the cut. The new pick is exact.) The same scene
(`bench --sizes 1000 --runs 1 --ticks 1200 --profile 1000 --exclusive --with-mod space-exploration`, own time per
function):

| | before | after |
|---|---|---|
| script, ms/tick (unprofiled run) | 0.749 | 0.612 |
| p99 of a tick, ms | 12.50 | 7.02 |
| `circuit.circuit_step`, us/call | 2066 | 1397 |
| `circuit.network_signals`, us/call | 8424 | 6426 |

**The second step: the kept list.** What was left was the walk over every key of the network once a second (a table
per signal, 6.4 ms with 2900 types). It is gone as well: the network notes every key whose amount moved (`net.ckeys`,
one table write in `moved_key`, only while a circuit interface's list exists; a cell that comes or goes drops the note
and the list is made from scratch once). A due list is the last one with those keys counted again
(`kept_list` in `scripts/fork-me-circuit.lua`): per signal the amounts of its keys (an item with tags and a fluid at
several temperatures are one signal), changed in place; a new version only when an amount that is written changed; the
layout by rank only when a signal came or went. The cost follows the keys that moved, not the keys of the network.

The same scene, three runs each on the same machine (`bench --sizes 1000 --runs 3 --ticks 1200 --with-mod
space-exploration`; the runs scatter, the first of a series is often slow):

| script, ms/tick avg / p99 / max | run 1 | run 2 | run 3 |
|---|---|---|---|
| before (the first step) | 1.280 / 15.69 / 29.51 | 0.736 / 7.94 / 22.80 | 0.739 / 7.92 / 21.09 |
| the kept list | 0.599 / 7.56 / 8.78 | 0.526 / 6.90 / 7.78 | 0.620 / 7.47 / 10.09 |

The median goes from 0.74 to 0.60 ms a tick and the worst tick from 21 to 9 ms. In the profile `network_signals` no
longer appears in the window (it runs once, for the first list), and `signals_of` with the kept list costs 11 us a call.
What remains per update is the engine's write of the section (1000 slots) and building its 1000 filters.

### A ship moved in one tick

`bench --ship N` (after the build burst): a network of its own of about N ME blocks (a controller, two drives with eight
cells, a 2x2 Crafting CPU, and per row of 32 tiles a cable row with import and storage buses on chests north of it and
ME Interfaces south of it: the burst's mix, a third cable, a third buses, a third interfaces) is moved to another
surface and back the way Space Exploration's `scripts/spaceship-clone.lua` moves a spaceship: `LuaSurface.clone_brush`
over its tiles, then every original destroyed with `raise_destroy`, all in one tick. Then as many steel chests are moved
the same way (the engine's and the other mods' share), then the ship again as a part of the scene's network of 4500
members behind an ME Quantum Bridge.

Why these N: Space Exploration limits a ship by its integrity stress, about 0.78 per floor tile less the walls' credit
(the test ship of `devcheck.py launch`: 540 tiles, stress 419). Without the infinite technology the limit is 3500, a ship
of about 4500 tiles. 250 blocks is a small ship with a terminal, a drive and a few buses; 1000 a freighter whose hold is
an ME network; 4000 the upper bound, nearly every tile of the largest ship an ME block.

ms of the loop, median of three runs (the tick's whole script time is 1 to 2 ms more):

| | 318 blocks | 1032 blocks | 4092 blocks | per block |
|---|---|---|---|---|
| vanilla: launch (clone + removal) | 81 (47 + 34) | 250 (136 + 112) | 992 (534 + 449) | 0.24 ms |
| vanilla: landing | 85 | 277 | 1114 | 0.27 ms |
| vanilla: the same number of steel chests | 21 (17 + 4) | 47 (34 + 12) | 157 (106 + 49) | 0.04 ms |
| vanilla: as a part of a 4500 member network, launch / landing | 85 / 82 | 260 / 253 | 999 / 980 | 0.24 ms |
| Space Exploration: launch (clone + removal) | 103 (60 + 43) | 324 (183 + 137) | 1281 (730 + 541) | 0.31 ms |
| Space Exploration: landing | 103 | 338 | 1407 | 0.33 ms |
| Space Exploration: the same number of steel chests | 32 (24 + 8) | 90 (64 + 26) | 320 (216 + 100) | 0.08 ms |
| Space Exploration: as a part of a 4500 member network | 107 / 107 | 331 / 321 | 1279 / 1289 | 0.31 ms |
| the tick after (the carried job, the wakes) | 3 | 3 | 4 to 5 | |

(The entities moved are a third more than the blocks: the chests of the buses, the power.) The cost is **linear** in the
blocks, 0.24 ms each (0.31 ms with Space Exploration, whose own handlers of the clone and removal events take 0.04 ms an
entity, as the chests show), and the same whether the ship is a network of its own or a part of a large one. The tick
after a move costs 3 to 5 ms (the work `M.after_move` and the woken blocks leave), nothing after that. A move is a hitch
of a third of a second for a 1000 block ship, once at the launch and once at the landing, next to Space Exploration's own
work of that tick.

### Is the split check of every removal a bottleneck?

No. The function profile of the removal of 1032 blocks (`--profile 1000 --ship 1000 --exclusive`): `remove_node_graph`
43 ms of 112 ms (1032 calls, 42 us each, with the split search, the 194 parts it split off and the neighbours' cable
pictures), the modules' `on_removed` 20 ms, the rest the engine's destroy and the event dispatch; of the clone:
`add_node` 43 ms of 136 ms, `io.on_built` 17 ms, `io.ensure_tanks` 8 ms, `storagebus.on_built` 6 ms.

The experiment that decides it: with the split search and the neighbours' cable pictures **switched off** for a moved
block (a hack for the measurement, wrong as code: the parts a move leaves would have to be found in one pass at its end)
the removal of 1032 blocks took 101 to 127 ms in four moves, against 108 to 125 ms with them. The saving is inside the
noise. The split search of issue #38 (lever 5) already costs the size of the smaller part, and a ship's blocks leave in
an order that keeps the parts small. So the splits are **not bundled**: it would add a second way to keep the graph
(parts found late, a network that is wrong until the end of the move) for no measurable gain. The cost of a move is
spread over every module's build and removal handler, 0.1 ms a block each way, the same as the build burst's (199 ms
to build and 99 ms to remove 998 blocks in the same scene).

## Machines fed while they work (issue #752)

Issue #557 tops up a machine that still works, but only for crafting patterns of items. A crafting pattern with a fluid
ingredient (a foundry casting molten metal, a chemical plant) and every processing pattern got their work only when the
machine was idle, at the job's next step. For a fluid recipe that is worse than the 20 ticks of a step: a hand-over is at
most what the machine's fluid box holds (`fluid_batch_limit`), a few crafts' worth, so a fast machine ran dry long before
the next step.

`M.top_up` now also refills the fluid boxes of a crafting lease by their index (as the hand-over fills them, the box
getting the mean temperature of what it holds and what comes) and adds runs to a processing lease whose machine still
works (what it made so far is collected and credited to the step first; the lease remembers all it gave, so its end
counts as before). Every kind of step is stepped early when its machine runs out before the job's next step
(`M.note_early`, before: crafting steps only). The two new kinds keep to the provider's lock: a provider with a lock mode
is not topped up (`lease.prov`). No new periodic work: a top-up is part of the visit of the lease that the job's step
makes anyway, one operation of `job_ops` as before; what grows is the number of early steps of the jobs that need them.

**The scene** (`bench --feed-only`, new): a chain of three steps with nine assembling machines 3 each (three next to each
of three pattern providers) and recipes of a tenth of a second, so a machine makes 12.5 crafts a second: a crafting
pattern with a fluid (10 water into a plate), a crafting pattern of items (a plate into a gear), a processing pattern that
names its recipe (a gear into a stick). One job of 40 000 sticks on a CPU with four 16x accelerators; and each step on
its own (the network then holds its ingredient). The utilisation is the crafts of the window (3600 ticks) over what the
machines' crafting speed makes in that time.

Two turns, the version before (`feat/753-pattern-scale`) and this one alternating, three runs each (the throughput is
the same in every run, it does not depend on the machine's load):

| scene | utilisation before | now | products per second before | now |
|---|---|---|---|---|
| step with a fluid, on its own | 56.5 % | 100.0 % | 63.6 | 112.5 |
| step of items, on its own | 100.0 % | 100.0 % | 112.5 | 112.5 |
| processing step, on its own | 96.0 % | 100.0 % | 108.0 | 112.5 |
| the chain: fluid / items / processing | 56.5 / 56.5 / 56.5 % | 100.0 / 100.0 / 99.9 % | 63.5 | 112.4 |

In the chain the two steps behind the fluid step could never be busier than it fed them (7 of their 9 machines worked);
now all 27 work. The steps behind get their work from the job's pool as the products arrive, so nothing had to change for
"hand out as soon as one run's worth is there": the chain's last step is at 99.9 %.

Script time per tick in ms (average and p99, the median of three runs; first turn / second turn):

| scene | before, average | now, average | before, p99 | now, p99 |
|---|---|---|---|---|
| chain | 0.120 / 0.114 | 0.150 / 0.128 | 1.07 / 1.02 | 1.24 / 0.95 |
| fluid step | 0.114 / 0.099 | 0.124 / 0.103 | 0.82 / 0.76 | 0.65 / 0.47 |
| items step (unchanged path) | 0.097 / 0.079 | 0.083 / 0.096 | 0.46 / 0.30 | 0.34 / 0.43 |
| processing step | 0.083 / 0.077 | 0.082 / 0.092 | 0.47 / 0.44 | 0.36 / 0.42 |

The items step did not change, and its numbers differ by 0.02 ms between the turns: that is the noise of these runs (the
maintainer's game was running on the machine). The chain's average is 0.02 ms higher in both turns, for 77 % more crafts:
0.037 ms of script time per craft before, 0.025 ms now (the average times 60 over the three steps' crafts per second). The
single steps are inside the noise. The job topped its machines up 4261 times in the chain's 3600 ticks (2502 for the
fluid step alone, 873 for a step of items or a processing step), about 1.2 per tick for 27 machines.

`bench --check feat/753-pattern-scale --sizes 1000 --runs 3` (the busy scene, three rounds in turns):

| | before | #752 |
|---|---|---|
| script average / p99 ms | 0.4412 / 2.383 | 0.4379 / 2.335 |
| provider crafts per second | 15.78 | 15.78 |
| Lua alloc KB per tick | 31.97 | 32.03 |
| throughput per kind of endpoint | | identical |

`regressions beyond the noise: 0`. The busy scene's providers have item recipes, which were topped up already; the feed
scene is the one that shows the change.

**The test** (`feeding.lua`): an assembling machine 3 with the fluid recipe and one with the processing pattern, two jobs
of 80 at once: 55 % busy for the fluid machine before, 100 % for both now (14 and 6 top-ups), every count exact at the end
(plates, sticks, 10 water per plate, nothing left in a machine or its fluid box), and a job on a provider with the lock
"until the result is back" ends without a top-up.

## Steps of a job share their machines (issue #769)

`job_step` handed a job's work out in plan order: for each step, hand-overs until the step had no ingredient or no machine
left. A step that shares machines with a later one took all of them, and since issue #557 it keeps them (a lease is topped up
as long as its step has runs). Found in a real game (Task-Ingame #765): eight Space Age foundries with the patterns casting-iron
and casting-copper, four ME Molecular Assemblers with copper-cable and electronic-circuit, one job of 9000 circuits: every
foundry cast iron until all 3000 iron runs were handed out (casting-copper at 0 of 4504 the whole time), and every assembler
made cable (electronic-circuit at 0 of 9000).

Now:

- a visit hands out in **passes**, one hand-over per step and pass, as long as a pass handed something out and operations
  are left; a step that could not hand out once is not asked again in that visit (the search for a machine is the cost);
- the step that found no machine and holds the fewest (`job.starve`) comes first in the next visit, and when another step
  holds two or more machines more than it, among them one it could use, one such lease is not topped up any more
  (`lease.release`), runs out and ends: the waiting step takes the machine and keeps it by its own top-ups. The shares end up
  one apart at most, and every machine stays topped up.

No closure and no table per visit (two scratch tables outside `storage`, marked with a stamp of the visit); the counting of
leases per step runs only in a visit after a step found no machine.

The same game scene after the change: four foundries cast iron and four copper from the first second, the assemblers split
between cable and circuits (2 and 2, 3 and 1 while cable is short), and circuits are handed out from the start (65 of 9000
after ten seconds, 630 after a minute; before: 0 until the 13 500 cable runs were handed out).

`bench --check <the commit before> --sizes 1000 --runs 4` (four rounds in turns):

| | before | #769 |
|---|---|---|
| script average / p99 ms | 0.3822 / 2.032 | 0.3787 / 2.022 |
| provider crafts per second | 15.78 | 15.78 |
| Lua alloc KB per tick | 32.03 | 32.03 |
| throughput per kind of endpoint | | identical |

`regressions beyond the noise: 0`. A first version built a closure per visit: 32.47 KB per tick, and it was taken out.

The feed scene (`bench --feed-only`, three runs): the chain 100.0 / 100.0 / 99.9 % and 112.4 products per second, each step
on its own 100.0 %, 4261 / 2502 / 873 / 873 top-ups, all as before (its three steps have machines of their own, so nothing is
shared there); script average 0.122 ms for the chain (0.116 to 0.133 before). The planner scene and the tunnel scene
(`--tunnels-only --planner`): no conservation problem, 120.0 crafts per second in both tunnel layouts, as before.

**The test** (`fairsteps.lua`): two ME Molecular Assemblers with five Acceleration Cards, the patterns iron stick and gear
(the gear takes two sticks), a job of 96 gears: while stick runs are left, gear runs are handed out (16 at tick 50 of the job,
32 by the time the sticks are all handed out: more than one hand-over, so the gear step holds a machine of its own); the job
ends with 96 gears and nothing left. On the code before, the gear step got no machine before every stick run was handed out.

## Filters of the export and import bus from the circuit (issue #780)

Vanilla's "Set filters" on the ME Export and Import Bus. The rule of the design: **a visit of a bus reads no wire**. The
signals are read by the check queue of the circuit conditions (`fork-me-connector.lua`, issues #412 and #639: 16 blocks per
tick for the whole map, each at most every 10 ticks), and a bus's filters are split anew only when its signals changed:

- a check reads the wires once (`get_signals` of red and green) and compares the item and fluid signals with a positive value
  with the set of the last check (`fset`, `fn`: one table lookup per signal; the filter key of a signal is made once per
  session and kept outside `storage`). The values play no part, so a changing value changes nothing;
- only a change makes the list (sorted in the game's signal order, the rank string of a key made once) and hands it to the I/O
  module (`N.filter_setters.io`), which calls `M.bus_split` once and wakes the bus; the visit then works on `rec.filters` as
  it always did;
- a bus without the mode has no record of the checks and costs nothing; the mode on a bus without a wire costs a check that
  finds no signals and asks for the wires.

Measured on a display panel (Factorio 2.1.24, 10 000 calls): `get_signals` of one signal 1.2 µs and 0.52 KB (the engine's
result: a table per signal), of a wire without signals 0.4 µs; the two `get_circuit_network` calls that tell "no wire" from
"no signal" 0.6 µs and 0.14 KB. The first version asked for the wires at every check; now only when `get_signals` gives
nothing (the allocation went from 10.9 to 8.6 KB per tick in the scene below).

`bench --check origin/main --sizes 1000,5000 --circuit-filters` (new variant: every import and export bus of the scene that has
filters, 270 at 1000 and 1350 at 5000, gets a constant combinator without collision on its tile that sends exactly those
filters and a wire to it, in both versions; the working copy also switches the mode on, so every such bus is in the check
list and exports what it did before; three rounds in turns):

| | origin/main | #780, first version | #780 |
|---|---|---|---|
| 1000: script avg / p99 (ms) | 0.388 / 2.03 | 0.441 / 2.01 (origin/main in that run: 0.349 / 1.94) | 0.460 / 2.12 |
| 5000: script avg / p99 (ms) | 1.016 / 2.96 | 1.128 / 3.13 (origin/main in that run: 0.997 / 2.92) | 1.107 / 3.05 |
| Lua alloc KB per tick (1000 / 5000) | 32.04 / 53.15 | 42.92 / 64.12 | 40.67 / 61.87 |
| gc avg ms (1000 / 5000) | 0.039 / 0.053 | 0.042 / 0.063 | 0.041 / 0.056 |
| items/s (1000 / 5000) | 33 270 / 165 100 | 33 340 / 164 700 | 33 340 / 164 700 |
| fluid/s (1000 / 5000) | 205 800 / 1 004 000 | 205 800 / 1 008 000 | 205 800 / 1 008 000 |

The mode on every filtered bus costs 0.07 to 0.09 ms per tick (first version: 0.09 to 0.13) and 8.6 KB of allocation per tick,
the same at 270 and at 1350 buses: the 16 checks per tick are the limit of the cost, whatever the number of buses; more buses
are checked less often (every 17 ticks at 270, every 84 ticks at 1350, the time a changed signal takes to arrive). The
allocation is the engine's signal tables of 16 reads. The throughput differs by 0.2 to 0.4 % (the filters are the same; the
wake at the first list shifts the visits). `bench --check` reports the script average and the allocation as regressions: they
are the price of the mode where every bus uses it, as with `--conditions` (issue #639).

`bench --check origin/main --sizes 1000,5000` (the scenes without the mode: no bus is in the check list, a visit has no new
code): 5000: 0.970 / 2.91 against 0.967 / 2.90 ms, allocation 53.15 KB and throughput identical. 1000 in three rounds 0.348
against 0.383 ms with one slow round each way, so it was run again with five rounds (`--runs 5`): 0.373 / 2.02 against
0.378 / 2.03 ms, allocation 32.03 KB both, throughput identical, `regressions beyond the noise: 0`.

**The test** (`circuitflt.lua`): the panel's check box through a stand-in player; positive item and fluid signals are the
filters (a negative and a virtual one are none); a changed value makes no new list (the checks' list counter stays); red and
green are added; twelve signals on nine filters apply in the order a vanilla inserter with "Set filters" on the same wire has
its own filters; without a wire and without the mode the bus's own filter works; a blueprint copy, a settings paste and a
clone keep the mode; the import bus takes only what its wire names and nothing while it names nothing; an export bus wired to
an assembling machine that reads its ingredients exports exactly those.

## Parametrised blueprints: the mirror (issue #781)

No tick, no queue, no state: `scripts/fork-me-mirror.lua` works when a blueprint is made (one `get_blueprint_entities` and,
when the blueprint holds a mirrored ME block, one `set_blueprint_entities`) and when an entity is built (`mirror.resolve`
before the build handlers: one table lookup by name for anything that is not a bus, a level emitter or a circuit interface;
for those one `get_control_behavior` and, only when a mirror is there, the read of its records or sections and their
removal). A block in the world never keeps the mirror, so the engine has nothing more to update.

`bench --check <the commit before> --sizes 1000` (three rounds in turns; the build burst builds 1000 ME blocks in one tick,
import and storage buses among them, each through `mirror.resolve`):

| | before | #781 |
|---|---|---|
| script avg / p99 ms | 0.321 / 1.80 | 0.321 / 1.83 |
| burst build / remove ms | 86.1 / 80.6 | 87.2 / 79.6 |
| Lua alloc KB per tick | 32.03 | 32.03 |
| items/s | 33 270 | 33 270 |

`regressions beyond the noise: 0`.

**The test** (`params.lua`): the mirror in the blueprint (a bus's filters as display panel records, a level emitter's row as
an inactive section 2, an advanced emitter's rows 1 and 3 as sections 2 and 4, the circuit interface's filters as slots, none
for a threshold above 32 bits); the game's replacement done by hand on the blueprint (iron plate to gear, 100 to 250), built
as ghosts with the build event (the ghosts' tags resolved, their mirror gone) and built at once: the blocks have the replaced
filters, resources and thresholds, what was not replaced is kept (the other filters, a fluid filter's temperature, the modes),
no block keeps a record with an icon or a second section; nothing replaced gives the settings as they were; a blueprint
without the mirror is built from its tags. Every blueprint round trip of the other tests runs through the mirror too. The
dialog itself was checked in a client (issue #781): ghosts and blocks pasted over got the chosen item and number.

## Buses take evenly from the stacks (N.remove_even)

**Removed again by issue #824** (after 0.7.5): the buses now take from the last slot first, as inserters do, and the map
setting is gone; see "Buses take from the last slot first (issue #824)" at the end. The section stays as the record of
what 0.7.3 to 0.7.5 did.

The ME Import Bus and the ME Storage Bus took an item out of a chest with one `LuaInventory.remove` (or `N.remove_whole`'s
walk from slot 1), which empties the slots one by one from the top left. `N.remove_even` takes it from the stacks in turns:
from the slot cursor of the bus (`rec.even_at`) the next 4 stacks of the key (more when they hold less than the visit
takes), an equal share from each, and the cursor moves behind the last one that gave something. The stacks that go one by
one through `N.insert_partial` (spoiling items, tools, items that can be damaged) start where the last visit stopped
(`rec.even_stack`). The map setting `me-network-bus-take-evenly` (on by default) switches both back to the old removal.

Cost: a removal reads the slots from the cursor up to the fourth stack of the key (on a chest of one item about 4 slots:
`valid_for_read`, name and quality per slot) and writes each stack that gives; a visit that takes all of a key is still one
`remove`, an inventory of one slot (a furnace's output) too. A first version walked all slots of the chest per removal:
`bench --check origin/main --sizes 1000` gave 0.399 against 0.591 ms script average in its first round, so the walk is
bounded by the window.

`bench --check origin/main --sizes 1000,5000` (three rounds in turns; a shared cloud machine, so the noise is large):

| | main | even (on) | even (off, `--set me-network-bus-take-evenly=false`) |
|---|---|---|---|
| 1000: script avg / p99 ms | 0.466 / 2.65 | 0.481 / 2.70 | |
| 5000: script avg / p99 ms | 1.114 / 3.94 | 1.149 / 3.88 | 1.186 / 4.20 (main 1.108 / 3.87 in that run) |
| 5000: Lua alloc KB per tick | 53.15 | 53.48 | |
| 5000: items/s | 165 100 | 165 100 | |

With the setting off the code path is the old one, and it measured higher than with the setting on: the differences are
the machine's noise, not the removal. Throughput is identical per kind of endpoint.

**The test** (`evenly.lua`): a storage bus on a chest with four stacks of iron in scattered slots, the network takes 40: each
stack gives 10; two more and two more: the one item more goes round; eight stacks and two removals of 20: every stack gave 5
(the window); transport belts (whole stacks): an equal share each; an import bus visit over three stacks of copper leaves
them within one item of each other; with the setting off the stacks do not go down together.

## Recipes above a stack (issue #815)

A pattern with more than a stack of an item ingredient was refused ("stack"), and the hand-overs of a job were sized by
`floor(stack size / amount)` per ingredient, which is 0 for such a recipe and 1 for one with more than half a stack. The
engine does not hold a script to the stack size. Measured in Factorio 2.1.25 with a probe mod (the table is in the issue):

- `LuaInventory.insert` into a crafting machine's input takes `max(stack size, amount x multiplier) + 4` per slot, the
  multiplier being the recipe's `overload_multiplier` when it sets one, else
  `min(100, ceil(1.166 x crafting speed / recipe time) + 1)`: the overload rule of the inserters. An assembling machine 3
  takes 1004 of each ingredient of the nuclear reactor (500 each, 8 s), 3004 of a 500-per-craft recipe of 1 s with four
  speed modules 3. `get_insertable_count` answers slots x stack size and is of no use. An item that is not stackable
  (`LuaItemPrototype.stackable`: an armor with a grid) never goes above one; an item with a stack size of 1 does.
- A craft is delivered whole, also above a stack (300 of an item that stacks to 100 lie in the output slot); the next one
  is delivered only when the slot is empty or holds a stack at most with it, and until then the machine holds the
  finished craft together with its ingredients. So `max(1, floor(stack size / amount))` crafts before the slot must be
  emptied, at any speed.

**The change.** `M.recipe_slots` keeps per recipe name (per load) its own multiplier and its amount of each item
ingredient; `M.slot_runs` gives the runs that fit the input slots of the machine at hand from that and from the crafts
per tick that `M.machine_batch` computes anyway (no engine call more at a hand-over; the top-up reads each ingredient's
count as before), `M.out_runs` the crafts that fit the output slots (hand-over, top-up and the early step now agree;
the last two took 0 for a product above a stack). The pattern check refuses only what cannot fit at any speed, from the
recipe the pattern names or, for a processing pattern without one, the recipe set in the machine. The multiplier is
rounded so that it is never above the engine's, and a hand-over whose insert comes short all the same is repeated once
with the runs that did fit. A processing top-up counts the craft in progress against the output slot: without it a
machine could hold one craft more than the slot takes after the last run was handed out, and the job never ended.

**Cost.** `bench --check origin/main` (in turns; the maintainer's desktop, so the noise is a few per cent):

| | main | #815 |
|---|---|---|
| 100: script avg / p99 ms (3 rounds) | 0.201 / 1.81 | 0.201 / 1.79 |
| 1000: script avg / p99 ms (3 rounds) | 0.333 / 1.85 | 0.393 / 2.06 (within the noise of its rounds: 0.331 to 0.404) |
| 5000: script avg / p99 ms (7 rounds) | 0.993 / 2.93 | 0.943 / 2.83 |
| 5000: provider crafts/s | 329.5 | 337.1 |
| 5000: Lua alloc KB per tick | 53.48 | 53.31 |
| 5000: items/s, fluid/s, latencies, starved arrivals | | identical |

A first run of three rounds at 5000 gave 0.935 against 0.980 ms and was flagged (0.046 over a noise of 0.044); seven
rounds gave the row above, so that was the machine. The crafts per second rise by 2.3 %: a recipe with more than a
sixteenth of a stack of an ingredient gets more runs per hand-over where its machine's slots take them.

**The test** (`overstack.lua`): a job of 5 copper cables over a crafting pattern with 250 + 150 of its ingredients, a
processing pattern with 250 of a product and one with 300 of an ingredient (assembling machines 3, several hand-overs
each: 26 steps in 520 ticks, 1000 plates in a slot at once), 5 nuclear reactors from the vanilla recipe in a machine with
four speed modules, two runs of 150 plates into a chest (the chest's hand-over had the same limit: no run was ever handed
out), and a pattern with two modular armors that stays refused. On `main` the three patterns are refused and no job
starts.

## Storage buses of the same priority take turns (issue #823)

`extract_key` walked the extraction order of a key (`xs`: priority, storage buses before cells, unpartitioned before
partitioned, then the cell id) from its first entry at every extraction, so the bus with the lowest cell id gave until
its chest was empty. Now a **run** of that order (consecutive external cells of the same priority, all partitioned or
all not) is walked rotated: entry `rs + (i - rs + turn) % m`, with `turn = net.xturn[key] % m`, and the counter moves
on by one after an extraction that took something from a run. It is in `storage` (the save and load check of `runtime`
passes with the test in the map) and dropped when the key leaves the network.

Cost: nothing is allocated per extraction (one table `net.xturn` per network that ever had such a run, one number per
key) and no handler is called more often: the walk still stops at the first bus that gives everything. The order with
one holder, or with a cell first, takes one comparison more than before. A run is recognised by its second entry and
its end found by bisection in the sorted list (`run_end`: `log2(n)` cell lookups, 7 for a run of 68), never by walking
it. The fluid side and the ME Logistic Storage Bus are external cells too and go through the same walk; no special
case.

**The extraction alone** (a probe in the test map, Factorio 2.1.25, the maintainer's desktop: 1000 calls of the remote
`extract` for one iron plate each, three rounds; the remote call is part of both numbers):

| alike storage buses that hold the item | main | #823 |
|---|---|---|
| 4 (first round) | 21.9 us per extraction | 20.5 us |
| 68 | 19.2 to 19.6 us, 8 of the 68 chests touched | 19.8 to 23.2 us (21.2 on average), all 68 touched |

So about 2 us more per extraction at a long run, which is the bisection and 68 inventories taking turns instead of
one being read again and again; at a short run the difference is below the noise.

`bench --check origin/main` (three rounds in turns, the maintainer's desktop):

| | main | #823 |
|---|---|---|
| 100: script avg / p99 ms | 0.100 / 0.82 | 0.103 / 0.83 |
| 1000: script avg / p99 ms | 0.167 / 0.88 | 0.170 / 0.89 |
| 5000: script avg / p99 ms | 0.492 / 1.44 | 0.489 / 1.41 |
| 5000: Lua alloc KB per tick | 53.31 | 53.30 |
| 5000: mod heap alive kB | 59 220 | 59 220 |
| 5000: items/s, fluid/s, provider crafts/s, latencies, starved arrivals | | identical |

No number is beyond the noise; the throughput per kind of endpoint is identical at every size.

**The test** (`busturns.lua`): four storage buses without a filter at priority 0 on chests of 400 iron plates, one with
a filter, one at priority -5 with 100, a cell with 50. 100 come from the lower priority alone; eight takes of 10 leave
380 in each of the four chests (on `main`: 320/400/400/400); three more keep them within 10 of each other; a chest
with less than is asked for gives what it has and the next bus the rest; the bus with a filter is touched only when
the four are empty and the cell only after it; the turn is gone when the item has left the network; two tanks of
10 000 water behind two buses hold 8000 each after four takes of 1000 (on `main`: 6000 and 10 000).

## Buses take from the last slot first (issue #824)

"Take evenly" (issue #789, the section above) left a chest with many half-used stacks of an item. It is removed, with its
map setting, and the ME Import Bus and the ME Storage Bus take an item out of an inventory **from the last slot first**,
as an inserter does: the last stack of the key is emptied before the one before it is touched (`N.remove_last`).

**What the engine does** (a probe mod, Factorio 2.1.25): `LuaInventory.remove{name, quality, count}` takes from the
**first** slot on. Four stacks of 50 iron plates in the slots 1, 4, 9 and 20 less 60 leave slot 1 empty and 40 in slot 4;
10, 50, 30 and 100 in the slots 3, 7, 12 and 48 less 20 leave 40 in slot 7. A damaged stack of transport belts goes in
its slot's turn like any other. So the engine's removal cannot be used for a part of a key, and the buses
walk the slots themselves; it stays for the case where the bus takes all of a key, and for an inventory of one slot.

**The cost of a walk** (the same probe, 10 000 calls each): an empty slot read (`inv[i]`, `valid_for_read`) 0.25 us, a
slot with a stack (name and quality compared) 0.67 us, a removal by count with the insertion that undoes it 0.65 us,
`get_item_count` 0.23 us. A chest that is filled from the front has its last stack of the key far from its last
slot: on a steel chest with 6 stacks that is 42 empty reads, about 10 us, per removal.

**The slot hint** (`rec.lslot[key]`, one number per key in the bus's record, in `storage` so every peer walks alike): the
slot of the stack the next removal starts with, and the count of the key outside that stack (`outside x 65536 + slot`).
The next removal starts there only when the slot still holds the key and the count outside it is unchanged, that is when
whatever came since went into that stack, as the game's insertion does while it has room. A new stack anywhere fails the
check and the walk starts at the last slot. Should the check ever pass with a stack behind the hint (items moved by hand
so that the counts match), the walk finds too little below, goes over the slots behind the hint too and drops the hint:
nothing is left behind, only the order was wrong for that removal. The storage bus pays one `get_item_count` per
extraction for the check. The stack-by-stack items of the import bus (spoiling items, tools, items that can be damaged)
were a full walk before and are one now, turned round, without a hint.

**One extraction** (a probe in the test map, Factorio 2.1.25, the maintainer's desktop: 500 calls of the remote
`extract` for one iron plate each from a steel chest behind a storage bus, three rounds; the remote call is part of
every number):

| us per extraction | main (take evenly) | #824 | #824 without the hint |
|---|---|---|---|
| 6 full stacks in the first 6 slots | 14.6 to 15.4 | 6.9 to 7.4 | 15.3 to 15.6 |
| 48 full stacks | 9.2 to 9.3 | 7.1 to 7.8 | 6.5 to 6.9 |

(`main` walked the whole chest in the first case as well: its window wanted four stacks and went on while they held too
little.) The hint costs about 0.5 us where the walk would have been short and saves 8 us where it is long.

`bench --check origin/main` (three rounds in turns, the maintainer's desktop, origin/main with issue #823):

| | main | #824 |
|---|---|---|
| 100: script avg / p99 ms | 0.114 / 0.90 | 0.112 / 0.90 |
| 1000: script avg / p99 ms | 0.192 / 0.99 | 0.186 / 0.98 |
| 5000: script avg / p99 ms | 0.493 / 1.39 | 0.477 / 1.40 |
| 5000: Lua alloc KB per tick | 53.30 | 53.41 |
| 5000: mod heap alive kB | 59 220 | 59 680 |
| items/s at 100 / 1000 / 5000 | 3329 / 33 270 / 165 100 | identical |

Regressions beyond the noise: 0. The heap is 0.8 % larger at 5000: the hints, one number per key a bus took a part of
(dropped when the bus takes all of the key, and with the record at an update of the mod).

**Other callers of `N.remove_whole`** (unchanged, it still walks from slot 1): autocrafting collecting a machine's output,
taking back or undoing its own hand-overs to a machine or a chest and returning a job's items
(`scripts/fork-me-autocraft.lua`), and the surplus of an ME Interface's row (`scripts/fork-me-io.lua`). They take all of
a key or what the mod put there itself, out of a machine's slots or the interface's own buffer, so the order does not show.

**The test** (`lastslot.lua`): a storage bus on a chest with four full stacks of iron in scattered slots: three takes go
out of the last stack only, a fourth empties it and goes on in the one before; items inserted into the partly used stack
keep the hint, a new stack behind it is taken first, a hint made to pass with a stack behind it still ends with
everything taken; six stacks from the front: only the sixth goes down; transport belts with a damaged stack in between
and a tool with a used last stack: those stay (issues #84, #76); an import bus on copper plates (by count) and on
transport belts (stack by stack, the damaged stack going in its turn as a damaged item, issue #102).

## A machine at a full output is emptied (issue #827)

A job's step visits each of its leases: an idle machine closes its lease, a working one is topped up when little is left
of its hand-over (`M.top_up`, which collects the products first). A machine that stood at a full output was neither: not
idle, and with every run handed out there was nothing to top up, so nobody collected and the job waited forever. The
hand-overs plan the output by the runs a machine holds; productivity adds bonus products on top (a chemical plant with
three productivity modules 3 and a product of 50: four runs planned for a box of 200, the bonus fills it before the
last craft). `M.unblock` now collects the products of a lease whose machine has the status `full_output`.

Cost: one `LuaEntity.status` read per lease and job step for a lease that is neither closed nor topped up (a job is
stepped at most every 20 ticks, one job per tick), nothing allocated. `bench --check origin/main --sizes 1000 --feed`
(three rounds in turns, the maintainer's desktop): script 0.179 against 0.180 ms average, 0.96 against 0.95 ms p99,
provider crafts 15.78 per second and the machines' utilisation identical; regressions beyond the noise: 0.

**The test** (`fluidout.lua`): 20 runs of a recipe shaped like sulfuric acid at a chemical plant with productivity
modules. Without the change the job stops at 19 of 20 with 200 in the plant's box and a craft at full progress; with it
the job ends after 590 ticks with 1300 (the runs and the bonus), the plant having stood at a full output twice.

## Export buses share a scarce item (issue #836)

An export bus filled a crafting machine to a stack of each item (two crafts when that was more, issue #382), and the
waiters of a key woke by unit number, so while a key came in slower than the machines used it the bus built first took
everything, and with a stack size mod (5000) one machine held minutes of input while the others stood. Of the three parts
the issue proposed, all three went in, each because the other two do not cover its case:

- **The level from the recipe** (`machine_level`): what the recipe uses in `BUFFER_SECONDS` (30) at the machine's
  `crafting_speed`, at most a stack, never below two crafts. Alone it bounds what one machine holds, but the bus woken
  first still takes up to that level of every arrival. In the base game most recipes of an assembling machine use a stack
  or more in 30 s, so the level is the stack as before and a visit's interval (half the time the buffer lasts) is about
  the same; a slow recipe keeps less and is visited a little more often. The recipe and speed are read once per
  `MACHINE_LOOK` (600) ticks per bus (`rec.mr`, `rec.ms`, `rec.mt`, in `storage`: the schedule after a save and load is
  the unbroken run's), not at every visit: before, `get_recipe` ran only when the machine held a stack.
- **The floor while the key is scarce**: when `N.count_key` (a table read) is below what the bus would take, it fills to
  two crafts only. A machine at its floor takes nothing and is visited again by the headroom rule (when its floor runs
  low); it registers no wait, so an arrival does not wake every machine that is already supplied.
- **The wake order in turns** (`fire`, `net.wturn[key]`, in `storage`): only for `wait_in` with more than one waiter; one
  number per key, the units sorted as before, the start after the one that went first last time. Without it the floor
  alone still lets the same bus take the first two crafts of every arrival.

No periodic task and nothing per tick were added; the costs are per visit of an export bus into a machine (one table read,
one cached lookup) and per wake of two or more waiters (one scan of the sorted units).

**Cost.** `bench --check HEAD` (`main` at 7c3dc3c, in turns, Factorio 2.1.25 headless in a cloud container, so the noise is
larger than on the maintainer's desktop). The first run had the working copy's rounds at 100 next to a download in the
same container (script 0.292 against 0.223 ms, the burst removal 89 against 65 ms, flagged); size 100 again on its own with
five rounds gave the row below.

| | main | #836 |
|---|---|---|
| 100: script avg / p99 ms (5 rounds) | 0.233 / 2.27 | 0.230 / 2.27 |
| 100: burst build / remove ms | 52.5 / 64.7 | 55.0 / 65.1 |
| 1000: script avg / p99 ms (3 rounds) | 0.436 / 2.44 | 0.422 / 2.41 |
| 5000: script avg / p99 ms (3 rounds) | 1.150 / 4.12 | 1.128 / 3.71 |
| 5000: ticks over 5 ms | 21 | 14 |
| 5000: Lua alloc KB per tick | 53.41 | 53.42 |
| 5000: mod heap alive kB | 59 700 | 59 700 |
| every size: items/s, fluid/s, provider crafts/s, latencies, starved arrivals, pair machines' utilisation | | identical |

No number is beyond the noise. The scene's machines (`pair`) are fed from millions of raw materials, so the floor never
applies there and their recipes (gears, cables, circuits in an assembling machine 2) use a stack or more in 30 s: the
throughput per kind of endpoint is identical.

**The test** (`sharebus.lua`): a part that stacks to 5000, four machines of speed 0.75 on a recipe of one part per half
second (1.5 a second each), one export bus each; two parts come in every 30 ticks (4 a second for the 6 the machines use).
On `main` the first two machines crafted 21 and 4 times and the other two nothing, and they held 127 to 191 parts; with
the change they crafted 18, 15, 12 and 10 times while the part was scarce, none held more than its level (45), and after
600 parts came in at once each was filled to its level. The network, the inputs and the crafts add up to what came in.
