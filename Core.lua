-- Start-up, events, and the tick that keeps the bar current and sends the messages: ready, heads-up, the login
-- reminder and cooldowns found in play.
local addonName, ns = ...

local L = ns.L
local Track, Plugin = ns.Track, ns.Plugin

local Core = { ns = ns }
ns.Core = Core
TitanCraftingCooldowns = Core

local TICK = 5
-- After a login or zone change: early, then again once the client has settled, since it can report no cooldown for
-- a moment as the world loads.
local SCANS_AFTER_ENTERING = { 5, 30 }
-- The login reminder comes after the first scan, so it includes what came ready while logged out.
local LOGIN_REMINDER_AFTER = 7
local SOUND = SOUNDKIT and (SOUNDKIT.UI_PROFESSIONS_NEW_RECIPE_LEARNED_TOAST or SOUNDKIT.IG_QUEST_LIST_COMPLETE)

local pending = {}
-- Runs fn once, delay seconds after the last of a burst of calls under one name.
local function soon(name, delay, fn)
	local token = (pending[name] or 0) + 1
	pending[name] = token
	C_Timer.After(delay, function()
		if pending[name] == token then
			fn()
		end
	end)
end

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd100" .. L.CHAT_PREFIX .. "|r" .. text)
end

local function nameOn(r)
	local name = Plugin.RowName(r)
	return r.mine and name or L.ON:format(name, r.char.name or "?")
end

-- The sound and the taskbar flash, once for a batch of messages.
local function alert()
	if Plugin.Option("sound") and SOUND then
		PlaySound(SOUND, "Master")
	end
	if Plugin.Option("flash") and FlashClientIcon then
		FlashClientIcon()
	end
end

function Core.Announce(ready)
	if Plugin.Option("chat") then
		for _, r in ipairs(ready) do
			local name = Plugin.RowName(r)
			say(r.mine and L.CHAT_READY:format(name) or L.CHAT_READY_ON:format(name, r.char.name or "?"))
		end
	end
	alert()
end

-- Each cooldown is announced once when it comes ready, and warned of once before that if a heads-up is set. One out of
-- view (another character with Only this character ticked, or one unticked under Cooldowns to show) is marked without
-- a message, so changing those options later brings no burst of old ones.
function Core.Messages()
	local now = GetServerTime()
	local headsUp = Plugin.Option("headsUp") or 0
	local onlyMe = Plugin.Option("onlyMe")
	local ready, near = {}, {}
	for key, char in pairs(TitanCraftingCooldownsDB.chars) do
		for cdKey, entry in pairs(char.cooldowns or {}) do
			local cd = ns.byKey[cdKey]
			local inView = cd and Plugin.Visible(cd) and (not onlyMe or key == Track.key)
			local r = { char = char, cd = cd, entry = entry, mine = key == Track.key }
			if entry.readyAt and entry.readyAt <= now then
				if not entry.alerted then
					entry.alerted = true
					if inView then
						ready[#ready + 1] = r
					end
				end
			elseif entry.readyAt and headsUp > 0 and entry.readyAt - now <= headsUp and not entry.warned then
				entry.warned = true
				if inView then
					near[#near + 1] = r
				end
			end
		end
	end
	if Plugin.Option("chat") then
		for _, r in ipairs(near) do
			local name, left = Plugin.RowName(r), Plugin.Left(r.entry.readyAt - now)
			say(r.mine and L.CHAT_SOON:format(name, left) or L.CHAT_SOON_ON:format(name, r.char.name or "?", left))
		end
	end
	if #ready > 0 then
		Core.Announce(ready)
	end
end

-- At login, one line with everything ready in view, every login while it stays unused. It stands for the ready
-- message of those cooldowns.
function Core.LoginReminder()
	if not Plugin.Option("login") then
		return
	end
	local now = GetServerTime()
	local names = {}
	for _, row in ipairs(Plugin.Rows()) do
		if row.entry.readyAt <= now then
			row.entry.alerted = true
			names[#names + 1] = nameOn(row)
		end
	end
	if #names > 0 then
		say(L.CHAT_LOGIN:format(table.concat(names, ", ")))
		alert()
	end
end

function Core.Found(found)
	if #found > 0 and Plugin.Option("chat") then
		for _, cd in ipairs(found) do
			say(L.CHAT_FOUND:format(Plugin.CooldownName(cd)))
		end
	end
end

-- Messages wait for combat to end; at login the ready messages wait for the login reminder.
function Core.Tick()
	if not TitanCraftingCooldownsDB then
		return
	end
	Plugin.PlaceOnce()
	if Core.retry and not Track.Restricted() then
		Core.Scan()
		return
	end
	if not InCombatLockdown() then
		if Core.loginDue then
			Core.loginDue, Core.loginHold = nil, nil
			Core.LoginReminder()
		end
		if not Core.loginHold then
			Core.Messages()
		end
	end
	Plugin.Refresh()
end

local function counted(me)
	Track.CountReagents(me)
	Core.Tick()
end

function Core.Scan()
	local me = Track.Me()
	if not me then
		return
	end
	if Track.Restricted() then
		Core.retry = true
		return
	end
	Core.retry = nil
	Track.ScanSpells(me)
	Track.ScanItems(me)
	counted(me)
end

function Core.ScanProfession()
	local me = Track.Me()
	if not me then
		return
	end
	if Track.Restricted() then
		Core.retry = true
		return
	end
	Core.Found(Track.ScanProfession(me))
	counted(me)
end

function Core.ScanItems()
	local me = Track.Me()
	if not me then
		return
	end
	Track.ScanItems(me)
	counted(me)
end

function Core.CheckCast(spellID)
	local me = Track.Me()
	if not me or Track.Restricted() then
		-- Not read: let the next cast of it try again.
		Track.checked[spellID] = nil
		return
	end
	local cd = Track.FoundByCast(me, spellID)
	if cd then
		Core.Found({ cd })
		counted(me)
	end
end

local function loaded()
	local db = TitanCraftingCooldownsDB or {}
	TitanCraftingCooldownsDB = db
	db.chars = db.chars or {}
	db.options = db.options or {}
	db.show = db.show or {}
	db.found = db.found or {}
	for spellID, found in pairs(db.found) do
		if not ns.bySpell[spellID] then
			ns.Found(spellID, found)
		end
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("TRADE_SKILL_SHOW")
frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
frame:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
frame:RegisterEvent("NEW_RECIPE_LEARNED")
frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == addonName then
			loaded()
		end
	elseif event == "PLAYER_LOGIN" then
		Track.Me()
		Core.ticker = C_Timer.NewTicker(TICK, Core.Tick)
	elseif event == "PLAYER_ENTERING_WORLD" then
		local isInitialLogin = ...
		for _, delay in ipairs(SCANS_AFTER_ENTERING) do
			C_Timer.After(delay, Core.Scan)
		end
		if isInitialLogin then
			Core.loginHold = true
			C_Timer.After(LOGIN_REMINDER_AFTER, function()
				Core.loginDue = true
				Core.Tick()
			end)
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local _, _, spellID = ...
		if Track.Secret(spellID) or type(spellID) ~= "number" then
			return
		end
		local me = Track.Me()
		if not me then
			return
		end
		if ns.bySpell[spellID] then
			if Track.Cast(me, spellID) then
				Plugin.Refresh()
				soon("scan", 2, Core.Scan)
			end
		elseif not InCombatLockdown() and not Track.checked[spellID] then
			-- Crafting happens out of combat; in combat every cast would be read for nothing.
			Track.checked[spellID] = true
			C_Timer.After(1, function()
				Core.CheckCast(spellID)
			end)
		end
	elseif event == "NEW_RECIPE_LEARNED" then
		local recipeID = ...
		if Track.Secret(recipeID) or not ns.bySpell[recipeID] then
			return
		end
		local me = Track.Me()
		if me then
			me.known[recipeID] = true
			soon("scan", 1, Core.Scan)
		end
	elseif event == "BAG_UPDATE_COOLDOWN" or event == "BAG_UPDATE_DELAYED" then
		soon("items", 2, Core.ScanItems)
	elseif event == "PLAYER_REGEN_ENABLED" then
		if Core.retry then
			soon("scan", 3, Core.Scan)
		end
	else
		soon("profession", 0.5, Core.ScanProfession)
	end
end)
