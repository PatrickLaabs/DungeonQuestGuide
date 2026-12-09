-- Navigationspfeil: zeigt Richtung und Entfernung zum aktuellen Wegpunkt
-- (Route-Station, Questgeber, Dungeon-Eingang). Braucht kein TomTom.

local ADDON, ns = ...
local isDE = ns.isDE
local T = function(de, en) return isDE and de or en end

local ARRIVED = 8 -- Yards

local f = CreateFrame("Button", "DungeonQuestGuideArrow", UIParent)
f:SetSize(64, 64)
f:SetPoint("TOP", UIParent, "TOP", 0, -140)
f:SetFrameStrata("MEDIUM")
f:SetMovable(true)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:RegisterForClicks("RightButtonUp")
f:Hide()

f.arrow = f:CreateTexture(nil, "ARTWORK")
f.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
f.arrow:SetSize(52, 52)
f.arrow:SetPoint("CENTER")

f.check = f:CreateTexture(nil, "ARTWORK")
f.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
f.check:SetSize(36, 36)
f.check:SetPoint("CENTER")
f.check:Hide()

f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
f.title:SetPoint("TOP", f, "BOTTOM", 0, 0)
f.title:SetWidth(260)
f.title:SetWordWrap(false)

f.dist = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
f.dist:SetPoint("TOP", f.title, "BOTTOM", 0, -2)

f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local p, _, rp, x, y = self:GetPoint()
	ns.db.pos.arrow = { p, rp, x, y }
end)
f:SetScript("OnClick", function() ns.ClearArrow() end) -- Rechtsklick: ausblenden
f:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine("DungeonQuestGuide")
	GameTooltip:AddLine(T("Ziehen: verschieben   Rechtsklick: ausblenden", "Drag: move   Right-click: hide"), 1, 1, 1)
	GameTooltip:Show()
end)
f:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------------------
-- Rechnen
------------------------------------------------------------------------

-- Weltposition (x = Norden, y = Westen, in Yards) einer Kartenposition 0..1
local function WorldPos(m, x, y)
	if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
	if ok and cont and pos then
		local wx, wy = pos:GetXY()
		return cont, wx, wy
	end
end

-- Liefert Entfernung (Yards) und Richtung (Bogenmaß, gegen den Uhrzeigersinn ab Norden)
-- oder nil, "Grund"
local function Bearing(t)
	local m = C_Map.GetBestMapForUnit("player")
	if not m then return nil, "?" end
	local pos = C_Map.GetPlayerMapPosition(m, "player")
	if not pos then return nil, "?" end
	local px, py = pos:GetXY()
	if not px then return nil, "?" end

	local pc, pwx, pwy = WorldPos(m, px, py)
	local tc, twx, twy = WorldPos(t.m, t.x / 100, t.y / 100)
	if pc and tc then
		if pc ~= tc then return nil, T("anderer Kontinent", "other continent") end
		local north, west = twx - pwx, twy - pwy
		return math.sqrt(north * north + west * west), math.atan2(west, north)
	end
	-- Ersatz: nur auf derselben Karte
	if m ~= t.m then return nil, ns.MapName(t.m) end
	local w, h = C_Map.GetMapWorldSize(m)
	if not w or w == 0 then return nil, "?" end
	local east, south = (t.x / 100 - px) * w, (t.y / 100 - py) * h
	return math.sqrt(east * east + south * south), math.atan2(-east, -south)
end

local function DistText(yd)
	if yd >= 1000 then return string.format("%.1f km", yd * 0.9144 / 1000) end
	return string.format("%d m", yd * 0.9144)
end

local elapsed = 0
f:SetScript("OnUpdate", function(self, dt)
	elapsed = elapsed + dt
	if elapsed < 0.05 then return end
	elapsed = 0
	local t = ns.arrowTarget
	if not t or IsInInstance() then self:Hide() return end

	local dist, bearing = Bearing(t)
	if not dist then
		self.arrow:Hide()
		self.check:Hide()
		self.dist:SetText("|cff9d9d9d" .. tostring(bearing) .. "|r")
		return
	end
	self.dist:SetText(DistText(dist))
	if dist <= ARRIVED then
		self.arrow:Hide()
		self.check:Show()
		self.dist:SetText(T("Angekommen", "Arrived"))
		return
	end
	self.check:Hide()
	local facing = GetPlayerFacing and GetPlayerFacing()
	if not facing or (issecretvalue and issecretvalue(facing)) then
		self.arrow:Hide()
		return
	end
	local angle = (bearing - facing) % (2 * math.pi)
	self.arrow:SetRotation(angle)
	-- grün = geradeaus, gelb = leicht daneben, rot = falsche Richtung
	local off = math.abs(angle > math.pi and angle - 2 * math.pi or angle)
	local k = math.min(1, off / math.pi)
	if k < 0.5 then
		self.arrow:SetVertexColor(k * 2, 1, 0.1)
	else
		self.arrow:SetVertexColor(1, 2 - k * 2, 0.1)
	end
	self.arrow:Show()
end)

------------------------------------------------------------------------

function ns.ArrowTo(m, x, y, name)
	ns.arrowTarget = { m = m, x = x, y = y, name = name }
	f.title:SetText(name or "")
	if ns.db.arrow ~= false and not IsInInstance() then f:Show() end
end

function ns.ClearArrow()
	ns.arrowTarget = nil
	f:Hide()
end

function ns.InitArrow()
	local p = ns.db.pos.arrow
	if p then f:ClearAllPoints() f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end
end

-- nach Ladebildschirmen wieder einblenden
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function()
	if ns.arrowTarget and ns.db and ns.db.arrow ~= false and not IsInInstance() then f:Show() end
end)
