--[[
  ChatFilterXOptions.lua - options panel for ChatFilterX (WoW 3.3.5a).
  Interface -> AddOns -> ChatFilterX.
  Created by Sorcher @ Icecrown
]]

local Addon = ChatFilterX
local refreshing = false
local content
local LayoutChannelRows
local widgets = {}
local UpdateLayout

local function CF()
    return Addon and Addon.ChatFilter
end

local function Print(msg)
    Addon.Print(msg)
end

-- WoW edit boxes show "|" escape codes, so pipes are doubled for display and undone on read.
local function ToEdit(text)
    return (string.gsub(tostring(text or ""), "|", "||"))
end
local function FromEdit(text)
    return (string.gsub(tostring(text or ""), "||", "|"))
end

---------------------------------------------------------------------------
-- Layout helpers
-- Every element is anchored vertically to the BOTTOM of the element above it,
-- so wrapped text always gets its real height (GetStringHeight is unreliable
-- before the panel is shown).
-- 3.3.5a quirk: a FontString anchored on both its left and right side without
-- SetWidth is kept to ONE line and truncated with "...". Wrapping FontStrings
-- therefore use a single TOPLEFT anchor plus an explicit SetWidth (recomputed
-- from the visible width when the panel is shown or resized), and no height.
---------------------------------------------------------------------------
local flowParent, flowPrev, flowPrevLeft
local sizedTexts = {}   -- { fs, base, indent, margin }: widths refreshed on show/resize
local ApplyTextWidths

local function FlowStart(parent)
    flowParent, flowPrev = parent, nil
end

local function FlowBelow(obj, left, right, gap)
    obj:ClearAllPoints()
    if flowPrev then
        obj:SetPoint("TOPLEFT", flowPrev, "BOTTOMLEFT", left - (flowPrevLeft or 0), -(gap or 6))
    else
        obj:SetPoint("TOPLEFT", flowParent, "TOPLEFT", left, -4)
    end
    if right then
        -- Only frames and textures are stretched to the right edge (never FontStrings).
        obj:SetPoint("RIGHT", flowParent, "RIGHT", right, 0)
    end
    flowPrev, flowPrevLeft = obj, left
    return obj
end

local function WrapText(fs, base, indent, margin)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then
        fs:SetWordWrap(true)
    end
    if fs.SetNonSpaceWrap then
        fs:SetNonSpaceWrap(false)
    end
    sizedTexts[#sizedTexts + 1] = { fs = fs, base = base, indent = indent, margin = margin or 12 }
    return fs
end

local function SectionHeader(text)
    local fs = flowParent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    FlowBelow(fs, 8, nil, 14)
    local line = flowParent:CreateTexture(nil, "ARTWORK")
    line:SetTexture("Interface\\Buttons\\WHITE8X8")
    line:SetVertexColor(0.4, 0.4, 0.45, 0.6)
    line:SetHeight(1)
    FlowBelow(line, 8, -8, 3)
    return fs
end

-- Bold label with a grey description below it.
local function OptionLabel(title, desc)
    local t = flowParent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    t:SetText(title)
    t:SetJustifyH("LEFT")
    FlowBelow(t, 12, nil, 10)
    local d
    if desc and desc ~= "" then
        d = WrapText(flowParent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall"), "content", 12, 12)
        d:SetText(desc)
        FlowBelow(d, 12, nil, 3)
    end
    return t, d
end

-- Checkbox with its label on the right and a grey description below.
local function OptionCheck(name, title, desc, onClick)
    local check = CreateFrame("CheckButton", name, flowParent, "InterfaceOptionsCheckButtonTemplate")
    check:SetWidth(26)
    check:SetHeight(26)
    FlowBelow(check, 8, nil, 6)
    local label = _G[check:GetName() .. "Text"]
    if label then
        label:SetText(title)
        label:ClearAllPoints()
        label:SetPoint("LEFT", check, "RIGHT", 0, 1)
        label:SetJustifyH("LEFT")
        sizedTexts[#sizedTexts + 1] = { fs = label, base = "content", indent = 34, margin = 12 }
    end
    if desc and desc ~= "" then
        local d = WrapText(flowParent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall"), "content", 34, 12)
        d:SetText(desc)
        FlowBelow(d, 34, nil, 0)
    end
    check:SetScript("OnClick", function(self)
        if refreshing then
            return
        end
        onClick(self:GetChecked() and true or false)
    end)
    return check
end

local function SmallButton(parent, name, text, w)
    local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    b:SetWidth(w or 70)
    b:SetHeight(22)
    b:SetText(text)
    return b
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local panel = CreateFrame("Frame", "ChatFilterXOptionsPanel", UIParent)
panel.name = "ChatFilterX"
panel:Hide()
Addon.optionsPanel = panel

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("ChatFilterX")

local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
WrapText(subtitle, "panel", 16, 24)
subtitle:SetText("Chat spam filters with custom rules and chat buttons. /cfx help for commands.")

local scroll = CreateFrame("ScrollFrame", "ChatFilterXScroll", panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", -8, -10)
scroll:SetPoint("BOTTOMRIGHT", -30, 44)   -- leave room for the Update button

content = CreateFrame("Frame", "ChatFilterXScrollChild", scroll)
content:SetWidth(340)
content:SetHeight(800)
scroll:SetScrollChild(content)

local function FitContentWidth()
    local w = scroll:GetWidth() or 0
    if w < 200 then
        w = (panel:GetWidth() or 0) - 38
    end
    if w >= 200 then
        content:SetWidth(w)
    end
end

---------------------------------------------------------------------------
-- Shared text popup (button rules, global list, export/import, log)
---------------------------------------------------------------------------
local popup = CreateFrame("Frame", "ChatFilterXPopup", UIParent)
popup:SetWidth(460)
popup:SetHeight(260)
popup:SetPoint("CENTER")
popup:SetFrameStrata("DIALOG")
popup:SetToplevel(true)
popup:SetMovable(true)
popup:SetResizable(true)
popup:SetMinResize(340, 220)
popup:SetMaxResize(900, 700)
popup:SetClampedToScreen(true)
popup:EnableMouse(true)
popup:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
popup:Hide()
Addon.popup = popup

local titleBar = CreateFrame("Frame", nil, popup)
titleBar:SetPoint("TOPLEFT", 12, -12)
titleBar:SetPoint("TOPRIGHT", -12, -12)
titleBar:SetHeight(24)
titleBar:EnableMouse(true)
titleBar:RegisterForDrag("LeftButton")
titleBar:SetScript("OnDragStart", function()
    popup:StartMoving()
end)
titleBar:SetScript("OnDragStop", function()
    popup:StopMovingOrSizing()
end)
local popupTitle = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
popupTitle:SetPoint("CENTER", titleBar, "CENTER", 0, 0)



local popupHint = WrapText(popup:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"), "popup", 18, 22)
popupHint:SetPoint("TOPLEFT", popup, "TOPLEFT", 18, -38)

local editBg = CreateFrame("Frame", nil, popup)
editBg:SetPoint("TOPLEFT", popupHint, "BOTTOMLEFT", -2, -8)
editBg:SetPoint("RIGHT", popup, "RIGHT", -16, 0)
editBg:SetPoint("BOTTOM", popup, "BOTTOM", 0, 44)
editBg:SetBackdrop({
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
editBg:SetBackdropColor(0, 0, 0, 0.85)
editBg:SetBackdropBorderColor(0.45, 0.45, 0.5, 1)
local popupScroll = CreateFrame("ScrollFrame", "ChatFilterXPopupScroll", editBg, "UIPanelScrollFrameTemplate")
popupScroll:SetPoint("TOPLEFT", 6, -6)
popupScroll:SetPoint("BOTTOMRIGHT", -26, 6)

local popupEdit = CreateFrame("EditBox", "ChatFilterXPopupEdit", popupScroll)
popupEdit:SetMultiLine(true)
popupEdit:SetAutoFocus(false)
popupEdit:SetFontObject(ChatFontNormal)
popupEdit:SetMaxLetters(0)   -- no limit: a full 50-line log and large exports must fit
popupEdit:SetWidth(390)
popupEdit:SetHeight(200)
popupEdit:SetTextColor(1, 1, 1)
popupScroll:SetScrollChild(popupEdit)
popupEdit:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    popup:Hide()
end)
popupEdit:SetScript("OnCursorChanged", function(self, x, y, w, h)
    local top = popupScroll:GetVerticalScroll()
    local height = popupScroll:GetHeight()
    y = -(y or 0)
    if y < top then
        popupScroll:SetVerticalScroll(y)
    elseif y + (h or 0) > top + height then
        popupScroll:SetVerticalScroll(y + (h or 0) - height)
    end
end)
editBg:EnableMouse(true)
editBg:SetScript("OnMouseDown", function()
    popupEdit:SetFocus()
end)

-- Esc closes the popup through the game's own special-frame list; no key bindings are touched.
local function RegisterSpecial(name)
    if type(UISpecialFrames) ~= "table" then
        return
    end
    for i = 1, #UISpecialFrames do
        if UISpecialFrames[i] == name then
            return
        end
    end
    table.insert(UISpecialFrames, name)
end
RegisterSpecial("ChatFilterXPopup")

local popupCancel = SmallButton(popup, nil, "Close", 80)
popupCancel:SetPoint("BOTTOMLEFT", 16, 16)
popupCancel:SetScript("OnClick", function()
    popup:Hide()
end)

local popupSave = SmallButton(popup, nil, "Save", 80)
popupSave:SetPoint("LEFT", popupCancel, "RIGHT", 8, 0)

local grip = CreateFrame("Button", nil, popup)
grip:SetWidth(16)
grip:SetHeight(16)
grip:SetPoint("BOTTOMRIGHT", -6, 6)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function()
    popup:StartSizing("BOTTOMRIGHT")
end)
grip:SetScript("OnMouseUp", function()
    popup:StopMovingOrSizing()
end)
popup:SetScript("OnSizeChanged", function(self, w)
    popupEdit:SetWidth(math.max(200, (w or 460) - 70))
    ApplyTextWidths()
end)


-- mode: "button" | "global" | "export" | "import" | "log"
local function OpenPopup(mode, titleText, hint, text, onSave)
    popup.mode = mode
    popup.onSave = onSave
    popupTitle:SetText(titleText)
    popupHint:SetText(hint or "")
    popupEdit:SetText(ToEdit(text))
    popupScroll:SetVerticalScroll(0)
    if onSave then
        popupSave:SetText(mode == "import" and "Import" or "Save")
        popupSave:Show()
    else
        popupSave:Hide()
    end
    popup:Show()
    popupEdit:SetWidth(math.max(200, (popup:GetWidth() or 460) - 70))
    if mode == "export" or mode == "log" then
        popupEdit:HighlightText()
    end
    popupEdit:SetFocus()
end
Addon.OpenPopup = OpenPopup

popupSave:SetScript("OnClick", function()
    local fn = popup.onSave
    local text = FromEdit(popupEdit:GetText())
    popupEdit:ClearFocus()
    popup:Hide()
    if fn then
        fn(text)
    end
end)


local RULE_HINT = "Commas separate rules. + = AND, | = OR, !word = NOT, =word = whole word. New lines work like commas."

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------
FlowStart(content)
SectionHeader("Chat filter")

widgets.enable = OptionCheck("ChatFilterXEnable", "Enable chat filters",
    "Master switch: when off, nothing is hidden (global list, buttons, duplicate throttle and Dalaran hiding all pause).",
    function(on) CF():SetEnabled(on) end)

local _, globalDesc = OptionLabel("Global filter list", "Lines matching any rule are hidden. " .. RULE_HINT)
local summary = WrapText(content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"), "content", 12, 12)
FlowBelow(summary, 12, nil, 6)
widgets.summary = summary

local editGlobal = SmallButton(content, "ChatFilterXEditGlobal", "Edit list..", 90)
FlowBelow(editGlobal, 12, nil, 8)
local globalScope = SmallButton(content, "ChatFilterXGlobalScope", "Channels: All", 130)
globalScope:SetPoint("LEFT", editGlobal, "RIGHT", 8, 0)
widgets.globalScope = globalScope

local function RefreshSummary()
    local api = CF()
    local text = api:GetText()
    local short = text
    if string.len(short) > 90 then
        short = string.sub(short, 1, 87) .. "..."
    end
    summary:SetText(api:RuleCount() .. " rules: |cffbbbbbb" .. ToEdit(short) .. "|r")
    globalScope:SetText("Channels: " .. api:ScopeLabel(api:GetGlobalScope()))
end

editGlobal:SetScript("OnClick", function()
    OpenPopup("global", "Global filter list", RULE_HINT, CF():GetText(), function(text)
        local n = CF():SaveText(text)
        Print("global filter list saved (" .. n .. " rules).")
        RefreshSummary()
    end)
end)
globalScope:SetScript("OnClick", function()
    local api = CF()
    api:SetGlobalScope(api:NextScope(api:GetGlobalScope()))
    RefreshSummary()
end)

widgets.opposite = OptionCheck("ChatFilterXOpposite", "Hide opposite faction in Dalaran",
    "Hides chat in the other faction's languages while you are in Dalaran.",
    function(on) CF():SetHideOpposite(on) end)

widgets.whitelist = OptionCheck("ChatFilterXWhitelist", "Never filter friends, guild, party and raid",
    "Messages and whispers from these players are always shown. Guild, officer, party, raid and battleground chat is never filtered.",
    function(on) CF():SetWhitelist(on) end)

widgets.whispers = OptionCheck("ChatFilterXWhispers", "Filter whispers from strangers",
    "Applies the global list and chat buttons to whispers.",
    function(on) CF():SetFilterWhispers(on) end)

SectionHeader("Chat buttons")
local _, buttonsDesc = OptionLabel("Buttons on the chat tabs",
    "Order, name, Filter.. (rules), channel scope, then Save (or Okay to save every row; Cancel drops unsaved edits). Grey button = matches hidden, green = shown. Clear the name and Save to remove.")
local rowPool = {}

-- Each row keeps its own unsaved edits (name, order, rules, scope) until Save / Okay (saved) or Cancel (dropped).
local function SaveChatRow(holder)
    local api = CF()
    local nameText = holder.name:GetText() or ""
    local index = holder.uid and api:IndexOfUid(holder.uid) or nil
    local status = api:SaveChannel(index, holder.order:GetText(), nameText, holder.filterText or "", holder.scope)
    holder.order:ClearFocus()
    holder.name:ClearFocus()
    if status == "saved" then
        holder.dirty = false
        Print(Addon.Esc(nameText) .. " filter saved.")
    elseif status == "deleted" then
        holder.dirty = false
        Print("chat button removed.")
    elseif status == "need" then
        Print("enter a name (what you typed is kept).")
    elseif status == "full" then
        Print("12 chat buttons max.")
    end
    LayoutChannelRows()
end

local function CreateChannelRow(i)
    local holder = CreateFrame("Frame", nil, content)
    holder:SetHeight(22)
    holder:SetPoint("RIGHT", content, "RIGHT", -4, 0)
    local orderEdit = CreateFrame("EditBox", "ChatFilterXRow" .. i .. "Order", holder, "InputBoxTemplate")
    orderEdit:SetAutoFocus(false)
    orderEdit:SetWidth(24)
    orderEdit:SetHeight(20)
    orderEdit:SetPoint("LEFT", holder, "LEFT", 4, 0)
    orderEdit:SetMaxLetters(2)
    orderEdit:SetNumeric(true)
    local nameEdit = CreateFrame("EditBox", "ChatFilterXRow" .. i .. "Name", holder, "InputBoxTemplate")
    nameEdit:SetAutoFocus(false)
    nameEdit:SetWidth(76)
    nameEdit:SetHeight(20)
    nameEdit:SetPoint("LEFT", orderEdit, "RIGHT", 8, 0)
    nameEdit:SetMaxLetters(24)
    local filterBtn = SmallButton(holder, "ChatFilterXRow" .. i .. "Filter", "Filter..", 60)
    filterBtn:SetPoint("LEFT", nameEdit, "RIGHT", 6, 0)
    local scopeBtn = SmallButton(holder, "ChatFilterXRow" .. i .. "Scope", "All", 72)
    scopeBtn:SetPoint("LEFT", filterBtn, "RIGHT", 4, 0)
    local saveBtn = SmallButton(holder, "ChatFilterXRow" .. i .. "Save", "Save", 48)
    saveBtn:SetPoint("LEFT", scopeBtn, "RIGHT", 4, 0)
    local function clearFocus()
        orderEdit:ClearFocus()
        nameEdit:ClearFocus()
    end
    local function markDirty()
        if not holder.loading then
            holder.dirty = true
        end
    end
    orderEdit:SetScript("OnEscapePressed", clearFocus)
    nameEdit:SetScript("OnEscapePressed", clearFocus)
    orderEdit:SetScript("OnTextChanged", markDirty)
    nameEdit:SetScript("OnTextChanged", markDirty)
    orderEdit:SetScript("OnEnterPressed", function() SaveChatRow(holder) end)
    nameEdit:SetScript("OnEnterPressed", function() SaveChatRow(holder) end)
    filterBtn:SetScript("OnClick", function()
        local text = holder.filterText or ""
        if text == "" then
            text = CF():DefaultFilter(nameEdit:GetText() or "") or ""
        end
        local label = nameEdit:GetText() or ""
        OpenPopup("button", "Filter: " .. (label ~= "" and label or "new button"), RULE_HINT, text, function(newText)
            holder.filterText = newText
            holder.dirty = true
            SaveChatRow(holder)
        end)
    end)
    scopeBtn:SetScript("OnClick", function()
        holder.scope = CF():NextScope(holder.scope)
        scopeBtn:SetText(CF():ScopeLabel(holder.scope))
        holder.dirty = true   -- kept until Save / Okay
    end)
    scopeBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Channel scope")
        GameTooltip:AddLine("Click to cycle: All, Trade, Global, General, LFG/Other, Say/Yell, Whispers. Press Save (or Okay) to keep it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    scopeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    saveBtn:SetScript("OnClick", function() SaveChatRow(holder) end)
    holder.order = orderEdit
    holder.name = nameEdit
    holder.scopeBtn = scopeBtn
    return holder
end

-- Everything below the button rows lives in one holder that moves with the row count.
local lower = CreateFrame("Frame", "ChatFilterXLowerSection", content)
lower:SetHeight(400)
local lowerLast

FlowStart(lower)
SectionHeader("Anti-spam")
widgets.throttle = OptionCheck("ChatFilterXThrottle", "Throttle duplicated messages",
    "Hides repeats of the same line from the same player for the time window (the window starts at the first copy). Punctuation and spacing are ignored, numbers count. Very short replies, whispers and group channels are never throttled.",
    function(on) CF():SetThrottleDupes(on) end)

-- OptionsSliderTemplate draws its label above the bar, so leave room for it.
local slider = CreateFrame("Slider", "ChatFilterXWindow", lower, "OptionsSliderTemplate")
slider:SetWidth(220)
slider:SetHeight(16)
FlowBelow(slider, 40, nil, 24)
slider:SetMinMaxValues(0, 600)
slider:SetValueStep(5)
_G[slider:GetName() .. "Low"]:SetText("0s")
_G[slider:GetName() .. "High"]:SetText("600s")
slider:SetScript("OnValueChanged", function(self, value)
    value = math.floor((value or 0) / 5 + 0.5) * 5
    _G[self:GetName() .. "Text"]:SetText("Duplicate window: " .. value .. "s")
    if not refreshing then
        CF():SetThrottleWindow(value)
    end
end)
widgets.slider = slider

SectionHeader("Tools")
OptionLabel("Test a chat line", "Runs the line through the live filters as a message from a stranger in every channel type and shows where it would be hidden.")
local testEdit = CreateFrame("EditBox", "ChatFilterXTestEdit", lower, "InputBoxTemplate")
testEdit:SetAutoFocus(false)
testEdit:SetHeight(20)
testEdit:SetMaxLetters(255)
FlowBelow(testEdit, 18, nil, 8)
local testBtn = SmallButton(lower, "ChatFilterXTestButton", "Test", 60)
-- The edit box is sized by the section; the button sits just right of it (no two-way anchors).
testBtn:ClearAllPoints()
testBtn:SetPoint("RIGHT", lower, "RIGHT", -8, 0)
testBtn:SetPoint("CENTER", testEdit, "CENTER", 0, 0)
testEdit:SetPoint("RIGHT", lower, "RIGHT", -76, 0)

local testResult = WrapText(lower:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"), "content", 14, 12)
FlowBelow(testResult, 14, nil, 6)
testResult:SetText(" ")
local function RunTest()
    local blocked, result = CF():Test(FromEdit(testEdit:GetText()))
    if blocked then
        testResult:SetText("|cffff6060" .. ToEdit(result) .. "|r")
    else
        testResult:SetText("|cff60ff60" .. ToEdit(result) .. "|r")
    end
    testEdit:ClearFocus()
end
testBtn:SetScript("OnClick", RunTest)
testEdit:SetScript("OnEnterPressed", RunTest)
testEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
widgets.testEdit, widgets.testButton, widgets.testResult = testEdit, testBtn, testResult

local logBtn = SmallButton(lower, "ChatFilterXLogButton", "Log", 70)
FlowBelow(logBtn, 12, nil, 6)
local statsBtn = SmallButton(lower, "ChatFilterXStatsButton", "Stats", 70)
statsBtn:SetPoint("LEFT", logBtn, "RIGHT", 6, 0)
local exportBtn = SmallButton(lower, "ChatFilterXExportButton", "Export", 70)
exportBtn:SetPoint("LEFT", statsBtn, "RIGHT", 6, 0)
local importBtn = SmallButton(lower, "ChatFilterXImportButton", "Import", 70)
importBtn:SetPoint("LEFT", exportBtn, "RIGHT", 6, 0)
lowerLast = logBtn

logBtn:SetScript("OnClick", function()
    OpenPopup("log", "Hidden lines (newest first)", "Last 50 hidden lines this session: time, channel, sender, text and the reason.", CF():LogText())
end)
statsBtn:SetScript("OnClick", function()
    OpenPopup("log", "Session stats", "Hidden lines this session by filter.", table.concat(CF():StatsLines(), "\n"))
end)
exportBtn:SetScript("OnClick", function()
    OpenPopup("export", "Export", "Copy this text (Ctrl+C) to back up or share your global list and buttons.", CF():Export())
end)
importBtn:SetScript("OnClick", function()
    OpenPopup("import", "Import", "Paste ChatFilterX export text. Replaces the global list and, if included, all buttons.", "", function(text)
        local ok, msg = CF():Import(text)
        Print(msg)
        if ok and Addon.RefreshWidgets then
            Addon.RefreshWidgets(true)
        end
    end)
end)
widgets.log, widgets.stats, widgets.export, widgets.import = logBtn, statsBtn, exportBtn, importBtn


ApplyTextWidths = function()
    local widths = {
        content = content:GetWidth() or 340,
        panel = panel:GetWidth() or 400,
        popup = popup:GetWidth() or 460,
    }
    for i = 1, #sizedTexts do
        local e = sizedTexts[i]
        local w = (widths[e.base] or 340) - e.indent - e.margin
        if w < 80 then
            w = 80
        end
        e.fs:SetWidth(w)
    end
end

local function SizeSections()
    local top, bottom = lower:GetTop(), lowerLast:GetBottom()
    if top and bottom and top > bottom then
        lower:SetHeight(top - bottom + 6)
    end
    top, bottom = content:GetTop(), lower:GetBottom()
    if top and bottom and top > bottom then
        content:SetHeight(top - bottom + 20)
    end
end

-- force = true drops every unsaved row edit and reloads the rows from the saved settings.
LayoutChannelRows = function(force)
    local api = CF()
    local pending = {}
    if not force then
        for i = 1, #rowPool do
            local r = rowPool[i]
            if r:IsShown() and r.dirty then
                pending[r.uid or "new"] = {
                    order = r.order:GetText(), name = r.name:GetText(),
                    filterText = r.filterText, scope = r.scope,
                }
            end
        end
    end
    local list = api:GetChannels() or {}
    local n = #list
    if n < 12 then
        n = n + 1
        list[n] = { order = "", name = "", text = "", scope = "ALL" }
    end
    local prev = buttonsDesc
    for i = 1, n do
        local row = rowPool[i]
        if not row then
            row = CreateChannelRow(i)
            rowPool[i] = row
        end
        local data = list[i]
        local p = pending[data.uid or "new"]
        row.uid = data.uid
        row.loading = true
        if p then
            row.filterText = p.filterText or ""
            row.scope = p.scope or "ALL"
            row.order:SetText(p.order or "")
            row.name:SetText(p.name or "")
            row.dirty = true
        else
            row.filterText = data.text or ""
            row.scope = data.scope or "ALL"
            row.order:SetText((data.order == nil or data.order == "") and "" or tostring(data.order))
            row.name:SetText(data.name or "")
            row.dirty = false
        end
        row.loading = false
        row.scopeBtn:SetText(api:ScopeLabel(row.scope))
        row:ClearAllPoints()
        row:SetPoint("LEFT", content, "LEFT", 8, 0)
        row:SetPoint("RIGHT", content, "RIGHT", -4, 0)
        row:SetPoint("TOP", prev, "BOTTOM", 0, i == 1 and -8 or -4)
        prev = row
        row:Show()
    end
    for i = n + 1, #rowPool do
        rowPool[i]:Hide()
        rowPool[i].dirty = false
    end
    lower:ClearAllPoints()
    lower:SetPoint("LEFT", content, "LEFT", 0, 0)
    lower:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    lower:SetPoint("TOP", prev, "BOTTOM", 0, -4)
    SizeSections()
end
Addon.LayoutChannelRows = LayoutChannelRows

UpdateLayout = function(force)
    FitContentWidth()
    ApplyTextWidths()
    LayoutChannelRows(force)
    SizeSections()
end

local function RefreshWidgets(force)
    force = force == true
    local api = CF()
    refreshing = true
    widgets.enable:SetChecked(api:IsEnabled())
    widgets.opposite:SetChecked(api:HideOpposite())
    widgets.whitelist:SetChecked(api:Whitelist())
    widgets.whispers:SetChecked(api:FilterWhispers())
    widgets.throttle:SetChecked(api:ThrottleDupes())
    slider:SetValue(api:GetThrottleWindow())
    _G[slider:GetName() .. "Text"]:SetText("Duplicate window: " .. api:GetThrottleWindow() .. "s")
    refreshing = false
    RefreshSummary()
    UpdateLayout(force)
end
Addon.widgets = widgets

-- Okay saves every row that has unsaved edits; Cancel drops them; closing the window by itself changes nothing.
local function CommitChannelRows()
    local api = CF()
    if not api then
        return
    end
    for i = 1, #rowPool do
        local row = rowPool[i]
        if row:IsShown() and row.dirty then
            local name = string.gsub(row.name:GetText() or "", "^%s*(.-)%s*$", "%1")
            if name ~= "" then
                local index = row.uid and api:IndexOfUid(row.uid) or nil
                if row.uid == nil or index then
                    api:SaveChannel(index, row.order:GetText(), name, row.filterText or "", row.scope)
                end
            end
            row.dirty = false
        end
    end
    LayoutChannelRows(true)
end

panel.refresh = function() RefreshWidgets(false) end
panel.okay = CommitChannelRows
panel.cancel = function() RefreshWidgets(true) end
panel.default = function() Addon.ConfirmReset() end

panel:SetScript("OnShow", function() RefreshWidgets(false) end)
panel:SetScript("OnSizeChanged", function()
    if panel:IsShown() then
        UpdateLayout()
    end
end)


---------------------------------------------------------------------------
-- Draggable Interface Options window
---------------------------------------------------------------------------
local function DragStart(self)
    if InCombatLockdown() then
        return
    end
    InterfaceOptionsFrame:StartMoving()
end

local function DragStop()
    InterfaceOptionsFrame:StopMovingOrSizing()
end

-- Lets a mouse-enabled child (panel, scroll area) drag the whole window.
local function ForwardDrag(f)
    if not f or f._cfxDragForward then
        return
    end
    f._cfxDragForward = true
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:HookScript("OnDragStart", DragStart)
    f:HookScript("OnDragStop", DragStop)
end

local function MakeInterfaceDraggable()
    local f = InterfaceOptionsFrame
    if not f or f._cfxDraggable then
        return
    end
    f._cfxDraggable = true
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:HookScript("OnDragStart", DragStart)
    f:HookScript("OnDragStop", DragStop)
    -- The addon page and its scroll area sit on top of the window and catch the mouse.
    ForwardDrag(panel)
    ForwardDrag(scroll)
end
Addon.MakeInterfaceDraggable = MakeInterfaceDraggable


---------------------------------------------------------------------------
-- Update button (bottom of the page) and its link popup, as in NameplatesX-Lite
---------------------------------------------------------------------------
local UPDATE_URL = "https://github.com/mlolweb/ChatFilter-X"

local updateBtn = CreateFrame("Button", "ChatFilterXUpdateButton", panel, "UIPanelButtonTemplate")
updateBtn:SetWidth(100)
updateBtn:SetHeight(22)
updateBtn:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 16)
updateBtn:SetText("Update")
Addon.updateButton = updateBtn

local updatePopup = CreateFrame("Frame", "ChatFilterXUpdateFrame", UIParent)
updatePopup:SetWidth(400)
updatePopup:SetHeight(140)
updatePopup:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
updatePopup:SetFrameStrata("FULLSCREEN_DIALOG")
updatePopup:SetToplevel(true)
updatePopup:SetMovable(true)
updatePopup:EnableMouse(true)
updatePopup:SetClampedToScreen(true)
updatePopup:RegisterForDrag("LeftButton")
updatePopup:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
updatePopup:Hide()
Addon.updatePopup = updatePopup

local upTitle = updatePopup:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
upTitle:SetPoint("TOP", updatePopup, "TOP", 0, -18)
upTitle:SetText("ChatFilterX")

local upText = updatePopup:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
upText:SetPoint("TOP", upTitle, "BOTTOM", 0, -10)
upText:SetText("Press Ctrl+C to copy:")

local upEdit = CreateFrame("EditBox", "ChatFilterXUpdateEdit", updatePopup, "InputBoxTemplate")
upEdit:SetWidth(340)
upEdit:SetHeight(24)
upEdit:SetPoint("TOP", upText, "BOTTOM", 0, -12)
upEdit:SetAutoFocus(false)
upEdit:SetMaxLetters(0)

local upVersion = updatePopup:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
upVersion:SetPoint("BOTTOMRIGHT", updatePopup, "BOTTOMRIGHT", -20, 20)
upVersion:SetJustifyH("RIGHT")
local function VersionText()
    return "v." .. ((GetAddOnMetadata and GetAddOnMetadata("ChatFilterX", "Version")) or "?")
end
upVersion:SetText(VersionText())

local upClose = CreateFrame("Button", "ChatFilterXUpdateClose", updatePopup, "UIPanelButtonTemplate")
upClose:SetWidth(100)
upClose:SetHeight(22)
upClose:SetPoint("BOTTOM", updatePopup, "BOTTOM", 0, 18)
upClose:SetText("Close")
upClose:SetScript("OnClick", function() updatePopup:Hide() end)

updatePopup:SetScript("OnDragStart", function(self) self:StartMoving() end)
updatePopup:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
RegisterSpecial("ChatFilterXUpdateFrame")   -- Esc closes it; no keyboard capture
updatePopup:SetScript("OnShow", function()
    upVersion:SetText(VersionText())
    upEdit:SetText(UPDATE_URL)
    upEdit:SetFocus()
    upEdit:HighlightText()
end)
upEdit:SetScript("OnTextChanged", function(self)
    if self:GetText() ~= UPDATE_URL then
        self:SetText(UPDATE_URL)   -- read-only
    end
    self:HighlightText()
end)
upEdit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
upEdit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
upEdit:SetScript("OnEscapePressed", function() updatePopup:Hide() end)
upEdit:SetScript("OnEnterPressed", function(self) self:HighlightText() end)

updateBtn:SetScript("OnClick", function()
    if updatePopup:IsShown() then
        updatePopup:Hide()
    else
        updatePopup:Show()
    end
end)

InterfaceOptions_AddCategory(panel)
MakeInterfaceDraggable()
Addon.OnReady = function()
    MakeInterfaceDraggable()
    if panel:IsShown() then
        RefreshWidgets()
    end
end
Addon.RefreshWidgets = RefreshWidgets
