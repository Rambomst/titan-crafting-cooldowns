-- Reads the logged-in character's crafting cooldowns and keeps every character's ready times in
-- TitanCraftingCooldownsDB.
local _, ns = ...

local Track = {}
ns.Track = Track

-- Readings shorter than this are the global cooldown after a cast, not a craft's own cooldown.
local SHORTEST = 60
-- A recipe the profession window shows with at least this much left is tracked even if ns.Cooldowns does not list it.
local FOUND_IN_WINDOW = 3600
-- So is any spell of the player's whose cast starts a cooldown at least this long.
local FOUND_FROM_CAST = 6 * 3600
-- A cooldown begun before this session can come back with its start 2^32 ms late, a 32-bit wrap: a Salt Shaker with
-- 45 hours left reads as about 1238.
local WRAP = 2 ^ 32 / 1000

-- Spells already looked at after a cast this session, so each untracked spell is read once, not on every cast.
Track.checked = {}

function Track.Secret(value)
	return issecretvalue ~= nil and issecretvalue(value) == true
end
local secret = Track.Secret

-- In combat, boss fights and battlegrounds the client answers cooldowns as secret values, which addon code cannot
-- read; scans wait until that ends.
function Track.Restricted()
	return C_Secrets ~= nil and C_Secrets.ShouldCooldownsBeSecret ~= nil and C_Secrets.ShouldCooldownsBeSecret() == true
end

-- A Forever realm has no name (GetNormalizedRealmName answers "") and UnitName's second return is the surname, so a
-- character there is filed as "First Surname-<server from the GUID>". A named realm keeps "Name-Realm".
function Track.CharacterKey()
	local name, second = UnitName("player")
	if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then
		return nil
	end
	local realm = GetNormalizedRealmName and GetNormalizedRealmName() or nil
	if type(realm) == "string" and realm ~= "" then
		return name .. "-" .. realm, name
	end
	local guid = UnitGUID("player")
	local server = type(guid) == "string" and guid:match("^Player%-(%d+)%-") or nil
	if not server then
		return nil
	end
	local full = (type(second) == "string" and second ~= "") and (name .. " " .. second) or name
	return full .. "-" .. server, full
end

-- This character's record, made on first use.
function Track.Me()
	local key, name = Track.CharacterKey()
	if not key then
		return nil
	end
	local me = TitanCraftingCooldownsDB.chars[key]
	if not me then
		me = {}
		TitanCraftingCooldownsDB.chars[key] = me
	end
	me.cooldowns = me.cooldowns or {}
	me.known = me.known or {}
	me.have = me.have or {}
	me.name = name
	local _, class = UnitClass("player")
	me.class = class
	Track.key = key
	return me, key
end

-- Recipes are remembered once the profession window or a cast showed them, in case the spell book does not list them.
function Track.Knows(me, spellID)
	if me.known[spellID] then
		return true
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		return C_SpellBook.IsSpellKnown(spellID) == true
	end
	return IsPlayerSpell ~= nil and IsPlayerSpell(spellID) == true
end

local function describe(entry, cd, spellID)
	if cd.item then
		entry.item = cd.item
		entry.name = entry.name or (C_Item.GetItemNameByID and C_Item.GetItemNameByID(cd.item)) or cd.name
		entry.icon = entry.icon or (C_Item.GetItemIconByID and C_Item.GetItemIconByID(cd.item)) or nil
	elseif spellID then
		entry.name = cd.name or (C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)) or entry.name
		entry.icon = (C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)) or entry.icon
	end
end

-- A reading with time left always counts. One with no cooldown only counts for a cooldown not seen before: on some
-- zone changes the client reports no cooldown for a moment, and a cooldown with time left must not turn ready early.
-- A cooldown first seen ready is marked as announced: the bar shows it, with no message on the first login.
local function record(me, cd, left)
	local entry = me.cooldowns[cd.key]
	if left then
		local readyAt = GetServerTime() + math.floor(left + 0.5)
		if not entry then
			entry = {}
			me.cooldowns[cd.key] = entry
		end
		-- Later than the last ready time by more than rounding: a new cooldown, to warn of and announce again.
		if not entry.readyAt or readyAt > entry.readyAt + SHORTEST then
			entry.alerted = nil
			entry.warned = nil
		end
		entry.readyAt = readyAt
	elseif not entry then
		entry = { readyAt = 0, alerted = true }
		me.cooldowns[cd.key] = entry
	end
	return entry
end

-- Seconds left from a start and duration on the client clock, with the 32-bit wrap undone. Time left can never be more
-- than the whole cooldown, so anything still longer after the correction cannot be read.
local function leftOf(start, duration)
	local left = start + duration - GetTime()
	if left > duration + 1 then
		left = left - WRAP
	end
	if left > duration + 1 then
		return nil
	end
	return left > 0 and left or false
end

-- Seconds left (false for no cooldown, nil when it cannot be read) and the cooldown's whole length.
local function spellCooldown(spellID)
	local info = C_Spell.GetSpellCooldown(spellID)
	if secret(info) or not info then
		return nil
	end
	local start, duration = info.startTime, info.duration
	if secret(start) or secret(duration) or info.isEnabled == false then
		return nil
	end
	if not start or not duration or start == 0 or duration == 0 then
		return false
	end
	if duration < SHORTEST then
		return nil
	end
	return leftOf(start, duration), duration
end

local function spellLeft(spellID)
	return (spellCooldown(spellID))
end

local function recipeLeft(recipeID)
	local cooldown = C_TradeSkillUI.GetRecipeCooldown(recipeID)
	if secret(cooldown) then
		return nil
	end
	if not cooldown or cooldown <= 0 then
		return false
	end
	if cooldown > WRAP / 2 then
		cooldown = cooldown - WRAP
	end
	return cooldown > 0 and cooldown or false
end

local function itemLeft(itemID)
	local start, duration = C_Container.GetItemCooldown(itemID)
	if secret(start) or secret(duration) then
		return nil
	end
	if not start or not duration or start == 0 or duration == 0 then
		return false
	end
	if duration < SHORTEST then
		return nil
	end
	return leftOf(start, duration)
end

-- Spells in one entry share a timer, so the longest time left any of them reads wins.
local function apply(me, cd, ids, read)
	local first, left, none
	for _, id in ipairs(ids) do
		first = first or id
		local reading = read(id)
		if reading then
			left = math.max(left or 0, reading)
		elseif reading == false then
			none = true
		end
	end
	if not first then
		return
	end
	local entry
	if left then
		entry = record(me, cd, left)
	elseif none then
		entry = record(me, cd, nil)
	else
		entry = me.cooldowns[cd.key]
	end
	if entry then
		entry.spell = first
		describe(entry, cd, first)
	end
end

-- Spells and the talent, from the spell cooldown API, which needs no window open.
function Track.ScanSpells(me)
	for _, cd in ipairs(ns.Cooldowns) do
		if not cd.item then
			local ids = {}
			for _, spell in ipairs(cd.spells) do
				if Track.Knows(me, spell[1]) then
					ids[#ids + 1] = spell[1]
				end
			end
			apply(me, cd, ids, spellLeft)
		end
	end
end

-- Files a cooldown found in play for every character, and returns it.
function Track.Discover(spellID, hours, recipe)
	if ns.bySpell[spellID] then
		return nil
	end
	local found = {
		hours = hours,
		name = (C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)) or ("Spell " .. spellID),
		recipe = recipe or nil,
	}
	TitanCraftingCooldownsDB.found[spellID] = found
	return ns.Found(spellID, found)
end

-- The open profession window: which tracked recipes it holds as learned, their cooldowns from its own API, and any
-- other learned recipe it shows with time left. Another player's linked profession, a guild list and an NPC's crafting
-- window are not this character's. Returns the cooldowns found that ns.Cooldowns did not list.
function Track.ScanProfession(me)
	local T = C_TradeSkillUI
	-- The filtered list is what the window shows; only a client without the full list falls back to it.
	local recipeIDs = T and (T.GetAllRecipeIDs or T.GetFilteredRecipeIDs)
	if not (recipeIDs and T.IsTradeSkillReady and T.IsTradeSkillReady() and T.GetRecipeCooldown) then
		return {}
	end
	if
		(T.IsTradeSkillLinked and T.IsTradeSkillLinked())
		or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
		or (T.IsNPCCrafting and T.IsNPCCrafting())
	then
		return {}
	end
	local learned, found = {}, {}
	for _, id in ipairs(recipeIDs() or {}) do
		if not secret(id) then
			local info = T.GetRecipeInfo(id)
			if info and not secret(info.learned) and info.learned then
				learned[id] = true
				if not ns.bySpell[id] then
					local left = recipeLeft(id)
					if left and left >= FOUND_IN_WINDOW then
						local _, duration = spellCooldown(id)
						local cd = Track.Discover(id, (duration or left) / 3600, true)
						if cd then
							found[#found + 1] = cd
						end
					end
				end
			end
		end
	end
	for _, cd in ipairs(ns.Cooldowns) do
		if not cd.notRecipe then
			local ids = {}
			for _, spell in ipairs(cd.spells) do
				local id = spell[1]
				if learned[id] then
					me.known[id] = true
					ids[#ids + 1] = id
				end
			end
			apply(me, cd, ids, recipeLeft)
		end
	end
	return found
end

-- Items are read only while carried: the item cooldown API needs the item in the bags.
function Track.ScanItems(me)
	for _, cd in ipairs(ns.Cooldowns) do
		if cd.item then
			local count = C_Item.GetItemCount(cd.item)
			if not secret(count) and (count or 0) > 0 then
				local left = itemLeft(cd.item)
				local entry
				if left then
					entry = record(me, cd, left)
				elseif left == false then
					entry = record(me, cd, nil)
				else
					entry = me.cooldowns[cd.key]
				end
				if entry then
					describe(entry, cd)
				end
			end
		end
	end
end

-- How many of each reagent this character has, bags and bank, for the tooltip's reagent line.
function Track.CountReagents(me)
	local have = {}
	for key in pairs(me.cooldowns) do
		local cd = ns.byKey[key]
		for _, spell in ipairs(cd and cd.spells or {}) do
			local reagents = spell[3] or {}
			for i = 1, #reagents, 2 do
				local id = reagents[i]
				if have[id] == nil then
					local count = C_Item.GetItemCount(id, true)
					if not secret(count) then
						have[id] = count or 0
					end
				end
			end
		end
	end
	me.have = have
end

-- A cast starts its cooldown at the known length straight away; the next scan corrects it from the client. A
-- transmute remembers which one was made, for the left-click and the reagent line.
function Track.Cast(me, spellID)
	local cd = ns.bySpell[spellID]
	if not cd then
		return false
	end
	if not cd.item then
		me.known[spellID] = true
	end
	local entry = record(me, cd, ns.lengthOf[spellID])
	if not cd.item then
		entry.spell = entry.spell or spellID
		if #cd.spells > 1 then
			entry.last = spellID
		end
	end
	describe(entry, cd, spellID)
	return true
end

-- After the cast of a spell ns.Cooldowns does not list: tracked if it started a long cooldown. Returns it if so.
function Track.FoundByCast(me, spellID)
	local left, duration = spellCooldown(spellID)
	if not left or not duration or duration < FOUND_FROM_CAST then
		return nil
	end
	local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(spellID)
	local cd = Track.Discover(spellID, duration / 3600, info ~= nil)
	if not cd then
		return nil
	end
	me.known[spellID] = true
	local entry = record(me, cd, left)
	entry.spell = spellID
	describe(entry, cd, spellID)
	return cd
end
