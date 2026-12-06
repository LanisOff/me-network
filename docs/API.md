# ME Network: the data-stage API

`prototypes/api.lua` defines the global table `ME_NETWORK`. A mod that depends on `me-network` (so it loads after
it) can use it in its `data.lua`, `data-updates.lua` or `data-final-fixes.lua` to give the ME blocks other recipes and
technologies. Gregtorio Continued does this in its `prototypes/120-fork-me-network-compat.lua` (GT recipes, its
tiers and science packs).

Prototype names never change, so a mod can also edit `data.raw` directly; the API covers what is easy to get wrong:
technologies that still unlock a removed recipe, and the molecular assembler, which is a copy of another machine.

## What this mod owns

- `ME_NETWORK.recipes`: the names of its recipes, `ME_NETWORK.technologies`: the names of its technologies (in the
  order they were made). `replace_recipe` adds to the list, `remove_recipe` takes from it. `ME_NETWORK.items` (issue
  #474): the names of its items, hidden ones included.
- Items: `fluix-cable` (places the ME cable), `me-controller`, `me-interface`, `me-terminal`, `me-chest`, `me-drive`,
  `basic-storage-housing`, `me-1k`...`me-256k-storage-component`, `me-1k`...`me-256k-storage-cell`,
  `me-1k`...`me-256k-fluid-storage-cell`, `me-underground-cable`, `me-import-bus`, `me-export-bus`,
  `me-storage-bus`, `me-pattern-provider`, `me-blank-pattern`, `me-encoded-pattern` (no recipe),
  `me-molecular-assembler`, `me-crafting-cpu`, `me-co-processing-cpu`, `me-quantum-crafting-cpu`,
  `me-level-maintainer`, `me-circuit-interface`; since 0.3.0 (issue #17) the upgrade cards `me-basic-card`,
  `me-advanced-card`, `me-capacity-card`, `me-overflow-destruction-card`, `me-fuzzy-card`, `me-pattern-capacity-card` (issue #156), `me-sticky-card` (issue #193), `me-inverter-card`,
  `me-equal-distribution-card` (each with a recipe of the same name), since issue #110 the module
  `me-acceleration-card` (category `me-acceleration`; `ME_NETWORK.ACCELERATION`) and `me-cell-workbench`; since issues #205 to #209 the wireless items `me-wireless-access-point`, `me-wireless-booster`, `me-wireless-terminal` (item-with-tags), `me-charger`, `me-wireless-module` (equipment of type battery-equipment, grid category `armor`), technology `me-wireless`; since 0.3.0 (issue #6)
  the crafting blocks of the multiblock crafting CPUs `me-crafting-unit`, `me-1k`...`me-256k-crafting-storage`,
  `me-crafting-co-processing-unit`, `me-crafting-monitor` (each with a recipe of the same name; subgroup
  `fork-me-crafting-cpu`); the legacy CPUs `me-crafting-cpu`, `me-co-processing-cpu` and `me-quantum-crafting-cpu`
  are gone since 0.5.1 (issue #145; still in `ME_NETWORK.removed`, their items migrate to `me-1k-crafting-storage`). Hidden, without a recipe and not placeable: the old drive items of saves from before 0.6.0 (`me-drive-1k` ... and `me-fluid-drive-1k` ...; mod-data `legacy_drives`). Loading such a save replaces each by
  an ME Drive with its cells (issue #777; 0.7.0 had removed them, issue #690). They stay for good: never give one a recipe or remove one. The old fluid blocks of issue #3 (`me-fluid-interface`, `me-fluid-import-bus`, `me-fluid-export-bus`,
  `me-fluid-storage-bus`) have no prototype since 0.5.1 (issue #146); a stray item becomes the unified one.
- `ME_NETWORK.removed`: { old item -> the item that replaced it } for those four and the three legacy CPUs (0.3.0;
  since 0.5.1 they map to `me-1k-crafting-storage` and have no prototype any more).
  Their recipes are gone: see
  `replace_recipe` and "Recipes of removed items" below.
- Technologies: `me-network`, `me-storage-64k`, `me-storage-256k`, `me-autocrafting`, `me-level-emitter` (issue #679), `me-automation`,
  `me-co-processing`, `me-quantum-crafting`, `me-fluid-storage`, `me-fluid-storage-256k`, `me-upgrade-cards` (0.3.0:
  after `me-storage-64k`, whose cost it takes in `data-final-fixes.lua` unless a mod sets it with `set_technology`).
  Since 0.3.0 (issue #6) `me-autocrafting` unlocks the crafting unit, the 1k and 4k crafting storage and the monitor,
  `me-co-processing` the co-processing unit and the 16k and 64k crafting storage, `me-quantum-crafting` the 256k
  crafting storage (`ME_NETWORK.crafting_block_tech`: recipe -> technology). A crafting block recipe that no
  technology unlocks after every mod's changes (a mod replaced the recipe list with `set_technology`) gets its unlock
  on that technology again in `data-final-fixes.lua`; give the recipe to a technology of your own to move it.
- `ME_NETWORK.customized`: { technology name -> true } for every technology changed with `set_technology` (0.3.0).
- The item group `me-network` (`ME_NETWORK.GROUP`, issue #474): the tab "ME Network" after Logistics, with every item of
  this mod; its icon is `__me-network__/graphics/item-group/me-network.png`. Its item subgroups, the rows of the tab
  from top to bottom (all defined in `prototypes/network.lua`): `fork-me-network`, `fork-me-terminals`,
  `fork-me-drives`, `fork-me-cells`, `fork-me-fluid-cells`, `fork-me-special-cells`, `fork-me-buses`,
  `fork-me-automation`, `fork-me-autocrafting`, `fork-me-crafting-cpu`, `fork-me-crafting-storage`, `fork-me-cards`,
  `fork-me-capacity-speed-cards`, `fork-me-wireless`, `fork-me-components`, `fork-me-fluid-drives` (hidden items only).
  Until issue #474 they were rows of the Logistics tab, fewer and longer. A mod that moves an ME item or gives its
  recipe a subgroup should use one of these (or the item's own `subgroup`), so the item stays in the tab.

## Functions

### `ME_NETWORK.replace_recipe(def)`

Replaces the recipe `def.name` by `def`, a full recipe prototype (`type = "recipe"` is set). The technologies that
unlock that name keep unlocking it. A name in `ME_NETWORK.removed` (an item this mod no longer makes) is ignored with
one log line.

**Factorio 2.1** (issue #487): a recipe has `categories`, a list (a recipe may have several), instead of `category` and
`additional_categories`, and a product `independent_probability` instead of `probability`; 2.1 refuses a recipe with
either old key. `replace_recipe` and `add_recipe` still take a
definition in the 2.0 form and turn it into the 2.1 form (`category` and `additional_categories` into `categories`,
`probability` into `independent_probability`; `ME_NETWORK.recipe_keys(def)` does it and returns `def`), so a mod that
was written for 2.0 keeps working; new code gives the 2.1 keys. Everything else (`data.raw` edits of ME recipes) must use
the 2.1 keys.

```lua
ME_NETWORK.replace_recipe{
	name = "me-controller", categories = { "advanced-crafting" }, energy_required = 10, enabled = false,
	ingredients = { { type = "item", name = "processing-unit", amount = 4 }, { type = "item", name = "fluix-cable", amount = 8 } },
	results = { { type = "item", name = "me-controller", amount = 1 } },
}
```

### `ME_NETWORK.remove_recipe(name)`

Deletes a recipe and every `unlock-recipe` effect of it, in every technology. Use it when your mod makes an item with
recipes of other names (Gregtorio removes `me-1k-storage-component` and has `me-1k-storage-component-lv` and `-nand`).

### `ME_NETWORK.set_technology(name, def)`

Replaces fields of a technology of any mod: `def.prerequisites` (a list), `def.unit` (a unit table), `def.recipes`
(the recipes it unlocks, in order; other effects stay). Recipes that do not exist are skipped and logged. A recipe it
unlocks is set to `enabled = false`.

```lua
ME_NETWORK.set_technology("me-network", {
	prerequisites = { "my-mod-logistics" },
	unit = { count = 200, time = 30, ingredients = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 } } },
	recipes = { "fluix-cable", "me-controller", "me-drive", "me-terminal" },
})
```

### `ME_NETWORK.make_molecular_assembler(def)`

Rebuilds the ME Molecular Assembler as a copy of another assembling machine: `def.base` (the machine's name),
`def.crafting_categories`, `def.crafting_speed`, `def.energy_usage`. The copy gets the assembler's name, icon,
graphics and mining result and no fluid boxes. **Its size is not the base's** (issue #131): the block is one tile
(collision box -0.29 .. 0.29 since issue #268, selection box -0.5 .. 0.5, pictures of 32 px) whatever size `def.base` has, and what the
copy would inherit that is laid out for a bigger machine is set for one tile (the recipe icon of the alt mode, the icons of
the five module slots, the alert icon, the circuit connector if the base has one, the corpse and the dying explosion); a
frozen patch of the base's graphics is not kept (the assembler runs item recipes; autocrafting checks the machine's
fluid boxes before it sets a recipe). Standalone it is a copy of `assembling-machine-2` with its item categories,
speed 2.5, 375 kW. Since issue #560 it is a member of the ME network (it carries it like a cable) and gets a `void` energy
source whatever the base has: the ME Controller draws `def.energy_usage` while it crafts and a thirtieth of it while idle.

### `ME_NETWORK.replace_item(old, new)`

Since issue #503: tells the network that the calling mod removed or renamed the item `old` and that `new` replaces it,
usually next to the JSON migration (`migrations/*.json`, `"item": [["old", "new"]]`) that renames it in the game. A JSON
migration renames the item in the engine's inventories only; the network keeps its contents in script storage, so
without this call it would drop what it stores of `old`. The mapping is kept in the mod-data `fork-me-network`
(`data.replaced_items`: { old -> new }); call it in any data stage.

When a save is loaded (any mod changed) and `old` is no longer an item, the network's `on_configuration_changed` puts
everything it holds under `old` under `new`: the contents of the cells (in drives, ME Chests, IO ports, the Cell
Workbench), the snapshots of the storage buses, partitions, patterns, the filters and rows of buses, interfaces, level
maintainers, emitters and circuit interfaces, crafting jobs. Counts are added to what it already held of `new`; quality
and the tags of an item with tags are kept. While `old` still exists the call changes nothing (a migration may rename
an item that its mod keeps: what the network stores of it keeps its name). A chain `a -> b`, `b -> c` is followed. A
cell item outside the network (in a chest, in the player's inventory) is converted the same way when it goes into a
drive. Items removed without a replacement are dropped, as the game drops them from inventories, with a log line
`ME-REMOVED-ITEM <name> <count>` (a replaced one: `ME-REPLACED-ITEM <name> <new> <count>`).

```lua
-- Gregtorio Continued, issue #370: the apatite lens became the green sapphire lens
ME_NETWORK.replace_item("apatite-lens", "green-sapphire-lens")
```

### Helpers of this mod

`add_item`, `add_recipe`, `add_technology` and `unit` are what this mod's own prototype files use (items with the
same fields as Gregtorio's upstream `create_item`, so saves and other mods see the same items). Other mods do not
need them. An item of `add_item` stacks to 50 unless it says otherwise (Factorio's usual size; no item of this mod
stacks to Minecraft's 64 any more): Gregtorio Continued raises the ones that stack to 64 there. `ME_NETWORK.WALKABLE` is the collision mask of the blocks that are walked over (cable, buses, terminals), and
`ME_NETWORK.solid_box()` (since issue #268) a new copy of the collision box of the solid one-tile blocks, -0.29 .. 0.29:
two of them on neighbouring tiles leave a gap of 0.42 tiles, which a character (0.4 wide) walks through. A mod that adds
a solid one-tile block next to ME blocks should give it that box (the blocks of a Crafting CPU keep -0.35 .. 0.35: they
are one slab).

### Recipes of removed items

`data-final-fixes.lua` deletes every recipe that makes an item of `ME_NETWORK.removed` (whichever mod made it) and its
unlock in every technology, with one log line each (since 0.3.0 also the recipes Gregtorio Continued gives the three
legacy CPUs). Gregtorio Continued 0.5.0 makes the recipes of the four old fluid
blocks itself (not through the API) and keeps loading: they are removed there, and the unified blocks keep the
recipes Gregtorio gives them. A mod should drop those recipes and unlocks from its own files.

## The drive view (graphics mods)

The ME Drive (ten bays) and the ME Chest (one) show a light for each cell, and can show the cell itself. Where, is the
mod-data `fork-me-network`'s `drive_view` (since issue #264), which a graphics mod that replaces the drive's or the
chest's picture can set in its `data.lua` or `data-updates.lua` (since issue #267 not later: me-network's
`data-final-fixes.lua` makes the pictures of the hidden entities `me-drive-light`, `me-drive-cell`, `me-chest-light`
and `me-chest-cell` from it, one variation per bay and state, drawn on the block's position above its picture and sorted
with it against the character):

```lua
local view = data.raw["mod-data"]["fork-me-network"].data.drive_view
view.drive = {
	bays = { { x = 9, y = 6 }, { x = 30, y = 6 }, ... },   -- one per slot (1 and 2 the top row, left and right), top left
	light = { x = 9, y = 3, w = 3, h = 3 },               -- the light, from a bay's top left
	cells = { item = "my-cell-sprite", fluid = "my-fluid-cell-sprite", w = 15, h = 6 },   -- optional
}
view.chest = { bays = { { x = 18, y = 30 } }, light = { ... }, cells = { ... } }
```

All numbers are px of the 64 px picture of the drive and the chest (drawn at scale 0.5: 64 px a tile), from its top
left. `cells` names two sprite prototypes (defined by then), one for item cells and one for fluid cells, drawn `w` x
`h` px at the bay (under the light) for every slot that holds a cell; without `cells` only the light is drawn. me-network's own view is
the geometry of its own pictures and has no `cells`. The light's colour is me-network's (green, orange above 75 %,
red when full; the chest's dark without power).

## The controller view (graphics mods)

The ME Controller's picture is the same whatever its state. A graphics mod can show the state, as AE2 does, with the
mod-data `fork-me-network`'s `controller_view` (since issue #278), set in its `data.lua` or `data-updates.lua`:

```lua
local view = data.raw["mod-data"]["fork-me-network"].data.controller_view
view.off = { ... }        -- no power (also a conflict without power)
view.on = { filename = "__my-mod__/controller-lit.png", width = 128, height = 128, scale = 0.5, frame_count = 12,
	line_length = 1, animation_speed = 1 / 9 }   -- its network works
view.conflict = { ... }   -- a second controller in its network, with power
```

Each state is an `Animation` (a single frame is one too), drawn over the controller's picture at its position (the
controller is 2 x 2 tiles: the shift is from its centre), above it and sorted with it against a character. Each is
optional: a state without one shows the controller's picture alone. me-network's `data-final-fixes.lua` makes the
hidden entity `me-controller-light` from them (one animation variation per state); the script sets every controller's
part to its state once a second. With an empty view (me-network's own) there is no such entity.

## The bus view (graphics mods)

The ME Import, Export and Storage Bus show where they work by a marker: the plate on the side they face and their
arrows. Since issue #282 it is a layer of its own over each direction's picture (`me-<bus>-<direction>-marker.png`,
the picture's own pixels), so a graphics mod can replace the picture (the first layer) and keep the marker. Since issue
#628 the three buses are `display-panel` prototypes (they take circuit wires themselves), so their pictures are the
`sprites` of `data.raw["display-panel"]["me-import-bus"]` and so on (until 0.5.11 the `picture` of a
`simple-entity-with-force`; the hidden `me-<bus>-legacy` prototypes keep that for old saves). Where the
marker is drawn is the mod-data `fork-me-network`'s `bus_view`, the square of the 64 px picture that is the bus's face,
in px from its top left; me-network's own is `{ x = 0, y = 0, size = 58 }`. A mod whose bus has another face sets it in
its `data.lua` or `data-updates.lua`:

```lua
local view = data.raw["mod-data"]["fork-me-network"].data.bus_view
view.x, view.y, view.size = 3, 3, 48
```

me-network's `data-final-fixes.lua` scales and moves the marker layer of every bus and direction to that square. The ME
Logistic Storage Bus (issue #518) is not rotated: its picture is one sprite whose second layer is its marker
(`me-logistic-storage-bus-marker.png`, orange corner marks and a storage chest), moved the same way; its first layer
`me-logistic-storage-bus.png` is the base a graphics mod replaces. Its icons are the base, the marker and the badge.
The ME Logistic Interface (issue #531) is built the same way, but as a solid block: `me-logistic-interface.png` is the base,
`me-logistic-interface-marker.png` (orange corner marks and its three chests) the second layer on the 54 px face at its top
left (not moved by the bus view); its icons are the base and the marker. Its three hidden chests
(`me-logistic-interface-provider`, `-requester`, `-storage`) have no picture.
The ME P2P Tunnels (issue #629, `me-item-p2p-tunnel`, `me-fluid-p2p-tunnel`) are rotated like the buses: each direction's
picture is the casing (`<tunnel>-<direction>.png`) with the marker (`<tunnel>-<direction>-marker.png`, the plate on the side
it faces and the tunnel's mouth) as its second layer, moved by the bus view like the buses' markers.

## Krastorio 2

me-network carries its Krastorio 2 compatibility itself (issue #598), the way Gregtorio Continued carries its own in its
compat file: `data-updates.lua` requires `prototypes/compat/krastorio2.lua` when `Krastorio2` or `Krastorio2-spaced-out`
is active (hidden optional dependencies in `info.json`, so me-network's stages run after theirs), Gregtorio Continued is
not (`gregtorio-continued`: its recipes and tiers win) and the startup setting `me-network-krastorio2-recipes` (made only
with one of the two mods, on by default) is on. The file uses only `replace_recipe` and `set_technology` (and
`make_molecular_assembler`), so it ends up where another mod's changes would; it sets `ME_NETWORK.krastorio2` when it ran.
Every Krastorio 2 item goes through its helper `kr(name, fallback)`: the item when a prototype of an item type has that
name, else the vanilla stand-in, with one log line. Krastorio 2's `data-final-fixes.lua` runs after it and takes the red to
blue packs out of every technology that needs its advanced, optimization, matter or singularity cards.

## Space Exploration

me-network carries its Space Exploration compatibility itself as well (issue #703), in three parts:

- `prototypes/compat/space-exploration-early.lua`, required by `data.lua` whenever `space-exploration` is active (a hidden
  optional dependency, so its stages run first): every ME technology goes into Space Exploration's global
  `se_procedural_tech_exclusions` (its procedural technology pass would read the 64 of `me-storage-64k` as an upgrade
  level), and every entity of this mod gets `se_allow_in_space = true` (Space Exploration keeps assembling machines,
  underground pipes, storage tanks and most containers out of space otherwise). Sets `ME_NETWORK.space_exploration_early`.
  A mod that adds an ME technology of its own after me-network's `data.lua` enters it there itself.
- `prototypes/compat/space-exploration.lua`, required by `data-updates.lua` when Space Exploration is active, Gregtorio
  Continued is not and the startup setting `me-network-space-exploration-recipes` (made only with Space Exploration, on by
  default) is on: the recipes on its materials and the technologies on its science tiers, through `replace_recipe`,
  `set_technology` and `make_molecular_assembler` only. Every Space Exploration name goes through its helper
  `se(name, fallback)` (the vanilla stand-in and one log line `ME-NETWORK: Space Exploration: no item ...` when it is
  missing). Sets `ME_NETWORK.space_exploration` (`swaps`, `packs`, `missing`, `with_krastorio2`).
- With Krastorio 2 as well the Krastorio 2 file runs first and the Space Exploration file second: it lays its swap table
  over Krastorio 2's (`ME_NETWORK.krastorio2.swaps`, `prototypes/compat/common.lua`) and applies the result to the recipes
  as they were before either (`ME_NETWORK.standalone.recipes`), so per recipe and stand-in Space Exploration's entry wins
  where it has one; it sets every technology from ME 64k Storage on from the prerequisites of before either
  (`ME_NETWORK.standalone.prerequisites`), keeping the Krastorio 2 prerequisite whose item a recipe still takes.

At runtime (`scripts/fork-me-move.lua`): a block that is cloned and whose source a script destroys in the same tick was
moved (Space Exploration's spaceships), and what it holds goes to the clone; the members of a surface leave before the
surface is deleted or cleared; the remote interface `me-network-space-exploration` has the function
`space_exploration_delete_surface` that Space Exploration calls before it deletes a zone's surface (refused while ME
blocks stand on it).

## Runtime

The remote interfaces are `gregtorio-me-network` (storage: `insert`, `extract`, `count`, `contents`,
`fluid_contents`, the drive, `connect`, ...), `gregtorio-me-io`, `gregtorio-me-storagebus`,
`gregtorio-me-fluid-storagebus`, `gregtorio-me-autocraft`, `gregtorio-me-circuit`, `gregtorio-me-fluids`,
`gregtorio-me-terminal`, `gregtorio-me-gui`, `gregtorio-me-migrate` (names kept from Gregtorio Continued). The tests
in `tools/devcheck/runtimemod/control.lua` use most of their functions.

Factorissimo 3 (`scripts/fork-me-factorissimo.lua`, the optional mod `factorissimo-2-notnotmelon`): the remote interface
`me-network-factorissimo` has `info(entity)` (the factory port an ME Cable stands on: `{ key, linked }`, `key` = factory
id .. ":" .. connection id; nil on no port) and, for the tests, `step()`, `forget()`, `rescan()` and
`cleanup_as_if_removed()` and `budget(n)`. `gregtorio-me-network` has `set_flink(a, b, side_a, side_b)`,
`unset_flink(a, b)` and `flink_of(entity)` (the smallest unit it is linked to, nil: none): a factory port link between two
members on any two surfaces, a graph edge like the one of two ME Wireless Links; a member may have several (`set_flink`
with `b` nil and `unset_flink` with `b` nil: all of `a` go; the sides are bits of the cable picture, 1 north, 2 east, 4
south, 8 west, where an ME Cable draws its arm). A mod with rooms of its own can link two ME Cables through its wall with
it; it must unlink them itself when its wall goes (a removed cable loses its links by itself).

Since 0.2.0 (issue #3): `gregtorio-me-io` takes config rows with fluids (`{ type = "fluid", name, amount }`) and the
sides of an interface (`set_interface_config(entity, config, sides)`, `set_interface_key`, `set_interface_side`,
`get_interface_sides`, `interface_tanks`), bus filters as keys (item name or `fluid/<name>`); `gregtorio-me-fluid-storagebus`
works on the storage bus (its fluid side); `gregtorio-me-fluids` keeps the fluid calls (`count`, `totals`, `capacity`,
`insert`, `remove`), its interface functions are gone with the ME Fluid Interface.

Since 0.3.0 (issue #17): `gregtorio-me-storagebus` has `card_click(bus, slot, cursor, inventory, shift)`,
`want_cards(bus, names, player_index)`, `from_contents`, `clear`; its settings take `extract = false` (filter only what
goes in) and report `cards`; `info` reports `cards`, `slots`, `want`, `extract`, `inverted`, `fuzzy`, `void`, `voided`.
`gregtorio-me-io` has `get_interface_priority` / `set_interface_priority`; `get_interface` reports `priority` and
`short` (what the interface lacks while priorities are in use). `gregtorio-me-network.voided()` returns what Overflow
Destruction Cards destroyed on the map, per key. `gregtorio-me-workbench` is the ME Cell Workbench's (`info`,
`cell_click`, `card_click`, `set_partition_slot`, `from_contents`, `clear`, `set_keep`); the drive's cell data reports
`cards`, `inverted`, `fuzzy`, `equal`, `void`, `voided`.

Since 0.3.0 (issue #6): `gregtorio-me-autocraft` `plan` reports `bytes`; `start` returns `id, why, missing, bytes,
biggest` with the new reasons `cpu-too-small` and `no-free-cpu` (a job needs a free CPU when it starts); `job` and
`jobs` report `bytes` and `group`; `group_info(block)` is the multiblock CPU of a crafting block (`status`, `blocks`,
`width`, `height`, `bytes`, `used`, `coprocessors`, `speed`, `monitors`, `job`). `cpu_list(entity, bytes)` lists the CPUs of the network in the
order a job takes them (`fits`, `free`); `monitor(block)` is what a crafting monitor shows. `gregtorio-me-terminal`
`craft_preview` reports `bytes`, `biggest` and `cpu_list`; `gregtorio-me-gui` has `crafting_cpu_data(block)`.

Since 0.5.1 (issue #159, fluids keep their temperature): a fluid's storage key is `fluid/<name>` at its default
temperature (as before) and `fluid/<name>@<degrees>` at any other (whole degrees, clamped to the fluid's default and
max temperature). The fluid calls take an optional temperature after their arguments (nil: the default temperature,
so every call of before does what it did): `gregtorio-me-network` `insert_fluid(entity, name, amount, temperature)`,
`extract_fluid`, `fluid_count`, `can_insert_fluid`, and the new `fluid_key_contents(entity)` (`{ key -> amount }`, one
entry per temperature) and `fluid_key(name, temperature)` (the storage key); `fluid_contents` adds the temperatures
of a fluid up. `gregtorio-me-fluids` `count(entity, fluid, temperature)` (`temperature = "any"`: every temperature),
`insert` and `remove` with a temperature, and `key_totals(entity)`; `totals` adds the temperatures up. Filter keys
(bus, storage bus, circuit interface filters, cell partitions, processing pattern inputs) may name a temperature,
`fluid/<name>@<degrees>`; without one they take every temperature. Interface config rows take `temperature`
(`{ type = "fluid", name, amount, temperature }`), `get_interface` reports each side's `temperature`, `bus_info`
reports `tstat` (`{ fluid, the temperatures the network has, what the target takes }`) with the status `temperature`.
