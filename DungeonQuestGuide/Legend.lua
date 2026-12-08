-- Grafische Legende: Gamepad-Tasten als Symbole statt Text.
-- Nutzt die Gamepad-Grafiken des Spiels, wenn vorhanden, sonst selbst
-- gezeichnete Tasten (farbige Knöpfe, Steuerkreuz, Schulter- und Menütaste).

local ADDON, ns = ...
local isDE = ns.isDE
local T = function(de, en) return isDE and de or en end

local ICON = 18
local WHITE = "Interface\\Buttons\\WHITE8x8"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Kandidaten für Blizzards Gamepad-Atlanten (erste vorhandene wird genutzt)
local ATLAS = {
	PAD1 = { "Gamepad_Ltr_A_64", "Gamepad_Ltr_A_32" },
	PAD2 = { "Gamepad_Ltr_B_64", "Gamepad_Ltr_B_32" },
	PAD3 = { "Gamepad_Ltr_X_64", "Gamepad_Ltr_X_32" },
	PAD4 = { "Gamepad_Ltr_Y_64", "Gamepad_Ltr_Y_32" },
	PADLSHOULDER = { "Gamepad_Ltr_LShoulder_64", "Gamepad_Gen_LShoulder_64", "Gamepad_Ltr_LShoulder_32" },
	PADRSHOULDER = { "Gamepad_Ltr_RShoulder_64", "Gamepad_Gen_RShoulder_64", "Gamepad_Ltr_RShoulder_32" },
	PADLTRIGGER = { "Gamepad_Ltr_LTrigger_64", "Gamepad_Gen_LTrigger_64", "Gamepad_Ltr_LTrigger_32" },
	PADRTRIGGER = { "Gamepad_Ltr_RTrigger_64", "Gamepad_Gen_RTrigger_64", "Gamepad_Ltr_RTrigger_32" },
	PADFORWARD = { "Gamepad_Ltr_Forward_64", "Gamepad_Gen_Forward_64", "Gamepad_Ltr_Forward_32" },
}

-- Farben wie auf dem Steam Deck / Xbox-Layout
local FACE = {
	PAD1 = { "A", 0.33, 0.72, 0.25 },
	PAD2 = { "B", 0.86, 0.26, 0.22 },
	PAD3 = { "X", 0.22, 0.50, 0.92 },
	PAD4 = { "Y", 0.95, 0.74, 0.12 },
}
local PILL = { PADLSHOULDER = "LB", PADRSHOULDER = "RB", PADLTRIGGER = "LT", PADRTRIGGER = "RT" }

local function FindAtlas(key)
	local list = ATLAS[key]
	if not list or not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
	for _, name in ipairs(list) do
		if C_Texture.GetAtlasInfo(name) then return name end
	end
end

local function Circle(f, size, r, g, b, a, layer)
	local t = f:CreateTexture(nil, layer or "ARTWORK")
	t:SetSize(size, size)
	t:SetPoint("CENTER")
	t:SetTexture(WHITE)
	t:SetVertexColor(r, g, b, a or 1)
	local m = f:CreateMaskTexture()
	m:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	m:SetAllPoints(t)
	t:AddMaskTexture(m)
	return t
end

local function Label(f, text, size)
	local fs = f:CreateFontString(nil, "OVERLAY")
	fs:SetFont(STANDARD_TEXT_FONT, size or 10, "OUTLINE")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetText(text)
	fs:SetTextColor(1, 1, 1)
	return fs
end

local function Rect(f, w, h, x, y, r, g, b, a, layer)
	local t = f:CreateTexture(nil, layer or "ARTWORK")
	t:SetTexture(WHITE)
	t:SetVertexColor(r, g, b, a or 1)
	t:SetSize(w, h)
	t:SetPoint("CENTER", x or 0, y or 0)
	return t
end

-- Eine Taste als kleines Bild. key = "PAD1" … oder "DPAD_V" / "DPAD_H"
local function KeyIcon(parent, key)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(ICON, ICON)
	local atlas = FindAtlas(key)
	if atlas then
		local t = f:CreateTexture(nil, "ARTWORK")
		t:SetAllPoints()
		t:SetAtlas(atlas)
		return f
	end
	if FACE[key] then
		local c = FACE[key]
		Circle(f, ICON, 0, 0, 0, 0.9, "BACKGROUND")
		Circle(f, ICON - 3, c[2], c[3], c[4], 1, "ARTWORK")
		Label(f, c[1], 10)
	elseif key == "DPAD_V" or key == "DPAD_H" then
		-- Steuerkreuz: graues Kreuz, die gemeinte Achse hell
		Rect(f, 6, ICON, 0, 0, 0.25, 0.25, 0.28, 1, "BACKGROUND")
		Rect(f, ICON, 6, 0, 0, 0.25, 0.25, 0.28, 1, "BACKGROUND")
		if key == "DPAD_V" then
			Rect(f, 4, 7, 0, 5, 0.95, 0.95, 0.95)
			Rect(f, 4, 7, 0, -5, 0.95, 0.95, 0.95)
		else
			Rect(f, 7, 4, -5, 0, 0.95, 0.95, 0.95)
			Rect(f, 7, 4, 5, 0, 0.95, 0.95, 0.95)
		end
	elseif PILL[key] then
		f:SetSize(ICON + 6, ICON - 4)
		Rect(f, ICON + 6, ICON - 4, 0, 0, 0.6, 0.6, 0.65, 1, "BACKGROUND")
		Rect(f, ICON + 4, ICON - 6, 0, 0, 0.18, 0.18, 0.2, 1, "BORDER")
		Label(f, PILL[key], 9)
	elseif key == "PADFORWARD" then
		-- Menütaste (☰)
		Circle(f, ICON, 0.6, 0.6, 0.65, 1, "BACKGROUND")
		Circle(f, ICON - 2, 0.18, 0.18, 0.2, 1, "BORDER")
		for i = -1, 1 do Rect(f, 8, 2, 0, i * 3, 0.95, 0.95, 0.95) end
	else
		Label(f, key, 9)
	end
	return f
end
ns.KeyIcon = KeyIcon

-- Legende: Zeilen aus "Chips" (Symbol(e) + Beschriftung), automatisch umbrochen
function ns.CreateLegend(parent, width)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetWidth(width)

	local line = bar:CreateTexture(nil, "BACKGROUND")
	line:SetTexture(WHITE)
	line:SetVertexColor(0.4, 0.8, 1, 0.35)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")

	local controls = {
		{ { "DPAD_V" }, T("Auswahl", "Select") },
		{ { "PAD1" }, T("Wegpunkt", "Waypoint") },
		{ { "PAD3" }, T("Abhaken", "Check off") },
		{ { "PAD4" }, T("Anpinnen", "Pin") },
		{ { "PADFORWARD" }, T("Route", "Route") },
		{ { "PADLSHOULDER", "PADRSHOULDER" }, T("Dungeon", "Dungeon") },
		{ { "DPAD_H" }, T("Alle/Offene", "All/Open") },
		{ { "PADLTRIGGER", "PADRTRIGGER" }, T("Stufenbereich", "Level range") },
		{ { "PAD2" }, T("Schließen", "Close") },
	}

	local x, y, rowH = 0, -6, ICON + 4
	for _, c in ipairs(controls) do
		local chip = CreateFrame("Frame", nil, bar)
		local cx = 0
		for _, key in ipairs(c[1]) do
			local icon = KeyIcon(chip, key)
			icon:SetPoint("LEFT", cx, 0)
			cx = cx + icon:GetWidth() + 2
		end
		local fs = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", cx + 2, 0)
		fs:SetText(c[2])
		local w = cx + 4 + fs:GetStringWidth()
		chip:SetSize(w, ICON)
		if x > 0 and x + w > width then
			x, y = 0, y - rowH
		end
		chip:SetPoint("TOPLEFT", x, y)
		x = x + w + 14
	end

	-- Statussymbole
	y = y - rowH - 2
	local status = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	status:SetPoint("TOPLEFT", 0, y)
	status:SetPoint("RIGHT", 0, 0)
	status:SetJustifyH("LEFT")
	local I = ns.STATUS_ICON
	status:SetText(table.concat({
		I.available .. " " .. T("abholbar", "available"),
		I.active .. " " .. T("im Log", "in log"),
		I.prereq .. " " .. T("Vorquest fehlt", "prerequisite"),
		I.level .. " " .. T("Stufe zu niedrig", "level too low"),
	}, "    "))
	bar:SetHeight(-y + 14)

	-- Maus-Hinweise als Tooltip
	bar:EnableMouse(true)
	bar:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(T("Maus", "Mouse"))
		GameTooltip:AddLine(T("Linksklick: Wegpunkt", "Left-click: waypoint"), 1, 1, 1)
		GameTooltip:AddLine(T("Rechtsklick: abhaken", "Right-click: check off"), 1, 1, 1)
		GameTooltip:AddLine(T("Mausrad: blättern", "Wheel: scroll"), 1, 1, 1)
		GameTooltip:AddLine(T("Pfeile oben: Dungeon wechseln", "Arrows at the top: switch dungeon"), 1, 1, 1)
		GameTooltip:Show()
	end)
	bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return bar
end
