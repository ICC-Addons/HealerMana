---------------------------------------------------------------------------
-- ICC-Addons theme
-- The shared look for every ICC-Addons window: flat dark panels, thin
-- borders, one gold accent. Every addon ships its own copy of this file;
-- keep the copies identical. Use it from your addon's code with:
--     local _, ns = ...
--     local T = ns.Theme
---------------------------------------------------------------------------
local _, ns = ...
local T = {}
ns.Theme = T
T.VERSION = 1

local max, min = math.max, math.min

T.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
T.WHITE = "Interface\\Buttons\\WHITE8X8"

T.C = {
    bg     = { 0.055, 0.055, 0.065, 0.97 }, -- window background
    side   = { 0.085, 0.085, 0.095, 1 },    -- sidebars and raised areas
    inset  = { 0, 0, 0, 0.25 },             -- panels inside a window
    border = { 0.24, 0.24, 0.27, 1 },
    accent = { 1.00, 0.78, 0.25 },          -- gold
    text   = { 0.92, 0.92, 0.92 },
    dim    = { 0.56, 0.56, 0.60 },
    good   = { 0.35, 0.85, 0.45 },
    bad    = { 1.00, 0.40, 0.35 },
}

-- Colour codes for text
T.DIM, T.ACCENT, T.GOOD, T.WARN, T.BAD, T.BLUE =
    "|cff8f8f99", "|cffffc740", "|cff59d973", "|cffff9933", "|cffff6659", "|cff8fb8e0"
T.CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t"

local C, WHITE, FONT = T.C, T.WHITE, T.FONT

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------
function T.Flat(f, bg, border)
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    local b = border or C.border
    f:SetBackdropBorderColor(b[1], b[2], b[3], b[4] or 1)
end

function T.Fill(parent, layer, color)
    local t = parent:CreateTexture(nil, layer)
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end

function T.FS(parent, size, color)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size or 12, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9)
    local c = color or C.text
    fs:SetTextColor(c[1], c[2], c[3])
    return fs
end

-- A 1px line across a frame, y from the top (or the bottom)
function T.Divider(parent, y, fromBottom, inset)
    local t = T.Fill(parent, "ARTWORK", C.border)
    t:SetHeight(1)
    local side = fromBottom and "BOTTOM" or "TOP"
    t:SetPoint(side .. "LEFT", inset or 1, y)
    t:SetPoint(side .. "RIGHT", -(inset or 1), y)
    return t
end

-- A darker panel inside a window
function T.Panel(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    T.Flat(f, C.inset)
    return f
end

-- Lets a frame be dragged; onStop(frame) runs after a drag (to save the position)
function T.MakeMovable(f, onStop)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if onStop then onStop(self) end
    end)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- A flat text button. Dims itself when disabled.
function T.TextButton(parent, label, size)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    T.Flat(b, { 1, 1, 1, 0.04 })
    b.label = T.FS(b, size or 11)
    b.label:SetPoint("CENTER")
    b.label:SetText(label)
    local hl = T.Fill(b, "HIGHLIGHT", { 1, 1, 1, 0.08 })
    hl:SetAllPoints()
    b:SetSize(b.label:GetStringWidth() + 20, 22)
    b:SetScript("OnDisable", function(self) self.label:SetTextColor(C.dim[1], C.dim[2], C.dim[3]); self:SetAlpha(0.6) end)
    b:SetScript("OnEnable", function(self) self.label:SetTextColor(C.text[1], C.text[2], C.text[3]); self:SetAlpha(1) end)
    function b:SetLabel(text) self.label:SetText(text) end
    return b
end

-- A flat "x" close button in a window's top-right corner
function T.CloseButton(parent, onClick)
    local b = T.TextButton(parent, "x", 14)
    b:SetSize(24, 24)
    b:SetPoint("TOPRIGHT", -12, -12)
    b:SetScript("OnClick", onClick or function() parent:Hide() end)
    return b
end

-- A chip: a small toggle button that shows whether it's selected
function T.MakeChip(parent)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    T.Flat(b, { 1, 1, 1, 0.04 })
    b:SetHeight(22)
    b.label = T.FS(b, 11)
    b.label:SetPoint("CENTER")
    local hl = T.Fill(b, "HIGHLIGHT", { 1, 1, 1, 0.06 })
    hl:SetAllPoints()
    function b:SetSelected(on)
        if on then
            self:SetBackdropColor(C.accent[1], C.accent[2], C.accent[3], 0.18)
            self:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1)
            self.label:SetTextColor(1, 0.9, 0.6)
        else
            self:SetBackdropColor(1, 1, 1, 0.04)
            self:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1)
            self.label:SetTextColor(C.text[1], C.text[2], C.text[3])
        end
    end
    function b:SetLabel(text)
        self.label:SetText(text)
        self:SetWidth(self.label:GetStringWidth() + 22)
    end
    return b
end

-- A checkbox: a small square with a gold fill when ticked, and a label.
-- Set cb.onClick = function(cb, checked) to react to clicks.
function T.MakeCheck(parent, label)
    local cb = CreateFrame("Button", nil, parent)
    cb:SetSize(16, 16)
    local box = CreateFrame("Frame", nil, cb, "BackdropTemplate")
    box:SetAllPoints()
    T.Flat(box, { 0, 0, 0, 0.4 })
    local tick = T.Fill(cb, "OVERLAY", C.accent)
    tick:SetPoint("TOPLEFT", 4, -4)
    tick:SetPoint("BOTTOMRIGHT", -4, 4)
    local hl = T.Fill(cb, "HIGHLIGHT", { 1, 1, 1, 0.12 })
    hl:SetAllPoints()
    cb.label = T.FS(cb, 12)
    cb.label:SetPoint("LEFT", cb, "RIGHT", 7, 0)
    cb.label:SetText(label or "")
    cb:SetHitRectInsets(0, -(cb.label:GetStringWidth() + 10), -3, -3)
    cb.checked = false
    tick:Hide()
    function cb:SetChecked(on)
        self.checked = on and true or false
        tick:SetShown(self.checked)
        box:SetBackdropBorderColor(on and C.accent[1] or C.border[1], on and C.accent[2] or C.border[2], on and C.accent[3] or C.border[3], 1)
    end
    function cb:GetChecked() return self.checked end
    function cb:SetLabel(text)
        self.label:SetText(text)
        self:SetHitRectInsets(0, -(self.label:GetStringWidth() + 10), -3, -3)
    end
    cb:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        if self.onClick then self.onClick(self, self.checked) end
    end)
    return cb
end

-- A slider: track, gold fill and thumb, with a title and the value on the right.
-- onChange(value) runs when the user moves it (not when you call SetValue
-- while slider.syncing is true).
function T.MakeSlider(parent, label, width, minV, maxV, suffix, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 38)
    local title = T.FS(holder, 12)
    title:SetPoint("TOPLEFT", 0, 0)
    title:SetText(label)
    local valueText = T.FS(holder, 12, C.accent)
    valueText:SetPoint("TOPRIGHT", 0, 0)

    local s = CreateFrame("Slider", nil, holder)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(width, 16)
    s:SetPoint("TOPLEFT", 0, -18)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)
    s:EnableMouseWheel(true)
    local track = T.Fill(s, "BACKGROUND", { 1, 1, 1, 0.08 })
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    local fill = T.Fill(s, "BORDER", C.accent)
    fill:SetPoint("LEFT", track, "LEFT")
    fill:SetHeight(4)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 0.9, 0.6, 1)
    thumb:SetSize(8, 14)
    s:SetThumbTexture(thumb)

    local function Show(v)
        valueText:SetText(v .. (suffix or ""))
        fill:SetWidth(max(1, width * (v - minV) / (maxV - minV)))
    end
    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v + 0.5)
        Show(v)
        if not holder.syncing and onChange then onChange(v) end
    end)
    s:SetScript("OnMouseWheel", function(self, delta) self:SetValue(self:GetValue() + delta) end)
    function holder:SetValue(v)
        self.syncing = true
        s:SetValue(v)
        Show(v)
        self.syncing = false
    end
    holder.slider = s
    return holder
end

-- A one-line text input in a dark box
function T.MakeInput(parent, height)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    T.Flat(box, { 0, 0, 0, 0.5 })
    box:SetHeight(height or 26)
    local e = CreateFrame("EditBox", nil, box)
    e:SetPoint("TOPLEFT", 8, -3)
    e:SetPoint("BOTTOMRIGHT", -8, 3)
    e:SetFont(FONT, 12, "")
    e:SetTextColor(C.text[1], C.text[2], C.text[3])
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function() box:SetBackdropBorderColor(C.accent[1], C.accent[2], C.accent[3], 1) end)
    e:SetScript("OnEditFocusLost", function() box:SetBackdropBorderColor(C.border[1], C.border[2], C.border[3], 1) end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() if e:IsEnabled() then e:SetFocus() end end)
    box.edit = e
    return box, e
end

---------------------------------------------------------------------------
-- Windows
---------------------------------------------------------------------------
-- A window with a header: icon, title, subtitle, close button and a line under it.
-- Returns the frame; f.icon, f.title, f.sub, f.close, f.headerHeight.
function T.MakeWindow(name, width, height, title, icon)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    T.Flat(f, C.bg)
    f:SetSize(width, height)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    if name then tinsert(UISpecialFrames, name) end -- Escape closes it

    f.headerHeight = 64
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 14, -14)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if icon then f.icon:SetTexture(icon) else f.icon:Hide() end
    f.title = T.FS(f, 17)
    if icon then
        f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 12, -1)
    else
        f.title:SetPoint("TOPLEFT", 16, -15)
    end
    f.title:SetText(title or "")
    f.sub = T.FS(f, 11, C.dim)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.close = T.CloseButton(f)
    T.Divider(f, -f.headerHeight)
    return f
end

-- Scroll area with mouse-wheel scrolling and a thin scrollbar.
-- Returns the ScrollFrame and its content frame (set the content's height).
function T.MakeScroll(parent, width)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(width, 1)
    sf:SetScrollChild(content)
    local track = T.Fill(parent, "ARTWORK", { 1, 1, 1, 0.04 })
    track:SetWidth(4)
    track:SetPoint("TOPLEFT", sf, "TOPRIGHT", 6, 0)
    track:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 6, 0)
    local thumb = T.Fill(parent, "OVERLAY", { 1, 1, 1, 0.28 })
    thumb:SetWidth(4)
    local function UpdateThumb()
        local range, h = sf:GetVerticalScrollRange(), sf:GetHeight()
        if range <= 0 or h <= 0 then thumb:Hide(); track:Hide(); return end
        track:Show(); thumb:Show()
        local th = max(24, h * h / (h + range))
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -((h - th) * sf:GetVerticalScroll() / range))
    end
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local v = self:GetVerticalScroll() - delta * 48
        self:SetVerticalScroll(max(0, min(v, self:GetVerticalScrollRange())))
    end)
    sf:SetScript("OnVerticalScroll", UpdateThumb)
    sf:SetScript("OnScrollRangeChanged", UpdateThumb)
    sf:SetScript("OnSizeChanged", UpdateThumb)
    sf.UpdateThumb = UpdateThumb
    return sf, content
end

-- Tooltip helper: title plus a wrapped white line
function T.Tip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
