-- HealerMana: shows your group's healers' mana % across the top of the screen.
-- Anyone under the low threshold (default 25%) is drawn bigger, red, and pulsing.
--
-- Forever uses "secret values": other players' mana comes back as a value addon
-- code may display but not compare or do math on. So nothing here ever reads the
-- number. Instead:
--   * the % text comes from UnitPowerPercent(..., CurveConstants.ScaleTo100) and
--     goes straight into SetText (allowed for secrets);
--   * "is it low?" is a curve that maps mana 0..1 to alpha 1 or 0. The game
--     evaluates it and SetAlpha accepts the secret result. Each healer has a
--     normal-size line and a big red line, and the curves show exactly one.
-- Same technique Platynator uses for its health/energy text.
--
-- Who counts as a healer:
--   "auto"  (default) - assigned HEALER roles if anyone has one, otherwise every
--                       Priest, Druid, Shaman and Paladin.
--   "role"  - only players with the HEALER role.
--   "class" - every Priest, Druid, Shaman and Paladin.

local ADDON = "HealerMana"
local PREFIX = "|cff33ff99HealerMana:|r "

local defaults = {
    threshold = 25,
    size      = 14,     -- normal font size
    lowSize   = 26,     -- font size when below threshold
    mode      = "auto", -- auto | role | class
    showSelf  = true,   -- include yourself if you're a healer
    showSolo  = true,   -- show yourself even when not in a group
    locked    = true,
    point     = { "TOP", "TOP", 0, -20 },
    pulse     = true,
}

local HEALER_CLASSES = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local SPACING = 18
local MAX_SLOTS = 40

local db
local testMode = false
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
holder:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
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
    return line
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
    s.normal = MakeLine(s.normalGroup, 14, 1, 1, 1)
    s.low = MakeLine(s.lowGroup, 26, 1, 0.13, 0.13)
    slots[i] = s
    return s
end

local function ApplyPosition()
    holder:ClearAllPoints()
    local p = db.point
    holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

local function ApplyLock()
    holder:EnableMouse(not db.locked)
    bg:SetShown(not db.locked)
    unlockLabel:SetShown(not db.locked)
end

local function ClassHex(class)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    local c = class and colors and colors[class]
    if c then
        return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
    end
    return "ffffffff"
end

-- Lay out one line: name then % to its right, centred in the slot.
local function PlaceLine(line, slot, size, nameText, nameW, pctW)
    line.name:SetFont(FONT, size, "OUTLINE")
    line.pct:SetFont(FONT, size, "OUTLINE")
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

local TEST = {
    { name = "Holypriest", class = "PRIEST",  pct = 92 },
    { name = "Treehugger", class = "DRUID",   pct = 48 },
    { name = "Totemguy",   class = "SHAMAN",  pct = 18 },
    { name = "Bubbles",    class = "PALADIN", state = "DEAD" },
}

------------------------------------------------------------------------
-- Layout (runs when the roster or settings change)
------------------------------------------------------------------------
local function Layout()
    healers = testMode and TEST or CollectHealers()
    local x, height = 6, 0
    for i, h in ipairs(healers) do
        local s = GetSlot(i)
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

    if #healers == 0 and db.locked then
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

local function UpdateValues()
    for i, h in ipairs(healers) do
        local s = slots[i]
        if testMode then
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
    "/hm unlock | lock - move the display",
    "/hm low <percent> - low-mana threshold (now %d%%)",
    "/hm size <n> | lowsize <n> - normal / low font size (now %d / %d)",
    "/hm mode auto | role | class - how healers are picked (now %s)",
    "/hm self on|off - include yourself; /hm solo on|off - show yourself when not grouped",
    "/hm pulse on|off - pulse low-mana names",
    "/hm test - toggle fake healers for previewing",
    "/hm reset - reset position and settings",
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
    elseif cmd == "self" then
        db.showSelf = arg ~= "off"; Print("Show yourself: " .. (db.showSelf and "on" or "off"))
    elseif cmd == "solo" then
        db.showSolo = arg ~= "off"; Print("Show when solo: " .. (db.showSolo and "on" or "off"))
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
            elseif i == 5 then line = line:format(db.mode) end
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
local options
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

local function AddHeader(parent, text, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", 18, y)
    fs:SetText(text)
    return fs
end

local function AddCheck(parent, label, tip, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", 16, y)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, tip and 6 or 1)
    fs:SetText(label)
    if tip then
        local t = cb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        t:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -2)
        t:SetText(tip)
    end
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Changed()
    end)
    function cb:Sync() self:SetChecked(get()) end
    controls[#controls + 1] = cb
    return cb
end

local function AddSlider(parent, label, y, minV, maxV, suffix, key)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 22, y)
    title:SetText(label)

    local valueText = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    valueText:SetPoint("TOPRIGHT", -26, y)

    local width = parent:GetWidth() - 52
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(width, 16)
    s:SetPoint("TOPLEFT", 22, y - 18)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)
    s:EnableMouseWheel(true)

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(0.15, 0.15, 0.15, 0.9)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(6)
    local fill = s:CreateTexture(nil, "BORDER")
    fill:SetColorTexture(0.2, 0.6, 1, 0.8)
    fill:SetPoint("LEFT", track, "LEFT")
    fill:SetHeight(6)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 0.82, 0, 1)
    thumb:SetSize(10, 16)
    s:SetThumbTexture(thumb)

    local function ShowValue(v)
        valueText:SetText(v .. suffix)
        fill:SetWidth(math.max(1, width * (v - minV) / (maxV - minV)))
    end

    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        ShowValue(v)
        if syncing or db[key] == v then return end
        db[key] = v
        Changed()
    end)
    s:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(self:GetValue() + delta)
    end)
    function s:Sync()
        self:SetValue(db[key])
        ShowValue(db[key])
    end
    controls[#controls + 1] = s
    return s
end

local function AddModeButtons(parent, y)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 22, y)
    title:SetText("Who counts as a healer")

    local modes = {
        { key = "auto",  text = "Auto",  tip = "Healer role if anyone has one set, otherwise healing classes." },
        { key = "role",  text = "Role",  tip = "Only players with the Healer role." },
        { key = "class", text = "Class", tip = "Every Priest, Druid, Shaman and Paladin." },
    }
    local desc = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    desc:SetPoint("TOPLEFT", 22, y - 48)
    desc:SetWidth(parent:GetWidth() - 44)
    desc:SetJustifyH("LEFT")

    local buttons = {}
    local w = (parent:GetWidth() - 44 - 12) / 3
    for i, m in ipairs(modes) do
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(w, 24)
        b:SetPoint("TOPLEFT", 22 + (i - 1) * (w + 6), y - 18)
        b:SetText(m.text)
        b:SetScript("OnClick", function()
            db.mode = m.key
            SyncOptions()
            Changed()
        end)
        buttons[i] = b
    end

    local ctl = {}
    function ctl:Sync()
        for i, m in ipairs(modes) do
            local selected = db.mode == m.key
            buttons[i]:SetEnabled(not selected) -- greyed-out button = current mode
            if selected then desc:SetText("Current: " .. m.text .. " - " .. m.tip) end
        end
    end
    controls[#controls + 1] = ctl
end

local function BuildOptions()
    local ok, f = pcall(CreateFrame, "Frame", "HealerManaOptions", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", "HealerManaOptions", UIParent, "BackdropTemplate")
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32, insets = { left = 8, right = 8, top = 8, bottom = 8 } })
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end
    f:SetSize(360, 560)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, "HealerManaOptions") -- Escape closes it

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -6)
    title:SetText("HealerMana Settings")

    local y = -36
    AddHeader(f, "Display", y)
    AddCheck(f, "Lock position", "Untick to drag the mana bar around", y - 20,
        function() return db.locked end, function(v) db.locked = v end)
    AddCheck(f, "Preview with test healers", "Four made-up healers, one on low mana", y - 54,
        function() return testMode end, function(v) testMode = v end)
    AddCheck(f, "Pulse low mana", nil, y - 88,
        function() return db.pulse end, function(v) db.pulse = v end)

    y = y - 126
    AddHeader(f, "Low mana", y)
    AddSlider(f, "Low mana threshold", y - 22, 1, 99, "%", "threshold")
    AddSlider(f, "Normal text size", y - 66, 8, 40, "", "size")
    AddSlider(f, "Low mana text size", y - 110, 8, 60, "", "lowSize")

    y = y - 160
    AddHeader(f, "Who to show", y)
    AddModeButtons(f, y - 22)
    AddCheck(f, "Include myself", nil, y - 96,
        function() return db.showSelf end, function(v) db.showSelf = v end)
    AddCheck(f, "Show myself when not in a group", nil, y - 124,
        function() return db.showSolo end, function(v) db.showSolo = v end)

    local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reset:SetSize(140, 24)
    reset:SetPoint("BOTTOMLEFT", 18, 14)
    reset:SetText("Reset to defaults")
    reset:SetScript("OnClick", function()
        ResetAll()
        SyncOptions()
        Refresh()
    end)

    local done = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    done:SetSize(100, 24)
    done:SetPoint("BOTTOMRIGHT", -18, 14)
    done:SetText("Done")
    done:SetScript("OnClick", function() f:Hide() end)

    f:SetScript("OnShow", SyncOptions)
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
    local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("HealerMana settings open in their own window (or type /hm).")
    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(220, 26)
    open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -12)
    open:SetText("Open HealerMana settings")
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
        OpenOptions()
    end)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "HealerMana")
    if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
end
