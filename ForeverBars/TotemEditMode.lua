-- ForeverBars – TotemEditMode.lua: Totemleiste (Schamane) vor Blizzards Neuordnung der unteren Leisten schützen.
-- Ursache (aufgezeichnet 2026-11-05): Beim Kampfbeginn blendet Blizzard die Begleiterleiste aus; danach ordnet der
-- Bearbeitungsmodus alle unteren Leisten neu (EditModeManager:UpdateBottomActionBarPositions) und setzt dabei die
-- Totemleiste über die Hauptleiste – mitten in der Kampfsperre, ForeverBars darf sie dann nicht zurückholen.
-- Blizzard ordnet aber nur Leisten neu, die im Layout des Bearbeitungsmodus noch "auf dem Standardplatz" stehen.
-- Darum trägt ForeverBars die Totemleiste einmal (außerhalb des Kampfes) über Blizzards Schnittstelle C_EditMode als
-- "vom Spieler verschoben" ein und speichert das Layout. Blizzards Vorlagen ("Modern"/"Klassisch") lassen sich nicht
-- ändern: dann entsteht eine Kopie namens "Forever", die aktiv geschaltet wird (sieht sonst genauso aus).
-- Es wird nichts in Blizzards Tabellen geschrieben – nur die Daten aus C_EditMode.GetLayouts geändert und gespeichert.
local _, ns = ...
local L = ns.L

local LAYOUT_NAME = "Forever"

local function PresetLayouts()
    local manager = _G.EditModePresetLayoutManager
    if manager and manager.GetCopyOfPresetLayouts then
        local ok, presets = pcall(manager.GetCopyOfPresetLayouts, manager)
        if ok and type(presets) == "table" then return presets end
    end
    return {}
end

local function FindTotemEntry(layout, system)
    for _, s in ipairs(layout and layout.systems or {}) do
        if s.system == system then return s end
    end
end

-- Platz, an dem die Leiste gerade in ihrem Halter steht – als Layout-Anker. Nötig, weil Blizzard bei jeder
-- Layout-Meldung (EDIT_MODE_LAYOUTS_UPDATED, Spezialisierung, /reload) ALLE Rahmen neu an ihren Layout-Platz setzt,
-- auch im Kampf (InitSystemAnchors + UpdateSystems; aufgezeichnet 2026-11-29 01:15, _totemMove.frame). Stimmt der
-- gespeicherte Platz mit dem Halter überein, bleibt die Leiste dabei, wo sie ist. (GetLeft/GetBottom und die
-- SetPoint-Abstände rechnen beide in der Größe des Rahmens selbst – der Halter mit seiner Skalierung bleibt Elternteil.)
local function CurrentAnchor()
    local f = _G.MultiCastActionBarFrame
    local l, b = f and f:GetLeft(), f and f:GetBottom()
    if type(l) ~= "number" or type(b) ~= "number" then return nil end
    return { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOMLEFT",
        offsetX = math.floor(l + 0.5), offsetY = math.floor(b + 0.5) }
end

local function SameAnchor(a, b)
    return type(a) == "table" and type(b) == "table" and a.point == b.point and a.relativeTo == b.relativeTo
        and a.relativePoint == b.relativePoint and math.abs((a.offsetX or 0) - (b.offsetX or 0)) <= 1
        and math.abs((a.offsetY or 0) - (b.offsetY or 0)) <= 1
end

local function Fix()
    if InCombatLockdown() then return end
    if not (C_EditMode and C_EditMode.GetLayouts and C_EditMode.SaveLayouts and Enum and Enum.EditModeSystem) then return end
    local system = Enum.EditModeSystem.TotemActionBar
    if not system then return end
    local _, class = UnitClass("player")
    if class ~= "SHAMAN" then return end
    local cfg = ns.db and ns.db.bars and ns.db.bars.totem
    if not (cfg and cfg.enabled) then return end

    local info = C_EditMode.GetLayouts()
    if type(info) ~= "table" or type(info.layouts) ~= "table" then return end
    local presets = PresetLayouts()
    local numPresets = #presets
    local active = tonumber(info.activeLayout) or 1

    local layout, switchTo, created
    if active > numPresets then
        layout = info.layouts[active - numPresets]
    else
        -- Vorlage aktiv: vorhandene Kopie "Forever" nehmen, sonst eine anlegen
        for i, l in ipairs(info.layouts) do
            if l.layoutName == LAYOUT_NAME then layout, switchTo = l, i + numPresets end
        end
        if not layout then
            local source = presets[active]
            if type(source) ~= "table" then return end
            layout = CopyTable(source)
            layout.layoutName = LAYOUT_NAME
            layout.layoutType = (Enum.EditModeLayoutType and Enum.EditModeLayoutType.Account) or layout.layoutType
            table.insert(info.layouts, layout)
            switchTo, created = #info.layouts + numPresets, true
        end
    end
    local entry = FindTotemEntry(layout, system)
    if not entry then return end
    local anchor = CurrentAnchor()
    -- schon eingerichtet und der gespeicherte Platz stimmt mit dem Halter überein: nichts zu tun
    if entry.isInDefaultPosition == false and not switchTo and (not anchor or SameAnchor(entry.anchorInfo, anchor)) then
        return
    end
    local firstTime = entry.isInDefaultPosition ~= false or switchTo

    entry.isInDefaultPosition = false
    -- echter Platz im Halter (siehe CurrentAnchor); ohne Messwert ein Platzhalter, der beim nächsten Abgleich ersetzt wird
    entry.anchorInfo = anchor or { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 200 }
    if switchTo then info.activeLayout = switchTo end
    C_EditMode.SaveLayouts(info)
    if switchTo and C_EditMode.SetActiveLayout then pcall(C_EditMode.SetActiveLayout, switchTo) end
    if firstTime then ns.Print(created and L("TOTEM_EDITMODE_NEW") or L("TOTEM_EDITMODE_FIXED")) end
    -- Leiste wieder in den Halter (Blizzard wendet das gespeicherte Layout an)
    C_Timer.After(1, function()
        if ns.ApplyLayout and not InCombatLockdown() then pcall(ns.ApplyLayout) end
    end)
end

-- Abgleich nach jedem Anordnen der Leisten (verschoben, Größe, nach dem Kampf): gespeicherten Layout-Platz der
-- Totemleiste nachziehen. Gebündelt, nur außerhalb des Kampfes; speichert nur, wenn sich der Platz geändert hat.
local syncPlanned = false
local function PlanSync()
    if syncPlanned then return end
    syncPlanned = true
    C_Timer.After(1.5, function()
        syncPlanned = false
        if InCombatLockdown() then return end
        local ok, err = pcall(Fix)
        if not ok then
            local hub = _G.ForeverHub and _G.ForeverHub.UI
            if hub and hub.ReportError then hub.ReportError("ForeverBars", "totemEditMode", err) end
        end
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents() -- (einmal je Sitzung reicht)
    if type(ns.ApplyLayout) == "function" and not ns.totemSyncHooked then
        ns.totemSyncHooked = true
        hooksecurefunc(ns, "ApplyLayout", PlanSync)
    end
    -- etwas warten, bis der Bearbeitungsmodus sein Layout geladen hat
    C_Timer.After(4, function()
        if InCombatLockdown() then
            local hub = _G.ForeverHub and _G.ForeverHub.UI
            if hub and hub.AfterCombat then hub.AfterCombat("ForeverBars:totemEditMode", Fix, "ForeverBars") end
            return
        end
        local ok, err = pcall(Fix)
        if not ok then
            local hub = _G.ForeverHub and _G.ForeverHub.UI
            if hub and hub.ReportError then hub.ReportError("ForeverBars", "totemEditMode", err) end
        end
    end)
end)
