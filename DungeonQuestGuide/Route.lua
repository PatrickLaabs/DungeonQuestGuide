-- Route: führt nacheinander durch alle Abholungen, die Questziele von Quests
-- im Log und fällige Abgaben von Vorquests eines Dungeons und endet am Dungeon-Eingang. Die Reihenfolge wird
-- nach jeder angenommenen/abgegebenen Quest neu berechnet, so dass sich
-- Questreihen automatisch fortsetzen.

local ADDON, ns = ...
local isDE = ns.isDE
local T = function(de, en) return isDE and de or en end

local route = {
	aid = nil,       -- Dungeon (AreaID) der laufenden Route
	stops = {},      -- berechnete Stationen, erste = aktuelles Ziel
	skipped = {},    -- [stopKey] = true (für diese Sitzung übersprungen)
	open = {},       -- Vorquests im Log, deren Ziele noch erledigt werden müssen
	currentKey = nil,
}
ns.route = route

------------------------------------------------------------------------
-- Entfernungen
------------------------------------------------------------------------

local BOAT = 4000      -- Aufschlag (Yards) für Kontinentwechsel
local NOPOS = 3000     -- Ort ohne Weltposition

-- Weltposition einer Kartenposition: continentID, x, y (Yards)
local worldCache = {}
local function World(m, x, y)
	if not (m and x and y) then return nil end
	local key = m .. ":" .. x .. ":" .. y
	local c = worldCache[key]
	if c == nil then
		c = false
		if C_Map.GetWorldPosFromMapPos and CreateVector2D then
			local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x / 100, y / 100))
			if ok and cont and pos then
				local wx, wy = pos:GetXY()
				c = { cont, wx, wy }
			end
		end
		worldCache[key] = c
	end
	return c or nil
end

local function PlayerWorld()
	local m = C_Map.GetBestMapForUnit("player")
	if not m then return nil end
	local pos = C_Map.GetPlayerMapPosition(m, "player")
	if not pos then return nil end
	local x, y = pos:GetXY()
	if not x then return nil end
	return World(m, x * 100, y * 100), m
end

local OPEN_END = { openEnd = true } -- Route ohne festes Ziel

local function Dist(a, b)
	if not a or not b then return NOPOS end
	if a.openEnd or b.openEnd then return 0 end
	if a.w and b.w then
		if a.w[1] ~= b.w[1] then return BOAT end
		local dx, dy = a.w[2] - b.w[2], a.w[3] - b.w[3]
		return math.sqrt(dx * dx + dy * dy)
	end
	if a.m and a.m == b.m then return 500 end
	return NOPOS
end

------------------------------------------------------------------------
-- Stationen sammeln
------------------------------------------------------------------------

local function AddStop(stops, byKey, kind, r, qid)
	if not r or not r.m then return false end
	local key = (r.kind or "?") .. r.id .. ":" .. kind
	local s = byKey[key]
	if not s then
		s = { key = key, kind = kind, name = r.name, m = r.m, x = r.x, y = r.y, quests = {} }
		s.w = World(r.m, r.x, r.y)
		byKey[key] = s
		stops[#stops + 1] = s
	end
	for _, q in ipairs(s.quests) do if q == qid then return true end end
	s.quests[#s.quests + 1] = qid
	return true
end

-- Ziel-Station: nächstgelegener Fundort (bevorzugt aktuelle Karte)
local function AddObjectiveStop(stops, byKey, obj, qid, near)
	if byKey[obj.key] or route.skipped[obj.key] then return true end
	local best, bestD
	for _, sp in ipairs(obj.spots) do
		local cand = { m = sp[1], x = sp[2], y = sp[3], w = World(sp[1], sp[2], sp[3]) }
		local d = Dist(near, cand)
		if not bestD or d < bestD then best, bestD = cand, d end
	end
	if not best then return false end
	local s = { key = obj.key, kind = "objective", name = obj.name, m = best.m, x = best.x, y = best.y,
		w = best.w, quests = { qid } }
	byKey[obj.key] = s
	stops[#stops + 1] = s
	return true
end

local function Collect(aid, near)
	local stops, byKey, open, inside = {}, {}, {}, {}
	local seen = {}
	local function objectives(qid)
		local any = false
		for _, obj in ipairs(ns.OpenObjectives(qid)) do
			if AddObjectiveStop(stops, byKey, obj, qid, near) then any = true end
		end
		return any
	end
	for _, e in ipairs(ns.Entries(aid)) do
		if not e.ignored then
			for _, x in ipairs(e.steps or { { e.step, e.stepState } }) do
				local step, st = x[1], x[2]
				if not seen[step] then
					seen[step] = true
					if st == "available" then
						local r = ns.StartOf(step)
						if r and r.dg then
							inside[#inside + 1] = step
						elseif not AddStop(stops, byKey, "pickup", r, step) then
							open[#open + 1] = step
						end
					elseif st == "active" then
						local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(step)
						if complete then
							-- fertige Dungeon-Quests gibst du nach dem Dungeon ab, Vorquests sofort
							if step ~= e.id and not AddStop(stops, byKey, "turnin", ns.FinishOf(step), step) then
								open[#open + 1] = step
							end
						elseif not objectives(step) and step ~= e.id then
							open[#open + 1] = step
						end
					end
				end
			end
		end
	end
	for i = #stops, 1, -1 do
		if route.skipped[stops[i].key] then table.remove(stops, i) end
	end
	return stops, open, inside
end

------------------------------------------------------------------------
-- Reihenfolge: offener Pfad vom Spieler zum Dungeon-Eingang
-- (nächster Nachbar, danach 2-opt)
------------------------------------------------------------------------

local function PathLength(start, list, goal)
	local total, prev = 0, start
	for _, s in ipairs(list) do
		total = total + Dist(prev, s)
		prev = s
	end
	return total + Dist(prev, goal)
end

local function Optimize(start, stops, goal)
	local rest, ordered = {}, {}
	for _, s in ipairs(stops) do rest[#rest + 1] = s end
	local cur = start
	while #rest > 0 do
		local bi, bd = 1, math.huge
		for i, s in ipairs(rest) do
			local d = Dist(cur, s)
			if d < bd then bi, bd = i, d end
		end
		cur = table.remove(rest, bi)
		ordered[#ordered + 1] = cur
	end
	-- 2-opt: Teilstücke umdrehen, solange es kürzer wird
	local n = #ordered
	local improved, guard = true, 0
	while improved and guard < 50 do
		improved, guard = false, guard + 1
		for i = 1, n - 1 do
			for k = i + 1, n do
				local a = i == 1 and start or ordered[i - 1]
				local b, c = ordered[i], ordered[k]
				local d = k == n and goal or ordered[k + 1]
				local before = Dist(a, b) + Dist(c, d)
				local after = Dist(a, c) + Dist(b, d)
				if after + 0.5 < before then
					local lo, hi = i, k
					while lo < hi do
						ordered[lo], ordered[hi] = ordered[hi], ordered[lo]
						lo, hi = lo + 1, hi - 1
					end
					improved = true
				end
			end
		end
	end
	return ordered
end

local function Entrance(aid)
	local d = ns.Dungeons[aid]
	local here = C_Map.GetBestMapForUnit("player")
	local best
	for _, e in ipairs(d and d.ent or {}) do
		if e[1] == here then best = e break end
		best = best or e
	end
	if not best then return nil end
	return { key = "dungeon:" .. aid, kind = "dungeon", name = T("Eingang ", "Entrance ") .. ns.DungeonName(aid),
		m = best[1], x = best[2], y = best[3], w = World(best[1], best[2], best[3]), quests = {} }
end

------------------------------------------------------------------------
-- Führen
------------------------------------------------------------------------

function ns.StopText(s, short)
	if s.kind == "dungeon" then
		return s.name .. (short and "" or (" – " .. ns.MapName(s.m)))
	end
	local names = {}
	for _, q in ipairs(s.quests) do names[#names + 1] = ns.QuestName(q) end
	if s.kind == "objective" then
		local q = s.quests[1]
		if short then return string.format("%s – %s (%s)", s.name, ns.MapName(s.m), ns.QuestName(q)) end
		return string.format("%s – %s (%.0f, %.0f) " .. T("für", "for") .. " %s", s.name, ns.MapName(s.m), s.x, s.y, ns.QuestName(q))
	end
	local verb = s.kind == "turnin" and T("Abgeben", "Turn in") or T("Annehmen", "Pick up")
	if short then
		return string.format("%s – %s: %s", s.name, ns.MapName(s.m), table.concat(names, ", "))
	end
	return string.format("%s bei %s – %s (%.0f, %.0f): %s", verb, s.name, ns.MapName(s.m), s.x, s.y,
		table.concat(names, ", "))
end

local function Guide(force)
	local s = route.stops[1]
	if not s then
		if route.aid == 0 then
			ns.Print(T("Alle Dungeon-Quests deines Stufenbereichs sind eingesammelt.",
				"All dungeon quests in your level range are collected."))
			if #route.open > 0 then
				local t = {}
				for _, q in ipairs(route.open) do t[#t + 1] = ns.QuestName(q) end
				ns.Print(T("Ohne Ortsangabe noch offen: ", "Still open, no location: ") .. table.concat(t, ", "))
			end
			ns.RouteStop(true)
		end
		return
	end
	if not force and s.key == route.currentKey then return end
	route.currentKey = s.key
	ns.SetWaypoint(s.m, s.x, s.y, s.name)
	local total = #route.stops
	ns.Print(string.format(T("Route %s – Station 1/%d: %s", "Route %s – stop 1/%d: %s"),
		ns.DungeonName(route.aid), total, ns.StopText(s)))
	if s.kind == "dungeon" then
		if #route.open > 0 then
			ns.Print(T("Noch offen (Ziele erledigen): ", "Still open (do objectives): ")
				.. table.concat((function()
					local t = {}
					for _, q in ipairs(route.open) do t[#t + 1] = ns.QuestName(q) end
					return t
				end)(), ", "))
		end
		if #route.inside > 0 then
			local t = {}
			for _, q in ipairs(route.inside) do t[#t + 1] = ns.QuestName(q) end
			ns.Print(T("Im Dungeon annehmen: ", "Pick up inside: ") .. table.concat(t, ", "))
		end
	end
end

-- Neu berechnen (nach jeder Quest-Änderung aus Core aufgerufen)
function ns.RouteUpdate(force)
	if not route.aid then return end
	local pw, pm = PlayerWorld()
	local start = { w = pw, m = pm }
	local stops, open, inside = Collect(route.aid, start)
	local goal = Entrance(route.aid)
	route.stops = Optimize(start, stops, goal or OPEN_END)
	route.open, route.inside = open, inside
	if goal then route.stops[#route.stops + 1] = goal end
	Guide(force)
end

function ns.RouteStart(aid)
	aid = aid or ns.current or ns.db.pinned or ns.SuggestDungeon()
	if not aid then return end
	route.aid = aid
	route.currentKey = nil
	wipe(route.skipped)
	ns.db.route = aid
	ns.db.pinned = aid
	ns.db.tracker = true
	ns.RouteUpdate(true)
	if ns.RefreshUI then ns.RefreshUI() end
end

function ns.RouteStop(silent)
	if not route.aid then return end
	route.aid, route.stops, route.currentKey = nil, {}, nil
	ns.db.route = nil
	if C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
	if ns.ClearArrow then ns.ClearArrow() end
	if not silent then ns.Print(T("Route beendet.", "Route stopped.")) end
	if ns.RefreshUI then ns.RefreshUI() end
end

function ns.RouteToggle(aid)
	if route.aid and (not aid or aid == route.aid) then ns.RouteStop() else ns.RouteStart(aid) end
end

function ns.RouteSkip()
	local s = route.stops[1]
	if not s then return end
	if s.kind == "dungeon" then
		ns.Print(T("Ziel erreicht – viel Spaß im Dungeon!", "Destination reached – have fun!"))
		ns.RouteStop(true)
		return
	end
	route.skipped[s.key] = true
	ns.RouteUpdate(true)
	if ns.RefreshUI then ns.RefreshUI() end
end

-- Ziel automatisch abhaken: am Dungeon-Eingang angekommen bzw. eingetreten
local tick = 0
C_Timer.NewTicker(1, function()
	if not route.aid then return end
	local inInstance = IsInInstance()
	if inInstance then
		local s = route.stops[1]
		if s and s.kind == "dungeon" then
			ns.Print(T("Route abgeschlossen. Viel Spaß im Dungeon!", "Route finished. Have fun!"))
			ns.RouteStop(true)
		end
		return
	end
	-- alle 10 s neu sortieren, falls du anders gelaufen bist als geplant
	tick = tick + 1
	if tick % 10 == 0 and not InCombatLockdown() then
		local before = route.stops[1] and route.stops[1].key
		ns.RouteUpdate()
		if route.stops[1] and route.stops[1].key ~= before and ns.RefreshUI then ns.RefreshUI() end
	end
end)

-- Buttons für Tastenbelegung
local b = CreateFrame("Button", "DungeonQuestGuideRoute", UIParent)
b:RegisterForClicks("AnyDown")
b:SetScript("OnClick", function() ns.RouteToggle() end)
local s = CreateFrame("Button", "DungeonQuestGuideSkip", UIParent)
s:RegisterForClicks("AnyDown")
s:SetScript("OnClick", function() ns.RouteSkip() end)

_G["BINDING_NAME_CLICK DungeonQuestGuideRoute:LeftButton"] =
	T("Route starten/beenden", "Start/stop route")
_G["BINDING_NAME_CLICK DungeonQuestGuideSkip:LeftButton"] =
	T("Route: Station überspringen", "Route: skip stop")
ns.ACTIONS.route = "DungeonQuestGuideRoute"
ns.ACTIONS.skip = "DungeonQuestGuideSkip"

-- Nach dem Login eine gespeicherte Route fortsetzen
function ns.RouteResume()
	if ns.db.route and ns.Dungeons[ns.db.route] then
		route.aid = ns.db.route
		route.currentKey = nil
		C_Timer.After(3, function() ns.RouteUpdate(true) if ns.RefreshUI then ns.RefreshUI() end end)
	end
end
