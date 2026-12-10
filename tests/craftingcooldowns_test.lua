-- Scenario tests for Titan Panel [Crafting Cooldowns] on forever_sim, the headless Forever client from cjber/forever-core, with
-- the real Titan Panel. The cooldown APIs are answered from a small model here: spell cooldowns run on the client clock
-- (GetTime), and jump() moves the server clock and those cooldowns forward together. Run with tests/run.sh, which sets
-- FOREVER_SIM, TITANCRAFTINGCOOLDOWNS_SIM_CACHE and TITAN_DIR.
local here = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local SIM = assert(os.getenv("FOREVER_SIM"), "FOREVER_SIM is not set: run tests/run.sh")
local CACHE = assert(
	os.getenv("TITANCRAFTINGCOOLDOWNS_SIM_CACHE"),
	"TITANCRAFTINGCOOLDOWNS_SIM_CACHE is not set: run tests/run.sh"
)
local TITAN = assert(os.getenv("TITAN_DIR"), "TITAN_DIR is not set: run tests/run.sh")
-- TITANCRAFTINGCOOLDOWNS_ADDON_DIR runs the scenarios against another copy, such as an installed one.
local ADDON_DIR = os.getenv("TITANCRAFTINGCOOLDOWNS_ADDON_DIR") or (here .. "..")

local Sim = dofile(SIM .. "sim.lua")

local HOUR, DAY = 3600, 86400
local MOONCLOTH, ARCANITE, FIRE_TO_EARTH, IRON_TO_GOLD = 18560, 17187, 17560, 11479
local SALT_SHAKER, SALT_SPELL, DEDICATED_STUDY = 15846, 19566, 1225469
local SNOWMASTER, SNOWMASTER_SPELL, FELCLOTH = 17716, 21935, 14256
-- Spells the cooldown list does not name, standing in for ones Forever adds later.
local NEW_LONG, NEW_SHORT = 999001, 999002
-- A cooldown begun before the session can come back with its start this many seconds late (2^32 ms).
local WRAP = 2 ^ 32 / 1000
local ICONS = {
	[MOONCLOTH] = 132885,
	[ARCANITE] = 136243,
	[FIRE_TO_EARTH] = 136244,
	[IRON_TO_GOLD] = 136245,
	[DEDICATED_STUDY] = 134915,
	[SALT_SHAKER] = 133849,
}

-- Titan's own addons that boot in the sim (as in Titan Panel [Arranger]'s tests).
local TITAN_ADDONS = {
	"Titan",
	"TitanAlts",
	"TitanBag",
	"TitanGold",
	"TitanLocation",
	"TitanLootType",
	"TitanPerformance",
	"TitanPost",
	"TitanRepair",
	"TitanUI",
	"TitanXP",
}

-- What Titan calls that the sim does not boot or define, and getfenv(0), which Titan reads its globals through.
local function standIns(G)
	G.ChatFrameUtil = G.ChatFrameUtil or {
		DisplayTimePlayed = function() end,
	}
	G.GetAverageItemLevel = G.GetAverageItemLevel or function()
		return 0, 0, 0
	end
	G.GetInventoryItemLink = G.GetInventoryItemLink or function() end
	G.GetAutoCompleteRealms = G.GetAutoCompleteRealms or function()
		return {}
	end
	G.GetText = G.GetText or function(token)
		return token
	end
	G.GetPlayerInfoByGUID = function()
		return "Warrior", "WARRIOR", "Human", "Human", 2, G.UnitName("player"), G.GetRealmName()
	end
	local real = getfenv
	G.getfenv = function(level)
		if level == 0 then
			return G
		end
		return real(level)
	end
end

-- The client runs an addon's files and then puts its saved variables in place; the sim puts them in first, and
-- Titan's TitanGlobal.lua clears TitanSettings at load. Put them back after each addon's files, as the client has them.
local function savedAfterFiles(sim, saved)
	local load = sim.loader.load
	sim.loader.load = function(name, ...)
		local result = load(name, ...)
		for _, entry in ipairs(sim.loader.addons) do
			if entry.name == name then
				for _, var in ipairs(sim.loader.savedVariables(entry)) do
					if saved[var] ~= nil then
						sim.G[var] = saved[var]
						sim.taint.globalTaint[var] = entry.name
					end
				end
			end
		end
		return result
	end
end

local Session = {}
Session.__index = Session

-- The cooldown, spell book, bag and sound APIs, answered from the session's model and recorded.
local function world(sim, s, opts)
	local G = sim.G
	s.calls = {}
	s.cd = {} -- spell ID -> { start, duration } on the client clock; spells sharing a category share one table
	s.items = {} -- item ID -> { start, duration }
	s.known = opts.known or {} -- spell IDs the spell book knows
	local function record(text)
		s.calls[#s.calls + 1] = text
	end
	for id, name in pairs({
		[MOONCLOTH] = "Mooncloth",
		[ARCANITE] = "Transmute: Arcanite",
		[FIRE_TO_EARTH] = "Transmute: Fire to Earth",
		[IRON_TO_GOLD] = "Transmute: Iron to Gold",
		[DEDICATED_STUDY] = "Dedicated Study",
		[SALT_SPELL] = "Salt Shaker",
		[SNOWMASTER_SPELL] = "Snowmaster 9000",
		[NEW_LONG] = "Spellcloth",
		[NEW_SHORT] = "Quick Charm",
	}) do
		sim.world.spells[id] = { name = name, icon = ICONS[id] or 134400 }
	end
	sim.world.professions = opts.professions or {}
	if opts.saltShaker then
		sim.world.items[SALT_SHAKER] = { name = "Salt Shaker", count = 1, icon = ICONS[SALT_SHAKER] }
	end
	if opts.snowmaster then
		sim.world.items[SNOWMASTER] = { name = "Snowmaster 9000", count = 1, icon = ICONS[SNOWMASTER] }
	end
	if opts.felcloth then
		sim.world.items[FELCLOTH] = { name = "Felcloth", count = opts.felcloth }
	end
	local function running(c)
		return c and c.start + c.duration > G.GetTime()
	end
	sim.impl["C_Spell.GetSpellCooldown"] = function(id)
		local c = s.cd[id]
		if running(c) then
			return { startTime = c.start, duration = c.duration, isEnabled = true, isActive = true, modRate = 1 }
		end
		return { startTime = 0, duration = 0, isEnabled = true, isActive = false, modRate = 1 }
	end
	sim.impl["C_TradeSkillUI.GetRecipeCooldown"] = function(id)
		local c = s.cd[id]
		if running(c) then
			return c.start + c.duration - G.GetTime(), false, 0, 0
		end
		return nil, false, 0, 0
	end
	sim.impl["C_Container.GetItemCooldown"] = function(id)
		local c = s.items[id]
		if running(c) then
			return c.start, c.duration, 1
		end
		return 0, 0, 1
	end
	sim.impl["C_SpellBook.IsSpellKnown"] = function(id)
		return s.known[id] == true
	end
	sim.impl["C_TradeSkillUI.OpenRecipe"] = function(id)
		record("OpenRecipe " .. tostring(id))
	end
	-- The sim defines PlaySound and FlashClientIcon as bare globals, not through impl.
	G.PlaySound = function(kit)
		record("PlaySound " .. tostring(kit))
	end
	G.FlashClientIcon = function()
		record("FlashClientIcon")
	end
	if opts.secretPredicate then
		sim.impl["C_Secrets.ShouldCooldownsBeSecret"] = function()
			return G.InCombatLockdown() == true
		end
	end
	if opts.foreverRealm then
		-- A Forever realm: no realm name, the surname as UnitName's second return, the server in the GUID.
		sim.world.player.name = "Tal"
		sim.world.player.guid = "Player-6801-0A1B2C3D"
		local unitName = sim.impl.UnitName
		sim.impl.UnitName = function(u)
			if u == "player" then
				return "Tal", "Orin"
			end
			return unitName(u)
		end
		sim.impl.GetNormalizedRealmName = function()
			return ""
		end
		sim.impl.GetRealmName = sim.impl.GetNormalizedRealmName
	end
end

-- Every client gets the stand-ins, the fresh one the sim's own /reload makes included.
local newClient = Sim.new
Sim.new = function(opts)
	local sim = newClient(opts)
	standIns(sim.G)
	return sim
end

local function boot(opts)
	opts = opts or {}
	local sim = Sim.new({ cache = CACHE })
	if opts.saved then
		savedAfterFiles(sim, opts.saved)
	end
	for _, name in ipairs(TITAN_ADDONS) do
		sim:addon(TITAN .. "/" .. name)
	end
	sim:addon(ADDON_DIR)
	local s = setmetatable({ sim = sim, G = sim.G, opts = opts }, Session)
	world(sim, s, opts)
	if opts.before then
		opts.before(s)
	end
	sim:login({ savedVariables = opts.saved })
	-- The sim's own boot errors in Blizzard code (gamepad bars, splash frame) are not under test.
	s.bootErrors = sim:takeErrors()
	s:advance(0.3)
	return s
end

-- A /reload: the same world, with what the client saved.
function Session:reload(extra)
	local opts = {}
	for k, v in pairs(self.opts) do
		opts[k] = v
	end
	for k, v in pairs(extra or {}) do
		opts[k] = v
	end
	opts.saved = self.sim:savedState()
	-- The new client's clocks start again: the server time carries on from where this one is, and the model's
	-- cooldowns move to the new client clock.
	local serverNow, clientNow = self:now(), self.G.GetTime()
	opts.before = function(fresh)
		fresh.sim.epoch = serverNow - fresh.sim.time
		local shift, seen = fresh.sim.time - clientNow, {}
		for _, list in ipairs({ self.cd, self.items }) do
			for _, c in pairs(list) do
				if not seen[c] then
					seen[c] = true
					c.start = c.start + shift
				end
			end
		end
	end
	local s = boot(opts)
	s.cd, s.items = self.cd, self.items
	return s
end

function Session:advance(t)
	self.sim:advance(t or 0.05)
end

-- Past the first scan after logging in (5 s) and the login reminder (7 s). The reminder's chat lines are kept in
-- loginChat, so later chat() calls only see what came after.
function Session:settle()
	self:advance(8)
	self.loginChat = self:chat()
end

-- Starts a cooldown now on the given spells, sharing one timer.
function Session:cooldown(ids, seconds)
	local c = { start = self.G.GetTime(), duration = seconds }
	for _, id in ipairs(ids) do
		self.cd[id] = c
	end
	return c
end

-- Moves the server clock forward without running the frames in between, and the model's cooldowns with it.
function Session:jump(seconds)
	self.sim.epoch = self.sim.epoch + seconds
	local seen = {}
	for _, list in ipairs({ self.cd, self.items }) do
		for _, c in pairs(list) do
			if not seen[c] then
				seen[c] = true
				c.start = c.start - seconds
			end
		end
	end
end

function Session:now()
	return self.G.GetServerTime()
end

function Session:db()
	return self.G.TitanCraftingCooldownsDB
end

function Session:me()
	local key = self.G.TitanCraftingCooldowns.ns.Track.key
	return self:db().chars[key], key
end

function Session:entry(key)
	local me = self:me()
	return me and me.cooldowns[key]
end

function Session:button()
	return self.G.TitanPanelCraftingCooldownsButton
end

-- The bar text without colour codes.
function Session:text()
	local text = self.G.TitanPanelCraftingCooldownsButtonText:GetText() or ""
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function Session:rawText()
	return self.G.TitanPanelCraftingCooldownsButtonText:GetText() or ""
end

function Session:tooltip()
	local text = self.G.TitanCraftingCooldowns.ns.Plugin.TooltipText()
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t ", ""))
end

function Session:option(name, value)
	self:db().options[name] = value
	self.G.TitanCraftingCooldowns.Tick()
end

-- Ticks or unticks a cooldown under Cooldowns to show.
function Session:show(key, value)
	self:db().show[key] = value
	self.G.TitanCraftingCooldowns.Tick()
end

function Session:take()
	local calls = self.calls
	self.calls = {}
	return table.concat(calls, "; ")
end

-- Chat lines from this addon since the last call.
function Session:chat()
	self.chatSeen = self.chatSeen or 0
	local out = {}
	for i = self.chatSeen + 1, #self.sim.chat do
		local line = self.sim.chat[i]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		if line:find("Crafting Cooldowns: ", 1, true) then
			out[#out + 1] = line
		end
	end
	self.chatSeen = #self.sim.chat
	return table.concat(out, " / ")
end

local function near(a, b, slack)
	return math.abs(a - b) <= (slack or 2)
end

local function expectEq(got, want, what)
	if got ~= want then
		error(what .. ": got '" .. tostring(got) .. "', wanted '" .. tostring(want) .. "'", 2)
	end
end

local function expectFind(text, part, what)
	if not text:find(part, 1, true) then
		error(what .. ": '" .. part .. "' not in '" .. text .. "'", 2)
	end
end

local function expectNoFind(text, part, what)
	if text:find(part, 1, true) then
		error(what .. ": '" .. part .. "' should not be in '" .. text .. "'", 2)
	end
end

local TAILORING = {
	{
		skillLineID = 197,
		name = "Tailoring",
		skill = 260,
		max = 300,
		categories = { { id = 1, name = "Cloth" } },
		recipes = { { id = MOONCLOTH, name = "Mooncloth", category = 1, itemID = 14342, icon = ICONS[MOONCLOTH] } },
	},
}

local ALCHEMY = {
	{
		skillLineID = 171,
		name = "Alchemy",
		skill = 300,
		max = 300,
		categories = { { id = 1, name = "Transmutes" } },
		recipes = {
			{ id = IRON_TO_GOLD, name = "Transmute: Iron to Gold", category = 1, itemID = 3577 },
			{ id = FIRE_TO_EARTH, name = "Transmute: Fire to Earth", category = 1, itemID = 7068 },
			{ id = ARCANITE, name = "Transmute: Arcanite", category = 1, itemID = 12360 },
		},
	},
}

local scenarios = {}
local function scenario(name, fn)
	scenarios[#scenarios + 1] = { name = name, fn = fn }
end

---------------------------------------------------------------------------------------------------------------------

local function sound(s)
	return "PlaySound " .. tostring(s.G.SOUNDKIT.UI_PROFESSIONS_NEW_RECIPE_LEARNED_TOAST)
end

scenario("Titan registers the plugin and puts it on the first bar once", function()
	local s = boot()
	local G = s.G
	assert(G.Titan_G.plugins.IsRegistered("CraftingCooldowns"), "Titan did not register the plugin")
	s:settle()
	local function count(sess)
		local n = 0
		for _, id in ipairs(sess.G.TitanPanelSettings.Buttons) do
			if id == "CraftingCooldowns" then
				n = n + 1
			end
		end
		return n
	end
	expectEq(count(s), 1, "times on the bars")
	expectEq(G.Titan_G.plugins.GetWhichBar("CraftingCooldowns"), "Bar", "bar")
	assert(s:button():IsVisible(), "plugin button not drawn")
	assert(s:db().placed, "placement not remembered")
	local again = s:reload()
	again:settle()
	expectEq(count(again), 1, "times on the bars after a reload")
	again.sim:expectNoErrors("TitanCraftingCooldowns")
	return s
end)

scenario("with nothing seen the bar says none yet and the tooltip says how to start", function()
	local s = boot()
	s:settle()
	expectEq(s:text(), "none yet", "bar text")
	expectFind(s:tooltip(), "No crafting cooldowns seen yet.", "tooltip")
	expectNoFind(s:tooltip(), "Left-click", "tooltip")
	expectEq(s.loginChat, "", "login reminder")
	return s
end)

scenario("opening Tailoring records Mooncloth, and the bar counts down with its icon", function()
	local s = boot({ professions = TAILORING })
	s:settle()
	s:cooldown({ MOONCLOTH }, 3 * DAY + 4 * HOUR + 30)
	s.sim:openProfessions(197)
	s:advance(1)
	local entry = assert(s:entry("mooncloth"), "no Mooncloth entry")
	assert(near(entry.readyAt, s:now() + 3 * DAY + 4 * HOUR + 30), "ready time off by " .. (entry.readyAt - s:now()))
	expectEq(entry.name, "Mooncloth", "name")
	expectEq(entry.spell, MOONCLOTH, "recipe to open")
	expectEq(s:text(), "Mooncloth 3d 4h", "bar text")
	expectEq(s.G.TitanPanelCraftingCooldownsButtonIcon:GetTexture(), ICONS[MOONCLOTH], "bar icon")
	local tip = s:tooltip()
	expectFind(tip, "Syrberus", "tooltip character")
	expectFind(tip, "Mooncloth\t3d 4h", "tooltip line")
	expectFind(tip, "Felcloth 0/2", "tooltip reagents")
	expectFind(tip, "Left-click: open the recipe", "tooltip hint")
	expectEq(s:chat(), "", "chat")
	return s
end)

scenario("a cooldown coming ready turns the bar green and says so once, with one sound", function()
	local s = boot({ professions = TAILORING })
	s:settle()
	s:cooldown({ MOONCLOTH }, 2 * HOUR)
	s.sim:openProfessions(197)
	s:advance(1)
	s.sim:closeProfessions()
	s:take()
	s:jump(2 * HOUR + 1)
	s:advance(5.5)
	expectEq(s:chat(), "Crafting Cooldowns: Mooncloth is ready.", "chat")
	expectEq(s:take(), sound(s), "sound")
	expectEq(s:text(), "Mooncloth ready", "bar text")
	expectEq(s:rawText(), s.G.TitanUtils_GetGreenText("Mooncloth ready"), "ready text in Titan's green")
	s:advance(11)
	expectEq(s:chat(), "", "chat after more ticks")
	expectEq(s:take(), "", "calls after more ticks")
	-- Logging in again while it is still unused brings the login reminder instead.
	local again = s:reload()
	again:settle()
	expectEq(again.loginChat, "Crafting Cooldowns: Ready now: Mooncloth.", "login reminder after a reload")
	expectEq(again:take(), sound(again), "sound with the login reminder")
	again:advance(30)
	expectEq(again:chat(), "", "chat after the login reminder")
	expectEq(again:text(), "Mooncloth ready", "bar text after a reload")
	return again
end)

scenario("a cooldown first seen ready shows on the bar; only the login reminder names it", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:settle()
	local entry = assert(s:entry("mooncloth"), "Mooncloth not read from the spell book")
	expectEq(entry.readyAt, 0, "ready time")
	expectEq(s:text(), "Mooncloth ready", "bar text")
	expectEq(s.loginChat, "Crafting Cooldowns: Ready now: Mooncloth.", "login reminder")
	expectEq(s:take(), sound(s), "one sound")
	s:advance(11)
	expectEq(s:chat(), "", "no ready message as well")
	return s
end)

scenario("a moment with no cooldown on a zone change does not make a running cooldown ready", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, 2 * DAY)
	s:settle()
	local readyAt = assert(s:entry("mooncloth"), "no Mooncloth entry").readyAt
	assert(near(readyAt, s:now() + 2 * DAY, 8), "ready time off by " .. (readyAt - s:now()))
	-- The client answers no cooldown for a moment while the world loads.
	local saved = s.cd[MOONCLOTH]
	s.cd[MOONCLOTH] = nil
	s.sim:event("PLAYER_ENTERING_WORLD", false, true)
	s:advance(6)
	s.cd[MOONCLOTH] = saved
	expectEq(s:entry("mooncloth").readyAt, readyAt, "ready time after the zone change")
	s:advance(25)
	-- The second scan reads it again, to the second.
	assert(
		near(s:entry("mooncloth").readyAt, readyAt, 1),
		"ready time after the second scan moved by " .. (s:entry("mooncloth").readyAt - readyAt)
	)
	expectEq(s:chat(), "", "chat")
	expectFind(s:text(), "Mooncloth 1d 23h", "bar text")
	return s
end)

scenario("a cooldown begun before the session, read 2^32 ms late, comes out right", function()
	local s = boot({ saltShaker = true, professions = TAILORING, known = { [MOONCLOTH] = true } })
	local now = s.G.GetTime()
	s.items[SALT_SHAKER] = { start = now - 26 * HOUR + WRAP, duration = 71 * HOUR }
	s.cd[MOONCLOTH] = { start = now - 50 * HOUR + WRAP, duration = 95 * HOUR }
	s:settle()
	local salt = assert(s:entry("saltshaker"), "no Salt Shaker entry")
	assert(near(salt.readyAt, s:now() + 45 * HOUR, 10), "Salt Shaker off by " .. (salt.readyAt - s:now() - 45 * HOUR))
	local moon = assert(s:entry("mooncloth"), "no Mooncloth entry")
	assert(near(moon.readyAt, s:now() + 45 * HOUR, 10), "Mooncloth off by " .. (moon.readyAt - s:now() - 45 * HOUR))
	-- The profession window's own reading carries the same wrap.
	s.sim:openProfessions(197)
	s:advance(1)
	assert(
		near(s:entry("mooncloth").readyAt, moon.readyAt, 2),
		"the window moved Mooncloth by " .. (s:entry("mooncloth").readyAt - moon.readyAt)
	)
	return s
end)

scenario("in combat secret cooldowns are left alone, and read once combat ends", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, 5 * HOUR)
	s.sim:enterCombat()
	s:settle()
	assert(not s:entry("mooncloth"), "an entry was made from a secret reading")
	s.sim:leaveCombat()
	s:advance(25)
	local entry = assert(s:entry("mooncloth"), "not read after combat")
	assert(near(entry.readyAt, s:now() + 5 * HOUR - 31, 8), "ready time off by " .. (entry.readyAt - s:now()))
	return s
end)

scenario("when the client says cooldowns are secret, the scan waits for combat to end", function()
	local s = boot({ known = { [MOONCLOTH] = true }, secretPredicate = true })
	s:cooldown({ MOONCLOTH }, 5 * HOUR)
	s.sim:enterCombat()
	s:settle()
	assert(not s:entry("mooncloth"), "scanned while restricted")
	assert(s.G.TitanCraftingCooldowns.retry, "no retry pending")
	s.sim:leaveCombat()
	s:advance(3.5)
	assert(s:entry("mooncloth"), "not read after combat")
	return s
end)

scenario("messages wait for combat to end", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, HOUR)
	s:settle()
	s.sim:enterCombat()
	s:jump(HOUR)
	s:advance(5.5)
	expectEq(s:chat(), "", "chat in combat")
	expectEq(s:take(), "", "calls in combat")
	s.sim:leaveCombat()
	s:advance(5.5)
	expectEq(s:chat(), "Crafting Cooldowns: Mooncloth is ready.", "chat after combat")
	return s
end)

scenario("a craft starts its cooldown at once, at the Forever length, and the next scan corrects it", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:settle()
	expectEq(s:entry("mooncloth").readyAt, 0, "ready before the craft")
	s.sim:event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-18560-0000000001", MOONCLOTH)
	s:advance(0.1)
	local entry = s:entry("mooncloth")
	assert(near(entry.readyAt, s:now() + 95 * HOUR), "ready time off by " .. (entry.readyAt - s:now()))
	assert(entry.alerted == nil, "a new cooldown is already marked as announced")
	expectEq(s:text(), "Mooncloth 3d 23h", "bar text")
	s:cooldown({ MOONCLOTH }, 95 * HOUR - 60)
	s:advance(2.5)
	assert(near(s:entry("mooncloth").readyAt, s:now() + 95 * HOUR - 62, 3), "not corrected by the scan")
	expectEq(s:chat(), "", "chat")
	s:jump(95 * HOUR)
	s:advance(5.5)
	expectEq(s:chat(), "Crafting Cooldowns: Mooncloth is ready.", "chat when it comes ready")
	return s
end)

scenario("a heads-up comes once, the set time before", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, HOUR)
	s:settle()
	s:option("headsUp", 900)
	s:jump(HOUR - 600)
	s:advance(5.5)
	local chat = s:chat()
	assert(chat:find("^Crafting Cooldowns: Mooncloth is ready in %dm%.$"), "heads-up: '" .. chat .. "'")
	s:advance(11)
	expectEq(s:chat(), "", "chat after the heads-up")
	s:jump(600)
	s:advance(5.5)
	expectEq(s:chat(), "Crafting Cooldowns: Mooncloth is ready.", "chat when ready")
	return s
end)

scenario("the taskbar icon flashes when one is ready, if ticked", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, HOUR)
	s:settle()
	s:option("flash", true)
	s:take()
	s:jump(HOUR)
	s:advance(5.5)
	expectEq(s:take(), sound(s) .. "; FlashClientIcon", "calls")
	return s
end)

scenario("the login reminder names everything ready, every login, not on a reload, and can be turned off", function()
	local saved = {
		TitanCraftingCooldownsDB = {
			placed = true,
			chars = {
				["Syrberus-Forever"] = {
					name = "Syrberus",
					class = "WARRIOR",
					known = { [MOONCLOTH] = true },
					have = {},
					cooldowns = {
						mooncloth = { readyAt = 1000, alerted = true, name = "Mooncloth", spell = MOONCLOTH },
					},
				},
				["Mira Vale-0002"] = {
					name = "Mira Vale",
					class = "MAGE",
					known = {},
					have = {},
					cooldowns = {
						saltshaker = { readyAt = 1000, alerted = true, name = "Salt Shaker", item = SALT_SHAKER },
					},
				},
			},
		},
	}
	local s = boot({ saved = saved })
	s:take()
	s:settle()
	local line = "Crafting Cooldowns: Ready now: Mooncloth, Salt Shaker (Mira Vale)."
	expectEq(s.loginChat, line, "login reminder")
	expectEq(s:take(), sound(s), "sound")
	-- A /reload in the same session is not a login.
	s.sim:event("PLAYER_ENTERING_WORLD", false, true)
	s:advance(8)
	expectEq(s:chat(), "", "chat after a reload")
	local again = s:reload()
	again:settle()
	expectEq(again.loginChat, line, "login reminder at the next login")
	again:option("login", false)
	local third = again:reload()
	third:settle()
	expectEq(third.loginChat, "", "login reminder turned off")
	return third
end)

scenario("Cooldowns to show hides one from the bar and its messages; ticking it again brings no burst", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:cooldown({ MOONCLOTH }, HOUR)
	s:settle()
	s:show("mooncloth", false)
	expectEq(s:text(), "none yet", "bar text with Mooncloth unticked")
	s:take()
	s:jump(HOUR)
	s:advance(5.5)
	expectEq(s:chat(), "", "chat while unticked")
	expectEq(s:take(), "", "calls while unticked")
	s:show("mooncloth", true)
	s:advance(5.5)
	expectEq(s:chat(), "", "chat after ticking it again")
	expectEq(s:text(), "Mooncloth ready", "bar text after ticking it again")
	return s
end)

scenario("transmutes sharing the category are one line; the 1 hour ones show only when ticked", function()
	local s = boot({ professions = ALCHEMY })
	s:settle()
	s:cooldown({ ARCANITE, FIRE_TO_EARTH }, 47 * HOUR)
	s.sim:openProfessions(171)
	s:advance(1)
	-- The window's own opening sound.
	s:take()
	local transmute = assert(s:entry("transmute"), "no Transmute entry")
	assert(near(transmute.readyAt, s:now() + 47 * HOUR), "ready time off by " .. (transmute.readyAt - s:now()))
	expectEq(transmute.name, "Transmute", "group name")
	expectEq(transmute.spell, ARCANITE, "recipe to open")
	local iron = assert(s:entry("irontogold"), "no Iron to Gold entry")
	expectEq(iron.readyAt, 0, "Iron to Gold ready time")
	-- A second has gone by since the window was read.
	expectEq(s:text(), "Transmute 1d 22h", "bar text")
	local tip = s:tooltip()
	expectNoFind(tip, "Iron to Gold", "tooltip")
	expectFind(tip, "Thorium Bar 0/1, Arcane Crystal 0/1", "Arcanite's reagents")
	s:click()
	expectEq(s:take(), "OpenRecipe " .. ARCANITE, "left-click")
	s:show("irontogold", true)
	expectEq(s:text(), "Transmute: Iron to Gold ready", "bar text with Iron to Gold ticked")
	expectFind(s:tooltip(), "Transmute: Iron to Gold\tReady", "tooltip with Iron to Gold ticked")
	expectEq(s:chat(), "", "chat")
	s:click()
	expectEq(s:take(), "OpenRecipe " .. IRON_TO_GOLD, "left-click with Iron to Gold ticked")
	return s
end)

scenario("the transmute made last is the one a left-click opens, with its reagents", function()
	local s = boot({ professions = ALCHEMY })
	s:settle()
	s.sim:openProfessions(171)
	s:advance(1)
	s.sim:closeProfessions()
	s:take()
	s.sim:event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-17560-0000000003", FIRE_TO_EARTH)
	s:advance(0.1)
	local transmute = s:entry("transmute")
	expectEq(transmute.last, FIRE_TO_EARTH, "transmute made last")
	assert(near(transmute.readyAt, s:now() + 23 * HOUR), "ready time off by " .. (transmute.readyAt - s:now()))
	s:click()
	expectEq(s:take(), "OpenRecipe " .. FIRE_TO_EARTH, "left-click")
	expectFind(s:tooltip(), "Essence of Fire 0/1", "reagents of the transmute made last")
	return s
end)

scenario("the tooltip shows the reagents in bags and bank, and follows bag changes", function()
	local s = boot({ professions = TAILORING, felcloth = 1 })
	s:settle()
	s:cooldown({ MOONCLOTH }, HOUR)
	s.sim:openProfessions(197)
	s:advance(1)
	local raw = s.G.TitanCraftingCooldowns.ns.Plugin.TooltipText()
	expectFind(raw, s.G.TitanUtils_GetRedText("Felcloth 1/2"), "too few, in red")
	s.sim.world.items[FELCLOTH].count = 5
	s.sim:event("BAG_UPDATE_DELAYED")
	s:advance(2.5)
	raw = s.G.TitanCraftingCooldowns.ns.Plugin.TooltipText()
	expectFind(raw, s.G.TitanUtils_GetGreenText("Felcloth 5/2"), "enough, in green")
	return s
end)

scenario("a recipe the window shows on cooldown that the list lacks is tracked from then on", function()
	local professions = {
		{
			skillLineID = 197,
			name = "Tailoring",
			skill = 300,
			max = 300,
			categories = { { id = 1, name = "Cloth" } },
			recipes = {
				{ id = MOONCLOTH, name = "Mooncloth", category = 1, itemID = 14342 },
				{ id = NEW_LONG, name = "Spellcloth", category = 1, itemID = 14341 },
			},
		},
	}
	local s = boot({ professions = professions })
	s:settle()
	s:cooldown({ NEW_LONG }, 8 * HOUR)
	s.sim:openProfessions(197)
	s:advance(1)
	expectEq(s:chat(), "Crafting Cooldowns: Now tracking Spellcloth, which has a cooldown.", "chat")
	local entry = assert(s:entry("spell:" .. NEW_LONG), "Spellcloth not tracked")
	assert(near(entry.readyAt, s:now() + 8 * HOUR), "ready time off by " .. (entry.readyAt - s:now()))
	expectEq(s:db().found[NEW_LONG].hours, 8, "length filed")
	-- Mooncloth, learned and ready, comes first on the bar.
	expectFind(s:tooltip(), "Spellcloth\t7h", "tooltip line")
	local again = s:reload()
	again:settle()
	expectFind(again:tooltip(), "Spellcloth\t7h", "tooltip line after a reload")
	return again
end)

scenario("an unlisted spell that starts a long cooldown when cast is tracked; a short one is not", function()
	local s = boot()
	s:settle()
	s:cooldown({ NEW_LONG }, 10 * HOUR)
	s:cooldown({ NEW_SHORT }, 2 * HOUR)
	s.sim:event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-999001-0000000004", NEW_LONG)
	s.sim:event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-999002-0000000005", NEW_SHORT)
	s:advance(1.5)
	expectEq(s:chat(), "Crafting Cooldowns: Now tracking Spellcloth, which has a cooldown.", "chat")
	assert(s:entry("spell:" .. NEW_LONG), "the long one is not tracked")
	assert(not s:entry("spell:" .. NEW_SHORT), "the short one is tracked")
	expectFind(s:text(), "Spellcloth 9h", "bar text")
	return s
end)

scenario("an alt's cooldown shows with its name, is announced, and Only this character hides it", function()
	local epoch = 1760000000 - 1000
	local saved = {
		TitanCraftingCooldownsDB = {
			placed = true,
			chars = {
				["Mira Vale-0002"] = {
					name = "Mira Vale",
					class = "MAGE",
					known = {},
					cooldowns = { mooncloth = { readyAt = epoch + HOUR, name = "Mooncloth", icon = ICONS[MOONCLOTH] } },
				},
			},
		},
	}
	local s = boot({ saved = saved })
	s:settle()
	-- The sim's clock has moved on during login, so the hour starts now.
	s:db().chars["Mira Vale-0002"].cooldowns.mooncloth.readyAt = s:now() + HOUR - 30
	s.G.TitanCraftingCooldowns.Tick()
	expectEq(s:text(), "Mooncloth 59m (Mira)", "bar text")
	local tip = s:tooltip()
	expectFind(tip, "Mira Vale", "tooltip character")
	expectFind(tip, "Mooncloth\t59m", "tooltip line")
	expectNoFind(tip, "Left-click", "tooltip hint for an alt's cooldown")
	s:option("onlyMe", true)
	expectEq(s:text(), "none yet", "bar text with Only this character")
	s:option("onlyMe", false)
	s:jump(HOUR)
	s:advance(5.5)
	expectEq(s:chat(), "Crafting Cooldowns: Mooncloth is ready on Mira Vale.", "chat")
	expectEq(s:text(), "Mooncloth ready (Mira)", "bar text")
	s:take()
	s:click()
	expectEq(s:take(), "", "left-click on an alt's cooldown")
	return s
end)

scenario("with Only this character ticked, an alt's cooldown comes ready silently", function()
	local epoch = 1760000000 - 1000
	local saved = {
		TitanCraftingCooldownsDB = {
			placed = true,
			chars = {
				["Mira Vale-0002"] = {
					name = "Mira Vale",
					class = "MAGE",
					known = {},
					cooldowns = { mooncloth = { readyAt = epoch + HOUR, name = "Mooncloth" } },
				},
			},
		},
	}
	local s = boot({ saved = saved })
	s:settle()
	s:db().chars["Mira Vale-0002"].cooldowns.mooncloth.readyAt = s:now() + HOUR
	s:option("onlyMe", true)
	s:take()
	s:jump(HOUR)
	s:advance(5.5)
	expectEq(s:chat(), "", "chat")
	expectEq(s:take(), "", "calls")
	s:option("onlyMe", false)
	s:advance(5.5)
	expectEq(s:chat(), "", "chat after unticking")
	expectEq(s:text(), "Mooncloth ready (Mira)", "bar text")
	return s
end)

scenario("the Salt Shaker is read from the bags, and not without it", function()
	local s = boot({ saltShaker = true })
	s.items[SALT_SHAKER] = { start = s.G.GetTime(), duration = 71 * HOUR }
	s:settle()
	local entry = assert(s:entry("saltshaker"), "no Salt Shaker entry")
	assert(near(entry.readyAt, s:now() + 71 * HOUR, 10), "ready time off by " .. (entry.readyAt - s:now()))
	expectEq(entry.icon, ICONS[SALT_SHAKER], "icon")
	expectEq(s:text(), "Salt Shaker 2d 22h", "bar text")
	expectFind(s:tooltip(), "Deeprock Salt 0/1", "reagents")
	local without = boot()
	without:settle()
	assert(not without:entry("saltshaker"), "a Salt Shaker entry with none in the bags")
	without.sim:expectNoErrors("TitanCraftingCooldowns")
	return s
end)

scenario("using the Salt Shaker starts its cooldown", function()
	local s = boot({ saltShaker = true })
	s:settle()
	expectEq(s:entry("saltshaker").readyAt, 0, "ready before use")
	s.sim:event("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-19566-0000000002", SALT_SPELL)
	s:advance(0.1)
	assert(near(s:entry("saltshaker").readyAt, s:now() + 71 * HOUR), "Salt Shaker not started")
	return s
end)

scenario("the Snowmaster 9000 is read from the bags", function()
	local s = boot({ snowmaster = true })
	s.items[SNOWMASTER] = { start = s.G.GetTime(), duration = 23 * HOUR }
	s:settle()
	local entry = assert(s:entry("snowmaster"), "no Snowmaster 9000 entry")
	assert(near(entry.readyAt, s:now() + 23 * HOUR, 10), "ready time off by " .. (entry.readyAt - s:now()))
	expectEq(entry.name, "Snowmaster 9000", "name")
	expectFind(s:tooltip(), "Refreshing Spring Water 0/1", "reagents")
	return s
end)

scenario("Dedicated Study is read from the spell book, and a left-click opens no recipe for it", function()
	local s = boot({ known = { [DEDICATED_STUDY] = true } })
	s:cooldown({ DEDICATED_STUDY }, 23 * HOUR)
	s:settle()
	local entry = assert(s:entry("dedicatedstudy"), "no Dedicated Study entry")
	expectEq(entry.name, "Dedicated Study", "name")
	expectFind(s:text(), "Dedicated Study 22h", "bar text")
	s:take()
	s:click()
	expectEq(s:take(), "", "left-click")
	expectNoFind(s:tooltip(), "Left-click", "tooltip hint")
	return s
end)

scenario("a GCD-length reading after a cast is not taken for a cooldown", function()
	local s = boot({ known = { [MOONCLOTH] = true } })
	s:settle()
	s:cooldown({ MOONCLOTH }, 1.5)
	s.sim:event("PLAYER_ENTERING_WORLD", false, true)
	s:advance(5.2)
	expectEq(s:entry("mooncloth").readyAt, 0, "ready time")
	expectEq(s:chat(), "", "chat")
	return s
end)

scenario("on a Forever realm the character is filed as First Surname-server", function()
	local s = boot({ foreverRealm = true, known = { [MOONCLOTH] = true } })
	s:settle()
	local me, key = s:me()
	expectEq(key, "Tal Orin-6801", "character key")
	expectEq(me.name, "Tal Orin", "character name")
	expectEq(me.class, "WARRIOR", "class")
	return s
end)

scenario("the right-click menu lists the options, sets them, and forgets a character", function()
	local saved = {
		TitanCraftingCooldownsDB = {
			placed = true,
			chars = { ["Mira Vale-0002"] = { name = "Mira Vale", class = "MAGE", known = {}, cooldowns = {} } },
		},
	}
	local s = boot({ saved = saved })
	s:settle()
	local labels, actions = {}, {}
	local function node()
		local n = {}
		local function add(label, fn)
			labels[#labels + 1] = label
			actions[label] = fn
			return node()
		end
		function n:CreateCheckbox(label, _, set)
			return add(label, set)
		end
		function n:CreateRadio(label, _, set)
			return add(label, set)
		end
		function n:CreateButton(label, fn)
			return add(label, fn)
		end
		return n
	end
	local registry = s:button().registry
	s.sim.run(function()
		registry.menuContextFunction(s:button(), node())
	end)
	local all = table.concat(labels, ", ")
	for _, want in ipairs({
		"Chat message when one is ready",
		"Sound when one is ready",
		"Flash the taskbar icon when one is ready",
		"Remind at login while one is ready",
		"Heads-up before one is ready",
		"Off",
		"15 minutes before",
		"1 hour before",
		"Only this character",
		"Cooldowns to show",
		"Mooncloth",
		"Transmute",
		"Salt Shaker",
		"Snowmaster 9000",
		"Dedicated Study",
		"Forget a character",
		"Mira Vale",
		"Syrberus",
	}) do
		expectFind(all, want, "menu")
	end
	s.sim.run(function()
		actions["15 minutes before"]()
		actions["Mooncloth"]()
		actions["Flash the taskbar icon when one is ready"]()
		actions["Mira Vale"]()
	end)
	expectEq(s:db().options.headsUp, 900, "heads-up")
	expectEq(s:db().show.mooncloth, false, "Mooncloth unticked")
	expectEq(s:db().options.flash, true, "flash")
	assert(not s:db().chars["Mira Vale-0002"], "the character was not forgotten")
	return s
end)

scenario("every client surface, in and out of combat and across a reload", function()
	local s = boot({ professions = TAILORING, known = { [MOONCLOTH] = true } })
	s:settle()
	s.sim:exercise({ addons = { "TitanCraftingCooldowns" } })
	return s
end)

-- A left-click on the plugin, as the client delivers it.
function Session:click(button)
	button = button or "LeftButton"
	local frame = self:button()
	self.sim:input(function()
		frame:Click(button, false)
	end)
	self:advance(0.05)
end

---------------------------------------------------------------------------------------------------------------------

local filter = arg[1]
local passed, failed = 0, 0
for _, sc in ipairs(scenarios) do
	if not filter or sc.name:find(filter, 1, true) then
		local ok, result = pcall(sc.fn)
		if ok and type(result) == "table" and result.sim then
			ok, result = pcall(result.sim.expectNoErrors, result.sim, "TitanCraftingCooldowns")
		end
		if ok then
			passed = passed + 1
			print("PASS " .. sc.name)
		else
			failed = failed + 1
			print("FAIL " .. sc.name .. "\n     " .. tostring(result):gsub("\n", "\n     "))
		end
	end
end
print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
