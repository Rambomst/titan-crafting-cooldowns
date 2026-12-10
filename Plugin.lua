-- The Titan plugin: the bar text and icon, the tooltip, the right-click menu, and a left-click that opens the recipe.
local addonName, ns = ...

local L = ns.L

local Plugin = {}
ns.Plugin = Plugin

Plugin.ID = "CraftingCooldowns"

local ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
-- Options live in the addon's own saved variable, so they hold for every character and Titan profile.
local OPTION_DEFAULTS = {
	chat = true,
	sound = true,
	flash = false,
	login = true,
	headsUp = 0,
	onlyMe = false,
}

local GetMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata

local function registered()
	return Titan_G ~= nil and Titan_G.plugins ~= nil and Titan_G.plugins.IsRegistered(Plugin.ID)
end

function Plugin.Option(name)
	local options = TitanCraftingCooldownsDB and TitanCraftingCooldownsDB.options
	local value = options and options[name]
	if value == nil then
		return OPTION_DEFAULTS[name]
	end
	return value
end

function Plugin.SetOption(name, value)
	TitanCraftingCooldownsDB.options[name] = value
	Plugin.Refresh()
end

-- Ticked under Cooldowns to show; the 1 hour transmutes and short cooldowns found in play start unticked.
function Plugin.Visible(cd)
	local shown = TitanCraftingCooldownsDB and TitanCraftingCooldownsDB.show and TitanCraftingCooldownsDB.show[cd.key]
	if shown == nil then
		return not cd.short
	end
	return shown
end

function Plugin.CooldownName(cd)
	return cd.name or (C_Spell.GetSpellName and C_Spell.GetSpellName(cd.spells[1][1])) or cd.key
end

-- The cooldowns in view. Ready ones come first, this character's before the others'; then the soonest.
function Plugin.Rows()
	local rows = {}
	local mineKey = ns.Track.key
	local onlyMe = Plugin.Option("onlyMe")
	for key, char in pairs(TitanCraftingCooldownsDB and TitanCraftingCooldownsDB.chars or {}) do
		if not onlyMe or key == mineKey then
			for cdKey, entry in pairs(char.cooldowns or {}) do
				local cd = ns.byKey[cdKey]
				if cd and entry.readyAt and Plugin.Visible(cd) then
					rows[#rows + 1] = { key = key, char = char, cd = cd, entry = entry, mine = key == mineKey }
				end
			end
		end
	end
	local now = GetServerTime()
	table.sort(rows, function(a, b)
		local ra, rb = a.entry.readyAt <= now, b.entry.readyAt <= now
		if ra ~= rb then
			return ra
		end
		if ra and a.mine ~= b.mine then
			return a.mine
		end
		if a.entry.readyAt ~= b.entry.readyAt then
			return a.entry.readyAt < b.entry.readyAt
		end
		if a.mine ~= b.mine then
			return a.mine
		end
		return (a.char.name or a.key) .. a.cd.key < (b.char.name or b.key) .. b.cd.key
	end)
	return rows
end

function Plugin.Left(seconds)
	seconds = math.max(0, math.floor(seconds))
	local days = math.floor(seconds / 86400)
	local hours = math.floor(seconds % 86400 / 3600)
	local minutes = math.floor(seconds % 3600 / 60)
	if days > 0 then
		return L.TIME_DAYS:format(days, hours)
	elseif hours > 0 then
		return L.TIME_HOURS:format(hours, minutes)
	elseif minutes > 0 then
		return L.TIME_MINUTES:format(minutes)
	end
	return L.TIME_UNDER_MINUTE
end

local function firstName(char)
	local name = char.name or "?"
	return name:match("^(%S+)") or name
end

function Plugin.RowName(row)
	return row.entry.name or Plugin.CooldownName(row.cd)
end
local nameOf = Plugin.RowName

local function classColored(char)
	local color = char.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[char.class]
	if color and type(color.r) == "number" then
		return ("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, char.name or "?")
	end
	return TitanUtils_GetHighlightText(char.name or "?")
end

local function iconText(icon)
	return icon and ("|T" .. icon .. ":14:14:0:0|t ") or ""
end

-- The recipe a row stands for: the transmute made last, else the first one known; an item's use spell.
local function spellOf(row)
	return row.entry.last or row.entry.spell or row.cd.spells[1][1]
end

-- "Felcloth 6/2": what the character had in bags and bank when last seen, green with enough for one craft.
local function reagentLine(row)
	local reagents = ns.reagentsOf[spellOf(row)]
	local have = row.char.have
	if not reagents or not have then
		return nil
	end
	local parts = {}
	for i = 1, #reagents, 2 do
		local id, need = reagents[i], reagents[i + 1]
		local count = have[id]
		local name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ns.ReagentNames[id] or ("item " .. id)
		local text = L.REAGENT:format(name, count or 0, need)
		if count == nil then
			parts[#parts + 1] = TitanUtils_GetGrayText(text)
		elseif count >= need then
			parts[#parts + 1] = TitanUtils_GetGreenText(text)
		else
			parts[#parts + 1] = TitanUtils_GetRedText(text)
		end
	end
	return "      " .. table.concat(parts, ", ")
end

-- Titan sets the icon from the registry on each update, so the bar shows the icon of the cooldown it names.
local function setIcon(icon)
	local plugin = Titan_G.plugins.Get(Plugin.ID)
	if plugin then
		plugin.icon = icon or ICON
	end
end

-- "Mooncloth ready", "Mooncloth ready +1" with more ready, or the soonest: "Mooncloth 3d 4h". An alt's cooldown
-- carries the alt's first name.
function Plugin.ButtonText()
	local label = Titan_G.plugins.GetVar(Plugin.ID, "ShowLabelText") and TitanUtils_GetNormalText(L.LABEL) or ""
	local rows = Plugin.Rows()
	local first = rows[1]
	setIcon(first and first.entry.icon)
	if not first then
		return label, TitanUtils_GetGrayText(L.NONE)
	end
	local now = GetServerTime()
	local text
	if first.entry.readyAt <= now then
		text = L.BAR_READY:format(nameOf(first))
	else
		text = L.BAR_LEFT:format(nameOf(first), Plugin.Left(first.entry.readyAt - now))
	end
	if not first.mine then
		text = L.BAR_ALT:format(text, firstName(first.char))
	end
	if first.entry.readyAt > now then
		return label, TitanUtils_GetHighlightText(text)
	end
	local more = 0
	for i = 2, #rows do
		if rows[i].entry.readyAt <= now then
			more = more + 1
		end
	end
	if more > 0 then
		text = L.BAR_MORE:format(text, more)
	end
	if Titan_G.plugins.GetVar(Plugin.ID, "ShowColoredText") then
		return label, TitanUtils_GetGreenText(text)
	end
	return label, TitanUtils_GetHighlightText(text)
end

-- The recipe a left-click opens: this character's first ready one, else its next.
local function recipeToOpen()
	for _, row in ipairs(Plugin.Rows()) do
		if row.mine and not row.cd.notRecipe and (row.entry.last or row.entry.spell) then
			return row.entry.last or row.entry.spell
		end
	end
end

function Plugin.OpenRecipe()
	local recipe = recipeToOpen()
	if recipe and C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
		C_TradeSkillUI.OpenRecipe(recipe)
	end
end

-- Each character in class colour, this one first, with its cooldowns: Ready, or the time left and when it is ready,
-- and under each the reagents one craft takes.
function Plugin.TooltipText()
	local rows = Plugin.Rows()
	local lines = {}
	if #rows == 0 then
		lines[#lines + 1] = TitanUtils_GetHighlightText(L.EMPTY_1)
		lines[#lines + 1] = TitanUtils_GetNormalText(L.EMPTY_2)
	end
	local heads, byChar = {}, {}
	for _, row in ipairs(rows) do
		if not byChar[row.key] then
			byChar[row.key] = {}
			heads[#heads + 1] = row
		end
		table.insert(byChar[row.key], row)
	end
	table.sort(heads, function(a, b)
		if a.mine ~= b.mine then
			return a.mine
		end
		return (a.char.name or a.key) < (b.char.name or b.key)
	end)
	local now = GetServerTime()
	for _, head in ipairs(heads) do
		lines[#lines + 1] = classColored(head.char)
		for _, row in ipairs(byChar[head.key]) do
			local right
			if row.entry.readyAt <= now then
				right = TitanUtils_GetGreenText(L.READY)
			else
				right = TitanUtils_GetHighlightText(Plugin.Left(row.entry.readyAt - now))
					.. "  "
					.. TitanUtils_GetNormalText(date(L.READY_AT, row.entry.readyAt))
			end
			lines[#lines + 1] = "  "
				.. iconText(row.entry.icon)
				.. TitanUtils_GetHighlightText(nameOf(row))
				.. "\t"
				.. right
			lines[#lines + 1] = reagentLine(row)
		end
	end
	if recipeToOpen() then
		lines[#lines + 1] = TitanUtils_GetGreenText(L.HINT_OPEN)
	end
	lines[#lines + 1] = TitanUtils_GetGreenText(L.HINT_MENU)
	return table.concat(lines, "\n")
end

function Plugin.Refresh()
	if not registered() then
		return
	end
	Titan_G.plugins.UpdateButton(Plugin.ID)
	Titan_G.plugins.UpdateTooltip(Plugin.button)
end

local function checkbox(root, label, option)
	return Titan_Menu.AddSelectorGeneric(root, label, function()
		return Plugin.Option(option) and true or false
	end, function()
		Plugin.SetOption(option, not Plugin.Option(option))
	end)
end

local HEADS_UP = { { L.MENU_HEADS_UP_OFF, 0 }, { L.MENU_HEADS_UP_15, 900 }, { L.MENU_HEADS_UP_60, 3600 } }

local function menu(_, root)
	checkbox(root, L.MENU_CHAT, "chat")
	checkbox(root, L.MENU_SOUND, "sound")
	checkbox(root, L.MENU_FLASH, "flash")
	checkbox(root, L.MENU_LOGIN, "login")
	local headsUp = Titan_Menu.AddButton(root, L.MENU_HEADS_UP)
	for _, choice in ipairs(HEADS_UP) do
		headsUp:CreateRadio(choice[1], function()
			return Plugin.Option("headsUp") == choice[2]
		end, function()
			Plugin.SetOption("headsUp", choice[2])
		end)
	end
	checkbox(root, L.MENU_ONLY_ME, "onlyMe")
	local show = Titan_Menu.AddButton(root, L.MENU_SHOW)
	for _, cd in ipairs(ns.Cooldowns) do
		show:CreateCheckbox(Plugin.CooldownName(cd), function()
			return Plugin.Visible(cd)
		end, function()
			TitanCraftingCooldownsDB.show[cd.key] = not Plugin.Visible(cd)
			Plugin.Refresh()
		end)
	end
	local chars = {}
	for key, char in pairs(TitanCraftingCooldownsDB.chars) do
		chars[#chars + 1] = { key = key, name = char.name or key }
	end
	if #chars > 0 then
		table.sort(chars, function(a, b)
			return a.name < b.name
		end)
		-- A forgotten character comes back, with what it still knows, the next time it logs in.
		local forget = Titan_Menu.AddButton(root, L.MENU_FORGET)
		for _, char in ipairs(chars) do
			forget:CreateButton(char.name, function()
				TitanCraftingCooldownsDB.chars[char.key] = nil
				Plugin.Refresh()
			end)
		end
	end
end

-- Titan's template queues the frame for registration when it is made; Titan reads the registry at
-- PLAYER_ENTERING_WORLD.
local button = CreateFrame("Button", "TitanPanel" .. Plugin.ID .. "Button", UIParent, "TitanPanelComboTemplate")
button.registry = {
	id = Plugin.ID,
	category = "Profession",
	version = GetMetadata and GetMetadata(addonName, "Version") or "",
	menuText = L.NAME,
	buttonTextFunction = Plugin.ButtonText,
	tooltipTitle = L.TITLE,
	tooltipTextFunction = Plugin.TooltipText,
	menuContextFunction = menu,
	icon = ICON,
	iconWidth = 16,
	controlVariables = {
		ShowIcon = true,
		ShowLabelText = true,
		ShowColoredText = true,
		DisplayOnRightSide = true,
	},
	savedVariables = {
		ShowIcon = true,
		ShowLabelText = false,
		ShowColoredText = true,
		DisplayOnRightSide = false,
	},
}
button:SetScript("OnClick", function(self, mouse)
	if mouse == "LeftButton" then
		Plugin.OpenRecipe()
	else
		Titan_G.plugins.OnClick(self, mouse)
	end
end)
Plugin.button = button

-- The first time it runs, the plugin goes on the first shown bar. After that it stays wherever it is put, hidden
-- included.
function Plugin.PlaceOnce()
	if TitanCraftingCooldownsDB.placed or not (Titan_G and Titan_G.plugins and TitanPanelSettings) then
		return
	end
	if not registered() then
		return
	end
	TitanCraftingCooldownsDB.placed = true
	for _, id in ipairs(TitanPanelSettings.Buttons or {}) do
		if id == Plugin.ID then
			return
		end
	end
	local bar = Titan_G.plugins.PickBar and Titan_G.plugins.PickBar()
	if bar then
		Titan_G.plugins.AddOnBar(bar, Plugin.ID)
	end
end
