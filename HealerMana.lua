-- HealerMana: shows your group's healers' mana across the top of the screen.
-- Two styles:
--   "tiles" (default) - each healer's class icon with a fill that drains as their
--                       mana drops, and the % on top.
--   "text"            - name and mana % as text.
-- Anyone under the low threshold (default 25%) is drawn bigger, red, and pulsing.
--
-- Forever uses "secret values": other players' mana comes back as a value addon
-- code may display but not compare or do math on. So nothing here ever reads the
-- number. Instead:
--   * the % text comes from UnitPowerPercent(..., CurveConstants.ScaleTo100) and
--     goes straight into SetText (allowed for secrets);
--   * the tile fill is a StatusBar; SetValue takes the same secret %;
--   * "is it low?" is a curve that maps mana 0..1 to alpha 1 or 0. The game
--     evaluates it and SetAlpha accepts the secret result. Each healer has a
--     normal version and a big red version (line or tile), and the curves show
--     exactly one.
-- Same technique Platynator uses for its health/energy text.
--
-- Who counts as a healer:
--   "auto"  (default) - assigned HEALER roles if anyone has one, otherwise every
--                       Priest, Druid, Shaman and Paladin.
--   "role"  - only players with the HEALER role.
--   "class" - every Priest, Druid, Shaman and Paladin.

local ADDON = "HealerMana"
local T = select(2, ...).Theme -- shared ICC-Addons theme (Theme.lua)
local PREFIX = "|cff33ff99HealerMana:|r "

local defaults = {
    style     = "tiles", -- tiles | text
    scale     = 100,     -- overall size in %
    tileSize  = 40,      -- tile size in pixels (the low-mana tile is 30% bigger)
    threshold = 25,
    size      = 14,     -- normal font size
    lowSize   = 26,     -- font size when below threshold
    mode      = "auto", -- auto | role | class
    showSelf  = true,   -- include yourself if you're a healer
    showSolo  = true,   -- show yourself even when not in a group
    locked    = true,
    point     = { "TOP", "TOP", 0, -20 },
    pulse     = true,
    drinking  = true,   -- show a cup on healers who are drinking
}

local HEALER_CLASSES = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local SPACING = 18      -- between healers in text style
local TILE_SPACING = 8  -- between healers in tile style
local LOW_TILE_SCALE = 1.3
local WHITE = "Interface\\Buttons\\WHITE8x8"
local MAX_SLOTS = 40
local DRINK_ICON = "Interface\\Icons\\INV_Drink_07"
-- Buff names that mean "sitting down to drink"
local DRINK_BUFFS = { ["Drink"] = true, ["Food & Drink"] = true, ["Refreshment"] = true }

local db
local testMode = false   -- /hm test or the settings checkbox
local previewing = false -- showing test healers right now (test mode, or settings open while solo)
local options            -- the settings window, built the first time it's opened
local healers = {} -- current list: { unit=, name=, class= }

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

-- Returns v unless it's a secret value (which we must not compare or branch on).
local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Call(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    return Plain(v)
end

------------------------------------------------------------------------
-- Curves: mana fraction (0..1) -> alpha for the normal and low lines
------------------------------------------------------------------------
local lowCurve, normalCurve

local function BuildCurves()
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return end
    local t = db.threshold / 100
    local edge = math.max(t - 0.0001, 0)
    lowCurve = lowCurve or C_CurveUtil.CreateCurve()
    normalCurve = normalCurve or C_CurveUtil.CreateCurve()
    lowCurve:ClearPoints()
    normalCurve:ClearPoints()
    -- Below threshold: low line visible, normal line hidden. Above: the reverse.
    lowCurve:AddPoint(0, 1);    lowCurve:AddPoint(edge, 1)
    lowCurve:AddPoint(t, 0);    lowCurve:AddPoint(1, 0)
    normalCurve:AddPoint(0, 0); normalCurve:AddPoint(edge, 0)
    normalCurve:AddPoint(t, 1); normalCurve:AddPoint(1, 1)
end

------------------------------------------------------------------------
-- Display
------------------------------------------------------------------------
local holder = CreateFrame("Frame", "HealerManaFrame", UIParent)
holder:SetSize(200, 30)
holder:SetMovable(true)
holder:SetClampedToScreen(true)
holder:RegisterForDrag("LeftButton")
holder:SetScript("OnDragStart", function(self) if self.unlocked then self:StartMoving() end end)
holder:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.point = { p, rp, x, y }
end)

local bg = holder:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.35)
bg:Hide()

local unlockLabel = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
unlockLabel:SetPoint("BOTTOM", holder, "TOP", 0, 2)
unlockLabel:SetText("HealerMana - drag to move, /hm lock when done")
unlockLabel:Hide()

-- Measures plain (non-secret) text only, for laying out slots.
local measurer = holder:CreateFontString(nil, "OVERLAY")
measurer:SetFont(FONT, 14, "OUTLINE")
measurer:Hide()

local function TextWidth(text, size)
    measurer:SetFont(FONT, size, "OUTLINE")
    measurer:SetText(text)
    return measurer:GetStringWidth() or 0
end

local function MakeLine(parent, size, r, g, b)
    local line = {}
    line.name = parent:CreateFontString(nil, "OVERLAY")
    line.name:SetFont(FONT, size, "OUTLINE")
    line.name:SetShadowOffset(1, -1)
    line.pct = parent:CreateFontString(nil, "OVERLAY")
    line.pct:SetFont(FONT, size, "OUTLINE")
    line.pct:SetShadowOffset(1, -1)
    line.pct:SetTextColor(r, g, b)
    line.drink = parent:CreateTexture(nil, "OVERLAY")
    line.drink:SetTexture(DRINK_ICON)
    line.drink:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    line.drink:SetPoint("RIGHT", line.name, "LEFT", -3, 0)
    line.drink:Hide()
    return line
end

-- A tile: class icon, a StatusBar fill over it that drains with mana, the %
-- in the middle and the name underneath.
local BACKDROP = BackdropTemplateMixin and "BackdropTemplate" or nil

local function MakeTile(parent, low)
    local t = CreateFrame("Frame", nil, parent, BACKDROP)
    if t.SetBackdrop then
        t:SetBackdrop({ edgeFile = WHITE, edgeSize = low and 3 or 2 })
    end
    t.icon = t:CreateTexture(nil, "BACKGROUND")
    t.icon:SetPoint("TOPLEFT", 2, -2)
    t.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    t.bar = CreateFrame("StatusBar", nil, t)
    t.bar:SetAllPoints(t.icon)
    t.bar:SetOrientation("VERTICAL")
    t.bar:SetStatusBarTexture(WHITE)
    t.bar:SetMinMaxValues(0, 100)
    t.bar:SetValue(0)
    t.pct = t.bar:CreateFontString(nil, "OVERLAY")
    t.pct:SetFont(FONT, 12, "OUTLINE")
    t.pct:SetPoint("CENTER", t.icon, "CENTER", 0, 0)
    t.name = t:CreateFontString(nil, "OVERLAY")
    t.name:SetFont(FONT, 10, "OUTLINE")
    t.name:SetPoint("TOP", t, "BOTTOM", 0, -2)
    t.name:SetWordWrap(false)
    t.drink = t.bar:CreateTexture(nil, "OVERLAY", nil, 2)
    t.drink:SetTexture(DRINK_ICON)
    t.drink:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.drink:SetPoint("TOPRIGHT", t, "TOPRIGHT", 4, 4)
    t.drink:Hide()
    return t
end

local slots = {}

local function GetSlot(i)
    local s = slots[i]
    if s then return s end
    s = CreateFrame("Frame", nil, holder)
    s.normalGroup = CreateFrame("Frame", nil, s)
    s.normalGroup:SetAllPoints()
    s.lowGroup = CreateFrame("Frame", nil, s) -- pulsing happens on this frame
    s.lowGroup:SetAllPoints()
    s.lowGroup:SetFrameLevel(s.normalGroup:GetFrameLevel() + 5)
    s.normal = MakeLine(s.normalGroup, 14, 1, 1, 1)
    s.low = MakeLine(s.lowGroup, 26, 1, 0.13, 0.13)
    s.tileN = MakeTile(s.normalGroup, false)
    s.tileL = MakeTile(s.lowGroup, true)
    slots[i] = s
    return s
end

local function ShowStyle(s, tiles)
    s.normal.name:SetShown(not tiles); s.normal.pct:SetShown(not tiles)
    s.low.name:SetShown(not tiles);    s.low.pct:SetShown(not tiles)
    s.tileN:SetShown(tiles);           s.tileL:SetShown(tiles)
end

local function ApplyPosition()
    holder:ClearAllPoints()
    local p = db.point
    holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- The display can be dragged when it's unlocked (/hm unlock) or while the settings window is open.
local function IsUnlocked()
    return not db.locked or (options ~= nil and options:IsShown())
end

local function ApplyLock()
    local u = IsUnlocked()
    holder.unlocked = u
    holder:EnableMouse(u)
    bg:SetShown(u)
    unlockLabel:SetShown(u)
    unlockLabel:SetText(db.locked and "HealerMana - drag to move"
        or "HealerMana - drag to move, /hm lock when done")
end

local function ApplyScale()
    holder:SetScale((db.scale or 100) / 100)
end

local function ClassColor(class)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    return (class and colors and colors[class]) or { r = 1, g = 1, b = 1 }
end

local function ClassHex(class)
    local c = ClassColor(class)
    return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

local CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

local function SetClassIcon(tex, class)
    local atlas = class and ("classicon-" .. class:lower())
    if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        tex:SetAtlas(atlas)
    elseif class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
        tex:SetTexture(CLASS_SHEET)
        tex:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
    else
        tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

-- Size, colour and place one tile (normal or low) for a healer.
local function SetupTile(t, slot, h, size, low, width)
    t:SetSize(size, size)
    t:ClearAllPoints()
    t:SetPoint("TOP", slot, "TOP", 0, -2)
    SetClassIcon(t.icon, h.class)
    local c = ClassColor(h.class)
    if low then
        t.bar:SetStatusBarColor(1, 0.13, 0.13, 0.55)
        if t.SetBackdropBorderColor then t:SetBackdropBorderColor(1, 0.13, 0.13, 1) end
    else
        t.bar:SetStatusBarColor(c.r, c.g, c.b, 0.5)
        if t.SetBackdropBorderColor then t:SetBackdropBorderColor(c.r, c.g, c.b, 0.9) end
    end
    t.pct:SetFont(FONT, math.max(9, math.floor(size * 0.3)), "OUTLINE")
    local cup = math.max(12, math.floor(size * 0.42))
    t.drink:SetSize(cup, cup)
    t.name:SetFont(FONT, low and 12 or 10, "OUTLINE")
    t.name:SetWidth(width)
    t.name:SetText("|c" .. ClassHex(h.class) .. h.name .. "|r")
end

-- Lay out one line: name then % to its right, centred in the slot.
local function PlaceLine(line, slot, size, nameText, nameW, pctW)
    line.name:SetFont(FONT, size, "OUTLINE")
    line.pct:SetFont(FONT, size, "OUTLINE")
    line.drink:SetSize(size, size)
    line.name:SetText(nameText)
    local total = nameW + 4 + pctW
    line.name:ClearAllPoints()
    line.name:SetPoint("TOPLEFT", slot, "TOP", -total / 2, -4)
    line.pct:ClearAllPoints()
    line.pct:SetPoint("TOPLEFT", line.name, "TOPRIGHT", 4, 0)
end

------------------------------------------------------------------------
-- Finding healers (roster only; never touches mana values)
------------------------------------------------------------------------
local function Role(unit)
    return Call(UnitGroupRolesAssigned, unit) or "NONE"
end

local function CollectHealers()
    local inGroup = Call(IsInGroup) or false
    local units = {}
    if not inGroup then
        if db.showSolo then units[1] = "player" end
    elseif Call(IsInRaid) then
        for i = 1, MAX_SLOTS do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end

    local present = {}
    for _, u in ipairs(units) do
        if Call(UnitExists, u) and (db.showSelf or not inGroup or not Call(UnitIsUnit, u, "player")) then
            present[#present + 1] = u
        end
    end

    local useRoles = db.mode == "role"
    if db.mode == "auto" then
        for _, u in ipairs(present) do
            if Role(u) == "HEALER" then useRoles = true break end
        end
    end

    local list = {}
    for _, u in ipairs(present) do
        local _, class = UnitClass(u)
        class = Plain(class)
        local isHealer
        if useRoles then isHealer = Role(u) == "HEALER" else isHealer = class and HEALER_CLASSES[class] end
        if isHealer then
            list[#list + 1] = { unit = u, name = Plain(UnitName(u)) or u, class = class }
        end
    end
    return list
end

-- True if the unit has a drinking buff. Aura names can be secret values in
-- combat; those are skipped (nobody drinks in combat anyway).
local function IsDrinking(unit)
    local getAura = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local ok, result = pcall(function()
        for i = 1, 40 do
            local name
            if getAura then
                local aura = getAura(unit, i, "HELPFUL")
                if not aura then return false end
                name = Plain(aura.name)
            elseif UnitBuff then
                local n = UnitBuff(unit, i)
                if not n then return false end
                name = Plain(n)
            else
                return false
            end
            if name and DRINK_BUFFS[name] then return true end
        end
        return false
    end)
    return ok and result or false
end

local function ShowDrinking(s, on)
    on = on and db.drinking and true or false
    local tiles = db.style == "tiles"
    s.tileN.drink:SetShown(on and tiles); s.tileL.drink:SetShown(on and tiles)
    s.normal.drink:SetShown(on and not tiles); s.low.drink:SetShown(on and not tiles)
end

local TEST = {
    { name = "Holypriest", class = "PRIEST",  pct = 92 },
    { name = "Treehugger", class = "DRUID",   pct = 48, drinking = true },
    { name = "Totemguy",   class = "SHAMAN",  pct = 18 },
    { name = "Bubbles",    class = "PALADIN", state = "DEAD" },
}

------------------------------------------------------------------------
-- Layout (runs when the roster or settings change)
------------------------------------------------------------------------
local function LayoutTiles()
    local sizeN = db.tileSize
    local sizeL = math.floor(db.tileSize * LOW_TILE_SCALE + 0.5)
    local w = math.max(sizeL, sizeN + 16)  -- room for the name under the tile
    local height = sizeL + 20
    local x = 6
    for i, h in ipairs(healers) do
        local s = GetSlot(i)
        ShowStyle(s, true)
        SetupTile(s.tileN, s, h, sizeN, false, w)
        SetupTile(s.tileL, s, h, sizeL, true, w)
        s:SetSize(w, height)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
        s:Show()
        x = x + w + TILE_SPACING
    end
    return x - TILE_SPACING + 6, height
end

local function Layout()
    local real = CollectHealers()
    previewing = testMode or (#real == 0 and options ~= nil and options:IsShown())
    healers = previewing and TEST or real
    if db.style == "tiles" then
        local width, height = LayoutTiles()
        for i = #healers + 1, #slots do slots[i]:Hide() end
        if #healers == 0 and not IsUnlocked() then
            holder:Hide()
        else
            holder:Show()
            holder:SetSize(math.max(width, 120), math.max(height, 24))
        end
        return
    end
    local x, height = 6, 0
    for i, h in ipairs(healers) do
        local s = GetSlot(i)
        ShowStyle(s, false)
        local nameText = "|c" .. ClassHex(h.class) .. h.name .. "|r"
        local wN = TextWidth(h.name, db.size)
        local wL = TextWidth(h.name, db.lowSize)
        local pN = TextWidth("OFFLINE", db.size)  -- widest thing the % slot shows
        local pL = TextWidth("100%", db.lowSize)
        PlaceLine(s.normal, s, db.size, nameText, wN, pN)
        PlaceLine(s.low, s, db.lowSize, nameText, wL, pL)
        local w = math.max(wN + 4 + pN, wL + 4 + pL)
        s:SetSize(w, db.lowSize + 10)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
        s:Show()
        x = x + w + SPACING
        height = math.max(height, db.lowSize + 10)
    end
    for i = #healers + 1, #slots do slots[i]:Hide() end

    if #healers == 0 and not IsUnlocked() then
        holder:Hide()
    else
        holder:Show()
        holder:SetSize(math.max(x - SPACING + 6, 120), math.max(height, 24))
    end
end

------------------------------------------------------------------------
-- Values (runs every 0.25s)
------------------------------------------------------------------------
local function ShowState(s, text)
    s.normal.pct:SetText("|cff888888" .. text .. "|r")
    s.normal.name:SetAlpha(1); s.normal.pct:SetAlpha(1)
    s.low.name:SetAlpha(0);    s.low.pct:SetAlpha(0)
end

-- Tile style ----------------------------------------------------------------
local barWarned = false

-- pct may be a secret value: it's only ever handed to SetValue / SetText.
local function SetTileValue(t, pct)
    local ok = pcall(t.bar.SetValue, t.bar, pct)
    if not ok then
        t.bar:SetValue(0)
        if not barWarned then
            barWarned = true
            Print("This game client won't let addons fill bars with other players' mana. Use /hm style text for now.")
        end
    end
end

local function ShowTileState(s, text)
    for _, t in ipairs({ s.tileN, s.tileL }) do
        t.bar:SetValue(0)
        t.icon:SetDesaturated(true)
        t.pct:SetText("|cffaaaaaa" .. text .. "|r")
    end
    s.tileN:SetAlpha(1); s.tileL:SetAlpha(0)
end

local function UpdateTiles()
    for i, h in ipairs(healers) do
        local s = slots[i]
        if previewing and h.state then
            ShowTileState(s, h.state)
        elseif previewing then
            local low = h.pct < db.threshold
            for _, t in ipairs({ s.tileN, s.tileL }) do
                t.icon:SetDesaturated(false)
                t.bar:SetValue(h.pct)
                t.pct:SetText(h.pct)
            end
            s.tileN:SetAlpha(low and 0 or 1); s.tileL:SetAlpha(low and 1 or 0)
        elseif Call(UnitIsConnected, h.unit) == false then
            ShowTileState(s, "OFF")
        elseif Call(UnitIsDeadOrGhost, h.unit) then
            ShowTileState(s, "DEAD")
        elseif UnitPowerPercent and CurveConstants and lowCurve then
            -- Secret-safe path: the values below are never inspected, only handed to widgets.
            local pct = UnitPowerPercent(h.unit, MANA, nil, CurveConstants.ScaleTo100)
            local text = string.format("%d", pct)
            for _, t in ipairs({ s.tileN, s.tileL }) do
                t.icon:SetDesaturated(false)
                SetTileValue(t, pct)
                t.pct:SetText(text)
            end
            s.tileN:SetAlpha(UnitPowerPercent(h.unit, MANA, nil, normalCurve))
            s.tileL:SetAlpha(UnitPowerPercent(h.unit, MANA, nil, lowCurve))
        else
            ShowTileState(s, "--")
        end
    end
end

-- Text style ------------------------------------------------------------------
local function UpdateDrinking()
    for i, h in ipairs(healers) do
        local s = slots[i]
        if previewing then
            ShowDrinking(s, h.drinking)
        else
            ShowDrinking(s, db.drinking and h.unit and not Call(UnitIsDeadOrGhost, h.unit) and IsDrinking(h.unit))
        end
    end
end

local function UpdateValues()
    UpdateDrinking()
    if db.style == "tiles" then return UpdateTiles() end
    for i, h in ipairs(healers) do
        local s = slots[i]
        if previewing then
            if h.state then
                ShowState(s, h.state)
            else
                local low = h.pct < db.threshold
                s.normal.pct:SetText(h.pct .. "%")
                s.low.pct:SetText(h.pct .. "%")
                s.normal.name:SetAlpha(low and 0 or 1); s.normal.pct:SetAlpha(low and 0 or 1)
                s.low.name:SetAlpha(low and 1 or 0);    s.low.pct:SetAlpha(low and 1 or 0)
            end
        elseif Call(UnitIsConnected, h.unit) == false then
            ShowState(s, "OFFLINE")
        elseif Call(UnitIsDeadOrGhost, h.unit) then
            ShowState(s, "DEAD")
        elseif UnitPowerPercent and CurveConstants and lowCurve then
            -- Secret-safe path: the values below are never inspected, only handed to widgets.
            local pct = UnitPowerPercent(h.unit, MANA, nil, CurveConstants.ScaleTo100)
            local text = string.format("%d%%", pct)
            s.normal.pct:SetText(text)
            s.low.pct:SetText(text)
            local aNormal = UnitPowerPercent(h.unit, MANA, nil, normalCurve)
            local aLow = UnitPowerPercent(h.unit, MANA, nil, lowCurve)
            s.normal.name:SetAlpha(aNormal); s.normal.pct:SetAlpha(aNormal)
            s.low.name:SetAlpha(aLow);       s.low.pct:SetAlpha(aLow)
        else
            ShowState(s, "--")
        end
    end
end

------------------------------------------------------------------------
-- Update loop
------------------------------------------------------------------------
local sinceUpdate, pulseClock = 0, 0
holder:SetScript("OnUpdate", function(_, elapsed)
    if not db then return end
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate >= 0.25 then
        sinceUpdate = 0
        UpdateValues()
    end
    pulseClock = pulseClock + elapsed
    local a = db.pulse and (0.55 + 0.45 * math.abs(math.sin(pulseClock * 4))) or 1
    for i = 1, #healers do slots[i].lowGroup:SetAlpha(a) end
end)

local function Refresh()
    if not db then return end
    ApplyScale()
    ApplyLock()
    BuildCurves()
    Layout()
    UpdateValues()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ROLES_ASSIGNED")
events:RegisterEvent("UNIT_NAME_UPDATE")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HealerManaDB = HealerManaDB or {}
        db = HealerManaDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                db[k] = type(v) == "table" and CopyTable(v) or v
            end
        end
        ApplyPosition()
        ApplyLock()
    end
    Refresh()
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
local HELP = {
    "/hm - open the settings window (/hm help for commands)",
    "/hm unlock | lock - move the display (it can also be dragged while settings are open)",
    "/hm low <percent> - low-mana threshold (now %d%%)",
    "/hm size <n> | lowsize <n> - normal / low font size (now %d / %d)",
    "/hm mode auto | role | class - how healers are picked (now %s)",
    "/hm self on|off - include yourself; /hm solo on|off - show yourself when not grouped",
    "/hm pulse on|off - pulse low-mana names",
    "/hm drink on|off - show a cup on healers who are drinking",
    "/hm test - toggle fake healers for previewing",
    "/hm reset - reset position and settings",
    "/hm style tiles | text - class icon tiles or plain text (now %s)",
    "/hm tilesize <n> - tile size in pixels (now %d)",
    "/hm scale <percent> - overall size, 50-200 (now %d%%)",
}

SLASH_HEALERMANA1 = "/hm"
SLASH_HEALERMANA2 = "/healermana"
SlashCmdList.HEALERMANA = function(input)
    if not db then return end
    local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    arg = arg:lower()
    local n = tonumber(arg)

    if cmd == "" or cmd == "config" or cmd == "options" then
        HealerMana_ToggleOptions()
        return
    elseif cmd == "unlock" then
        db.locked = false; ApplyLock(); Print("Unlocked. Drag the bar, then /hm lock.")
    elseif cmd == "lock" then
        db.locked = true; ApplyLock(); Print("Locked.")
    elseif cmd == "low" and n then
        db.threshold = math.max(1, math.min(99, n)); Print("Low threshold: " .. db.threshold .. "%")
    elseif cmd == "size" and n then
        db.size = math.max(8, math.min(40, n)); Print("Normal size: " .. db.size)
    elseif cmd == "lowsize" and n then
        db.lowSize = math.max(8, math.min(60, n)); Print("Low size: " .. db.lowSize)
    elseif cmd == "mode" and (arg == "auto" or arg == "role" or arg == "class") then
        db.mode = arg; Print("Mode: " .. arg)
    elseif cmd == "style" and (arg == "tiles" or arg == "text") then
        db.style = arg; Print("Style: " .. arg)
    elseif cmd == "tilesize" and n then
        db.tileSize = math.max(24, math.min(80, n)); Print("Tile size: " .. db.tileSize)
    elseif cmd == "scale" and n then
        db.scale = math.max(50, math.min(200, n)); Print("Overall size: " .. db.scale .. "%")
    elseif cmd == "self" then
        db.showSelf = arg ~= "off"; Print("Show yourself: " .. (db.showSelf and "on" or "off"))
    elseif cmd == "solo" then
        db.showSolo = arg ~= "off"; Print("Show when solo: " .. (db.showSolo and "on" or "off"))
    elseif cmd == "drink" or cmd == "drinking" then
        db.drinking = arg ~= "off"; Print("Drinking cup: " .. (db.drinking and "on" or "off"))
    elseif cmd == "pulse" then
        db.pulse = arg ~= "off"; Print("Pulse: " .. (db.pulse and "on" or "off"))
    elseif cmd == "test" then
        testMode = not testMode; Print("Test mode " .. (testMode and "on" or "off") .. ".")
    elseif cmd == "reset" then
        for k in pairs(db) do db[k] = nil end
        for k, v in pairs(defaults) do db[k] = type(v) == "table" and CopyTable(v) or v end
        ApplyPosition(); ApplyLock(); Print("Reset to defaults.")
    else
        for i, line in ipairs(HELP) do
            if i == 3 then line = line:format(db.threshold)
            elseif i == 4 then line = line:format(db.size, db.lowSize)
            elseif i == 5 then line = line:format(db.mode)
            elseif i == 11 then line = line:format(db.style)
            elseif i == 12 then line = line:format(db.tileSize)
            elseif i == 13 then line = line:format(db.scale) end
            Print(line)
        end
    end
    Refresh()
end

------------------------------------------------------------------------
-- Settings window (/hm, or Options > AddOns > HealerMana)
-- Plain frames and stock button/checkbox templates only; no dropdown menus,
-- which taint shared UI state on this client.
------------------------------------------------------------------------
local syncing = false -- true while controls are being set from db
local controls = {}

local function ResetAll()
    for k in pairs(db) do db[k] = nil end
    for k, v in pairs(defaults) do db[k] = type(v) == "table" and CopyTable(v) or v end
    ApplyPosition()
    ApplyLock()
end

local function Changed()
    if syncing then return end
    ApplyLock()
    Refresh()
end

local function SyncOptions()
    if not options or not db then return end
    syncing = true
    for _, c in ipairs(controls) do c:Sync() end
    syncing = false
end

-- Settings window controls, built with the shared ICC-Addons theme (Theme.lua)
local PAD = 18
local CONTENT_W = 360 - 2 * PAD

local function AddHeader(parent, text, y)
    local fs = T.FS(parent, 13, T.C.accent)
    fs:SetPoint("TOPLEFT", PAD, y)
    fs:SetText(text)
    local line = T.Fill(parent, "ARTWORK", T.C.border)
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -PAD, 0)
    return fs
end

local function AddCheck(parent, label, tip, y, get, set)
    local cb = T.MakeCheck(parent, label)
    cb:SetPoint("TOPLEFT", PAD, y)
    if tip then
        local t = T.FS(parent, 11, T.C.dim)
        t:SetPoint("TOPLEFT", cb.label, "BOTTOMLEFT", 0, -3)
        t:SetText(tip)
    end
    cb.onClick = function(_, checked)
        set(checked)
        Changed()
    end
    function cb:Sync() self:SetChecked(get()) end
    controls[#controls + 1] = cb
    return cb
end

local function AddSlider(parent, label, y, minV, maxV, suffix, key)
    local s = T.MakeSlider(parent, label, CONTENT_W, minV, maxV, suffix, function(v)
        if syncing or db[key] == v then return end
        db[key] = v
        Changed()
    end)
    s:SetPoint("TOPLEFT", PAD, y)
    function s:Sync() self:SetValue(db[key]) end
    controls[#controls + 1] = s
    return s
end

-- A row of chips that picks one value for db[key]; the gold chip is the current one.
local function AddChoiceButtons(parent, y, label, key, modes)
    local title = T.FS(parent, 12)
    title:SetPoint("TOPLEFT", PAD, y)
    title:SetText(label)

    local desc = T.FS(parent, 11, T.C.dim)
    desc:SetPoint("TOPLEFT", PAD, y - 46)
    desc:SetWidth(CONTENT_W)
    desc:SetJustifyH("LEFT")

    local chips = {}
    local w = (CONTENT_W - 6 * (#modes - 1)) / #modes
    for i, m in ipairs(modes) do
        local b = T.MakeChip(parent)
        b.label:SetText(m.text)
        b:SetWidth(w)
        b:SetPoint("TOPLEFT", PAD + (i - 1) * (w + 6), y - 18)
        b:SetScript("OnClick", function()
            db[key] = m.key
            SyncOptions()
            Changed()
        end)
        chips[i] = b
    end

    local ctl = {}
    function ctl:Sync()
        for i, m in ipairs(modes) do
            local selected = db[key] == m.key
            chips[i]:SetSelected(selected)
            if selected then desc:SetText(m.tip) end
        end
    end
    controls[#controls + 1] = ctl
end

local function BuildOptions()
    local f = T.MakeWindow("HealerManaOptions", 360, 766, "HealerMana", "Interface\\Icons\\INV_Potion_76")
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    T.MakeMovable(f)
    f.sub:SetText("Drag the display to move it while this is open")
    f:Hide()

    local y = -80
    AddHeader(f, "Display", y)
    AddSlider(f, "Overall size", y - 24, 50, 200, "%", "scale")
    AddCheck(f, "Preview with test healers", "Four made-up healers, one on low mana", y - 74,
        function() return testMode end, function(v) testMode = v end)
    AddCheck(f, "Pulse low mana", nil, y - 112,
        function() return db.pulse end, function(v) db.pulse = v end)
    AddCheck(f, "Show a cup when a healer is drinking", nil, y - 138,
        function() return db.drinking end, function(v) db.drinking = v end)

    y = y - 170
    AddHeader(f, "Style", y)
    AddChoiceButtons(f, y - 24, "How mana is shown", "style", {
        { key = "tiles", text = "Tiles", tip = "Class icons that drain as mana drops." },
        { key = "text",  text = "Text",  tip = "Names and mana % as text." },
    })
    AddSlider(f, "Tile size", y - 92, 24, 80, "", "tileSize")

    y = y - 142
    AddHeader(f, "Low mana", y)
    AddSlider(f, "Low mana threshold", y - 24, 1, 99, "%", "threshold")
    AddSlider(f, "Text size (Text style)", y - 70, 8, 40, "", "size")
    AddSlider(f, "Low mana text size (Text style)", y - 116, 8, 60, "", "lowSize")

    y = y - 166
    AddHeader(f, "Who to show", y)
    AddChoiceButtons(f, y - 24, "Who counts as a healer", "mode", {
        { key = "auto",  text = "Auto",  tip = "Healer role if anyone has one set, otherwise healing classes." },
        { key = "role",  text = "Role",  tip = "Only players with the Healer role." },
        { key = "class", text = "Class", tip = "Every Priest, Druid, Shaman and Paladin." },
    })
    AddCheck(f, "Include myself", nil, y - 94,
        function() return db.showSelf end, function(v) db.showSelf = v end)
    AddCheck(f, "Show myself when not in a group", nil, y - 120,
        function() return db.showSolo end, function(v) db.showSolo = v end)

    T.Divider(f, 50, true)
    local reset = T.TextButton(f, "Reset all")
    reset:SetSize(90, 24)
    reset:SetPoint("BOTTOMLEFT", PAD, 14)
    reset:SetScript("OnClick", function()
        ResetAll()
        SyncOptions()
        Refresh()
    end)

    local resetPos = T.TextButton(f, "Reset position")
    resetPos:SetSize(116, 24)
    resetPos:SetPoint("LEFT", reset, "RIGHT", 6, 0)
    resetPos:SetScript("OnClick", function()
        db.point = CopyTable(defaults.point)
        ApplyPosition()
    end)

    local done = T.TextButton(f, "Done")
    done:SetSize(80, 24)
    done:SetPoint("BOTTOMRIGHT", -PAD, 14)
    done.label:SetTextColor(T.C.accent[1], T.C.accent[2], T.C.accent[3])
    done:SetBackdropBorderColor(T.C.accent[1], T.C.accent[2], T.C.accent[3], 0.6)
    done:SetScript("OnClick", function() f:Hide() end)

    -- While the window is open the display can be dragged, and shows test
    -- healers if you're not in a group, so you can see what you're placing.
    f:SetScript("OnShow", function() SyncOptions(); Refresh() end)
    f:SetScript("OnHide", function() Refresh() end)
    return f
end

local function OpenOptions()
    options = options or BuildOptions()
    options:Show()
end

function HealerMana_ToggleOptions()
    if not db then return end
    options = options or BuildOptions()
    options:SetShown(not options:IsShown())
end

-- Keep the window in step when settings change from slash commands.
hooksecurefunc(SlashCmdList, "HEALERMANA", function() SyncOptions() end)

-- Entry in the game's Options > AddOns list that opens the window.
if type(Settings) == "table" and type(Settings.RegisterCanvasLayoutCategory) == "function" then
    local panel = CreateFrame("Frame")
    local text = T.FS(panel, 13)
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("HealerMana settings open in their own window (or type /hm).")
    local open = T.TextButton(panel, "Open HealerMana settings", 12)
    open:SetSize(220, 26)
    open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
        OpenOptions()
    end)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "HealerMana")
    if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
end

-- ICC-Addons minimap button (see Theme.lua)
select(2, ...).Theme.AddLauncher({
    name = "HealerMana",
    icon = "Interface\\Icons\\INV_Potion_76",
    desc = "Your healers' mana at the top of the screen",
    onClick = function() SlashCmdList.HEALERMANA("") end,
})
