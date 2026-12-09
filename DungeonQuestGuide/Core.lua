-- DungeonQuestGuide: zeigt für jeden Dungeon, welche Quests du wann und wo
-- abholen musst (Questgeber, Stufe, Vorquests), setzt Wegpunkte und meldet
-- sich, wenn du an einem Questgeber vorbeikommst. Eigenständig, ergänzt
-- z. B. das Addon "DungeonJournal". Quest-Daten: QuestieDB (GPLv3).

local ADDON, ns = ...

local isDE = GetLocale() == "deDE"
ns.isDE = isDE

local band = bit.band

------------------------------------------------------------------------
-- Gespeicherte Einstellungen
------------------------------------------------------------------------

local DEFAULTS = {
	ignored = {},      -- [questID] = true  (abgehakt / ausgeblendet)
	learned = {},      -- ["n"..npcID] = {mapID, x, y} – im Spiel gemessene Positionen
	pinned = nil,      -- Dungeon (AreaID) im Tracker
	onlyOpen = true,   -- Liste: nur offene Einträge
	alerts = true,     -- Hinweis in der Nähe von Questgebern
	alertRange = 40,   -- Meter (Yards)
	tracker = true,
	arrow = true,      -- eigener Navigationspfeil
	levelBelow = 3,    -- Übersicht "Alle Dungeons": Quests ab Stufe (deine − levelBelow)
	levelAbove = 3,    -- … bis Stufe (deine + levelAbove)
	binds = {},
	scale = 1,
	pos = {},
}

local function CopyDefaults(src, dst)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			CopyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

function ns.Print(msg)
	print("|cff66ccffDungeonQuestGuide:|r " .. tostring(msg))
end

------------------------------------------------------------------------
-- Namen und Orte
------------------------------------------------------------------------

function ns.QuestName(id)
	local q = ns.Quests[id]
	if not q then return "#" .. id end
	if isDE and q.de then return q.de end
	if not isDE and not GetLocale():match("^en") and C_QuestLog.GetTitleForQuestID then
		local ok, t = pcall(C_QuestLog.GetTitleForQuestID, id)
		if ok and type(t) == "string" and t ~= "" then return t end
	end
	return q[1]
end

local function EntityName(e)
	if not e then return "?" end
	return (isDE and e[2]) or e[1]
end

-- Stufenbereich der Übersicht "Alle Dungeons für deine Stufe"
function ns.LevelWindow()
	local lvl = ns.player.level or UnitLevel("player") or 1
	local below = ns.db and ns.db.levelBelow or 3
	local above = ns.db and ns.db.levelAbove or 3
	return math.max(1, lvl - below), lvl + above
end

function ns.DungeonName(aid)
	if aid == 0 then
		local lo, hi = ns.LevelWindow()
		return string.format(isDE and "Alle Dungeons (Stufe %d–%d)" or "All dungeons (level %d–%d)", lo, hi)
	end
	if C_Map.GetAreaInfo then
		local ok, n = pcall(C_Map.GetAreaInfo, aid)
		if ok and type(n) == "string" and n ~= "" then return n end
	end
	local d = ns.Dungeons[aid]
	return d and d.en or ("#" .. aid)
end

local mapNames = {}
function ns.MapName(m)
	if not m then return "?" end
	if mapNames[m] == nil then
		local info = C_Map.GetMapInfo(m)
		mapNames[m] = info and info.name or ("Karte " .. m)
	end
	return mapNames[m]
end

-- Ort eines Startpunkts: {kind, id, name, m, x, y, dg}
-- kind = "npc" | "obj" | "item"
local function Locate(kind, id)
	local src = kind == "npc" and ns.NPCs or kind == "obj" and ns.Objects or ns.Items
	local e = src[id]
	local r = { kind = kind, id = id, name = EntityName(e) }
	if kind == "item" then return r end
	local learned = ns.db and ns.db.learned[(kind == "npc" and "n" or "o") .. id]
	local p = learned or (e and e[3])
	if p then
		if p.dg then
			r.dg = p.dg
		else
			r.m, r.x, r.y = p[1], p[2], p[3]
		end
	end
	return r
end

local function PlayerMap()
	return C_Map.GetBestMapForUnit("player")
end

-- Bevorzugt einen Startpunkt auf der aktuellen Karte, sonst den ersten mit Ort
local function PickLocated(kind, list)
	if not list or not list[1] then return nil end
	local here, first = PlayerMap(), nil
	for _, id in ipairs(list) do
		local r = Locate(kind, id)
		if r.m and r.m == here then return r end
		if not first and (r.m or r.dg) then first = r end
	end
	return first or Locate(kind, list[1])
end

-- Wo die Quest angenommen wird
function ns.StartOf(qid)
	local q = ns.Quests[qid]
	if not q then return nil end
	return PickLocated("npc", q.sn) or PickLocated("obj", q.so) or PickLocated("item", q.si)
end

-- Wo die Quest abgegeben wird
function ns.FinishOf(qid)
	local q = ns.Quests[qid]
	if not q then return nil end
	return PickLocated("npc", q.fn) or PickLocated("obj", q.fo)
end

function ns.PlaceText(r)
	if not r then return isDE and "Ort unbekannt" or "unknown location" end
	if r.kind == "item" then
		return (isDE and "Startet durch Gegenstand: " or "Starts from item: ") .. r.name
	end
	if r.dg then
		return r.name .. " – " .. (isDE and "im Dungeon " or "inside ") .. ns.DungeonName(r.dg)
	end
	if r.m then
		return string.format("%s – %s (%.0f, %.0f)", r.name, ns.MapName(r.m), r.x, r.y)
	end
	return r.name .. " – " .. (isDE and "Ort unbekannt" or "unknown location")
end

------------------------------------------------------------------------
-- Questziele (wo Gegner, Gegenstände, Orte für eine Quest zu finden sind)
------------------------------------------------------------------------

local function ObjectiveName(o)
	local kind, id = o[1], o[2]
	if kind == "n" then return EntityName(ns.NPCs[id]) end
	if kind == "o" then return EntityName(ns.Objects[id]) end
	if kind == "i" then return EntityName(ns.Items[id]) end
	return id -- "t": Text
end

local function ObjectiveVerb(kind)
	if kind == "n" then return isDE and "Töten/Ansprechen: " or "Kill/Talk: " end
	if kind == "o" then return isDE and "Benutzen: " or "Use: " end
	if kind == "i" then return isDE and "Besorgen: " or "Collect: " end
	return isDE and "Ort: " or "Location: "
end

-- Ist dieses Ziel laut Questlog schon erfüllt? Abgleich über den Namen im Zieltext.
local function ObjectiveFinished(qid, name, list)
	if not list or not name then return false end
	for _, o in ipairs(list) do
		if type(o.text) == "string" and o.text:find(name, 1, true) then return o.finished and true or false end
	end
	return false
end

-- Offene Ziele einer Quest im Log: Liste von {key, name, spots}
function ns.OpenObjectives(qid)
	local q = ns.Quests[qid]
	local out = {}
	if not q or not q.obj then return out end
	local list = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(qid)
	for i, o in ipairs(q.obj) do
		local spotKey = o[1] == "t" and ("t" .. qid) or (o[1] .. o[2])
		local spots = ns.Spots[spotKey]
		local name = ObjectiveName(o)
		local en = o[1] == "n" and ns.NPCs[o[2]] and ns.NPCs[o[2]][1]
			or o[1] == "i" and ns.Items[o[2]] and ns.Items[o[2]][1]
			or o[1] == "o" and ns.Objects[o[2]] and ns.Objects[o[2]][1] or nil
		local done = ObjectiveFinished(qid, name, list) or (en and ObjectiveFinished(qid, en, list))
		if spots and not done then
			out[#out + 1] = { key = "obj:" .. qid .. ":" .. i, name = ObjectiveVerb(o[1]) .. name, spots = spots }
		end
	end
	return out
end

------------------------------------------------------------------------
-- Quest-Status
------------------------------------------------------------------------

local player = {}
local turnedIn = {} -- in dieser Sitzung abgegeben (Server-Flag kommt verzögert)

local function RefreshPlayer()
	player.level = UnitLevel("player") or 1
	player.faction = UnitFactionGroup("player") == "Horde" and "H" or "A"
	player.race = select(3, UnitRace("player"))
	player.class = select(3, UnitClass("player"))
end
ns.player = player

local function IsDone(id)
	if turnedIn[id] then return true end
	return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false
end
ns.IsDone = IsDone

local function InLog(id)
	return C_QuestLog.GetLogIndexForQuestID(id) ~= nil
end
ns.InLog = InLog

local function Eligible(q)
	if q.fa and q.fa ~= player.faction then return false end
	if q.rm and player.race then
		local ok = false
		for _, r in ipairs(q.rm) do if r == player.race then ok = true break end end
		if not ok then return false end
	end
	if q.cm and player.class and band(q.cm, 2 ^ (player.class - 1)) == 0 then return false end
	return true
end

local function Blocked(q)
	if q.ex then
		for _, x in ipairs(q.ex) do
			if IsDone(x) or InLog(x) then return true end
		end
	end
	return false
end

local function PrereqsMet(q)
	if q.pre then
		for _, p in ipairs(q.pre) do
			if not IsDone(p) then return false end
		end
	end
	if q.pre1 then
		for _, p in ipairs(q.pre1) do
			if IsDone(p) then return true end
		end
		return false
	end
	return true
end

local cache = {}

-- "done" | "active" | "available" | "level" | "prereq" | "hidden"
function ns.Status(id)
	local s = cache[id]
	if s then return s end
	local q = ns.Quests[id]
	if not q then
		s = "hidden"
	elseif IsDone(id) then
		s = "done"
	elseif InLog(id) then
		s = "active"
	elseif not Eligible(q) or Blocked(q) then
		s = "hidden"
	elseif not PrereqsMet(q) then
		s = "prereq"
	elseif player.level < (q.req or 0) then
		s = "level"
	else
		s = "available"
	end
	cache[id] = s
	return s
end
local Status = ns.Status

-- Nächster Schritt, den du für diese Quest erledigen kannst:
-- die Quest selbst oder die früheste noch offene Vorquest.
function ns.NextStep(id, depth)
	depth = depth or 0
	if depth > 20 then return nil end
	local s = Status(id)
	if s == "available" or s == "active" or s == "level" then return id, s end
	if s ~= "prereq" then return nil end
	local q = ns.Quests[id]
	local fallback, fallbackState
	local function try(p)
		if IsDone(p) then return end
		local step, st = ns.NextStep(p, depth + 1)
		if step then
			if st == "available" or st == "active" then return step, st end
			if not fallback then fallback, fallbackState = step, st end
		end
	end
	for _, p in ipairs(q.pre or {}) do
		local step, st = try(p)
		if step then return step, st end
	end
	if q.pre1 then
		for _, p in ipairs(q.pre1) do
			local step, st = try(p)
			if step then return step, st end
		end
	end
	return fallback, fallbackState
end

-- Alle Schritte, die du für diese Quest jetzt erledigen kannst, aus allen
-- Zweigen der Questreihe (bei "eine von mehreren" nur ein Zweig).
-- Liefert Liste von {id, state}.
function ns.NextSteps(id)
	local out, seen = {}, {}
	local function collect(qid, depth, into)
		if seen[qid] or depth > 25 then return end
		seen[qid] = true
		local s = Status(qid)
		if s == "available" or s == "active" or s == "level" then
			into[#into + 1] = { qid, s }
			return
		end
		if s ~= "prereq" then return end
		local q = ns.Quests[qid]
		for _, p in ipairs(q.pre or {}) do
			if not IsDone(p) then collect(p, depth + 1, into) end
		end
		if q.pre1 then
			local anyDone = false
			for _, p in ipairs(q.pre1) do if IsDone(p) then anyDone = true break end end
			if not anyDone then
				-- den Zweig nehmen, in dem du am weitesten bist bzw. sofort weitermachen kannst
				local best, bestScore
				for _, p in ipairs(q.pre1) do
					local tmp = {}
					local saved = {}
					for k in pairs(seen) do saved[k] = true end
					collect(p, depth + 1, tmp)
					local score = 0
					for _, st in ipairs(tmp) do
						score = math.max(score, st[2] == "active" and 3 or st[2] == "available" and 2 or 1)
					end
					if #tmp > 0 and (not bestScore or score > bestScore) then best, bestScore = tmp, score end
					seen = saved
				end
				for _, st in ipairs(best or {}) do into[#into + 1] = st end
			end
		end
	end
	collect(id, 0, out)
	return out
end

-- Questreihe bis zu dieser Quest (älteste zuerst)
function ns.Chain(id)
	local out, seen = {}, {}
	local function walk(qid, depth)
		if seen[qid] or depth > 25 then return end
		seen[qid] = true
		local q = ns.Quests[qid]
		if not q then return end
		for _, p in ipairs(q.pre or {}) do walk(p, depth + 1) end
		if q.pre1 then
			-- von "eine von mehreren" nur die erledigte bzw. erste passende zeigen
			local pick
			for _, p in ipairs(q.pre1) do
				if IsDone(p) then pick = p break end
			end
			if not pick then
				for _, p in ipairs(q.pre1) do
					if Status(p) ~= "hidden" then pick = p break end
				end
			end
			if pick then walk(pick, depth + 1) end
		end
		out[#out + 1] = qid
	end
	walk(id, 0)
	return out
end

------------------------------------------------------------------------
-- Einträge pro Dungeon
------------------------------------------------------------------------

local ORDER = { available = 1, active = 2, prereq = 3, level = 4 }
local entryCache = {}

-- Liefert Liste von {id, state, step, stepState, ignored}
local function SortEntries(list)
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		local qa, qb = ns.Quests[a.id], ns.Quests[b.id]
		if qa.req ~= qb.req then return qa.req < qb.req end
		return a.id < b.id
	end)
end

function ns.Entries(aid)
	if entryCache[aid] then return entryCache[aid] end
	local list = {}
	if aid == 0 then
		-- Übersicht: alle Dungeon-Quests (ohne Schlachtzüge) in deinem Stufenbereich
		local lo, hi = ns.LevelWindow()
		for _, a in ipairs(ns.DungeonOrder) do
			local d = ns.Dungeons[a]
			if not d.all and not d.raid then
				for _, e in ipairs(ns.Entries(a)) do
					local q = ns.Quests[e.id]
					if q.lvl >= lo and q.lvl <= hi then list[#list + 1] = e end
				end
			end
		end
		SortEntries(list)
		entryCache[aid] = list
		return list
	end
	for id, q in pairs(ns.Quests) do
		if q.dg == aid then
			local s = Status(id)
			if s ~= "done" and s ~= "hidden" then
				local steps = ns.NextSteps(id)
				-- Hauptschritt für die Anzeige: annehmbar > im Log > Stufe
				local step, st, best = nil, nil, 9
				for _, x in ipairs(steps) do
					local r = (x[2] == "available" and 1) or (x[2] == "active" and 2) or 3
					if r < best then step, st, best = x[1], x[2], r end
				end
				local e = { id = id, dg = aid, state = s, step = step or id, stepState = st or s, steps = steps,
					ignored = ns.db.ignored[id] and true or false }
				-- Für die Sortierung zählt, was du jetzt tun kannst
				e.rank = (e.ignored and 10 or 0) + (ORDER[e.stepState] or 5)
				list[#list + 1] = e
			end
		end
	end
	SortEntries(list)
	entryCache[aid] = list
	return list
end

-- Zahl offener Abholungen (Schritt jetzt annehmbar)
function ns.Counts(aid)
	local pick, active = 0, 0
	for _, e in ipairs(ns.Entries(aid)) do
		if not e.ignored then
			if e.stepState == "available" then pick = pick + 1
			elseif e.stepState == "active" then active = active + 1 end
		end
	end
	return pick, active
end

-- Pseudo-Dungeon 0: alle Dungeons für deine Stufe
ns.Dungeons[0] = { en = "All dungeons", all = true, lo = 0, hi = 0, alt = {}, ent = {} }

ns.DungeonOrder = {}
for aid in pairs(ns.Dungeons) do ns.DungeonOrder[#ns.DungeonOrder + 1] = aid end
table.sort(ns.DungeonOrder, function(a, b)
	local da, db_ = ns.Dungeons[a], ns.Dungeons[b]
	if (da.raid or false) ~= (db_.raid or false) then return not da.raid end
	if da.lo ~= db_.lo then return da.lo < db_.lo end
	return a < b
end)

-- Passender Dungeon für deine Stufe
function ns.SuggestDungeon()
	if ns.db.pinned and ns.Dungeons[ns.db.pinned] then return ns.db.pinned end
	local best
	for _, aid in ipairs(ns.DungeonOrder) do
		local d = ns.Dungeons[aid]
		if not d.raid and not d.all and d.lo <= player.level + 2 and #ns.Entries(aid) > 0 then
			best = aid
		end
	end
	return best or ns.DungeonOrder[1]
end

------------------------------------------------------------------------
-- Wegpunkte
------------------------------------------------------------------------

function ns.SetWaypoint(m, x, y, title)
	if not (m and x and y) then return false end
	local set = false
	if TomTom and TomTom.AddWaypoint then
		pcall(TomTom.AddWaypoint, TomTom, m, x / 100, y / 100, { title = title, persistent = false, crazy = true })
		set = true
	end
	if C_Map.SetUserWaypoint and UiMapPoint then
		local ok = pcall(function()
			if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(m) then error("map") end
			C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(m, x / 100, y / 100))
			if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
				C_SuperTrack.SetSuperTrackedUserWaypoint(true)
			end
		end)
		set = set or ok
	end
	if ns.ArrowTo then
		ns.ArrowTo(m, x, y, title)
		set = set or ns.db.arrow ~= false
	end
	ns.Print(string.format("%s %s (%.1f, %.1f)%s", isDE and "Wegpunkt:" or "Waypoint:", title or "",
		x, y, set and "" or (isDE and " – bitte manuell setzen" or " – set it manually")))
	return set
end

local function WaypointTo(r, label)
	if not r then return end
	if r.m then
		return ns.SetWaypoint(r.m, r.x, r.y, (label or "") .. r.name .. " (" .. ns.MapName(r.m) .. ")")
	end
	if r.dg then
		local ent = ns.Dungeons[r.dg] and ns.Dungeons[r.dg].ent[1]
		if ent then
			return ns.SetWaypoint(ent[1], ent[2], ent[3], (isDE and "Eingang " or "Entrance ") .. ns.DungeonName(r.dg))
		end
	end
	ns.Print(ns.PlaceText(r))
end

-- Wegpunkt für einen Listeneintrag: Questgeber, oder bei aktiver Quest
-- Dungeon-Eingang bzw. Abgabe-NPC
function ns.WaypointForEntry(e)
	local step = e.step
	if e.stepState == "active" then
		local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(step)
		local q = ns.Quests[step]
		if not done and q.dg then
			WaypointTo({ dg = q.dg, name = ns.DungeonName(q.dg) })
		else
			WaypointTo(ns.FinishOf(step), isDE and "Abgabe: " or "Turn in: ")
		end
		return
	end
	WaypointTo(ns.StartOf(step))
end

-- Nächstgelegener annehmbarer Questgeber im angepinnten (oder passenden) Dungeon
function ns.WaypointNearest()
	local aid = ns.db.pinned or ns.SuggestDungeon()
	local here = PlayerMap()
	local best, bestD
	local px, py
	if here then
		local pos = C_Map.GetPlayerMapPosition(here, "player")
		if pos then px, py = pos:GetXY() end
	end
	for _, e in ipairs(ns.Entries(aid)) do
		if not e.ignored and e.stepState == "available" then
			local r = ns.StartOf(e.step)
			local d = 1e9
			if r and r.m == here and px then
				d = (r.x / 100 - px) ^ 2 + (r.y / 100 - py) ^ 2
			elseif r and r.m then
				d = 1e6
			end
			if not bestD or d < bestD then best, bestD = e, d end
		end
	end
	if best then
		ns.WaypointForEntry(best)
	else
		ns.Print((isDE and "Nichts mehr abzuholen für " or "Nothing left to pick up for ") .. ns.DungeonName(aid))
	end
end

------------------------------------------------------------------------
-- Hinweis in der Nähe eines Questgebers
------------------------------------------------------------------------

local alerted = {}
local targets -- {m, x, y, qid, aid}

local function BuildTargets()
	targets = {}
	for _, aid in ipairs(ns.DungeonOrder) do
		local d = ns.Dungeons[aid]
		local relevant = not d.all and (aid == ns.db.pinned
			or (not d.raid and player.level + 6 >= d.lo and player.level <= d.hi + 4))
		if relevant then
			for _, e in ipairs(ns.Entries(aid)) do
				if not e.ignored and e.stepState == "available" then
					local q = ns.Quests[e.step]
					for _, nid in ipairs(q.sn or {}) do
						local r = Locate("npc", nid)
						if r.m then targets[#targets + 1] = { r.m, r.x, r.y, e.step, aid, r.name } end
					end
					for _, oid in ipairs(q.so or {}) do
						local r = Locate("obj", oid)
						if r.m then targets[#targets + 1] = { r.m, r.x, r.y, e.step, aid, r.name } end
					end
				end
			end
		end
	end
end

local function Alert(t)
	alerted[t[4]] = true
	local msg = string.format(isDE and "Dungeon-Quest in der Nähe: %s bei %s (%s)"
		or "Dungeon quest nearby: %s from %s (%s)", ns.QuestName(t[4]), t[6], ns.DungeonName(t[5]))
	ns.Print(msg)
	if RaidNotice_AddMessage and RaidWarningFrame then
		RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.8, b = 0 })
	end
	PlaySound(SOUNDKIT and SOUNDKIT.MAP_PING or 3175)
end

local function CheckNearby()
	if not ns.db.alerts or InCombatLockdown() or IsInInstance() then return end
	local m = PlayerMap()
	if not m then return end
	local pos = C_Map.GetPlayerMapPosition(m, "player")
	if not pos then return end
	local px, py = pos:GetXY()
	if not px then return end
	if not targets then BuildTargets() end
	local w, h = C_Map.GetMapWorldSize(m)
	if not w or w == 0 then return end
	local range = ns.db.alertRange
	for _, t in ipairs(targets) do
		if t[1] == m and not alerted[t[4]] then
			local dx, dy = (t[2] / 100 - px) * w, (t[3] / 100 - py) * h
			if dx * dx + dy * dy <= range * range then Alert(t) end
		end
	end
end

------------------------------------------------------------------------
-- Positionen im Spiel lernen (korrigiert die mitgelieferten Daten)
------------------------------------------------------------------------

local function NpcIDFromUnit(unit)
	local ok, guid = pcall(UnitGUID, unit)
	if not ok or not guid or (issecretvalue and issecretvalue(guid)) then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" then return nil end
	return tonumber(id)
end

local function Contains(t, v)
	for _, x in ipairs(t or {}) do if x == v then return true end end
	return false
end

local function LearnFromQuestGiver()
	if IsInInstance() then return end
	local qid = GetQuestID and GetQuestID()
	local q = qid and ns.Quests[qid]
	if not q then return end
	local nid = NpcIDFromUnit("npc")
	if not nid or not Contains(q.sn, nid) then return end
	local m = PlayerMap()
	local pos = m and C_Map.GetPlayerMapPosition(m, "player")
	if not pos then return end
	local x, y = pos:GetXY()
	if not x then return end
	ns.db.learned["n" .. nid] = { m, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 }
end

------------------------------------------------------------------------
-- Aktualisierung
------------------------------------------------------------------------

local pending = false
function ns.Invalidate()
	wipe(cache)
	wipe(entryCache)
	targets = nil
	if pending then return end
	pending = true
	C_Timer.After(0.3, function()
		pending = false
		RefreshPlayer()
		if ns.RouteUpdate then ns.RouteUpdate() end
		if ns.RefreshUI then ns.RefreshUI() end
	end)
end

------------------------------------------------------------------------
-- Tastenbelegung
------------------------------------------------------------------------

ns.ACTIONS = {
	fenster = "DungeonQuestGuideToggle",
	naechster = "DungeonQuestGuideNext",
}

_G.BINDING_HEADER_DUNGEONQUESTGUIDE = "DungeonQuestGuide"
_G["BINDING_NAME_CLICK DungeonQuestGuideToggle:LeftButton"] =
	isDE and "Fenster öffnen/schließen" or "Toggle window"
_G["BINDING_NAME_CLICK DungeonQuestGuideNext:LeftButton"] =
	isDE and "Wegpunkt zum nächsten Questgeber" or "Waypoint to nearest quest giver"

local bindOwner = CreateFrame("Frame")
local bindPending = false
function ns.ApplyBindings()
	if InCombatLockdown() then bindPending = true return end
	ClearOverrideBindings(bindOwner)
	for action, key in pairs(ns.db.binds) do
		if ns.ACTIONS[action] then
			SetOverrideBindingClick(bindOwner, false, key, ns.ACTIONS[action], "LeftButton")
		end
	end
end

------------------------------------------------------------------------
-- Ereignisse
------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, ...)
	if event == "PLAYER_LOGIN" then
		DungeonQuestGuideDB = CopyDefaults(DEFAULTS, DungeonQuestGuideDB or {})
		ns.db = DungeonQuestGuideDB
		RefreshPlayer()
		for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
			"PLAYER_LEVEL_UP", "QUEST_DETAIL", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
			"ZONE_CHANGED_NEW_AREA" }) do
			self:RegisterEvent(e)
		end
		if ns.InitUI then ns.InitUI() end
		if ns.InitArrow then ns.InitArrow() end
		ns.ApplyBindings()
		if ns.RouteResume then ns.RouteResume() end
		C_Timer.NewTicker(2, function()
			local ok, err = pcall(CheckNearby)
			if not ok then ns.lastError = err end
		end)
		ns.Invalidate()
	elseif event == "QUEST_TURNED_IN" then
		local qid = ...
		if qid then turnedIn[qid] = true end
		ns.Invalidate()
	elseif event == "PLAYER_LEVEL_UP" then
		player.level = ... or UnitLevel("player")
		ns.Invalidate()
	elseif event == "QUEST_DETAIL" then
		pcall(LearnFromQuestGiver)
	elseif event == "PLAYER_REGEN_DISABLED" then
		if ns.OnCombat then ns.OnCombat() end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if bindPending then bindPending = false ns.ApplyBindings() end
	elseif event == "ZONE_CHANGED_NEW_AREA" then
		if ns.RefreshUI then ns.RefreshUI() end
	else
		ns.Invalidate()
	end
end)

------------------------------------------------------------------------
-- Slash-Befehle
------------------------------------------------------------------------

local HELP = [[
/dqg – Fenster öffnen/schließen
/dqg next – Wegpunkt zum nächsten Questgeber (angepinnter Dungeon)
/dqg route [Name] – Route durch alle Abholungen eines Dungeons starten/beenden
/dqg route alle – Route durch alle Dungeon-Quests deines Stufenbereichs
/dqg stufen UNTEN [OBEN] – Stufenbereich der Übersicht, z. B. /dqg stufen 3 5
/dqg skip – Route: aktuelle Station überspringen
/dqg pin [Name] | unpin – Dungeon im Tracker anzeigen
/dqg tracker on|off – Tracker ein/aus
/dqg pfeil an|aus – Navigationspfeil zum Wegpunkt
/dqg alerts on|off – Hinweis in der Nähe von Questgebern
/dqg range ZAHL – Entfernung für den Hinweis (Standard 40)
/dqg bind AKTION TASTE – z. B. /dqg bind fenster SHIFT-PADBACK
   Aktionen: fenster, naechster, route, skip
/dqg unbind AKTION | /dqg binds
/dqg here – deine aktuelle Karten-ID und Position (zum Melden falscher Koordinaten)
/dqg reset – alles zurücksetzen]]

local function FindDungeon(text)
	text = (text or ""):lower()
	if text == "" then return nil end
	if text == "alle" or text == "all" then return 0 end
	for _, aid in ipairs(ns.DungeonOrder) do
		if ns.DungeonName(aid):lower():find(text, 1, true) or ns.Dungeons[aid].en:lower():find(text, 1, true) then
			return aid
		end
	end
end

SLASH_DUNGEONQUESTGUIDE1 = "/dqg"
SLASH_DUNGEONQUESTGUIDE2 = "/dungeonquests"
SlashCmdList.DUNGEONQUESTGUIDE = function(msg)
	local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" or cmd == "show" then
		ns.ToggleWindow()
	elseif cmd == "next" then
		ns.WaypointNearest()
	elseif cmd == "route" then
		if rest:lower() == "stop" then ns.RouteStop() else ns.RouteToggle(FindDungeon(rest)) end
	elseif cmd == "skip" then
		ns.RouteSkip()
	elseif cmd == "stufen" or cmd == "levels" then
		local a, b = rest:match("^(%d+)%s*[-–]?%s*(%d*)$")
		a, b = tonumber(a), tonumber(b)
		if a then
			ns.db.levelBelow = a
			ns.db.levelAbove = b or a
		end
		local lo, hi = ns.LevelWindow()
		ns.Print(string.format("Übersicht: Stufe %d–%d (%d darunter, %d darüber)", lo, hi, ns.db.levelBelow, ns.db.levelAbove))
		ns.Invalidate()
	elseif cmd == "pin" then
		local aid = FindDungeon(rest) or ns.current
		if aid then
			ns.db.pinned = aid
			ns.Print((isDE and "Angepinnt: " or "Pinned: ") .. ns.DungeonName(aid))
		end
		ns.Invalidate()
	elseif cmd == "unpin" then
		ns.db.pinned = nil
		ns.Invalidate()
	elseif cmd == "tracker" then
		ns.db.tracker = rest:lower() ~= "off"
		ns.Invalidate()
	elseif cmd == "pfeil" or cmd == "arrow" then
		ns.db.arrow = rest:lower() ~= "off" and rest:lower() ~= "aus"
		if not ns.db.arrow and ns.ClearArrow then ns.ClearArrow() end
		ns.Print("Navigationspfeil " .. (ns.db.arrow and "an" or "aus"))
	elseif cmd == "alerts" then
		ns.db.alerts = rest:lower() ~= "off"
		ns.Print("Hinweise " .. (ns.db.alerts and "an" or "aus"))
	elseif cmd == "range" then
		ns.db.alertRange = tonumber(rest) or ns.db.alertRange
		ns.Print("Hinweis-Entfernung: " .. ns.db.alertRange)
	elseif cmd == "bind" then
		local action, key = rest:match("^(%S+)%s+(%S+)")
		action = action and action:lower()
		if action and ns.ACTIONS[action] and key then
			ns.db.binds[action] = key:upper()
			ns.ApplyBindings()
			ns.Print(action .. " = " .. key:upper())
		else
			ns.Print("Beispiel: /dqg bind fenster SHIFT-PADBACK")
		end
	elseif cmd == "unbind" then
		ns.db.binds[rest:lower()] = nil
		ns.ApplyBindings()
	elseif cmd == "binds" then
		for action, btn in pairs(ns.ACTIONS) do
			local key = ns.db.binds[action] or GetBindingKey("CLICK " .. btn .. ":LeftButton")
			print("  " .. action .. ": " .. (key or "keine"))
		end
	elseif cmd == "here" then
		local m = PlayerMap()
		local pos = m and C_Map.GetPlayerMapPosition(m, "player")
		local x, y = 0, 0
		if pos then x, y = pos:GetXY() end
		ns.Print(string.format("Karte %s (%s) – %.1f, %.1f", tostring(m), ns.MapName(m), x * 100, y * 100))
	elseif cmd == "debug" then
		ns.Print(ns.lastError or "Keine Fehler aufgezeichnet.")
	elseif cmd == "reset" then
		if InCombatLockdown() then return end
		DungeonQuestGuideDB = nil
		ReloadUI()
	else
		ns.Print("Befehle:")
		print(HELP)
	end
end
