--- The runtime tests (control.lua) were written in Gregtorio Continued and name a few of its machines, items, fluids
--- and recipes: a gear recipe from plates and sticks, a macerator, chemical reactors and a fluid extractor with fluid
--- recipes, an iron furnace with a dust recipe. Without Gregtorio this test mod adds stand-ins with the same names and
--- the same numbers (inputs, outputs, fluid boxes, sizes), so the same tests run on vanilla. With Gregtorio they run
--- on Gregtorio's own prototypes. The stand-ins are test fixtures, not part of me-network.

--- a selection tool as other mods add them (the cursor test: a click with it opens no ME window); with Gregtorio too
data:extend({ { type = "selection-tool", name = "zz-devcheck-selection-tool", icon = "__base__/graphics/icons/blueprint.png",
	stack_size = 1, flags = { "only-in-cursor", "spawnable" },
	select = { border_color = { 1, 0, 0 }, cursor_box_type = "entity", mode = { "any-entity" } },
	alt_select = { border_color = { 0, 1, 0 }, cursor_box_type = "entity", mode = { "any-entity" } } } })

--- items that carry data of their own, as other mods add them (issue #76, storable.lua: the network refuses an item with
--- an inventory and an item with a label by their prototype type, each with a message of its own; the base game has
--- no prototype of either type); with Gregtorio too
data:extend({
	{ type = "item-with-inventory", name = "zz-devcheck-inventory-item", icon = "__base__/graphics/icons/blueprint.png",
		stack_size = 1, inventory_size = 4 },
	{ type = "item-with-label", name = "zz-devcheck-label-item", icon = "__base__/graphics/icons/blueprint.png", stack_size = 1 },
})

--- issue #479 (tagitem.lua): a placeable item of the type item-with-tags, as Quality Turrets Reworked makes of every turret
--- (it keeps a turret's kills in the tags of the mined item): a copy of the stone wall placed by it; with Gregtorio too
do
	local base = data.raw["wall"]["stone-wall"] or select(2, next(data.raw["wall"]))
	local wall = table.deepcopy(base)
	wall.name = "zz-devcheck-tagged-wall"
	wall.minable = { mining_time = 0.1, result = "zz-devcheck-tagged-wall" }
	wall.next_upgrade = nil
	wall.fast_replaceable_group = nil
	data:extend({ wall, { type = "item-with-tags", name = "zz-devcheck-tagged-wall", icon = "__base__/graphics/icons/wall.png",
		stack_size = 50, place_result = "zz-devcheck-tagged-wall", subgroup = "intermediate-product" } })
end

--- the recipe paste test (issue #12): a 3x3 machine with six fluid inputs for a recipe with more ingredients than any
--- ME block holds (data-final-fixes.lua); with Gregtorio too. Made here, so me-network's data-final-fixes.lua adds
--- the ME blocks to its pastable entities like it does for every other crafting machine.
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-paste-machine"
	m.crafting_categories = { "zz-devcheck-paste" }
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	m.fluid_boxes_off_when_no_fluid_recipe = false
	m.fluid_boxes = {}
	for i, pos in ipairs({ { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }) do
		m.fluid_boxes[i] = { production_type = "input", volume = 1000, pipe_connections = { {
			flow_direction = "input", direction = pos[2] < 0 and defines.direction.north or defines.direction.south,
			position = pos } } }
	end
	data:extend({ { type = "recipe-category", name = "zz-devcheck-paste" }, m })
end

--- issue #159 (temperature.lua): fluid temperatures in recipes, which neither the base game nor Gregtorio has: a machine
--- (an assembling machine 2 of its own category, so it works with Gregtorio too) with a recipe that takes steam between
--- 200 and 600 °C, one that takes water between 50 and 100 °C, and one that makes steam at 300 °C
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-hot-machine"
	m.crafting_categories = { "zz-devcheck-hot" }
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	local function hot(name, ingredients, results)
		return { type = "recipe", name = name, categories = { "zz-devcheck-hot" }, energy_required = 1, enabled = true, icon = icon,
			subgroup = "intermediate-product", ingredients = ingredients, results = results }
	end
	data:extend({ { type = "recipe-category", name = "zz-devcheck-hot" }, m,
		{ type = "item", name = "zz-devcheck-hot-token", icon = icon, stack_size = 50, subgroup = "intermediate-product" },
		hot("zz-devcheck-hot-steam", { { type = "fluid", name = "steam", amount = 10, minimum_temperature = 200, maximum_temperature = 600 } },
			{ { type = "item", name = "zz-devcheck-hot-token", amount = 1 } }),
		hot("zz-devcheck-warm-water", { { type = "fluid", name = "water", amount = 10, minimum_temperature = 50, maximum_temperature = 100 } },
			{ { type = "item", name = "zz-devcheck-hot-token", amount = 1 } }),
		hot("zz-devcheck-heat-steam", { { type = "fluid", name = "water", amount = 10 } },
			{ { type = "fluid", name = "steam", amount = 10, temperature = 300 } }) })
end

--- issue #261 (gridfluid.lua): two recipes of the hot machine with water on the engine's grid of 2^-24, as Gregtorio
--- rounds every recipe (its #117): 14.4 and 0.1234564 rounded up to the grid
do
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	local function grid(a) return math.ceil(a * 16777216) / 16777216 end
	local function g(name, amount)
		return { { type = "item", name = "zz-devcheck-grid-token-" .. name, icon = icon, stack_size = 50, subgroup = "intermediate-product" },
			{ type = "recipe", name = "zz-devcheck-grid-" .. name, categories = { "zz-devcheck-hot" }, energy_required = 0.5, enabled = true,
				icon = icon, subgroup = "intermediate-product", ingredients = { { type = "fluid", name = "water", amount = grid(amount) } },
				results = { { type = "item", name = "zz-devcheck-grid-token-" .. name, amount = 1 } } } }
	end
	for _, p in pairs(g("a", 14.4)) do data:extend({ p }) end
	for _, p in pairs(g("b", 0.1234564)) do data:extend({ p }) end
	--- issue #270: the same amounts for the patterns with a surplus (0.123457 and 15)
	for _, p in pairs(g("c", 0.1234564)) do data:extend({ p }) end
	for _, p in pairs(g("d", 14.4)) do data:extend({ p }) end
end

--- issue #158 (providers.lua): a machine with a fixed recipe and a second recipe of its category
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-fixed-machine"
	m.crafting_categories = { "zz-devcheck-fixed" }
	m.fixed_recipe = "zz-devcheck-fixed"
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	local function r(name)
		return { type = "recipe", name = name, categories = { "zz-devcheck-fixed" }, energy_required = 1, enabled = true, icon = icon,
			subgroup = "intermediate-product", ingredients = { { type = "item", name = "iron-plate", amount = 1 } },
			results = { { type = "item", name = "zz-devcheck-hot-token", amount = 1 } } }
	end
	data:extend({ { type = "recipe-category", name = "zz-devcheck-fixed" }, m, r("zz-devcheck-fixed"), r("zz-devcheck-unfixed") })
end

--- me-network issue #382 (bulkexport.lua): a recipe that needs two stacks of an item per craft (200 parts that stack to
--- 100) and one that needs 10, in a machine of their own category without power needs; with Gregtorio too
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-bulk-machine"
	m.crafting_categories = { "zz-devcheck-bulk" }
	m.energy_source = { type = "void" }
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	data:extend({ { type = "recipe-category", name = "zz-devcheck-bulk" }, m,
		{ type = "item", name = "zz-devcheck-bulk-part", icon = icon, stack_size = 100, subgroup = "intermediate-product" },
		{ type = "recipe", name = "zz-devcheck-bulk", categories = { "zz-devcheck-bulk" }, energy_required = 0.5, enabled = true,
			icon = icon, subgroup = "intermediate-product", ingredients = { { type = "item", name = "zz-devcheck-bulk-part", amount = 200 } },
			results = { { type = "item", name = "zz-devcheck-hot-token", amount = 1 } } },
		--- (a recipe that needs less than a stack, and an item the test's network lacks, so it never starts)
		{ type = "recipe", name = "zz-devcheck-bulk-small", categories = { "zz-devcheck-bulk" }, energy_required = 0.5, enabled = true,
			icon = icon, subgroup = "intermediate-product", ingredients = { { type = "item", name = "zz-devcheck-bulk-part", amount = 10 },
				{ type = "item", name = "zz-devcheck-renamed-item", amount = 1 } },
			results = { { type = "item", name = "zz-devcheck-hot-token", amount = 1 } } } })
end

--- me-network issue #836 (sharebus.lua): a part that stacks to 5000 (a stack size mod's numbers), a recipe that uses one per
--- half a second and a machine of its own category without power needs (an assembling machine 2: speed 0.75); the product
--- stacks to 1000, so the machines never stop for a full output during the test
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-share-machine"
	m.crafting_categories = { "zz-devcheck-share" }
	m.crafting_speed = 0.75
	m.energy_source = { type = "void" }
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	data:extend({ { type = "recipe-category", name = "zz-devcheck-share" }, m,
		{ type = "item", name = "zz-devcheck-share-part", icon = icon, stack_size = 5000, subgroup = "intermediate-product" },
		{ type = "item", name = "zz-devcheck-share-token", icon = icon, stack_size = 1000, subgroup = "intermediate-product" },
		{ type = "recipe", name = "zz-devcheck-share", categories = { "zz-devcheck-share" }, energy_required = 0.5, enabled = true,
			icon = icon, subgroup = "intermediate-product", ingredients = { { type = "item", name = "zz-devcheck-share-part", amount = 1 } },
			results = { { type = "item", name = "zz-devcheck-share-token", amount = 1 } } } })
end

--- me-network issue #629 (p2p.lua): a machine of its own category without power needs (an assembling machine 2 with its
--- fluid boxes, twice as fast) and three recipes of it, one product each: iron plate (items only), water (fluid only), both
do
	local m = table.deepcopy(data.raw["assembling-machine"]["assembling-machine-2"])
	m.name = "zz-devcheck-p2p-machine"
	m.crafting_categories = { "zz-devcheck-p2p" }
	m.crafting_speed = 2
	m.energy_source = { type = "void" }
	m.minable = nil
	m.next_upgrade = nil
	m.fast_replaceable_group = nil
	local icon = "__base__/graphics/icons/iron-gear-wheel.png"
	local out = { { type = "recipe-category", name = "zz-devcheck-p2p" }, m }
	for _, r in ipairs({ { "a", { { type = "item", name = "iron-plate", amount = 1 } } },
		{ "b", { { type = "fluid", name = "water", amount = 10 } } },
		{ "c", { { type = "item", name = "iron-plate", amount = 1 }, { type = "fluid", name = "water", amount = 10 } } } }) do
		out[#out + 1] = { type = "item", name = "zz-devcheck-p2p-" .. r[1], icon = icon, stack_size = 100, subgroup = "intermediate-product" }
		out[#out + 1] = { type = "recipe", name = "zz-devcheck-p2p-" .. r[1], categories = { "zz-devcheck-p2p" }, energy_required = 0.5,
			enabled = true, icon = icon, subgroup = "intermediate-product", ingredients = r[2],
			results = { { type = "item", name = "zz-devcheck-p2p-" .. r[1], amount = 1 } } }
	end
	--- issue #650: a stand-in of a chemical plant (a category of its own, which zz-devcheck-p2p-machine lacks) and a mixed
	--- recipe of it (an iron plate and water, as plastic bars take coal and petroleum gas), the same with and without Gregtorio
	local chem = table.deepcopy(m)
	chem.name = "zz-devcheck-p2p-chem"
	chem.crafting_categories = { "zz-devcheck-p2p-chem" }
	out[#out + 1] = { type = "recipe-category", name = "zz-devcheck-p2p-chem" }
	out[#out + 1] = chem
	out[#out + 1] = { type = "item", name = "zz-devcheck-p2p-mixed", icon = icon, stack_size = 100, subgroup = "intermediate-product" }
	out[#out + 1] = { type = "recipe", name = "zz-devcheck-p2p-mixed", categories = { "zz-devcheck-p2p-chem" }, energy_required = 0.5,
		enabled = true, icon = icon, subgroup = "intermediate-product",
		ingredients = { { type = "item", name = "iron-plate", amount = 1 }, { type = "fluid", name = "water", amount = 10 } },
		results = { { type = "item", name = "zz-devcheck-p2p-mixed", amount = 1 } } }
	data:extend(out)
end

--- me-network issue #487: tools with durability, as Gregtorio's science packs are (Factorio 2.1's science packs are plain
--- items without durability), for the tests of used tools (storable.lua, refused.lua, buffer150.lua); with Gregtorio too
for i, icon in ipairs({ "automation", "logistic", "chemical" }) do
	data:extend({ { type = "tool", name = "zz-devcheck-tool-" .. i, icon = "__base__/graphics/icons/" .. icon .. "-science-pack.png",
		stack_size = 200, durability = 1, subgroup = "science-pack", order = "zz-" .. i } })
end

--- me-network issue #295: an item whose name the player sees differs from its prototype name (as Gregtorio's renamed
--- items), for the search of the terminal and the picker (control.lua, the terminal test); with Gregtorio too
data:extend({ { type = "item", name = "zz-devcheck-renamed-item", localised_name = { "", "Fancy Gadget" },
	icon = "__base__/graphics/icons/iron-gear-wheel.png", stack_size = 50, subgroup = "intermediate-product" } })

--- me-network issue #264: stand-in sprites for a cell in a drive bay (what a graphics mod gives in the drive view), so the
--- runtime test (netpower.lua) sees the cells drawn; me-network's own view has none (with Gregtorio too: before its return)
data:extend({
	{ type = "sprite", name = "zz-devcheck-drive-cell-item", filename = "__core__/graphics/empty.png", width = 1, height = 1 },
	{ type = "sprite", name = "zz-devcheck-drive-cell-fluid", filename = "__core__/graphics/empty.png", width = 1, height = 1 },
})
local drive_view = data.raw["mod-data"]["fork-me-network"] and data.raw["mod-data"]["fork-me-network"].data.drive_view
if drive_view then
	drive_view.drive.cells = { item = "zz-devcheck-drive-cell-item", fluid = "zz-devcheck-drive-cell-fluid", w = 15, h = 6 }
end
--- me-network issue #278: a stand-in controller view (what a graphics mod gives), so that netpower.lua sees the controller's
--- part; me-network's own view is empty
local controller_view = data.raw["mod-data"]["fork-me-network"] and data.raw["mod-data"]["fork-me-network"].data.controller_view
if controller_view then
	for _, st in pairs({ "off", "on", "conflict" }) do
		controller_view[st] = { filename = "__core__/graphics/empty.png", width = 1, height = 1, frame_count = 1 }
	end
end

if mods["gregtorio-continued"] then return end

local ICON = "__base__/graphics/icons/iron-gear-wheel.png"
local function item(name)
	if data.raw.item[name] then return end
	data:extend({ { type = "item", name = name, icon = ICON, stack_size = 200, subgroup = "intermediate-product" } })
end
local function fluid(name)
	if data.raw.fluid[name] then return end
	data:extend({ { type = "fluid", name = name, icon = ICON, default_temperature = 15, base_color = { 0.5, 0.5, 0.5 },
		flow_color = { 0.7, 0.7, 0.7 } } })
end
local function category(name)
	if not data.raw["recipe-category"][name] then data:extend({ { type = "recipe-category", name = name } }) end
end
local function I(name, amount) return { type = "item", name = name, amount = amount } end
local function F(name, amount) return { type = "fluid", name = name, amount = amount } end
--- (issue #596: kept in ZZ_DEVCHECK_STANDIN_RECIPES, so data-final-fixes.lua sets them again: Krastorio 2 Spaced Out renames
--- chlorine and hydrogen to its own fluids in every recipe of those names in its data-updates)
ZZ_DEVCHECK_STANDIN_RECIPES = {}
local function recipe(name, cat, time, ingredients, results)
	local def = { type = "recipe", name = name, categories = { cat }, energy_required = time, enabled = false,
		ingredients = ingredients, results = results, icon = ICON, subgroup = "intermediate-product" }
	data:extend({ def })
	ZZ_DEVCHECK_STANDIN_RECIPES[name] = table.deepcopy(def)
end
local function machine(name, base_type, base, categories, speed)
	local e = table.deepcopy(data.raw[base_type][base])
	e.name = name
	e.crafting_categories = categories
	e.crafting_speed = speed
	e.minable = { mining_time = 0.2, result = name }
	e.next_upgrade = nil
	e.fast_replaceable_group = nil
	data:extend({ e, { type = "item", name = name, icon = ICON, stack_size = 50, place_result = name,
		subgroup = "intermediate-product" } })
end

for _, n in pairs({ "raw-iron", "crushed-iron", "iron-dust", "iron-ingot", "tin-ingot", "raw-silicon",
	"resin-circuit-board", "phenolic-circuit-board", "nickel-dust" }) do item(n) end
for _, n in pairs({ "chlorine", "hydrogen", "phenol", "silicon-tetrachloride", "molten-tin", "hydrochloric-acid" }) do fluid(n) end
for _, c in pairs({ "zz-macerator", "zz-chemical-reactor", "zz-extractor", "zz-smelting" }) do category(c) end

--- Gregtorio's gear recipe (crafting table): 1 plate + 2 sticks -> 1 gear, a hand recipe the molecular assembler
--- also makes
recipe("iron-gear-crafting-table", "crafting", 1, { I("iron-plate", 1), I("iron-stick", 2) }, { I("iron-gear-wheel", 1) })
--- Gregtorio's stick recipe of the crafting table: 1 iron ingot -> 1 stick, the one the molecular assembler makes there
--- (issue #775: Gregtorio's recipe `iron-stick` is a lathe recipe, which the assembler cannot craft)
recipe("iron-rod-crafting-table", "crafting", 1, { I("iron-ingot", 1) }, { I("iron-stick", 1) })
--- Gregtorio's macerator recipe of raw iron (since its issue #202 as GT New Horizons': nickel dust at 5 %; me-network
--- issue #171: a byproduct at a chance)
recipe("crushed-iron", "zz-macerator", 20, { I("raw-iron", 1) },
	{ I("crushed-iron", 2), { type = "item", name = "nickel-dust", amount = 1, independent_probability = 0.05 } })
data.raw.recipe["crushed-iron"].main_product = "crushed-iron"
recipe("iron-dust-smelter", "zz-smelting", 10, { I("iron-dust", 1) }, { I("iron-ingot", 1) })
recipe("silicon-tetrachloride", "zz-chemical-reactor", 3, { I("raw-silicon", 1), F("chlorine", 400) }, { F("silicon-tetrachloride", 100) })
recipe("molten-tin", "zz-extractor", 1.2, { I("tin-ingot", 1) }, { F("molten-tin", 14.4) })
recipe("phenolic-circuit-board", "zz-chemical-reactor", 5, { I("resin-circuit-board", 1), F("phenol", 10) }, { I("phenolic-circuit-board", 1) })
recipe("hydrochloric-acid", "zz-chemical-reactor", 3, { F("chlorine", 100), F("hydrogen", 100) }, { F("hydrochloric-acid", 100) })

--- 3x3 machines like Gregtorio's (two fluid inputs and outputs: the chemical plant), a 2x2 burner furnace
machine("ev-macerator", "assembling-machine", "assembling-machine-2", { "zz-macerator" }, 8)
machine("hv-chemical-reactor", "assembling-machine", "chemical-plant", { "zz-chemical-reactor" }, 4)
machine("ev-fluid-extractor", "assembling-machine", "chemical-plant", { "zz-extractor" }, 8)   -- Gregtorio issue #152
--- (issue #591: a category of its own, not "smelting": Krastorio 2 turns every furnace that smelts into an assembling machine
--- in its data-updates, and the tests need a furnace that picks its recipe by its input)
machine("iron-furnace", "furnace", "stone-furnace", { "zz-smelting" }, 2)
