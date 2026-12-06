# ME Network: the network, autocrafting, fluids and automation

> This guide was written in Gregtorio Continued, where the ME network was made (issue numbers are Gregtorio's). The
> recipes and technology tiers it names (GT materials, voltage tiers, science packs) are the ones in a Gregtorio game.
> On its own, ME Network uses vanilla recipes and science: the network with red and green science, 64k cells,
> autocrafting and fluids with blue, 256k storage, the co-processing unit and the 16k and 64k crafting storage with
> production, the 256k crafting storage with utility science (`prototypes/network.lua`, `autocrafting.lua`, `fluids.lua`). Everything else here is the same in both.


## What the ME network is

Since issue #68 the ME network plays like Applied Energistics 2: ME blocks connected by ME cables, storage
cells in drives (with partitions and drive priorities), a terminal as the hub, and one window per block
(`prototypes/network.lua`, `scripts/fork-me-network.lua`, `scripts/fork-me-windows.lua`; the design and its
reasons: `docs/ME-REWORK.md`). It has nothing to do with Factorio's logistic network any more.

| Entity | Role |
|---|---|
| ME Cable | placed with the **fluix cable** item; connects ME blocks on all four sides; can be walked over |
| ME Underground Cable | rotatable pair (technology ME Network, 8 fluix cables + 2 iron plates -> 2): carries the network under up to 10 tiles to the first underground cable facing it, exactly like an underground pipe; above ground an end connects only on the side it faces (the vanilla underground pipe's rule since 0.5.11; older saves are turned once, older blueprints keep their old direction); it is a pipe-to-ground with its own connection category, so the game pairs the ends and shows the pairing on hover and while placing exactly like underground pipes (it never connects to pipes or carries fluid); dragging it places the pairs at the full reach (the game's own underground pipe drag); it and the ME Cable replace each other in place (one fast replace group, like pipe and underground pipe); ME Cable dragged across an obstacle becomes a pair of them, like belts (two from the inventory, `scripts/fork-me-cabledrag.lua`; undo takes the pair away with the drag, redo brings it back); a blueprint placed with super-force (Ctrl+Shift) over a straight cable line turns the standing cable at each side of it into an underground end as well (ghosts for the robots; not when the cables under the blueprint are the reach or more, the line turns under it, the blueprint has an ME block on the line, or an ME block stands beside one of the two ends); can be walked over |
| ME Controller | 2x2, needs power; exactly one per network runs it (two are a conflict) |
| ME Drive | 1x1, holds up to 10 storage cells; has a priority |
| ME Chest | 1x1, one storage cell and a terminal of its own that sees that cell only; works without a controller on power from the grid (4 kW), in a working network its cell is network storage at the chest's priority; inserters and pipes put items and fluids in, nothing comes out (issue #229) |
| Storage cell (1k ... 16384k, Singularity) | holds the items (AE2 bytes and types); keeps them when taken out of the drive; can be partitioned |
| ME Terminal | the hub: storage, **crafting**, jobs, the drives and cells of the network; no pole needed (the controller draws its 8 kW), its screen is dark while the network does not work; can be walked over |
| ME Interface | 1x1 with 18 slots, a tank on each of its four sides for pipes, and 9 config rows (an item or a fluid + amount; 36 with Interface Capacity Cards): keeps those in stock in it, imports everything else (this page, **Import and export**) |
| ME Import Bus, ME Export Bus | 1x1, rotatable: pull items and fluids out of / put them into the machine, chest or tank they face; can be walked over; take circuit wires (a circuit condition, issue #628) |
| ME Storage Bus | 1x1, rotatable, can be walked over, takes circuit wires: the chest or cargo wagon it faces, or the fluid of the tank it faces with every pipe and tank connected to it, becomes network storage, with filters, priority, read/write mode and 5 upgrade card slots (this page, **ME Storage Bus**, **Upgrade cards**) |
| Fluid storage cell (1k ... 16384k, Singularity) | holds fluids in an ME Drive, like an item cell (this page, **Fluids**) |
| ME Wireless Access Point, ME Charger | 1x1 members, power through the controller: the range of the Wireless ME Terminal (with Wireless Boosters) and its charging (this page, **Wireless**) |
| Crafting blocks: crafting unit, 1k ... 16384k and Singularity crafting storage, co-processing unit, 4x ... 4096x crafting accelerators, crafting monitor | 1x1; a solid rectangle of them with at least one crafting storage is a Crafting CPU, which runs one autocrafting job of up to its crafting storage in bytes (this page, **Crafting CPUs**). The single-block ME Crafting CPU, Co-Processing and Quantum Crafting CPU are legacy blocks |
| ME Pattern Provider | holds 9 encoded patterns (up to 36 with Pattern Capacity Cards); the machines (or a chest) next to it do their work (this page, **Autocrafting**) |
| ME Pattern Terminal | 1x1, no pole needed (the controller draws its 8 kW), can be walked over: encodes patterns (this page, **Patterns: encoding and clearing**); two slots, one for blank patterns and one for the encoded pattern |
| ME Interface Terminal | 1x1, no pole needed (the controller draws its 8 kW), can be walked over: lists every pattern provider and ME Interface of the network with their patterns and config rows (this page, **The ME Interface Terminal**) |
| Blank / Encoded Pattern | a blank pattern is encoded in an ME Pattern Terminal into an encoded pattern: a recipe (crafting pattern) or free inputs and outputs (processing pattern) |
| ME Level Maintainer | keeps an item or fluid in stock by autocrafting (this page, **Keeping items in stock**) |
| ME Circuit Interface | puts the network contents, or what its automatic crafting is missing, onto a circuit wire (this page, **Circuit network**) |

Techs (standalone, vanilla science packs; `prototypes/`): `me-network` (red and green: fluix cable, ME Controller,
ME Chest, ME Drive, ME Interface, ME Terminal, the monitors, the ME IO Port, 1k/4k/16k cells, import, export and
storage bus, underground cable), `me-storage-64k` (red to blue), `me-storage-256k` (red to purple), `me-storage-1024k`,
`me-storage-4096k`, `me-storage-16384k` and `me-storage-singularity` (red to yellow, issue #414),
`me-autocrafting` (red to blue), `me-upgrade-cards` (red to blue), `me-fluid-storage` (red to blue),
`me-fluid-storage-256k` (red to purple), `me-fluid-storage-1024k` to `-16384k` (red to yellow, issue #414), `me-level-emitter` (red, green; issue #679), `me-automation` (red to blue), `me-wireless` and `me-wireless-link` (red to
blue), `me-co-processing` (red to purple), `me-quantum-crafting` and `me-quantum-bridge` (red to yellow). Their
prerequisites and recipes are in **Recipes (standalone)**. Gregtorio Continued replaces the recipes and puts the
technologies on its GregTech tiers (its `prototypes/120-fork-me-network-compat.lua`).

## Building a network

1. Place an **ME Controller** and give it power. It draws 120 kW, plus 4 kW for every drive, interface, bus, pattern
   provider and circuit interface of the network, 8 kW for every terminal, 30 kW for every level maintainer, what
   its crafting blocks need and its ME Molecular Assemblers (their energy usage while they craft, a thirtieth of it while
   they are idle; issue #560). Cables, terminals, level maintainers and every other block need no power connection of
   their own (no pole next to a terminal). The controller's buffer holds half a second of that draw (at least
   100 kJ), so a network of any size works on a grid that delivers its power (issue #556).
2. Connect everything else with **ME cables**: a cable connects on all four sides, and ME blocks that touch
   each other connect without a cable (a row of drives next to the controller is one network; so do pattern providers
   and ME Molecular Assemblers, issue #560). Corners do not
   connect. Everything connected is one network. The cable picture shows its connections. Hover a cable or a block to
   see its network around it in purple, as the game shows a pipe system.
3. Place **ME Drives** and put **storage cells** into them (see below), and an **ME Terminal** (it takes its power from the network).
4. Import and export with **ME Interfaces** (inserters, belts, pipes) or **buses** (directly on a machine, chest or
   tank); an **ME Storage Bus** makes a chest or a tank part of the network's storage.

**Walking and driving:** the cable, the underground cable, the three buses, the toggle buses and the terminal can be walked over (and driven
over by cars and tanks: they collide through the same layer as the player); nothing can be built on them. The interface,
drive, controller, provider, level maintainer, circuit interface, crafting blocks and the Cell Workbench stay solid.

**Marked for deconstruction:** an ME block marked for deconstruction (deconstruction planner, undo) carries the network
no more from that moment, as if it were already removed: a marked cable or underground cable splits the network there, a marked
drive's cells and a marked storage bus's inventory leave the network's storage (they stay in the block). Cancel the mark and the
block joins again. When the robots mine it, it gives its contents as a mined block does (an ME Interface gives the fluid of its
sides to the network when it is marked).

The terminal's status line (and the ME Controller's status) tells what is wrong:

| Status | Meaning |
|---|---|
| Working | one controller with power |
| No controller | no ME Controller in this network (a cable gap?) |
| Controller conflict | more than one ME Controller in this network: remove one |
| No power | the controller has no power |

A network that does not work stores nothing and gives nothing: interfaces and buses wait, crafting jobs wait
("No ME network"), the circuit interface sends nothing. Nothing is lost: the items stay in their cells.

There are no channels (AE2's 8 or 32 devices per cable): any number of blocks on any cable. The controller's
power draw grows with the network instead (see `docs/ME-REWORK.md`, "Channels: none").

**Power** (issue #680): the numbers above and those of the blocks (the ME Quantum Bridge's 1 MW per end, the ME Wireless
Link's 10 kW + 50 kW per started 32 tiles, the access point's 20 kW + 10 kW × b^(1 + b / 16), a member's 4 kW, the
terminals' 8 kW, the level maintainer's 30 kW, the monitors' 2 kW, the ME IO Port's 5 kW, the toggle buses' 0.5 kW, the
ME Chest's 4 kW from the grid, the Molecular Assembler's 375 kW) are the defaults of **startup mod settings** ("Power use:
...", in kW; Settings → Mod settings → Startup). The entities, their buffers and flow limits, the descriptions, the
controller's power breakdown and `/me-stats` follow them; the controller's own 120 kW and the crafting blocks are fixed.
A mod that sets these numbers in its own data stage wins (Gregtorio Continued gives the Molecular Assembler its own).

## Storage cells and the ME Drive

A storage cell holds items virtually; its capacity is AE2's:

| Cell | Bytes | Bytes per type | Types | Items of one type |
|---|---|---|---|---|
| 1k | 1 024 | 8 | 63 | 8 128 |
| 4k | 4 096 | 32 | 63 | 32 512 |
| 16k | 16 384 | 128 | 63 | 130 048 |
| 64k | 65 536 | 512 | 63 | 520 192 |
| 256k | 262 144 | 2 048 | 63 | 2 080 768 |
| 1024k | 1 048 576 | 8 192 | 63 | 8 323 072 |
| 4096k | 4 194 304 | 32 768 | 63 | 33 292 288 |
| 16384k | 16 777 216 | 131 072 | 63 | 133 169 152 |
| Singularity | 2^50 | 4 096 | 1 | 9 007 199 254 708 224 |

Issue #414: the 1024k, 4096k and 16384k cells and the Singularity cell are AE2-Unofficial's (`ItemAdvancedStorageCell`,
`ItemExtremeStorageCell`), each tier after the one below (technologies ME 1024k Storage ... ME Singularity Storage). AE2-U's
Singularity cell has Long.MAX_VALUE / 16 bytes; here 2^50, so that its one type holds at most 2^53 - 32 768 items: the largest
count a Lua number holds exactly (the storage engine's counts are numbers). AE2-U's idle drain of the cells is not built (no
cell draws power here).

**The Singularity cell for fluids** (issue #562; technology ME Singularity Storage): one fluid, 2^26 + 4 096 bytes at 8 units
per byte, so **536 870 912 units** (2^29) of it. That is the largest amount the storage engine counts exactly: the game keeps
fluid amounts to 2^-24 of a unit, so a sum of them is exact in a Lua number up to 2^53 / 2^24 = 2^29 units (not the 2^53 of
item counts). It goes into the ME Drive and the ME Chest, the ME IO Port and the Cell Workbench like the other fluid cells
(partition, cards, cell light) and keeps its fluid when taken out. Recipe: the item Singularity cell's (8 16384k components,
4 ME Quantum Bridges, 4 accumulators, a storage housing) and a pump.

Every item type in a cell costs its bytes per type, and every 8 items of it one byte. Another quality of an
item is another type. A network fills cells that already hold an item first, then cells with a free type.

A cell item of another quality than normal (crafted with quality modules) holds as much as a normal one: bytes, types and
card slots are the same in every quality. It keeps its quality wherever the mod writes it again (issue #394): in a drive
and taken out, in the ME Cell Workbench, in the ME IO Port, in a mined drive; until 0.5.4 it came out as a normal cell.

* **Putting a cell in:** open the ME Drive (click it) and click a slot with the cell in hand, or click the
  drive itself with a cell in hand (first free slot). Only storage cells go into a drive (10 slots).
* **Taking it out:** click a filled slot (the cell goes into your hand; shift click: into your inventory). The
  cell keeps its items: its tooltip lists them ("1234 items of 5 types: ..."). Put it into any drive of any
  network and the items are there again. **Right click** a cell in the drive window: its cell window
  (contents, bytes, types, partition).
* **Fill lights:** each cell in a drive shows a light on the drive: green while it has room, orange above 75 %
  of its bytes or when it takes no new item type but still has bytes left (as AE2: issue #468), red when it is
  full (no bytes left). The drive window shows a fill bar, bytes and types per slot.
* **Mining a drive** gives the drive and its cells with their items. **A destroyed drive** drops its cells
  (with their items) on the ground. Blueprints and copies of a drive come without cells, but with the drive's
  priority and the partition of each slot (the next cell put into that slot gets it).
* Cells can be stored in the network like any item; one that holds items is stored with them.
* **Storable:** plain items, items with tags (cells, patterns), whole tools, ammunition and repair packs
  (science packs, magazines and unused repair packs go in and come out with the count they went in with), and **damaged
  items** (a mined wall, belt or chest): a damaged stack is kept apart from the whole ones with its health, shown in the
  terminal as "Damaged: 50% health", and comes out damaged. Two damaged stacks of different health that you put into one
  inventory merge into one of averaged health, as in the game. A damaged item with tags (a turret of Quality Turrets
  Reworked mined while damaged, issue #481) keeps its tags and its own description too; the terminal shows the
  description with the health below it. **Items with a label** (issue #485: a turret of Quality Turrets Reworked mined with
  kills is labelled "gun-turret (12 Kills)" when its setting "Preserve kill counter" is on) keep their label: each label is
  an entry of its own, the terminal shows the label as the first line of the tooltip, and the stack comes out with its
  label, tags, description and health (placed again, the turret has its kills).
* **Not storable:** items with an inventory or equipment grid (armor), blueprints and blueprint books, planners and
  selection tools, the spidertron remote, vehicles and other items with entity data, items that
  spoil (the network would stop their decay), and partly used tools, ammunition and repair packs (a used science pack,
  repair pack or magazine; a stack whose top item is used is refused as a whole). Each refusal says what was refused.
* **Old drive items** (ME Drive 1k ... 256k from before the rework) cannot be crafted any more; placing one
  builds an ME Drive with its four (empty) cells, the 256k one also gives its acceleration card back.

### The Creative Energy Cell

AE2's **Creative Energy Cell** (issue #442, AE2-Unofficial's `BlockCreativeEnergyCell`), for testing and creative maps: **no
recipe**, the map editor and cheat mode give it. A 1x1 member of the network: a network with one **never lacks power**, its
ME Controller works without a pole and the blocks that draw through it work; an ME Level Emitter on stored energy sees the
controller's buffer full. It needs no power itself and draws none. It is no controller: a network still needs its ME
Controller (AE2's networks without a controller do not exist here).

### The Creative ME Storage Cell

AE2's **Creative ME Storage Cell** (issue #441, AE2-Unofficial's `ItemCreativeStorageCell`), for testing and creative maps:
**no recipe**, the map editor and cheat mode give it. Partition it in the ME Cell Workbench (up to 63 items; no fluids, no
upgrade cards). In an ME Drive (or the ME Chest) its network has every listed item **without end**: it counts 2^50 of each
(about 1.1 quadrillion; the terminal shows that number), whatever is taken out leaves the count as it was, and whatever of
those items is stored into it is taken and destroyed. It takes nothing it does not list; without a list it does nothing.
The planner sees the count, so a plan never misses those items. The ME IO Port refuses it (as a void cell).

### Void cells

The **Void ME Storage Cell** and the **Void ME Fluid Storage Cell** (issue #354, AE2-Unofficial's Void ME Storage Cell,
`ItemVoidStorageCell`, `VoidCellInventory`) go into an ME Drive like other cells, but **destroy** everything they take
and hold nothing: they list nothing, nothing can be taken out of them and they are never full (their light stays green).
AE2-U has one void cell for items and fluids; here a cell has one kind, so there are two (the item one with ME Network,
the fluid one with ME Fluid Storage).

* **Which items:** the filter decides. Partition the cell in the ME Cell Workbench (up to 63 items or 18 fluids, with a
  Fuzzy, Inverter or Group Filter Card as on other cells): a partitioned void cell takes and destroys only those, and as
  every partitioned cell it gets them before the unpartitioned cells of its priority (see **Partitions and priorities**).
  **An unpartitioned void cell destroys everything that reaches it**: give its drive a lower priority than the other
  storage, so that it only gets what nothing else takes.
* Its tooltip, its window line and its item description warn in red. Items with tags (cells, patterns) are never
  destroyed, as with the Overflow Destruction Card.
* Recipe (standalone, AE2-U's: 2 quartz glass, 3 redstone, an ender pearl, 3 iron): 2 plastic bars, 3 copper cables, an
  electronic circuit, 3 iron plates; the fluid one 3 copper plates instead of the iron. The icons are the 1k cells in
  violet until the texture mod has AE2-U's picture.

### Partitions and priorities

Two AE2 storage features decide **which cell** an item or fluid goes into (and comes out of):

* **Cell partition** (AE2's "partitioned cell"): open a cell's window (right click it in the drive window, or click
  it in the terminal's Cells tab) and choose items (with quality) or fluids in the partition buttons, at most as
  many as the cell has types. A partitioned cell **only** takes those; what it held before stays in it until it is
  taken out. **From contents** restricts the cell to what it holds now, **Clear** removes the partition.
  Partitioned cells have a yellow frame in the drive window and the Cells tab. The partition travels with the cell
  (also an empty one). The cell's tooltip names it (see "The tooltip of a cell"). The **ME Cell Workbench** sets the partition too, and puts
  **upgrade cards** into a cell (see "ME Cell Workbench"): with an Inverter Card the partition is a blacklist, with
  a Fuzzy Card it matches every quality; the cell window shows the cards and what they do.
* **Drive priority** (-1000 to 1000, default 0, in the drive window): the priority of every cell in that drive.
* **Storage buses** (see "ME Storage Bus") take part with their own priority; their filters work like a partition
  (with an **Inverter Card** like a blacklist, with a **Fuzzy Card** in every quality: see "Upgrade cards").

The rules (`scripts/fork-me-network.lua`, `insert_key` and `extract_key`):

0. **Sticky Card** (issue #193, AE2-Unofficial's): before all of rule 1, a cell or storage bus with a Sticky Card that
   **already holds** the item or is **partitioned** for it gets it, whatever the priorities. When there is such a
   storage the insert ends there: what it cannot take is not stored anywhere else (as in AE2), so the item waits where it
   came from. Taking out is not changed.
1. **Storing**: the drives of the **highest priority** first. Within one priority: first the cells
   **partitioned** for the item, then the cells that **already hold** it, then any cell with room. A partitioned
   cell never takes anything else, whatever its priority.
2. **Taking out** is the reverse: the **lowest priority** first; within one priority the unpartitioned cells
   before the partitioned ones.
3. Same priority and same rule: the order the cells joined the network (drive by drive, slot by slot); cells
   before storage buses when storing, storage buses before cells when taking out. When taking out, the **storage
   buses** of the same priority and the same rule **take turns** (issue #823): each time the network takes an item
   or fluid out, the next of them is asked first, so their chests or tanks go down together instead of one being
   emptied before the next is touched. The cells keep their order.
4. A **blacklist** (a storage bus with an Inverter Card) is not partitioned for anything: it takes what it lets in
   with the cells "with room" (rule 1, last), never before them for an item, unless it already holds the item. A
   filter with a Fuzzy Card counts as partitioned for its item in every quality.

These are AE2's four rules ("Import, Export, and Storage"): the highest priority first; at the same priority storage
that already holds the item first; whitelisted storage counts as holding it (here it even comes first); taking out
from the lowest priority. AE2 puts whitelisted and holding storage into one pass in the order they joined; the mod's
finer order fills partitioned storage first.

So a high priority drive with cells partitioned for ores takes every ore first, and a low priority drive of
unpartitioned cells is the overflow that is emptied first. A network with one priority and no partition behaves
as before (cells that hold the item, then any cell). Priority and partitions are kept in blueprints (the cells
are not: a slot keeps its partition for the next cell put in), copied by settings paste between drives (every
slot: the source slot's partition, or none) and by cloning.

## ME Terminal

Needs a working network and no pole: the controller draws its power (8 kW). The screen is lit while the network works and dark while it does not (no controller, a conflict, no power). It is the hub of the network: a status line (bytes and types of the item and
fluid cells, drives, cells, the controller's power), a search field for the Storage and Crafting tabs (it matches the
name you see in your language, issue #295, and the internal name), next to it a **quality filter** for the same two
tabs (issue #514, only in a game with qualities: a comparator **>**, **<**, **=**, **≥**, **≤** or **≠** (as in the
game's own filters, issue #520) and **Any quality** or a quality; the game's "Increase quality" / "Decrease quality"
keys step it while no picker is shown and the cursor is empty, issue #804;
fluids count as normal quality; the wireless terminal has it too), and four
tabs (the Patterns tab is the **ME Pattern Terminal** since issue #130, below):

* **Storage:** sort (by amount, by name, by quality: higher quality first, then name, then amount; by mod: the mod that adds
  the item, then name; by tier: the highest science pack of the earliest technology that unlocks a recipe of it, items no
  recipe makes last; issue #602), the **direction** button beside it (▼ descending, ▲ ascending; each sort keeps its own;
  the qualities of one item are always in the order of their level, normal first) and **Show: all / items / fluids**. The
  sort, its direction and Show are yours: every terminal window (the ME Terminal, the wireless terminal, the ME Chest) uses
  them, also after you opened another block (issue #602). An item whose amount reaches 0 while the window is open stays in
  its place, greyed, with 0, until you close the window (or change the sort, the search or a filter); clicking it does
  nothing, and it is a normal slot again when the network has the item again. **Left click** an item: a stack into
  your hand; with something in hand, the click stores that instead. **Right click**: one item into your hand (one
  more of the same item). **Shift click**: a stack into your inventory. Items with tags (loaded cells), a label or damage
  have a yellow frame. After the items, the fluids of the fluid cells with their amounts (they cannot be taken by hand).
  **Storing:** your inventory is on the left of the window (issue #28): **shift + click** a stack there to store it
  in the network, **control + click** to store every stack of that item (a stack the network refuses stays, the others
  go in); what the network cannot take (a blueprint, an item that spoils, a partly used one, no room) stays
  with a short message that says why. What you take out appears there at once.
  "Store item in hand" stores the cursor. Amounts are shown as 999, 1.2k, 12k, 1.5M, 2.5G everywhere.
* **Crafting:** every item and fluid a pattern can make, in the same grid (the picked one in yellow). Pick one,
  enter the amount: the plan preview lists the crafts and steps, and as slot buttons what is **missing** (red) and
  what is taken from storage. **Craft** starts the job (see **Autocrafting** below).
* **Jobs:** the crafting jobs of the network with amount, progress bar, status and **Cancel**.
* **Cells:** the drives of the network, highest priority first, with their cells (number: fill in percent;
  yellow: partitioned). Click a drive for its window, a cell for its cell window; both have a **Back** button
  to the terminal and need only the terminal in reach.

## The ME windows

Every ME block has its own window in one style (title bar with close button), opened by **clicking the block** (the
normal open key).

**Your inventory is in the window** (issue #542, Factorio 2.1's own inventory element): **every ME window is one window
with your inventory on its left** ("Character") and the block's content and slots (cards, cell, cells of a drive,
patterns) on its right. The inventory there is the game's own: click, right click, drag, the hand, the tooltips (a
cell's or a pattern's description, a spoiling item, a label) and the trash keys work as in your inventory window.
**Shift + click a stack to put it into the block** (a card into a card slot, a cell into the workbench or a free drive
slot, a pattern into a free provider slot; in the terminal and every block without slots of its own (interface, import
and export bus, controller, level maintainer, circuit interface, crafting CPUs) it is **stored in the network**);
**control + click** puts every stack of that item there; shift + right click half the stack, control + right click half
of every stack of it. What the block cannot take stays where it is, with a short message. Click a slot of the block with
an item in hand to put it in (what does not belong there is refused and stays in your hand), click it with an empty hand
to take the item, shift + click to take it into your inventory. The card slots of the interface, the import and export
bus, the storage bus, the pattern provider, the logistic interface, the IO port and the access point are the game's own
slots (issue #543, with the cards' tooltips): control + click there takes every card of that kind. (Until 0.5.10 the windows opened beside the game's
inventory window with a hand-over buffer between them, or drew your inventory themselves; the map setting "ME windows
beside the game's inventory" is gone. Items left in a buffer of an old save come back into your inventory when you
update; what does not fit is kept for you, see below.)

**In remote view** (issues #176 and #177; a space platform, or the map): the hand holds nothing and you have no main
inventory of your own, so the window shows your **character's inventory** on its left, even when the character stands on
another planet. A click on a stack in it sends it to the block, like shift + click (a cell into the drive or the
workbench, a pattern into the provider, a card into its slot, else into the network). What you take out of a block (a
click on a cell in the drive, a pattern in the provider, a card in a slot, a stack in the terminal (right click: one
item)) goes **straight into the character's inventory**, with the message "Moved to your inventory"; it never goes
through the hand. If the inventory is full the item stays in the block and the window says so; without a character (the
editor, a spectator) there is no inventory: the window says so, nothing can be put in or taken out and everything stays
where it is. Items that have no place any more (cards a cell does not take, a hand-over buffer of an old save) are never
spilled from remote view: they are kept for you ("the items are kept for you") and come back into your inventory the next
time you have room (when you open or close a window, or within a second). The command `/me-remote-probe` prints what the
game reports for your controller. What the hand does elsewhere has a way in remote view too (issue #179): **Store item in
hand** of the terminal is a click on the stack in your inventory there; for **Load pattern** and **Clear pattern** of the ME
Pattern Terminal click the encoded pattern in it (it goes into the output slot), then press the button (they work on the
output slot when the hand is empty).

Blocks that have a window of the game (terminal, crafting CPUs and
level maintainer: lamps; circuit interface: constant combinator; ME Interface: container) show the ME window
instead; the others (drive, controller, buses, pattern provider) have no window of
their own and open the ME window directly. E or Escape closes it. Open windows refresh once per second. With a tool
in hand (blueprint, deconstruction or upgrade planner, copy-paste or cut tool, a wire, a ghost, an item to build) a
click uses the tool and opens no window, as on a chest.

| Block | Window |
|---|---|
| ME Terminal | the hub above; shift + click in your inventory stores (a View Cell: into its view cell slots, issue #440) |
| ME Pattern Terminal | the pattern editor, the blank pattern slot, **Encode**, the output slot, **Load pattern**, **Clear pattern**; **Clear patterns in inventory** (every encoded pattern in your inventory becomes a blank) and **Clear unused network patterns** (every encoded pattern in the network that no provider of it holds or waits for, broken ones always, becomes a blank in the network), each after a question that names the count (issue #585); shift + click in your inventory: blank patterns into the blank slot, an encoded pattern into the output slot |
| ME Interface Terminal | the network's providers and interfaces, six to a page: search, machine filter, "only with free slots"; per block its name, position, the machines next to it, its pattern slots (a click works as in the provider's window) or config rows, **Rename** (providers), **Locate**, **Open**; shift + click an encoded pattern in your inventory: into the first free slot of the first provider listed |
| ME Drive | 10 slots with cell, fill bar, bytes and types; priority; click: cell in/out, right click: cell window; shift + click a cell in your inventory: into a free slot |
| Storage cell | contents, fill, partition buttons, **Clear**, **From contents**; shift + click a cell: into a free slot of its drive |
| ME Controller | status, members, drives, cells, bytes and types of item and fluid cells, the power in W, kW or MW and where it goes (issue #149: a line per kind of block with the number of blocks, the power in all and of one, biggest first, the controller's base draw as the first line; the lines add up to the total), and a line when the controller's power buffer is not full (its electric network delivers less than the network asks for) |
| ME Pattern Provider | the priority, the **blocking mode** for the chests next to it (off, blocking, smart blocking; issue #335), **Lock crafting** (a drop-down: off, until the result is back (issue #346), by the circuit network (issue #429: the mode is chosen in the circuit network panel, issue #639)) with what a locked provider waits for and **Unlock**, 3 card slots (Pattern Capacity Cards only: 9 more pattern slots each, 9 to 36; a card cannot be taken out while a pattern sits in a slot it gives), "Patterns: n of m" and 9 to 36 pattern slots in a list that scrolls (shift + click an encoded pattern in your inventory: into a free slot; click with one in hand: put it in or swap; click a pattern: take it, shift: into the inventory), the status of each pattern (usable by how many machines, or why not), the machines and chests next to it with their recipe, the priority |
| Crafting block (any block of a Crafting CPU) | titled by the CPU ("Crafting CPU 47", the name the ME Terminal uses; "Crafting blocks" for a group that is no CPU), the CPU's status (or why the group is no CPU), size, crafting storage used and total, co-processors and speed, monitors, its job (progress, **Cancel**) |
| ME Level Maintainer | five rows: item or fluid, amount, batch, stock and status (the circuit options and the conditions: the panel below) |
| ME Circuit Interface | output on/off, the mode (**Network contents** or **Missing for crafting**, issue #809), up to 20 filters (empty: everything), how many signals it sends |
| ME Interface | the priority, 4 card slots (up to 3 Interface Capacity Cards: 9 more config rows each; a Crafting Card, issue #411, with a line for its last request), 9 to 36 config rows (an item or a fluid + amount; a list that scrolls), the four sides (import, off, or a fluid row; each with its fluid's icon and how full its tank is), what it holds, the fluids in its sides (issue #311: per side its fluid with the amount it and its pipes hold, temperature, a fill bar and what its tank alone holds), status, **Open inventory** (the container's own window, once) |
| ME Import/Export Bus | 9 filters (items and fluids; 9 more per Capacity Card, up to 27, issue #413; set by the circuit network with **Set filters** of the panel below, issue #780), 4 card slots, a line for the Inverter and Fuzzy Card and for filters kept beyond the cards' room, a line for the Crafting Card's last request (export bus, issue #411) and its **Craft only** checkbox (issue #426, shown while the card is in), the entity it faces and whether the bus uses its items, fluids or both, status |
| ME Storage Bus | your inventory on the left, its 5 card slots; mode (read and write, read only, write only), priority, 18 filters (9 more per Capacity Card; the filter mode whitelist or blacklist, a blacklist by itself with an Inverter Card), "filter on extract", From contents, Clear, the cards it waits for, a red warning with an Overflow Destruction Card, how many items it shows (on a tank: the fluid with amount and temperature), the entity it faces, status |

The ME Interface's container window is still reachable through **Open inventory** (to take items out by hand);
the lamp window of the level maintainer is replaced, its circuit and logistic network settings are set in the panel below
(they are the lamp's own conditions, so blueprints and settings paste of the game keep them).

**The circuit and logistic network panel** (issue #639). As on a vanilla inserter, belt or lamp, the circuit and logistic
network settings of the ME Import, Export and Storage Bus, the ME Interface, the ME Pattern Provider and the ME Level
Maintainer are in a small panel **to the right of the block's window**, which moves, opens and closes with it. It is there
only while the block has a red or green wire (**Circuit connection**: the networks it is connected to, **Enable if** with the
condition and a line saying whether it holds, and the block's circuit modes: the export bus's **Pulse**, the export and
import bus's **Set filters** (issue #780, below), the interface's
**Rows from the circuit** with the rows they make, the provider's **Lock crafting** mode by the circuit, the maintainer's
**Amount from the circuit** per row and **Craft what the circuit asks**) or stands in the logistic area of a logistic network
of its force, or is connected to one (**Logistic connection**: **Connect** and a condition on the network's contents). Nothing
circuit-related is in the ME windows any more. The ME Toggle Bus and the ME Inverted Toggle Bus open the game's lamp window,
which has the same settings. The ME Level Emitter and the ME Circuit Interface only send signals and have no panel.

**Filters from the circuit** (issue #780, asked for by Totue). The check box **Set filters** in the panel of an ME Export Bus
or ME Import Bus is the vanilla inserter's mode of the same name: every **item and fluid signal with a positive value** on
the bus's red and green wire (added) is a filter, an item with the quality its signal has. The values play no part (the
export bus fills its target by its usual rule, a machine up to two crafts of its recipe); virtual signals and signals of zero
or less are no filters. With more signals than the bus has filters (9, with Capacity Cards 18 or 27) the first in the game's
signal order apply, the ones a vanilla inserter takes from the same wire, and the panel says how many have no slot. The
filter slots of the window then show what the wires name and take no click. The bus's **own filters are kept**: they apply
again when the mode is switched off and while no wire is connected; blueprints, settings paste, clones and a ghost's
window keep the mode with them. An import bus in the mode takes nothing while its wires name nothing (without the mode a bus
without filters takes everything); the Inverter, Fuzzy and Crafting Card work on the wire's filters as on the bus's own, and a
Group Filter Card's text still stands in for the item filters. The ME Storage Bus has no such mode: its filters are a
partition of the network's storage, and the vanilla game has nothing like it.

The use: **a mall before autocrafting**. An assembling machine with **Read ingredients** puts its recipe's ingredients on a
wire; an ME Export Bus that faces it, wired to it and set to **Set filters**, exports exactly those. One blueprint of
machine, bus and wire serves every recipe: only the machine's recipe changes. A constant or selector combinator works the
same way. The bus follows a change of the signals within a sixth of a second in a small base; the signals are read by the
checks of the circuit conditions (16 blocks per tick for the whole map, issue #412), so with thousands of such buses a
change takes longer to arrive and a tick costs no more.

**Parametrised blueprints** (issue #781, asked for by Totue). The game's blueprint parameters work with the filters of the
ME Import, Export and Storage Bus, with the resource and the threshold of the ME Level Emitter and the ME Advanced Level
Emitter, and with the filters of the ME Circuit Interface, as they do with an inserter's filter and a combinator's number.
Build one cell with real items (an assembling machine, an export bus with its filters, a level emitter with its amount), make
a blueprint of it, open **Parametrise** in the blueprint's window and tick "Parameter" on the item and on the number: each
time the blueprint is placed, **Parametrised build** asks for the item and the number, and the bus's filter and the emitter's
resource and threshold are what you chose. Variables, formulas and "ingredient of" are the game's and work as everywhere.
A blueprint pasted over blocks that stand there sets them the same way; the ghosts' ME windows show the chosen values.

How: the game replaces parameters only in fields of an entity it knows itself, never in a mod's tags, so the mod writes a
second copy of those settings into the block's own field of the blueprint (a bus is a display panel: its records; an emitter
and the circuit interface are constant combinators: an inactive section) and reads it back when the block or its ghost is
built. A block in the world never has that copy, so nothing is shown or sent. Limits: a threshold above 2 147 483 647 (a
combinator's count is 32 bit) and an emitter on stored energy are not offered as parameters; a fluid filter of one temperature
keeps the temperature only while the fluid is not replaced; the **ME Interface's rows** and the **ME Level Maintainer's
rows** are not parametrised (the container and the lamp they are have no field for it); the maintainer's enable condition is
the lamp's own and was always the game's to parametrise. A blueprint that holds an ME Circuit Interface with filters
lists one more number, 1, in the **Parametrise** window: it is the count the copy of a filter needs in a combinator's slot
(a slot cannot be without one, and the game lists every number, 0 too) and means nothing; leave it unticked. Blueprints made before this version work as before; made again,
they get the copy.

## Wireless: the Wireless ME Terminal

(issues #153, #205 to #211; technology **ME Wireless Terminal**, after ME Upgrade Cards and Battery; design:
`docs/ME-WIRELESS.md`)

* **ME Wireless Access Point**: a 1x1 member of the network (no pole, the controller draws its power). A Wireless ME Terminal
  reaches the network while you are within the range of one of its access points: **32 tiles**, more with **Wireless Boosters**
  in its 4 card slots (open it; shift + click a booster in your inventory): 32, 56, 99, 156, 224 tiles with 0 to 4 boosters, at
  20, 30, 45, 66, 90 kW. Only on the same surface; the nearest access point in range is used (a network joined across surfaces by an ME
  Quantum Bridge reaches you through an access point on your surface). Mined, the boosters come with it;
  blueprints, settings paste and clones want them (from your inventory, then the network).
* **Wireless ME Terminal** (an item, one per stack): press the **wireless terminal key** (Ctrl + Shift + T by default, in the
  controls) while it is in your inventory: the ME Terminal of its network opens, as if you stood at a terminal (the drive and
  cell windows opened from it too). **Link** it first: click an access point or the ME Controller of the network with the
  terminal in your hand (one network per terminal; linking again replaces it). The item shows its network and its charge. A
  button in the window switches to the **ME Pattern Terminal** (Encode takes a blank pattern from the network and puts the
  pattern into your inventory; Load and Clear work on the pattern in your hand); the key opens the one you used last; pressed
  again it closes the window.
* **Energy**: the terminal holds 100 MJ and uses 0.2 MW while its window is open, more the farther you are from the access
  point (twice that at the edge of its range). Empty or out of range, the window closes (nothing is lost: the window only shows
  the network). Charge it in an **ME Charger**: a 1x1 member with one slot (click it with the terminal in hand); it draws 1 MW
  from the network while it charges (a full charge in 100 s) and 2 kW otherwise, and waits while the network has no power.
* **ME Wireless Terminal Module**: equipment for the armour's grid (2 x 2) that works like the item without charging: the grid
  charges it (20 MJ) and the window is paid from it. It is used before an item. Link it by pointing at an access point or the
  ME Controller and pressing the key.
* **Refill** (issue #603, the module only): while you wear the linked module inside the range of an access point of its
  network, the network serves your **personal logistics** without a window: what your logistic requests ask for (their
  minimums) comes out of the network, at most one stack per request every half second, and whatever you put into your
  **trash slots** goes into it. It needs personal logistics (the research that unlocks your logistic requests), and nothing
  happens while you switched them off. Every item moved costs 50 J from the ME Controller (`refill_energy` in the mod data;
  AE2 pays 1 AE per item it takes out of the network): what the controller holds beyond one tick of its draw pays, and what
  it cannot pay for waits. The network comes first: your logistic robots bring only what it lacks. The map settings
  "Wireless refill: players visited per tick" (at least 1, at most 4) set its share of the ticks; `/me-stats` shows its queue.

## Import and export

**ME Interface** (18 slots, like a chest for inserters and belts, and a tank on each of its four sides for pipes).
Its window has **9 config rows** (AE2's config slots; **Interface Capacity Cards** in its card slots add 9 each, up to 36: a list that scrolls, issue #196; a card taken out leaves the rows it gave kept but idle until a card gives them room again): each an item (with quality) or a fluid, and an amount. A row's
button opens the **picker** (issue #70, see "ME Cell Workbench": item groups, search, qualities, the green check or the
confirm key), right click empties the row; no virtual signal can be chosen.

* **Items:** the network keeps exactly that amount of each configured item in the interface: it fills up what
  inserters took and takes back a surplus. Everything else put in is imported into the network (items the network
  cannot store stay in the interface). A new item starts with one stack; choosing an item that is in another row
  moves it with its amount.
* **Fluids** (issue #3 of ME Network; before, the ME Fluid Interface did this): pipes, pumps and tanks connect to
  any of the four sides. Each side is set in the window to **Import** (the default: everything piped in, the whole
  pipe network up to the next pump, goes into the network), **Off** (neither), or a **fluid row**: the network keeps
  that side filled with the row's fluid up to the row's amount, counted over the side's tank and the pipes connected to
  it without a pump together (at most 5000 units, one tank's volume; with a long pipe behind the side the tank is only
  partly full). What they hold beyond the amount (it was lowered) goes back into the network. A new fluid row takes the first import side that has a pipe (else the first
  import side); several sides can keep the same row. A side holds one fluid, so **up to four fluids at once** (AE2's
  interface holds 9 fluids; a 1x1 block has four sides). A fluid row that no side keeps does nothing. An import side
  whose pipes run round to an export side of the same interface imports nothing (no pumping in a circle).
  The window lists the fluids its sides hold (issue #311 of ME Network), one entry per side (a fluid in two sides is two
  entries: each side has a tank of its own): the fluid with the game's tooltip, the amount the side and its pipes hold
  together (what a row counts) of the side's volume with a bar, its temperature when not the default, and what the
  tank alone holds of it when the pipes hold some too. An import side shows its fluid only until it is imported (then
  it is in the network, and the side is empty).
  Pointed at in the world, its tooltip lists them too (issue #322: the interface's status line, "Sides: [fluid]
  amount/volume ...", refreshed once a second while someone points at it).
* Mined, the fluid in its sides goes into the network; destroyed, it is lost like a tank's. Interfaces of saves from
  before 0.2.0 get their sides when the game is loaded; a side that an existing pipe, pump or tank points at is set
  to **Off**, so a pipeline that ran past the interface is not drained (switch it to Import in the window).
* **Priority** (in its window, -1000 to 1000, default 0; me-network issue #17): when the network has less of an item
  or fluid than its interfaces want, the interfaces of the higher priority are filled first; one of a lower priority
  gets only what is left after them (its fluid side says "ME Interfaces of a higher priority lack it"). What an
  interface already holds stays in it. Interfaces of the same priority share what there is in the order they are
  visited.
* A blueprint placed rotated or flipped turns the sides with it (issue #790: the interface itself has no direction, so the
  mod turns the side settings; not for a blueprint that another mod's script builds).
* The rows, sides and the priority are kept in blueprints and copied with the entity settings (shift right click, shift left
  click) and by cloning. Interfaces of older saves: every filtered slot becomes a config row of one stack (several
  slots with the same item add up), the first time the interface works after the update; the slot filters are
  cleared. Old blueprints with filters are converted the same way.

**ME Import Bus / ME Export Bus** face one machine, chest or tank (rotate them; the plate and the arrow show the
side). Open one to set up to 9 filters, items and fluids mixed (the window also shows the entity it faces and
whether the bus uses its items, its fluids or both). On a machine with an inventory and fluid boxes (an assembling
machine with a fluid recipe, a chemical plant) one bus does both; on a chest only items, on a tank only fluids.

**How an ME Import Bus empties a chest** (issue #824): from the **last slot first**, as an inserter does. An item that
lies in several stacks is taken out of its last stack (the one nearest the bottom right) until that is empty, and only
then out of the one before it, so a chest has at most one partly used stack of an item, and it is the last one. Items that
go stack by stack (spoiling items, tools, items that can be damaged) are taken in the same order. The ME Storage Bus does
the same when the network takes from its chest. (Versions 0.7.3 to 0.7.5 took an item from its stacks in turns, with a
map setting "Buses take evenly from the stacks"; both are gone.)

**How far an ME Export Bus fills** (issues #382, #836): a chest as far as it has room. A crafting machine (an assembling
machine, a furnace) with a recipe gets what the recipe uses of each filtered item in **30 seconds** at the machine's speed
(modules and beacons count), at most a stack, topped up again as it uses them: a recipe of one plate per half second in a
machine of speed 0.75 keeps 45 plates, whatever the stack size, so a stack size mod no longer lets one machine take
thousands. The level is never below **two crafts** of the recipe, as an inserter does: a recipe that takes 200 of an item
that stacks to 100 gets 400, so it starts and the next craft is ready. A lab, a machine without a recipe and an item its
recipe does not use: a stack. A machine without a recipe takes nothing. The bus looks at the machine's recipe and speed
again every 10 seconds (and at once when it faces a new machine), so a recipe changed by hand gets its level within that.
Several export buses on one machine count what it holds already, so together they never fill it past that level; they only
fill it faster.

**Export buses share a scarce item** (issue #836, asked for by SickVendetta). Each export bus serves the one machine it
faces, so several machines need one bus each. While the network holds less of an item than a bus would put into its
machine, the bus fills the machine only up to **two crafts** and leaves the rest for the others; one that holds its two
crafts already takes nothing on that visit and comes back when they run low. When the network has more again, every machine
is filled up to its level. The buses that wait for an item that ran out take it in turns when it comes in: the one that
went first last time goes last, so no bus wins every round because it was built first. No card or setting is needed. (The
Equal Distribution Card does not do this: it splits a storage cell's bytes between its types.)

The filter buttons of the buses open the same picker (items with their quality, and fluids), right click empties a
filter. Since issue #291 an item filter can name a quality: the import bus then takes only that quality of the item, the
export bus exports that quality. A filter in normal quality (the plain item, as every filter of older saves and
blueprints) keeps its meaning: the import bus takes the item in **every** quality, the export bus exports normal quality;
the filter button's tooltip says which. The ME Storage Bus's filters (items with quality, or fluids), the ME Level
Maintainer's target, the ME Circuit Interface's filters and the pattern editor's rows of the ME Terminal work the same
way (the maintainer's, the circuit interface's and the pattern editor's without a quality).

An **ME Export Bus facing a lab** feeds it science packs (issue #86): the filters are the packs, and the bus tops each up
to a stack (200 packs) in the lab's slot for it, again as the lab uses them. The lab takes only the packs it uses: a filter
it refuses (an iron plate) moves nothing and stays in the network. A lab has no output, so an ME Import Bus facing one
shows "Faces nothing it can work with". Science packs can be stored in the network (issue #76), so a pack line can run
from the drives through export buses into labs; labs that sit next to each other are fed by inserters between them as usual.

| Bus | Takes from / puts into | Filters |
|---|---|---|
| Import | the output of an assembler or furnace, or any slot of a chest, and the fluid in the output boxes of a machine (a tank: all of it), into the network | only those items and fluids; none: everything |
| Export | from the network into the input of an assembler, furnace or **lab** (up to a stack of each filtered item) or a chest, and its filtered fluids into the machine's input boxes or the tank, at the temperature they have in the network | the items and fluids to export (none: nothing) |

A bus moves up to 256 items and 4000 units of fluid per second (map settings "Bus speed"), however many buses the
map has: a bus that is visited less often moves more per visit. An interface handles 8 slots per quarter second since
its last visit, and its four sides. When a block with work is visited again follows the buffer on its other side:
the visit sees what the machine or chest used or gathered since the last one and how much it still holds or has
room for, and comes back before that runs out (about halfway, at the earliest after a quarter second, at the
latest after 10 seconds), so a machine never waits for its bus while its buffer lasts; a block whose machine had
run out is served first the next time. A block with nothing to do on its machine's side (an empty source, a full
target, no target) is only probed, with one cheap look at a growing interval (up to 5 seconds, setting "Longest
wait of an idle interface or bus"), and visited at once when the look sees a change; one with nothing to do on the
network's side (its item is not in the network, the network is full, no power, no network) costs nothing until the
network wakes it: when its item comes in or room appears, the power is back or the network changes, and also when
its settings change, it is rotated or something is built in front of it. An import bus whose network has no room for
what its source holds also keeps probing its source (issue #479), so an item the network can take that comes in behind
one it cannot is taken within that idle wait; a stack no storage of the network can ever take (an item with tags in a
network without cells, an item every filter keeps out) stays in the source like a stack the network refuses, and the
bus goes on with the rest. The visits per tick are what is due,
between the map settings "Interface and bus visits per tick, at least" and "at most" (above the ceiling the
earliest due come first: a big base pays at most the ceiling). Storage bus reads, level maintainer checks and
crafting job steps follow the same rule with their own floor and ceiling settings; a stocked level maintainer waits
without any cost until its item is taken. The unified blocks move fluids as soon as they are built; the network stores fluid in fluid
storage cells (tech ME Fluid Storage) or in a tank behind a storage bus.
storage cells (tech ME Fluid Storage) or in a tank behind a storage bus.

## ME Storage Bus

The **ME Storage Bus** (tech ME Network; an ME Interface and 2 fast inserters, see **Recipes (standalone)**) is AE2's
storage bus: rotate it so its green plate faces a **chest, logistic chest or cargo wagon**, connect it to the network
like any bus, and that inventory becomes storage of the network. Facing a **storage tank** it makes the tank's fluid storage of the network instead (see **ME Storage Bus on a tank**); what it faces decides.

* The **terminal** shows what is in the chest (with the cells' items, as one total); autocrafting, export buses, ME
  Interfaces, level maintainers and the circuit interface count it and take from it.
* The network **stores into** the chest by the bus's **filters** and **priority**, together with the drives (see
  "Partitions and priorities"): a high priority bus with filters is an **input chest** (the network puts those items
  there first, an inserter or a machine takes them out), a low priority bus without filters an **overflow chest**.
  At the same priority the cells are filled first and the chest is emptied first.
* **Mode** (in its window): **Read and write** (AE2: bi-directional); **Read only** (AE2: extract only): the network
  takes from the chest and shows it, but never puts anything in (a factory's output chest); **Write only** (AE2: insert
  only): the network puts items in but does not show or take them (a chest that a train or another factory empties).
* **Filters**: 18 items (with quality) and fluids, 9 more with each **Capacity Card** (up to 63). With filters the bus
  shows and stores only those; without filters everything the network can store (a bus with only fluid filters takes
  no item). With an **Inverter Card** the filters are a **blacklist**: everything except them; with a **Fuzzy Card** a
  filter matches its item in **every quality**.
* **Filter mode** (issue #155, a drop-down): **Whitelist** (only the filters) or **Blacklist** (everything except the
  filters). It is a setting of the bus, kept in blueprints, settings paste and clones; a bus that never had it is a
  whitelist. With an **Inverter Card** in it the mode shows "Blacklist (Inverter Card)" and cannot be changed; without
  the card you switch freely (the choice you made returns when the card is taken out). With no filters the bus handles
  everything in either mode. A line under it says whether the **Fuzzy Card** makes a filter match every quality.
* **Filter on extract** (a check box, on by default, AE2's setting of the same name): on, the filters decide what goes
  in and what the network sees and takes; off, they decide only what goes in, and the network sees and takes everything
  in the chest it can hold (an input chest that also takes back what a machine left in it).
* **From contents** sets the filters to what the chest holds now (AE2's "partition storage"), **Clear** removes them.
* **Upgrade cards**: 5 card slots in its window (see **Upgrade cards**): Capacity, Inverter, Fuzzy and Overflow
  Destruction Card. With an **Overflow Destruction Card** whatever the network stores into the bus and does not fit
  into the chest is **destroyed** (only what its filters let in, and only while it faces a chest or tank): the window
  says so in red and counts what it destroyed. Give such a bus a low priority, or it takes everything before the
  drives.
* Inserters, players and trains change the chest without the network noticing at once: every bus looks at its
  chest about every quarter second (with more than 8 storage buses each less often: 50 buses, every 1.75 s). Until
  then the terminal may show a few items that are gone, or not yet show new ones; taking out always checks the chest
  first, so nothing is ever duplicated or promised from an empty chest.
* **Taking out of the chest** starts at the last slot, as the ME Import Bus does (see "How an ME Import Bus empties a
  chest", issue #824): the last stack of the item is emptied before the one before it is touched. A damaged stack and a
  used tool stay where they are (the bus hands out whole items only), whatever their slot.
* **Several storage buses with the same item take turns** (issue #823): buses that are alike for an item, that is of
  the same priority and either all with a filter for it or all without, are asked in turns when the network takes
  the item out. Each take starts at the next bus; a bus whose chest holds less than is asked for gives what it has and
  the next one gives the rest. Eight chests of advanced circuits behind eight buses so go down together, within one
  take of each other, instead of two of them being emptied while six stay full. The priorities still decide first: a
  bus of a lower priority is emptied before the others, a bus with a filter for the item after the buses without one
  (rule 2 of "Partitions and priorities"), and the cells of a priority after its buses. To empty one chest first, give
  its bus a lower priority. The ME Logistic Storage Bus and the buses on tanks take part in the same way.
* **A chest that refills** (an infinity chest, an inserter feeding it): when the network takes the last of an item type
  out of the chest, the bus looks at it again 5 ticks later, so the next stack is in the network (and the terminal) a
  fraction of a second after you took the first. Only for a bus that is not due within those 5 ticks, and bounded: a
  bus whose second look found nothing new does not look again after the next type runs out, until one of its regular
  looks finds something new, so a chest that stays empty costs one extra look, not one per item type. The terminal
  refreshes your window once more 10 ticks after you took something (it refreshes every second otherwise). A partial
  take (32 of 64) leaves the rest in the snapshot, which is right, and a refill of that is seen at the next regular look;
  the fluid side (a tank a pump refills) is not covered: its read is a whole fluid segment, and a tank does not run out
  of a fluid the way a chest runs out of a stack.
* **One bus per chest**: a second storage bus on the same chest shows "Another ME Storage Bus already uses this
  inventory" and does nothing until the first one is removed. A storage bus facing an ME block (an interface, a
  drive, a cable, ...) does nothing either ("Faces an ME block"): no loops.
* Removing the bus or the chest takes the chest's items out of the network at once (a chest destroyed by another
  mod without an event: at the bus's next look); nothing is lost, the items stay in the chest.
* **Items with tags or a label** (issue #479: storage cells, and the turrets of mods such as Quality Turrets Reworked, which
  makes every turret an item with tags to keep its kills): the bus shows and moves the stacks that carry nothing of their
  own (a new turret, an empty cell) like plain items. A stack with tags, a label or a description (a turret with kills, a
  cell that holds items, an encoded pattern) is not shown, stays in the chest and is never taken out by count; the
  network stores such an item only in a cell, where it is kept with its tags.
* Not shown or moved: spoiling items, items with an inventory or own data (armor, blueprints, ...). AE2 can show
  items a bus cannot take as present; here they are not shown at all, because every plan, level maintainer and
  circuit signal counts on what the network shows. Items are taken out by count: a damaged item or a partly used tool
  or magazine in the chest comes out as a new one would. Tools (science packs), ammunition and repair packs are the
  exception: of those the bus shows and moves only the whole stacks, a stack whose top item is used is not shown and
  stays in the chest, and a whole item put in is never put into a chest that holds a used stack of that item. A damaged
  item (a mined wall, belt or chest with less than full health) is not handed out as a whole one either (issue #84): the
  bus takes the whole stacks of such an item out of the chest and leaves a damaged stack in it. Until the first take
  finds it, the terminal may show the damaged ones in the count; after that the bus shows only the whole ones, and all of
  them again when the damaged stack is gone from the chest. A damaged stack in an ME Interface is no surplus the
  network takes (its whole stacks are).
* Settings (mode, priority, filters, filter on extract) are kept in blueprints, copied by settings paste and by
  cloning; so is which cards it has, but the cards themselves are items (see **Upgrade cards**).

## ME Storage Bus on a tank

An **ME Storage Bus** facing a **storage tank** (or any other entity with a fluid box that is no ME block) makes the
fluid in that tank storage of the network (issue #3 of ME Network: this was the ME Fluid Storage Bus).

* **What counts is the fluid segment, not the tank.** In Factorio 2.0 every tank and pipe connected to each other
  (without a pump in between) shares one fluid, one amount and one temperature. The bus shows the whole segment: two
  tanks joined by a pipe are one storage of 50200 units. Pumps separate segments.
* **One bus per segment**: a second storage bus on any tank of the same segment shows "Another ME Storage Bus already
  uses this fluid segment" and does nothing until the first one is removed. If you remove the
  pipe between two tanks, they become two segments and the second bus takes its tank's part; if you connect two
  segments, the bus that was built first keeps the joined segment and the other one stops counting at once.
* The **terminal** shows the fluid (one total with the fluid cells); autocrafting, export buses, interfaces, level
  maintainers and the circuit interface count it and take from it. Fluids cannot be taken by hand.
* The network **stores into** the segment by the bus's **filters** (its fluid filters) and **priority**, together with
  the drives and the item storage buses (see "Partitions and priorities"): at the same priority the fluid cells are
  filled first and the tank is emptied first. A tank takes one fluid: a tank holding crude oil gets no water.
  Several buses of the same priority whose segments hold the same fluid give it in turns, as the buses on chests do
  (issue #823), so the tanks go down together.
* **Mode**: read and write, read only, write only, as for the item storage bus; filters (fluids), "filter on
  extract", "From contents", "Clear" and the cards too (a Fuzzy Card does nothing for fluids). With an **Overflow
  Destruction Card** what does not fit into the segment is destroyed; a tank that holds another fluid or is at another
  temperature takes nothing and destroys nothing.
* **Temperature** (issue #159 of ME Network, see "Fluids"): the segment's fluid is storage at the temperature it has:
  a tank of steam at 400 °C is "Steam (400 °C)" in the terminal, and what is taken from it leaves at 400 °C. The
  network puts a fluid into the tank only while the tank is empty or holds that fluid at the same temperature (whole
  degrees): steam at 15 °C never goes into the tank of hot steam, steam at 400 °C does. The window shows the
  temperature.
* Pumps and pipes change the segment without the network noticing at once: every bus looks at its segment about
  every quarter second (50 buses: every 1.75 s); taking out always checks the segment first, so no fluid is ever
  duplicated. Removing a pipe or tank of a segment is seen within a quarter second.
* Removing the bus or its tank takes the fluid out of the network at once; nothing is lost, the fluid stays in the
  tank.
* A bus facing an ME block (an ME Interface's sides too) does nothing. A machine's fluid box works as a small storage
  of its own (machines are not part of segments).
* **A fluid wagon** (issue #417) in front of the bus is its fluid storage while it stands there, like a cargo wagon on the
  item side: the network sees its fluid (at its temperature), puts fluid into it (only the fluid it holds, at that
  temperature, up to its capacity) and takes it out. When the train leaves, its fluid leaves the network; the next wagon
  that stops in front of the bus is read at the bus's next visit (within about two seconds). One wagon is one storage: a
  second bus on the same wagon is "shared".
* Settings (mode, priority, filters) are kept in blueprints, copied by settings paste and by cloning.

## ME Logistic Storage Bus

The **ME Logistic Storage Bus** (issue #506; tech ME Network; an ME Storage Bus, a storage chest and 2 advanced
circuits) makes a whole **vanilla logistic network** storage of the ME network: not one chest, but every chest of the
logistic network it stands in. It has no AE2 counterpart. It is a 1x1 block that is not rotated: place it **inside the
area of a logistic network** (the orange area of the roboports) and connect it to the ME network like any bus.

* **What it shows**: in the mode **Storage** (the default) what the network's **storage chests** hold, in every quality.
  The terminal shows it with the cells' items as one total; autocrafting, export buses, ME Interfaces, level maintainers
  and the circuit interface count it and take from it. Items that robots carry are not in a chest and not shown until
  they arrive.
* **Storing**: the network stores into the storage chests (the game picks the chest, as for a robot: a chest whose filter
  is another item is passed by) by the bus's **filters** and **priority**, together with the drives (see "Partitions and
  priorities"). Its **default priority is -100**: the drives are filled first, the logistic network takes what does not
  fit, and the network takes items out of the logistic network first. Give it a priority above the drives to make the
  logistic network the main storage.
* **Modes** (in its window): **Storage** (its storage chests: shown, taken from, stored into); **Storage and providers**
  (also shows and takes from the **active provider, passive provider and buffer chests**: the game counts these three
  together, so they come as one; the network takes from the storage chests first, then the passive providers, the
  active providers and the buffer chests, and stores only into storage chests); **Read only** (its storage chests are
  shown and taken from, the network never stores into them). Requester chests are never read.
* **Filters, filter mode, filter on extract, From contents, Clear and the upgrade cards** work as on the ME Storage Bus
  (above). "From contents" takes what the logistic network holds now, sorted by name, as many as there are filters. With
  an Overflow Destruction Card what does not fit into the storage chests is destroyed: give such a bus a low priority.
* **One bus per logistic network**: a second logistic storage bus in the same logistic network shows "Another ME
  Logistic Storage Bus already uses this logistic network" and does nothing; when two logistic networks join, the bus
  that was built first keeps the joined one. When the first bus is removed, the second takes over at its next look.
* **Changes**: robots, inserters and players change the chests without the network noticing at once. The bus reads the
  whole logistic network at its visits: about every half second while its contents change, less often while they do
  not, at the latest every two seconds (the setting "Longest wait of an idle storage bus"). Taking out always asks the
  logistic network first, so nothing is duplicated or promised from an empty chest. When a logistic network is split
  (a roboport removed between two parts) or its last roboport is removed, the bus follows at its next look; until then
  it hands out nothing from the part it lost. A bus outside every area shows "Stands in no logistic network".
* **Not shown or moved**: items that spoil (they come in a package of their own), tools (science packs), ammunition and
  repair packs (a partly used one could not be told from a whole one), items with tags or a label, items with an
  inventory or own data. **A damaged item** in a storage chest (a mined wall or turret with less than full health) is
  taken out by count like a whole one and comes out whole: the game's logistic network does not tell them apart. (The
  ME Storage Bus on a chest takes whole stacks only; a logistic network cannot be read stack by stack at this cost.)
* **What it costs**: a look reads the whole logistic network once (about 0.3 to 0.4 ms for a logistic network of 1000
  roboports and 500 storage chests holding 560 000 to 760 000 items); the looks have a budget of their own (map settings "Logistic storage bus
  visits per tick", at least 1, at most 2), `/me-stats` shows them as "Logistic storage buses". Numbers:
  `docs/PERFORMANCE.md`.
* Removing the bus takes the logistic network's items out of the ME network at once; nothing is lost, the items stay in
  the chests. Settings (mode, priority, filters, filter on extract) are kept in blueprints, copied by settings paste
  (between logistic storage buses) and by cloning; so is which cards it has (the cards themselves are items).
* Its picture and icon are its own (issue #518): the bus casing without a plate or arrows (it faces nothing), with orange
  corner marks (the logistic network's colour) and a yellow storage chest in the middle; its icon's badge is the storage
  bus's both-ways arrow in orange. With the texture mod it is AE2's storage bus with the same marks and chest on it
  (issue #515).
* It never stores into, shows or takes from the hidden chests of an **ME Logistic Interface** (below, issue #530): what
  lies there belongs to the ME network already, or is its stock offered to the robots.

## ME Logistic Interface

The **ME Logistic Interface** (issue #531; tech ME Network; an ME Interface, a storage chest, a passive provider chest and
2 advanced circuits) lets the **logistic robots** work with the ME network: robots take items the network offers, bring
what the network lacks and drop their trash into it. It has no AE2 counterpart. It is a solid 1x1 block (4 kW through the
ME Controller): place it **inside the area of a logistic network** and connect it to the ME network. Three **hidden
logistic chests** stand on its tile; you never see them, the robots do. Its window has three tabs.

* **Offer** (a hidden passive provider): rows of an item (with its quality) and an amount. The network keeps that amount
  in the chest; robots take from it for requester chests, construction (ghosts, repairs) and players' logistics. A new
  row offers one stack (a small stock limits how fast robots can take: a chest kept at 10 delivered about 9 items per
  second). Requester chests take from **active providers first, then storage chests, then passive providers**, so the
  base empties its own chests first and the ME stock is its **last source**. When a row shrinks or goes, the network takes
  back what no robot has reserved yet. A row is filled only from what ME holds outside an **ME Logistic Storage Bus** of the
  same logistic network (issue #540): the base's own storage chests stay where they are. With a **Crafting Card** an
  offer row the network cannot fill that way starts a crafting job, as on the ME Interface.
* **Request** (a hidden requester): rows "**keep this many in the network**": the item and a target. The robots are asked
  for the target less what the whole network holds (drives, storage buses, also a logistic storage bus's chests) less what
  lies in the requester or is on its way; at the target the request is 0. Each row shows what it asks for now.
* **Request what crafting lacks** (issue #532; a switch under the request rows, **on** by default): when a **level
  maintainer** or a **Crafting Card** (ME Interface, export bus, this block) cannot start its crafting job because the
  network lacks raw ingredients (the maintainer says "missing"), the interface asks the robots for them too: what the
  failed starts lacked together, less what arrived since, less what lies in the requester or is on its way, the largest
  needs first, at most 20 items (map setting "ME Logistic Interface: items it asks for what crafting lacks, at most").
  The items go into the network at the next visit, and the maintainer's or card's next try (every 5 seconds) starts the
  job. **Per logistic network and ME network only the first interface** (the one built first) with the switch on asks;
  the others say so. Items that an interface of the logistic network **offers** are left out (the loop guard), and so
  are the interface's own request rows. A job never waits for what the network lacks: it does not start at all, so this
  follows the starts that failed. What they lacked is dropped when the job starts, the target is reached, or nobody has
  tried for two tries. The list below the switch shows what it asks for now.
* **Automatic mode** (issue #537; the switch at the top of the window, **on** for a newly built block, off for a block
  built before): the block works without rows. The rows still apply on top, and an item that a row of the logistic
  network names is left to that row.
  * **Offer**: it reads what the **requester points** of its logistic network want (requester chests, rocket silos,
    players' and vehicles' logistics): per item the requests less what lies there less what robots bring now. Of that, what
    the logistic network **cannot supply itself** (its storage and provider chests, without the ME Logistic Interfaces'
    own chests) is offered, as far as the ME network has it (not counting what an ME Logistic Storage Bus of the same
    logistic network shows: that is the base's own), at most **one stack** per item (map setting "ME Logistic
    Interface: stacks offered per item"). So the base's own chests are used first, and what ME offers is not counted as the
    base's supply (else it would cover the demand, the demand would vanish and ME would take the stock back). When the
    demand of an item is gone, its stock stays for **two rounds** (robots may be on their way), then what no robot reserved
    goes back into the network.
  * **Construction** (issue #538): what the construction robots of the logistic network need counts as demand too: **ghosts**
    of buildings and tiles (a pasted blueprint; a ghost left by a destroyed building), buildings marked with the **upgrade
    planner** (the item of the new building) and **module requests** (item request proxies, and the modules a ghost asks
    for). They are counted when they are made (the game's events) and dropped when they are built, cancelled, mined or
    destroyed; only in logistic networks with a block in Automatic mode (whose construction area they stand in). What the
    logistic network cannot supply itself is offered like the requesters' demand, at the block nearest to them, so the
    robots fetch it from there. As a safety net the block also looks through the construction area of one roboport after the
    other, a quarter per step (map setting "construction areas rescanned per second", 10; about 0.13 ms per area): that
    finds ghosts another mod made without telling the game's events and module requests that were partly served; in the
    first round after a logistic network got its first automatic block it also finds buildings marked for upgrade before. The window says how many items
    construction needs there. The count is kept in the save, so every player of a multiplayer game sees the same.
  * **The ME network first**: an item that an ME block waits for (a parked export bus, an interface, a level maintainer, a
    crafting start that lacked it) is not offered while it waits; if it was, it goes back at once. The window counts these
    items.
  * **Asks**: for what ME blocks wait for (the same list) and what crafting lacks (above), **one stack** per item and only
    while the logistic network has the item outside the ME Logistic Interfaces' chests (otherwise the request would only
    fill the requester). In Automatic mode the switch "Request what crafting lacks" does not apply: the block always asks.
    Only the first block of a logistic network and ME network asks, a block in Automatic mode before one in Manual mode.
  * **Several blocks** in one logistic network: the first one in Automatic mode (built first) reads the requests and
    decides; the stock of an item goes to the block **nearest to the requester with the largest demand** for it (the
    robots fly less).
  * **Unknown items and room**: a request for an item the game does not know is skipped and counted in the window (a
    safety net: Factorio 2.1 drops such requests itself when the mod of the item is removed). A stock that does not fit
    into the hidden chest (36 slots, less what the offer rows take) is left out, the largest demands first, and counted.
  * **What it costs**: the block reads 2 requester points per tick (map setting "ME Logistic Interface: requests read per
    tick"; about 25 microseconds each), one logistic network after the other: a base of 355 points is read in about 3
    seconds. Then it works out each requested item (a few microseconds each) and decides. `/me-stats` shows the points read
    as a queue of their own. The list of points is taken again every 10 seconds and when a requester is built.
* **Accept** (a hidden storage chest): robots drop **trash and surplus** there like into any storage chest. "**Accept
  trash**" is on by default; off, the chest takes nothing. A **filter** item makes it a filtered storage chest: robots
  prefer it for that item (handy to lead a sorting line into the network), and then it takes only that item.
* **Taken in**: at each visit everything in the requester (also its trash) and in the storage chest goes into the
  network. What the network cannot store stays where it is and the window says "ME full". Items robots reserved in the
  storage chest for a pickup stay for them. A robot's drop raises no event: an interface that moved something comes back
  after half a second, an idle one less and less often, at the latest after the idle limit (5 seconds by default).
* **Loop guard**: robots carry an item between a requester and a passive provider on the same tile in a circle. So **per
  logistic network an item is either offered or requested**, across all its ME Logistic Interfaces: a request row of an
  item that an interface of the same logistic network offers is **red** and asks for nothing (the status line counts
  them). What an interface takes in never goes into an ME Logistic Storage Bus of the same logistic network.
* **Rows and cards**: 9 rows on each tab, 9 more per **Interface Capacity Card** (up to 36); a **Crafting Card** (above).
  Items that spoil, items with tags or a label, tools and ammunition cannot be rows (the network does not store spoiling
  items yet); spoiling trash stays in the storage chest.
* The window also shows its **logistic network** (or that it stands in none: then it offers and requests nothing), what
  each chest holds now, the card slots and the cards it waits for.
* **Mined**: the contents of its chests go into the network (without a working network into your inventory, as the mined
  block's contents); **destroyed** or removed by a script: they are spilled where it stood. Rows, switch, filter and cards
  are kept in **blueprints**, **settings paste** and **clones**.
* **What it costs**: a visit reads its three chests and works out its rows; the visits have a budget of their own (map
  settings "ME Logistic Interface visits per tick", at least 2, at most 8), `/me-stats` shows them as "ME Logistic
  Interfaces". Numbers: `docs/PERFORMANCE.md`.
* Its picture and icon: the casing with the orange logistic marks and its three chests, red (offer), blue (request) and
  yellow (accept).

## Recipes (standalone)

On its own, ME Network uses **AE2's recipes** (modern AE2; AE2-Unofficial for its own cards) with AE2's ingredients and
counts (issue #233). Each AE2 material is replaced by one vanilla item:

| AE2 | Stand-in |
|---|---|
| iron ingot | iron plate |
| copper ingot, gold ingot | copper plate |
| diamond | processing unit |
| redstone, glowstone, fluix crystal, fluix dust, wool | copper cable |
| certus quartz | stone |
| glass, quartz glass, quartz fiber | plastic bar |
| sky stone (block, dust) | stone brick |
| logic processor | electronic circuit |
| calculation processor | advanced circuit |
| engineering processor | processing unit; **in the ME Controller and the ME Drive an advanced circuit**, so the network still comes right after advanced circuits |
| annihilation core, formation core | electronic circuit |
| illuminated panel | small lamp |
| piston | fast inserter |
| redstone torch | decider combinator |
| crafting table | assembling machine 1 |
| wireless receiver | radar |
| dense energy cell | 4 batteries |
| ender dust, ender pearl | electronic circuit |
| book | constant combinator |

The recipes that follow:

| Item | Recipe | AE2 |
|---|---|---|
| Fluix cable (4) | a plastic bar, 2 copper cables | a quartz fiber, 2 fluix crystals -> 4 |
| ME Controller | 4 stone bricks, 4 copper cables, an advanced circuit | 4 smooth sky stone, 4 fluix crystals, an engineering processor |
| ME Interface | 4 iron plates, 2 plastic bars, 2 electronic circuits | 4 iron, 2 glass, an annihilation and a formation core |
| ME Terminal | 3 electronic circuits, a small lamp | a formation and an annihilation core, a logic processor, an illuminated panel |
| ME Chest | 2 plastic bars, an ME Terminal, 2 fluix cables, 2 iron plates, a copper plate | 2 glass, a terminal, 2 fluix cables, 2 iron, a copper |
| ME Drive | 4 iron plates, 2 advanced circuits, 2 fluix cables | 4 iron, 2 engineering processors, 2 fluix cables |
| Storage housing | 2 plastic bars, 3 copper cables, 2 iron plates, a copper plate | 2 quartz glass, 3 redstone, 2 iron, a copper |
| 1k storage component | 4 copper cables, 4 stone, an electronic circuit | 4 redstone, 4 certus quartz, a logic processor |
| 4k / 16k / 64k component | 3 of the tier below, an advanced circuit, a plastic bar, 4 copper cables | 3 of the tier below, a calculation processor, a quartz glass, 4 redstone (4k) or glowstone |
| 256k component | 3 64k components, an advanced circuit, a plastic bar, 4 stone bricks | ... 4 sky stone dust |
| 1024k / 4096k / 16384k component (issue #414) | 3 of the tier below, an advanced circuit, a plastic bar, 4 stone bricks | 3 of the tier below, an engineering and a logic processor, 4 glowstone (AE2-Unofficial) |
| ME Singularity Storage Cell (issue #414) | 8 16384k components, 4 ME Quantum Bridges, 4 accumulators, a storage housing | 8 Quantum cells (each 4 16384k components, 4 quantum rings, a dense energy cell) around a matter condenser (AE2-Unofficial) |
| Storage cell | a component and a housing | the same |
| Fluid storage cell | a component, 2 plastic bars, 3 copper cables, 3 copper plates | a component in a fluid cell housing (2 quartz glass, 3 redstone, 3 copper) |
| ME Singularity Fluid Storage Cell (issue #562) | the ME Singularity Storage Cell's ingredients and a pump | none in AE2-Unofficial (the item Singularity cell's idea) |
| Void ME Storage Cell | 2 plastic bars, 3 copper cables, an electronic circuit, 3 iron plates | 2 quartz glass, 3 redstone, an ender pearl, 3 iron (AE2-Unofficial) |
| Void ME Fluid Storage Cell | 2 plastic bars, 3 copper cables, an electronic circuit, 3 copper plates | (AE2-U's void cell takes fluids too; this one has the fluid cell housing's copper) |
| ME Import / Export Bus | an electronic circuit, 2 iron plates, a fast inserter | an annihilation (import) or formation core (export), 2 iron, a piston |
| ME Storage Bus | an ME Interface, 2 fast inserters | an interface, 2 pistons |
| ME Logistic Storage Bus (issue #506) | an ME Storage Bus, a storage chest, 2 advanced circuits | (not in AE2) |
| ME Logistic Interface (issue #531) | an ME Interface, a storage chest, a passive provider chest, 2 advanced circuits | (not in AE2) |
| ME IO Port | an ME Drive, 2 fluix cables, 2 iron plates, an advanced circuit (no stand-in for the glass: the plastic bar is not made with Gregtorio Continued, which gives the block its own recipe) | 3 glass, 2 fluix crystals, a drive, 2 iron, an engineering processor |
| ME Pattern Provider | 4 iron plates, 2 assembling machines 1, 2 electronic circuits | 4 iron, 2 crafting tables, an annihilation and a formation core |
| ME P2P Tunnel - Items, - Fluids (issue #629) | 3 iron plates, a processing unit, 3 copper cables; one kind from the other (1 to 1) | the ME P2P Tunnel: 3 iron, an engineering processor, 3 fluix crystals (AE2-Unofficial); attuned with a chest or a bucket |
| ME Pattern Terminal | an ME Terminal, an assembling machine 1, an advanced circuit, a processing unit | a crafting terminal (terminal, crafting table, calculation processor), an engineering processor |
| ME Interface Terminal | an ME Terminal, an ME Interface, a processing unit | an illuminated panel, an interface, an engineering processor (GTNH: an ME Terminal, an ME Interface, an engineering processor) |
| Blank Pattern (2) | 2 plastic bars, 3 copper cables, a stone, 2 iron plates, a copper plate | 2 quartz glass, 3 glowstone, a certus quartz, 2 iron, a copper -> 2 |
| ME Molecular Assembler | 4 iron plates, 2 plastic bars, 2 electronic circuits, an assembling machine 1 | 4 iron, 2 quartz glass, an annihilation and a formation core, a crafting table |
| Crafting unit | 4 iron plates, 2 advanced circuits, 2 fluix cables, an electronic circuit | the same |
| Crafting storage, co-processing unit | a crafting unit and a component, a processing unit | the same |
| Crafting monitor | a crafting unit, a decider combinator, an advanced circuit, a small lamp | a crafting unit and a storage monitor (level emitter: redstone torch, calculation processor; illuminated panel) |
| ME Cell Workbench | 2 copper cables, an advanced circuit, 5 iron plates, a wooden chest | 2 wool, a calculation processor, 5 iron, a wooden chest |
| ME Wireless Access Point | a radar, an advanced circuit, a fluix cable | a wireless receiver, a calculation processor, a fluix cable |
| Wireless Booster (2) | a copper cable, a stone, an electronic circuit, 3 iron plates | a fluix dust, a certus quartz, an ender dust, 3 iron -> 2 |
| Wireless ME Terminal | a radar, an ME Terminal, 4 batteries | a wireless receiver, a terminal, a dense energy cell |
| ME Charger | 5 iron plates, 2 copper plates | 5 iron, 2 copper |
| View Cell (issue #440) | a storage housing, a stone | a certus quartz crystal, a storage housing (AE2-Unofficial, shapeless) |

The cards are in **Upgrade cards**. Not in AE2, kept as they were (with the stand-ins): the underground cable (8 fluix
cables, 2 iron plates -> 2), the level maintainer, the circuit interface, the Interface Capacity Card and the wireless
module. The technologies need what their recipes take: ME Network also needs Lamp and Fast inserter, ME Autocrafting and
ME Upgrade Cards need Circuit network, ME Wireless needs Radar and ME Singularity Storage Electric energy
(accumulators); the Superluminal Speed Card (a 1024k component) comes with ME 1024k Storage (issue #594).

### With Krastorio 2

With Krastorio 2 (issue #593; `prototypes/compat/krastorio2.lua`, the startup setting "Krastorio 2 recipes and technologies",
not with Gregtorio Continued) every AE2 material whose stand-in has a Krastorio 2 counterpart takes that, with AE2's counts.
The processors (electronic circuit, advanced circuit, processing unit), the lamp, the combinators and the machines stay:
Krastorio 2 makes them dearer itself. No ME recipe takes printed silicon itself (in AE2 it goes into the processors), so
Krastorio 2's silicon is not used.

| AE2 | Stand-in | With Krastorio 2 |
|---|---|---|
| certus quartz | stone | quartz |
| glass, quartz glass, quartz fiber | plastic bar | glass (also the 3 glass of the ME IO Port and the 4 quartz glass of the ME Quantum Bridge's chamber, which had no stand-in) |
| fluix crystal, fluix dust | copper cable | a quartz and the copper cable |
| annihilation core, formation core | electronic circuit | automation core |
| piston | fast inserter | inserter parts |
| smooth sky stone (ME Controller) | stone brick | stone brick (the controller stays at red and green science) |
| sky stone dust (256k and 1024k components) | stone brick | imersite powder |
| glowstone (64k component, blank pattern) | copper cable | rare metals (the 16k component keeps the copper cable: it comes with the first technology) |
| diamond (Advanced Card) | processing unit | rare metals |
| dense energy cell (wireless terminal and module, Singularity cells) | batteries, accumulator | lithium-sulfur battery (one for AE2's one cell; the wireless module's 10 batteries: 3) |
| quantum ring (ME Quantum Bridge) | battery (its energy cell) | AI core |
| the 4096k and 16384k components' material | stone brick | imersium plate, energy control unit |
| matter condenser (Singularity cells) | (the bridges) | a charged matter stabilizer more |
| the crafting accelerators 256x to 4096x (ME Crafting Accelerators 2) | - | an energy control unit more |

The recipes that change (the others keep their ingredients: cells, crafting storages and units, the blocks that are not in
AE2, most cards):

| Item | Recipe with Krastorio 2 |
|---|---|
| Fluix Cable | 1 glass, 2 quartz, 2 copper cable |
| ME Controller | 4 stone brick, 4 quartz, 4 copper cable, 1 advanced circuit |
| ME Interface | 4 iron plate, 2 glass, 2 automation core |
| ME Terminal | 2 automation core, 1 electronic circuit, 1 small lamp |
| ME Chest | 2 glass, 1 ME Terminal, 2 Fluix Cable, 2 iron plate, 1 copper plate |
| Basic Storage Housing | 2 glass, 3 copper cable, 2 iron plate, 1 copper plate |
| ME 1K Storage Component | 4 copper cable, 4 quartz, 1 electronic circuit |
| ME 4K Storage Component | 3 ME 1K Storage Component, 1 advanced circuit, 1 glass, 4 copper cable |
| ME 16K Storage Component | 3 ME 4K Storage Component, 1 advanced circuit, 1 glass, 4 copper cable |
| ME 64K Storage Component | 3 ME 16K Storage Component, 1 advanced circuit, 1 glass, 4 rare metals |
| ME 256k Storage Component | 3 ME 64K Storage Component, 1 advanced circuit, 1 glass, 4 imersite powder |
| ME 1024k Storage Component | 3 ME 256k Storage Component, 1 advanced circuit, 1 glass, 4 imersite powder |
| ME 4096k Storage Component | 3 ME 1024k Storage Component, 1 advanced circuit, 1 glass, 4 imersium plate |
| ME 16384k Storage Component | 3 ME 4096k Storage Component, 1 advanced circuit, 1 glass, 4 energy control unit |
| ME Singularity Storage Cell | 8 ME 16384k Storage Component, 4 ME Quantum Bridge, 4 lithium-sulfur battery, 1 Basic Storage Housing, 1 charged matter stabilizer |
| ME Import Bus | 1 automation core, 2 iron plate, 1 inserter parts |
| ME Export Bus | 1 automation core, 2 iron plate, 1 inserter parts |
| ME Storage Bus | 1 ME Interface, 2 inserter parts |
| Void ME Storage Cell | 2 glass, 3 copper cable, 1 electronic circuit, 3 iron plate |
| Void ME Fluid Storage Cell | 2 glass, 3 copper cable, 1 electronic circuit, 3 copper plate |
| ME IO Port | 1 ME Drive, 2 Fluix Cable, 2 iron plate, 1 advanced circuit, 3 glass |
| ME Quantum Bridge | 32 iron plate, 20 electronic circuit, 8 processing unit, 8 AI core, 32 Fluix Cable, 4 glass |
| ME Pattern Provider | 4 iron plate, 2 assembling machine 1, 2 automation core |
| ME P2P Tunnel - Items, - Fluids | 3 iron plate, 1 processing unit, 3 quartz, 3 copper cable |
| ME Blank Pattern | 2 glass, 3 rare metals, 1 quartz, 2 iron plate, 1 copper plate |
| ME Molecular Assembler | 4 iron plate, 2 glass, 2 automation core, 1 assembling machine 1 |
| ME 256x Crafting Accelerator | 4 ME 64x Crafting Accelerator, 1 energy control unit |
| ME 1024x Crafting Accelerator | 4 ME 256x Crafting Accelerator, 1 energy control unit |
| ME 4096x Crafting Accelerator | 4 ME 1024x Crafting Accelerator, 1 energy control unit |
| ME 1k Fluid Storage Cell | 1 ME 1K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 4k Fluid Storage Cell | 1 ME 4K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 16k Fluid Storage Cell | 1 ME 16K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 64k Fluid Storage Cell | 1 ME 64K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 256k Fluid Storage Cell | 1 ME 256k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 1024k Fluid Storage Cell | 1 ME 1024k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 4096k Fluid Storage Cell | 1 ME 4096k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 16384k Fluid Storage Cell | 1 ME 16384k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME Singularity Fluid Storage Cell | 8 ME 16384k Storage Component, 4 ME Quantum Bridge, 4 lithium-sulfur battery, 1 Basic Storage Housing, 1 pump, 1 charged matter stabilizer |
| Advanced Card | 2 rare metals, 3 iron plate, 1 copper cable, 1 advanced circuit |
| Capacity Card | 1 Basic Card, 1 quartz |
| Acceleration Card | 1 Advanced Card, 1 quartz, 1 copper cable |
| View Cell | 1 Basic Storage Housing, 1 quartz |
| Wireless Booster | 2 quartz, 1 copper cable, 1 electronic circuit, 3 iron plate |
| Wireless ME Terminal | 1 radar, 1 ME Terminal, 1 lithium-sulfur battery |
| ME Wireless Terminal Module | 1 Wireless ME Terminal, 3 lithium-sulfur battery, 2 processing unit |

The ME Molecular Assembler is made again after Krastorio 2's changes, from the assembling machine 2's item categories at
that point (without Krastorio 2: the same; Krastorio 2's own machine categories such as crushing or electrolysis are never
the assembling machine 2's), so it crafts Krastorio 2's assembler recipes such as the automation core.

#### Krastorio 2's buildings

Tested with Krastorio 2 loaded (issue #595, the runtime test `krastorio2.lua`), nothing of ME Network names them: the
warehouses and strongboxes of every kind are chests for the import, export and storage bus and the ME Interface
(containers and logistic containers: a storage bus on a requester warehouse shows and takes its contents); the big and huge
storage tanks are tanks for the fluid side of the buses; the advanced lab takes science packs from an export bus as the
vanilla lab does, and the research server is a crafting machine (an export bus fills its recipe's ingredients). Matter
(`kr-matter`) is a fluid like any other: it is kept in fluid cells, an export bus fills it into a matter associator and an
import bus takes it out of a matter plant, at its temperature (25 degrees). Krastorio 2's steel pipe and steel pipe to
ground connect to the sides of an ME Interface (and an ME Chest) where a vanilla pipe does: Krastorio 2 lets every fluid
box but a pipe's take its steel pipes.

#### Technologies with Krastorio 2

With Krastorio 2 the storage ladder follows its science tiers (issue #594): up to 256k the vanilla packs as without it, 1024k
on utility science, 4096k with the matter tech card, 16384k with the advanced tech card and the Singularity cells with the
singularity tech card, each with the Krastorio 2 technology whose items its recipes take as a prerequisite. Counts and times
follow Krastorio 2's technologies of the same tier. Production and utility science need Krastorio 2's Advanced lab, the
tech cards its Singularity lab: nothing ME Network has to do. Krastorio 2 itself takes red to blue out of every technology
that needs its higher cards; the ME technologies of those tiers name only the tier's packs anyway. Krastorio 2 does not support
Space Age: with it, its optimization tech card (the space science pack) needs space research data that no rocket
brings, so its singularity tech card cannot be researched; there the ME Singularity technologies stay on the advanced tier
(production, utility, matter and advanced tech cards).

| Technology | Without Krastorio 2 | With Krastorio 2 | Krastorio 2 prerequisite added |
|---|---|---|---|
| ME Network | 300 × 30 s, red, green | 250 × 30 s, red, green | Silicon processing |
| ME 64k Storage | 400 × 30 s, red to blue | 250 × 30 s, red to blue | Rare metal processing |
| ME Upgrade Cards | ME 64k Storage's | ME 64k Storage's |  |
| ME Level Emitter (issue #679) | 200 × 30 s, red, green | 200 × 30 s, red, green |  |
| ME Autocrafting, ME Automation | 500 × 30 s, red to blue | 300 × 30 s, red to blue |  |
| ME Fluid Storage | 400 × 30 s, red to blue | 250 × 30 s, red to blue |  |
| ME Wireless | 500 × 30 s, red to blue | 250 × 30 s, red to blue | Lithium-sulfur battery (instead of Battery) |
| ME Wireless Link | 400 × 30 s, red to blue | 200 × 30 s, red to blue |  |
| ME 256k Storage, ME Fluid 256k Storage | 600 × 30 s, red to production | 350 × 60 s, red to production | Quarry minerals extraction (256k) |
| ME Co-Processing | 800 × 30 s, red to production | 350 × 60 s, red to production |  |
| ME 1024k Storage, ME Fluid 1024k Storage | 800 × 30 s, red to utility | 500 × 60 s, red to utility | AI core (1024k) |
| ME Quantum Crafting, ME Crafting Accelerators | 1000 × 30 s, red to utility | 500 × 60 s, red to utility | AI core |
| ME 1024k Crafting Storage | 1200 × 30 s, red to utility | 500 × 60 s, red to utility |  |
| ME Quantum Bridge | 1500 × 30 s, red to utility | 750 × 60 s, red to utility | Quantum computer |
| ME 4096k Storage, crafting and fluid | 1200 / 1600 / 1200 × 30 s, red to utility | 500 × 60 s, production, utility, matter tech card | Imersium processing (4096k) |
| ME 16384k Storage, crafting and fluid; ME Crafting Accelerators 2 | 1600 / 2000 / 1600 / 2500 × 30 s, red to utility | 500 × 45 s, production, utility, matter, advanced tech card | Energy control unit, Advanced tech card (16384k, accelerators 2) |
| ME Singularity Storage, ME Singularity Crafting Storage | 2500 / 3000 × 30 s, red to utility | 1000 × 60 s, production, utility, optimization, matter, advanced, singularity tech card (with Space Age: the advanced tier, see above) | Matter processing, Singularity tech card (storage) |

#### Krastorio 2 Spaced Out

Krastorio 2 Spaced Out (`Krastorio2-spaced-out`, issue #596) is an add-on of Krastorio 2 for Space Age (it needs Krastorio 2,
k2so-assets and Space Age). Every item the recipes above take has the same name there, so the recipes are the same. Its
upper tiers come in another order, and the technologies follow it:

| Technology | With Krastorio 2 Spaced Out |
|---|---|
| ME 4096k Storage, crafting and fluid | 500 × 60 s, production and utility (Spaced Out's imersium processing has no matter card) |
| ME 16384k Storage, crafting and fluid; ME Crafting Accelerators 2 | 500 × 45 s, production, utility, advanced tech card (its energy control unit comes after the advanced card, before the matter card) |
| ME Singularity Storage, ME Singularity Crafting Storage | 2000 × 60 s, production, utility, space, metallurgic, agricultural, electromagnetic, matter, advanced and singularity (as its matter cube and singularity beacon) |
| ME Quantum Bridge | 750 × 60 s, red to utility, after AI core (Spaced Out's quantum computer needs Aquilo's quantum processor; the bridge takes AI cores only) |

The others are as with Krastorio 2. The ME Quantum Bridge links networks on different planets without a limit; the runtime
test links a network on one surface with an ME Interface on Vulcanus.

### With Space Exploration

With Space Exploration (issue #703; 0.7.64 for Factorio 2.1; `prototypes/compat/space-exploration.lua`, the startup setting "Space
Exploration recipes and technologies", not with Gregtorio Continued) every AE2 material whose stand-in has a fitting Space
Exploration item takes that, with AE2's counts, and the technologies follow its science tiers. The rule is the one of the
Krastorio 2 compatibility: the processors (electronic circuit, advanced circuit, processing unit), the lamp, the
combinators and the machines stay, Space Exploration makes them dearer itself (its processing unit comes with the rocket
science pack). Space Exploration has no quartz and no core item, so certus quartz stays stone and the annihilation and
formation core the electronic circuit.

| AE2 | Stand-in | With Space Exploration |
|---|---|---|
| certus quartz | stone | stone (no quartz in Space Exploration) |
| glass, quartz glass, quartz fiber | plastic bar | glass (AAI Industry's; also the 3 glass of the ME IO Port and the 4 quartz glass of the ME Quantum Bridge's chamber, which had no stand-in) |
| fluix crystal, fluix dust | copper cable | copper cable |
| annihilation core, formation core | electronic circuit | electronic circuit |
| piston | fast inserter | electric motor (AAI Industry's) |
| sky stone dust of the 256k component | stone brick | data storage substrate (issue #712; Data cards, space science) |
| ... of the 1024k, 4096k, 16384k component | stone brick | blank data card (issue #712; the tiers are Space Exploration's Supercomputer 1, 2, 3) |
| glowstone (64k component, blank pattern) | copper cable | copper cable (before the rocket) |
| diamond (Advanced Card) | processing unit | processing unit (rocket science in Space Exploration) |
| dense energy cell (wireless terminal and module) | batteries | batteries |
| dense energy cell of the Singularity cells | accumulator | space accumulator |
| quantum ring (ME Quantum Bridge) | battery (its energy cell) | quantum processor (energy science 3); the bridge also takes a naquium cube (issue #714; deep space science 1) |
| matter condenser (Singularity cells) | (the bridges) | a naquium tessaract more (issue #709; deep space science 2) |
| the crafting accelerators | - | 4 holmium cable more in the 4x accelerator; a quantum processor more in the 256x, 1024x and 4096x accelerator |

The recipes that change (the others keep their ingredients: cells, crafting storages and units, the blocks that are not in
AE2, the cards):

| Item | Recipe with Space Exploration |
|---|---|
| Fluix Cable | 1 glass, 2 copper cable |
| ME Interface | 4 iron plate, 2 glass, 2 electronic circuit |
| ME Chest | 2 glass, 1 ME Terminal, 2 Fluix Cable, 2 iron plate, 1 copper plate |
| Basic Storage Housing | 2 glass, 3 copper cable, 2 iron plate, 1 copper plate |
| ME 4K Storage Component | 3 ME 1K Storage Component, 1 advanced circuit, 1 glass, 4 copper cable |
| ME 16K Storage Component | 3 ME 4K Storage Component, 1 advanced circuit, 1 glass, 4 copper cable |
| ME 64K Storage Component | 3 ME 16K Storage Component, 1 advanced circuit, 1 glass, 4 copper cable |
| ME 256k Storage Component | 3 ME 64K Storage Component, 1 advanced circuit, 1 glass, 4 data storage substrate |
| ME 1024k Storage Component | 3 ME 256k Storage Component, 1 advanced circuit, 1 glass, 4 blank data card |
| ME 4096k Storage Component | 3 ME 1024k Storage Component, 1 advanced circuit, 1 glass, 4 blank data card |
| ME 16384k Storage Component | 3 ME 4096k Storage Component, 1 advanced circuit, 1 glass, 4 blank data card |
| ME Singularity Storage Cell | 8 ME 16384k Storage Component, 4 ME Quantum Bridge, 4 space accumulator, 1 Basic Storage Housing, 1 naquium tessaract |
| ME Import Bus | 1 electronic circuit, 2 iron plate, 1 electric motor |
| ME Export Bus | 1 electronic circuit, 2 iron plate, 1 electric motor |
| ME Storage Bus | 1 ME Interface, 2 electric motor |
| Void ME Storage Cell | 2 glass, 3 copper cable, 1 electronic circuit, 3 iron plate |
| Void ME Fluid Storage Cell | 2 glass, 3 copper cable, 1 electronic circuit, 3 copper plate |
| ME IO Port | 1 ME Drive, 2 Fluix Cable, 2 iron plate, 1 advanced circuit, 3 glass |
| ME Quantum Bridge | 32 iron plate, 20 electronic circuit, 8 processing unit, 8 quantum processor, 32 Fluix Cable, 4 glass, 1 naquium cube |
| ME Blank Pattern | 2 glass, 3 copper cable, 1 stone, 2 iron plate, 1 copper plate |
| ME Molecular Assembler | 4 iron plate, 2 glass, 2 electronic circuit, 1 assembling machine 1 |
| ME 4x Crafting Accelerator | 4 ME Crafting Co-Processing Unit, 4 holmium cable |
| ME 256x Crafting Accelerator | 4 ME 64x Crafting Accelerator, 1 quantum processor |
| ME 1024x Crafting Accelerator | 4 ME 256x Crafting Accelerator, 1 quantum processor |
| ME 4096x Crafting Accelerator | 4 ME 1024x Crafting Accelerator, 1 quantum processor |
| ME 1k Fluid Storage Cell | 1 ME 1K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 4k Fluid Storage Cell | 1 ME 4K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 16k Fluid Storage Cell | 1 ME 16K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 64k Fluid Storage Cell | 1 ME 64K Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 256k Fluid Storage Cell | 1 ME 256k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 1024k Fluid Storage Cell | 1 ME 1024k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 4096k Fluid Storage Cell | 1 ME 4096k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME 16384k Fluid Storage Cell | 1 ME 16384k Storage Component, 2 glass, 3 copper cable, 3 copper plate |
| ME Singularity Fluid Storage Cell | 8 ME 16384k Storage Component, 4 ME Quantum Bridge, 4 space accumulator, 1 Basic Storage Housing, 1 pump, 1 naquium tessaract |

The ME Molecular Assembler is made again after Space Exploration's and AAI Industry's changes, from the assembling machine
2's item categories at that point. It never gets a `space-...` category (the space assembling machine's recipes): Space
Exploration makes a second, "grounded" prototype of a machine that has one and can stand on land and swaps the two when it
is built, and the assembler is one entity everywhere.

**The ME Space Molecular Assembler** (issue #711; with Space Exploration, also with the recipes setting off, not with
Gregtorio Continued) is the assembler for those recipes: the same block (one tile, item recipes only, five Acceleration
Cards, power through the ME Controller, a member of the network that carries it, served by the ME Pattern Providers next to
it) with the ME Molecular Assembler's categories, `space-crafting`, the category of Space Exploration's space assembling
machine (space transport belts and pipes, parts of the first space science packs), and `space-manufacturing`, the space
manufactory's (issue #729: its recipes without a fluid, 12 of them that fit a pattern in 0.7.64, blank data cards among
them; a recipe with a fluid needs the real manufactory next to an ME Pattern Provider, the assembler has no fluid
boxes). Its picture is the assembler's in a
blue tint. It is made from an ME Molecular Assembler, 2 heat shielding and 4 low density structure, and unlocked by **ME
Space Autocrafting** (after ME Autocrafting and Space Exploration's Space Assembling, at that technology's cost: 100 × 60 s
with red, green, blue and rocket science).

Where it stands (issue #729): on **space platform scaffold, space platform plating and spaceship floor**. Like Space
Exploration's own space machines it cannot be built on a planet. Space Exploration swaps every machine with a `space-...`
category on a ship for its "grounded" twin when the ship lands on a planet, by making a new entity and removing the old
one without an event; an ME block is known to its network by its entity, so that swap would take the assembler out of
the network and leave its Acceleration Cards to chance. The assembler therefore has no twin (its mask has the spaceship
layer while Space Exploration makes the twins and loses it in ME Network's last data stage), and the rule the twin
stands for is kept by the network: while the assembler stands **on the ground of a planet or moon** (its ship landed
there) it is switched off with the status "Works in space only", and on again within a second of the next launch. Its
cards, its place in the network and a job waiting for it stay as they are. An orbit, an asteroid belt, deep space and a
ship in flight are space.

#### Technologies with Space Exploration

Space Exploration's order of science is: red, green, blue; the **rocket science pack** (made on Nauvis, before the first
launch); the **space science pack** (the first one made in orbit); utility and production science (in orbit); the four
specialist lines 1 to 4 (astronomic and energy science on utility, material and biological science on production); deep
space science 1 to 4. An ME technology names the packs below its tier and the highest pack of a line, as Space
Exploration's own technologies do, and gets the Space Exploration technology whose item its recipes take as a
prerequisite. Counts and times are those of Space Exploration's technologies of the tier (100 × 60 s from rocket science
on, more for the upper tiers; its packs are dear, its counts small).

Where the tiers come from:

- **ME Network, the cells up to 16k, the level emitter:** untouched. A network is a logistics backbone and starts on
  Nauvis with red and green science.
- **64k and fluid storage: blue**, before the rocket. Without Space Exploration ME 64k Storage follows the processing unit;
  Space Exploration moved that behind rocket science, and no recipe of these two takes one, so the prerequisite is dropped.
- **Autocrafting, the cards, automation, wireless: rocket science.** Their recipes take processing units (the pattern
  terminals, the P2P tunnels, the Advanced Card, the advanced level emitter, the wireless module), which stay, so they
  follow the processing unit. That is still Nauvis: the rocket science pack needs no launch. ME Upgrade Cards, which
  without Space Exploration costs what ME 64k Storage costs, is its count and time with the rocket science pack.
- **The storage ladder from 256k: the data line** (issue #712; an ME storage component is data storage). Space
  Exploration's data line has two materials, the data storage substrate and the blank data card (both from its technology
  Data cards, space science; the card is made in the space manufactory), and four tiers of the machine that works on data
  cards, the space supercomputer. The components take those two instead of the cryonite rod and the heavy girder, bearing
  and composite of the material line (replaced, not a second recipe), and the tiers are the line's own:
  **256k** after Data cards (space science, the substrate); **1024k** after Supercomputer 1 (space science, blank data
  cards); **4096k** after Supercomputer 2 (energy science 3); **16384k** after Supercomputer 3 (energy, material and
  biological science 3). Supercomputer 4 (deep space 3) lies past the Singularity cells and gates nothing. The step from
  1024k to 4096k is the long one: Supercomputer 2 needs the quantum processor. ME Co-Processing stays at space science.
- **Quantum crafting and the crafting accelerators: energy science 1; the second accelerators: energy science 3.** The
  crafting storages take the storage component of their tier, so they need its packs and the energy pack of quantum
  crafting.
- **ME Quantum Bridge: deep space science 1** (issue #714; astronomic and energy science 3 before). It joins networks on
  any two surfaces at once and without a limit, items and fluids, which in Space Exploration is the work of:

  | Space Exploration's way between surfaces | Technology | Tier |
  |---|---|---|
  | cargo rocket (launch pad, landing pad), delivery cannon | 500 / 200 × 60 s | rocket science |
  | space elevator (a planet and its orbit) | 2000 × 60 s | energy 1, astronomic 1, material 2 |
  | spaceship | 200 × 60 s | astronomic 3 |
  | arcolink storage (instant, a few slots) | 5000 × 60 s behind Teleportation (10 000 × 60 s) | deep space 4 |

  At astronomic and energy science 3 the bridge came in the same tier as the spaceship, and with it a base needed no
  freighter from the moment it was researched: one bridge on a planet and one in its orbit replace the elevator, a pair
  per outpost replaces the ships and the rockets. Space Exploration prices an instant link at deep space 4. **Deep space
  science 1** is the tier after all four specialist lines are done: rockets, the elevator and ships have carried the base
  through four science tiers by then, the bridge is still three tiers below the arcolink (and is the stronger link), and it
  stays one tier below the Singularity cells (deep space 2), which take four bridges. Until then a network is one per
  surface, and what crosses surfaces crosses them Space Exploration's way, into an ME Storage Bus on a landing pad or an
  ME Interface. The recipe takes a **naquium cube** (the one the Singularity cells gave up for the tessaract, issue #709),
  so the technology follows Naquium cube and Quantum processor, 500 × 60 s as the naquium technologies.
  Its name has none of the words (`teleport`, `dimension`, `stargate`, `portal`) for which Space Exploration puts a
  technology behind its Teleportation technology and deep space science 4.
- **Singularity cells and the Singularity crafting storage: deep space science 2** (issue #709). The cells take a **naquium
  tessaract** (the naquium cube of deep space 1 before) and follow Space Exploration's technology Naquium tessaract, at
  its cost (500 × 60 s). Deep space 2 rather than 3: the tessaract is a deep space 2 item, and deep space 3 is the naquium
  processor and Supercomputer 4, which nothing of ME Network takes. The tessaract is folded with arcospheres in Space
  Exploration's own recipe; the cell's recipe is a plain one that takes the finished tessaract, so there is no arcosphere
  puzzle in a storage recipe. The ladder stays in step with the data line of the components (issue #712): 16384k at
  Supercomputer 3 (science 3 of three lines), then the ME Quantum Bridge and the tessaract for the cell that ends it.
  Space Exploration adds deep space science 1 to every technology with `singularity` in its name; the ME technologies
  are left out of that pass and set here.

ME Space Autocrafting (the ME Space Molecular Assembler, issue #711) exists only with Space Exploration: 100 × 60 s, red,
green, blue and rocket science, after ME Autocrafting and Space Assembling.

| Technology | Without Space Exploration | With Space Exploration | Space Exploration prerequisite added |
|---|---|---|---|
| ME Network | 300 × 30 s, red, green | the same |  |
| ME Level Emitter | 200 × 30 s, red, green | the same |  |
| ME 64k Storage | 400 × 30 s, red to blue | 400 × 30 s, red to blue | Chemical science pack (instead of Processing unit) |
| ME Fluid Storage | 400 × 30 s, red to blue | 400 × 30 s, red to blue |  |
| ME Upgrade Cards | ME 64k Storage's | 400 × 30 s, red to blue, rocket | Processing unit |
| ME Autocrafting | 500 × 30 s, red to blue | 200 × 60 s, red to blue, rocket | Processing unit |
| ME Automation, ME Wireless | 500 × 30 s, red to blue | 200 × 60 s, red to blue, rocket |  |
| ME Wireless Link | 400 × 30 s, red to blue | 100 × 60 s, red to blue, rocket |  |
| ME 256k Storage | 600 × 30 s, red to production | 100 × 60 s, red to blue, rocket, space | Space science pack, Data cards (instead of Production science pack) |
| ME Co-Processing, ME Fluid 256k Storage | 800 / 600 × 30 s, red to production | 100 × 60 s, red to blue, rocket, space |  |
| ME 1024k Storage, ME Fluid 1024k Storage | 800 × 30 s, red to utility | 100 × 60 s, red to blue, rocket, space | Supercomputer 1 (1024k; instead of Utility science pack) |
| ME 4096k Storage, ME Fluid 4096k Storage | 1200 × 30 s, red to utility | 200 × 60 s, to space, utility, energy 3 | Supercomputer 2 (4096k) |
| ME 16384k Storage, ME Fluid 16384k Storage | 1600 × 30 s, red to utility | 300 × 60 s, to space, utility, production, energy 3, material 3, biological 3 | Supercomputer 3 (16384k) |
| ME Quantum Crafting | 1000 × 30 s, red to utility | 100 × 60 s, to space, utility, energy 1 | Energy science pack 1 |
| ME Crafting Accelerators | 1000 × 30 s, red to utility | 100 × 60 s, to space, utility, energy 1 | Holmium cable |
| ME Crafting Accelerators 2 | 2500 × 30 s, red to utility | 300 × 60 s, to space, utility, energy 3 | Quantum processor |
| ME 1024k Crafting Storage | 1200 × 30 s, red to utility | 100 × 60 s, to space, utility, energy 1 |  |
| ME 4096k Crafting Storage | 1600 × 30 s, red to utility | 200 × 60 s, to space, utility, energy 3 |  |
| ME 16384k Crafting Storage | 2000 × 30 s, red to utility | 300 × 60 s, ME 16384k Storage's packs |  |
| ME Quantum Bridge | 1500 × 30 s, red to utility | 500 × 60 s, to space, utility, production, astronomic 4, energy 4, material 4, deep space 1 | Quantum processor, Naquium cube |
| ME Singularity Storage | 2500 × 30 s, red to utility | 500 × 60 s, to space, utility, production, astronomic 4, energy 4, material 4, deep space 2 | Naquium tessaract, Space accumulator (instead of Electric energy accumulators) |
| ME Singularity Crafting Storage | 3000 × 30 s, red to utility | 500 × 60 s, the same |  |

("to space": red, green, blue, rocket and space science. Space Exploration's postprocess mod drops a prerequisite that
another one implies, so the technology screen shows fewer arrows than this table has entries.)

#### Space Exploration with Krastorio 2

Space Exploration supports Krastorio 2 with a compatibility of its own, and so does ME Network. The Krastorio 2 file runs
first, the Space Exploration file on top of it:

- **Recipes:** Krastorio 2's early materials stay (quartz for certus quartz and in the fluix crystal, its glass, the
  automation core, inserter parts, rare metals for glowstone and the diamond of the Advanced Card, the lithium-sulfur
  battery of the wireless terminal and module). Where both files name a stand-in of the same recipe, Space Exploration's
  wins: the components from 256k (data storage substrate and blank data cards instead of imersite powder, imersium
  plate and the energy control unit), the ME Quantum Bridge (quantum processors instead of AI cores), the Singularity
  cells (space accumulators and a naquium tessaract instead of lithium-sulfur batteries and a charged matter stabilizer), the
  second accelerators (a quantum processor instead of an energy control unit).
- **Technologies:** ME Network keeps Krastorio 2's (250 × 30 s, after silicon processing); every technology from ME 64k
  Storage on is Space Exploration's of the table above, with the Krastorio 2 prerequisite whose item a recipe still takes
  (Rare metal processing for ME 64k Storage, Lithium-sulfur battery for ME Wireless). Space Exploration reorders
  Krastorio 2's upper tiers itself (its matter, advanced and singularity cards come with its own packs), and its tiers are
  the ones a player of both mods follows.

`devcheck.py check --base-only` is run with Space Exploration, with Krastorio 2 and with both.

#### In space, on spaceships, across surfaces

- **Building in space.** Every ME block can be built on Space Exploration's space platform scaffold, space platform
  plating and spaceship floor, and nothing is forbidden on land. Space Exploration keeps assembling machines, underground
  pipes, storage tanks and most chests out of space unless their prototype says `se_allow_in_space`; every entity of this
  mod says so (`prototypes/compat/space-exploration-early.lua`, also with the recipes setting off).
- **Power.** An ME network takes its power where its ME Controller stands, from the electric network of that surface: in
  space from space solar panels or whatever feeds the poles there, like any other machine. The ME Quantum Bridge and the ME
  Wireless Link draw at their own place.
- **Spaceships.** Space Exploration flies a spaceship by cloning everything on its floor onto another surface and removing
  the originals in the same tick, at the launch and again at the landing. For ME Network a clone is a copy with the
  settings of its source and nothing in it, and a block removed by a script drops what it holds; a block that is cloned
  and removed in the same tick is therefore taken as moved (`scripts/fork-me-move.lua`): the cells of its drives, ME
  Chests and ME IO Ports with their contents, the patterns of its providers, every card, the slots of the ME Cell
  Workbench and the pattern terminals, the view cells of its terminals, a terminal in a charger and what its P2P tunnels
  carry go to the block at the new place; filters, rows, priorities, frequencies and the other settings are there as for
  any clone. What the game clones itself arrives with it: the chest of an ME Interface, the fluid in its sides and in an
  ME Chest, the chests of an ME Logistic Interface. A Wireless ME Terminal linked to the ship's controller stays linked.
  An ME Logistic Interface and an ME Logistic Storage Bus on a ship work in the logistic network of the ship's roboport
  wherever it is (issue #707): after a move they find the roboport's network of the new place at their next visit, what
  the interface's three chests held arrives once, and robots that are in the air during the move finish their deliveries.
  A crafting job that runs while the ship launches or lands flies along (issue #704): it goes on running on the Crafting
  CPU at the new place in its mode, the pattern machines keep the work they were given, and the level maintainer, the
  Crafting Card or the ME Logistic Interface that asked for it still waits for that job. Nothing has to be finished or
  cancelled before a launch. (A CPU that does not arrive whole, because only a part of it stood on the ship, pauses its
  job, which then takes the next CPU that fits, as when a CPU is rebuilt.)
- **Zone names** (issue #713). With Space Exploration every place the mod names a surface says its zone ("Nauvis Orbit",
  "Calidus Asteroid Belt") or, for a spaceship in flight, the ship's name as Space Exploration shows it, instead of the
  game's internal name ("nauvis", "spaceship-3"): the ME Interface Terminal's list (each block's position with its
  place), the status line of the ME Quantum Bridge and the ME Wireless Link (where the other end stands), the ME P2P
  tunnel's input, `/me-stats`, and after the map marker of every message (a provider that waits for blank patterns, a
  drive that vanished, "Where is it?", the Wireless ME Terminal's tooltip). The zone comes from Space Exploration's
  remote interface (`get_zone_from_surface_index`), called only when Space Exploration is active and has that function,
  inside `pcall`, and kept for 10 seconds per surface (`scripts/fork-me-place.lua`), so a window that refreshes every
  second asks once in ten. Without Space Exploration, or when the call fails, everything shows the surface's name as
  before.
- **Core mining** (issue #710). Space Exploration's core miner gives core fragments without end and drops them on the
  tile in front of its output, as a mining drill does. Three ways to put it on an ME network:
  - an **ME Interface on the output tile**: the interface is a chest to the game, the miner fills it directly, and what
    lies in an interface that is no row of it goes into the network at its next visit (no belt, no inserter);
  - a chest on the output tile with an **ME Import Bus** (the fragments move into the network) or an **ME Storage Bus**
    (they stay in the chest and count as network storage);
  - with several miners, a belt to one chest with a bus, as with any ore.

  **Core fragment processing** (the pulveriser, 20 fragments into up to a dozen products, some of them by chance, some
  recipes with a fluid):
  - kept running: an **ME Export Bus** with the fragment as its filter on the pulveriser fills it (set the pulveriser's
    recipe), and an **ME Storage Bus on the pulveriser** makes its output slots network storage: everything the recipe
    leaves there shows in the terminal and is taken out of the machine when the network needs it. This storage is to take
    from only, the network never stores into a machine's output; it works on the machine of core fragment processing
    alone (a storage bus on another crafting machine is what it was: its fluid boxes, or nothing). An **ME Import Bus** on
    the pulveriser moves the products into the drives instead. A fluid product or ingredient goes through a second bus on
    a pipe or tank of the pulveriser, or through pipes.
  - on demand: an **ME Pattern Provider next to the pulveriser** with a crafting pattern of the fragment recipe (the
    ME Pattern Terminal encodes it from the recipe). A job for one product runs the recipe as often as its expected yield
    says, every other product goes into the network.

  **Products that come by chance** (issue #710; a fragment recipe's product at 30 %, any recipe with a probability or a
  range). The crafting plan counts such a product at its expected yield (amount × probability, a range at its mean) and
  runs the recipe that often; all the other products of the runs go into the network, as byproducts always did. Chance
  may give less than expected: when the runs are done and the job has made less of its item than was asked for, it adds
  the runs the shortfall needs (again at the expected yield), takes their ingredients from the network's stock, and goes
  on. So the job is done when the requested amount is there; what chance gives beyond it goes into the network. A job
  ends with less than asked for only when the network has no more of an ingredient for those runs (nothing is crafted
  for them, the plan is not made again) or after 8 such rounds (a product at a tiny chance must not hold a Crafting CPU
  for ever; a level maintainer or a Crafting Card asks again). Only the job's own item is topped up this way; a part made
  on the way that came short is taken from the network's stock as before. A processing pattern is not affected: its
  rows are amounts every run gives.
- **Surfaces.** An ME Wireless Access Point reaches players on its own surface only; the ME Wireless Link joins blocks on
  one surface. The **ME Quantum Bridge** joins two networks on any two surfaces without a limit: a planet and its orbit,
  an asteroid field, a spaceship in flight (the test links Nauvis with a network in Nauvis Orbit and keeps the link while
  the ship flies and lands; after a move the pair is linked again in the same tick when both ends have power).
- **Deleted surfaces.** Before a surface is deleted or cleared the ME blocks on it leave their networks (what they hold
  goes with the surface, as a chest's contents do). Space Exploration asks before it deletes the surface of a zone ("Delete
  surface" in its zone list): it is told no while ME blocks stand there.
- **Space Exploration's containers.** The storage bus, the import and the export bus work with its cargo rocket landing
  pad (the game's cargo landing pad: a storage bus on it makes what the rockets bring part of the network), its launch
  pad, its delivery cannon chest and its arcolink storage (a linked container), and with its machines like with any
  crafting machine.
- **Many surfaces.** Nothing in the scheduler walks the surfaces or all members per tick: the blocks are visited from
  queues, whatever surface they stand on (measured with Space Exploration, 50 more surfaces and a moved ship: docs/PERFORMANCE.md, issue #708).
- **Tested** headless by `devcheck.py se` (`tools/devcheck/semod`): the move is made the way Space Exploration's
  `scripts/spaceship-clone.lua` makes it; and by `devcheck.py launch` (issue #706): a real spaceship in Nauvis Orbit
  with an ME network on board, launched and landed on a headless server through Space Exploration's own
  `Spaceship.launch` and `Spaceship.land_at_position` (Space Exploration 0.7.64). The button of its window is left to a
  real game.

### View Cells

AE2's **View Cell** (issue #440, AE2-Unofficial's `ItemViewCell`; technology ME Upgrade Cards, next to the workbench): a list
for the ME Terminal's storage tab. Put it into the **ME Cell Workbench** like a storage cell: up to 63 entries, items and
fluids, and two card slots (a **Fuzzy Card**: every quality of a listed item; an **Inverter Card**: the list is a
blacklist). It stores nothing, and no drive, chest or IO port takes it.

The ME Terminal's storage tab has **five view cell slots** (click with a View Cell in hand, or shift + click one in your
inventory; click a cell to take it). The list then shows only what the cells allow, as AE2-Unofficial's `createFilter` and
`MergedPriorityList` do (the joining is ported): a key a blacklist cell names is never shown; with whitelist cells a key is
shown when any of them names it (OR); without a whitelist cell everything else is shown; a cell with an empty list does
nothing. The search and the kind button work on top of it. The cells belong to the terminal: mined, it gives them back,
destroyed, they are spilled. In the **Wireless ME Terminal**'s window (the terminal's window through an access point) the
five slots are the player's own, the same for every access point (AE2 keeps them in the wireless terminal item). The ME
Chest's window has none. The list is filtered when it is made anew (the network's contents changed), not per tick.

## Upgrade cards

AE2's upgrade cards (me-network issue #17, technology **ME Upgrade Cards** after ME 64k Storage, with its cost). Each
card is made from a component card and one item:

| Card | Recipe (standalone) | Goes into | Does |
|---|---|---|---|
| Basic Card (2 per craft) | 2 copper plates, 3 iron plates, a copper cable, an advanced circuit (AE2: 2 gold, 3 iron, a redstone, a calculation processor) | | component |
| Advanced Card (2 per craft) | 2 processing units, 3 iron plates, a copper cable, an advanced circuit (AE2: 2 diamonds instead of the gold) | | component |
| Capacity Card | basic card + stone (AE2: certus quartz) | storage bus, up to 5; ME Import and Export Bus, up to 2 (issue #413) | 9 more filters each (storage bus: 18 + 9 per card, up to 63; import and export bus: 9 + 9 per card, up to 27) |
| Interface Capacity Card | advanced card + capacity card | ME Interface, up to 3 | 9 more config rows each (9 + 9 per card, up to 36); fits nowhere else (issue #196; AE2's interface has no such card: its pattern slots are the Pattern Provider's here) |
| Pattern Capacity Card | advanced card, 2 16k storage components, an ME Interface (AE2-Unofficial's) | ME Pattern Provider, up to 3 | 9 more pattern slots each (9 + 9 per card, up to 36); fits nowhere else, and the Capacity Card does not fit the provider (AE2-Unofficial's Pattern Capacity Card) |
| Overflow Destruction Card | basic card + advanced circuit | storage bus, 1 | **destroys** what the network stores into the bus and does not fit |
| Fuzzy Card | advanced card + copper cable | storage bus, ME Import and Export Bus (issue #413), 1 | the filters match every quality of their item |
| Crafting Card | basic card + assembling machine 1 (AE2: a crafting table) | ME Export Bus, ME Interface (issue #411), 1 | what the network lacks is crafted: an export bus's filtered item or fluid, an interface's row (issue #426: fluids, products straight into the block, the export bus's "craft only") |
| Inverter Card | advanced card + decider combinator | storage bus, ME Import Bus (issue #413), 1 | the filters are a blacklist |
| Sticky Card | basic card + iron chest (AE2-Unofficial: a slimeball, which has no stand-in) | storage bus, item and fluid cells, 1 | what the storage holds or is partitioned for goes into it before every other storage, whatever the priorities (see **Partitions and priorities**, rule 0) |
| Group Filter Card | advanced card + constant combinator (AE2-Unofficial's Ore Dictionary Filter Card: an advanced card and a book) | storage bus, item cells, ME Import and Export Bus (issue #363), 1 | a text filter over the item's name, subgroup and group takes the place of the filters (see below) |
| Equal Distribution Card | advanced card + advanced circuit | storage cells, 1 | every kind gets the same share of the cell |
| Acceleration Card | advanced card + copper cable (AE2: a fluix crystal) | ME Import Bus and Export Bus, up to 4; ME IO Port (issue #386), up to 4; ME Molecular Assembler (module slots), up to 5 | a bus moves 8, 32, 64, 96 times the items per second; an assembler +80 % crafting speed and +80 % power use each |
| Super Speed Card | Acceleration Card + 16k storage component (AE2-Unofficial's) | ME Import Bus and Export Bus, up to 4; ME IO Port (issue #386), up to 4 | adds 16, 128, 1024, 8192 times the bus speed (issue #356) |
| Superluminal Speed Card | Super Speed Card + a 1024k storage component (AE2-Unofficial's; until issue #414 4 256k components) | ME Import Bus and Export Bus, up to 4; ME IO Port (issue #386), up to 4 | adds 131 072, 1 048 576, 8 388 608, 67 108 864 times the bus speed (issue #356) |

**Capacity, Fuzzy and Inverter Card on the ME Import and Export Bus** (issue #413, AE2-Unofficial's bus cards): they go into
the bus's 4 card slots with the speed cards and the Group Filter Card.

* **Capacity Card**, up to 2: 9 more filters each, so 9, 18 or 27 (the window shows them in rows of 9). AE2-Unofficial's buses
  also take 2, but have 1, 5 or 9 filters; the buses here had 9 from the start, so each card adds 9. Filters beyond what the
  cards give room for (a card taken out, a blueprint whose cards have not come yet) are kept, shown nowhere and do nothing
  (the window says so); they work again when a card gives them room.
* **Fuzzy Card**, 1: a filter takes every quality of its item, also a filter that names a quality. The import bus takes the
  item in any quality; the export bus exports the network's items of its filters in every quality, in turn, each visit as
  many keys as it has filters (the way the Group Filter Card's list goes). Since issue #493 it also exports its filters'
  items that carry something of their own, as AE2's fuzzy export does: a turret with kills (and its label), a damaged wall,
  an item with tags; each comes out with its kills, label, description and health, as its own stack beside the plain ones.
  Without the card an export bus exports the plain item only. Fluids have no quality: their filters are as before.
* **Inverter Card**, 1, **import bus only**: its filters are a blacklist, the bus takes everything from its target except
  them, items and fluids (with the Group Filter Card: everything its text does not match). AE2-Unofficial has no Inverter
  Card on the buses: this is an addition of ME Network. The export bus refuses it (a blacklist of an export would export
  the whole network).

**The Crafting Card** (issue #411, AE2's; AE2-Unofficial: `PartBaseExportBus`, `DualityInterface`, `MultiCraftingTracker`) goes
into the ME Export Bus (not the import bus) and into the fourth card slot of the ME Interface:

* An **export bus** whose filtered item the network does not have starts a crafting job for it: what the visit would move
  (the bus's speed, a machine's room), at most a stack. An **interface** whose item row the network cannot fill starts one
  for what the row lacks. Fluids too (issue #426): a fluid filter of the export bus (what the visit would move, at most what
  its target has room for) and a fluid row of the interface (what its side lacks), at the filter's or row's temperature or
  the fluid's default one.
* The products go to the block that asked for them (issue #426, AE2-Unofficial's `injectCraftedItems` of
  `PartBaseExportBus` and `DualityInterface`): as the job makes it (issue #602), its product, up to the amount it was asked
  for, goes into the export bus's target, or into the interface (items into its inventory, fluid into the tank of a side tied
  to a row of that fluid); what the block does not take, and what the job made beyond the amount, goes into the network.
* **Craft only** (issue #426, AE2-Unofficial's `Settings.CRAFT_ONLY`, a checkbox in the export bus's window while it has the
  card): the bus takes nothing from the network's storage. For each filter whose item its target can take (a machine: up to
  its level) or whose fluid it has room for, it starts a job for what the visit would move, and the job's products go
  straight into the target, while what the network holds stays there. The bus waits for its job; when the job is done (and
  the target has taken its products) it looks again. Without the card the setting does nothing and the bus exports as
  usual. Blueprints, settings paste and clones keep it.
* At most one job per block and item at a time, none while another job (a level maintainer's, a player's) crafts the
  item, none without a free Crafting CPU; the job is a request of automation for the CPU modes (issue #350). A start that
  fails (no pattern, missing ingredients, no free CPU) is tried again after 5 seconds (20 without a pattern). Buses and
  interfaces start one job per tick together (a plan has its cost).
* The window says what the card did last: a job runs, another job crafts the item, why none started.

On storage cells (in the ME Cell Workbench) the Inverter, Fuzzy (item cells only) and Overflow Destruction Card work
like on the bus. The numbers are AE2's (its source: a storage bus has 5 card slots and takes up to 5 Capacity Cards
and one of each other card, `StorageBusPart` and `InitUpgrades`; an item cell has 4 card slots, a fluid cell 3,
`BasicStorageCell`).

* **The Acceleration Card** (issue #110) is a **module**: it goes into the module slots of an **ME Molecular Assembler**
  (five of them, which the game draws in the assembler's window), nothing else of the game's modules does, and no other
  machine or beacon takes the card. Each card adds 80 % crafting speed and 80 % power use: five cards make the
  assembler 5 times as fast at 5 times the power, which is what AE2's assembler does with its five cards (its progress
  rises 10, 13, 17, 20, 25, 50 with power 1.0, 1.3, 1.7, 2.0, 2.5, 5.0 times; a module's effect is the same for every
  card, so the first cards are stronger here than in AE2 and the fifth weaker). The ME Molecular Assembler ignores
  beacons.
* **The Acceleration Card in an ME Import Bus or Export Bus** (issue #110, AE2's speed cards): the bus window has 4 card
  slots (your inventory is on the left, as in the storage bus's window); only this card goes in. The items per second a
  bus moves, the map setting "Bus speed" (256 by default), are multiplied by 1, 8, 32, 64 and 96 with 0 to 4 cards (AE2's
  1, 8, 32, 64, 96 items per operation); the window says the factor and the rate. Only items are sped up, not fluids (as in
  AE2). **Issue #356:** the Super Speed Card and the Superluminal Speed Card (AE2-Unofficial's) go into the same 4 slots,
  mixed with Acceleration Cards (up to 4 of each kind, 4 cards in all), and their amounts add up as in AE2-U's
  `calculateAmountToSend`: an Acceleration Card's factor (1, 8, 32, 64, 96) plus 16, 128, 1024 or 8192 for 1 to 4 Super Speed
  Cards plus 131 072 ... 67 108 864 for 1 to 4 Superluminal ones (one Super Speed Card alone: 1 + 16 = 17; with an
  Acceleration Card: 8 + 16 = 24). A visit moves at most 2 147 483 647 items (an engine count is 32 bit), far more than any
  chest holds. A bus still moves what its machine, chest or the network can take: an export bus fills a machine to a stack of each
  item (two crafts of its recipe when that is more, issue #382), a chest as far as it has room, so a faster bus mostly matters for a chest or a drive with a lot to move. Putting
  cards in, taking them out, mining (the cards go into your inventory), destruction (they drop) and blueprints, copy/paste,
  settings paste and clones work as for the storage bus (see below).
* **Putting a card in:** open the storage bus (your inventory is on the left of its window) and shift + click the card
  in your inventory: a stack goes into the empty card slots, one card each. Or click a card slot with the card in hand
  (one card of the stack goes in). A card the bus cannot take (an Equal Distribution Card), one more of a kind than it
  takes, a card for which no slot is left and anything that is no card are refused with a message and stay where they
  are. Click a card to take it into the hand, shift + click into your inventory.
* **Cards are items and are never made or lost by the network:** a mined bus gives its cards back (with the bus), a
  destroyed one drops them, as a drive drops its cells.
* **Blueprints, copy/paste, settings paste and clones** copy which cards a bus has, not the cards: a bus built from a
  blueprint takes its cards from your inventory first when you build it by hand (issue #590), else (robots) from the
  network, and the cards neither had come from the network as soon as it has them (its window lists the ones it still
  waits for); a settings paste takes them from your inventory first, then from the network, and puts the cards the
  bus had beyond them into your inventory. Taking a card out by hand ends the waiting. A bus without its cards works
  as if it had none.
* A **Recipe paste** (a crafting machine onto the bus) changes only the filters; cards and settings stay.
* **The Group Filter Card** (issue #354; AE2-Unofficial's Ore Dictionary Filter Card, `OreFilteredList`): Factorio has no
  ore dictionary, so the names a filter text is matched against are the item's (or fluid's) **name, subgroup and group**,
  the rows Factoriopedia sorts it into (`iron-ore`, `raw-resource`, `intermediate-products`). With the card in, the
  window's **Group filter** field holds the text and the filter slots (the partition) are ignored; they stay and work
  again when the card is taken out, and the text stays too (AE2-U keeps it). The syntax is AE2-U's:
  * a term without `*` must match a whole name, `*` stands for any text (`*-plate`, `iron-*`, `*circuit*`);
  * `!` before a term negates it;
  * `&` (and) and `|` (or) join terms **from left to right without precedence** (AE2-U folds them so): `a|b&c` is
    `(a or b) and c`. Example: `*-plate|*-ore&!uranium-ore` takes plates and ores but no uranium ore;
  * case does not matter; AE2-U's regular expressions (a text with `\ ^ $ + ( ) [ ]`) are not supported, such a text is
    matched literally;
  * **an empty text is no filter**: everything goes in (AE2-U: an empty ore filter is an empty partition list).
  An Inverter Card (or the bus's Blacklist mode) makes the text a blacklist. On the bus the text filters what goes in and,
  unless "filter on extract" is off, what the network sees; blueprints, settings paste and clones carry it. On an item cell
  the text is set in the ME Cell Workbench and kept in the cell's tags. Fluid cells take no Group Filter Card (AE2-U: no
  ore filter on fluid cells); on a bus that faces a tank the text matches the fluid's names.
  **On the ME Import and Export Bus** (issue #363, AE2-U's `PartBaseImportBus` and `PartBaseExportBus`) the text takes the
  place of the item filters; the fluid filters stay. The import bus takes what matches from its machine or chest; with no
  text it takes everything. The export bus goes through the network's items that match, in turn, at most as many a visit
  as it has filters (9), each visit moving what its speed allows, and starts the next visit where this one stopped, so
  every matching item gets its share; with no text it exports nothing. Its list of matching items is made again when an
  item new to the network comes in. Its window has the Group filter field; blueprints, settings paste and clones carry
  the text.

### The tooltip of a cell

The item tooltip of a storage cell that is not a fresh one (a fresh cell, with no contents, partition or cards, keeps
the text of the item) says, always in this order and leaving out the lines that do not apply, so two cells can be
compared at a glance:

1. what it holds ("130 items of 2 types: 100 [iron plate], 30 [copper plate] (33 of 1024 bytes)"); an empty cell says
   its size instead ("Empty: 1024 bytes, up to 63 item types.", for a fluid cell "... up to 18 fluid types.");
2. the partition as icons, with the quality where it is not normal, a fluid cell's as fluid icons: "Partition: [iron
   plate] [copper plate]". Up to 12 show, then "+N more" ("Partition: ... +3 more");
3. whether it is a whitelist ("Whitelist: the cell takes only its partition.") or, with an Inverter Card, a blacklist
   ("Blacklist (Inverter Card): the cell takes everything except its partition."). A cell with no partition and no
   Inverter Card has neither line;
4. the cards as icons ("Cards: [Inverter Card] [Fuzzy Card]"), and one line for each card that changes what the
   partition means, in the words of the cell window and the workbench: Fuzzy ("the partition matches every quality"),
   Equal Distribution ("at most N of each kind") and Overflow Destruction in red ("what does not fit into the cell is
   DESTROYED").

The text is written with the stack whenever the cell is written: in the workbench, when a drive gives the cell back,
when a drive is mined or destroyed. A cell that lies in a chest or in an inventory of a save from before this change
keeps its old tooltip (what it holds, or "Empty, partitioned for N kinds") until it passes through a drive or the
workbench; the mod does not walk the inventories of the map for it. The cell's tags and the saved state are not
changed: only the description.

A cell inside a drive (a slot of the **ME Drive** window, a cell of the **Cells** tab of the ME Terminal) has a
tooltip of the same lines with two more (issue #147): first the cell's name, item or fluid cell and its size ("ME 1k
Storage Cell (item cell, 1024 bytes)") and the fill ("33 of 1024 bytes, 2 of 63 types"), then the partition, the mode and
the cards as above, and last what it holds: the five kinds it holds most of with their amounts, then "+N more" ("Holds:
100 [iron plate], 30 [copper plate]"); the full list stays in the right click view. The drive window adds its click
hints after it. The tooltip follows the cell: the window is drawn anew when its contents, partition or cards change.

The partition is not marked on the item itself (no label, no colour): the label of a stack is a plain text, not a
localised one (an item would show by its internal name), and only a stack object can carry it, not the item definition
every drive, mining and spilling path writes. The drive window and the Cells tab frame a partitioned cell in yellow.

## ME Cell Workbench

AE2's Cell Workbench (technology ME Upgrade Cards; an iron chest, 4 iron plates, an advanced circuit and 2 electronic
circuits). It needs **neither the network nor power** (AE2's does not either): place it anywhere.

* **The cell:** shift + click a storage cell in your inventory (on the left of the window), or click the cell slot with
  a cell in hand (another cell there is swapped into the hand, with its cards); click the cell to take it, shift +
  click into your inventory. Anything else is refused with a message. The cell keeps its items all the time; every
  change of the partition is written into it at once.
* **Partition:** the cell's filled slots (items with quality, or fluids for a fluid cell) and one free slot at the end,
  **From contents** and **Clear**. A click on a slot (the free one adds, a filled one changes) opens the **picker**
  (issue #94), made like the game's own: the item groups as tabs (fluids in theirs), a search by name (as the
  terminal's), the items and fluids of the group, a row with the **qualities** at the bottom (items only; with a mod that
  adds many qualities they wrap into rows of 10, or of 5 next to a fluid's temperature field: issue #291; more than two
  rows scroll in a box two rows high, so the picker keeps its size with Infinite Quality Tiers too: issue #380) and the **green
  check** at its right end. Click an element, click a quality, click the check; the confirm key (the game's "Confirm
  GUI", "E" by default) is the check, Enter in the search field too, Escape or the X closes the picker only. A filled
  slot opens it with its element and quality chosen (on its tab, the list scrolled to it), so both can be changed; right
  click empties a slot. For an empty slot it opens on the **tab you used last** (issue #800: the tab you clicked or the
  group of what you confirmed, each player's own, kept in the save; a picker that does not list that group starts on
  its first tab). The item buttons show the chosen quality in their corner. The game's **"Increase quality"** and
  **"Decrease quality"** keys (Alt + mouse wheel by default, issue #803) move the chosen quality one step along the row
  and stop at its ends, as in the game's own pickers; nothing happens while a fluid is chosen or in a picker without a
  quality row. With an item or a ghost in the cursor the keys change that one, as everywhere in the game, and the
  picker stays as it is (issue #812). Only items (with quality) and fluids are
  listed, no virtual signal and no other signal.
* **Card slots:** an item cell takes 4 cards, a fluid cell 3 (AE2): one each of **Inverter Card** (the partition is a
  blacklist: the cell takes everything except it), **Fuzzy Card** (item cells: the partition matches every quality),
  **Equal Distribution Card** (no kind takes more than an equal share of the cell: with a partition of n kinds the
  bytes left after the kinds' costs divided by n, without one by the cell's 63 types; a 1k cell holds 67 of each kind,
  partitioned for two kinds 4032 each) and **Overflow Destruction Card** (what the network stores into the cell and does
  not fit, or exceeds a kind's share, is **destroyed**; a cell without a partition destroys only what it already holds
  once it cannot take a new kind). Shift + click a card in your inventory, or click a card slot with it in hand; a card
  the cell cannot take, a second one of a kind and a card without a cell are refused. While the cell lies in the
  workbench its cards are the items in its card slots; taking the cell out puts them into it.
* **Group filter** (issue #354): with a **Group Filter Card** in an item cell's card slots, the text field under the cards
  holds the cell's filter text (see **Upgrade cards**, the Group Filter Card); it is written into the cell as you type and
  stays in the cell when the card is taken out. Without the card the field is greyed out.
* **Disassemble** (issue #387, AE2's disassembly of an empty cell): an **empty** cell in the workbench is taken apart into
  the items of its recipe, the storage housing and the storage component of its tier (a fluid cell's recipe items too; with
  Gregtorio Continued its GT recipe's items, the pump of a fluid cell among them), in the cell's quality, into your
  inventory. Crafting them again gives the cell back, so nothing is gained. Its cards are items in the card slots already
  and stay there for you to take; its partition and group filter text go with it, as when the cell is taken out (the copy
  mode keeps the partition in the workbench). Refused, with the reason in the button's tooltip: a cell that holds
  anything (store or take it out first, for example in a drive), a void cell (it has no storage component) and a cell
  without a recipe that makes it from items.
* **Keep the partition when the cell is taken out** (AE2's copy mode): the partition stays in the workbench and goes
  onto the next cell put in whose partition is empty; a cell put in with a partition shows its own.
* **Without a cell** the partition slots are there too: they show and set the workbench's own partition, the one the
  next cell without a partition gets. It can hold items and fluids (the items first, then the fluids, then one free
  slot; the picker lists both): an item cell takes the items, a fluid cell the fluids. When the partition holds the most
  items (or fluids) a cell takes, the picker offers no more of that kind; the free slot is greyed out when neither is
  left. **Clear** empties it; **From contents** needs a cell. A partition set this way goes onto the next cell also when the copy mode is off; with the
  copy mode off the workbench forgets its partition when a cell is taken out (and when the copy mode is switched off
  without a cell).
* The cards are part of the cell (its tags): they travel with it into drives, chests and the network, like its items
  and partition. Only the workbench puts cards in or takes them out; the cell window (drive window, the terminal's
  Cells tab) shows them and keeps its partition buttons, so nothing a player used goes away.
* Mined, the workbench gives its cell back (with the cards of its slots in it); destroyed, it drops it.
* Two players at one workbench or storage bus see the same slots; what one of them puts in or takes out the other sees
  at once.

## ME IO Port

The **ME IO Port** (issue #386, AE2's ME IO Port; ME Network technology) moves the whole contents of a storage cell between
the cell and its ME network in one go: no filters, no stack by stack. It is a 1x1 block of the network (5 kW through the
ME Controller) with two cell slots:

* **Input**: put a storage cell in (shift + click it in your inventory, or click the slot with it in hand). An item cell
  or a fluid cell; a void cell is refused (filled, it would destroy what it takes).
* **Mode**: *Empty the cell into the network* (everything it holds goes into the network, by the network's priorities and
  partitions, like any other storage) or *Fill the cell from the network* (the cell takes what the network holds and its
  partition, cards and room let in: a cell partitioned for copper plates takes only those).
* **Output**: a cell that is done goes here: emptied, or filled as far as it goes (the network has nothing more the cell
  takes, or the cell is full). Take it from there; while the output slot holds a cell, the next one waits in the input.
* **Speed**: the map setting "Bus speed" (256 items and 4000 fluid per second) times the factor of its speed cards, as on the
  import and export bus (4 card slots: Acceleration, Super Speed, Superluminal Speed Card; AE2's port speeds fluid cells
  as well, so does this one). The window shows the speed and what the port does.
* **Waiting**: without a cell, with a done cell in a full output slot, without network or power, or when the network has
  no room for what the cell holds, the port is not visited (it is woken when that changes: a cell put in, the output
  taken, the power back, a new cell in a drive). Its visits have a budget of their own (map settings "ME IO Port visits per
  tick, at least / at most"; `/me-stats` lists them).
* The mode and the cards go with blueprints, settings paste, clones and copy/paste; the cells are items and stay with the
  port: mined, they go into your inventory, destroyed, onto the ground.
* AE2's port has six input and six output slots, a redstone mode and a "move when empty / full / half" setting; this one is
  the simple form the issue asked for.

## ME Quantum Bridge

The **ME Quantum Bridge** (issue #385, AE2's Quantum Network Bridge; technology ME Quantum Bridge, after ME 256k Storage
and utility science) joins two ME networks into **one**, at any distance and **across surfaces**: another planet, a space
platform, a factory floor of another mod. AE2 builds it from eight quantum rings around a quantum link chamber; here it is
one 3x3 block.

* **Frequency:** open the bridge and type a whole number (Enter sets it; 0 or empty: none). Exactly two bridges with the
  same frequency are a pair. A third bridge of a frequency links nothing ("taken") until one of them goes or changes its
  frequency, so keep each frequency for one pair.
* **Power:** each bridge draws **1 MW** from the power grid where it stands (it has a connection of its own, the ME network
  does not pay for it). The link forms when both ends have power (half their buffer) and goes when one of them runs dry;
  the window shows the state, the other end's surface and position, and the buffer.
* **One network:** while linked, everything is one network, as if a cable ran between the two bridges: the storage, the
  crafting CPUs and pattern providers, the level maintainers, interfaces and buses on both sides. As in AE2, a network has
  one ME Controller: **build the far side without a controller**; two networks with a controller each, linked, are in
  conflict and do not work (the controller's rule). The far side's blocks take their power through the one controller.
* When the link goes (power, a bridge mined, a frequency changed), the network splits again, as for a removed cable;
  crafting jobs whose machine is on the other side wait.
* Blueprints, settings paste (Shift + right click on one bridge, Shift + left click on the other, with an empty hand) and
  clones carry the frequency (a copy pasted next to a pair makes a third bridge: change it).
* Recipe (standalone, AE2's eight rings and a chamber in the stand-ins): 32 iron plates, 20 electronic circuits, 8
  processing units, 8 batteries, 32 fluix cables; AE2's quartz glass is left out (its stand-in, the plastic bar, is made in
  no game of Gregtorio Continued, whose compat file gives the block its own recipe and tier).
* There is no item limit per second: AE2 limits a quantum bridge by its channels, which ME Network does not have; the
  balance is the late technology, the cost and the power.

## ME Wireless Link

The **ME Wireless Link** (issue #384, AE2 Stuff's Wireless Connector; technology ME Wireless Link, after ME Wireless) joins
ME networks into one **without a cable**, on the **same surface**: a cable link for far mines or outposts without kilometres
of cable. Like the ME Quantum Bridge (above), but with no limit of two (issue #559):

* **Frequency** in its window. **All links with the same frequency on a surface form one wireless network**: a third, fourth ...
  link joins the others (a link never joins a bridge). The window says how many links have the frequency and to how many of
  them this one is linked.
* **Range: 512 tiles.** A link joins when another link of the frequency is within 512 tiles of it, so the links can stand in a
  **chain** (A to B to C, with A and C further apart). The links are joined by the shortest connections that reach every one
  of them (a spanning tree: one connection fewer than there are links, never one per pair). Links on two surfaces or with
  no other link in reach do not link; the window says why.
* **Power from the grid where each link stands, growing with the distance:** 10 kW, and 50 kW more for every started 32 tiles
  (a chunk) of its **longest connection**: 60 kW at up to 32 tiles, 210 kW at 100 tiles, 810 kW at 512. A link without a link
  in reach draws 10 kW. A link holds while it and the link at the other end have power; one without power drops out and
  joins again when its power is back (the others stay linked through the rest of the chain where they can).
* As with the bridge: the joined networks are one network with one ME Controller (build the other sides without one); when a
  connection goes, the network splits as for a removed cable; blueprints, settings paste and clones carry the frequency.
  Changing a link's frequency or removing it takes it out of its group at once; a newly built link joins when it has power
  (within a second).
* Recipe (standalone): a radar (AE2's wireless receiver), 2 advanced circuits, 4 fluix cables, 4 iron plates.

## ME P2P Tunnels

The **ME P2P Tunnel - Items** and **ME P2P Tunnel - Fluids** (issue #629, AE2-Unofficial's P2P tunnels for items and
fluids; technology ME Autocrafting) let **one ME Pattern Provider serve machines that are not next to it**: a row of
machines along a line, machines spread over a base, more machines than four sides give. GTNH players build it this way:
an input tunnel on the provider's side, an output tunnel at each machine.

* **The block:** 1x1, rotated like a bus (the plate points to the tile it faces), walked over like the buses, a member of
  the ME network (the controller draws 4 kW for it, like a bus). It must be connected to the network like any ME block.
* **Frequencies:** a frequency has **one input and any number of outputs**. A new tunnel is unbound. Bind them:
  * **Settings paste:** Shift + right click a tunnel, Shift + left click others: they become outputs of its frequency (an
    unbound tunnel you copy becomes the input of a new frequency first). Only between tunnels of the same kind.
  * **ME Memory Card** (as AE2's): select a tunnel and it becomes the **input** (an output or an unbound tunnel gets a new
    frequency, as in AE2), the card holds its frequency; alt + select the other tunnels: they become its **outputs** (the
    input itself, if it is in the area, stays the input).
  * **Its window:** the frequency (a number, Enter sets it), Input or Output, "New frequency" (this tunnel becomes the
    input of a frequency no other tunnel has), "Unbind", and what it is: an input says how many outputs carry, an output
    where its input is.
* **What carries:** an output carries while it is in the **same ME network** as its input (AE2 keeps frequencies per
  network) and is of the **same kind**. The network may span surfaces through an ME Quantum Bridge, so the outputs may stand
  on another surface of the same network. A second input of a frequency waits ("taken") until the first one goes or gets
  another frequency, as a third bridge of a frequency does.
* **With a pattern provider:** turn an input tunnel so that it **faces the provider**, on any of its four sides. Every
  machine or chest that an output of its frequency faces counts as if it stood next to the provider: the provider's
  patterns are usable there, and crafting jobs spread over all of them and the provider's neighbours. Item ingredients go
  through an **item tunnel**, fluid ingredients through a **fluid tunnel**: a pattern with both needs a machine that both
  reach (an item and a fluid output on it, from an item and a fluid input on the provider). The provider's window says
  "item ingredients through an item tunnel only" (or fluids) for a machine that the needed kind does not reach. Blocking
  mode, the locks and the fluid boxes work per machine, as for neighbours.
* **Results come back as from a neighbour:** the job takes a crafting machine's products and a processing machine's
  outputs from the machine itself (nothing travels back through the tunnel; AE2's item tunnel is one way too). What a chest
  gets comes back through your buses or interfaces, as for a chest next to the provider.
* An output **removed while a job runs** on its machine loses nothing: the machine finishes, the job takes its products
  and gives back what is left, and hands nothing more to that machine.
* **Blueprints, copy and paste and clones** keep each tunnel's frequency and role (a copy of an input next to the original
  is a second input and waits: give the copy a new frequency).
* **On their own** (issue #633, as in GTNH): an input tunnel also carries without a provider. An **inserter** that puts items
  into an item input (any side), or a **pipe** (or a machine's fluid output) in front of a fluid input, feeds it; what it gets
  goes to what the outputs face: items into chests, machines, furnaces and labs, round robin over the outputs, fluid into
  pipes, tanks and machines, split evenly by what each takes. It moves at the **bus speed** (the map settings "bus speed",
  items and fluid per second). An input holds what waits: 4 stacks of items, 1000 units of fluid (an item input mined gives
  its items into your inventory; destroyed, they are spilled). Its window says what it holds and whether it carries, waits
  for an inserter or a pipe, or why not (no output faces something that takes it, no network, no power). An input that
  waits for something is looked at less and less often, up to the idle limit (5 s by default): the first items may take
  that long. The map settings "ME P2P Tunnel visits per tick" (at least 2, at most 8) set its budget; `/me-stats` shows its
  queue. Nothing comes back through a tunnel.
* **Not in this version:** tunnels that chain (an output facing another input), returns (AE2's fluid tunnel also sends what
  is filled into an output back to the input's side), the ME, redstone, light and power tunnels of AE2 (the ME Quantum
  Bridge and the ME Wireless Link join networks over distance).
* Recipe (standalone, AE2-Unofficial's ME P2P Tunnel in the stand-ins): 3 iron plates, a processing unit, 3 copper cables,
  for both kinds; a tunnel of one kind turns into the other in the crafting window (AE2 attunes a tunnel with a chest or a
  bucket).

## Factorissimo

With **Factorissimo 3** (the mod `factorissimo-2-notnotmelon`) an ME network passes the wall of a factory building through
a cable, like its belts, pipes and circuit wires do:

* Put an **ME Cable** on the tile outside a port of the building (where a belt or a pipe into the factory would end) and
  an ME Cable on the tile of the same port inside, on the factory floor. The two cables are neighbours as if they stood
  side by side: the network outside and the network inside are one network. Each of them draws an arm to the wall.
  Factorissimo's own port markers show where the ports are; it shows no indicator of its own for an ME Cable (its list
  of connection kinds is closed to other mods).
* It costs nothing: no block, no research of its own and no power (a cable draws none).
* Only the ME Cable passes a port. The ME Underground Cable does not: it is a pipe to ground, which Factorissimo takes
  for one of its own pipes. Both cables must belong to the same force.
* One network has one controller, here as everywhere: when the network outside has a controller, build the inside
  without one. Two controllers in one network are a conflict and the network does not work until one is removed.
* Remove one of the two cables and the networks are two again. Mine the factory building (or lose it to biters) and
  the links of all its ports go at once; the cables on its floor stay. Put the building down again, anywhere, with
  cables on the outside tiles of its ports, and the ports are linked again within a second.
* A factory that Factorissimo does not run links nothing, as for its own connections: a factory inside a factory
  without its recursion research. After the research its ports are linked within a few seconds (16 ports a second).
* Factories in factories work the same way, through each wall on the way. A tile that is a port of two factories (the
  tile between two buildings that stand a tile apart, or the inside tile of a factory next to a factory in it) needs one
  cable only: it is linked through both.
* An old save: when it is loaded with this version, cables that already stand on both tiles of a port are linked. Two
  networks with a controller each then are one network with two controllers (see above).
* Factorissimo taken out of a save: every link goes; the factory floors stay as surfaces with the cables on them.

## Old saves

**A save of ME Network 0.5.0 or later loads with every later version** (0.7.0 was the one exception: it refused saves
from before 0.6.0; 0.7.1 loads them again). The old ME Drive items of before the rework (one item per tier with four
cells built in, "Old ME Drive (1k)") that such a save still holds in a chest, an inventory, on a belt or in the network
are replaced when it loads: each becomes an ME Drive and its four storage cells, an old fluid drive's fluid is in its
fluid cells, and a message says how many were replaced.

**Since 0.5.1 (issue #146) a save is converted only from ME Network 0.5.0 on.** A save made with an older version (ME
Network 0.1.0 to 0.3.x, or Gregtorio Continued 0.4.x and older, which still contained this network) is refused when it
loads: the game stops with a message that names the version, and the save file stays as it was. Load it once with
**ME Network 0.5.0** (with a Gregtorio Continued version that works with it, for a Gregtorio save), save it, and then
update: 0.5.0 still converts everything older:

* the ME network of before the rework (the old controller, the logistic-chest drives and the requester interface) into
  an ME Controller, ME Drives with four cells of their tier holding their items, ME Interfaces and ME cables;
* the old fluid blocks (ME Fluid Interface, ME Fluid Import / Export / Storage Bus) into the unified blocks with their
  settings and their fluid, their ghosts, items, blueprints and patterns too;
* the old fluid drives into ME Drives with four fluid cells holding their fluid;
* the pattern providers of before the encoded patterns into providers with encoded patterns (issue #80).

What stays: the **old drive items** (ME Drive 1k ... 256k, ME Fluid Drive 1k ... 256k) that 0.5.0 left in inventories
and chests: placing one builds an ME Drive with its four cells. A stray item of an old fluid block becomes its unified
item when the save loads (a JSON migration). An old blueprint from the blueprint library that still holds an old block
loses that block (the game drops entities it does not know); its other blocks are built as before.

## Autocrafting: how to build it

Tech `me-autocrafting` (needs `me-storage-64k`, Automation 2 and Circuit network) unlocks:

| Thing | What it does |
|---|---|
| **ME Pattern Terminal** | 1x1 block that encodes patterns (it was the Patterns tab of the ME Terminal); recipe in **Recipes (standalone)** |
| **ME Pattern Terminal Ex** | the same block for processing patterns of up to 32 inputs and 8 outputs or 8 inputs and 32 outputs (issue #416, [below](#the-me-pattern-terminal-ex)); an ME Pattern Terminal, an advanced, a processing unit and an electronic circuit |
| **ME Interface Terminal** | 1x1 block that lists every pattern provider and ME Interface of the network: take patterns out and put them in from one place, find a provider by what its patterns make or by the machine next to it ([below](#the-me-interface-terminal)) |
| **ME Blank Pattern** | cheap item (2 per craft, recipe in **Recipes (standalone)**). Encoded in an **ME Pattern Terminal** |
| **ME Encoded Pattern** | item with tags, stack size 1: one pattern. Its tooltip lists the kind, the inputs and the outputs |
| **ME Pattern Provider** | 1x1, no power, a member of the network. Holds **9 encoded patterns** (**Pattern Capacity Cards** in its three card slots add 9 each, up to 36); each one is a pattern of the network. The machines on the four tiles around it (or a chest there) do the work |
| **ME Molecular Assembler** | **1x1** (one tile, like AE2's block) assembling machine for item-only crafting recipes (the item categories of the assembling machine 2, no fluid boxes), speed 2.5, 375 kW (Gregtorio Continued: its own categories and numbers), five module slots for Acceleration Cards. Since issue #560 a **member of the network that carries it**, like a cable (AE2): providers and assemblers touching each other in any arrangement are one network, without cables in between; no power connection: the ME Controller draws its energy usage while it crafts (with its cards' extra use) and a thirtieth of it while it is idle. While its network does not work it is switched off with a status saying why, and with a mark in the world (issue #743): one of the game's alert icons on the block, blinking like the game's alerts: "unplugged" without an ME Controller in its network (also an assembler on its own), "no power" when the ME Controller has none, the warning icon in a controller conflict; the ME Space Molecular Assembler that rests on a planet (Space Exploration) has a steady warning icon. The mark is a render object made when the assembler is switched off and removed when it is switched on |
| **Crafting blocks** | 1x1 members of the network; a solid rectangle of them with at least one **crafting storage** is a Crafting CPU running one job (see [Crafting CPUs](#crafting-cpus)). The first: a single **ME 1k Crafting Storage** |

Step by step:

1. Build an ME network: ME Controller (powered), at least one ME Drive with cells and items, an ME
   Terminal (powered), all connected.
2. Build a **Crafting CPU** touching the network: the smallest is one **ME 1k Crafting Storage** next to a cable.
   One CPU = one job at a time, of at most its crafting storage in bytes; a second CPU (not touching the first)
   lets two jobs run in parallel.
3. Build an **ME Pattern Terminal** (it joins the network like the ME Terminal), put **blank patterns** into the network
   (or into its blank slot) and encode them there (below): a **crafting pattern** for each recipe the network should craft.
4. Place a machine (Molecular Assembler for crafting recipes, a GT machine for processing recipes: macerator, EBF,
   wiremill, chemical reactor, ...) with power, put an **ME Pattern Provider on a tile touching it** (left, right,
   above or below: the assembler is one tile, so it is the tile right next to it; a bigger machine is touched at any tile
   of its edge) and connect the provider to the network (the machine needs no cable). Open the provider and
   click a slot with an encoded pattern in hand (or click the provider with a pattern in hand: first free slot).
   The machine needs **no recipe**: the provider sets the pattern's recipe on it for each job. One machine serves
   all patterns of its provider (one job at a time); the provider looks at the tiles on its four sides, so up to three machines
   fit around it when the fourth side is the cable (or any network block) that joins it to the network.
5. Open the ME Terminal, tab **Crafting**: every item and fluid a pattern can make is listed
   (also at 0 in stock). Click one, enter an amount (items, or fluid units), and read the plan preview:
   `Ready: 12 crafts in 3 steps` with what is taken from storage, or the **missing** items and fluids as
   red slot buttons. With something missing the Craft button stays disabled. Click **Craft**; the job
   appears in the **Jobs** tab (and in the window of the CPU that runs it) with its progress and a
   **Cancel** button.
6. The result goes into network storage as it is made (issue #602, as in GT New Horizons' AE2: a job of 1000 items does not
   hold them back until the last one is done); by-products and what is left over of intermediates when the job is done.

### Patterns: encoding and clearing

The **ME Pattern Terminal** (issue #130; GTNH's AE2 has a block of that name, AE2 calls it "ME Pattern Encoding Terminal"; the
ME Terminal has no pattern function there either). One block does both kinds. It is a 1x1 member of the network like the ME
Terminal: it draws its power (8 kW) through the controller, so it needs no pole, and it can be walked over. Its window
(on the left your inventory, as in every ME window):

* **Crafting / Processing** switch.
* **Crafting pattern:** choose a recipe with the recipe button (the game's recipe chooser, with its search). Only
  researched recipes are accepted. The inputs and outputs (fluids too) come from the recipe and are shown.
* **Processing pattern:** up to **9 inputs** and **6 outputs**, each an item or fluid (signal button) with an amount
  per run. The recipe button fills the rows from a recipe ("Fill from a recipe"), which is the quick way to a
  furnace pattern. A product that comes only at a chance (a byproduct at 5 %) stays out of the rows (issue #171): a
  row is what every run gives; the byproduct still goes into the network when it comes. A recipe whose every product
  comes at a chance keeps them (at least 1 of an item). An item with tags (a storage cell, a turret of Quality Turrets
  Reworked) is a row as its plain item: the stacks that carry no tags, label or description (issue #480); an encoded
  pattern, which always carries its tags, cannot be a row.
* **The two slots** are the block's inventory (what lies in them stays when the window closes, is saved, comes out
  when the block is mined and is spilled when it is destroyed; blueprints, copies and clones start empty). The
  **blank pattern slot** takes only blank patterns (a stack): click with blanks in your hand, or shift + click a stack
  in your inventory; click it with an empty hand to take them out, and click the **empty** slot with an empty hand to
  **fetch a stack from the network**. The **output slot** holds one encoded pattern: take it into your hand with a click
  (shift + click: into your inventory); an encoded pattern you put there can be encoded again, loaded or cleared.
* **Encode** (as GTNH's does) takes one blank pattern from the **blank slot**, else one from the **network**, and with
  none in either does nothing and says why. The encoded pattern lands in the **output slot**; **shift + click on
  Encode** puts it straight into your inventory (it stays in the slot when the inventory is full). An encoded pattern
  already lying in the output slot is **encoded again in place**, without a blank. Your hand and your inventory are not
  searched for blanks. The line below the buttons shows how many blanks are in the slot and in the network.
* **Load pattern** copies the encoded pattern in your hand, else the one in the output slot, into the editor (to
  change it and encode it again).
* **Clear pattern** turns the encoded pattern in your hand, else the one in the output slot, back into a blank pattern
  (the blank of the output slot goes into the blank slot) (AE2: shift right click; a click on an item in the
  inventory cannot be caught by a mod, so it is this button).
* Without a working network the window says why (no controller, a conflict, no power) and Encode and fetching blanks
  from the network refuse; the slots can still be emptied. The screen of the block is lit while the network works.

Where the Patterns tab was: a player who looks for it in the ME Terminal now builds an ME Pattern Terminal. Showing
the network's storage inside it (AE2's does) is not part of it.

### The ME Pattern Terminal Ex

AE2-Unofficial's **Pattern Terminal Ex** (issue #416, `PartPatternTerminalEx`; tech ME Autocrafting; an ME Pattern Terminal, an
advanced circuit, a processing unit and an electronic circuit, AE2-U's calculation, engineering and logic processor) is the
ME Pattern Terminal for big **processing patterns only** (GT recipes with many inputs or outputs). A switch chooses between
**32 inputs and 8 outputs** and **8 inputs and 32 outputs**; AE2-U shows the 32 rows on two pages, here they are one grid
that scrolls when the window would not fit the screen (issue #469: the slots, Encode, Load, Clear and the status line
stay below it).
Everything else (the two slots, Encode, Load, Clear, fill from a recipe) is the ME Pattern Terminal's.

**The pipette key for fluids** (issue #754): the game's pipette key (Q) over an item shown in a window puts that item into
your cursor (a ghost of it when you do not carry it), and a config slot takes the item or its ghost from the cursor. A
fluid cannot be in the cursor, so the pipette key over a fluid in an ME window (the terminal's grid, a plan, a pattern or
config slot) makes it your **held fluid**: the title bar of every ME window names it, and a click on a slot that takes
fluids sets it. It stays held from window to window until the pipette key is pressed over anything else or an item comes
into your hand. The rows of both pattern terminals take an item, a ghost or the held fluid the same way.

Both terminals have the buttons ×2, ×3, ×4 and ÷2, ÷3, ÷4 above the rows of a processing pattern (issue #753): they
multiply or divide every input and output amount at once, shift + click the outputs only (a machine with productivity).
A button is off when a row would pass 1 000 000 or an amount does not divide evenly.

* Each player has an editor for each kind of terminal, so the plain terminal never cuts the rows of a big pattern. Rows that
  the other layout does not show stay in the editor but are not encoded.
* "Fill from a recipe" switches to 32 outputs when the recipe has more than 8 products and at most 8 ingredients; a recipe
  with more rows than either layout is refused.
* Load pattern takes processing patterns (a crafting pattern is refused) and picks the layout that fits.
* The patterns are ordinary encoded patterns: a provider, the planner and the jobs take them with any number of rows, and
  the plain terminal loads one with its first 9 inputs and 6 outputs (encoding it there would cut it).

Encoded patterns can be stored in the network like any item (they keep their pattern; equal patterns stack in the
network), but the planner never uses them as ingredients.

### The ME Interface Terminal

The **ME Interface Terminal** (issue #336; AE2's Interface Terminal) is a 1x1 member of the network like the ME Pattern
Terminal: it draws 8 kW through the controller, needs no pole, can be walked over, and its screen is lit while the network
works. It has no slots and no settings. Its window lists **every ME Pattern Provider and ME Interface of its network**, six
to a page (the arrows beside the count turn the pages; on the left your inventory, as in every ME window):

* **Providers first**, grouped by the machine or chest next to them (as AE2's sections), named ones first by name, then in
  the order they were built; then the **ME Interfaces**. A provider of another network is never listed.
* **Each provider:** its name (or "ME Pattern Provider"), where it is, the icons of the machines and chests next to it (or
  "no machine next to it"), and its pattern slots (9 to 36) as in its own window: green, red (why it cannot be used: the
  tooltip) or yellow (a blueprint's pattern waiting for an encoded or a blank pattern). **Click a pattern** to take it into your hand (shift +
  click: into your inventory; in remote view always into the inventory), **click a slot with an encoded pattern in your
  hand** to put it in (a pattern there is swapped into your hand). The tooltip shows what the pattern takes and makes.
* **Each interface:** its config rows (items and fluids with their amounts), shown only; change them in its own window.
* **Search:** what the patterns make, the interfaces' config rows and the providers' names, by the prototype name and by the
  name the game shows you (as the ME Terminal's search). **Filter:** all blocks, only the ME Interfaces, or only the
  providers next to one kind of machine or chest (the list offers the ones next to the network's providers). **Only with
  free slots:** the providers that can take another pattern.
* **Shift + click an encoded pattern in your inventory:** it goes into the first free slot of the first provider of the
  list as it is filtered and searched (so filter by the machine first).
* **Per block:** **Locate** draws a highlight around it for ten seconds (only you see it) and puts a map marker into your
  chat (click it to see the place on the map); **Open** opens the block's own window through the terminal (you need to be in
  reach of the terminal, not of the block; **Back** returns to the list, which keeps your search, filter and page); a
  provider has **Rename**: type its name and press Enter (or click Rename again); an empty name removes it. The name is shown
  in the list and as the title of the provider's window, and goes with blueprints and clones (not with a settings paste).

The search, the filter, "only with free slots" and the page are yours and kept while the window is closed. Nothing runs for
the terminal while no window is open; an open window reads the network's providers and interfaces once a second and builds
the buttons of the visible page only, and only when what they show changed.

### Crafting patterns: the provider sets the recipe

A crafting pattern names a recipe. For each hand-over the provider looks for an **assembling machine** next to it
that can make the recipe: its crafting categories, the recipe researched, no fixed recipe of its own, every item
ingredient fits into a slot, and fluid boxes for the recipe's fluids without pipes (see **Fluids** below).

* A machine that already has the recipe and is idle is used first; else an idle machine is **switched**: the
  provider calls the game's `set_recipe`. The machine must be idle (no craft in progress). **What is left in it**
  (items in its input and output, fluid in its boxes) goes **into the network** first; if the network cannot take
  all of it, the machine is not switched and the job waits. Nothing is lost on a switch.
* **One machine, many patterns:** a machine works for one job at a time. A job that needs a machine that is busy with
  another job (or another pattern) **waits** ("Waiting for a free machine") and takes it at the next step after it is
  free. Jobs take turns: one job per tick (setting "Crafting jobs stepped per tick"), each one every 20 ticks at most.
* **How much at once** (issue #557): a machine gets 16 crafts at a hand-over, or more when it is fast (its crafting speed
  with modules, quality and Acceleration Cards against the recipe's time): enough for two of the job's steps, as far as
  its input slots, its output slot and what the job holds allow (issue #815: an input slot takes what the game lets
  inserters put in, a stack or the recipe's amount times a few crafts, whichever is more, and more crafts in a fast
  machine; so a recipe with more than a stack of an ingredient, the nuclear reactor's 500 of each, is crafted like any
  other. The output slot takes the crafts that fit a stack, and one craft of a product above a stack, which the machine
  delivers whole). While it still works and has
  less than half of that left, the job's step tops it up (the products so far are taken out first and count as done), and
  a machine that would run out or fill its output slot before the job's next step has the job stepped earlier, so a fast
  machine never waits for the job. Since issue #752 this also holds for a crafting pattern with a fluid (its fluid boxes
  are refilled while it works: a box holds only a few crafts' worth, so such a machine stood idle between two steps) and
  for a processing pattern in a machine (more runs go in while it still works; a chest is filled by the blocking modes'
  rules as before). A pattern provider with a lock mode hands over once per unlock, so its machines are not topped up.
  A machine that stands at a **full output** while it still has runs (issue #827: the bonus products of productivity come on
  top of what the hand-over planned, so a chemical plant with productivity modules filled its tank before its last craft)
  has its products taken out at the job's next step, whether or not more runs go in; before, such a job waited forever.
  Not for ingredients with data (they get their batch when the machine is idle, as before).
* The machine keeps the recipe of the last job; it is never switched back.
* **Cannot make it:** a pattern whose machines cannot make the recipe is no pattern of the network: the provider
  window shows why (`category`: no machine of the right kind, `not-researched`, `fixed-recipe`, `stack`, the fluid
  reasons, `furnace`: a furnace has no recipe setting), and the crafting tab's info line counts it.

### Processing patterns: furnaces, machines with their own recipe, lines

A processing pattern has free inputs and outputs. The provider **pushes the inputs** into what is next to it:

* a **furnace** (stone, iron or steel furnace, any `furnace` machine): it picks its recipe from the input. Encode the
  furnace recipe as a processing pattern ("Fill from a recipe" in processing mode). A crafting pattern next to a
  furnace is no pattern (status `furnace`).
* an **assembling machine**, when the pattern **names the recipe it was encoded from** (the ME Pattern Terminal's
  "Fill from a recipe" and the patterns encoded from a machine's recipe do; issue #158 of ME Network): the provider
  treats the machine as for a crafting pattern. It needs the recipe's category, no fixed recipe of another one, the
  recipe researched and fitting boxes; an idle machine that has another recipe or none is **switched** to the
  pattern's recipe (what is left in it goes into the network first), a busy one is used when it is done. Any
  assembling machine works so, the Molecular Assembler and the machines of other mods (Gregtorio's tiers) alike; a
  machine is switched between the patterns of its jobs one job at a time.
* an **assembling machine with a recipe of its own**, for a processing pattern that names **no recipe** (written by
  hand): the inputs go into it like an inserter would put them, and the provider never changes the recipe. A machine
  without a recipe cannot take such a pattern (`no-recipe`).
* Machines the provider cannot switch: a **furnace** chooses by its input (above); a **rocket silo** (its recipe is
  fixed) and a **lab** are no machines of a provider.
* a **chest** (iron, steel, logistic chest): the start of a production line. Items only. A job hands over up to 16 runs
  at a time and, with the provider's blocking mode off, fills the chest as long as it has room.

**Blocking mode** (issue #335, AE2-Unofficial's Blocking and Smart Blocking; the drop-down in the provider window) is for
the **chests** next to the provider, so that the inputs of two patterns never mix at the start of a line:

* **Off** (default): as above.
* **Blocking:** nothing goes into the chest while it holds **any item** (as AE2: anything in it blocks, not only the
  pattern's inputs). One hand-over (up to 16 runs of one pattern), then the next only when the line has emptied the chest,
  also for the same pattern.
* **Smart blocking:** the same, but the pattern this provider pushed **last** may push again while the chest still holds
  something (its own inputs, as AE2's smart blocking remembers the last pattern); another pattern waits until the chest
  is empty.

A job that waits for such a chest shows "Waiting for the chest of a provider in blocking mode to be emptied" and tries
another machine or chest of the pattern meanwhile; like any wait, no progress at all for 5 minutes fails it. **Machines**
are not affected: a machine next to a provider gets work only when it is idle and no job uses it, which blocks it already.
A chest next to two providers that hold the same pattern follows the mode of the first of them in the pattern order.
The mode goes with blueprints, settings paste and clones.

**Lock until the result is back** (issue #346, AE2-Unofficial's Locking "until the result"; "Lock crafting" in the provider
window), also for the chests next to the provider, with or without a blocking mode: after a hand-over into one of its
chests the provider puts **nothing more into its chests** until the **main product** of what it handed over (the
pattern's first output row times the runs: 16 runs of "stone -> pipe" wait for 16 pipes) has come into the network,
**from anywhere** (an import bus, an interface, the terminal), whether a job takes it or it is stored. For lines that
must finish one batch before the next starts. The window shows what a locked provider still waits for ("Locked until
these are back: 6 pipes") and an **Unlock** button (when the result will not come, for example after a cancelled job);
switching the lock off releases it too. A job that waits for it shows "Waiting for the result of the last hand-over of a
locked provider". Machines are not locked: a machine gets its next batch only when it is idle and its products are
collected. The setting goes with blueprints, settings paste and clones (a lock in effect does not).

**Locks by the circuit condition** (issue #429, AE2-Unofficial's Lock Crafting Card and its `LockCraftingMode`, here without a
card: the maintainer's choice). The provider has the circuit condition of the buses (issue #412; since issue #628 it takes
the wires itself and the condition is set in its window, below the slots). "Lock crafting" in the provider window:

* **While the condition does not hold** (AE2: "lock while low"): nothing is handed over while the condition is false.
* **While the condition holds** (AE2: "lock while high"): nothing is handed over while it is true.
* **Until the condition turns true** (AE2: "lock until pulse"): after each hand-over nothing more is handed over until the
  condition becomes true again (a rise; a condition that stays true does not release it).

These lock every hand-over of the provider, into its chests and into its machines and assemblers (AE2's interface pushes
nothing while locked). Without a wire, or with the condition switched off, they lock nothing (as an inserter's condition).
The window says when the provider is locked by the condition; a job that waits for it shows the locked provider's wait. The
condition of each provider whose condition is on is read at most every 10 ticks (16 blocks per tick, the
budget of issue #412); a provider without a lock mode pays nothing. Unlock and changing the mode release a lock until the
condition turns true. The mode goes with blueprints, settings paste and clones, the wires and the condition as on the buses.

**Outputs** come back in two ways, and both count:

1. from the machine's output (items and fluid output boxes), collected when the machine is idle again;
2. **into the network**, through an ME Import Bus, an ME Interface, a fluid interface or bus, or the terminal: while
   a job waits for the outputs of a processing pattern, **every item or fluid of those kinds that enters the
   network is taken by the job first** (up to what its runs still owe), as in AE2. Outputs that a storage bus merely
   sees appearing in a chest do not count (they are not inserted).

A run is done when the outputs the job wants of it are back: the item it was planned for (and what a later step
needs of it), not every row of the pattern (issue #171). Another output, such as a byproduct listed in the pattern,
goes into storage when it comes and never holds the job, as GT New Horizons' AE2 ends a job by its requested
output. (A job started before this change still waits for every row.) Until then the job shows "Waiting for the outputs of a processing
pattern to come back"; with no progress at all for 5 minutes it fails (and gives back what it still holds). What a
job pushed into a chest is in the line: a cancelled or failed job cannot take it back, and outputs that come back
later simply go into storage. If a machine takes none of the inputs (wrong recipe, full), they come back into the job
and that machine is not used again by that job.

### Several patterns for one item: the pattern order

If several patterns make the same item or fluid, they are tried in **pattern order**: providers with a higher
**priority** first (set in the provider window, -1000 to 1000, default 0), at the same priority the provider built
first, within a provider by slot. The planner takes the first pattern whose plan needs nothing missing, else the
first one. Equal patterns in two providers are one pattern: its machines are pooled.

### Rules for pattern machines

* **Dedicate them to the network.** While a job runs the CPU puts ingredients into the machine
  and takes its products out, and crafting patterns change its recipe. Do not feed them with inserters, belts or
  pipes as well.
* A provider that is not connected to the network, or that touches no machine, makes no pattern; its patterns stay
  in it. ME Molecular Assemblers connect the network (issue #560), so a block of providers and assemblers needs no cable
  inside: one cable or ME block at its edge is enough. Two networks that touch through an assembler are one network (with two
  controllers: a conflict; an older save says so once in the chat). An ME Molecular Assembler is one tile (it was 3x3 before 0.5.0): it has to stand on a tile next to the provider, one
  tile further away is no neighbour. Assemblers of an older save keep their centre and are one tile now, so a provider that
  touched the edge of the old block is one tile away until you move the assembler or the provider: its patterns then say "No
  machine or chest next to the provider", and a job that was waiting for it waits for a machine (it holds its ingredients
  and goes on when the machine is moved, or you cancel it).
* The machine has to work on its own: power (or fuel), a mold in the mold slot if the recipe
  needs one, modules as you like. A machine that cannot run makes the job wait; it fails after
  5 minutes without progress and returns its items.
* **Fluids:** once `me-fluid-storage` is researched (see below), recipes with fluid ingredients
  or fluid products work as patterns, provided the fluid boxes the recipe uses have **no pipes
  connected**: the network fills the input boxes and drains the output boxes itself. The
  Molecular Assembler has no fluid boxes, so fluid recipes need a GT machine (chemical reactor,
  extractor, ...). Not usable, and counted per reason in the crafting tab's info line: patterns
  that need more of one ingredient than fits into a machine slot (`stack`), no usable box for the recipe
  (`fluid-box`: no matching box, a furnace or a chest with fluids; not the size of a box, issue #821: the game makes a
  machine's boxes as large as its recipe needs once the recipe is set, at least four crafts' worth in and three out), a pipe on a used
  box (`fluid-pipes`; also at a machine that switches its boxes off without a recipe, as Gregtorio's machines do: the
  pipe is found from the machine's connections before it is switched, issue #164 of ME Network; the provider hands
  every fluid ingredient over itself, so a pattern machine needs no pipes), and recipes that need a fluid temperature
  no fluid can have (`fluid-temperature`: above the
  fluid's maximum temperature; see "Temperature" under "Fluids": the network keeps every temperature, so a recipe that
  needs hot steam takes the hot steam the network holds).
* **Every quality** (issue #352, the maintainer's choice of AE2-Unofficial's substitutions for Factorio, which has no ore
  dictionary and no damage values: its "same item, other variant" is the quality). A crafting pattern names its recipe
  **with a quality** (the Pattern Terminal's recipe chooser shows the qualities the force has researched; another one is
  refused, "That quality is not researched"): its machine is set to the recipe in that quality and gets the ingredients in
  that quality, so a pattern of the gear recipe in uncommon makes uncommon gears from uncommon plates. A processing
  pattern's rows name items with their quality (the picker's quality row); "From recipe" fills them in the recipe's
  quality. The planner counts and takes every quality apart: an uncommon plate is never used for a normal one. The
  terminal lists the craftable items with their quality, a level maintainer's row keeps an item in a quality, and "craft
  what the circuit asks" reads every quality's signal. Normal quality keeps the plain item name everywhere, so patterns,
  plans and jobs of older saves are unchanged. AE2-U's substitution flags (another variant of an ingredient may stand in)
  are not built: a Factorio machine takes its ingredients only in its recipe's quality.

### Patterns in providers: mining, destroying, blueprints

* **Mined** (by hand or by robots): the patterns come with the provider (into the inventory or the robot's cargo).
  **Destroyed**: they drop on the ground. A provider that disappears without an event (removed by another mod's
  script) drops them where it stood, at the next scan.
* **Blueprints, copy and paste:** a blueprint keeps the provider's priority and its **patterns as data**. An encoded
  pattern is an item, so a blueprint never creates one out of nothing: a provider built from a blueprint shows the
  patterns it still waits for as yellow slots and fills each one from the first of these that has one (issue #558):
  1. an **encoded pattern of the same pattern in your inventory** (when you build the provider or paste the blueprint
     over it yourself),
  2. an **encoded pattern of the same pattern in its network** (taken out of the network),
  3. a **blank pattern in your inventory** (encoded into the slot),
  4. a **blank pattern of its network** (as soon as the network has one, within a few seconds).

  Encoded patterns come first, so nothing is encoded twice. A provider built by robots has no player: only the network's
  patterns count. While patterns wait, the provider says so on the map (a yellow status "Waiting for N blank patterns"),
  its window has a line above the slots, and the player who built it is told once (a flying text at the block, or a
  chat line with its place when robots built it). Click such a slot to forget it. Old blueprints (0.4.1 and older) with
  a furnace recipe choice give a processing pattern of that recipe, the same way.
  Its **Pattern Capacity Cards** come first (issue #590), in the same order: from your inventory when you build or paste
  it yourself, then from the network; robots take them from the network. A card neither had is waited for: it comes
  from the network as soon as the network has one, and the patterns of the slots it gives are filled then. While cards
  wait, the yellow status says "Waiting for N cards" (with the patterns: "Waiting for N cards and M patterns"), the
  window lists them above the card slots, and the player is told as for the patterns. Robots never take a card from a
  chest or from your inventory: put the cards into the ME network.
* **Settings paste** (shift + right click on one provider, shift + left click on another; issue #585) does the same with the
  source's patterns: each goes into the same slot of the destination when that slot is empty and is filled in the order
  above, from your inventory first; a slot that holds a pattern keeps it, and what finds nothing waits.
* **Return all patterns** (a button in the provider's window, issue #585) puts every pattern of the provider into its
  network as an encoded pattern and forgets the ones it waits for; what the network has no room for stays.
* **Settings paste** (shift right click, shift left click) and cloning copy the **priority**, the **blocking mode**
  (issue #335) and the **lock** setting (issue #346); patterns are items and stay where they are.
* **The name** a provider got in the ME Interface Terminal (issue #336) goes with blueprints and clones, not with a
  settings paste (two providers of one name would not help to find either).

## Crafting CPUs

A Crafting CPU is built, as in AE2, from **crafting blocks** (issue #6). Every block is 1x1, a member of the ME network
like any ME block (it draws its power through the ME Controller; without power the CPU waits). **Any group of touching
crafting blocks that is a solid rectangle (no gaps) and holds at least one crafting storage is one Crafting CPU.**
There is no core block, and any number of CPUs may be in a network; two CPUs must not touch (touching blocks are one
group).

| Block | Crafting storage | What it does | Power | Recipe (standalone) | Technology |
|---|---|---|---|---|---|
| ME Crafting Unit | | fills the rectangle | 4 kW | 4 iron plates, 2 advanced circuits, 2 fluix cables, 1 electronic circuit | `me-autocrafting` |
| ME 1k Crafting Storage | 1 024 bytes | holds the job | 4 kW | crafting unit + 1k storage component | `me-autocrafting` |
| ME 4k Crafting Storage | 4 096 bytes | | 8 kW | crafting unit + 4k storage component | `me-autocrafting` |
| ME 16k Crafting Storage | 16 384 bytes | | 16 kW | crafting unit + 16k storage component | `me-co-processing` |
| ME 64k Crafting Storage | 65 536 bytes | | 32 kW | crafting unit + 64k storage component | `me-co-processing` |
| ME 256k Crafting Storage | 262 144 bytes | | 64 kW | crafting unit + 256k storage component | `me-quantum-crafting` |
| ME 1024k Crafting Storage (issue #415) | 1 048 576 bytes | | 128 kW | crafting unit + 1024k storage component | `me-crafting-storage-1024k` |
| ME 4096k Crafting Storage | 4 194 304 bytes | | 256 kW | crafting unit + 4096k storage component | `me-crafting-storage-4096k` |
| ME 16384k Crafting Storage | 16 777 216 bytes | | 512 kW | crafting unit + 16384k storage component | `me-crafting-storage-16384k` |
| ME Singularity Crafting Storage | 2^53 bytes (AE2-Unofficial: Long.MAX_VALUE) | | 1 MW | crafting unit + 8 Singularity storage cells | `me-crafting-storage-singularity` |
| ME Crafting Co-Processing Unit | | the CPU hands work to the machines once more per step | 32 kW | crafting unit + processing unit | `me-co-processing` |
| ME 4x / 16x / 64x Crafting Accelerator (issue #415) | | counts as 4 / 16 / 64 co-processors | 64 / 128 / 256 kW | 4 of the one below (the 4x: 4 co-processing units) | `me-crafting-accelerators` |
| ME 256x / 1024x / 4096x Crafting Accelerator | | counts as 256 / 1024 / 4096 co-processors | 512 kW / 1 MW / 2 MW | 4 of the one below | `me-crafting-accelerators-2` |
| ME Crafting Monitor | | shows the job | 4 kW | crafting unit + small lamp + electronic circuit | `me-autocrafting` |

* **The smallest CPU** is a single 1k crafting storage touching a cable: it runs a job of 100 electronic circuits from
  plates (932 bytes). Bigger CPUs: more or bigger storage blocks in one rectangle (their bytes add up), filled up with
  crafting units, co-processing units and monitors as you like.
* **Bytes of a job** (AE2's rule): the amount ordered, plus for every step of the plan its crafts and all the
  ingredients of those crafts (1 byte per item, 1 byte per 10 fluid units), plus 8 bytes per step and per item or
  fluid taken from storage. 100 electronic circuits need 932 bytes, 50 processing units from plates, plastic and acid
  12 189 bytes (a 16k crafting storage).
* **One job per CPU.** A job starts only when a CPU of the network is free and big enough; it takes the smallest one
  that fits, or the one chosen in the Crafting tab's **CPU** drop-down (issue #350, AE2-Unofficial's CPU choice in the
  confirm screen: "Automatic", or one of the CPUs that can take the job now).
* **Merging** (issue #418, AE2-Unofficial's `mergeJob`): a player's request for an item that a player's job crafts already
  joins that job when its CPU has room for both plans' bytes: the button says **Merge**, the drop-down lists that CPU as
  "(merge into its job)", and "Automatic" prefers it to a free CPU (as AE2-Unofficial does). The ingredients of the new plan
  are taken at once, its steps add their runs to the job's, and the job's amount grows; the job crafts both. A request of
  automation (a level maintainer, a Crafting Card, the circuit interface) never merges and is never merged into: it needs a
  free CPU, as before. Cancelling the job cancels both.
* **The CPU's mode** (issue #350, AE2-Unofficial's CraftingAllow), set in the CPU window: **Every request** (as before),
  **Players only** (the terminal's Craft button) or **Automation only** (level maintainers and the circuit interface).
  A CPU that does not take a request is skipped as if it were busy; a job waiting for a CPU takes only one whose mode
  allows it; when only such CPUs are free, the Craft button says so. The mode belongs to the whole CPU: a block added
  keeps it, the parts of a split CPU keep it, and it survives a mod update. Otherwise the Craft button tells why ("needs N bytes, the biggest CPU has M", or "every CPU that can take
  it is busy") and starts nothing; a level maintainer waits and tries again.
* **Speed:** every co-processing unit lets the CPU hand one more batch to the pattern machines per step: a CPU with n
  co-processors is 1 + n times as fast. It matters when a job has many machines for the same
  pattern; the machines still craft at their own speed. Three co-processors make a CPU as fast as the old Quantum CPU.
  Issue #415: AE2-Unofficial's **crafting accelerators** count as 4 to 4096 co-processors (each made from four of the one
  below); until 0.5.5 at most 16 co-processors counted. A step hands over 6 times 1 + the co-processors at most, and never
  more than the map setting **Crafting job operations per step** (1024; AE2-Unofficial has no such cap): a CPU above about
  170 co-processors is only faster with a higher setting, which makes a step of a job with that many free machines cost
  more time in one tick. A step only spends what it hands over: a job with few machines costs the same on any CPU.
* **Crafting storage above 256k** (issue #415, AE2-Unofficial's): 1024k, 4096k, 16384k and Singularity crafting storage,
  each after the storage cells of its tier. The Singularity block's 2^53 bytes are practically no limit.
* **Not a CPU:** a group with a gap or a corner missing, or one without crafting storage, is no CPU: its blocks stay
  dark (the blocks of a CPU are lit) and its window says why ("its 7 blocks do not fill their 3 x 3 area", "it has
  no crafting storage").
* **The plan preview** in the terminal's Crafting tab shows the bytes the job needs and the CPUs of the network: those
  that can take it now, those big enough but busy, those too small (each with its number, size, bytes and
  co-processors). The Craft button is off when no CPU can take it now.
* **The CPU window** (click any block of the CPU): status, size, crafting storage used by its job and total,
  co-processors and speed, monitors, the mode (**Requests**, issue #350), and the job with its progress and **Cancel**.
* **ME Crafting Monitor:** shows the item or fluid the CPU is crafting and the amount still to make on its face: it
  counts down as the job's machines finish crafts (several monitors all show it).
* **Changing a running CPU:** remove a block and the job **pauses** with everything it holds (nothing is lost: its
  items and fluids are kept by the job, not by the blocks). It goes on as soon as a free CPU of the network is big
  enough, which may be what is left of its own CPU; until then it shows "Paused: waiting for a free CPU with at least
  N bytes", and **Cancel** gives everything back. A block added to a running CPU (a co-processor) helps at once.
* Blueprints, copy and paste and cloning build the blocks; they form a CPU when the rectangle is complete.

### The old Crafting CPUs (legacy)

The single 2x2 CPUs of earlier versions (issue #38: ME Crafting CPU, ME Co-Processing Crafting CPU, ME Quantum
Crafting CPU) are **gone** since 0.5.1 (issue #145). Loading an older save removes the placed ones; a job that ran on
one is **paused** with everything it holds (nothing is lost) and goes on as soon as a multiblock CPU of its network is
free and big enough (**Cancel** gives everything back). Each of them in an inventory or a chest becomes a **1k
crafting storage** (`migrations/me-network-legacy-cpus.json`). Build a multiblock CPU where they stood.

## Monitors: ME Storage, Conversion and Throughput Monitor

Tech `me-network` (issue #353, AE2-Unofficial's monitors, `appeng/parts/reporting/`). Three 1x1 blocks, members of the
network like the terminals (the controller draws their power, 2 kW each; they can be walked over). Click one to choose
the item (with its quality) or fluid it shows; its face then shows that resource's icon and what the network holds of
it, refreshed about once a second (at most 4 monitors a tick, each at most every second).

| Monitor | Shows | Also |
|---|---|---|
| ME Storage Monitor | the resource and its amount | |
| ME Conversion Monitor | the same | while its window is open, a stack shift-clicked in your inventory goes into the network (AE2: shift right click); when it is **locked**, **Take a stack** gives you a stack of its item (AE2: a click on the locked monitor) |
| ME Throughput Monitor | the amount and how fast it changes (measured over the last ten seconds) | the unit of the rate: per tick, second, minute or hour (AE2: shift click cycles it) |

**Lock:** a locked monitor keeps its resource (AE2 locks with a wrench; Factorio has none, the window has a box).
Settings paste, blueprints and clones carry the resource, the lock and the unit.

## Keeping items in stock: ME Level Maintainer

Tech `me-automation` (needs `me-autocrafting`, `me-level-emitter` and Circuit network). The **ME Level Maintainer** is
a 1x1 block and a member of the network; the controller draws its power (30 kW), it needs no pole and works exactly
when its network does.

1. Connect it to the network. Autocrafting must work for the resource: a pattern
   (an encoded pattern in a provider next to a machine) and a Crafting CPU big enough for the difference.
2. Click it: its ME window opens. It has **five rows** (issue #351, as GT New Horizons' level maintainer): in each,
   choose the item or fluid in the signal button and type the amount to keep (items, or fluid units) and, if you
   like, a **batch**: at most this much per crafting job (0: the whole difference at once). Each row works on its
   own: its own job, stock and status (the column on the right).
3. When the network holds less than that amount, the maintainer starts a crafting job for the
   difference, the way the Craft button does. It checks about once a second (several maintainers take
   turns, see **Design**).
4. While that job runs, it starts no other one for that row; nor does it while any other job of the network crafts
   the same resource (for example one you started in the terminal). When the job is done and the stock
   is reached again, it waits until the stock drops. A row with a batch starts the next batch when its job is done
   and the stock is still below the amount. The maintainer starts at most one job per check, so its rows start one
   after the other; the status line shows the most urgent row.

What the window says:

| Status | Meaning |
|---|---|
| Enough in stock | nothing to do |
| Crafting job N is running | its job; the progress is also in the terminal's job list |
| Another job of this network is crafting it | waits for that job |
| Waiting for a Crafting CPU with a free job slot | all CPUs are busy: the maintainer does not queue jobs, it waits and tries again |
| Waiting for a free Crafting CPU that is big enough for the job | the CPUs that could take the job are busy |
| Waiting: the job is bigger than every Crafting CPU of this network | add crafting storage (or keep a smaller amount) |
| Cannot craft the difference, missing: ... | the plan lacks raw materials; it tries again every 5 seconds |
| No pattern for this item or fluid | no usable encoded pattern for it in a provider of the network |
| Switched off by the circuit condition | the circuit or the logistic condition does not hold (see below) |
| The ME Controller has no power / Not connected to an ME network | the network does not work; the maintainer sleeps until it does |

**Circuit network** (connect a red or green wire to the maintainer):

* **On/off:** tick **Enable if** in the panel right of its window (issue #639) and set the condition
  (signal, comparator, number; it is the lamp's circuit condition). While the condition is false it
  starts nothing; a running job goes on.
* **Logistic network** (issue #639): standing in a logistic network's area, tick **Connect** in the panel and set a condition
  on the network's contents (the lamp's own logistic condition). While it does not hold the maintainer starts nothing; with
  both conditions on, only while both hold. Connected outside every logistic network, it is off, as a vanilla lamp is.
* **Amount from the circuit:** tick a row's box in the panel. The signal of that row's item or fluid on
  the wires (red plus green) is then the amount to keep, instead of the number field. No signal means
  0 (keep nothing).
* **Craft what the circuit asks** (issue #351): with this box ticked the rows are not used; every item and fluid
  signal on the maintainer's wires (red plus green, every quality apart: issue #352, the 20 largest) is an amount to keep, each with
  its own job. A constant combinator (or a whole circuit) wired to the maintainer asks for several resources at once.

**Copying:** shift right click and shift left click copy the rows (resource, amount, batch, circuit option) and
"craft what the circuit asks" to
another maintainer (the game copies the circuit condition). Blueprints, copy and paste (ctrl+C, ctrl+V)
and cloning keep them.

## Circuit and logistic condition of the buses and the ME Interface (issues #412, #628, #639)

AE2's **Redstone Card** (AE2-Unofficial: the import and export bus's redstone modes) is Factorio's circuit condition here, on
the **ME Import Bus, ME Export Bus, ME Storage Bus and ME Interface** (and the ME Pattern Provider's locks), without a card.
Since issue #628 the blocks take red and green wires **themselves**, like any combinator (one hitbox per block; the wire
connector is drawn in the south-east corner of the tile). The condition is set in the circuit network panel right of the
block's ME window (issue #639, shown while the block has a wire): **Enable if**, the signal ("Everything" and "Anything"
too), the comparator and a number or a second signal, and a line that says whether it holds. The ME Interface's own contents are never on its wires (the script keeps the container's
"read contents" off), so they do not mix with the signals its condition and its rows read.

Until 0.5.11 the blocks could not take wires, so each had a small hidden **ME Circuit Connector** (a lamp) in that corner, a
second selection box with the game's lamp window. Saves and blueprints are converted: when a save of 0.5.11 or before is
loaded, every bus and pattern provider becomes the new block at its place with everything it had (settings, filters, cards,
priorities, patterns, locks, running crafting jobs, its place in the network), and every old connector gives its wires and
its condition to its block and is removed. An old blueprint (or copy) builds the new blocks; its connectors hand their wires
and conditions to the blocks the same way.

* While the condition is on, a wire is connected and the condition does not hold, the block is **off**: a bus moves nothing,
  a storage bus's chest, wagon or tank is no storage of the network (the terminal no longer shows what is in it), an
  interface neither fills its rows nor imports. Its window says "Off". Without a wire the condition does nothing, as on an
  inserter. AE2-Unofficial has the Redstone Card on the import and export bus only; the storage bus and the interface are
  an addition (the maintainer's choice).
* **Logistic network** (issue #639, as a vanilla inserter): a block that stands in the logistic area (the orange area) of a
  logistic network of its force has the **Logistic connection** section in its panel: **Connect** and a condition on the
  network's contents (an item signal counts the items of that quality in the network's chests; another signal, also
  Everything and Anything, never holds, as in the game). While it does not hold the block is off, as by the circuit
  condition. **With both conditions on, the block works only while both hold**; the pulse mode and the provider's locks read
  both together. Measured on a real inserter: a block connected to the logistic network but outside every logistic network
  (also inside a construction area only) is **off**, while a circuit condition without a wire does nothing; the panel keeps
  the section while the block is connected, with "No network in range", so it can be switched back. A block looks its
  logistic network up at most every 5 seconds (at once when that network is gone) and follows its contents within about 10
  ticks.
* **Pulse** (ME Export Bus, a checkbox in the circuit panel, AE2's "once per pulse"): the bus moves what one visit allows each
  time the condition turns true, and nothing in between.
* **Rows from the circuit** (ME Interface, a checkbox in the circuit panel): every item and fluid signal on the connector's wires
  with a positive value is a row of that amount, in the order of the names, as many as the interface has rows (a fluid row at
  most a side's volume). The window lists them. The rows set by hand stay and work again when the option is off. The
  interface's sides tied to a row follow the row's number.
* A block follows its condition within about 10 ticks (up to 16 blocks are checked per tick); a block without a
  condition, logistic connection, pulse or rows from the circuit costs nothing for it, wired or not.
* Blueprints, copy/paste and clones hold the wires, both conditions and the pulse and rows settings; a settings paste from
  block to block (of the same kind) copies the conditions too, and so does the ME Memory Card. A blueprint made before
  0.5.12 has no logistic part: the block it builds is not connected.

## Circuit network: ME Circuit Interface

Tech `me-level-emitter` (issue #679: needs ME Network and Circuit network, red and green science; before, ME
Automation). The **ME Circuit Interface** is a constant combinator (no power) connected to the
network. Connect red or green wires to it: they carry

* every item of the network (with its quality) and every fluid, fluids rounded down to whole units (a fluid's
  temperatures added up: a signal has no temperature, issue #159), or
* only the resources chosen as **filters**: click it, its ME window has up to 20 signal buttons and the
  output on/off switch. Items and fluids only; without filters everything is sent.

The signals are refreshed about once a second, and only when the network's contents changed (all circuit interfaces
of the map together at most 10 times per second, setting "Circuit interface updates per second": with many
interfaces each one less often). The signals are listed by type and name (the 1000 largest amounts when there are
more). Since issue #420 a refresh writes nothing when the amounts are the ones it wrote (contents that moved but came
back to the same totals), and only the signals whose amounts changed when they are at most three (the same signals in the same order; writing one
signal costs the game about a fifth of writing the whole list); else the whole list as before. The network writes the combinator's signal list: entries added by hand are replaced, extra sections are removed; the combinator's on/off switch still turns the
output off (also in the ME window). Filters are copied by settings paste and kept in blueprints, copy and
paste, and clones. Since
issue #68 the ME Controller has no circuit connection (it was a roboport): the Circuit Interface is the way to
read the network. Items with tags (loaded cells) count under their item. Up to 1000 signals per interface (the
largest amounts first).

**Missing for crafting** (issue #809, asked for on the mod portal by GennP): the switch above the filters changes what
the interface sends. **Network contents** is the list above and the default. With **Missing for crafting** it sends what
the network's automatic crafting lacks instead: when a **level maintainer** or a **Crafting Card** (ME Interface, ME
Export Bus, ME Logistic Interface) cannot start its crafting job because the network lacks raw ingredients (the maintainer
says "missing"), every such ingredient is one signal, an item with its quality, a fluid with its temperatures added up and
rounded up to whole units. The value is what is still missing: what the failed starts lacked together, less what
arrived in the network since. So a lamp or a combinator can call for iron ore, switch on a train stop or sound an alarm
with exactly the amount that is needed.

* The signals follow about once a second, as the contents do. A signal goes down as the material arrives and goes away
  when it is all there, when the job starts, or when the block stops asking (its row is cleared, it is switched off or
  removed: the note of a failed start lasts about 11 seconds after the last try; a maintainer tries every 5 seconds).
* The filters apply in both modes: with filters only those items and fluids are sent.
* Only automation counts. A crafting request you start yourself in a terminal (the Craft button) that lacks ingredients is
  not sent: the terminal shows what it lacks, and nothing tries it again.
* It is the same list the ME Logistic Interface asks the robots for ("Request what crafting lacks"). Only the raw
  ingredients are named, not the intermediate products the job would craft itself.
* The mode is copied by settings paste and kept in blueprints, copy and paste, and clones; a blueprint made before this
  version builds an interface that sends the contents, and so does every interface of an older save.
* Cost: nothing in the contents mode. In this mode the network's list is made at most once a second, and only while the
  notes or the network's contents changed; it holds a handful of entries. No new periodic task: the interfaces share the
  queue and the budget "Circuit interface updates per second".
* For other mods: `remote.call("gregtorio-me-circuit", "set_circuit_mode", entity, "missing" or "contents")`;
  `get_circuit` returns `mode`.

### ME Level Emitter

Tech `me-level-emitter` (issue #679: needs ME Network and Circuit network, red and green science, so an ME Interface or a
bus can be switched by what the network holds long before autocrafting; before, ME Automation; issue #355,
AE2-Unofficial's Level Emitter, `PartLevelEmitter`). A constant combinator connected to
the network that gives **one signal**, its output signal with the value 1 (the green check unless another signal is set
in its window), while the network holds **at least** the threshold of its item or fluid (**At or above**, AE2's "emit when
levels are above or equal") or **less** than it (**Below**). With **Stored energy** it compares the energy the network's ME
Controllers hold (J) instead. A network that does not work gives nothing. Checked several times a second (a queue with a
budget of 8 emitters per tick, each at most every 10 ticks); the signal is written only when it changes. Resource, threshold,
mode and output signal are copied by settings paste, blueprints and clones. AE2's Crafting Card mode (emit to have something
crafted) is the level maintainer's job here; the Fuzzy Card is not taken over (an item filter names one quality).
Standalone recipe (AE2's: a calculation processor and a redstone torch): an advanced circuit and a decider combinator.

### ME Advanced Level Emitter

Tech `me-automation` (issue #443, AE2-Unofficial's Advanced Level Emitter, `PartAdvancedLevelEmitter`). The level emitter with
**six rows**, each an item or fluid with its own **threshold**, **Active** or not, **Inverted** or not, and one output signal
(value 1, the green check unless another is set):

* a row holds while the network has at least its threshold of the resource; inverted, while it has less;
* only active rows with a resource count (a row is active once it gets a resource; AE2-Unofficial starts its rows inactive);
* the rows are joined by **OR** (any active row holds, AE2-Unofficial's default) or **AND** (every active row holds), as in
  AE2-Unofficial (its setting `ADVANCED_LEVEL_EMITTER_LOGIC`; the joining is ported from its `isLevelEmitterOn`);
* without an active row, or without a working network, it gives nothing. No stored-energy row (AE2-Unofficial's has none).

The window shows each row's amount in the network now. It is checked by the level emitters' queue and budget (8 emitters per
tick, each at most every 10 ticks; a visit reads up to six amounts) and writes its signal only when it changes. Rows, logic and
signal are copied by settings paste (from another advanced emitter), blueprints and clones. Standalone recipe (GT New
Horizons': an EV circuit and a level emitter in the assembler; AE2-Unofficial has none of its own): an ME Level Emitter and a
processing unit.

### ME Toggle Bus and ME Inverted Toggle Bus

Tech `me-automation` (issue #355, AE2-Unofficial's `PartToggleBus` and `PartInvertedToggleBus`). A **cable piece** that
connects whatever touches it, like the cable, but only while it is **joined**:

* **ME Toggle Bus:** joined while its **circuit condition** holds. Connect it to a circuit network and open it: its window is
  the game's lamp window, with the condition (AE2's redstone). Without a wire, or without the condition switched on, it is
  open, as AE2's toggle bus without a signal.
* **ME Inverted Toggle Bus:** the opposite: joined while the condition does **not** hold, also without a wire.
* **Open**, the bus is no member: the networks on its sides are **apart**, as if a cable piece were taken out; each part has
  its own storage, power and crafting (a part without a controller does not work). **Joined**, they are one network again
  (two controllers then are a conflict, as for any network). Its tooltip says "Joined" or "Open".
* Crafting jobs and windows go through a split as through a removed cable: a job whose machine is on the other side waits
  and goes on after the join; nothing is lost.
* The bus follows its condition within about 10 ticks (a queue with a budget of 8 buses per tick); a switch costs what
  taking out or placing a cable costs (`docs/PERFORMANCE.md`). Blueprints, settings paste and clones keep the condition
  (the game copies a lamp's). It can be walked over; its picture always shows the cable's four arms. Joined, it draws
  500 W through the controller.
* Standalone recipes (AE2's: 2 redstone, 2 cables and a lever; the inverted one from a toggle bus): 2 fluix cables, 2 copper
  cables and a power switch; the inverted one from a toggle bus (AE2 also turns it back; left out here, a recipe loop).

## Settings in blueprints and copy/paste

| Entity | Settings | Settings paste | Blueprint, copy/paste, clone |
|---|---|---|---|
| ME Pattern Provider | priority; its blocking mode (issue #335) and lock (issue #346); its patterns (blueprint only, encoded from blank patterns of the network); its Pattern Capacity Cards (the copy wants them from the player, then the network); its name (issue #336) | yes (priority, blocking mode, lock, cards; patterns into its empty slots, as from a blueprint, issue #585) | yes (patterns pending a blank pattern, blocking mode, lock, cards, name); clone: priority, blocking mode, lock, cards, name |
| ME Interface | config rows (item with quality, or fluid; amount), the four sides, the priority, its Interface Capacity Cards (the copy wants them from the player, then the network), the circuit condition and its wires | yes | yes (old blueprints with slot filters are converted); the cards first, so the rows they give room for are there |
| ME Import Bus, ME Export Bus | filters (items and fluids, also the ones kept beyond its Capacity Cards, issue #413); which cards it has; the circuit condition and its wires | yes (the cards from your inventory, then the network; extra cards into your inventory) | yes (the cards are taken from the network as soon as it has them) |
| ME Storage Bus | mode, priority, filters (items and fluids), filter on extract; which upgrade cards it has; the circuit condition and its wires | yes (the cards from your inventory, then the network; extra cards into your inventory) | yes (the cards from the network, when it has them) |
| ME Drive | priority, the partition of each slot | yes (every slot) | yes; the cells are items, not settings: a drive from a blueprint is empty, a slot keeps its partition for the next cell |
| ME Level Maintainer | resource, amount, amount from the circuit; the lamp's circuit condition | yes | yes |
| ME Circuit Interface | filters, the mode (network contents or missing for crafting, issue #809) | yes | yes (the signals of the moment in a blueprint are rewritten when it is built) |
| ME IO Port | the mode, which speed cards it has | yes (the cards from your inventory, then the network) | yes (the cards from the network); its cells are items, not settings |
| ME P2P Tunnel (issue #629) | frequency, input or output | the destination becomes an output of the source's frequency | yes (a copy of an input next to it waits: one input per frequency) |

**The copy-paste tool and blueprints pasted over blocks** (issue #383): the copy of Ctrl+C / Ctrl+X is a blueprint, so
every block of the table above (and the monitors, the level emitter, the advanced level emitter and the toggle buses) keeps its settings when the copy is
built on free ground (by you or by robots), when ghosts that are not built yet are copied again, and after a cut. Pasted
**over a block of the same kind that stands there already** (a blank bus where the configured one's copy goes) the game
makes no ghost and tells no mod about it (Factorio 2.0), so before 0.5.4 the block stayed as it was; now ME Network reads
the blueprint in your hand as you place it and gives each such block the settings the copy carries, as a block built from
the copy gets them (cards come from the network, as for a built copy). A block of the copy that carries no settings
changes nothing (a blank bus pasted over a configured one keeps its filters). Not for blueprints with rails or with
absolute grid snapping (they are placed by other rules); the toggle buses' condition is the game's own and was always
pasted.

### The ME Memory Card (issue #561)

AE2's Memory Card, a **selection tool** here (crafted from an advanced circuit, 2 iron plates, 2 copper plates and a copper
cable; unlocked with ME Network). Take it in your hand:

* **Select** (drag over) an ME block: the card copies its settings, exactly what a blueprint of the block carries (the table
  above, the monitors, emitters, toggle buses, bridges and links too), and a **pattern provider's patterns**. With several
  ME blocks in the area the one nearest the middle is copied. The card's label shows what it holds (the block, and the
  number of patterns). **Select empty ground** (no ME block) to empty it.
* **Alt + select** an area: **every block of the copied kind** in it takes the settings, as a blueprint pasted over it
  would give them (so a row of providers or buses takes one drag). A pattern provider's patterns go into its **empty
  slots** (a slot with a pattern keeps it), each filled as a blueprint's pattern is (issue #558): an encoded pattern of the
  same pattern in your inventory, then one in the provider's network, then a blank pattern of your inventory (encoded into
  the slot), then a blank of the network. What finds none waits in a yellow slot until the network has a blank. Cards a
  block's settings name come from the network, as for a blueprint.

### A machine's recipe onto an ME block

Like a requester chest: **shift + right click** a crafting machine (an assembling machine, a furnace, a rocket silo,
the GregTech machines of Gregtorio Continued, the machines of every other mod) and **shift + left click** an ME block.
The block is set up for the machine's recipe. The buses' filters are replaced; the ME Interface **adds** to its rows
(issue #678 of ME Network), so pasting one machine three times keeps three crafts and two machines' recipes keep the
ingredients of both. Its window's **Clear** button empties the rows to start over:

| Paste onto | Result | Kept | Holds |
|---|---|---|---|
| ME Interface | each ingredient adds **one craft** of the recipe (issue #157 of ME Network: the ingredient's amount per craft, a fluid's rounded up to whole units) to the row that holds it (an item at the recipe's quality, a fluid at its temperature); one without a row takes the first free row, in the recipe's order (issue #678) | every other row, the sides | 9 rows (more with Interface Capacity Cards), 4 fluids; a row at most what it holds (a fluid a side's volume, 5000: the flying text says so) |
| ME Storage Bus | filters = the ingredients: on a chest or cargo wagon the items, on a tank the fluids, facing nothing yet both | mode, priority, filter on extract, the cards | 18 filters (9 more per Capacity Card) |
| ME Export Bus | filters = the ingredients, items and fluids | | 9 filters (9 more per Capacity Card, issue #413) |
| ME Import Bus | filters = the **products**, items and fluids | | 9 filters (9 more per Capacity Card, issue #413) |

* The recipe's quality is the quality of the interface's item rows and of the storage bus's item filters, and since
  issue #291 of the import and export bus's item filters too (a normal quality recipe gives plain filters, which the import
  bus takes in every quality).
* A furnace that is not smelting gives its last recipe.
* A new fluid row gets the side a new fluid row gets in the window: the first import side with a pipe, else the first
  import side (the flying text says that it has no pipe yet). **Clear** empties every row; a side tied to a row imports
  again, a side that is off stays off.
* A flying text names what did not fit, a fluid row with no side left (every side off or tied: set one in the
  window), and a machine without a recipe. Nothing is changed when the recipe has nothing for the block (no
  ingredients; a storage bus on a chest and a recipe of fluids only, or on a tank and no fluid).
* One craft is enough to keep the machine running: the interface refills a row as soon as the machine's inserter or
  pipe takes from it. Measured (issue #157, `runtimemod/pastecraft.lua`, vanilla and with Gregtorio): an iron furnace
  and a chemical reactor (a board through an inserter, phenol through a pipe from a side) crafted 100 % of what they
  can with one craft, two crafts or a stack in the interface; the Molecular Assembler made the same number with all
  three (its inserters set its pace, not the interface). For more in stock, raise the rows in the interface's window.
* A paste between two ME blocks of the same kind copies the settings as before.

## Fluids

Tech `me-fluid-storage` (needs `me-storage-64k` and Fluid handling) unlocks 1k to 64k **fluid storage cells**;
`me-fluid-storage-256k` (also needs `me-storage-256k`) the 256k fluid cell (`prototypes/fluids.lua`). Since
issue #68 step R2 fluids are stored like items: in cells in the ME Drive. The ME Interface and the ME Import, Export
and Storage Bus move fluids from the start (issue #3 of ME Network, like AE2's); before, the ME Fluid Interface and
the ME Fluid Import, Export and Storage Bus did that and came with this technology.

| Thing | What it is |
|---|---|
| **Fluid storage cell** (1k ... 16384k) | storage housing + storage component of the tier + a pump. Goes into an ME Drive slot like an item cell; a drive may hold item and fluid cells in any mix |
| **ME Interface** | its four sides (a tank of 5000 units each) are the import/export point for pipes |
| **ME Import Bus / Export Bus** | 1x1, rotatable: takes fluid out of / puts fluid into the machine or tank it faces |

**Fluid cell capacity** (the item cells' byte model; AE2 gives fluid cells fewer types than item cells, 18 is
Gregtorio's choice):

| Cell | Bytes | Bytes per fluid | Fluids | Units of one fluid |
|---|---|---|---|---|
| 1k | 1 024 | 8 | 18 | 8 128 |
| 4k | 4 096 | 32 | 18 | 32 512 |
| 16k | 16 384 | 128 | 18 | 130 048 |
| 64k | 65 536 | 512 | 18 | 520 192 |
| 256k | 262 144 | 2 048 | 18 | 2 080 768 |
| 1024k | 1 048 576 | 8 192 | 18 | 8 323 072 |
| 4096k | 4 194 304 | 32 768 | 18 | 33 292 288 |
| 16384k | 16 777 216 | 131 072 | 18 | 133 169 152 |

Every 8 units of a fluid cost one byte. One fluid cell holds a little more than the old fluid drive held per
cell (8 000 units per "1k"). An item cell takes no fluid and a fluid cell no items.

* **Putting a cell in, taking it out:** exactly as item cells (the ME Drive's window, or click the drive with a cell
  in hand). A fluid cell taken out keeps its fluid; its tooltip lists it ("12345 units of 2 fluids: ...").
* **Terminal:** the fluids are in the same grid as the items, after them, with their amounts; the search and sort
  apply to them. The status line shows the bytes and types of the fluid cells next to those of the item cells.
  Fluids cannot be taken by hand: use a fluid row of an ME Interface or an export bus.
* **Import (interface):** connect pipes to a side of an ME Interface. A side imports by default: everything in the
  pipes and tanks connected to it goes into the network. Pipes and tanks connected **without a pump** in between
  form one fluid segment with the side, and the whole segment is emptied (a full storage tank within a second).
  With a pump in front of the interface the fluid arrives at the pump's rate. Import stops when the fluid cells are
  full.
* **Export (interface):** click the interface, choose a fluid in a config row and its amount (0 to 5000), and tie a
  side to that row (the first free side with a pipe is tied by itself). The network fills that side with the fluid
  up to the amount and refills it as pipes and machines take it. Pipes and tanks connected without a pump share that
  level with the side; a pump behind the interface takes the fluid away at its rate. Another fluid still in the side
  is imported first (if the cells have room). The window shows what each side holds and, on hover, its status
  (working, the network has no room, the network does not hold this fluid, ...).
* **Fluid cell partition:** a fluid cell can be partitioned for fluids like an item cell for items (see
  **Partitions and priorities**).
* **Buses:** the import bus empties the output boxes of the machine it faces (a tank: all of it), the export bus
  fills its filtered fluids into the machine's input boxes or the tank. Up to 4000 units per second (setting "Bus
  speed: fluid per second"), fluid filters next to the item filters
  (import: none means everything), kept in blueprints, settings paste and clones.
* **Blueprints:** a drive from a blueprint is empty (cells are items; priority and partitions are kept). The rows and
  sides of an ME Interface are kept in blueprints and copied by settings paste and cloning.

### Temperature

Since issue #159 of ME Network the network keeps a fluid's temperature. Steam that comes in at 250 °C goes out at
250 °C; nothing is mixed in the network.

* **Every temperature is stored on its own**, in whole degrees (249.6 °C and 250.2 °C are one: 250 °C; a temperature
  is first clamped to the fluid's range, as the game does). The fluid at its **default temperature** (water and steam:
  15 °C) is stored as before, so saves, filters, interface rows, patterns, level maintainers and circuit filters of
  older versions work unchanged.
* **Terminal:** one entry per temperature; the tooltip says "Steam (250 °C)", the default one has no temperature.
* **Fluid cells:** every temperature is a type of its own (bytes and types as for another fluid). Steam of several
  temperatures that mixes in pipes before the import comes in at every whole degree the mix reaches, and each is a
  type: import each boiler line or heat exchanger line by its own interface side or bus. An import bus or interface that
  brings in a fluid the network holds at five or more temperatures says so in its window (issue #161: "The network holds
  [steam] at 12 temperatures ..."); a mixed steam line can make up to 76 of them (see `docs/ME-REWORK.md`).
* **Choosing a fluid** (an interface row, an import or export bus filter, a storage bus filter, the ME Cell
  Workbench's partition, a level maintainer, a circuit interface filter, a row of the pattern terminal): the picker
  has a field **Temperature (°C)** below the fluids. Empty: a filter, an interface row, an export bus and a pattern
  input take **every temperature** of the fluid; a number: that temperature only (the default one too, e.g. 15). A
  level maintainer and a pattern output name one temperature: empty is the default one. A filter of one temperature
  shows the degrees as the number of its slot. The cell window's partition buttons use the same picker (issue #161;
  before, the game's own chooser without a temperature). **From contents** (a cell, a storage bus) names what it finds:
  a fluid at another temperature than its default becomes a filter of that temperature, one at its default a filter of
  every temperature. **Recipe paste** gives a row or filter the recipe's exact temperature (an ingredient's
  temperature, a product's); an ingredient with a range or none takes every temperature.
* **Export without a temperature** (an interface row, an export bus): the default temperature first, then the others
  from the coldest to the hottest. There is **no fallback to 15 °C**: a network that holds only steam at 250 °C exports
  steam at 250 °C. One temperature goes into a side or a box per visit, and never into a side, box or tank that already
  holds the fluid at another temperature (more than 1 °C apart): what is there is used up first. An interface row with
  a temperature first gives back what its side holds of the fluid at another temperature.
* **Machines with a temperature range:** a recipe can ask for a fluid between a minimum and a maximum temperature (its
  input box says so). An export bus puts in only what fits the range, a pattern machine gets only that. When the
  network holds the fluid only at temperatures that cannot go, nothing moves and the bus's status line says why:
  "The network holds [water] only at 15 °C, the target takes 50-100 °C: nothing is mixed." (an interface side: in its
  tooltip).
* **Storage bus on a tank:** see "ME Storage Bus on a tank".
* **Circuit interface:** a signal has no temperature: a fluid's signal is the sum of its temperatures (with filters:
  of the temperatures the filters take). A **level maintainer** counts and crafts the one temperature it names.
* **Autocrafting:** a recipe's fluid product has the recipe's temperature (a recipe that makes steam at 500 °C makes
  "Steam (500 °C)", and the crafting tab lists it so). A fluid ingredient with a temperature takes exactly that one;
  without one, or with a range, it takes every temperature the network has in its range: the plan takes the
  ingredient's own temperature first (the default one when it is in the range, else the end of the range next to it),
  then the network's other temperatures in the range (the default first, then from the coldest), before anything is
  crafted. A machine's input box gets one fluid at their mean temperature (in the range); what a cancelled job gives
  back returns at the temperature it had. A pattern is refused with `fluid-temperature` only when no fluid can have
  the temperature its recipe needs.
* **Old saves:** everything stored was at the default temperature and stays so; nothing is converted.

Fluids at more than one temperature (base game, Space Age, Gregtorio Continued 0.5.x): **steam** (boilers 165 °C,
heat exchangers and acid neutralisation 500 °C, Gregtorio's boilers and its large heat exchanger 165 °C, recipe
products and Gregtorio's large turbines 15 °C). The hot and cold fluoroketone, Gregtorio's superheated steam, hot
coolant and plasmas are fluids of their own, each made at its default temperature; Gregtorio's water purification
fluids (25 to 100 °C) are only made at 25 °C. No recipe of either needs a temperature range.

### Old fluid drives

The old fluid drives (before step R2: four fluid cells crafted into an ME Fluid Drive) were converted up to 0.5.0 (see
"Old saves"). An old fluid drive item that a save still holds becomes an ME Drive and its four fluid cells (with its
fluid, if it carried any; more cells when four do not hold it) when the save is loaded.

## What the network costs: /me-stats

`/me-stats` prints, in the chat, what the ME network near you does. It works for every player (no admin rights) and costs
nothing while you do not use it.

* `/me-stats`: the network of the ME block you have open, otherwise of the nearest ME block within 10 tiles.
  * **Members** by kind (controller, cables, drives, interfaces, buses, level maintainers, crafting blocks, ...).
  * **Interfaces and buses** by state: *busy* (they have work and are visited when their machine's buffer needs it),
    *probing* (they wait for something on the machine's side: `empty` source, `full` target, `no-target`, `idle`; one cheap
    look now and then; an import bus whose network is full, `net-full`, is probing too: it also looks at its source,
    issue #479) and *parked* (they wait for the network: `no-key`, the item is not in the network, `net-full`,
    `no-network`, `no-power`; they cost nothing until the network wakes them, with one slow look a minute as a safety net).
    A network with many parked blocks and few busy ones is quiet; a network with all blocks busy and a high backlog is
    where a base starts to cost script time.
  * **Level maintainers** and **crafting**: the CPUs (and how many have a job) and the jobs running or queued.
  * **The scheduler of the whole map** over the last minute (a window of one to two minutes, or since the load): per kind of
    block the visits per tick against the budget of the map settings (the first number is "at least", the second "at most"),
    the probes per tick, the average backlog (blocks that were due and waited), the *starved* arrivals (a visit that found
    its machine's chest empty or its tank full: the machine ran dry) with how long the other side had been out (an estimate:
    from the tick the visit before expected it to run out at the rate it saw; "ran out sooner" counts the arrivals where it
    emptied faster than that rate said, so no estimate is given), the *missed wakes* (a parked block whose slow look found
    work: a bug; "0" is right) and the wakes, and the time between two visits of a block that had work (median, 99th
    percentile, longest; under a second in ticks). The counters are your own: they start at zero when you load the game and
    are not saved.
* `/me-stats all`: one line per network of the map (up to 25), then the scheduler.

The command reads counters the scheduler keeps anyway; once every 3600 ticks it copies them for the window. Its
numbers and its cost are in `docs/PERFORMANCE.md`. Tests: `ME stats command test` in `devcheck.py runtime`, which also
renders the lines through the engine and fails on a missing locale key.

## Design

### Network, cells and storage (issue #68)

The graph, the storage engine, the drive, the terminal, the interface and buses, the tick budget and the
migration are described in `docs/ME-REWORK.md` (the design record of the rework). In short:
`scripts/fork-me-network.lua` keeps the members (`storage.fork_me_net.nodes`, adjacency by shared tile edges),
the networks (one connected component each, its controllers, status, drives, storage totals, bytes, types and
an index item -> cells) and the drives with their cells (`storage.fork_me_net.drives[unit].slots`); every
build and removal updates them, a breadth first search over the stored adjacency splits a network when a
member is removed (or marked for deconstruction: `N.set_marked`, `storage.fork_me_net.decon`), and a sweep in the terminal step finds members removed without an event. The storage API
(`insert`, `extract`, `count`, `can_insert`, `contents`, `insert_stack`, `extract_to`, `stats`) works on a
network and does nothing when the network does not work. `scripts/fork-me-io.lua` visits the interfaces and buses
(since issue #5 of ME Network each one at a tick of its own, `scripts/fork-me-schedule.lua`, from the one `on_tick`
handler of `control.lua`), `scripts/fork-me-terminal.lua` is the terminal and routes the GUI events of every ME window.

### Upgrade cards and priorities (me-network issue #17)

Design record: `docs/ME-REWORK.md`, "Upgrade cards, storage bus settings, the Cell Workbench and priorities" (AE2's
numbers with their source, the cards' storage, how a blacklist, a fuzzy filter, "filter only what goes in" and the void
fit into the storage engine's lookups, the interface shortfalls). The cards are items (`prototypes/cards.lua`); a
storage bus keeps them in its record (`rec.cards`, `rec.want`); `apply()` in `scripts/fork-me-storagebus.lua` turns
filters and cards into `partition`, `deny`, `fnames`, `void` and `inonly`, which `accepts()` and the lookups of
`scripts/fork-me-network.lua` read. A network without cards takes exactly the code paths of 0.3.0.

### Windows (issue #68, R3)

`scripts/fork-me-gui.lua` is the shared GUI: one window per player (`player.gui.screen.fork_me_window`, the
player's `opened`), title bar, content frame, slot buttons, number fields and the k/M/G formatting. Every acting
element carries its action in its tags (`fork_me_act`); the modules register actions (`G.on`) and windows
(`G.window(name, { open, refresh, entities })`, entities by name or ME kind). The terminal module registers every
GUI event once and hands it to `G.dispatch`; the open key and `on_gui_opened` call `G.open_entity`, which replaces
the game's window (setting `opened` to the ME window). `G.open_vanilla` lets the game's window through once (the
ME Interface's "Open inventory", a flag in `storage.fork_me_gui_bypass`, cleared by the next open key). The
terminal step (every 60 ticks) refreshes the open windows (`G.refresh_all`, at most 30, one per player) and closes
a window whose entity is gone or out of reach; a window rebuilds a part only when its data changed (a signature in
the part's tags), so focused text fields keep their text. `scripts/fork-me-windows.lua` builds the block windows;
each shows data from a `*_data` function and changes things through a function of the block's module or a small
`set_*` helper; the remote interface `gregtorio-me-gui` exposes the same functions to the runtime test. Nothing of a
window is in storage except the terminal's tab, search, quality filter, picked craft and rows kept at 0
(`storage.fork_me_terminal[player]`) and the player's sort, its direction and kind (`storage.fork_me_term_prefs[player]`,
issue #602: every terminal window uses them; the tiers and mods to sort by come from `scripts/fork-me-sortkeys.lua`: the
tiers are read from the runtime prototypes, because a dependent mod rewrites recipes and unlocks after this mod's last data
stage, once in `on_init` and `on_configuration_changed` (about 0.9 s with Gregtorio) into `storage.fork_me_tiers`).

Issue #28 (`docs/ME-REWORK.md`, "Windows with the player's inventory"): every window has the **inventory pane**, the
player's inventory on the left of the content (`G.open_window(..., pane)`); since issue #542 ("The game's inventory
element" there) it is Factorio 2.1's `inventory` element bound to the player's inventory: the game draws it and moves stacks
to and from the hand, and `on_gui_inventory_action` brings shift + click (the window's `shift`) and control + click (its
`control`, else `shift` for every stack of the item) to `G.inventory_action`. The block's slots are buttons whose click goes
to the window's `click`, which refuses a wrong item before anything moves. A block slot's tooltip is the item's own (`elem_tooltip`) and, below it, the stack's description when it has one (issue #75: a
cell's contents, partition and cards, a pattern's recipe; `G.stack_tooltip`), then the slot's own hint. The terminal's
storage tab and every other grid of items kept in the network show the same for a stored cell or pattern (issue #79):
the description is part of its key (`G.key_description`).
The storage bus keeps its cards in its inventory (`rec.inv`, `rec.cards` follows it); the Cell Workbench keeps the cell
in slot 1 and, while it is there, the cell's cards as items in slots 2 to 5 (they go into its tags when it is taken
out).

### Partitions and priorities (issue #68, R3)

A cell's partition is `cell.partition = { [key] = true }` (nil: none), checked in `cell_room` (no room for other
keys), kept in the cell's tags (`fork_me_cell.partition`, also for an empty cell) and cleaned on load
(`clean_partition`: valid prototypes, the cell's kind, no items with tags, at most the cell's types). A drive's
priority is `drives[unit].priority` (nil = 0). Each network caches its cell order (`net.order`: priority
descending, then the order of `cell_list`), marked dirty when a cell joins or leaves or a priority or partition
changes. `insert_key` keeps the old two-pass order when the network has one priority and no partition
(`net.uniform`), else it walks the priority groups with three passes (partitioned for the key, unpartitioned
holding it, unpartitioned with room). `extract_key` sorts the holders of the key (from the index) by priority
ascending, unpartitioned first. Drive settings in blueprints: tag `fork_me_drive = { priority, partitions =
{ ["slot"] = { keys } } }`, applied in `on_built` from the event's tags; a slot without a cell keeps its template in
`drives[unit].slot_partition` for the next cell placed in it. Settings paste: `me-drive` lists itself in
`additional_pastable_entities`.

### Fluid storage (issue #68, R2)

Fluids are stored by the same engine as items (`scripts/fork-me-network.lua`): a fluid cell's spec (mod-data
`fork-me-network`, `cells[name]`) has `kind = "fluid"` and `per_byte = 8`; its contents are keyed
`fluid/<name>` (the resource keys of autocrafting), amounts may be fractional. `cell_room` gives an item cell
no room for fluid keys and a fluid cell none for item keys; everything else (`insert_key`, `extract_key`, the
per-network totals and the index key -> cells, the bytes and types, tags of a cell taken out) is shared.
The network keeps item and fluid bytes and types apart (`bytes`/`types` and `fbytes`/`ftypes`). The fluid API is
`insert_fluid`, `extract_fluid`, `fluid_count`, `can_insert_fluid` and `fluid_contents`; `scripts/fork-me-fluids.lua`
keeps the calls the other modules used (`totals`, `count`, `insert`, `remove`, `capacity` in units = fluid bytes
times 8) on top of them.

The **ME Interface's sides** (issue #3 of ME Network) are hidden 1x1 storage tanks of 5000 units on its tile,
one pipe connection each; since issue #420 a side has its tank only while something is connected to it, it is tied to a
fluid row or its tank holds fluid (a fluid entity built beside it makes one; one interface every 8 ticks looks at its
sides again for what came without an event). The interface is visited by the scheduler (`scripts/fork-me-io.lua`, issue #5); after its
items it looks at its sides. Import side: the tank's fluid is removed
with `remove_fluid`, limited to what the network can take (`can_insert_fluid`); this takes the whole fluid segment.
Export side: `want = amount - held`, `insert_fluid` of `min(want, stored)` of one storage key at its temperature
(issue #159: `export_keys`, the row's key, or every temperature of the fluid in the order above, the side's own
temperature only while it holds the fluid). In both
directions only what the engine reports as removed or inserted is booked, never the requested amount, so fluid is
conserved. An interface without fluid rows whose sides held nothing looks at them only every fourth visit.

The **buses** move fluids in the same visit as items (`fork-me-io.lua`, `fluid_bus_step`), when their target has
fluid boxes (decided once, by its prototype, when the target is found): the import
bus reads the target's fluid boxes by index and skips input boxes (`production_type == "input"`), takes at most
what the network can store and writes the rest back into the box, under the key of the box's temperature; the export
bus uses `insert_fluid` (the engine picks the box) with the temperature of one key (`export_keys` within the range of
the boxes' filters, `get_filter` has the recipe's minimum and maximum, and the temperature of a box that holds the
fluid) and books what it reports. The bus's speed times the ticks since its last visit (1000 units per 15
ticks by default).

Issue #159: a fluid's storage key carries its temperature: `fluid/<name>` at the default temperature (the key of
every save before), `fluid/<name>@<degrees>` otherwise (`N.fluid_key`: clamped to the fluid's default and max
temperature, rounded to whole degrees; a filter key may name the default temperature, `fluid/<name>@15`, which a
storage key never does). The engine stays one engine of keys: a temperature is a type like another fluid. What is
new: a filter without a temperature takes every temperature (`listed` looks up the other filter key of a storage
key, `alt_key`; the partition lookups `parts` of a storage key are searched under both), a waiter on `fluid/<name>`
wakes when any temperature of it arrives (`moved_key`), and the keys of one fluid a network holds are kept in order
(`N.fluid_keys`, derived from the index per load, outside `storage`). The fluid API takes an optional temperature
(nil: the default; `docs/API.md`), the calls of before are unchanged.

### Patterns

Since issue #80 (design record: `docs/ME-REWORK.md`, "Encoded patterns (issue #80)") a pattern is plain data,
`{ kind = "crafting" | "processing", recipe, inputs, outputs }` (rows `{ key, amount }`, resource keys as below),
kept in the tag `fork_me_pattern` of an encoded pattern item (`scripts/fork-me-patterns.lua`: validation
`normalize`, identity `id_of`, tooltip `description`, `encode`, `clear`). A crafting pattern's rows are copied from
its recipe for the tooltip; the planner and the jobs read the recipe itself. The identity of a pattern is
`c/<recipe>` or `p/<sorted inputs>><sorted outputs>`: equal patterns in several providers are one pattern.

`storage.fork_ae2.providers[unit]` holds a provider's `slots` (the patterns exactly as they came out of the items),
`pending` (blueprint patterns waiting for a blank), `priority`, its position (to drop the patterns of a provider that
vanished), and what the scan found: `patterns[slot] = { id, def, targets }` and `status[slot] = { ok, reason,
machines }`. A scan looks at the four tiles around the provider (`find_entities_filtered` on the tile centers: assembling
machines, furnaces, containers, logistic containers) and asks `target_for(entity, pattern)` for each slot: a crafting
pattern needs an assembling machine that can make the recipe (category, research, fixed recipe, stack, fluid boxes:
exactly with the recipe set, by size and count before a switch), a processing pattern a machine ("push") or a chest
("chest"). From all providers, in pattern order (priority descending, unit number, slot), `patterns[network id]`
holds `items[key] = { pattern ids }`, `defs[id]` and `targets[id]` (each machine once); patterns without a target are
counted in `ignored[reason]`. A merge or split of ME networks rescans every provider before the patterns are used
next; a round robin rescan (one provider every 2 ticks) keeps them current and encodes pending blueprint patterns;
starting a job rescans the providers of its plan's patterns first (and plans again if one changed), so the plan sees
its machines as they are now. Resource keys
are item names and `fluid/<name>` for fluids; stock, plan, pool, GUI and the remote interface
use the same keys. A machine with a fluid recipe carries its **fluid map**, built from
`entity.fluidbox` after the recipe is set: which input box (by index) takes which fluid ingredient (the box filter
the recipe set, or recipe order for unfiltered boxes) and which output boxes hold the fluid products, with their
capacities.

### Planning

`need(key, count)` is a recursive resolution: surplus from earlier crafts of this plan, then
storage (plain items of the network in each quality apart, issue #352; fluids from `fluids.totals(net)`), then a
pattern. The resource asked for is always crafted (stock is not counted for the top level, as in
AE2). Runs of a recipe are `ceil(count / expected yield)`; probabilities and ranges use the
expected value; fluid amounts stay fractional (14.4 molten tin per craft is planned as such).
Other products of a recipe (by-products) are not credited to the plan (they may not appear),
they simply end in storage. If a resource has several patterns the first one in pattern order
(provider priority, provider built first, slot) that needs nothing missing is used, else the first. Loops (a resource that needs itself) count as missing and
are named in the message. Work is capped at 3000 plan nodes / depth 40 (reported as missing);
amounts up to 2 147 483 647 items or fluid units per order (issue #750; what a job can really hold is its Crafting CPU's bytes). Items with tags (cells, fluid drive items) are
never counted as stock, so a job cannot strip their contents.

The result is a list of steps (recipe, runs) in dependency order and the resources taken from
storage. If something is missing the job does not start and nothing is taken.

### Jobs

Starting a job takes the planned resources out of the network into the job's own **pool**
(`storage.fork_ae2.jobs[id].pool`, plain counts per key, so it saves, loads and syncs like any
storage table); items with the network's `extract`, fluids with `fluids.remove`. Reserving at the start
means nothing can be stolen by other jobs or by players taking items while the job runs. A job starts only on a
free CPU that is big enough (issue #6); a job whose CPU changed or went waits ("Waiting for a free CPU") with its
resources reserved.

Each step the CPU of a job:

1. collects machines that are idle again (no progress, no ingredients left): their products go to
   the pool,
   and (issue #602) hands the requested item on from the pool as it comes (`M.hand_out`), up to the job's amount less
   what it handed out before (`job.sent`) and less what runs not handed out yet still take of it as an ingredient: first
   to the block of the job's Crafting Card (`N.deliverers`, issue #426), the rest into the network (`N.no_arrival`: no
   other job takes it as an arrival). GT New Horizons' AE2 does the same: `CraftingCPUCluster.injectItems` passes a
   final output on at once (`finalOutput.splitOutputToIngredient` keeps the part later tasks still use) and ends the
   job when the last of it is out. Intermediates and byproducts stay in the pool,
2. hands batches (up to 16 crafts, limited by the pool, by one stack per item ingredient, by the
   output slot and by the fluid boxes) to idle machines of the step's pattern, in plan order
   (Molecular Assembler or any other pattern machine, several machines in parallel). Crafting patterns:
   a machine that has the recipe first, else an idle one is switched (`switch_recipe`: its items and fluids into
   the network with `N.no_arrival`, then `set_recipe`; not when the network cannot take them). Processing
   patterns: an idle machine gets the inputs as a lease, a chest gets them directly (no lease),
3. when every step is done, hands out what is left of the requested item as in 1. and stores the rest of the pool
   in the network (a surplus of the result, by-products), items
   with the network's `insert`, fluids with `fluids.insert`. What does not fit stays in the pool
   ("Storing items and fluids (network cells full?)").

A crafting lease counts the crafts the machine made (`products_finished`); a processing lease counts the runs
whose inputs the machine used (`given` minus what is taken back), and the step counts the runs whose **outputs**
are back (`step.received`): from the machine's output when the lease ends, or as **arrivals**: the network module
offers every insert of its public functions (`insert`, `insert_stack`, `insert_partial`, `insert_fluid`) to
`N.on_arrival` first, and a running job with processing steps that still owe that key takes it into its pool (index
`storage.fork_ae2.await`: network -> key -> job ids, rebuilt when processing work is handed out, a job ends or the
graph changes; `can_insert` counts what jobs wait for as room). The jobs' own stores (pools, a machine emptied for a
switch) set `N.no_arrival`. A job whose processing steps wait only for outputs shows `wait = "outputs"`.

The machines craft at their own speed and use their own power; the script only moves items and
fluids. Everything else follows from the pool: the plan makes the total supply equal the total
demand, so the order in which steps consume from the pool does not matter. If a probabilistic
product comes out short, the job tops the ingredient up from network storage when nothing else
is running; if that is impossible it fails after 5 minutes of no progress.

**Cancel** and **failure** never lose anything: unused inputs are taken back out of the machines,
machines that are still crafting are waited for (their products are collected), then the pool
goes back into the network. If the network is full the job stays in "Storing items and fluids"
until there is room.

### Fluid hand-over

Fluid amounts in the engine are fixed point (24 fractional bits), so the script never assumes a
box holds "exactly" an amount:

* A craft's fluid ingredient is rounded up to the next fixed point value; the batch is limited
  by `floor(input box capacity / amount)` and `floor(output box capacity / product amount)` on
  top of the item limits.
* Input boxes are set by index: `fluidbox[i] = { name, amount = batch * amount + margin }`. The
  margin (at most 0.01, and only what the pool holds beyond the batch) covers the rounding of the
  machine's consumption. A leftover below one craft that is still in the box is credited back
  to the pool first, and the pool is charged with what the box reports afterwards.
* A job reserves its fluids at the start with `fluids.remove(count + 0.01)`; the top-up of a
  stalled job asks for the same margin.
* Idle means `crafting_progress == 0`, no item ingredient in the input, and every fluid input box
  below one craft's amount. Products are collected by draining the output boxes by index into
  the pool (`fluidbox[i] = nil`); remainders in the input boxes are taken back the same way.
* Crafts are counted with `products_finished`: if the machine made fewer crafts than were handed
  over (rounding ate the last one), the difference is issued again instead of counted as done,
  so the plan's totals stay right.
* Before a hand-over the used boxes are checked for pipe connections again (a pipe placed after
  the scan); such a machine is skipped.

Removed entities:

| Removed | Effect |
|---|---|
| Crafting CPU | the job pauses (queued), its resources stay in the pool; another free CPU (or a new one) continues it |
| Pattern machine without work in it | the job waits for another machine with that recipe; cancel it or place a machine again |
| Pattern machine with work in it | the job fails; the fluid in its boxes goes back into the job's pool before the machine vanishes (mined-entity hook), items still in it go to whoever mined it, a craft in progress is lost; the pool is returned |
| Pattern provider | its patterns are no patterns any more (mined: into the buffer; destroyed: on the ground); a running job finishes what is already in the machine and waits for another machine of the pattern |
| A drive or a fluid cell during a job | nothing happens to the job: its items and fluids are in its pool, not in a cell. At the end the pool is stored in the remaining cells, or waits for room |
| Fluid interface | nothing for jobs; what it holds goes back into the network (as far as the cells have room), its mode, fluid and level are forgotten |
| A block of a multiblock Crafting CPU (issue #6) | the job pauses (queued) with its pool and its leases, and takes the next free CPU with enough bytes, the rest of its own CPU included |
| Terminal, controller, a cable | jobs without a working network pause ("No ME network"). A job finds its network through its CPU, else through the entity it was started at (terminal, level maintainer), else through the ME block at its position (jobs of older saves) |

### CPU tiers (issue #38)

The tier numbers come from the mod-data `fork-me-autocraft` (`cpus[name] = { jobs, speed }`, written by
`prototypes/autocrafting.lua`), so the runtime has no copy of them. A CPU record holds the
jobs it runs (`cpus[unit].jobs = { [job id] = true }`; a record of an older save with a single `job` is
converted when it is first read). `assign_cpus` gives a queued job the fastest CPU of its network with
fewer jobs than slots. A job's machine interactions per step are `STEP_OPS` (6) times the speed of its
CPU for every 20 ticks since its last step (at most three steps' worth: a job that waited for its turn catches up). A CPU that is replaced or removed releases its jobs, which
queue and take the next free slot (the path the existing CPU test covers).

### Crafting CPUs as multiblocks (issue #6)

Design record: `docs/ME-REWORK.md`, "Crafting CPUs as multiblocks". In short: the groups of touching crafting blocks
are kept in `storage.fork_ae2` (`cblocks`, `cgrid`, `groups`) from the build and removal events (a vanished block from
the network's sweep), merged on a build and split by one search over the group on a removal; a group is a CPU when its
block count fills its bounding box and it has storage. `make_plan` returns `bytes`; `M.start` picks the CPU at once
(`pick_cpu`: free multiblock CPUs that fit, smallest first) or refuses the job
(`cpu-too-small`, `no-free-cpu`). `assign_cpus` only places jobs that were paused. Nothing of this runs while no
block is built or removed.

### Level maintainer and circuit interface (issue #38)

`scripts/fork-me-circuit.lua` keeps `storage.fork_ae2.maintainers` / `mlist` / `mq` and `circuits` /
`clist` / `cq` (created lazily) and runs as a tick hook of the autocrafting module: each maintainer and interface is
due at a tick of its own (issue #5, `scripts/fork-me-schedule.lua`).

* **Maintainer check** (4 per tick at most, setting): a stocked maintainer waits until its item is taken below its
  amount (`N.wait_below`) and is checked at least every 5 seconds (circuit targets and conditions have no event);
  its job's end wakes it. no resource, the network not working (no controller, a conflict or no power: issue #128, the
  maintainer has no power of its own, the controller draws its 30 kW; it is parked with `N.wait_usable` and woken when the
  network works again; the window's status reads the network, not the last visit), `cb.disabled` of the lamp's
  control behavior while its circuit (or logistic) condition is switched on (a freshly wired lamp reads
  `disabled` until its next circuit update, so the flag alone is not trusted), no network: status only. Otherwise the target is the amount,
  or the resource's signal on red plus green (`get_circuit_network(wire).get_signal`). The stock is
  the network's `count` (the key's quality, issue #352) or `fluid_count`. Its own job still queued or running:
  nothing. Stock below target: if an active, not closing job of the network crafts the same key
  (`active_job_for`), nothing; else, if a powered CPU has a free slot (`free_slot`), `M.start` with the
  difference and the maintainer's unit number as the job's `owner`. At most one start per tick (a start
  rescans the providers of its plan and plans); a failed start (missing, no pattern) waits `RETRY_TICKS` (300).
* **Circuit interface update** (10 per second for the whole map, setting; each interface at most every 60 ticks): the
  network's totals (with quality; items with tags under their item) and fluid totals (floored, at least 1 unit)
  as one list per network (`net.sigs`, made at most every 60 ticks while the contents change, shared by every
  interface), filtered by key, the 1000 largest amounts, sorted by type and name, are written as the filters of
  section 1 of the combinator's control behavior; other sections are removed. An interface writes only when the
  list changed since its last write.
* **Settings copy:** blueprint tags `fork_me_maintainer` (`{ key, amount, circuit }`), `fork_me_circuit`
  (`{ filters }`) and `fork_me_fluid_interface` (`{ mode, fluid, level }`), written by the one
  `on_player_setup_blueprint` handler (autocrafting module: providers, then `fluids.tag_blueprint`, then
  the blueprint hooks) and read in the built events from `event.tags`; `on_entity_settings_pasted` and
  `on_entity_cloned` copy the records. The fluid interface prototype lists itself in
  `additional_pastable_entities`, since a storage tank has no settings of its own.
* **GUI:** the ME windows of `scripts/fork-me-windows.lua` (see **Windows** above); the maintainer's on/off
  condition is the lamp's own circuit condition, set through `set_condition`.

### Throughput and UPS

* Since issue #5 of ME Network everything runs from one `on_tick` handler, spread over the ticks (the terminal
  refresh stays at 60 ticks; numbers in `docs/PERFORMANCE.md`).
* One job per tick (round robin), each at most every 20 ticks, at most 6 machine hand-overs/collections per job per
  20 ticks on the base CPU (12 on a Co-Processing, 24 on a Quantum CPU), so a base CPU job moves up to about 18
  machine interactions per second, however many jobs run. That matches an assembler line
  and keeps a step cheap; a job with more machines is throttled by the CPU, a faster CPU lifts it.
* Level maintainers and circuit interfaces: up to 4 maintainer checks per tick (cheap: a count and a few table
  lookups) with at most one job start per tick (the only expensive part: a rescan of the plan's providers and a
  plan, like the Craft button; a failed start waits 5 seconds), and circuit interface updates (one list per
  network and one write of the section each).
* One provider rescan every 2 ticks, planning only on user actions (terminal GUI: while a craft item is
  selected, once per second from the cache). An arrival is one table lookup per insert (network, key) when no job
  waits for that key; the index of waiting jobs is rebuilt only when it changes (no tick of its own).
* Interfaces and buses: up to 16 visits per tick (`docs/ME-REWORK.md`, "Scheduler and performance at size"), up to 8
  storage bus visits per tick and side (one `get_contents` each, the difference to the last look applied to the network's totals; cost for 50
  buses in `docs/ME-REWORK.md`, "Storage bus (after R3)"), 8 fluid storage bus visits (three calls on one fluid box
  each, about 15 µs; cost for 50 in `docs/ME-REWORK.md`, "Fluid storage bus"); the ME Interfaces' sides are part of
  their visit (one `remove_fluid` or `insert_fluid` per busy side); a network's fluid total is a table lookup (the
  storage engine's totals), never a loop over tanks, pipes or drives. Buses move up to 4000 units of fluid per second.
* The terminal step every 60 ticks: the open ME windows (at most 30, only players with one open), the lights of
  up to 50 changed drives and a sweep over 200 network members (members removed without an event).
* No loops over the whole network (the one per-tick handler only takes what is due). State lives in `storage.fork_me_net`, `storage.fork_me_io`,
  `storage.fork_ae2` and `storage.fork_me_fluids`; GUI state lives in the GUI elements' tags and
  `storage.fork_me_terminal`.

### Recipe paste (me-network issue #12)

`scripts/fork-me-recipe-paste.lua`. The game raises `on_entity_settings_pasted` for a pair of different entity types
only when the source prototype lists the target in `additional_pastable_entities`; `data-final-fixes.lua` adds the ME
Interface, the import, export and storage bus to that list of every `assembling-machine`, `furnace` and `rocket-silo`
(what other mods put there stays). A machine a mod makes after this mod's data-final-fixes misses the list (the
runtime test counts every crafting machine that lacks it). The recipe is `get_recipe()` (with its quality), for an
idle furnace `previous_recipe`. The handler writes through `set_interface_config` / `set_interface_side`,
`set_bus_filters` and the storage bus's `set_settings`, so blueprint tags and windows read the same state; windows that
show the block are refreshed at once. The messages are one flying text at the cursor (one line each); the remote
`gregtorio-me-recipe-paste.paste(source, destination)` returns them (the harness has no player).

### Existing saves and mod updates

Issue #146 (0.5.1): `on_configuration_changed` first refuses a save of a version before 0.5.0 (`mod_changes` names the
old version; `on_init` refuses a Gregtorio Continued 0.4.x save whose ME state is still waiting for the hand-over):
`error()` stops the load before anything is changed, with a message that names 0.5.0. The conversions of older saves
(`scripts/fork-me-migrate.lua`: the logistic ME of before issue #68 and the old fluid drives of R2;
`scripts/fork-me-unify.lua`: the old fluid blocks of issue #3; the pattern migration of issue #80) are gone with their
prototypes; 0.5.0 still has them. Then it rebuilds the ME graph from the world (`scripts/fork-me-network.lua`, the
only map scan; drives keep their cells by unit number) and the other modules rebuild their records: the provider and
CPU registries from the world (`find_entities_filtered`), leases and job books repaired, jobs and their pools kept
(running jobs are queued and take the next CPU that fits); leases from before fluid support get empty fluid maps,
providers are rescanned. Level maintainers and circuit interfaces rebuild their state from the world (settings kept
by unit number). Every open ME window is closed on a mod update; the ME Interfaces' slot filters of an old blueprint
become config rows (`config_of` in `scripts/fork-me-io.lua`).

## Limits and open points

* Temperatures are whole degrees: a fluid at 249.6 °C goes out at 250 °C. Steam mixed of several temperatures in
  pipes before the import is a type of every whole degree it reaches (issue #159).
* Cells are not part of blueprints: a drive built from a blueprint starts empty. A destroyed drive drops its
  cells with their items and fluids.

* Loaded old fluid drive items stored inside ME cells (R1 allowed storing them) are not converted by the
  migration; placing such an item later gives a drive with its fluid in cells.
* The amount of a fluid row applies to the side's own tank; pipes and tanks connected without a pump share that
  level, so the segment holds more than the amount in total. Put a pump behind the interface to fill a tank. A
  surplus in an export side is not taken back. Four fluids at most per interface (one per side).
* The ME Interface's sides have no circuit connection; the fluid totals reach the circuit network through the ME
  Circuit Interface (issue #38).
* Autocrafting plans and crafts every quality (issue #352), but no items with own data (armor, tools, cells with
  contents) and no spoilage handling in the pool. Network storage takes every quality, and items with tags.
* Network storage (issue #68): no channels (fluid wagons on the storage bus since issue #417). The cards are where **Upgrade cards** lists
  them: the import and export bus take speed cards (up to 4, issues #110, #356), the Group Filter Card (issue #363), up to 2
  Capacity Cards and a Fuzzy Card, the import bus also an Inverter Card (issue #413),
  the ME Interface Interface Capacity Cards (up to 3, issue #196) and the Crafting Card, which the export bus takes too
  (issue #411; fluids and "craft only" since issue #426); in place of the redstone card the buses and the interface
  take circuit wires and a condition (issue #412; until 0.5.11 through a hidden connector with a second, small selection
  box in the block's corner, issue #628); the
  search of the terminal and the picker matches the shown names (issue #295) only once your client has
  translated them, a few ticks after the first terminal or picker opens (before that, and for a name your language
  lacks, the internal name; upper and lower case are told apart in ASCII letters only); spoiling items, items with an inventory and damaged items cannot be stored. Old
  ghosts of ME blocks disappear when an old save is loaded (the game removes them before any script runs).
* The ME windows cannot be opened in the headless test (no player): their data and set functions are tested,
  building the windows, the clicks and the replacement of the game's windows are checked by hand (click-through
  list in the R3 pull request; their scriptable parts were checked headless once more in #341). The drive lights, the cable
  pictures and the sprites are not checked in the real game separately (#341).
* The ME Interface keeps the container's slot filters of the game (with_filters_and_bar): a filter set by hand in
  its container window only restricts that slot, it is no config. The level maintainer's lamp window is no longer
  shown (its circuit condition is in the ME window).
* A furnace picks its recipe from its input: a processing pattern whose input fits several of its recipes may be
  smelted into the wrong product; the job then waits for its outputs and fails after 5 minutes.
* Encoded patterns (issue #80): the provider's only card is the Pattern Capacity Card (9, 18, 27 or 36 slots, issue #156); no
  substitutions or fuzzy patterns: issue #352 decided quality-aware autocrafting instead (a pattern names its recipe or rows
  with a quality, see **Every quality** under Autocrafting); the blocking mode (issue #335) and the lock until the result (issue #346) act on chests only; the locks
  by the circuit condition (issue #429) on every hand-over, without a Lock Crafting Card. Clearing a pattern needs the
  ME Pattern Terminal's button (an inventory click cannot be caught).
  A provider mined by another mod's script (not a player or robot) drops its patterns instead of giving them to
  that script's inventory.
* The ME Interface Terminal (issue #336): its window is tested headless through its data and a stand-in of its page; the
  window itself is checked in the game (#342). It has no wireless mode (AE2-Unofficial's Wireless Interface Terminal), an
  interface cannot be renamed (only a provider). The texture mod has its AE2 picture since its 0.2.1 (#343).
* Crafting CPUs (issue #6): a request of automation (a level maintainer, a Crafting Card, the circuit interface) never
  joins a running job (as in AE2-Unofficial; a player's request does, issue #418). The CPU drop-down of the Crafting tab and the mode in the CPU window (#350) are tested headless
  through their data and functions; the clicks are checked in the game. The level maintainer
  keeps five rows (#351); "craft what the circuit asks" takes at most 20 signals. Settings paste and a crafting storage fast-replaced by a
  bigger one (the CPU grows in place) are checked headless (#341); the upgrade planner's own window is not checked in the game.
* A machine whose only input is shared with a belt, inserter or pipe will fight with the network.
* Recipe paste (issue #12) is tested headless through its handler: the shift clicks themselves, the game raising the
  event for each machine and how the flying text of several lines looks need the real game.
* Balance (costs, speeds, tier) and the look of the sprites are not checked in the real game separately (#341).
* Upgrade cards and priorities (me-network issue #17), where the mod differs from AE2: partitions can also be set in
  the cell window (AE2: only in the Cell Workbench); "fuzzy" means any quality
  (Factorio has no damage values or NBT, so AE2's fuzzy modes do not apply); a storage bus with an Overflow
  Destruction Card destroys nothing while it faces nothing, and a tank holding another fluid or at another temperature
  destroys nothing (AE2 voids into a bus without an inventory); items with tags are never destroyed; a storage bus never
  shows what it cannot take (AE2 has a switch); cards a blueprint wants come from the inventory of the player who built
  it by hand, then the network, robots take them from the network (AE2's memory card takes them from the player's
  inventory); interface priority fills the higher priority interface first when the network is
  short (AE2's code uses it only to stop a lower priority interface from pulling stock out of a higher one through a
  storage bus, which this mod refuses anyway); partitioned storage is filled before storage that only holds the item
  (AE2: one pass for both). The card window's data is tested headless; its look, the red warning and the flying texts are not checked in the real
  game separately (#341).

## Testing

`python tools/devcheck/devcheck.py runtime` first tests the network core (issue #68, right of the machine
grid): the cable graph (join, split with the larger part keeping its id, a second controller is a conflict and
the network stores nothing, a cable removed without an event is found by the sweep, the cable router, a
network without power, with power, and after the power is cut), the cells (insert into slots, only cells,
AE2 bytes and capacity, quality as its own type, a cell taken out carries its items in its tags and brings
them into another drive, a loaded cell stored in the network and taken out with its tags, the drive window's
clicks, a destroyed drive spills its cells with their items, an old drive item gives its four cells, robots
mining a drive bring the drive and its loaded cells to a storage chest), the terminal's functions (a stack into
the cursor, one more, the cursor stored by a click, one item, a stack into the inventory, the inventory row,
search, sort, a spoiling item and a blueprint refused) and import/export (an interface config row filled, topped
up and its surplus taken back, other items imported, a spoiling item left in the interface, settings paste of the
config, old slot filters and old blueprint tags turned into config, the import bus 64 per visit and with a
filter, the export bus into a chest and into a machine, a rotated bus, blueprint tags).
Every other test runs on cable networks laid by the same router. Then it builds a small network (CPU, two Molecular
Assemblers, a macerator, providers, a drive) and runs: a two-level job (plate + 2 sticks -> gear,
gear + plate -> belts) whose result and used-up ingredients are checked, a job with too little
raw material that must report the exact shortfall and not start, a queued job that is cancelled,
a CPU that is removed and replaced during a job, a pattern machine that is removed while a job
waits for it and then a cancel (checked with a conservation of raw materials), and a GT
machine as pattern machine.

The furnace test (issues #27 and #80, two iron furnaces with providers) encodes through the terminal's functions: a
recipe that is not researched is refused; a crafting pattern encoded from a blank of the network (its tags, the
tooltip, stack size 1) is no pattern next to a furnace (`furnace`); a processing pattern filled from the recipe and
encoded from the blank in the hand (the hand gets it) is loaded into a new editor and clicked into the provider; the
plan uses it and a job smelts the ingots into storage with empty furnace slots and an empty pool. Then: the crafting
pattern is taken into the hand and cleared (a blank again; clearing a blank is refused), settings paste copies the
priority only, a blueprint carries the priority and the processing pattern, a provider revived from it waits for a
blank (no item exists) and encodes the pattern once a blank is stored, an old 0.4.1 tag gives a pending processing
pattern, a mined provider gives its pattern into the buffer (not the pending one), a destroyed one drops it on the
ground, and one removed without an event drops it at the next scan.

The pattern switching test (issue #80, own network) gives one Molecular Assembler without a recipe three crafting
patterns (gears, belts, blank patterns) and runs a job of each: the machine is switched each time, and 3 plates and 2
gears left in it before the belt job end in the network (counted exactly). Two jobs that need the same machine at once
run one after the other (one waits for the machine, never two leases on it). Two patterns make gears: the crafting
pattern and a processing pattern on a second assembler with its own gear recipe; at equal priority the provider built
first wins, provider priority 10 makes the processing pattern first (a job runs it: pushed in, the gears taken out, the
machine never switched), -10 the crafting one. A level maintainer keeps blank patterns in stock with the blank
pattern's crafting pattern. The processing line test encodes a processing pattern with free rows (2 copper plates ->
3 copper cables; an encoded pattern is refused as a row) from a blank of the network, pushes the inputs of a job into a
chest; the test script plays the line (plates out, cables into a second chest) and an ME Import Bus brings the cables
back: the job takes them (it waited for exactly 9), ends done with an empty pool, and waits for nothing afterwards.
Two mutations were checked to fail these tests: no arrivals (the line job times out waiting for its outputs) and a
switch that drops what was left in the machine (the counts after the belt job are short).

A second network tests the fluids (issue #68 R2: a drive with four 1k fluid cells): an import interface with a
storage tank of chlorine connected to it, an export interface set to 1000 units, a roboport with construction
robots, and HV chemical reactors and an EV extractor with fluid recipes behind pattern providers. It checks that
the tank drains into the network and the export interface holds its level (fluid conserved, the fluid bytes
right), that the export never overfills and re-imports when switched, that a fluid cell taken out carries the
chlorine in its tags, survives a trip through the terminal and brings it back from another slot, that robots
mining the drive deliver the drive and its four cells (the chlorine in the tags) to a storage chest and the
rebuilt drive is empty until the cells are back, that full cells stop the import and keep the fluid in the tank
while the panel reports it, that a reactor with a pipe on its input is counted under `fluid-pipes` and not a
pattern, that a too large request reports the missing chlorine and raw silicon exactly, that three jobs (fluid in
and out, fluid out only, fluid in only) finish with the expected amounts and empty machines, and that a reactor
mined by robots while it holds a job's chlorine gives it back. Before that last job the reactor's recipe is cleared: its
crafting pattern (a fluid recipe) must be usable on a machine without a recipe and set it again (issue #80).

The fluid cell test (another network right of the machine grid) puts an item cell and a fluid cell into one drive
(each takes only its kind), takes the fluid cell out (water in the tags, the network keeps none, the item cell
takes no fluid) and puts it back, checks a fluid cell's capacity to the unit, the terminal's entries (items, then
fluids; search; taking a fluid by hand is refused), the fluid import bus emptying a tank (1000 per visit) and the
fluid export bus filling one (nothing without a filter), and old fluid drive items placed as ME Drives (four cells
with the fluid of the tags; 40 000 units on a 1k item: more cells in the free slots, nothing lost).

Issue #38 (four more networks right of the machine grid): a level maintainer that keeps 10 gears, in a
network with two free job slots, must start exactly one job for 10, never have two active gear jobs, start
nothing while the stock holds (120 ticks), start one job for exactly the difference after 3 gears are taken
out, take 14 from a constant combinator's signal with "amount from the circuit", start nothing while the
lamp's circuit condition is false and start the job for 20 once it is true. A Co-Processing CPU runs two gear
jobs at once (both running at the start, both with a machine crafting at the same time, 12 hand-overs per
step, no free slot), a third job is refused (issue #6), and a Quantum CPU put in its place has four slots.
A circuit interface wired to a pole must carry exactly the network's items and floored fluids (500.5 water
is 500), then only its two filters, then follow 25 more plates. In the mode "Missing for crafting" (issue #809,
`circuitmissing.lua`) it must send the 10 plates a maintainer's start lacks, 6 once 4 arrived and nothing once all are
there, keep the mode through a blueprint, a paste and a clone, and round a missing fluid up. The settings of a maintainer (a fluid, 1234,
circuit), a circuit interface (two filters) and a fluid interface (export water 2345) must be blueprint
tags, come back on the entities built from that blueprint and revived, and be copied by settings paste and
by cloning. `devcheck.py migrate` checks a job started by the old version.
Issue #6 (`runtimemod/cpus.lua`, its own network): the smallest CPU (one 1k crafting storage: 1024 bytes, speed 1), a
3x2 rectangle of every block kind (5120 bytes, two co-processors: speed 3, a monitor), an L of three blocks and a row
of two units (no CPU, dark pictures), the bytes of a gear plan (5 per gear + 24), a job too big for every CPU
(refused with the bytes, nothing taken; a level maintainer waits), two jobs on the two CPUs at once and a third one
refused, a block removed during a job (the job pauses, goes on on the 2x2 rest of its CPU, is cancelled: every plate
and stick back), the CPU rebuilt, a clone and a blueprint of it (each forms a CPU of its own).
`devcheck.py migrate --from-ref v0.5.0`: a chest holding the three legacy CPU items (issue #145) must hold three 1k
crafting storages after the load. The migrations of older saves (the logistic ME of issue #68, the old fluid drives of
R2, the providers of issue #80, the running jobs on the legacy CPUs of a v0.2.0 save) were tested up to 0.5.0; since
issue #146 such a save is refused, which `migrate --from-ref v0.3.1` (or any older ref) checks.

The R3 test (own network right of the fluid cell test: a controller, three drives, a terminal, and every other ME
block standing apart) checks partitions and priorities: a drive of priority 5 is filled first, also before a cell
partitioned for the item in a lower priority drive; with that drive at -5 the partitioned cell gets its item and
other items never go into it; a network whose cells are all partitioned for something else takes nothing;
extraction takes from the lowest priority first and, at the same priority, from unpartitioned cells first;
"From contents"; the partition in the tags of an empty and a loaded cell taken out and put back; a fluid cell's
partition keeps only fluids. Drive settings: the blueprint tag written through the autocrafting module's handler,
a drive revived from it (priority, and the slot's partition on the cell put in later), settings paste (a slot
without partition in the source is cleared) and a clone. The windows: `fmt`, every ME block has a window, and the
data and set functions of the drive, cell (partition buttons), controller, provider, CPU, level maintainer
(target, circuit condition), circuit interface (filter buttons, output switch), fluid
interface, ME Interface (config rows, an item moved to another row keeps its amount) and buses (filter buttons,
fluid bus); the terminal's kind filter, Cells tab (priority order), craft preview (no pattern, amount 0) and Jobs
tab. It reports `ME partitions and windows test (issue #68 R3): ok`.

The storage bus test (own network right of the R3 test: a drive with two 1k cells, a terminal and seven storage
buses on iron chests) checks that a chest's items reach the totals at the bus's visit, a terminal take out of the
chest, a filtered bus getting its item while an unfiltered one goes into the cells, priority 10 and -10 against the
cells for storing and taking, read only, write only, a stale look (items taken out by hand: an extract and a
terminal take get only what is really there and the totals are corrected), two buses on one chest (counted once,
the second takes over), a bus facing a cable, a chest removed with and without an event, a removed bus, the network's
totals against cells plus chests after every part, the settings in a blueprint, on a revived ghost, by paste and
clone, and an inserter's item seen within the storage bus idle limit (2 s). It reports `ME storage bus test (issue #68): ok`.

The fluid storage bus test (own network right of the storage bus test: a drive with four 1k fluid cells, a terminal,
six fluid storage buses on storage tanks, a pump, a fluid export bus and a level maintainer) checks that two tanks of
one segment are counted once and the second bus is refused, the terminal's entry, an extract out of the segment, a
split segment (pipe removed: no extraction beyond what the first bus still owns, then the second bus takes its part),
a filtered insert into its tank and the rest into the cells, priority 10 and -10, read only, write only, a stale look
(fluid taken out by hand), hot steam (issue #159: stored at 500 °C, steam at 15 °C kept out, steam at 500 °C put in and
both taken out at their temperature), a removed tank and bus,
a bus facing a cable, the network's fluid against cells plus segments after every part, the settings in a blueprint,
on a revived ghost, by paste and clone; then the fluid export bus taking from a segment, a level maintainer counting it
and a pump's fluid seen within the storage bus idle limit. It reports `ME fluid storage bus test (issue #68): ok`. Since
issue #3 of ME Network the buses there are storage buses on tanks (the remote of the old fluid storage bus works on
them).

The unified I/O test (issue #3 of ME Network, own network) gives an ME Interface an item row and a fluid row (the row
takes the side with a pipe: north is the cable), checks the item stock, the fluid in the east side and the water out
of the network, steam piped into the south side imported, the side switched off and on again, a second interface whose
pipes run from an export side round to an import side (`loop`: nothing imported), the blueprint tag with rows and
sides (no side tank in the blueprint), and the fluid of a mined interface back in the network with its side tanks gone.
An export bus on a chemical reactor with a fluid recipe puts boards into its input and phenol into an input box; an
import bus on another one takes the boards of its output and the fluid of an output box and leaves the input box alone,
and takes no fluid with only item filters. A storage bus faces a chest (item side), then a tank (fluid side, taken
from), gets mixed filters and faces a cable. The old fluid blocks and the old entities of before the rework are gone
(issue #146), the old drive items still place an ME Drive. It reports
`ME unified I/O test: ok`.

The recipe paste test (issue #12 of ME Network, own network) checks that every crafting machine prototype lists the
four ME blocks as pastable (with Gregtorio all GregTech machines too) and calls the paste handler with the event's
shape: an item recipe onto an interface with a row (the row kept, one craft each; pasted again two; a second recipe
adds its rows, issue #678) and a quality recipe onto an interface (the quality), a storage bus (quality
keys, mode and priority kept) and an export bus (names, the quality message); a chemical reactor's fluid recipe onto an
interface (the fluid row on the side with a pipe, an off side kept), onto an interface whose side is tied to that fluid
(the row grows, the side kept), then a recipe of two other fluids (two new rows on sides without a pipe, two messages),
then Clear (no rows, the off side kept),
onto the import bus (products) and export bus, onto storage buses on a chest (a recipe of fluids only: unchanged,
message), on a pipe (fluids) and facing nothing (both); fixture recipes with 20 items and 5 fluids and with 2 items and
5 fluids (rows, fluids and filters full, no side left; pasted again onto the full interface: its rows grow, nothing
lost, the message); a furnace while smelting and its previous recipe once idle; an
assembler and a furnace without a recipe; a paste between two ME blocks is left to their own handlers. It reports
`recipe paste test: ok`.

The upgrade card test (me-network issue #17, own network: two drives, storage buses on chests, a tank and nothing)
checks the defaults of a bus without cards (18 filters, no extra settings), Capacity Cards (30 filters kept, 18, 27 and
63 apply; a card of another kind and one more than the limit are refused; a card taken out), the Inverter Card (iron
refused, copper taken; the blacklisted item in the chest not shown, then shown and taken with "filter on extract" off),
"filter only what goes in" on a whitelist, the Fuzzy Card (another quality only with the card, stored and shown), the
Overflow Destruction Card on a chest (what fits, the rest destroyed and counted, an unfiltered key kept, `can_insert`,
the window data) and on a tank, a voiding bus facing nothing (destroys nothing), From contents and Clear, and that no
card is ever made or lost: every card of the area counted before and after a bus mined (cards in the buffer), destroyed
and vanished (spilled), a blueprint and a revived ghost (wants the cards, takes one when the network gets it), a
settings paste (the extra card into the network, the wanted one from it), a clone and a card taken by hand; then a
recipe paste that changes only the filters. It reports `ME upgrade card test: ok`. Mutations checked to fail it: no
void, no fuzzy lookup.

The priority test (issue #17, own network) checks the storage order with a blacklist bus built first and a whitelist
bus at priority 5 (the whitelist gets its item, the blacklist the rest of its priority, a blacklisted item goes to the
cells before a bus at -5), a partitioned cell behind a higher priority bus, a bus that holds an item before an empty
cell of its priority, taking out from the lowest priority first; two ME Interfaces of priority 0 and 10 that want 50
gears and 1000 water (nothing registered while no interface has a priority; with 30 gears and 600 water the high one
gets all, with 40 and 1400 more both end full); the interface priority in a blueprint, a paste, a clone and the window
data; and the pattern fall-back (a provider of priority 10 whose pattern lacks its input: the provider of priority 0 is
used, the high one once its input is there, the first one's shortfall when neither can run). It reports `ME priority
test: ok`. A mutation without the reservation was checked to fail it.

The Cell Workbench test (issue #17, part 3, own network: a drive at priority 10 for the cell under test, a backstop
drive with an item and a fluid cell, four workbenches without a cable) checks an empty workbench, an item cell put in
(4 card slots), the partition buttons, the cards and their limits (a second inverter, a capacity card and a fifth card
refused, a card taken out), the partition and cards in the tags of the cell taken out, From contents and Clear on a
cell with items (they stay), the copy mode (the kept partition onto an empty cell), a fluid cell (3 slots, no fuzzy
card); then cells made in the workbench in the drive: an inverted fluid cell (water refused, steam taken), the
inverted item cell (iron refused, wood taken, every quality refused with its fuzzy card; the cell window shows the
cards), a fuzzy whitelist (copper in two qualities, no stone), equal distribution (67 of a kind in a 1k cell, 4032
with a partition of two), overflow destruction on a partitioned cell (full, 500 destroyed and counted, another key
kept, `can_insert`), and workbenches with a cell mined (the cell in the buffer), destroyed and vanished (spilled). It
reports `ME Cell Workbench test: ok`.

The cell tooltip test (issue #64, `runtimemod/workbench.lua`) makes cells through the workbench's remote interface and
reads the `custom_description` of the cell that comes out (structure and keys, not a rendered text; the game gives a
number parameter back as a string): a fresh cell and a cell cleared again have none, a whitelist of two items, the same
with an Inverter Card, an item with quality, a fluid cell, 14 keys (12 icons and "+2 more") and exactly 12, every card on
an item cell (7 lines, at most 20 parts) and on a fluid cell (no Fuzzy line), a partitioned cell that holds items
(also blacklisted, and with nothing else), an empty unpartitioned cell with a card, a cell that comes out of a drive,
and the window's mode line made of the same sentences. It reports `ME cell tooltip test: ok`.

The slot tests of issue #28 change the script inventories the way a player does, with an inventory standing for the
player's: the storage bus card slots (a card taken, a wrong item back, the inverter limit, a stack of capacity cards
spread over the empty slots, a full bus, an Equal Distribution Card refused, a card taken out, the cards that were there
first, the settings after a move inside the inventory, mined with an item no sync has seen: `ME storage bus card slots
test: ok`) and the Cell Workbench slots (a cell's tag cards become items and go back into its tags when it is found in
the hand, limits and a wrong item, a card without a cell, a cell put into a card slot, a cell that is not found, a fluid
cell with an item cell's cards, mined with a card no sync has seen; no card made or lost: `ME Cell Workbench slots test:
ok`). `migrate --from-ref <main before #28>` loads a save with cards on a storage bus and a cell with cards in a
workbench: the cards are items in the inventories after the load.

The pane tests of issue #28 click through `inventory_click` and `block_click` of `gregtorio-me-gui`, with a script
inventory standing for the player's: shift + click of cards (spread over the empty slots, the inverter limit), of a
wrong item, of a cell, a second cell and a card without a cell into the workbench (refused, nothing moves); clicks on the
block's slots with a wrong item, a card, on a full bus, with an empty hand and with shift; the workbench's cell into the
hand with its cards and back, a swap of two cells; half a stack, one item put down, merge, pick up, put down and swap
in the pane; no card made or lost (`ME window pane test (storage bus): ok`, `ME window pane test (workbench): ok`).
The stored item description test of issue #79 (`ME stored item descriptions test: ok`) stores a cell made in the workbench
and an encoded pattern in a network and reads the description back from the key the network gave them (it equals the stack's),
checks that a plain key, a quality key, a fluid, a broken json and one without a description give none, and that a cell with
another partition is another key.
The slot tooltip test of issue #75 (`ME window slot tooltips test: ok`, `runtimemod/workbench.lua`) calls the functions behind
a slot (the window itself needs a player): a plain item, an empty slot and a fresh cell get the slot's hint alone, a cell made
in the workbench and an encoded pattern their description (with a hint: the description, a line break, the hint), and the
signature piece of a cell that stays in the workbench's slot changes when its partition does.

`python tools/devcheck/devcheck.py migrate` (default `--from-ref v0.5.0`) makes a save with every kind of block with
that version and loads it with the working copy; an older ref (`v0.1.0` ... `v0.3.1`) must be refused with the message
of issue #146.
See `tools/devcheck/README.md`.
