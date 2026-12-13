--[[
  ChatFilterX.lua - core chat filter for WoW 3.3.5a (WotLK, Lua 5.1).
  Created by Sorcher @ Icecrown

  Rule syntax (global list and chat buttons):
    ,   separates rules           +   all terms must match (AND)
    |   alternatives in a term    !   term must NOT match
    =word or "word"  whole-word match (words of 3 characters or less are whole-word automatically)
  Messages are normalized (colors/links stripped, punctuation, spaced letters,
  repeated letters and lookalike characters folded) before matching.
]]

local Addon = {}
_G.ChatFilterX = Addon

local ChatFilter = {}
Addon.ChatFilter = ChatFilter

local find, gsub, lower, sub, match, gmatch, format = string.find, string.gsub, string.lower, string.sub, string.match, string.gmatch, string.format
local tconcat, tinsert, tremove = table.concat, table.insert, table.remove
local floor = math.floor

local PREFIX = "|cff88ccff[ChatFilterX]|r "
local DB_VERSION = 2
local DEFAULT_TEXT = "LOD+boost, warmane+trade, is+recruiting, guild+latina"
local DEFAULT_WINDOW = 30
local MAX_WINDOW = 600
local MAX_CHANNELS = 12
local LOG_SIZE = 50
local MUTE_REPEATS = 3
local PASTE_SENDERS = 3
local PASTE_WINDOW = 60
local PASTE_MIN_LEN = 20

local DEFAULT_FILTERS = {
    ["icc 10"] = "icc10, icc 10, icc(10), icc (10), icc-10, LF+bane+run, bane run",
    ["icc 25"] = "icc25, icc 25, icc(25), icc (25), icc-25, LF+bane+run, bane run",
    ["rs"] = "rs10, rs25, rs 10, rs 25, rs(10), rs(25), rs (10), rs (25), rs-10, rs-25",
    ["toc"] = "toc10, toc25, togc10, togc25, toc 10, toc 25, togc 10, togc 25,toc(10), toc(25), togc(10), togc(25), toc (10), toc (25), togc (10), togc (25)",
    ["voa"] = "voa10, voa25, voa 10, voa 25, voa(10), voa(25), voa (10), voa (25), voa-10, voa-25, woa10, woa25, woa 10, woa 25, woa(10), woa(25), woa (10), woa (25), woa-10, woa-25",
}

local DEFAULT_CHANNELS = {
    { order = 1, name = "ICC 10", text = DEFAULT_FILTERS["icc 10"], on = false, scope = "ALL" },
    { order = 2, name = "ICC 25", text = DEFAULT_FILTERS["icc 25"], on = false, scope = "ALL" },
    { order = 3, name = "RS", text = DEFAULT_FILTERS["rs"], on = false, scope = "ALL" },
    { order = 4, name = "ToC", text = DEFAULT_FILTERS["toc"], on = false, scope = "ALL" },
    { order = 5, name = "VOA", text = DEFAULT_FILTERS["voa"], on = false, scope = "ALL" },
}

-- Channel scopes a button or the global list can be limited to.
local SCOPES = { "ALL", "TRADE", "GLOBAL", "GENERAL", "SAY", "WHISPER" }
local SCOPE_LABEL = {
    ALL = "All", TRADE = "Trade", GLOBAL = "Global", GENERAL = "General", SAY = "Say/Yell", WHISPER = "Whispers",
}
Addon.SCOPES = SCOPES
Addon.SCOPE_LABEL = SCOPE_LABEL

-- Events that are never filtered (guild, officer, party, raid, battleground).
local NEVER_EVENTS = {
    CHAT_MSG_GUILD = true, CHAT_MSG_OFFICER = true,
    CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true,
    CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true,
    CHAT_MSG_BATTLEGROUND = true, CHAT_MSG_BATTLEGROUND_LEADER = true,
    CHAT_MSG_WHISPER_INFORM = true,
}
local FILTER_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE", "CHAT_MSG_WHISPER" }

local GROUP_NAMES = {
    party = true, ["party leader"] = true, raid = true, ["raid leader"] = true,
    ["raid warning"] = true, guild = true, officer = true,
}

local ALLIANCE_LANG = { common = true, darnassian = true, dwarvish = true, gnomish = true, draenei = true }
local HORDE_LANG = { orcish = true, gutterspeak = true, taurahe = true, troll = true, thalassian = true }
local ALLIANCE_TAGS = { "[Common]", "[Darnassian]", "[Dwarvish]", "[Gnomish]", "[Draenei]" }
local HORDE_TAGS = { "[Orcish]", "[Gutterspeak]", "[Taurahe]", "[Troll]", "[Thalassian]" }

-- Lookalike characters folded to Latin letters during normalization.
local LEET = { ["0"] = "o", ["1"] = "i", ["3"] = "e", ["4"] = "a", ["5"] = "s" }
local SYMBOLS = { ["@"] = "a", ["$"] = "s" }
local CYRILLIC = {
    ["\208\176"] = "a", ["\208\181"] = "e", ["\208\190"] = "o", ["\209\128"] = "p",
    ["\209\129"] = "c", ["\209\131"] = "y", ["\209\133"] = "x", ["\209\150"] = "i",
    ["\208\144"] = "a", ["\208\146"] = "b", ["\208\149"] = "e", ["\208\154"] = "k",
    ["\208\156"] = "m", ["\208\157"] = "h", ["\208\158"] = "o", ["\208\160"] = "p",
    ["\208\161"] = "c", ["\208\162"] = "t", ["\208\165"] = "x", ["\208\134"] = "i",
}

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local cfg = {
    enabled = true, hideOpposite = false, throttleDupes = true, throttleWindow = DEFAULT_WINDOW,
    whitelist = true, filterWhispers = true, autoMute = true, globalScope = "ALL", buttonsVisible = true,
}
local spamlist = {}
local channels = {}
local ready = false

local recent = {}          -- dupKey -> last time seen
local repeats = {}         -- sender\31dupKey -> { n, first }
local pastes = {}          -- dupKey -> { first, count, senders }
local muted = {}           -- lower name -> reason
local lastSweep = 0

local log = {}
local logPos = 0
local stats = { global = 0, buttons = {}, throttle = 0, mute = 0, faction = 0, total = 0 }

local trusted = {}
local trustedDirty = true
local playerName = ""

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Trim(s)
    s = tostring(s or "")
    s = gsub(s, "^%s+", "")
    s = gsub(s, "%s+$", "")
    return s
end
Addon.Trim = Trim

local function Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
    end
end
Addon.Print = Print

local function Now()
    return GetTime and GetTime() or 0
end

local function NameKey(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    name = gsub(name, "%-.*$", "")
    return lower(name)
end

local function ValidScope(s)
    s = string.upper(tostring(s or "ALL"))
    if SCOPE_LABEL[s] then
        return s
    end
    return "ALL"
end

local function ClampWindow(n)
    n = tonumber(n) or DEFAULT_WINDOW
    n = floor(n)
    if n < 0 then
        n = 0
    elseif n > MAX_WINDOW then
        n = MAX_WINDOW
    end
    return n
end

---------------------------------------------------------------------------
-- Normalization
---------------------------------------------------------------------------
local function StripCodes(s)
    s = gsub(s, "|c%x%x%x%x%x%x%x%x", "")
    s = gsub(s, "|r", "")
    s = gsub(s, "|H.-|h(.-)|h", "%1")
    s = gsub(s, "|T.-|t", "")
    return s
end

-- Lowercase text with WoW codes removed and whitespace collapsed.
local function Clean(msg)
    local s = lower(StripCodes(tostring(msg or "")))
    s = gsub(s, "%s+", " ")
    return Trim(s)
end

local function LeetToken(tok)
    if find(tok, "%a") then
        tok = gsub(tok, "[01345]", LEET)
    end
    return tok
end

-- Joins runs of 3+ single characters separated by single spaces ("w t s" -> "wts").
local function MergeSpaced(s)
    local toks, seps = {}, {}
    for sep, tok in gmatch(s, "(%s*)(%S+)") do
        toks[#toks + 1] = tok
        seps[#seps + 1] = sep
    end
    local out = {}
    local i, n = 1, #toks
    while i <= n do
        if #toks[i] == 1 then
            local j = i
            while j < n and #toks[j + 1] == 1 and seps[j + 1] == " " do
                j = j + 1
            end
            if j - i + 1 >= 3 then
                out[#out + 1] = tconcat(toks, "", i, j)
            else
                for k = i, j do
                    out[#out + 1] = toks[k]
                end
            end
            i = j + 1
        else
            out[#out + 1] = toks[i]
            i = i + 1
        end
    end
    return tconcat(out, " ")
end

local function FoldRepeats(s)
    local n
    repeat
        s, n = gsub(s, "(%a)%1%1", "%1%1")
    until n == 0
    return s
end

-- Fully normalized form of a message (codes stripped, lookalikes and spacing folded).
local function Normalize(msg)
    local s = StripCodes(tostring(msg or ""))
    s = gsub(s, "[\208\209][\128-\191]", CYRILLIC)
    s = lower(s)
    s = gsub(s, "[@%$]", SYMBOLS)
    s = gsub(s, "[%.%-_%*'`~]", "")
    s = gsub(s, "%p", " ")
    s = gsub(s, "%S+", LeetToken)
    s = MergeSpaced(s)
    s = FoldRepeats(s)
    s = gsub(s, "%s+", " ")
    return Trim(s)
end

local function DupKey(norm, clean)
    local key = gsub(norm, "[^%a\128-\255]", "")
    if key == "" then
        key = gsub(clean, "%s", "")
    end
    return key
end

Addon.Clean = Clean
Addon.Normalize = Normalize

---------------------------------------------------------------------------
-- Rule parsing
---------------------------------------------------------------------------
local function WordPattern(s)
    local esc = gsub(s, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    local first, last = sub(s, 1, 1), sub(s, -1)
    local pre, post = "", ""
    if find(first, "%a") then
        pre = "%f[%a]"
    elseif find(first, "%d") then
        pre = "%f[%d]"
    end
    if find(last, "%a") then
        post = "%f[%A]"
    elseif find(last, "%d") then
        post = "%f[%D]"
    end
    return pre .. esc .. post
end

local function CompileAlt(alt)
    alt = Trim(alt)
    local whole = false
    if sub(alt, 1, 1) == "=" then
        whole = true
        alt = Trim(sub(alt, 2))
    end
    local quoted = match(alt, '^"(.*)"$')
    if quoted then
        whole = true
        alt = Trim(quoted)
    end
    alt = lower(alt)
    if alt == "" then
        return nil
    end
    if not whole and #alt <= 3 and find(alt, "^%w+$") then
        whole = true
    end
    local norm = Normalize(alt)
    local a = { raw = alt, norm = norm, whole = whole }
    if whole then
        a.rawPat = WordPattern(alt)
        if norm ~= "" then
            a.normPat = WordPattern(norm)
        end
    end
    return a
end

-- Parses rule text into a list of rules: { label, terms = { { neg, alts } } }.
local function Parse(text)
    local list = {}
    text = gsub(tostring(text or ""), "||", "|")
    text = gsub(text, "[\r\n]+", ",")
    for entry in gmatch(text, "[^,]+") do
        local label = Trim(entry)
        local terms = {}
        local positives = 0
        for termText in gmatch(label, "[^+]+") do
            termText = Trim(termText)
            local neg = false
            if sub(termText, 1, 1) == "!" then
                neg = true
                termText = sub(termText, 2)
            end
            local alts = {}
            for altText in gmatch(termText, "[^|]+") do
                local a = CompileAlt(altText)
                if a then
                    alts[#alts + 1] = a
                end
            end
            if #alts > 0 then
                terms[#terms + 1] = { neg = neg, alts = alts }
                if not neg then
                    positives = positives + 1
                end
            end
        end
        if positives > 0 then
            list[#list + 1] = { label = label, terms = terms }
        end
    end
    return list
end
Addon.Parse = Parse

local function AltHit(a, hay, norm)
    if a.whole then
        if find(hay, a.rawPat) then
            return true
        end
        return a.normPat ~= nil and find(norm, a.normPat) ~= nil
    end
    if find(hay, a.raw, 1, true) then
        return true
    end
    return a.norm ~= "" and find(norm, a.norm, 1, true) ~= nil
end

local function RuleHit(rule, hay, norm)
    local terms = rule.terms
    for i = 1, #terms do
        local t = terms[i]
        local hit = false
        for j = 1, #t.alts do
            if AltHit(t.alts[j], hay, norm) then
                hit = true
                break
            end
        end
        if hit == t.neg then
            return false
        end
    end
    return true
end

local function FirstHit(rules, hay, norm)
    for i = 1, #rules do
        if RuleHit(rules[i], hay, norm) then
            return rules[i].label
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------
local function CopyRow(row)
    return {
        order = row.order, name = row.name, text = row.text,
        on = row.on and true or false, scope = ValidScope(row.scope),
    }
end

local function ReadDb()
    if type(ChatFilterXDB) ~= "table" then
        ChatFilterXDB = {}
    end
    local db = ChatFilterXDB
    if type(db.text) ~= "string" then
        db.text = DEFAULT_TEXT
    end
    if db.enabled == nil then
        db.enabled = true
    end
    if db.hideOpposite == nil then
        db.hideOpposite = false
    end
    if db.throttleDupes == nil then
        db.throttleDupes = true
    end
    if db.throttleWindow == nil then
        db.throttleWindow = DEFAULT_WINDOW
    end
    db.throttleWindow = ClampWindow(db.throttleWindow)
    if db.whitelist == nil then
        db.whitelist = true
    end
    if db.filterWhispers == nil then
        db.filterWhispers = true
    end
    if db.autoMute == nil then
        db.autoMute = true
    end
    db.globalScope = ValidScope(db.globalScope)
    if db.buttonsVisible == nil then
        db.buttonsVisible = true
    end
    if type(db.channels) ~= "table" then
        db.channels = {}
        for i = 1, #DEFAULT_CHANNELS do
            db.channels[i] = CopyRow(DEFAULT_CHANNELS[i])
        end
    end
    db.dbVersion = DB_VERSION
    return db
end

local function StoreChannels()
    local db = ReadDb()
    local clean = {}
    for i = 1, #channels do
        clean[i] = CopyRow(channels[i])
    end
    db.channels = clean
    db.buttonsVisible = cfg.buttonsVisible and true or false
end

local function ApplyDb()
    local db = ReadDb()
    for k in pairs(cfg) do
        if db[k] ~= nil then
            cfg[k] = db[k]
        end
    end
    spamlist = Parse(db.text)
    channels = {}
    for i = 1, #db.channels do
        local row = db.channels[i]
        if type(row) == "table" then
            local name = gsub(Trim(row.name), "|", "")
            if name ~= "" then
                local order = floor(tonumber(row.order) or (#channels + 1))
                if order < 1 then
                    order = 1
                elseif order > 99 then
                    order = 99
                end
                local text = tostring(row.text or "")
                channels[#channels + 1] = {
                    order = order, name = name, text = text, on = row.on and true or false,
                    scope = ValidScope(row.scope), rules = Parse(text),
                }
            end
        end
    end
    StoreChannels()
end

---------------------------------------------------------------------------
-- Whitelist (friends, guild, party, raid)
---------------------------------------------------------------------------
local function AddTrusted(t, name)
    local key = NameKey(name)
    if key then
        t[key] = true
    end
end

local function RebuildTrusted()
    local t = {}
    if GetNumFriends and GetFriendInfo then
        for i = 1, (GetNumFriends() or 0) do
            AddTrusted(t, (GetFriendInfo(i)))
        end
    end
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, (GetNumGuildMembers(true) or 0) do
            AddTrusted(t, (GetGuildRosterInfo(i)))
        end
    end
    if GetNumPartyMembers then
        for i = 1, (GetNumPartyMembers() or 0) do
            AddTrusted(t, (UnitName("party" .. i)))
        end
    end
    if GetNumRaidMembers then
        for i = 1, (GetNumRaidMembers() or 0) do
            AddTrusted(t, (UnitName("raid" .. i)))
        end
    end
    trusted = t
    trustedDirty = false
end

local function IsTrusted(name)
    local key = NameKey(name)
    if not key then
        return false
    end
    if trustedDirty then
        RebuildTrusted()
    end
    return trusted[key] == true
end

local function IsSelf(name)
    if playerName == "" and UnitName then
        playerName = lower(UnitName("player") or "")
    end
    local key = NameKey(name)
    return key ~= nil and key == playerName
end

---------------------------------------------------------------------------
-- Zone / opposite faction
---------------------------------------------------------------------------
local playerLang = ""
local enemyLang = HORDE_LANG
local enemyTags = HORDE_TAGS
local inDalaran = false

local function RefreshPlace()
    if UnitFactionGroup and UnitFactionGroup("player") == "Horde" then
        enemyLang, enemyTags = ALLIANCE_LANG, ALLIANCE_TAGS
    else
        enemyLang, enemyTags = HORDE_LANG, HORDE_TAGS
    end
    if GetDefaultLanguage then
        playerLang = lower(GetDefaultLanguage("player") or "")
    end
    -- GetRealZoneText() returns "Dalaran" in every part of the city (Krasus' Landing, The Underbelly, ...).
    inDalaran = GetRealZoneText and GetRealZoneText() == "Dalaran" or false
end

local function OppositeFaction(msg, language)
    if not cfg.hideOpposite or not inDalaran then
        return false
    end
    local lang = lower(language or "")
    if lang ~= "" and lang ~= playerLang and enemyLang[lang] then
        return true
    end
    for i = 1, #enemyTags do
        if find(msg, enemyTags[i], 1, true) then
            return true
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Scope
---------------------------------------------------------------------------
local function GroupChannelName(text)
    if type(text) ~= "string" then
        return false
    end
    local name = lower(Trim(text))
    name = gsub(name, "^%d+%.%s*", "")
    return GROUP_NAMES[name] == true
end

local function MessageScope(event, channelLine, channelName)
    if event == "CHAT_MSG_WHISPER" then
        return "WHISPER"
    end
    if event ~= "CHAT_MSG_CHANNEL" then
        return "SAY"
    end
    local name = lower(Trim(channelName ~= nil and channelName ~= "" and channelName or channelLine or ""))
    name = gsub(name, "^%d+%.%s*", "")
    if find(name, "^trade") then
        return "TRADE"
    elseif find(name, "^general") then
        return "GENERAL"
    elseif find(name, "^global") or find(name, "^world") then
        return "GLOBAL"
    end
    return "CHANNEL"
end

local function ScopeCovers(scope, msgScope)
    return scope == "ALL" or scope == msgScope
end

---------------------------------------------------------------------------
-- Duplicate throttle and session mute
---------------------------------------------------------------------------
local function Sweep(now)
    local window = cfg.throttleWindow
    local muteWindow = window > 60 and window or 60
    for k, t in pairs(recent) do
        if now - t >= window then
            recent[k] = nil
        end
    end
    for k, r in pairs(repeats) do
        if now - r.first >= muteWindow then
            repeats[k] = nil
        end
    end
    for k, p in pairs(pastes) do
        if now - p.first >= PASTE_WINDOW then
            pastes[k] = nil
        end
    end
    lastSweep = now
end

local function MaybeSweep(now)
    if now - lastSweep >= 30 then
        Sweep(now)
    end
end

local function ThrottleKey(dupKey, clean, author)
    if not find(clean, " ", 1, true) and type(author) == "string" and author ~= "" then
        return lower(author) .. "\31" .. dupKey
    end
    return dupKey
end

-- Counts repeats per sender and identical pastes across senders; mutes for the session.
local function TrackSpammer(dupKey, author, now)
    local who = NameKey(author)
    if not cfg.autoMute or not who or dupKey == "" then
        return
    end
    local window = cfg.throttleWindow > 60 and cfg.throttleWindow or 60
    local rk = who .. "\31" .. dupKey
    local r = repeats[rk]
    if not r or now - r.first >= window then
        r = { n = 0, first = now }
        repeats[rk] = r
    end
    r.n = r.n + 1
    if r.n >= MUTE_REPEATS and not muted[who] then
        muted[who] = "repeated the same message " .. r.n .. " times"
    end
    if #dupKey >= PASTE_MIN_LEN then
        local p = pastes[dupKey]
        if not p or now - p.first >= PASTE_WINDOW then
            p = { first = now, count = 0, senders = {} }
            pastes[dupKey] = p
        end
        if not p.senders[who] then
            p.senders[who] = true
            p.count = p.count + 1
        end
        if p.count >= PASTE_SENDERS then
            for name in pairs(p.senders) do
                if not muted[name] then
                    muted[name] = "copy-paste spam from " .. p.count .. " senders"
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Filter pipeline
---------------------------------------------------------------------------
-- Returns blocked (bool), reason (string), kind (string) for one message.
-- dry = true evaluates without touching throttle/mute memory (used by the test box).
local function Evaluate(event, msg, author, language, channelLine, channelName, dry)
    if NEVER_EVENTS[event] or type(msg) ~= "string" or msg == "" then
        return false, "always allowed channel"
    end
    if IsSelf(author) then
        return false, "your own message"
    end
    if cfg.whitelist and IsTrusted(author) then
        return false, "friend / guild / group member"
    end
    if OppositeFaction(msg, language) then
        return true, "opposite faction (Dalaran)", "faction"
    end
    local who = NameKey(author)
    if cfg.autoMute and who and muted[who] then
        return true, "session mute: " .. muted[who], "mute"
    end
    local now = Now()
    local clean = Clean(msg)
    local norm = Normalize(msg)
    local dupKey = DupKey(norm, clean)
    local isWhisper = event == "CHAT_MSG_WHISPER"
    local groupChan = event == "CHAT_MSG_CHANNEL" and (GroupChannelName(channelLine) or GroupChannelName(channelName))
    local useThrottle = cfg.throttleDupes and cfg.throttleWindow > 0 and not isWhisper and not groupChan
    local tkey = ThrottleKey(dupKey, clean, author)
    if not dry then
        MaybeSweep(now)
        if not groupChan then
            TrackSpammer(dupKey, author, now)
        end
    end
    if useThrottle then
        local seen = recent[tkey]
        if seen and now - seen < cfg.throttleWindow then
            if not dry then
                recent[tkey] = now
            end
            return true, "duplicate within " .. cfg.throttleWindow .. "s", "throttle"
        end
    end
    if cfg.enabled and not (isWhisper and not cfg.filterWhispers) then
        local scope = MessageScope(event, channelLine, channelName)
        if ScopeCovers(cfg.globalScope, scope) then
            local label = FirstHit(spamlist, clean, norm)
            if label then
                return true, "global rule '" .. label .. "'", "global"
            end
        end
        local blockedBy, blockedRule
        for i = 1, #channels do
            local ch = channels[i]
            if ScopeCovers(ch.scope, scope) then
                local label = FirstHit(ch.rules, clean, norm)
                if label then
                    if ch.on then
                        blockedBy = nil
                        break
                    end
                    if not blockedBy then
                        blockedBy, blockedRule = ch.name, label
                    end
                end
            end
        end
        if blockedBy then
            return true, "button " .. blockedBy .. " rule '" .. blockedRule .. "'", "button", blockedBy
        end
    end
    if useThrottle and not dry then
        recent[tkey] = now
    end
    return false, "no rule matched"
end
Addon.Evaluate = Evaluate

local function Record(event, msg, author, channelName, reason, kind, button)
    stats.total = stats.total + 1
    if kind == "button" and button then
        stats.buttons[button] = (stats.buttons[button] or 0) + 1
    elseif kind and stats[kind] then
        stats[kind] = stats[kind] + 1
    end
    logPos = logPos % LOG_SIZE + 1
    local where = gsub(tostring(event or ""), "^CHAT_MSG_", "")
    if channelName and channelName ~= "" then
        where = channelName
    end
    log[logPos] = {
        time = date and date("%H:%M:%S") or "", sender = tostring(author or "?"),
        channel = lower(where), text = Clean(msg), reason = reason,
    }
end

local function IsCombatLog(frame)
    return frame ~= nil and (frame == _G.ChatFrame2 or frame == _G.COMBATLOG or frame.isCombatLog == true)
end
Addon.IsCombatLog = IsCombatLog

-- One decision per chat line: the filter runs once per chat frame, so cache by lineID.
local lastLine, lastKey, lastTime, lastResult = nil, nil, nil, false

local function ChatEventFilter(frame, event, msg, author, language, channelLine, a5, a6, a7, a8, channelName, a10, lineID)
    if IsCombatLog(frame) then
        return false
    end
    local key = tostring(event) .. "\31" .. tostring(author) .. "\31" .. tostring(msg)
    local now = Now()
    if lineID ~= nil then
        if lineID == lastLine and key == lastKey then
            return lastResult
        end
    elseif key == lastKey and now == lastTime then
        return lastResult
    end
    local blocked, reason, kind, button = Evaluate(event, msg, author, language, channelLine, channelName)
    if blocked then
        Record(event, msg, author, channelName, reason, kind, button)
    end
    lastLine, lastKey, lastTime, lastResult = lineID, key, now, blocked and true or false
    return lastResult
end
Addon.ChatEventFilter = ChatEventFilter

---------------------------------------------------------------------------
-- Chat button bar (follows the selected chat tab, hidden on Combat Log)
---------------------------------------------------------------------------
local host, allBtn, barFrame
local buttonPool = {}

local BUTTON_BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
}

local function Paint(btn, on)
    if on then
        btn:SetBackdropColor(0.12, 0.42, 0.16, 0.95)
        btn:SetBackdropBorderColor(0.45, 0.85, 0.45, 1)
        btn.label:SetTextColor(1, 1, 1)
    else
        btn:SetBackdropColor(0.28, 0.28, 0.28, 0.9)
        btn:SetBackdropBorderColor(0.45, 0.45, 0.45, 1)
        btn.label:SetTextColor(0.78, 0.78, 0.78)
    end
end

local function SelectedChatFrame()
    local f
    if GENERAL_CHAT_DOCK and FCFDock_GetSelectedWindow then
        f = FCFDock_GetSelectedWindow(GENERAL_CHAT_DOCK)
    end
    return f or SELECTED_DOCK_FRAME or SELECTED_CHAT_FRAME or DEFAULT_CHAT_FRAME
end
Addon.SelectedChatFrame = SelectedChatFrame

local RebuildButtons

local function ButtonTooltip(self)
    local ch = channels[self.channelIndex]
    if not ch or not GameTooltip then
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:AddLine(ch.name, 1, 0.82, 0)
    if ch.on then
        GameTooltip:AddLine("Allowed (green): matching lines are shown", 0.4, 1, 0.4)
    else
        GameTooltip:AddLine("Hidden (grey): matching lines are hidden", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("Channels: " .. (SCOPE_LABEL[ch.scope] or "All"), 1, 1, 1)
    GameTooltip:AddLine("Rules: " .. (ch.text ~= "" and ch.text or "(none)"), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Hidden this session: " .. (stats.buttons[ch.name] or 0), 1, 1, 1)
    GameTooltip:AddLine("Click to toggle.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

-- Moves the bar to the given chat frame (or the selected one); hides it on Combat Log.
local function AttachBar(frame)
    if not host then
        return
    end
    frame = frame or SelectedChatFrame()
    if not frame or IsCombatLog(frame) or #channels == 0 then
        barFrame = frame
        host:Hide()
        return
    end
    if barFrame ~= frame or host:GetParent() ~= frame then
        host:SetParent(frame)
        host:ClearAllPoints()
        host:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        barFrame = frame
    end
    host:SetFrameStrata(frame:GetFrameStrata() or "LOW")
    host:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
    host:Show()
end
Addon.AttachBar = AttachBar

RebuildButtons = function()
    if not DEFAULT_CHAT_FRAME then
        return
    end
    local frame = SelectedChatFrame()
    if not host then
        host = CreateFrame("Frame", "ChatFilterXBar", UIParent)
        host:SetWidth(20)
        host:SetHeight(20)
        host:EnableMouse(false)
        Addon.bar = host
    end
    if not allBtn then
        allBtn = CreateFrame("Button", "ChatFilterXToggle", host, "UIPanelButtonTemplate")
        allBtn:SetWidth(22)
        allBtn:SetHeight(20)
        allBtn:SetText("<")
        allBtn:SetScript("OnClick", function()
            cfg.buttonsVisible = not cfg.buttonsVisible
            StoreChannels()
            RebuildButtons()
        end)
        allBtn:SetScript("OnEnter", function(self)
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
                GameTooltip:AddLine("ChatFilterX")
                GameTooltip:AddLine("Show or hide the chat filter buttons.", 1, 1, 1)
                GameTooltip:AddLine("Hidden this session: " .. stats.total, 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end
        end)
        allBtn:SetScript("OnLeave", HideTooltip)
    end
    local order = {}
    for i = 1, #channels do
        order[#order + 1] = i
    end
    table.sort(order, function(a, b)
        local oa, ob = channels[a].order or 0, channels[b].order or 0
        if oa == ob then
            return a < b
        end
        return oa < ob
    end)
    local x, y, maxX = 0, 0, 0
    if #order > 0 then
        allBtn:SetText(cfg.buttonsVisible and "<" or ">")
        allBtn:ClearAllPoints()
        allBtn:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
        allBtn:Show()
        maxX = allBtn:GetWidth()
        if cfg.buttonsVisible then
            x = allBtn:GetWidth() + 2
        end
    else
        allBtn:Hide()
    end
    local limit = ((frame and frame:GetWidth()) or 300) - 10
    if limit < 80 then
        limit = 80
    end
    for n = 1, #order do
        local idx = order[n]
        local ch = channels[idx]
        local btn = buttonPool[n]
        if not btn then
            btn = CreateFrame("Button", "ChatFilterXButton" .. n, host)
            btn:SetHeight(20)
            btn:SetBackdrop(BUTTON_BACKDROP)
            btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            btn.label:SetPoint("CENTER", 0, 0)
            btn:SetScript("OnClick", function(self)
                local row = channels[self.channelIndex]
                if not row then
                    return
                end
                row.on = not row.on
                StoreChannels()
                Paint(self, row.on)
                Print((row.on and "Showing " or "Hiding ") .. row.name .. " messages.")
                if GameTooltip and GameTooltip:IsOwned(self) then
                    ButtonTooltip(self)
                end
            end)
            btn:SetScript("OnEnter", ButtonTooltip)
            btn:SetScript("OnLeave", HideTooltip)
            buttonPool[n] = btn
        end
        btn.channelIndex = idx
        btn.label:SetText(ch.name)
        local w = (btn.label:GetStringWidth() or 0) + 16
        local guess = (#ch.name * 7) + 16
        if w < guess then
            w = guess
        end
        if w < 28 then
            w = 28
        elseif w > 120 then
            w = 120
        end
        btn:SetWidth(w)
        Paint(btn, ch.on)
        if cfg.buttonsVisible then
            if x > 0 and (x + w) > limit then
                x = 0
                y = y - 22
            end
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", host, "TOPLEFT", x, y)
            btn:Show()
            x = x + w + 3
            if x > maxX then
                maxX = x
            end
        else
            btn:Hide()
        end
    end
    for n = #order + 1, #buttonPool do
        buttonPool[n]:Hide()
    end
    local barH = 20
    if cfg.buttonsVisible then
        barH = math.abs(y) + 22
    end
    host:SetWidth(math.max(20, maxX))
    host:SetHeight(barH)
    AttachBar(frame)
end
Addon.RebuildButtons = RebuildButtons

local function HookTabs()
    if FCF_SelectDockFrame then
        hooksecurefunc("FCF_SelectDockFrame", function(frame)
            AttachBar(frame)
        end)
    end
    if FCFDock_SelectWindow then
        hooksecurefunc("FCFDock_SelectWindow", function(dock, frame)
            AttachBar(frame)
        end)
    end
    if FCF_Tab_OnClick then
        hooksecurefunc("FCF_Tab_OnClick", function(tab)
            local id = tab and tab.GetID and tab:GetID()
            AttachBar(id and _G["ChatFrame" .. id] or nil)
        end)
    end
    local n = NUM_CHAT_WINDOWS or 7
    for i = 1, n do
        local f = _G["ChatFrame" .. i]
        if f and f.HookScript then
            f:HookScript("OnShow", function(self)
                if self == SelectedChatFrame() then
                    AttachBar(self)
                end
            end)
        end
    end
    -- Light safety poll (twice a second) in case another addon changes tabs without the hooks.
    local poll = CreateFrame("Frame")
    local acc = 0
    poll:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.5 then
            return
        end
        acc = 0
        local f = SelectedChatFrame()
        if f ~= barFrame then
            AttachBar(f)
        end
    end)
end

---------------------------------------------------------------------------
-- Public API (used by the options panel and slash commands)
---------------------------------------------------------------------------
local function Db()
    return ReadDb()
end

local function SetFlag(key, on)
    local db = Db()
    db[key] = on and true or false
    cfg[key] = db[key]
end

function ChatFilter:IsEnabled() return cfg.enabled and true or false end
function ChatFilter:SetEnabled(on) SetFlag("enabled", on) end
function ChatFilter:HideOpposite() return cfg.hideOpposite and true or false end
function ChatFilter:SetHideOpposite(on) SetFlag("hideOpposite", on) end
function ChatFilter:Whitelist() return cfg.whitelist and true or false end
function ChatFilter:SetWhitelist(on) SetFlag("whitelist", on) end
function ChatFilter:FilterWhispers() return cfg.filterWhispers and true or false end
function ChatFilter:SetFilterWhispers(on) SetFlag("filterWhispers", on) end
function ChatFilter:AutoMute() return cfg.autoMute and true or false end
function ChatFilter:SetAutoMute(on)
    SetFlag("autoMute", on)
    if not cfg.autoMute then
        muted, repeats, pastes = {}, {}, {}
    end
end
function ChatFilter:ThrottleDupes() return cfg.throttleDupes and true or false end
function ChatFilter:SetThrottleDupes(on)
    SetFlag("throttleDupes", on)
    if not cfg.throttleDupes then
        recent = {}
    end
end
function ChatFilter:GetThrottleWindow() return cfg.throttleWindow end
function ChatFilter:SetThrottleWindow(n)
    local db = Db()
    db.throttleWindow = ClampWindow(n)
    cfg.throttleWindow = db.throttleWindow
end
function ChatFilter:GetGlobalScope() return cfg.globalScope end
function ChatFilter:SetGlobalScope(s)
    local db = Db()
    db.globalScope = ValidScope(s)
    cfg.globalScope = db.globalScope
end

function ChatFilter:GetText()
    return Db().text or DEFAULT_TEXT
end

function ChatFilter:SaveText(text)
    local db = Db()
    text = gsub(tostring(text or ""), "||", "|")
    text = gsub(text, "%s*[\r\n]+%s*", ", ")
    text = gsub(text, ",%s*,", ",")
    db.text = Trim(gsub(Trim(text), "^,%s*", ""))
    spamlist = Parse(db.text)
    return #spamlist
end

function ChatFilter:AddRule(rule)
    rule = Trim(gsub(tostring(rule or ""), "||", "|"))
    if rule == "" then
        return false
    end
    local text = Trim(self:GetText())
    if text ~= "" then
        text = text .. ", " .. rule
    else
        text = rule
    end
    self:SaveText(text)
    return true
end

function ChatFilter:RuleCount()
    return #spamlist
end

function ChatFilter:NextScope(s)
    s = ValidScope(s)
    for i = 1, #SCOPES do
        if SCOPES[i] == s then
            return SCOPES[i % #SCOPES + 1]
        end
    end
    return "ALL"
end

function ChatFilter:ScopeLabel(s)
    return SCOPE_LABEL[ValidScope(s)]
end

function ChatFilter:GetChannels()
    local out = {}
    for i = 1, #channels do
        local ch = channels[i]
        out[i] = { index = i, order = ch.order, name = ch.name, text = ch.text, on = ch.on and true or false, scope = ch.scope }
    end
    table.sort(out, function(a, b)
        if a.order == b.order then
            return a.index < b.index
        end
        return a.order < b.order
    end)
    return out
end

-- Saves only the channel scope of an existing button (scope button click).
function ChatFilter:SetChannelScope(index, scope)
    local row = index and channels[index]
    if not row then
        return false
    end
    row.scope = ValidScope(scope)
    StoreChannels()
    return true
end

function ChatFilter:DefaultFilter(name)
    return DEFAULT_FILTERS[lower(Trim(name))]
end

local function NextOrder()
    local n = 0
    for i = 1, #channels do
        if channels[i].order > n then
            n = channels[i].order
        end
    end
    return n >= 99 and 99 or n + 1
end

local function CleanOrder(orderText)
    local n = tonumber(orderText)
    if not n then
        return NextOrder()
    end
    n = floor(n)
    if n < 1 then
        n = 1
    elseif n > 99 then
        n = 99
    end
    return n
end

function ChatFilter:SaveChannel(index, orderText, nameText, wordText, scope)
    local name = gsub(Trim(nameText), "|", "")
    if name == "" then
        if index and channels[index] then
            tremove(channels, index)
            StoreChannels()
            RebuildButtons()
            return "deleted"
        end
        if Trim(orderText) ~= "" or Trim(wordText) ~= "" then
            return "need"
        end
        return nil
    end
    local text = Trim(gsub(gsub(tostring(wordText or ""), "||", "|"), "%s*[\r\n]+%s*", ", "))
    local order = CleanOrder(orderText)
    if index and channels[index] then
        local row = channels[index]
        row.order, row.name, row.text, row.rules = order, name, text, Parse(text)
        if scope then
            row.scope = ValidScope(scope)
        end
    else
        if #channels >= MAX_CHANNELS then
            return "full"
        end
        channels[#channels + 1] = { order = order, name = name, text = text, on = false, scope = ValidScope(scope), rules = Parse(text) }
    end
    StoreChannels()
    RebuildButtons()
    return "saved"
end

function ChatFilter:ResetDefaults()
    local db = Db()
    db.enabled = true
    db.hideOpposite = false
    db.throttleDupes = true
    db.throttleWindow = DEFAULT_WINDOW
    db.whitelist = true
    db.filterWhispers = true
    db.autoMute = true
    db.globalScope = "ALL"
    db.buttonsVisible = true
    db.text = DEFAULT_TEXT
    db.channels = {}
    for i = 1, #DEFAULT_CHANNELS do
        db.channels[i] = CopyRow(DEFAULT_CHANNELS[i])
    end
    recent, repeats, pastes, muted = {}, {}, {}, {}
    ApplyDb()
    RebuildButtons()
end

-- Dry run through the live pipeline (Trade channel line from a stranger).
function ChatFilter:Test(text, event, channelName)
    text = gsub(tostring(text or ""), "||", "|")
    if Trim(text) == "" then
        return false, "Type a chat line first."
    end
    event = event or "CHAT_MSG_CHANNEL"
    channelName = channelName or "Trade - City"
    local saved = cfg.enabled
    cfg.enabled = true
    local blocked, reason = Evaluate(event, text, "ChatFilterXTest", "", "2. " .. channelName, channelName, true)
    cfg.enabled = saved
    if blocked then
        if not saved and (find(reason, "^global") or find(reason, "^button")) then
            return true, "BLOCKED by " .. reason .. " (master switch is off, so it is shown right now)"
        end
        return true, "BLOCKED by " .. reason
    end
    return false, "ALLOWED (" .. reason .. ")"
end

function ChatFilter:GetLog()
    local out = {}
    for i = 0, LOG_SIZE - 1 do
        local idx = ((logPos - 1 - i) % LOG_SIZE) + 1
        local e = log[idx]
        if e then
            out[#out + 1] = e
        end
    end
    return out
end

function ChatFilter:LogText()
    local entries = self:GetLog()
    if #entries == 0 then
        return "Nothing blocked yet this session."
    end
    local lines = {}
    for i = 1, #entries do
        local e = entries[i]
        lines[#lines + 1] = format("%s [%s] %s: %s  -- %s", e.time, e.channel, e.sender, e.text, e.reason)
    end
    return tconcat(lines, "\n")
end

function ChatFilter:GetStats()
    return stats
end

function ChatFilter:StatsLines()
    local lines = {
        format("Hidden this session: %d", stats.total),
        format("  global list: %d, duplicates: %d, session mutes: %d, opposite faction: %d", stats.global, stats.throttle, stats.mute, stats.faction),
    }
    local list = self:GetChannels()
    for i = 1, #list do
        lines[#lines + 1] = format("  button %s: %d", list[i].name, stats.buttons[list[i].name] or 0)
    end
    local m = 0
    for _ in pairs(muted) do
        m = m + 1
    end
    lines[#lines + 1] = format("  muted senders: %d", m)
    return lines
end

function ChatFilter:GetMuted()
    return muted
end

function ChatFilter:Unmute(name)
    local key = NameKey(name)
    if key and muted[key] then
        muted[key] = nil
        for k in pairs(repeats) do
            if find(k, key .. "\31", 1, true) == 1 then
                repeats[k] = nil
            end
        end
        return true
    end
    return false
end

function ChatFilter:Export()
    local db = Db()
    local lines = { "ChatFilterX export v2", "global=" .. (db.text or ""), "globalscope=" .. cfg.globalScope }
    local list = self:GetChannels()
    for i = 1, #list do
        local c = list[i]
        lines[#lines + 1] = format("button=%d;%s;%s;%d;%s", c.order, c.name, c.scope, c.on and 1 or 0, c.text)
    end
    return tconcat(lines, "\n")
end

-- Import replaces the global list and (if any button lines exist) all buttons.
function ChatFilter:Import(text)
    text = gsub(tostring(text or ""), "||", "|")
    local global, gscope
    local rows = {}
    for line in gmatch(text, "[^\r\n]+") do
        line = Trim(line)
        local g = match(line, "^global=(.*)$")
        local gs = match(line, "^globalscope=(.*)$")
        local o, n, s, on, t = match(line, "^button=(%d+);([^;]*);([^;]*);([01]);(.*)$")
        if g then
            global = g
        elseif gs then
            gscope = gs
        elseif o and Trim(n) ~= "" and #rows < MAX_CHANNELS then
            rows[#rows + 1] = { order = tonumber(o), name = Trim(n), scope = ValidScope(s), on = on == "1", text = t }
        end
    end
    if not global and #rows == 0 then
        return false, "No ChatFilterX data found."
    end
    local db = Db()
    if global then
        db.text = global
    end
    if gscope then
        db.globalScope = ValidScope(gscope)
    end
    if #rows > 0 then
        db.channels = rows
    end
    ApplyDb()
    RebuildButtons()
    return true, format("Imported %d global rules and %d buttons.", #spamlist, #channels)
end

function ChatFilter:Refresh()
    ApplyDb()
    RebuildButtons()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function OpenOptions()
    local panel = Addon.optionsPanel
    if panel and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end
Addon.OpenOptions = OpenOptions

local function Help()
    Print("commands:")
    local lines = {
        "/cfx - open options",
        "/cfx on | off - master filter switch",
        "/cfx add <rule> - add a rule to the global list",
        "/cfx test <text> - test a chat line",
        "/cfx log - show recently hidden lines",
        "/cfx stats - session counters",
        "/cfx mutes | unmute <name> | ignore <name> - session mutes",
        "/cfx reset - restore defaults",
    }
    for i = 1, #lines do
        DEFAULT_CHAT_FRAME:AddMessage("  " .. lines[i])
    end
end

function Addon.Slash(input)
    input = Trim(input)
    local cmd, rest = match(input, "^(%S*)%s*(.-)$")
    cmd = lower(cmd or "")
    if cmd == "" then
        OpenOptions()
    elseif cmd == "on" or cmd == "off" then
        ChatFilter:SetEnabled(cmd == "on")
        Print("chat filters " .. (cmd == "on" and "enabled." or "disabled."))
        if Addon.OnReady then
            Addon.OnReady()
        end
    elseif cmd == "add" then
        if ChatFilter:AddRule(rest) then
            Print("added rule: " .. rest .. " (" .. #spamlist .. " global rules)")
            if Addon.OnReady then
                Addon.OnReady()
            end
        else
            Print("usage: /cfx add <rule>")
        end
    elseif cmd == "test" then
        local _, result = ChatFilter:Test(rest)
        Print(result)
    elseif cmd == "log" then
        local entries = ChatFilter:GetLog()
        if #entries == 0 then
            Print("nothing hidden yet this session.")
        else
            Print("last " .. math.min(#entries, 15) .. " hidden lines (newest first):")
            for i = 1, math.min(#entries, 15) do
                local e = entries[i]
                DEFAULT_CHAT_FRAME:AddMessage(format("  |cff9a9a9a%s [%s] %s:|r %s |cffff8080(%s)|r", e.time, e.channel, e.sender, e.text, e.reason))
            end
        end
    elseif cmd == "stats" then
        local lines = ChatFilter:StatsLines()
        Print(lines[1])
        for i = 2, #lines do
            DEFAULT_CHAT_FRAME:AddMessage(lines[i])
        end
    elseif cmd == "mutes" then
        local any = false
        for name, why in pairs(muted) do
            any = true
            DEFAULT_CHAT_FRAME:AddMessage("  " .. name .. " - " .. why)
        end
        if not any then
            Print("no senders muted this session.")
        end
    elseif cmd == "unmute" then
        Print(ChatFilter:Unmute(rest) and ("unmuted " .. rest) or ("not muted: " .. rest))
    elseif cmd == "ignore" then
        if rest ~= "" and AddIgnore then
            AddIgnore(rest)
            Print("added " .. rest .. " to your ignore list.")
        else
            Print("usage: /cfx ignore <name>")
        end
    elseif cmd == "reset" then
        ChatFilter:ResetDefaults()
        Print("settings restored to defaults.")
        if Addon.OnReady then
            Addon.OnReady()
        end
    else
        Help()
    end
end

SLASH_CHATFILTERX1 = "/cfx"
SLASH_CHATFILTERX2 = "/chatfilterx"
SlashCmdList["CHATFILTERX"] = Addon.Slash

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
for i = 1, #FILTER_EVENTS do
    ChatFrame_AddMessageEventFilter(FILTER_EVENTS[i], ChatEventFilter)
end

local loader = CreateFrame("Frame")
Addon.loader = loader
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:RegisterEvent("ZONE_CHANGED_NEW_AREA")
loader:RegisterEvent("ZONE_CHANGED")
loader:RegisterEvent("ZONE_CHANGED_INDOORS")
loader:RegisterEvent("FRIENDLIST_UPDATE")
loader:RegisterEvent("GUILD_ROSTER_UPDATE")
loader:RegisterEvent("PARTY_MEMBERS_CHANGED")
loader:RegisterEvent("RAID_ROSTER_UPDATE")
loader:RegisterEvent("PLAYER_GUILD_UPDATE")
loader:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        ready = true
        playerName = lower(UnitName and UnitName("player") or "")
        ApplyDb()
        RefreshPlace()
        trustedDirty = true
        HookTabs()
        RebuildButtons()
        if ShowFriends then
            ShowFriends()
        end
        if IsInGuild and IsInGuild() and GuildRoster then
            GuildRoster()
        end
        if Addon.OnReady then
            Addon.OnReady()
        end
        Print("loaded. Type /cfx for options. |cff9a9a9aCreated by Sorcher @ Icecrown|r")
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or find(event, "^ZONE_CHANGED") then
        RefreshPlace()
    end
    if event ~= "ZONE_CHANGED" and event ~= "ZONE_CHANGED_INDOORS" and event ~= "ZONE_CHANGED_NEW_AREA" then
        trustedDirty = true
    end
    if event == "PLAYER_ENTERING_WORLD" and ready then
        AttachBar()
    end
end)

-- Test hooks (not used in game).
Addon._internal = {
    cfg = cfg, stats = stats,
    IsTrusted = IsTrusted, RebuildTrusted = RebuildTrusted, RefreshPlace = RefreshPlace,
    MessageScope = MessageScope, DupKey = DupKey,
    InDalaran = function() return inDalaran end,
    Muted = function() return muted end,
    Bar = function() return host, barFrame end,
}
