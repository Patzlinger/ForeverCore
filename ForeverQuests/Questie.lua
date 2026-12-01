local addonName, ns = ...

---------------------------------------------------------------------------
-- Questie-Anbindung: Ist Questie installiert, bleibt dessen Karten-, Minimap- und Tooltip-Hilfe aktiv,
-- aber sein eigener Tracker wird abgeschaltet, damit nur unserer zu sehen ist. Questie folgt dann der
-- Blizzard-Verfolgungsliste, also genau den Quests in unserem Tracker. Dazu Questie-Befehle im Rechtsklick-Menü.
-- Questie-Dateien werden dabei nicht verändert; alle Aufrufe in Questie sind abgesichert (pcall).
---------------------------------------------------------------------------

-- Questies Tracker aus. Muss vor dessen Start (PLAYER_LOGIN, danach im Hintergrund) passieren; wegen des
-- Beta-Bugs (SavedVariables fehlen) bei jedem Laden erneut, sonst stünde er wieder auf "an"
local function DisableQuestieTracker()
    local questie = _G.Questie
    if type(questie) == "table" and questie.db and questie.db.profile then
        questie.db.profile.trackerEnabled = false
        -- Auf der Karte nur die Marker verfolgter Quests (= die Quests in unserem Tracker), nicht des ganzen Logs
        questie.db.profile.hideUntrackedQuestsMapIcons = true
    end
end

DisableQuestieTracker()
-- Falls Questies Einstellungen beim Laden unserer Dateien noch nicht angelegt sind: direkt danach setzen
if type(_G.Questie) == "table" and not _G.Questie.db and type(_G.Questie.OnInitialize) == "function" then
    hooksecurefunc(_G.Questie, "OnInitialize", DisableQuestieTracker)
end
-- Blizzards eigene Questmarker auf Karte und Minimap aus, solange Questie läuft (wie Questies Symbolthema
-- "Questie": Spieleinstellung questPOI = 0). Blizzard zeigt sie für alle verfolgten Quests – mit Questies Tracker
-- war Blizzards Verfolgungsliste leer, mit unserem Tracker nicht mehr, so lagen plötzlich beide Marker auf der Karte.
-- Hängt an "Blizzard-Questtracker ausblenden"; schaltet man das aus, kommen Blizzards Marker zurück (nur wenn wir
-- sie abgeschaltet hatten).
-- Blizzards Questmarker aus? (Questie läuft, "Blizzard-Questtracker ausblenden" an und im Questlog-Rädchen nicht
-- ausdrücklich "Blizzard-Questmarker anzeigen" gewählt)
local function HideBlizzardMarkers()
    local db = ns.db
    return db and db.hideBlizzard and not db.showBlizzardMarkers and type(_G.Questie) == "table" or false
end

local function ApplyBlizzardMapMarkers()
    local db = ns.db
    if not db or type(_G.Questie) ~= "table" or not (GetCVar and SetCVar) then return end
    if HideBlizzardMarkers() then
        if GetCVar("questPOI") ~= "0" then
            db.questieHidPOI = true
            SetCVar("questPOI", "0")
        end
        local button = _G.WorldMapQuestShowObjectives -- Blizzards Häkchen "Questziele zeigen" an der Karte
        if button and button.SetChecked then button:SetChecked(false) end
    elseif db.questieHidPOI then
        db.questieHidPOI = nil
        SetCVar("questPOI", "1")
    end
end

-- Zusätzlich: Blizzards Quest-Symbole auf der Weltkarte direkt ausblenden (die Spieleinstellung questPOI wirkt im
-- Forever-Client nicht auf alle Symbole, z. B. die gelben "!" der Questgeber). Betrifft nur Blizzards Symbole mit
-- "Quest" in der Vorlage – nicht Questies Symbole (HereBeDragons), Weltquests und Bonusziele. Gleiche Bedingung wie
-- oben: Questie läuft und "Blizzard-Questtracker ausblenden" ist an. /fq karte zeigt die Vorlagen.
local function IsBlizzardQuestPin(template)
    template = tostring(template)
    return template:find("Quest") ~= nil and not template:find("WorldQuest") and not template:find("HereBeDragons")
        and not template:find("Questie") and not template:find("Bonus")
end

-- Nur unsichtbar und nicht anklickbar (Deckkraft 0, keine Maus) – nie pin:Hide(): das startete Blizzards OnHide der
-- Marker aus unserem Code, danach waren Klicks auf Questmarker blockiert (Taint, 2026-11-09). Merker in eigener
-- Tabelle, damit abgeschaltete Marker beim Wiedereinschalten zurückkommen.
local hiddenPins = setmetatable({}, { __mode = "k" })
local pinHookDone = false

-- Nur Deckkraft, über die ROHE Rahmenfunktion (nicht pin:SetAlpha, das ist Blizzards Marker-Lua) und KEIN EnableMouse:
-- Eingriffe in die Maus-Einstellung der Marker verseuchten vermutlich Blizzards Marker-Ablauf ("SetPropagateMouseClicks
-- blockiert" beim Öffnen der Karte).
local RawSetAlpha = getmetatable(CreateFrame("Frame")).__index.SetAlpha
local function UpdateQuestPins(map, template)
    if not map.EnumeratePinsByTemplate then return end
    local hide = HideBlizzardMarkers()
    for pin in map:EnumeratePinsByTemplate(template) do
        if hide then
            RawSetAlpha(pin, 0)
            hiddenPins[pin] = true
        elseif hiddenPins[pin] then
            hiddenPins[pin] = nil
            RawSetAlpha(pin, 1)
        end
    end
end

local function UpdateAllQuestPins()
    local map = _G.WorldMapFrame
    if not map then return end
    for template in pairs(map.pinPools or {}) do
        if IsBlizzardQuestPin(template) then UpdateQuestPins(map, template) end
    end
end

local function HookMapPins()
    local map = _G.WorldMapFrame
    if not map or pinHookDone or type(map.AcquirePin) ~= "function" then return end
    pinHookDone = true
    hooksecurefunc(map, "AcquirePin", function(self, template)
        if IsBlizzardQuestPin(template) then UpdateQuestPins(self, template) end
    end)
    UpdateAllQuestPins()
end

-- Schalter im Rädchen des Questlogs: Blizzards Questmarker (Ziele/Questgeber) auf der Karte an/aus.
-- Mit Questie: eigene Einstellung (Standard aus, sonst doppelte Marker); ohne Questie: Blizzards Spieleinstellung.
function ns.BlizzardQuestMarkersShown()
    if type(_G.Questie) == "table" then return not HideBlizzardMarkers() end
    return GetCVar and GetCVar("questPOI") ~= "0"
end

function ns.SetBlizzardQuestMarkers(show)
    if type(_G.Questie) == "table" then
        ns.db.showBlizzardMarkers = show or nil
        if show and ns.db.questieHidPOI then
            ns.db.questieHidPOI = nil
            SetCVar("questPOI", "1")
        elseif show and GetCVar("questPOI") == "0" then
            SetCVar("questPOI", "1")
        end
        pcall(ApplyBlizzardMapMarkers)
    elseif SetCVar then
        SetCVar("questPOI", show and "1" or "0")
    end
    -- Vorhandene Marker sofort ein-/ausblenden (nur Deckkraft). Kein map:RefreshAllDataProviders() aus unserem Code
    -- mehr (Taint der Karte); Marker, die Blizzard erst neu anlegen muss, kommen beim nächsten Öffnen der Karte
    pcall(UpdateAllQuestPins)
end

local pinStarter = CreateFrame("Frame")
pinStarter:RegisterEvent("PLAYER_LOGIN")
pinStarter:RegisterEvent("ADDON_LOADED")
pinStarter:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_WorldMap" then return end
    if type(_G.Questie) ~= "table" then
        if event == "PLAYER_LOGIN" then self:UnregisterAllEvents() end
        return
    end
    pcall(HookMapPins)
    if pinHookDone then self:UnregisterAllEvents() end
end)

local guard = CreateFrame("Frame")
guard:RegisterEvent("ADDON_LOADED")
guard:RegisterEvent("PLAYER_LOGIN")
guard:SetScript("OnEvent", function(self, event)
    DisableQuestieTracker()
    if event == "PLAYER_LOGIN" then
        self:UnregisterAllEvents()
        -- vor PLAYER_ENTERING_WORLD: Questie fängt dort Blizzards "Karte geht beim Login auf" bei questPOI = 0 ab
        pcall(ApplyBlizzardMapMarkers)
        if ns.UpdateBlizzardTracker then
            hooksecurefunc(ns, "UpdateBlizzardTracker", function() pcall(ApplyBlizzardMapMarkers) end)
        end
    end
end)

-- Questie geladen und fertig gestartet?
function ns.HasQuestie()
    return type(_G.Questie) == "table" and _G.Questie.API and _G.Questie.API.isReady and type(_G.QuestieLoader) == "table"
end

local function Module(name)
    return _G.QuestieLoader:ImportModule(name)
end

-- Was Questie zu dieser Quest kann (Fokus, Abgabe zeigen, Wegpunkt); nil, wenn Questie sie nicht kennt
local function GetCapabilities(questID)
    local ok, _, caps = pcall(function()
        return Module("TrackerMapEligibility").RefreshAndGetCapabilities(questID)
    end)
    if ok then return caps end
end

local function IsFocused(questID)
    local focus = _G.Questie.db and _G.Questie.db.char and _G.Questie.db.char.TrackerFocus
    if type(focus) == "number" then return focus == questID end
    if type(focus) == "string" then return tonumber(focus:match("^(%d+) ")) == questID end
    return false
end

local function Call(fn)
    local ok, err = pcall(fn)
    if not ok then print(ns.ChatPrefix() .. ": Questie - " .. tostring(err)) end
end

-- Questie-Befehle zu einer Quest als Liste { text, onClick, disabled } (leer, wenn Questie nicht läuft).
-- withWowhead: Wowhead-Link mit anbieten (nur im Questlog an der Karte)
function ns.GetQuestieActions(questID, withWowhead)
    local entries = {}
    if not ns.HasQuestie() then return entries end
    local caps = GetCapabilities(questID)

    if IsFocused(questID) then
        -- Fokus aufheben: alle Quest-Symbole wieder normal
        table.insert(entries, { text = ns.L("QUESTIE_UNFOCUS"), onClick = function() Call(function()
            Module("TrackerUtils"):UnFocus()
            Module("QuestieQuest"):ToggleNotes(true)
        end) end })
    elseif caps and caps.canFocusQuest then
        -- Fokus: Symbole aller anderen Quests auf Karte und Minimap werden blass
        table.insert(entries, { text = ns.L("QUESTIE_FOCUS"), onClick = function() Call(function()
            if Module("TrackerUtils"):FocusQuest(questID) then
                Module("QuestieQuest"):ToggleNotes(false)
            end
        end) end })
    end

    if caps and caps.canShowFinisher and caps.quest then
        -- Fertige Quest: Abgabe-NPC auf der Weltkarte zeigen und aufblinken lassen
        table.insert(entries, { text = ns.L("QUESTIE_FINISHER"), disabled = InCombatLockdown(), onClick = function() Call(function()
            local current = GetCapabilities(questID)
            if current and current.canShowFinisher then Module("TrackerUtils"):ShowFinisherOnMap(current.quest) end
        end) end })
    end

    if caps and caps.canNavigateQuest and _G.TomTom and _G.TomTom.AddWaypoint then
        -- Wegpunkt zum nächsten Ziel (braucht das Addon TomTom)
        table.insert(entries, { text = ns.L("QUESTIE_TOMTOM"), onClick = function() Call(function()
            Module("TrackerUtils").SetQuestTomTomTarget(questID)
        end) end })
    end

    -- Wowhead-Link zum Kopieren
    if withWowhead then
        table.insert(entries, { text = ns.L("QUESTIE_WOWHEAD"), disabled = InCombatLockdown(), onClick = function() Call(function()
            Module("TrackerData").RefreshQuest(questID) -- damit der Name im Fenster steht
            Module("QuestiePopup").Show("QUESTIE_WOWHEAD_URL", questID)
        end) end })
    end
    return entries
end

-- Wowhead-Link einer Quest in Questies Fenster zum Kopieren (auch für Quests, die nicht im Questlog stehen)
function ns.ShowQuestieWowhead(questID)
    if not ns.HasQuestie() or not questID or InCombatLockdown() then return end
    pcall(function() Module("TrackerData").RefreshQuest(questID) end) -- Name fürs Fenster; ohne Log egal
    Call(function() Module("QuestiePopup").Show("QUESTIE_WOWHEAD_URL", questID) end)
end

-- Fügt die Questie-Befehle ins Rechtsklick-Menü einer Quest ein (nur wenn Questie läuft)
function ns.AddQuestieMenuItems(items, questID, inLog)
    local entries = ns.GetQuestieActions(questID, inLog)
    if #entries == 0 then return end
    table.insert(items, { divider = true })
    table.insert(items, { title = "Questie" })
    for _, entry in ipairs(entries) do table.insert(items, entry) end
end

---------------------------------------------------------------------------
-- Questie-Kartensymbole einer Quest hervorheben (Maus über einer Quest im Questlog):
-- alle Symbole dieser Quest etwas größer, alle anderen blass; beim Verlassen alles wie vorher
---------------------------------------------------------------------------
local fadedIcons, grownIcons = {}, {}
function ns.QuestieHover(questID)
    for icon, alpha in pairs(fadedIcons) do icon:SetAlpha(alpha) end
    for icon, size in pairs(grownIcons) do icon:SetSize(size[1], size[2]) end
    wipe(fadedIcons)
    wipe(grownIcons)
    if not questID or not ns.HasQuestie() then return end
    pcall(function()
        local frames = Module("QuestieMap").questIdFrames or {}
        if not frames[questID] then return end -- Questie kennt die Quest nicht: nichts abblenden
        for id, list in pairs(frames) do
            for _, name in pairs(list) do
                local icon = _G[name]
                if icon and not icon.miniMapIcon and icon:IsShown() then
                    if id == questID then
                        local w, h = icon:GetSize()
                        grownIcons[icon] = { w, h }
                        icon:SetSize(w * 1.35, h * 1.35)
                    else
                        fadedIcons[icon] = icon:GetAlpha()
                        icon:SetAlpha(0.15)
                    end
                end
            end
        end
    end)
end

---------------------------------------------------------------------------
-- Detailansicht im Questlog offen: auf der Karte nur die Marker DIESER Quest (auch wenn sie nicht verfolgt wird),
-- ohne Questgeber-Ausrufezeichen. Zurück in der Übersicht wieder die Marker aller verfolgten Quests.
-- Umsetzung: Questies Abfrage "Marker dieser Quest zeigen?" wird ergänzt (ohne Questie-Dateien zu ändern),
-- danach zeichnet Questie seine Symbole neu.
---------------------------------------------------------------------------
local focusQuestID
local availableBeforeFocus

-- Questies Zeichenfunktionen müssen in einem Coroutine-Faden laufen (sie pausieren zwischendurch): jedes Bild weiter
local function RunThreaded(fn)
    local co = coroutine.create(fn)
    local function Step()
        local ok, err = coroutine.resume(co)
        if not ok then
            print(ns.ChatPrefix() .. ": Questie - " .. tostring(err))
        elseif coroutine.status(co) ~= "dead" then
            C_Timer.After(0, Step)
        end
    end
    Step()
end

local function WrapShouldShow()
    local questieQuest = Module("QuestieQuest")
    if questieQuest.fqWrapped or type(questieQuest.ShouldShowQuestNotes) ~= "function" then return end
    questieQuest.fqWrapped = true
    local original = questieQuest.ShouldShowQuestNotes
    questieQuest.ShouldShowQuestNotes = function(self, questId)
        if focusQuestID then return questId == focusQuestID end
        if original(self, questId) then return true end
        -- Quests, die nur unser Tracker verfolgt (über Blizzards Grenze hinaus, ns.IsQuestTracked), zählen für Questie
        -- sonst als "nicht verfolgt": es nimmt dann bei jedem Fortschritt die Quest aus den Tooltips (Zielanzeige am
        -- Mob/Gegenstand verschwindet nach einigen Kills, nach /reload kommt sie wieder)
        return ns.IsQuestTracked and ns.IsQuestTracked(questId) and true or false
    end
end

-- Die Ergänzung muss von Anfang an gelten (nicht erst beim ersten Öffnen der Questlog-Detailansicht): sobald Questie
-- fertig gestartet ist, einhängen
do
    local tries = 0
    local ticker
    ticker = C_Timer.NewTicker(2, function()
        tries = tries + 1
        if ns.HasQuestie() then
            ticker:Cancel()
            pcall(WrapShouldShow)
        elseif tries >= 60 then
            ticker:Cancel()
        end
    end)
end

local function RefreshQuestieIcons()
    RunThreaded(function()
        local questieQuest = Module("QuestieQuest")
        -- auch Marker einer nicht verfolgten Quest anlegen (Questie legt sie sonst erst beim Verfolgen an)
        if focusQuestID then
            local quest = Module("QuestieDB").GetQuest(focusQuestID)
            if quest then questieQuest:PopulateObjectiveNotes(quest) end
        end
        -- Questie 12.16 hat Show/HideQuestIcons in ein eigenes Modul MapIconVisibility verschoben (vorher an
        -- QuestieQuest; Fehler "attempt to call a nil value" im Chat, 2026-12-01) – beide Wege, je nach Version
        local visibility = type(questieQuest.ShowQuestIcons) ~= "function" and Module("MapIconVisibility") or nil
        if visibility and type(visibility.ShowQuestIcons) == "function" then
            visibility.ShowQuestIcons()
            visibility.HideQuestIcons()
        elseif type(questieQuest.ShowQuestIcons) == "function" then
            questieQuest:ShowQuestIcons()
            questieQuest:HideQuestIcons()
        end
    end)
end

function ns.QuestieFocusDetails(questID)
    if not ns.HasQuestie() then return end
    if questID == focusQuestID then return end
    local ok = pcall(WrapShouldShow)
    if not ok then return end
    local profile = _G.Questie.db.profile
    profile.hideUntrackedQuestsMapIcons = true -- (ohne das fragt Questie gar nicht nach)
    local wasFocused = focusQuestID ~= nil
    focusQuestID = questID
    -- Questgeber-"!" in der Detailansicht aus, danach wieder wie vorher
    if questID and not wasFocused then
        availableBeforeFocus = profile.enableAvailable
        if profile.enableAvailable then
            profile.enableAvailable = false
            Call(function() Module("QuestieQuest").ToggleAvailableQuests(false) end)
        end
    elseif not questID and wasFocused then
        if availableBeforeFocus then
            profile.enableAvailable = true
            Call(function() Module("QuestieQuest").ToggleAvailableQuests(true) end)
        end
        availableBeforeFocus = nil
    end
    RefreshQuestieIcons()
end

-- Beim Ausloggen/Neuladen während offener Detailansicht: Questgeber-Einstellung zurück
do
    local logout = CreateFrame("Frame")
    logout:RegisterEvent("PLAYER_LOGOUT")
    logout:SetScript("OnEvent", function()
        if focusQuestID and availableBeforeFocus and _G.Questie and _G.Questie.db then
            _G.Questie.db.profile.enableAvailable = true
        end
    end)
end

---------------------------------------------------------------------------
-- Questreihe aus Questies Datenbank: Vorquests (rückwärts) und Folgequests (vorwärts).
-- Rückgabe: Liste { questID, name, level } in Reihenfolge, oder nil (Questie fehlt / keine Reihe)
---------------------------------------------------------------------------
local chainCache = {} -- Questreihen ändern sich nicht: einmal berechnet, gemerkt (false = keine Reihe)
function ns.GetQuestChain(questID)
    if not ns.HasQuestie() or not questID then return nil end
    local cached = chainCache[questID]
    if cached ~= nil then return cached or nil end
    local result = ns.BuildQuestChain(questID)
    -- alle Quests der Reihe teilen sich dieselbe Liste
    if result then
        for _, entry in ipairs(result) do chainCache[entry.questID] = result end
    end
    chainCache[questID] = result or false
    return result
end

function ns.BuildQuestChain(questID)
    if not ns.HasQuestie() then return nil end
    local ok, chain = pcall(function()
        local db = Module("QuestieDB")
        local function Entry(id)
            return { questID = id, name = db.QueryQuestSingle(id, "name"), level = db.QueryQuestSingle(id, "questLevel"),
                requiredLevel = db.QueryQuestSingle(id, "requiredLevel"),
                objectives = db.QueryQuestSingle(id, "objectivesText") }
        end
        -- Vorgänger: bei "eine von mehreren" (preQuestSingle, oft verschiedene Zubringerquests) bevorzugt die,
        -- die man schon erledigt hat
        local function Previous(id)
            for _, key in ipairs({ "preQuestSingle", "preQuestGroup" }) do
                local list = db.QueryQuestSingle(id, key)
                if type(list) == "table" and list[1] then
                    for _, pre in ipairs(list) do
                        if C_QuestLog.IsQuestFlaggedCompleted(pre) then return pre end
                    end
                    return list[1]
                end
            end
        end
        local list, seen = { Entry(questID) }, { [questID] = true }
        local id = Previous(questID)
        while id and not seen[id] and #list < 15 do
            seen[id] = true
            table.insert(list, 1, Entry(id))
            id = Previous(id)
        end
        id = db.QueryQuestSingle(questID, "nextQuestInChain")
        while id and id ~= 0 and not seen[id] and #list < 25 do
            seen[id] = true
            table.insert(list, Entry(id))
            id = db.QueryQuestSingle(id, "nextQuestInChain")
        end
        return list
    end)
    if ok and chain and #chain > 1 then return chain end
end

-- Fehlende Vorquest: Kann man die Quest noch nicht annehmen, weil eine Vorquest fehlt, die Quest-ID der Vorquest,
-- die man als Nächstes machen kann (bei Ketten von Vorquests die früheste offene). nil = Quest ist annehmbar.
-- Questie: preQuestSingle = eine davon reicht, preQuestGroup = alle nötig.
function ns.GetMissingPrequest(questID)
    if not ns.HasQuestie() or not questID then return nil end
    local db = Module("QuestieDB")
    local function Done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) end
    local function Missing(id, depth)
        if depth > 10 then return nil end
        local candidate
        local single = db.QueryQuestSingle(id, "preQuestSingle")
        if type(single) == "table" and single[1] then
            local anyDone = false
            for _, pre in ipairs(single) do if Done(pre) then anyDone = true break end end
            if not anyDone then candidate = single[1] end
        end
        local group = db.QueryQuestSingle(id, "preQuestGroup")
        if not candidate and type(group) == "table" then
            for _, pre in ipairs(group) do
                if not Done(pre) then candidate = pre break end
            end
        end
        if not candidate then return nil end
        -- steht die Vorquest schon im Log, ist sie der nächste Schritt; sonst ggf. deren Vorquest
        if C_QuestLog.GetLogIndexForQuestID(candidate) then return candidate end
        return Missing(candidate, depth + 1) or candidate
    end
    return Missing(questID, 0)
end

-- Einzelheiten einer Quest, die (noch) nicht im Questlog steht – das Spiel liefert dafür nichts, Questies Datenbank
-- schon: Questziele mit Anzahl, Questgeber, Abgabe, Erfahrung, Geld. (Beschreibung und Gegenstände kennt sie nicht.)
function ns.GetQuestieQuestDetails(questID)
    if not ns.HasQuestie() then return nil end
    local ok, details = pcall(function()
        local db = Module("QuestieDB")
        local function Name(kind, id)
            local query = (kind == "npc" and db.QueryNPCSingle) or (kind == "object" and db.QueryObjectSingle)
                or db.QueryItemSingle
            return query and query(id, "name")
        end
        local result = { objectives = {}, name = db.QueryQuestSingle(questID, "name"),
            level = db.QueryQuestSingle(questID, "questLevel"), requiredLevel = db.QueryQuestSingle(questID, "requiredLevel"),
            objectivesText = db.QueryQuestSingle(questID, "objectivesText") }
        -- Ziele: [1] Gegner, [2] Objekte, [3] Gegenstände (je { id, text, anzahl })
        local objectives = db.QueryQuestSingle(questID, "objectives")
        if type(objectives) == "table" then
            for index, kind in ipairs({ "npc", "object", "item" }) do
                for _, entry in ipairs(objectives[index] or {}) do
                    local name = entry[2] or Name(kind, entry[1])
                    if name then
                        local count = tonumber(entry[3]) or 1
                        table.insert(result.objectives, name .. ": 0/" .. count)
                    end
                end
            end
        end
        -- Questgeber und Abgabe: erste bekannte Person (sonst Objekt/Gegenstand)
        local function FirstName(list)
            if type(list) ~= "table" then return nil end
            for index, kind in ipairs({ "npc", "object", "item" }) do
                local ids = list[index]
                if type(ids) == "table" and ids[1] then
                    local name = Name(kind, ids[1])
                    if name then return name end
                end
            end
        end
        result.starter = FirstName(db.QueryQuestSingle(questID, "startedBy"))
        result.finisher = FirstName(db.QueryQuestSingle(questID, "finishedBy"))
        local questXP = Module("QuestXP")
        if questXP and questXP.db and questXP.GetQuestLogRewardXP then
            result.xp = questXP:GetQuestLogRewardXP(questID)
        end
        if GetQuestLogRewardMoney then
            local okMoney, money = pcall(GetQuestLogRewardMoney, questID)
            if okMoney then result.money = money end
        end
        return result
    end)
    return ok and details or nil
end

-- Gegenstandsbelohnungen aus Questies Datenbank: Questie führt bei jedem Gegenstand, welche Quests ihn als
-- Belohnung geben ("questRewards"). Daraus wird einmal ein Verzeichnis Quest -> Gegenstände gebaut (im Hintergrund,
-- über mehrere Bilder verteilt). Feste Belohnung und Auswahl unterscheidet Questie dabei nicht.
local rewardIndex, rewardIndexState -- Verzeichnis; Stand nil (nicht begonnen) / "building" / "done"
local function BuildRewardIndex()
    rewardIndexState = "building"
    RunThreaded(function()
        local db = Module("QuestieDB")
        local index, count = {}, 0
        for itemID in pairs(db.ItemPointers or {}) do
            local quests = db.QueryItemSingle(itemID, "questRewards")
            if type(quests) == "table" then
                for _, questID in ipairs(quests) do
                    index[questID] = index[questID] or {}
                    table.insert(index[questID], itemID)
                end
            end
            count = count + 1
            if count % 400 == 0 then coroutine.yield() end
        end
        rewardIndex, rewardIndexState = index, "done"
        if ns.RequestDungeonRefresh then ns.RequestDungeonRefresh() end
    end)
end

function ns.GetQuestieRewardItems(questID)
    if not ns.HasQuestie() then return nil end
    if not rewardIndexState then pcall(BuildRewardIndex) end
    return rewardIndex and questID and rewardIndex[questID] or nil
end

-- Rufbelohnungen aus Questies Datenbank: Liste { factionID, amount }
function ns.GetQuestieReputation(questID)
    if not ns.HasQuestie() then return nil end
    local ok, list = pcall(function() return Module("QuestieDB").QueryQuestSingle(questID, "reputationReward") end)
    return ok and type(list) == "table" and list or nil
end

---------------------------------------------------------------------------
-- Questie-Kartenschalter fürs Rädchen im Questlog (ersetzen Blizzards Kartenmenü, das mit Questie nichts bewirkt)
---------------------------------------------------------------------------
function ns.GetQuestieMapToggles()
    if not ns.HasQuestie() or not (_G.Questie.db and _G.Questie.db.profile) then return nil end
    local profile = _G.Questie.db.profile
    local function Toggle(key, apply)
        return {
            checked = function() return profile[key] and true or false end,
            onClick = function() profile[key] = not profile[key]; Call(function() apply(profile[key]) end) end,
        }
    end
    local available = Toggle("enableAvailable", function(v) Module("QuestieQuest").ToggleAvailableQuests(v) end)
    local objectives = Toggle("enableObjectives", function(v) Module("QuestieQuest"):ToggleNotes(v) end)
    local turnins = Toggle("enableTurnins", function(v) Module("QuestieQuest").ToggleAvailableQuests(v) end)
    -- Niedrigstufige Quests: Questies Einstellung "alle zeigen" (2) bzw. "keine" (1)
    local lowLevel = {
        checked = function() return profile.lowLevelStyle == (_G.Questie.LOWLEVEL_ALL or 2) end,
        onClick = function()
            local all = _G.Questie.LOWLEVEL_ALL or 2
            profile.lowLevelStyle = (profile.lowLevelStyle == all) and (_G.Questie.LOWLEVEL_NONE or 1) or all
            Call(function()
                local availableQuests = Module("AvailableQuests")
                availableQuests.ResetLevelRequirementCache()
                availableQuests.CalculateAndDrawAll()
            end)
        end,
    }
    return { available = available, objectives = objectives, turnins = turnins, lowLevel = lowLevel }
end

---------------------------------------------------------------------------
-- Schutz: Ist Questie veraltet (andere Datenbank/Funktionen), darf ein Fehler darin nie ein Fehlerfenster
-- auslösen. Jede Questie-Abfrage läuft geschützt; beim ersten Fehler gibt es eine Chatmeldung und die
-- Questie-Anbindung wird für diese Sitzung abgeschaltet (alles läuft dann wie ohne Questie).
---------------------------------------------------------------------------
local questieBroken = false
local hasQuestie = ns.HasQuestie
function ns.HasQuestie()
    return not questieBroken and hasQuestie() and true or false
end

for _, key in ipairs({ "GetQuestieActions", "AddQuestieMenuItems", "QuestieHover", "QuestieFocusDetails",
    "GetQuestChain", "BuildQuestChain", "GetQuestieQuestDetails", "GetQuestieRewardItems",
    "GetQuestieReputation", "GetQuestieMapToggles", "ShowQuestieWowhead", "GetMissingPrequest" }) do
    local fn = ns[key]
    local function Finish(ok, ...)
        if ok then return ... end
        if not questieBroken then
            questieBroken = true
            print(ns.ChatPrefix() .. ": " .. ns.L("QUESTIE_BROKEN", tostring((...))))
        end
        return nil
    end
    ns[key] = function(...) return Finish(pcall(fn, ...)) end
end

---------------------------------------------------------------------------
-- Questgegenstände im Tooltip (mit Questie): zu welcher Quest ein Gegenstand gehört und ob man sie noch hat –
-- "Für: Quest" bzw. "Startet: Quest" mit Zustand (im Questlog / abgeschlossen / nicht im Questlog), darunter
-- Twinks mit derselben Quest (ForeverAlts). Den Fortschritt laufender Quests zeigt Questie selbst (nicht doppelt).
-- Nur echte Questgegenstände (Klasse "Quest") und Gegenstände, die eine Quest starten – Stoffe, Erze usw. gehören
-- zu vielen Quests und würden den Tooltip fluten. Einstellung "itemQuestTooltip" (Menü » Aussehen).
---------------------------------------------------------------------------
local MAX_ITEM_QUESTS = 4
local QUEST_ITEM_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12

local function QuestState(questID)
    if C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(questID) then return "log" end
    if C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then return "done" end
    return "missing"
end

local STATE_TEXT = {
    log = { "TIP_ITEM_INLOG", 0.3, 1, 0.3 },
    done = { "TIP_ITEM_DONE", 0.55, 0.55, 0.55 },
    missing = { "TIP_ITEM_MISSING", 1, 0.82, 0 },
}

local function AddAlts(tooltip, questID)
    local hub = _G.ForeverHub and _G.ForeverHub.UI
    local alts = hub and hub.API and hub.API.ForeverAlts
    if not (alts and alts.CharsWithQuest) then return end
    local ok, list = pcall(alts.CharsWithQuest, questID)
    if not ok or type(list) ~= "table" then return end
    for i, alt in ipairs(list) do
        if i > 3 then break end
        local state = alt.complete and ns.L("READY_TO_TURN_IN")
            or ((alt.total and alt.total > 0) and (alt.done .. "/" .. alt.total)) or ns.L("DETAIL_IN_LOG")
        tooltip:AddDoubleLine("   " .. (alt.coloredName or alt.name or "?"), state, 1, 1, 1, 0.7, 0.7, 0.7)
    end
end

-- Verzeichnis Gegenstand -> Quests aus Questies Quest-Daten: Gegenstand, den die Quest mitgibt (sourceItemId, z. B.
-- ein Horn zum Herbeirufen), weitere nötige Gegenstände (requiredSourceItems) und Gegenstands-Ziele (objectives[3]).
-- Questies Gegenstands-Feld "relatedQuests" kennt nur einen Teil davon. Einmal nach dem Login in Häppchen gebaut
-- (nur außerhalb des Kampfs), damit nichts ruckelt; bis dahin werden die Quests im eigenen Questlog direkt geprüft.
local itemIndex, indexing = nil, false
local function QuestItems(db, questID, add)
    local ok, src = pcall(db.QueryQuestSingle, questID, "sourceItemId")
    if ok and type(src) == "number" and src > 0 then add(src) end
    local okR, req = pcall(db.QueryQuestSingle, questID, "requiredSourceItems")
    if okR and type(req) == "table" then
        for _, item in ipairs(req) do if type(item) == "number" then add(item) end end
    end
    local okO, obj = pcall(db.QueryQuestSingle, questID, "objectives")
    if okO and type(obj) == "table" and type(obj[3]) == "table" then
        for _, entry in ipairs(obj[3]) do
            local item = type(entry) == "table" and entry[1] or entry
            if type(item) == "number" then add(item) end
        end
    end
end
local function BuildItemIndex()
    if itemIndex or indexing or not ns.HasQuestie() then return end
    local db = Module("QuestieDB")
    local all = db and db.QuestPointers
    if type(all) ~= "table" or not db.QueryQuestSingle then return end
    indexing = true
    local ids = {}
    for id in pairs(all) do ids[#ids + 1] = id end
    local index, pos = {}, 1
    local function Step()
        if InCombatLockdown() then C_Timer.After(2, Step) return end
        local last = math.min(#ids, pos + 299)
        for i = pos, last do
            local q = ids[i]
            QuestItems(db, q, function(item)
                local list = index[item]
                if not list then list = {} index[item] = list end
                list[#list + 1] = q
            end)
        end
        pos = last + 1
        if pos <= #ids then
            C_Timer.After(0, Step)
        else
            itemIndex, indexing = index, false
        end
    end
    Step()
end
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function()
        -- Questie braucht nach dem Login etwas, bis seine Datenbank bereit ist
        local tries = 0
        local function Try()
            tries = tries + 1
            if ns.HasQuestie() and ns.db and ns.db.itemQuestTooltip ~= false then
                pcall(BuildItemIndex)
            elseif tries < 20 then
                C_Timer.After(5, Try)
            end
        end
        C_Timer.After(8, Try)
    end)
end

-- Quests im eigenen Questlog, zu denen der Gegenstand gehört (sofort, auch bevor das Verzeichnis fertig ist)
local function LogQuestsWithItem(db, itemID)
    local out = {}
    if not (C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID then
            local hit = false
            QuestItems(db, info.questID, function(item) if item == itemID then hit = true end end)
            if hit then out[#out + 1] = info.questID end
        end
    end
    return out
end

local function AddItemQuestLines(tooltip, itemID)
    if not (ns.db and ns.db.itemQuestTooltip ~= false and ns.HasQuestie()) then return end
    if type(itemID) ~= "number" or (issecretvalue and issecretvalue(itemID)) then return end
    local db = Module("QuestieDB")
    if not (db and db.QueryItemSingle) then return end
    local okS, starts = pcall(db.QueryItemSingle, itemID, "startQuest")
    if not okS or starts == 0 then starts = nil end
    local classID = GetItemInfoInstant and select(6, GetItemInfoInstant(itemID))
    if not starts and classID ~= QUEST_ITEM_CLASS then return end
    local okR, related = pcall(db.QueryItemSingle, itemID, "relatedQuests")
    local quests, seen = {}, {}
    if starts then quests[1], seen[starts] = { id = starts, starts = true }, true end
    if not itemIndex then pcall(BuildItemIndex) end
    local sources = { LogQuestsWithItem(db, itemID), okR and related, itemIndex and itemIndex[itemID] }
    for i = 1, 3 do
        local source = sources[i]
        if type(source) == "table" then
            for _, id in ipairs(source) do
                if type(id) == "number" and not seen[id] then
                    seen[id] = true
                    quests[#quests + 1] = { id = id }
                end
            end
        end
    end
    if #quests == 0 then return end
    -- Startgegenstand zuerst, dann Quests im eigenen Questlog, danach offene, zuletzt abgeschlossene
    local RANK = { log = 1, missing = 2, done = 3 }
    for _, q in ipairs(quests) do q.state = QuestState(q.id) end
    table.sort(quests, function(a, b)
        if (a.starts or false) ~= (b.starts or false) then return a.starts and true or false end
        if RANK[a.state] ~= RANK[b.state] then return RANK[a.state] < RANK[b.state] end
        return a.id < b.id
    end)
    tooltip:AddLine(" ")
    for i, q in ipairs(quests) do
        if i > MAX_ITEM_QUESTS then
            tooltip:AddLine(ns.L("TIP_ITEM_MORE", #quests - MAX_ITEM_QUESTS), 0.55, 0.55, 0.55)
            break
        end
        local okN, name = pcall(db.QueryQuestSingle, q.id, "name")
        name = (okN and name) or (C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.id)) or ("Quest " .. q.id)
        local state = q.state
        local st = STATE_TEXT[state]
        local label = ns.L(q.starts and "TIP_ITEM_STARTS" or "TIP_ITEM_FOR") .. " " .. name
        if ns.db.showQuestIDs then label = label .. "  |cff6a6a6a#" .. q.id .. "|r" end
        local stateText = ns.L(q.starts and state == "missing" and "TIP_ITEM_NOTTAKEN" or st[1])
        tooltip:AddDoubleLine(label, stateText, 1, 0.82, 0, st[2], st[3], st[4])
        if state ~= "done" then AddAlts(tooltip, q.id) end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        local id = data and data.id
        if not id or (issecretvalue and issecretvalue(id)) then return end
        local ok, err = pcall(AddItemQuestLines, tooltip, id)
        if not ok and _G.ForeverHub and _G.ForeverHub.UI then
            _G.ForeverHub.UI.ReportError("ForeverQuests", "Questgegenstand-Tooltip", err)
        end
    end)
end
