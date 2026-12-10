-- The long crafting cooldowns on WoW: Forever, from the client's SpellCooldowns, SpellCategories, ItemEffect and
-- SpellReagents tables (build 1.60.1.71346). Each spell is { spell ID, hours, { reagent item ID, count, ... } }.
-- Spells in one entry share one timer, the Transmute category, whose length depends on what was made last. Forever runs
-- each an hour shorter than vanilla (Mooncloth 95 hours, not 96).
local _, ns = ...

local L = ns.L

ns.Cooldowns = {
	{ key = "mooncloth", spells = { { 18560, 95, { 14256, 2 } } } },
	{
		key = "transmute",
		name = L.TRANSMUTE,
		spells = {
			{ 17187, 47, { 12359, 1, 12363, 1 } }, -- Transmute: Arcanite
			{ 1317279, 47, { 251291, 1, 248819, 1 } }, -- Transmute: Legionite
			{ 17559, 23, { 7082, 1 } }, -- Transmute: Air to Fire
			{ 17560, 23, { 7078, 1 } }, -- Transmute: Fire to Earth
			{ 17561, 23, { 7076, 1 } }, -- Transmute: Earth to Water
			{ 17562, 23, { 7080, 1 } }, -- Transmute: Water to Air
			{ 17563, 23, { 12808, 1 } }, -- Transmute: Undeath to Water
			{ 17564, 23, { 7080, 1 } }, -- Transmute: Water to Undeath
			{ 17565, 23, { 12803, 1 } }, -- Transmute: Life to Earth
			{ 17566, 23, { 7076, 1 } }, -- Transmute: Earth to Life
			{ 22430, 2, { 15410, 1 } }, -- Refined Scale of Onyxia
			{ 25146, 1 / 6, { 7077, 1 } }, -- Transmute: Elemental Fire
		},
	},
	-- Not in the Transmute category: each has its own hour.
	{ key = "irontogold", spells = { { 11479, 1, { 3575, 1 } } }, short = true },
	{ key = "truesilver", spells = { { 11480, 1, { 3860, 1 } } }, short = true },
	-- Items: only the item's cooldown can be read; the spell is the item's use.
	{
		key = "saltshaker",
		name = L.SALT_SHAKER,
		item = 15846,
		spells = { { 19566, 71, { 8150, 1 } } },
		notRecipe = true,
	},
	{ key = "snowmaster", name = L.SNOWMASTER, item = 17716, spells = { { 21935, 23, { 159, 1 } } }, notRecipe = true },
	-- A legacy talent, not a recipe.
	{ key = "dedicatedstudy", name = L.DEDICATED_STUDY, spells = { { 1225469, 23 } }, notRecipe = true },
}

-- English reagent names, for the tooltip until the client has loaded its own.
ns.ReagentNames = {
	[159] = "Refreshing Spring Water",
	[3575] = "Iron Bar",
	[3860] = "Mithril Bar",
	[7076] = "Essence of Earth",
	[7077] = "Heart of Fire",
	[7078] = "Essence of Fire",
	[7080] = "Essence of Water",
	[7082] = "Essence of Air",
	[8150] = "Deeprock Salt",
	[12359] = "Thorium Bar",
	[12363] = "Arcane Crystal",
	[12803] = "Living Essence",
	[12808] = "Essence of Undeath",
	[14256] = "Felcloth",
	[15410] = "Scale of Onyxia",
	[248819] = "Fel Crystal",
	[251291] = "Heavy Thorium Bar",
}

ns.bySpell, ns.byKey, ns.lengthOf, ns.reagentsOf = {}, {}, {}, {}

function ns.Register(cd)
	ns.byKey[cd.key] = cd
	for _, spell in ipairs(cd.spells) do
		ns.bySpell[spell[1]] = cd
		ns.lengthOf[spell[1]] = math.floor(spell[2] * 3600 + 0.5)
		ns.reagentsOf[spell[1]] = spell[3]
	end
end

for _, cd in ipairs(ns.Cooldowns) do
	ns.Register(cd)
end

-- A cooldown found in play rather than listed above, so a recipe Forever adds later is followed without an update: a
-- recipe the profession window shows with time left, or a spell of the player's that starts one of 6 hours or more.
-- Under 6 hours it starts out of view, like the 1 hour transmutes.
function ns.Found(spellID, found)
	local cd = {
		key = "spell:" .. spellID,
		name = found.name,
		spells = { { spellID, found.hours } },
		found = true,
		short = found.hours < 6,
		notRecipe = not found.recipe,
	}
	ns.Cooldowns[#ns.Cooldowns + 1] = cd
	ns.Register(cd)
	return cd
end
