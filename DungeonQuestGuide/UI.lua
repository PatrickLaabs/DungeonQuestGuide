-- Fenster (Gamepad-tauglich) und kleiner Tracker

local ADDON, ns = ...
local isDE = ns.isDE

local T = function(de, en) return isDE and de or en end

local ICON = {
	available = "|TInterface\\GossipFrame\\AvailableQuestIcon:14|t",
	active    = "|TInterface\\GossipFrame\\ActiveQuestIcon:14|t",
	prereq    = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t",
	level     = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t",
	done      = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t",
	ignored   = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t",
}
ns.STATUS_ICON = ICON
local COLOR = {
	available = "|cffffd100", active = "|cff40ff40", prereq = "|cffff9933",
	level = "|cff9d9d9d", done = "|cff808080", ignored = "|cff808080",
}

local W, ROWH, ROWS, PAD = 480, 38, 8, 12

------------------------------------------------------------------------
-- Zeilen-Texte
------------------------------------------------------------------------

local function LevelText(q)
	if q.req and q.req > 0 and q.req ~= q.lvl then
		return string.format(" |cff9d9d9d[%d, ab %d]|r", q.lvl, q.req)
	end
	return string.format(" |cff9d9d9d[%d]|r", q.lvl)
end

-- Zeile 2: was ist jetzt zu tun?
local StepTextMain
local function StepText(e)
	local t = StepTextMain(e)
	local extra = e.steps and #e.steps - 1 or 0
	if extra > 0 and not e.ignored then
		t = t .. string.format(T(" |cff9d9d9d(+%d weitere)|r", " |cff9d9d9d(+%d more)|r"), extra)
	end
	return t
end

function StepTextMain(e)
	local step, st = e.step, e.stepState
	local q = ns.Quests[step]
	if e.ignored then return T("Abgehakt – X zum Zurückholen", "Checked off – X to restore") end
	if st == "active" then
		local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(step)
		local prefix = step ~= e.id and (T("Vorquest im Log: ", "Prerequisite in log: ") .. ns.QuestName(step) .. " – ") or ""
		if complete then
			return prefix .. T("Fertig, abgeben: ", "Complete, turn in: ") .. ns.PlaceText(ns.FinishOf(step))
		end
		if step == e.id then return T("Im Questlog – ab in den Dungeon", "In quest log – head to the dungeon") end
		return prefix .. T("Abgabe: ", "Turn in: ") .. ns.PlaceText(ns.FinishOf(step))
	end
	local where = ns.PlaceText(ns.StartOf(step))
	if step ~= e.id then
		local lv = st == "level" and string.format(T(" (ab Stufe %d)", " (level %d)"), q.req) or ""
		return T("Vorquest", "Prerequisite") .. lv .. ": " .. ns.QuestName(step) .. " – " .. where
	end
	if st == "level" then
		return string.format(T("Ab Stufe %d: ", "From level %d: "), q.req) .. where
	end
	return T("Annehmen: ", "Pick up: ") .. where
end

local function RowTitle(e)
	local key = e.ignored and "ignored" or e.stepState
	local q = ns.Quests[e.id]
	local where = ""
	if ns.current == 0 and e.dg then where = " |cff66ccff" .. ns.DungeonName(e.dg) .. "|r" end
	return ICON[key] .. " " .. COLOR[key] .. ns.QuestName(e.id) .. "|r" .. LevelText(q) .. where
end

------------------------------------------------------------------------
-- Hauptfenster
------------------------------------------------------------------------

local frame = CreateFrame("Frame", "DungeonQuestGuideFrame", UIParent, "BackdropTemplate")
frame:SetFrameStrata("DIALOG")
frame:SetSize(W, PAD * 2 + 56 + ROWS * ROWH + 170)
frame:SetPoint("CENTER")
frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
frame:SetBackdropColor(0.05, 0.05, 0.08, 0.94)
frame:SetBackdropBorderColor(0.4, 0.8, 1, 0.8)
frame:EnableMouse(true)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local p, _, rp, x, y = self:GetPoint()
	ns.db.pos.window = { p, rp, x, y }
end)
frame:Hide()
tinsert(UISpecialFrames, "DungeonQuestGuideFrame")

frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
frame.title:SetPoint("TOPLEFT", PAD, -PAD)
frame.title:SetText(T("Dungeon-Quests", "Dungeon quests"))

frame.counts = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
frame.counts:SetPoint("TOPRIGHT", -PAD - 22, -PAD - 3)

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", 2, 2)

-- Dungeon-Auswahl: « Name (Stufen) »
local prevBtn = CreateFrame("Button", nil, frame)
prevBtn:SetSize(24, 24)
prevBtn:SetPoint("TOPLEFT", PAD - 4, -PAD - 24)
prevBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
prevBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
local nextBtn = CreateFrame("Button", nil, frame)
nextBtn:SetSize(24, 24)
nextBtn:SetPoint("TOPRIGHT", -PAD + 4, -PAD - 24)
nextBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
nextBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
local routeBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
routeBtn:SetSize(120, 20)
routeBtn:SetPoint("BOTTOMRIGHT", -PAD, PAD + 72)
routeBtn:SetScript("OnClick", function() ns.RouteToggle(ns.current) ns.RefreshUI() end)
frame.routeBtn = routeBtn
frame.dungeon = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
frame.dungeon:SetPoint("TOP", 0, -PAD - 28)

local rows = {}
local state = { sel = 1, offset = 0 }
local list = {}

local function RowClicked(i, button)
	local idx = state.offset + i
	local e = list[idx]
	if not e then return end
	state.sel = idx
	if button == "RightButton" then
		ns.ToggleIgnore(e)
	else
		ns.WaypointForEntry(e)
	end
	ns.RefreshUI()
end

for i = 1, ROWS do
	local r = CreateFrame("Button", nil, frame)
	r:SetSize(W - PAD * 2, ROWH - 2)
	r:SetPoint("TOPLEFT", PAD, -PAD - 56 - (i - 1) * ROWH)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints()
	r.bg:SetColorTexture(0.4, 0.8, 1, 0.18)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetColorTexture(1, 1, 1, 0.06)
	r.l1 = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	r.l1:SetPoint("TOPLEFT", 4, -3)
	r.l1:SetPoint("RIGHT", -4, 0)
	r.l1:SetJustifyH("LEFT")
	r.l1:SetWordWrap(false)
	r.l2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.l2:SetPoint("TOPLEFT", 22, -20)
	r.l2:SetPoint("RIGHT", -4, 0)
	r.l2:SetJustifyH("LEFT")
	r.l2:SetWordWrap(false)
	r:SetScript("OnClick", function(_, button) RowClicked(i, button) end)
	rows[i] = r
end

frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
frame.empty:SetPoint("TOP", 0, -PAD - 90)

-- Detailbereich: Questreihe der ausgewählten Quest
frame.chain = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
frame.chain:SetPoint("TOPLEFT", PAD, -PAD - 60 - ROWS * ROWH)
frame.chain:SetPoint("RIGHT", -PAD, 0)
frame.chain:SetJustifyH("LEFT")
frame.chain:SetJustifyV("TOP")
frame.chain:SetHeight(64)

frame.legend = ns.CreateLegend(frame, W - PAD * 2)
frame.legend:SetPoint("BOTTOMLEFT", PAD, PAD)

frame:EnableMouseWheel(true)
frame:SetScript("OnMouseWheel", function(_, delta)
	state.offset = math.max(0, math.min(state.offset - delta, math.max(0, #list - ROWS)))
	ns.RefreshUI()
end)

------------------------------------------------------------------------
-- Logik des Fensters
------------------------------------------------------------------------

function ns.ToggleIgnore(e)
	ns.db.ignored[e.id] = not ns.db.ignored[e.id] or nil
	ns.Invalidate()
end

local function FilteredList(aid)
	local out = {}
	for _, e in ipairs(ns.Entries(aid)) do
		local open = not e.ignored and (e.stepState == "available" or e.stepState == "active")
		if not ns.db.onlyOpen or open then out[#out + 1] = e end
	end
	return out
end

local function ChainText(e)
	if not e then return "" end
	local chain = ns.Chain(e.id)
	local q = ns.Quests[e.id]
	local head = string.format(T("Stufe %d (annehmbar ab %d)", "Level %d (available from %d)"), q.lvl, q.req)
	if q.rep then head = head .. T(" · wiederholbar", " · repeatable") end
	if q.skill then head = head .. T(" · braucht Beruf", " · needs profession") end
	if #chain <= 1 then
		return head .. "\n" .. T("Keine Vorquests. Abgabe: ", "No prerequisites. Turn in: ") .. ns.PlaceText(ns.FinishOf(e.id))
	end
	local parts = {}
	local first = math.max(1, #chain - 5)
	if first > 1 then parts[1] = "..." end
	for i = first, #chain do
		local id = chain[i]
		local st = ns.Status(id)
		local key = (st == "done" or st == "hidden") and "done" or st
		parts[#parts + 1] = (ICON[key] or "") .. (COLOR[key] or "") .. ns.QuestName(id) .. "|r"
	end
	return head .. "\n" .. T("Questreihe: ", "Quest chain: ") .. table.concat(parts, " > ")
end

local function UpdateWindow()
	if not frame:IsShown() then return end
	local aid = ns.current
	local d = ns.Dungeons[aid]
	local pin = (ns.db.pinned == aid) and " |cff66ccff[" .. T("angepinnt", "pinned") .. "]|r" or ""
	local routing = ns.route.aid == aid
	if routing then pin = " |cff40ff40[" .. T("Route läuft", "route active") .. "]|r" end
	frame.routeBtn:SetText(routing and T("Route beenden", "Stop route") or T("Route starten", "Start route"))
	if d.all then
		frame.dungeon:SetText(ns.DungeonName(aid) .. pin)
	else
		frame.dungeon:SetText(string.format("%s |cff9d9d9d(%d–%d)|r%s", ns.DungeonName(aid), d.lo, d.hi, pin))
	end
	local pick, active = ns.Counts(aid)
	frame.counts:SetText(string.format(T("%d abholbar · %d im Log · %s", "%d to pick up · %d in log · %s"),
		pick, active, ns.db.onlyOpen and T("nur offene", "open only") or T("alle", "all")))

	list = FilteredList(aid)
	if state.sel > #list then state.sel = math.max(1, #list) end
	if state.sel < state.offset + 1 then state.offset = state.sel - 1 end
	if state.sel > state.offset + ROWS then state.offset = state.sel - ROWS end
	state.offset = math.max(0, math.min(state.offset, math.max(0, #list - ROWS)))

	for i = 1, ROWS do
		local r = rows[i]
		local e = list[state.offset + i]
		if e then
			r.l1:SetText(RowTitle(e))
			r.l2:SetText(StepText(e))
			r.bg:SetShown(state.offset + i == state.sel)
			r:Show()
		else
			r:Hide()
		end
	end
	if #list == 0 then
		frame.empty:SetText(ns.db.onlyOpen
			and T("Hier ist gerade nichts abzuholen.\nSteuerkreuz links/rechts zeigt alle Quests.", "Nothing to pick up right now.\nD-pad left/right shows all quests.")
			or T("Keine offenen Quests für diesen Dungeon.", "No open quests for this dungeon."))
		frame.empty:Show()
	else
		frame.empty:Hide()
	end
	frame.chain:SetText(ChainText(list[state.sel]))
end

local function SwitchDungeon(dir)
	local order = ns.DungeonOrder
	local idx = 1
	for i, aid in ipairs(order) do if aid == ns.current then idx = i end end
	idx = ((idx - 1 + dir) % #order) + 1
	ns.current = order[idx]
	state.sel, state.offset = 1, 0
	UpdateWindow()
end
prevBtn:SetScript("OnClick", function() SwitchDungeon(-1) end)
nextBtn:SetScript("OnClick", function() SwitchDungeon(1) end)

local function TogglePin()
	if ns.db.pinned == ns.current then
		ns.db.pinned = nil
	else
		ns.db.pinned = ns.current
		ns.db.tracker = true
	end
	ns.Invalidate()
end

------------------------------------------------------------------------
-- Gamepad: unsichtbarer Button, auf den Override-Bindings klicken
-- (gleiches Prinzip wie in PadPower)
------------------------------------------------------------------------

local nav = CreateFrame("Button", "DungeonQuestGuideNav", UIParent)
nav:RegisterForClicks("AnyDown")

local NAV_KEYS = {
	PADDUP = "Up", PADDDOWN = "Down", PADDLEFT = "Filter", PADDRIGHT = "Filter",
	PAD1 = "Waypoint", PAD2 = "Close", PAD3 = "Ignore", PAD4 = "Pin",
	PADLSHOULDER = "Prev", PADRSHOULDER = "Next", PADFORWARD = "Route", R = "Route",
	PADLTRIGGER = "Narrow", PADRTRIGGER = "Widen", PAGEDOWN = "Narrow", PAGEUP = "Widen",
	UP = "Up", DOWN = "Down", LEFT = "Prev", RIGHT = "Next",
	ENTER = "Waypoint", SPACE = "Ignore", BACKSPACE = "Close", TAB = "Filter",
}

local function CloseWindow()
	frame:Hide()
end

local function OpenWindow()
	if InCombatLockdown() then
		UIErrorsFrame:AddMessage(T("DungeonQuestGuide: nur außerhalb des Kampfes", "DungeonQuestGuide: not in combat"), 1, 0.3, 0.3)
		return
	end
	ns.current = ns.current or ns.SuggestDungeon()
	ClearOverrideBindings(nav)
	for key, action in pairs(NAV_KEYS) do
		SetOverrideBindingClick(nav, true, key, "DungeonQuestGuideNav", action)
	end
	frame:Show()
	UpdateWindow()
end

function ns.ToggleWindow()
	if frame:IsShown() then CloseWindow() else OpenWindow() end
end

frame:SetScript("OnHide", function()
	if not InCombatLockdown() then ClearOverrideBindings(nav) end
end)

function ns.OnCombat()
	if frame:IsShown() then CloseWindow() end
end

nav:SetScript("OnClick", function(_, action)
	if not frame:IsShown() then return end
	if action == "Up" or action == "Down" then
		if #list > 0 then
			state.sel = state.sel + (action == "Up" and -1 or 1)
			if state.sel < 1 then state.sel = #list end
			if state.sel > #list then state.sel = 1 end
		end
		UpdateWindow()
	elseif action == "Prev" or action == "Next" then
		SwitchDungeon(action == "Prev" and -1 or 1)
	elseif action == "Filter" then
		ns.db.onlyOpen = not ns.db.onlyOpen
		state.sel, state.offset = 1, 0
		UpdateWindow()
	elseif action == "Waypoint" then
		if list[state.sel] then ns.WaypointForEntry(list[state.sel]) end
	elseif action == "Ignore" then
		if list[state.sel] then ns.ToggleIgnore(list[state.sel]) end
	elseif action == "Pin" then
		TogglePin()
	elseif action == "Narrow" or action == "Widen" then
		local dlt = action == "Widen" and 1 or -1
		ns.db.levelBelow = math.max(0, math.min(10, ns.db.levelBelow + dlt))
		ns.db.levelAbove = math.max(0, math.min(10, ns.db.levelAbove + dlt))
		ns.Invalidate()
	elseif action == "Route" then
		ns.RouteToggle(ns.current)
		UpdateWindow()
	elseif action == "Close" then
		CloseWindow()
	end
	PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
end)

-- Buttons für Tastenbelegung (Spielmenü → Tastenbelegung → AddOns)
local toggleBtn = CreateFrame("Button", "DungeonQuestGuideToggle", UIParent)
toggleBtn:RegisterForClicks("AnyDown")
toggleBtn:SetScript("OnClick", function() ns.ToggleWindow() end)
local nextStepBtn = CreateFrame("Button", "DungeonQuestGuideNext", UIParent)
nextStepBtn:RegisterForClicks("AnyDown")
nextStepBtn:SetScript("OnClick", function() ns.WaypointNearest() end)

------------------------------------------------------------------------
-- Tracker
------------------------------------------------------------------------

local TROWS = 6
local tracker = CreateFrame("Frame", "DungeonQuestGuideTracker", UIParent, "BackdropTemplate")
tracker:SetSize(260, 22 + TROWS * 16 + 6)
tracker:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
tracker:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
tracker:SetBackdropColor(0, 0, 0, 0.35)
tracker:SetMovable(true)
tracker:SetClampedToScreen(true)
tracker:EnableMouse(true)
tracker:RegisterForDrag("LeftButton")
tracker:SetScript("OnDragStart", tracker.StartMoving)
tracker:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local p, _, rp, x, y = self:GetPoint()
	ns.db.pos.tracker = { p, rp, x, y }
end)
tracker:Hide()

tracker.head = CreateFrame("Button", nil, tracker)
tracker.head:SetPoint("TOPLEFT", 6, -4)
tracker.head:SetPoint("TOPRIGHT", -6, -4)
tracker.head:SetHeight(16)
tracker.head:RegisterForClicks("LeftButtonUp")
tracker.head:RegisterForDrag("LeftButton")
tracker.head:SetScript("OnDragStart", function() tracker:StartMoving() end)
tracker.head:SetScript("OnDragStop", function() tracker:GetScript("OnDragStop")(tracker) end)
tracker.head:SetScript("OnClick", function()
	ns.current = ns.db.pinned
	ns.ToggleWindow()
end)
tracker.head.text = tracker.head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
tracker.head.text:SetAllPoints()
tracker.head.text:SetJustifyH("LEFT")

local trows = {}
for i = 1, TROWS do
	local b = CreateFrame("Button", nil, tracker)
	b:SetHeight(16)
	b:SetPoint("TOPLEFT", 8, -22 - (i - 1) * 16)
	b:SetPoint("RIGHT", -6, 0)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetAllPoints()
	b.text:SetJustifyH("LEFT")
	b.text:SetWordWrap(false)
	b:SetScript("OnClick", function(self)
		if self.stop then
			ns.SetWaypoint(self.stop.m, self.stop.x, self.stop.y, self.stop.name)
		elseif self.entry then
			ns.WaypointForEntry(self.entry)
		end
	end)
	trows[i] = b
end

local function TrackerLine(e)
	local st = e.stepState
	local step = e.step
	if st == "active" then
		local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(step)
		if complete then
			local f = ns.FinishOf(step)
			return ICON.active .. " " .. ns.QuestName(step) .. " |cff9d9d9d– " .. T("abgeben", "turn in")
				.. (f and f.m and (", " .. ns.MapName(f.m)) or "") .. "|r"
		end
		return ICON.active .. " " .. ns.QuestName(step)
	end
	local r = ns.StartOf(step)
	local where = r and (r.m and ns.MapName(r.m) or r.dg and T("im Dungeon", "in dungeon") or r.kind == "item" and T("Gegenstand", "item")) or "?"
	return (ICON[st] or "") .. " " .. ns.QuestName(step) .. " |cff9d9d9d– " .. where .. "|r"
end

local function UpdateRouteTracker()
	local r = ns.route
	tracker.head.text:SetText("|cff40ff40" .. T("Route: ", "Route: ") .. "|r" .. ns.DungeonName(r.aid))
	local n = 0
	for i, s in ipairs(r.stops) do
		if n >= TROWS then break end
		n = n + 1
		local color = i == 1 and "|cffffd100" or "|cffcccccc"
		trows[n].entry = nil
		trows[n].stop = s
		trows[n].text:SetText(string.format("%s%d. %s|r", color, i, ns.StopText(s, true)))
		trows[n]:Show()
	end
	for i = n + 1, TROWS do trows[i].entry, trows[i].stop = nil, nil trows[i]:Hide() end
	if n == 0 then
		n = 1
		trows[1].text:SetText("|cff9d9d9d" .. T("Keine Stationen", "No stops") .. "|r")
		trows[1]:Show()
	end
	tracker:SetHeight(22 + n * 16 + 6)
	tracker:Show()
end

local function UpdateTracker()
	if ns.route.aid then return UpdateRouteTracker() end
	for i = 1, TROWS do trows[i].stop = nil end
	local aid = ns.db.pinned
	if not ns.db.tracker or not aid or not ns.Dungeons[aid] then tracker:Hide() return end
	-- (aid 0 = alle Dungeons deiner Stufe)
	tracker.head.text:SetText(ns.DungeonName(aid))
	local n = 0
	local seen = {}
	for _, e in ipairs(ns.Entries(aid)) do
		if n >= TROWS then break end
		if not e.ignored and (e.stepState == "available" or e.stepState == "active") and not seen[e.step] then
			seen[e.step] = true
			n = n + 1
			trows[n].entry = e
			trows[n].text:SetText(TrackerLine(e))
			trows[n]:Show()
		end
	end
	for i = n + 1, TROWS do trows[i].entry = nil trows[i]:Hide() end
	if n == 0 then
		n = 1
		trows[1].text:SetText("|cff9d9d9d" .. T("Alles abgeholt – ab in den Dungeon!", "All picked up – go!") .. "|r")
		trows[1]:Show()
	end
	tracker:SetHeight(22 + n * 16 + 6)
	tracker:Show()
end

------------------------------------------------------------------------

function ns.RefreshUI()
	UpdateWindow()
	UpdateTracker()
end

function ns.InitUI()
	local p = ns.db.pos.window
	if p then frame:ClearAllPoints() frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end
	p = ns.db.pos.tracker
	if p then tracker:ClearAllPoints() tracker:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end
	frame:SetScale(ns.db.scale or 1)
end
