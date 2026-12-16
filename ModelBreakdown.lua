---------------------------------------------------------------------------
-- Model Breakdown (5.5.0): a tab on the character panel showing how Equip This! works out your
-- damage, healing, threat and effective health, what it has learned from your fights, and (What-If)
-- what other stats and gear would do. This file is the page only: the numbers come from the
-- engine's own calculations (Engine/), never from formulas of its own.
--
-- How it joins Forever's character panel (Blizzard_UIPanels_Game/Camelot/CharacterFrame.lua/.xml):
-- the panel's side tabs (CharacterFrame.ModeTabs.Tabs) open the frames listed in the global
-- CHARACTERFRAME_SUBFRAMES through ToggleCharacter -> CharacterFrame:ShowSubFrame -> RefreshDisplay.
-- Adding to those (the global list, the tab list, activeSubframe / selectedTab) from an addon would
-- taint Blizzard's panel code, so this never writes to any of them:
--  * our tab is our own frame (Blizzard's side tab template), placed under the last of Blizzard's
--    tabs, and placed again after the panel's UpdateTabLayout;
--  * our page is our own frame over the panel's two panes, drawn with the panes' own art, on the
--    panes' layer: over your gear and model, under the panel's border, portrait and right-pane arrow
--    (MB.PageLayer). The panel's few HIGH-strata parts (the level line, Reputation's list...) are
--    hidden while it shows and put back after. What's underneath is left as it was;
--  * Blizzard's tabs, ShowSubFrame and the panel closing close our page: post-hooks only
--    (HookScript, hooksecurefunc). Blizzard's data is never changed: only what's drawn (the selected
--    tab's glow, the HIGH parts) is hidden while our page shows;
--  * it never opens the panel itself (ShowUIPanel from an addon would taint the panel manager).
-- /eqt breakdown probe reports how it joined, and whether Blizzard's panel stayed untainted.
---------------------------------------------------------------------------
local _, ns = ...
local MB = { attached = false, expanded = {}, pages = {}, current = "overview" }
ns.ModelBreakdown = MB

MB.TITLE = "Model Breakdown"
MB.PAGE_TOP = 10                       -- pixels between the scroll area's top divider and a page
local LEFT_W = 398                     -- the panel's left pane (CharacterFrame.xml: LeftPaneHost)
local ICON = "Interface\\AddOns\\EquipThis\\media\\Logo"
local GREY = { 0.62, 0.62, 0.62 }
local ART = {                          -- the panel's own art (CharacterFrame.xml, ReputationFrame.xml)
  left = "UI-Character-Info-General-BG", right = "UI-Character-Info-Stat-BG", stone = "UI-Character-Info-Stat-StoneBG3",
  divider = "common-framedivider", header = "common-button-list-collapseExpand", plus = "common-button-list-plus",
  minus = "common-button-list-minus", line = "UI-Character-Info-ScrollLine-Long",
}

-- The eight sections. parts: each one's expandable parts (filled in by the milestones after this one).
MB.SECTIONS = {
  { key = "overview", label = "Overview",
    intro = "Your damage, healing, threat and toughness in one place, where each number comes from, and what Equip This! has learned from your fights.",
    parts = { "Your numbers", "Your character", "Where the numbers come from", "Learning from your fights", "Biggest contributors",
      "Your build next to other raiders'", "Model health" } },
  { key = "dps", label = "DPS",
    intro = "How much damage you do each second, and which abilities it comes from.",
    parts = { "Total", "Your fights", "Abilities", "How often you use them", "You and Warcraft Logs raiders" } },
  { key = "healing", label = "Healing",
    intro = "How much healing you do each second, spell by spell, and whether your mana lasts.",
    parts = { "Total", "Spells", "Mana" } },
  { key = "survival", label = "Survivability",
    intro = "How much damage you can take before you die, counting your armor, dodges, blocks and resistances.",
    parts = { "Effective health", "Defenses", "What each stat adds" } },
  { key = "weights", label = "Stat Weights",
    intro = "What a few more points of each stat would do for you right now.",
    parts = { "Stat table", "How your stats connect" } },
  { key = "recommend", label = "Recommended Stats",
    intro = "The stats that would help you most right now, judged the same way as your Upgrade / Downgrade verdicts.",
    parts = { "Best stats for your build", "Every stat, in detail" } },
  { key = "whatif", label = "What-If",
    intro = "Try stats and gear you don't have, and see what they'd do. It's only pretend: nothing here changes your real character.",
    parts = { "Scenarios", "Changes", "Equipment", "Your character vs What-If", "Why it changed" } },
  { key = "method", label = "Methodology",
    intro = "How Equip This! works out its numbers and verdicts, and what it has to guess.",
    parts = { "Where the numbers come from", "Your calculations", "How an item is judged", "An item, step by step", "Assumptions and limits" } },
}
local BY_KEY = {}
for i, s in ipairs(MB.SECTIONS) do s.index = i; BY_KEY[s.key] = s end
BY_KEY.overview.build = function(page) MB.BuildOverview(page) end
BY_KEY.dps.build = function(page) MB.BuildDPS(page) end
BY_KEY.healing.build = function(page) MB.BuildHealing(page) end
BY_KEY.survival.build = function(page) MB.BuildSurvival(page) end
BY_KEY.weights.build = function(page) MB.BuildWeights(page) end
BY_KEY.recommend.build = function(page) MB.BuildRecommend(page) end
BY_KEY.whatif.build = function(page) MB.BuildWhatIf(page) end
BY_KEY.method.build = function(page) MB.BuildMethod(page) end

-- Where a number comes from (Methodology, and a tag next to each number in later builds)
MB.SOURCES = {
  { "Measured", { 0.4, 0.85, 1 }, "You measured it in a fight (/eqt measure)." },
  { "Observed", { 0.55, 0.95, 0.85 }, "Counted directly in your own fights, like how often you cast a spell." },
  { "Learned", { 0.3, 0.9, 0.4 }, "Learned from fights Equip This! recorded for you." },
  { "Warcraft Logs", { 0.95, 0.6, 0.85 }, "Other players of your spec in WoW: Forever's logged raid kills. Used until Equip This! has learned yours." },
  { "Game data", { 1, 0.82, 0 }, "Read in game: your character sheet, tooltips, talents and spells." },
  { "Inferred", { 0.85, 0.7, 1 }, "Worked out from Blizzard's rules and your character sheet." },
  { "Assumed", { 1, 0.55, 0.25 }, "A best guess (like a typical enemy) until there's something better." },
  { "Unavailable", GREY, "Not known yet: Blizzard doesn't give it, or there isn't enough to go on." },
}
local PENDING = "Not built yet: this part fills in with your numbers in a later test build."

---------------------------------------------------------------------------
-- Building blocks (reused by every section). A column holds blocks laid out top to bottom; each block
-- is { frame, Layout(width) -> height }. Frames are made once, when a section is first shown; a
-- refresh only changes text and reuses rows.
---------------------------------------------------------------------------
local B = {}
MB.Build = B

local function Font(parent, template, text)
  local fs = parent:CreateFontString(nil, "OVERLAY", (_G[template] and template) or "GameFontHighlightSmall")
  fs:SetJustifyH("LEFT"); fs:SetText(text or "")
  return fs
end
B.Font = Font

-- the game's atlas if it's there; otherwise fallback(tex). Returns true when the atlas took.
local function Atlas(tex, name, useSize, fallback)
  local ok = pcall(tex.SetAtlas, tex, name, useSize)
  local took = ok and tex.GetAtlas and tex:GetAtlas()
  if took then return true end
  if fallback then fallback(tex) end
  MB.missingArt = MB.missingArt or {}
  MB.missingArt[name] = true
  return false
end
B.Atlas = Atlas

function B.Column(frame)
  local c = { frame = frame, blocks = {} }
  function c.Add(block) c.blocks[#c.blocks + 1] = block; return block end
  function c.Layout(width)
    local y = c.pad or 0
    for _, b in ipairs(c.blocks) do
      if b.visible == false then
        b.frame:Hide()
      else
        local indent = b.indent or 0
        b.frame:ClearAllPoints()
        b.frame:SetPoint("TOPLEFT", c.frame, "TOPLEFT", indent, -y)
        local h = math.max(1, b.Layout(width - indent))
        b.frame:SetSize(width - indent, h)
        b.frame:Show()
        y = y + h + (b.gap or 8)
      end
    end
    return y
  end
  return c
end

-- a paragraph
function B.Text(col, text, template, color)
  local f = CreateFrame("Frame", nil, col.frame)
  local fs = Font(f, template or "GameFontHighlightSmall", text)
  fs:SetPoint("TOPLEFT"); fs:SetJustifyV("TOP")
  if color then fs:SetTextColor(color[1], color[2], color[3]) end
  local b = { frame = f, fs = fs }
  function b.Layout(w) fs:SetWidth(w); return math.ceil(fs:GetStringHeight() or 12) end
  function b.SetText(t) fs:SetText(t or "") end
  return col.Add(b)
end

-- a part that opens and closes (Reputation's header look). id: remembered open or closed for this
-- session. Its .body is a column for the part's contents.
function B.Expandable(col, id, title, open)
  local f = CreateFrame("Frame", nil, col.frame)
  local h = CreateFrame("Button", nil, f)
  h:SetHeight(28); h:SetPoint("TOPLEFT"); h:SetPoint("TOPRIGHT")
  local bg = h:CreateTexture(nil, "BACKGROUND")
  Atlas(bg, ART.header, false, function(t) t:SetColorTexture(0.18, 0.15, 0.1, 0.9) end)
  bg:SetAllPoints()
  local hl = h:CreateTexture(nil, "HIGHLIGHT")
  Atlas(hl, ART.header, false, function(t) t:SetColorTexture(1, 1, 1, 0.15) end)
  hl:SetAllPoints(); hl:SetBlendMode("ADD"); hl:SetAlpha(0.3)
  local icon = h:CreateTexture(nil, "BORDER")
  icon:SetPoint("RIGHT", -8, -1)
  local name = Font(h, "GameFontNormalLeft", title)
  name:SetPoint("LEFT", 10, 0); name:SetPoint("RIGHT", -30, 0)
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", 8, -34)
  local b = { frame = f, header = h, title = name, body = B.Column(body), id = id }
  function b.IsOpen()
    local v = MB.expanded[id]
    if v == nil then return open and true or false end
    return v
  end
  function b.SetOpen(on)
    MB.expanded[id] = on and true or false
    MB.Relayout()
  end
  function b.Layout(w)
    local isOpen = b.IsOpen()
    if not Atlas(icon, isOpen and ART.minus or ART.plus, true) then
      icon:SetTexture(isOpen and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
      icon:SetSize(16, 16)
    end
    if not isOpen then body:Hide(); return 28 end
    local ih = b.body.Layout(w - 8)
    body:SetSize(w - 8, math.max(1, ih)); body:Show()
    return 34 + ih
  end
  h:SetScript("OnClick", function()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
    b.SetOpen(not b.IsOpen())
  end)
  return col.Add(b)
end

-- a table. columns: { { title, width (0: what's left), justify }, ... }. SetRows(rows): each row is
-- { cell, cell, ..., colors = { [column] = {r,g,b} } }. Row frames are kept and reused.
-- id (optional): rows with a .detail (and a .key) open and close on a click, showing the detail
-- under them (remembered for the session, like the parts)
function B.Table(col, columns, id)
  local f = CreateFrame("Frame", nil, col.frame)
  local heads = {}
  for i, c in ipairs(columns) do
    local fs = Font(f, "GameFontNormalSmall", c[1] or "")
    fs:SetJustifyH(c[3] or "LEFT")
    heads[i] = fs
  end
  local b = { frame = f, rows = {}, data = {}, heads = heads }
  local function Row(i)
    local r = b.rows[i]
    if r then return r end
    r = CreateFrame(id and "Button" or "Frame", nil, f)
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints(); r.stripe:SetColorTexture(1, 1, 1, 0.04)
    if id then
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints(); hl:SetColorTexture(1, 0.82, 0, 0.08)
      r.detail = Font(r, "GameFontHighlightSmall"); r.detail:SetJustifyV("TOP")
      r:SetScript("OnClick", function()
        local d = b.data[r.index]
        if d and d.onClick then d.onClick(); return end
        if not (d and d.detail) then return end
        local k = id .. "/" .. tostring(d.key)
        MB.expanded[k] = not MB.expanded[k]
        MB.Relayout()
      end)
    end
    r.cells = {}
    for c, def in ipairs(columns) do
      local fs = Font(r, "GameFontHighlightSmall")
      fs:SetJustifyH(def[3] or "LEFT"); fs:SetJustifyV("TOP")
      r.cells[c] = fs
    end
    -- (6.0.2) a cell's own tooltip (data.tips[column]), on hover; the row still opens on a click
    if id then
      local function tipCheck(self)
        local d = b.data[self.index]
        local tips, over = d and d.tips, nil
        if tips then
          for c, t in pairs(tips) do
            local fs = self.cells[c]
            if t and fs and fs.IsMouseOver and fs:IsMouseOver() then over = c; break end
          end
        end
        if over ~= self.tipCell then
          self.tipCell = over
          if over then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetText(tips[over], 1, 1, 1, 1, true)
            GameTooltip:Show()
          else
            GameTooltip:Hide()
          end
        end
      end
      r:SetScript("OnEnter", function(self) self:SetScript("OnUpdate", tipCheck) end)
      r:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        if self.tipCell then self.tipCell = nil; GameTooltip:Hide() end
      end)
    end
    b.rows[i] = r
    return r
  end
  function b.SetRows(rows) b.data = rows or {} end
  function b.Layout(w)
    local fixed, flex = 0, 0
    for _, c in ipairs(columns) do if (c[2] or 0) > 0 then fixed = fixed + c[2] else flex = flex + 1 end end
    local rest = math.max(20, (w - fixed - 4 * (#columns - 1)) / math.max(1, flex))
    local xs, ws, x = {}, {}, 0
    for i, c in ipairs(columns) do
      xs[i], ws[i] = x, (c[2] or 0) > 0 and c[2] or rest
      x = x + ws[i] + 4
      heads[i]:ClearAllPoints(); heads[i]:SetPoint("TOPLEFT", f, "TOPLEFT", xs[i], 0); heads[i]:SetWidth(ws[i])
    end
    local y = 16
    for i, data in ipairs(b.data) do
      local r = Row(i)
      r.index = i
      local rh = 14
      local open = id and data.detail and MB.expanded[id .. "/" .. tostring(data.key)]
      for c, fs in ipairs(r.cells) do
        fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", r, "TOPLEFT", xs[c], -2); fs:SetWidth(ws[c])
        local text = data[c] ~= nil and tostring(data[c]) or ""
        if c == 1 and id and data.detail then text = "|cffffd100" .. (open and "-" or "+") .. "|r " .. text end
        fs:SetText(text)
        local color = data.colors and data.colors[c]
        if color then fs:SetTextColor(color[1], color[2], color[3]) else fs:SetTextColor(1, 1, 1) end
        rh = math.max(rh, math.ceil(fs:GetStringHeight() or 12) + 4)
      end
      if r.detail then
        r.detail:SetShown(open and true or false)
        if open then
          r.detail:ClearAllPoints(); r.detail:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -rh); r.detail:SetWidth(w - 16)
          r.detail:SetText(data.detail)
          rh = rh + math.ceil(r.detail:GetStringHeight() or 12) + 8
        end
      end
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y); r:SetSize(w, rh)
      r.stripe:SetShown(i % 2 == 1)
      r:Show()
      y = y + rh
    end
    for i = #b.data + 1, #b.rows do b.rows[i]:Hide() end
    return y
  end
  return col.Add(b)
end

-- a row of choices (labels), one selected, and optionally a box for a number of your own.
-- onPick(value) is called with the choice's value or the number typed (Enter).
function B.Choices(col, label, choices, onPick, custom)
  local f = CreateFrame("Frame", nil, col.frame)
  local b = { frame = f, buttons = {}, selected = nil }
  local title = Font(f, "GameFontNormalSmall", label)
  title:SetPoint("LEFT", 0, 0)
  local x = math.ceil((title:GetStringWidth() or 60) + 8)
  for i, c in ipairs(choices) do
    local btn = CreateFrame("Button", nil, f)
    btn:SetHeight(20)
    btn.text = Font(btn, "GameFontHighlightSmall", c.label); btn.text:SetPoint("CENTER")
    btn:SetWidth(math.ceil((btn.text:GetStringWidth() or 20) + 14))
    local bg = btn:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.35)
    local hl = btn:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
    btn.sel = btn:CreateTexture(nil, "ARTWORK")
    btn.sel:SetPoint("BOTTOMLEFT", 3, 0); btn.sel:SetPoint("BOTTOMRIGHT", -3, 0); btn.sel:SetHeight(2)
    btn.sel:SetColorTexture(1, 0.82, 0, 0.9)
    btn.value = c.value
    btn:SetPoint("LEFT", f, "LEFT", x, 0)
    x = x + (btn:GetWidth() or 30) + 4
    btn:SetScript("OnClick", function() onPick(c.value) end)
    b.buttons[i] = btn
  end
  if custom then
    local ok, box = pcall(CreateFrame, "EditBox", nil, f, "InputBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, f) end
    box:SetSize(40, 20); box:SetAutoFocus(false); box:SetNumeric(true); box:SetMaxLetters(4)
    box:SetPoint("LEFT", f, "LEFT", x + 6, 0)
    box:SetScript("OnEnterPressed", function(self)
      local n = tonumber(self:GetText())
      self:ClearFocus()
      if n and n >= 1 and n <= 1000 then onPick(math.floor(n)) end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    b.box = box
    local hint = Font(f, "GameFontDisableSmall", "your own (Enter)")
    hint:SetPoint("LEFT", box, "RIGHT", 6, 0)
  end
  function b.Select(value)
    b.selected = value
    local preset = false
    for _, btn in ipairs(b.buttons) do
      local on = btn.value == value
      preset = preset or on
      btn.sel:SetShown(on)
      if on then btn.text:SetTextColor(1, 0.82, 0) else btn.text:SetTextColor(1, 1, 1) end
    end
    if b.box and not b.box:HasFocus() then b.box:SetText(preset and "" or tostring(value)) end
  end
  function b.Layout() return 22 end
  return col.Add(b)
end

-- a bar chart: one row a bar (label, bar, value). SetBars(list): { label, frac (0-1), text, color =
-- {r,g,b} }; segments = { { frac, color } } instead of frac for a bar split in parts. Rows are made
-- once and reused.
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
function B.Bars(col, labelWidth, valueWidth)
  local f = CreateFrame("Frame", nil, col.frame)
  local b = { frame = f, rows = {}, data = {}, labelWidth = labelWidth or 112, valueWidth = valueWidth or 40 }
  local function Seg(r, i)
    r.segs[i] = r.segs[i] or r:CreateTexture(nil, "ARTWORK")
    local t = r.segs[i]
    t:SetTexture(BAR_TEXTURE)
    return t
  end
  local function Row(i)
    local r = b.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r.label = Font(r, "GameFontHighlightSmall"); r.label:SetPoint("LEFT", 0, 0); r.label:SetWidth(b.labelWidth)
    r.label:SetWordWrap(false)
    r.track = r:CreateTexture(nil, "BACKGROUND")
    r.track:SetColorTexture(0, 0, 0, 0.45)
    r.value = Font(r, "GameFontHighlightSmall"); r.value:SetPoint("RIGHT", 0, 0); r.value:SetJustifyH("RIGHT"); r.value:SetWidth(b.valueWidth)
    r.segs = {}
    b.rows[i] = r
    return r
  end
  function b.SetBars(list) b.data = list or {} end
  function b.Layout(w)
    local barX = b.labelWidth + 4
    local barW = math.max(20, w - barX - b.valueWidth - 6)
    local y = 0
    for i, d in ipairs(b.data) do
      local r = Row(i)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y); r:SetSize(w, 14)
      r.label:SetText(d.label or "")
      r.value:SetText(d.text or "")
      r.track:ClearAllPoints(); r.track:SetPoint("LEFT", r, "LEFT", barX, 0); r.track:SetSize(barW, 10)
      local segs = d.segments or { { d.frac or 0, d.color } }
      local x = 0
      for j, sg in ipairs(segs) do
        local t = Seg(r, j)
        local frac = math.max(0, math.min(1, sg[1] or 0))
        local sw = math.floor(frac * barW + 0.5)
        local c = sg[2] or { 0.8, 0.8, 0.8 }
        t:SetVertexColor(c[1], c[2], c[3], 0.95)
        t:ClearAllPoints(); t:SetPoint("LEFT", r, "LEFT", barX + x, 0); t:SetSize(math.max(1, sw), 10)
        t:SetShown(sw > 0)
        x = x + sw
      end
      for j = #segs + 1, #r.segs do r.segs[j]:Hide() end
      r:Show()
      y = y + 16
    end
    for i = #b.data + 1, #b.rows do b.rows[i]:Hide() end
    return y
  end
  return col.Add(b)
end

---------------------------------------------------------------------------
-- The numbers: the engine's read-only inspector (Engine/Engine/ModelInspector.lua). Each number has
-- a state: ok (0 included), na, unknown, incomplete; a page never shows 0 for something not known.
---------------------------------------------------------------------------
local SOURCE_COLOR = {}
for _, s in ipairs(MB.SOURCES) do SOURCE_COLOR[s[1]] = s[2] end
MB.SOURCE_COLOR = SOURCE_COLOR

local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
local GOLD, WHITE, DIM, WARN = "|cffffd100", "|cffffffff", "|cff9d9d9d", "|cffff9933"
-- (6.0 M4) the engine's Insights and the current context
local function Ins() return ns.Engine and ns.Engine.Insights end
local function EngCtx() return ns.Engine and ns.Engine.Context and ns.Engine.Context() end

-- 1234567.8 -> "1,234,567.8" (dec decimals)
local function Num(v, dec)
  local s = string.format("%." .. (dec or 0) .. "f", v)
  local int, frac = s:match("^(-?%d+)(.*)$")
  int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^(-?),", "%1")
  return int .. frac
end
MB.Num = Num

local DECIMALS = { dps = 1, hps = 1, tps = 1, ehp = 0 }
-- a metric's value as shown: the number, or N/A / Unknown (never a made-up 0); color code too
function MB.Value(m)
  if not m then return "Unknown", WARN end
  if m.state == "ok" then return Num(m.value, DECIMALS[m.key] or 1), WHITE end
  if m.state == "na" then return "N/A", DIM end
  if m.state == "incomplete" then return "Incomplete", WARN end
  return "Unknown", WARN
end

function MB.SourceTag(name) return Hex(SOURCE_COLOR[name] or GREY) .. name .. "|r" end

-- the current character's snapshot, or { ok = false, why }
function MB.Snapshot()
  local MI = ns.Engine and ns.Engine.ModelInspector
  if not MI then return { ok = false, state = "unknown", why = "Equip This!'s engine isn't loaded" } end
  local ok, snap = pcall(MI.Get)
  if not ok then return { ok = false, state = "unknown", why = tostring(snap) } end
  return snap
end

-- the right pane's four numbers
local GLANCE = { "dps", "hps", "tps", "ehp" }
function MB.UpdateGlance(snap)
  local o = MB.overlay
  if not (o and o.glance) then return end
  for i, key in ipairs(GLANCE) do
    local m = snap.ok and snap.metrics[key] or nil
    local text, color = MB.Value(m)
    if not snap.ok then text, color = snap.state == "incomplete" and "Incomplete" or "Unknown", WARN end
    if m and m.incomplete and m.state == "ok" then text = text .. "*" end
    o.glance[i].value:SetText(color .. text .. "|r")
  end
end

---------------------------------------------------------------------------
-- Overview
---------------------------------------------------------------------------
local ROLE = { tank = "tank (gear judged by threat)", healer = "healer (gear judged by healing)", melee = "melee (gear judged by damage)",
  ranged = "ranged (gear judged by damage)", caster = "caster (gear judged by damage)" }

local function MetricText(snap, m)
  local value, color = MB.Value(m)
  local lines = {}
  local tags = {}
  for _, src in ipairs(m.sources or {}) do tags[#tags + 1] = MB.SourceTag(src) end
  lines[1] = GOLD .. m.label .. "|r:  " .. color .. value .. "|r"
  lines[2] = DIM .. m.explain .. "|r"
  if m.state == "ok" then
    local main = snap.main == m.key
    local note = "Calculated"
    if main then
      note = note .. ". " .. GOLD .. "Your gear is judged mostly by this|r"
      if (snap.mix or 0) > 0 and m.key ~= "ehp" then note = note .. string.format(" (%d%% survival mixed in)", snap.mix * 100 + 0.5) end
    elseif m.key == "ehp" and (snap.mix or 0) > 0 then
      note = note .. string.format(". Counts %d%% when your gear is judged", snap.mix * 100 + 0.5)
    end
    lines[3] = note .. "."
  elseif m.state == "na" then lines[3] = DIM .. "Not applicable: " .. (m.why or "") .. ".|r"
  else lines[3] = WARN .. "Unknown: " .. (m.why or "not worked out") .. ".|r" end
  if m.incomplete then lines[#lines + 1] = WARN .. "Incomplete: " .. m.incomplete .. ".|r" end
  if #tags > 0 and m.state ~= "na" then lines[#lines + 1] = "From: " .. table.concat(tags, ", ") end
  return table.concat(lines, "\n")
end

local function CharacterText(snap)
  local c = snap.character
  local lines = {}
  lines[1] = WHITE .. (c.name or "?") .. (c.realm and c.realm ~= "" and (" - " .. c.realm) or "") .. "|r"
  lines[2] = string.format("Level %s %s %s", tostring(c.level or "?"), c.race or "", c.className or c.class or "")
  local trees = {}
  for _, t in ipairs(c.trees or {}) do trees[#trees + 1] = string.format("%s %d", t.name or "?", t.points or 0) end
  lines[3] = "Spec: " .. (c.spec and (WHITE .. c.spec .. "|r") or (DIM .. "none yet|r")) .. (#trees > 0 and (DIM .. "  (" .. table.concat(trees, ", ") .. ")|r") or "")
  lines[4] = "Played as: " .. (ROLE[c.role] or c.role or "?")
  local gear = string.format("Gear: %d item(s) worn", c.worn or 0)
  if (c.loading or 0) > 0 then gear = gear .. WARN .. string.format(", %d still loading", c.loading) .. "|r" end
  lines[5] = gear
  if c.mainHand then lines[#lines + 1] = "Main hand: " .. c.mainHand .. (c.offHand and ("; off hand: " .. c.offHand) or "") end
  for _, set in ipairs(c.sets or {}) do lines[#lines + 1] = string.format("Set: %s (%d worn)", tostring(set.name or "?"), set.count or 0) end
  lines[#lines + 1] = string.format("Enemies are assumed to be level %d (yours +%d).", snap.attacker.level, snap.attacker.offset)
  local hit = MB.HitText(snap)
  if hit then lines[#lines + 1] = hit end
  if snap.skillNote then lines[#lines + 1] = WARN .. "Weapon skill: " .. snap.skillNote .. ".|r" end
  if snap.resSick then lines[#lines + 1] = WARN .. "You have Resurrection Sickness: your numbers are low until it wears off.|r" end
  return table.concat(lines, "\n")
end

local function SourceRows(snap)
  local rows = {}
  for _, key in ipairs(snap.order) do
    local m = snap.metrics[key]
    if m.state ~= "na" then
      rows[#rows + 1] = { GOLD .. m.label .. "|r", "" }
      for _, i in ipairs(m.inputs or {}) do
        rows[#rows + 1] = { "  " .. i.what .. (i.note and ("\n  " .. DIM .. i.note .. "|r") or ""), i.source, colors = { [2] = SOURCE_COLOR[i.source] } }
      end
    end
  end
  return rows
end

local function LearningText(snap)
  local l, r = snap.learning or {}, snap.rotation or {}
  local lines = { l.text or "" }
  lines[#lines + 1] = "How often you use your abilities: " .. MB.SourceTag(r.class or "Unavailable") .. (r.note and (DIM .. " - " .. r.note .. "|r") or "")
  -- (6.0) fights by how many enemies; gear is judged on the single-target ones
  local pr = l.profiles or {}
  if pr.single or pr.small or pr.large then
    local function n(x) return x and math.floor(x.fights + 0.5) or 0 end
    lines[#lines + 1] = DIM .. string.format("Your fights: %d single target, %d small packs (2-3), %d large packs (4+). Gear is judged on single target.",
      n(pr.single), n(pr.small), n(pr.large)) .. "|r"
  end
  if l.skipped and ((l.skipped.uptime or 0) > 0 or (l.skipped.unknown or 0) > 0) then
    lines[#lines + 1] = DIM .. string.format("Fights skipped: %d with too little auto-attacking, %d where enemies couldn't be counted.", l.skipped.uptime or 0, l.skipped.unknown or 0) .. "|r"
  end
  if r.class == "Learned" and r.uptime then lines[#lines + 1] = DIM .. string.format("Auto-attacking %d%% of the time in those fights.", r.uptime * 100 + 0.5) .. "|r" end
  return table.concat(lines, "\n")
end

-- Biggest contributors, as charts: each part's share of the total, largest first, every part shown;
-- effective health as one bar split into what you take and what's prevented
local DAMAGE_COLOR, HEAL_COLOR = { 0.85, 0.35, 0.2 }, { 0.3, 0.8, 0.35 }
local TAKEN_COLOR, SAVED_COLOR = { 0.75, 0.2, 0.2 }, { 0.35, 0.55, 0.85 }

local function Pct(frac)
  if frac > 0 and frac < 0.005 then return "<1%" end
  return string.format("%d%%", frac * 100 + 0.5)
end
MB.Pct = Pct

-- a part's name as shown: the engine's own lowercase names ("auto attack", "off-hand") in title case;
-- spell names (Blizzard's, already capitalized) as they are
function MB.PartName(name)
  name = tostring(name or "?")
  if not name:find("^%l") then return name end
  return (name:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

-- bars for a metric's parts, all of them (or nil when it has none)
function MB.PartBars(m, color)
  if not (m and m.state == "ok" and m.parts and #m.parts > 0) then return nil end
  local list = {}
  for _, p in ipairs(m.parts) do
    local frac = p.share or 0
    list[#list + 1] = { label = MB.PartName(p.name), frac = frac, text = Pct(frac), color = color }
  end
  return list
end

-- what "Prevented" is, with your numbers (info: Survival.EHP's)
function MB.PreventedText(e)
  local i = e.info
  local lines = {
    WHITE .. "Prevented|r" .. DIM .. ": damage that never reaches you: misses, your dodges, parries and blocks, " ..
    "and what armor and resistances soak up. Enemy crits count against you.|r",
  }
  local melee, spell = i.melee and Pct(math.max(0, i.melee)), i.spell and Pct(math.max(0, i.spell))
  local line = string.format("Of every 100 damage, you take %s", Num(i.taken * 100, 0))
  if melee and spell then line = line .. string.format(" (%s of melee damage, %s of spell damage)", melee, spell) end
  lines[#lines + 1] = DIM .. line .. ".|r"
  lines[#lines + 1] = DIM .. string.format("Effective health = health / the share you take: %s / %s = %s.",
    Num(e.health), string.format("%.3f", i.taken), Num(e.value)) .. "|r"
  return table.concat(lines, "\n")
end

local function TopCharts(page, snap)
  local d, h, t, e = snap.metrics.dps, snap.metrics.hps, snap.metrics.tps, snap.metrics.ehp
  local dBars, hBars = MB.PartBars(d, DAMAGE_COLOR), MB.PartBars(h, HEAL_COLOR)
  page.topDmgHead.visible, page.topDmg.visible = dBars ~= nil, dBars ~= nil
  if dBars then
    page.topDmgHead.SetText(GOLD .. "Damage|r  " .. DIM .. Num(d.value, 1) .. " a second|r")
    page.topDmg.SetBars(dBars)
  end
  page.topHealHead.visible, page.topHeal.visible = hBars ~= nil, hBars ~= nil
  if hBars then
    page.topHealHead.SetText(GOLD .. "Healing|r  " .. DIM .. Num(h.value, 1) .. " a second|r")
    page.topHeal.SetBars(hBars)
  end
  page.topThreat.visible = t and t.state == "ok" or false
  page.topThreat.SetText(GOLD .. "Threat|r  " .. DIM .. "the damage above, times your threat bonuses|r")
  local ehpOk = e and e.state == "ok" and e.info and e.info.taken and e.health
  page.topEhpHead.visible, page.topEhp.visible = ehpOk and true or false, ehpOk and true or false
  if ehpOk then
    local taken = math.max(0, math.min(1, e.info.taken))
    page.topEhpHead.SetText(GOLD .. "Effective health|r  " .. DIM .. Num(e.value) .. " (" .. Num(e.health) .. " health)|r")
    page.topEhp.SetBars({
      { label = "Damage you take", segments = { { taken, TAKEN_COLOR }, { 1 - taken, SAVED_COLOR } }, text = Pct(taken) },
      { label = "Prevented", frac = 1 - taken, text = Pct(1 - taken), color = SAVED_COLOR },
    })
    page.topEhpNote.SetText(MB.PreventedText(e))
  end
  page.topEhpNote.visible = ehpOk and true or false
  page.topNone.visible = not (dBars or hBars or ehpOk)
end

-- (5.7.1) your hit cap: how much more hit you need so you stop missing (Overview, Stat Weights)
function MB.HitText(snap)
  local Ev = ns.Engine and ns.Engine.Evaluator
  if not (Ev and Ev.HitCapText and snap and snap.ok) then return nil end
  local h = snap.hitCap
  local warn = h and h.need > 0.05
  return (warn and WARN or "") .. Ev.HitCapText(h) .. (warn and "|r" or "")
end

function MB.BuildOverview(page)
  page.status = B.Text(page.col, "", "GameFontHighlightSmall")
  page.status.visible = false
  local function part(i, title, open)
    local e = B.Expandable(page.col, "overview/" .. i, title, open)
    page.parts[#page.parts + 1] = e
    return e
  end
  local nums = part(1, "Your numbers", true)
  page.metricText = {}
  for _, k in ipairs(GLANCE) do page.metricText[k] = B.Text(nums.body, "") end
  page.confidence = B.Text(nums.body, "")
  MB.BuildMixRow(page, nums.body)
  page.charText = B.Text(part(2, "Your character").body, "")
  page.srcTable = B.Table(part(3, "Where the numbers come from").body, { { "Input", 0 }, { "Source", 72 } })
  page.learnText = B.Text(part(4, "Learning from your fights").body, "")
  local top = part(5, "Biggest contributors").body
  page.topDmgHead = B.Text(top, ""); page.topDmg = B.Bars(top)
  page.topHealHead = B.Text(top, ""); page.topHeal = B.Bars(top)
  page.topThreat = B.Text(top, "")
  page.topEhpHead = B.Text(top, ""); page.topEhp = B.Bars(top); page.topEhpNote = B.Text(top, "")
  page.topNone = B.Text(top, DIM .. "Nothing worked out yet.|r")
  B.Text(top, DIM .. "Each bar: that part's share of the total. For which stats help you most, see Stat Weights and Recommended Stats.|r")
  page.buildText = B.Text(part(6, "Your build next to other raiders'").body, "")
  local health = part(7, "Model health").body
  page.healthTable = B.Table(health, { { "", 92 }, { "", 0 } })
  B.Text(health, DIM .. "Green: fine. Yellow: works, but less sure. Orange: missing. How sure Equip This! is goes by where your rotation comes from, how many fights it rests on, how recent they are, whether everything was read, and whether your first fights match Warcraft Logs. Temporary buffs (world buffs, flasks, food, blessings) are in the numbers while they're on.|r")
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    page.UpdateMix()
    if not snap.ok then
      page.status.visible = true
      page.status.SetText(WARN .. (snap.state == "incomplete" and "Incomplete: " or "Unknown: ") .. (snap.why or "") .. ".|r")
      for _, k in ipairs(GLANCE) do page.metricText[k].SetText(DIM .. "Not available until your character is read.|r") end
      page.charText.SetText(""); page.srcTable.SetRows({}); page.learnText.SetText("")
      for _, k in ipairs({ "topDmgHead", "topDmg", "topHealHead", "topHeal", "topThreat", "topEhpHead", "topEhp", "topEhpNote" }) do page[k].visible = false end
      page.topNone.visible = true
      return
    end
    page.status.visible = snap.incomplete ~= nil
    page.status.SetText(snap.incomplete and (WARN .. "Incomplete: " .. snap.incomplete .. ". The numbers update once it's read.|r") or "")
    for _, k in ipairs(GLANCE) do page.metricText[k].SetText(MetricText(snap, snap.metrics[k])) end
    page.charText.SetText(CharacterText(snap))
    page.srcTable.SetRows(SourceRows(snap))
    page.learnText.SetText(LearningText(snap))
    TopCharts(page, snap)
    page.buildText.SetText(MB.BuildText(snap.build))
    local I, ctx = Ins(), EngCtx()
    if I and ctx then
      local ok, list, c = pcall(I.Health, ctx)
      if ok then
        page.healthTable.SetRows(MB.HealthRows(list))
        page.confidence.SetText(MB.ConfidenceText(c))
      end
    end
  end
end

-- (5.7.0) your talents and enchants next to what most raiders of your spec use (Warcraft Logs)
function MB.BuildText(b)
  if not b then return DIM .. "No raid builds in this version.|r" end
  if b.none then return DIM .. "No logged raiders of your spec yet: nothing to compare with.|r" end
  local L = {}
  L[#L + 1] = string.format("From %d raiders of your spec%s in WoW: Forever's raids (Warcraft Logs).", b.players, b.tank and " who tank" or "")
  L[#L + 1] = string.format("Talents: you have %d of the %d that at least half of them take.", b.have, b.common)
  for _, t in ipairs(b.missing) do
    L[#L + 1] = string.format("  %sNot taken:|r %s %d/%d %s(%d%% take it)|r", WARN, t.name, t.rank, t.maxRank, DIM, t.share * 100 + 0.5)
  end
  for _, t in ipairs(b.lower) do
    L[#L + 1] = string.format("  %sFewer ranks:|r %s %d/%d, most take %d %s(%d%%)|r", WARN, t.name, t.mine, t.maxRank, t.rank, DIM, t.share * 100 + 0.5)
  end
  if #b.enchants > 0 then
    L[#L + 1] = "Enchants most of them use:"
    for _, e in ipairs(b.enchants) do
      local yours = e.same and ("|cff40d040yours too|r") or e.none and (WARN .. "you have none|r") or (DIM .. "yours: " .. (e.mineText or "another") .. "|r")
      L[#L + 1] = string.format("  %s: %s %s(%d%%)|r - %s", e.slotName, e.name, DIM, e.share * 100 + 0.5, yours)
    end
  end
  MB.SetupLines(L, b)
  L[#L + 1] = DIM .. "For you to judge: this changes no number, and a build that differs can be the right one for you.|r"
  return table.concat(L, "\n")
end

-- (6.0 M5) "1.10x the spec's median (44 players)": how those players did, kept apart from how many use it
function MB.PerfText(perf)
  if not perf then return "" end
  return DIM .. string.format(" - their damage %.2fx the spec's median (%d players)", perf.vsMedian, perf.n) .. "|r"
end

-- (test21) an item the client hasn't cached yet is asked for; the page refreshes when it arrives
MB.waitingItems = {}
local itemEvents
function MB.ItemName(id)
  -- (test22: Forever's client has C_Item.GetItemInfo, not the old global: names never showed)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local ok, name = false, nil
  if get then ok, name = pcall(get, id) end
  if ok and type(name) == "string" then return "[" .. name .. "]" end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  MB.waitingItems[id] = true
  if not itemEvents and CreateFrame then
    itemEvents = CreateFrame("Frame")
    itemEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    itemEvents:SetScript("OnEvent", function(_, _, itemID)
      if itemID and MB.waitingItems[itemID] then MB.waitingItems[itemID] = nil; MB.RefreshSoon() end
    end)
  end
  return "item " .. tostring(id)
end

-- weapons, common items and set bonuses next to raiders' (popularity first, how they did apart)
function MB.SetupLines(L, b)
  if not b.weapons then return end
  if #b.weapons.list > 0 then
    L[#L + 1] = "Weapons:"
    for _, w in ipairs(b.weapons.list) do
      L[#L + 1] = string.format("  %s %s(%d%%)|r%s%s", w.setup, DIM, w.share * 100 + 0.5, w.mine and " - |cff40d040yours too|r" or "", MB.PerfText(w.perf))
    end
    if b.weapons.mine and not b.weapons.list[1].mine then
      local any = false
      for _, w in ipairs(b.weapons.list) do any = any or w.mine end
      if not any then L[#L + 1] = string.format("  %sYours: %s (few raiders use it)|r", DIM, b.weapons.mine) end
    end
  end
  if #b.items > 0 then
    L[#L + 1] = "Common items in slots where you wear none of the common ones:"
    for _, it in ipairs(b.items) do
      L[#L + 1] = string.format("  %s: %s %s(%d%%)|r%s", it.slotName, MB.ItemName(it.id), DIM, it.share * 100 + 0.5, MB.PerfText(it.perf))
    end
  end
  if #b.sets > 0 then
    L[#L + 1] = "Set bonuses:"
    for _, st in ipairs(b.sets) do
      L[#L + 1] = string.format("  %s: %d pieces %s(%d%% of them)|r - %s%s", st.name or ("set " .. st.id), st.pieces, DIM, st.share * 100 + 0.5,
        st.mine > 0 and string.format("you wear %d", st.mine) or (DIM .. "you wear none|r"), MB.PerfText(st.perf))
    end
  end
  L[#L + 1] = DIM .. "How those players did is a correlation, not a cause: better-geared players use the best items. Raiders' items may come from raids you haven't done.|r"
end

---------------------------------------------------------------------------
-- DPS and Healing (milestone 3): ability by ability, each row opening on its calculation
---------------------------------------------------------------------------
local GOOD, BAD = "|cff40d040", "|cffff4040"

-- a step's value as shown
function MB.StepValue(v, unit)
  if v == nil then return DIM .. "not known|r" end
  if unit == "%" then return string.format("%.1f%%", v) end
  if unit == "s" then return (string.format("%.2f", v):gsub("%.?0+$", "")) .. " s" end
  if unit == "/min" then return string.format("%.1f a minute", v) end
  if unit == "x" then return string.format("%.3f", v) end
  return Num(v, math.abs(v) >= 100 and 0 or 1)
end

-- an ability's calculation, as the text under its row
function MB.CalcText(r, default)
  local lines = {}
  for _, st in ipairs(r.steps or {}) do
    local line = st.what .. ": " .. WHITE .. MB.StepValue(st.value, st.unit) .. "|r"
    if st.source then line = line .. "  " .. MB.SourceTag(st.source) end
    if st.note then line = line .. DIM .. " - " .. st.note .. "|r" end
    lines[#lines + 1] = line
  end
  if r.formula then lines[#lines + 1] = GOLD .. "How: |r" .. r.formula end
  if default then
    local per, val = default.perMin[r.name], default.value[r.name]
    if val then
      lines[#lines + 1] = DIM .. string.format("Without your fights (the default): %s%s.", Num(val, 1) .. " a second",
        per and string.format(", %.1f a minute", per) or "") .. "|r"
    else
      lines[#lines + 1] = DIM .. "Without your fights (the default): not used.|r"
    end
  end
  return table.concat(lines, "\n")
end

local function PerCastText(v) return v and Num(v, v >= 100 and 0 or 1) or (DIM .. "-|r") end
local function PerMinText(v) return v and string.format("%.1f", v) or (DIM .. "-|r") end

-- the rows of an ability table
function MB.AbilityRows(rows, default)
  local out = {}
  for _, r in ipairs(rows or {}) do
    out[#out + 1] = { MB.PartName(r.name), PerCastText(r.perCast), PerMinText(r.perMin), Num(r.value, 1),
      r.share and MB.Pct(r.share) or "", r.source or "", key = r.name, detail = MB.CalcText(r, default),
      colors = { [6] = SOURCE_COLOR[r.source] } }
  end
  return out
end

-- what the default rotation is, in a few words
function MB.DefaultName(d)
  if d.source == "logs" then return "the default from Warcraft Logs" end
  if d.source == "none" then return "the default, without your spells" end
  return "the default: abilities whenever ready, best spells in between"
end

-- one line comparing your number with the default rotation's
local function DefaultLine(snap, key, label)
  local d = snap.default
  local m = snap.metrics[key]
  if not (d and m and m.state == "ok") then return nil end
  local v = d[key]
  if type(v) ~= "number" then return DIM .. "Without what it learned from your fights: no " .. label .. " in the default.|r" end
  local diff = m.value > 0 and (v - m.value) / m.value * 100 or 0
  return string.format("Without what it learned from your fights (%s): %s%s|r (%s%.0f%%).", MB.DefaultName(d),
    WHITE, Num(v, 1), diff >= 0 and "+" or "", diff)
end

local function TotalText(snap, key)
  local m = snap.metrics[key]
  local value, color = MB.Value(m)
  local lines = { GOLD .. m.label .. "|r:  " .. color .. value .. "|r" }
  if m.state ~= "ok" then
    lines[#lines + 1] = (m.state == "na" and DIM .. "Not applicable: " or WARN .. "Unknown: ") .. (m.why or "") .. ".|r"
    return table.concat(lines, "\n")
  end
  lines[#lines + 1] = DIM .. m.explain .. "|r"
  local tags = {}
  for _, src in ipairs(m.sources or {}) do tags[#tags + 1] = MB.SourceTag(src) end
  if #tags > 0 then lines[#lines + 1] = "From: " .. table.concat(tags, ", ") end
  local r = snap.rotation
  lines[#lines + 1] = "How often you use your abilities: " .. MB.SourceTag(r.class or "Unavailable") .. (r.note and (DIM .. " - " .. r.note .. "|r") or "")
  local dl = DefaultLine(snap, key, key == "hps" and "healing" or "damage")
  if dl then lines[#lines + 1] = dl end
  if r.source == "none" and key == "dps" then
    lines[#lines + 1] = WARN .. "Your spells aren't counted yet: they will be once Equip This! learns how you use them.|r"
  end
  local mana = snap.mana
  if mana and mana.limit and mana.limit < 1 then
    lines[#lines + 1] = WARN .. string.format("You run low on mana, so your spells are cast %d%% as often (see Healing, Mana).", mana.limit * 100 + 0.5) .. "|r"
  end
  if m.incomplete then lines[#lines + 1] = WARN .. "Incomplete: " .. m.incomplete .. ".|r" end
  return table.concat(lines, "\n")
end

-- "How often you use them": your rotation next to the default one, for one metric's abilities
-- ("dps": the DPS page's; heals are on the Healing page)
local ROTATION_KINDS = { spell = true, heal = true, strike = true, physical = true }
function MB.RotationRows(snap, which)
  local out = {}
  local d = snap.default
  for _, key in ipairs({ which or "dps" }) do
    for _, r in ipairs(snap.abilities and snap.abilities[key] or {}) do
      if ROTATION_KINDS[r.kind] then
        local def = d and d.perMin[r.name]
        out[#out + 1] = { MB.PartName(r.name), PerMinText(r.perMin), d and (def and string.format("%.1f", def) or (DIM .. "-|r")) or "",
          r.source or "", colors = { [4] = SOURCE_COLOR[r.source] } }
      end
    end
  end
  return out
end

local function Part(page, i, title, open)
  local e = B.Expandable(page.col, page.key .. "/" .. i, title, open)
  page.parts[#page.parts + 1] = e
  return e
end

local ABILITY_COLUMNS = { { "Ability", 0 }, { "Dmg/cast", 54, "RIGHT" }, { "Casts/min", 56, "RIGHT" }, { "DPS", 40, "RIGHT" },
  { "Share", 34, "RIGHT" }, { "Source", 58 } }
local HEAL_COLUMNS = { { "Spell", 0 }, { "Heal/cast", 54, "RIGHT" }, { "Casts/min", 56, "RIGHT" }, { "HPS", 40, "RIGHT" },
  { "Share", 34, "RIGHT" }, { "Source", 58 } }

-- shared: the page's "not read yet" state
local function NotRead(page, snap)
  page.status.visible = true
  page.status.SetText(WARN .. (snap.state == "incomplete" and "Incomplete: " or "Unknown: ") .. (snap.why or "") .. ".|r")
end

---------------------------------------------------------------------------
-- (6.0 M4) your fights by profile, the model next to what was seen, you next to Warcraft Logs'
-- raiders, the model's health and one confidence (Engine.Insights)
---------------------------------------------------------------------------
MB.PROFILE_CHOICES = { { label = "Single target", value = "single" }, { label = "Small packs", value = "small" },
  { label = "Large packs", value = "large" } }
MB.profileView = "single"
local CONF_COLOR = { high = "|cff40d040", medium = "|cffffd100", low = WARN }

function MB.ConfidenceWord(level) return (CONF_COLOR[level] or DIM) .. tostring(level or "?") .. "|r" end

-- "Gear is judged on single target: yours (learned from your single-target fights)."
function MB.GearLine(pr)
  local g = pr and pr.gear
  if not g then return "" end
  return string.format("Gear is judged on single target: %s (%s).", g.source == "yours" and "how you play" or g.source, g.why)
end

-- the summary of one profile
-- (6.0.1) healing: Warcraft Logs' leaves out overhealing; Blizzard's meter's totalAmount isn't confirmed to
MB.HEAL_NOTE = "Their healing leaves out overhealing (Warcraft Logs). Whether Blizzard's meter leaves yours out isn't confirmed yet: /eqt probe heal shows both numbers."

-- (6.0.1) how sure, each on its own: "How sure: rotation high, damage moderate, healing not enough yet."
-- (hover-free: the reasons are in /eqt status)
local DIM_WORDS = { insufficient = "not enough yet", low = "low", moderate = "moderate", high = "high" }
local DIM_NAMES = { rotation = "rotation", damage = "damage", healing = "healing", placement = "your place among them", reference = "their numbers" }
function MB.DimsText(dims, order)
  if not dims then return nil end
  local parts = {}
  for _, k in ipairs(order) do
    local d = dims[k]
    if d and not (k == "healing" and d.level == "insufficient" and d.why and d.why:find("^healing read in 0")) then
      parts[#parts + 1] = DIM_NAMES[k] .. " " .. (DIM_WORDS[d.level] or d.level)
    end
  end
  if #parts == 0 then return nil end
  return DIM .. "How sure: " .. table.concat(parts, ", ") .. ".|r"
end

function MB.ProfileText(pr, name)
  local x
  for _, p in ipairs(pr.list) do if p.name == name then x = p end end
  if not x then return "" end
  local L = {}
  local min = Ins() and Ins().PROFILE_MIN or 3
  if x.fights == 0 then
    L[#L + 1] = DIM .. "No " .. x.label:lower() .. " fights recorded yet.|r"
  else
    local conf = ns.Engine.ModelInspector.CONFIDENCE_WORDS[x.confidence or "insufficient"] or "not rated"
    L[#L + 1] = string.format("%d fight(s)%s%s. Confidence: %s%s.", x.fights,
      x.seconds and string.format(", about %d s each", x.seconds + 0.5) or "",
      x.enemies and string.format(", %.1f enemies on average", x.enemies) or "", conf,
      x.se and string.format(" (+/-%.1f points)", x.se) or "")
    if x.seenDps then
      -- (6.0.1) all the damage over all the time (a long fight weighs more than a short one), and the
      -- middle fight's apart
      L[#L + 1] = MB.SourceTag("Observed") .. "  " .. string.format("In your fights: %s%s|r damage a second %s(all their damage over all their time, as a damage meter shows it: the target's armor and time not attacking included%s).|r",
        WHITE, Num(x.seenDps, 0), DIM,
        x.medianDps and (x.medianOf or 0) >= 2 and string.format("; your middle fight of the last %d: %s", x.medianOf, Num(x.medianDps, 0)) or "")
    end
    if x.seenHps then
      L[#L + 1] = MB.SourceTag("Observed") .. "  " .. string.format("Healing: %s%s|r a second %s(all your healing over the time it was read in, as Blizzard's meter counts it%s).|r", WHITE, Num(x.seenHps, 0), DIM,
        x.medianHps and string.format("; your middle fight: %s", Num(x.medianHps, 0)) or "")
    end
    if pr.healer and not x.seenHps then
      L[#L + 1] = MB.SourceTag("Unavailable") .. "  " .. DIM .. "Healing: not read from Blizzard's meter in these fights (never counted as none).|r"
    end
    local dt = MB.DimsText(x.dims, { "rotation", "damage", "healing" })
    if dt then L[#L + 1] = dt end
    local hist = Ins() and Ins().HistoryText and Ins().HistoryText(x.history)
    if hist then L[#L + 1] = DIM .. hist .. "|r" end
    if x.modelDps then
      -- (test23) over the whole fight, next to yours: the model's number while attacking counted every
      -- spell as if you were in melee throughout (1,355.8 against your 248 in a caster-heavy pack)
      local part = x.attacking and x.attacking < 0.95 and x.attacking > 0
      L[#L + 1] = MB.SourceTag("Inferred") .. "  " .. string.format("The model, playing as you did here: %s~%s|r damage a second %s(over the whole fight, before the target's armor%s).|r",
        WHITE, Num(x.modelDps * (part and x.attacking or 1), 0), DIM,
        part and string.format("; you were auto-attacking ~%d%% of it", math.floor(x.attacking * 100 + 0.5)) or "")
    elseif x.fights < min then
      L[#L + 1] = DIM .. string.format("The model's numbers show from %d fights.", min) .. "|r"
    end
  end
  L[#L + 1] = DIM .. (x.gear and "Gear is judged on this one." or "Gear isn't judged on this one: it's here to compare.") .. "|r"
  return table.concat(L, "\n")
end

local SEEN_NOTE = DIM .. "Model: its share of the model's damage. Learned: its share of the damage in your fights. Per min: casts (or hits) a minute of fighting, counted in your fights. Per hit: damage a cast (or hit) in your fights, what the model uses. Grey: the model's own numbers, before the target's armor, where Blizzard's meter can't count hits (auto attacks and procs). Click a row for more.|r"

function MB.SeenDetail(r, profile)
  local L = { GOLD .. MB.PartName(r.name) .. "|r" }
  local m, s = r.model, r.seen
  if r.notModelled then L[#L + 1] = WARN .. "Not in the model: it isn't counted in your numbers.|r" end
  if m then L[#L + 1] = string.format("The model: %s of your damage%s.", Pct(m.share), m.perMin and string.format(", %.1f a minute while attacking", m.perMin) or "") end
  if s then
    L[#L + 1] = string.format("Your fights: %s of your damage%s%s%s.", Pct(s.share), s.dps and string.format(", %s a second", Num(s.dps, 1)) or "",
      s.perMin and string.format(", %.1f casts a minute", s.perMin) or "", s.perCast and string.format(", %s a cast", Num(s.perCast, 0)) or "")
    if not s.perCast then
      L[#L + 1] = DIM .. "No casts to count (auto attacks and procs): Blizzard's meter gives each ability's total damage, not its hits."
        .. (m and m.unitDamage and string.format(" The model's: %.1f %ss a minute of fighting, %s a %s before the target's armor (crits, glancing blows, misses and dodges counted).",
          m.unitPerMin or 0, m.unit, Num(m.unitDamage, 0), m.unit) or "") .. "|r"
    end
  else
    L[#L + 1] = DIM .. "Not seen in your fights.|r"
  end
  if s and s.perCast and m and m.basePerCast and m.basePerCast > 0 then
    local k = s.perCast / m.basePerCast
    L[#L + 1] = string.format("%sx%.2f%s Blizzard's data (%s a cast)%s", WHITE, k, "|r", Num(m.basePerCast, 0),
      DIM .. (k > 1.05 and ((profile and profile ~= "single") and ": here one cast can hit several enemies (Blizzard's data is one target, and one pulse for a totem)"
        or ": it hits harder on Forever, or crits more") or (k < 0.95 and (m.dot and ": its damage over time was cut short (the enemy died first, or you cast it again before it ended), or it missed or was resisted"
        or m.spell and ": it missed or was resisted, or the enemy died first"
        or ": the target's armor, misses and dodges cut it, or the enemy died first") or ""))
      .. ((profile and profile ~= "single") and "." or ". The model uses what your fights show.") .. "|r")
  end
  if m and s and math.abs(m.share - s.share) >= 0.05 then
    L[#L + 1] = DIM .. "The model's share and yours differ: for auto attacks and procs the model works out how often they happen, and the target's armor isn't in it.|r"
  end
  return table.concat(L, "\n")
end

-- (6.0.2) on hover over a grey Per min or Per hit: it's the model's number, not counted in your fights
function MB.ModelCellTip(m, column)
  local what = column == "min" and string.format("%ss a minute of fighting", m.unit) or string.format("Damage a %s, before the target's armor", m.unit)
  return string.format("%s: the model's number, not your fights'.\n\nBlizzard's meter gives auto attacks' and procs' total damage, not their hits, so this is worked out by the model "
    .. "(your weapon, attack power, haste, crits, glancing blows, misses and dodges)%s. Learned and the expanded row's damage a second are your fights'.",
    what, column == "min" and ", times the share of your fights' time you were auto-attacking" or "")
end

function MB.SeenRows(ab)
  local out = {}
  for _, r in ipairs(ab.rows or {}) do
    local m, s = r.model, r.seen
    out[#out + 1] = { (r.notModelled and DIM or "") .. MB.PartName(r.name) .. (r.notModelled and "|r" or ""),
      m and Pct(m.share) or (DIM .. "-|r"), s and Pct(s.share) or (DIM .. "-|r"),
      -- (6.0.2) counted in your fights; else the model's, grey (no hits in Blizzard's meter)
      s and s.perMin and string.format("%.1f", s.perMin) or m and m.unitPerMin and (DIM .. string.format("%.1f", m.unitPerMin) .. "|r") or (DIM .. "-|r"),
      s and s.perCast and Num(s.perCast, 0) or m and m.unitDamage and (DIM .. Num(m.unitDamage, 0) .. "|r") or (DIM .. "-|r"),
      key = r.name, detail = MB.SeenDetail(r, ab.profile),
      tips = {
        [4] = not (s and s.perMin) and m and m.unitPerMin and MB.ModelCellTip(m, "min") or nil,
        [5] = not (s and s.perCast) and m and m.unitDamage and MB.ModelCellTip(m, "hit") or nil } }
  end
  return out
end

-- you next to Warcraft Logs' raiders
local VS_SHORT = { few = "too few fights", missing = "you don't have it", context = "different setting", similar = "similar",
  more = "you use it more", less = "possible opportunity" }
function MB.VsText(vs, bench)
  local pulled = ns.Engine.Reference and ns.Engine.Reference.PULLED or "?"
  if vs.none then
    if vs.packs then return DIM .. "No logged pulls of this kind for your spec yet: nothing to compare with.|r" .. MB.BenchText(bench) end
    return DIM .. "No logged raiders of your class yet: nothing to compare with.|r"
  end
  local L = {}
  if vs.packs then
    L[#L + 1] = string.format("Players: %d of your spec in %d pulls of %s enemies (level 55-60 dungeons, Warcraft Logs). You: your %d fight(s) of that kind.",
      vs.players or 0, vs.fights or 0, vs.profile == "small" and "2-3" or "4+", vs.yourFights or 0)
  else
    L[#L + 1] = string.format("Raiders: %d %s on %s (Warcraft Logs, %s). You: your %d single-target fight(s).", vs.players or 0,
      vs.borrowed and ("players of " .. vs.borrowed .. ", your class's closest logged spec") or "players of your spec",
      vs.classic and "Classic Era raids" or "WoW: Forever's raid bosses", pulled, vs.yourFights or 0)
  end
  if vs.context and vs.level and vs.level < 60 then
    L[#L + 1] = WARN .. string.format("You're level %d: these players are 60, so differences here are expected.", vs.level) .. "|r"
  end
  local bt = MB.BenchText(bench)
  if bt ~= "" then L[#L + 1] = bt:sub(2) end
  L[#L + 1] = DIM .. "Different isn't wrong: your talents, level, gear and fights decide what's right for you. Click a row for more.|r"
  return table.concat(L, "\n")
end

-- (6.0 M5) "\nDamage a second, players of your spec: P25 459 / median 603 / P75 721 / P90 847 (96 players). Yours: 512 (P25 to the median)."
local BENCH_WHERE = { raid = "on raid bosses", single = "in pulls of 1 enemy", small = "in pulls of 2-3 enemies", large = "in pulls of 4+ enemies" }
-- " Yours: 512 (P25 to the median)." when placed among fights like yours (6.0.1: direct); else your
-- number, not placed, and why
local MATCH_TEXT = { contextual = "your fights were mostly in other instances", approximate = "your fights were mostly out in the world, or from before Equip This! kept where" }
function MB.YoursText(b)
  if b.you and b.band then return string.format(" Yours: %s (%s).", Num(b.you, 0), b.band) end
  if b.you then
    return string.format(" Yours: %s, %snot placed: %s (%s).|r", Num(b.you, 0), DIM, b.why or "", MATCH_TEXT[b.match] or "")
  end
  if b.why then return DIM .. " Yours isn't placed: " .. b.why .. ".|r" end
  return ""
end

local function Pct(v) return v and string.format("%.0f%%", v * 100) or "?" end
-- (6.0.1) a tank: next to tanks of the spec only; the swings they avoided and blocked, and yours from the sheet
function MB.TankText(b)
  if b.none and b.notTankClass and b.profile == "single" then
    return "\n" .. MB.SourceTag("Unavailable") .. "  " .. DIM .. "Warcraft Logs doesn't list your class as a tank (it logs you as damage or healing), so there are no tanks of your class to compare with."
      .. " Your survival (effective health) and threat still count on tooltips; damage dealers' numbers are never used for a tank.|r"
  end
  if b.none then
    return "\n" .. MB.SourceTag("Unavailable") .. "  " .. DIM .. (b.profile == "single" and "No tanks of your spec logged on raid bosses yet: nothing to compare your tanking with."
      or "Tanks were left out of the logged dungeon pulls: nothing to compare your tanking with here.")
      .. " Damage dealers' numbers are never used for a tank.|r"
  end
  local r, L = b.ref, {}
  if b.enough then
    local s = MB.SourceTag("Warcraft Logs") .. "  " .. string.format("Damage a second of tanks of your spec on raid bosses: P25 %s / median %s / P75 %s%s %s(%d tanks, %d fights)|r.",
      Num(r.p25, 0), Num(r.p50, 0), Num(r.p75, 0), r.p90 and (" / P90 " .. Num(r.p90, 0)) or "", DIM, r.n or 0, r.fights or 0)
    s = s .. MB.YoursText(b)
    L[#L + 1] = s
  else
    L[#L + 1] = DIM .. string.format("Damage a second of tanks of your spec on raid bosses: only %d tank(s) logged, too few for a spread.|r", r.n or 0)
  end
  local function swings(label, d, mine)
    if not (d and d.p50) or (d.p75 or 0) == 0 then return end
    L[#L + 1] = MB.SourceTag("Warcraft Logs") .. "  " .. string.format("%s: median %s%s %s(%d tanks)|r.%s", label, Pct(d.p50),
      d.p25 and d.p75 and string.format(" (P25 %s to P75 %s)", Pct(d.p25), Pct(d.p75)) or "", DIM, d.n or 0,
      mine and string.format(" Your sheet: %s (%s, estimated).", Pct(mine), MB.SourceTag("Inferred")) or "")
  end
  local sh = b.sheet or {}
  swings("Boss swings avoided (miss, dodge, parry)", b.avoid, sh.avoid)
  swings("Boss swings blocked", b.block, sh.block)
  L[#L + 1] = DIM .. "Warcraft Logs keeps no threat, so damage is the closest number. Their swings include every attacker in the fight"
    .. (sh.attacker and string.format("; yours are against a level %d attacker", sh.attacker) or "") .. ". For context: they have raid buffs and other gear.|r"
  L[#L + 1] = MB.DimsText(b.dims, { "placement", "reference" })
  return "\n" .. table.concat(L, "\n")
end

function MB.BenchText(b)
  if b and b.tank then return MB.TankText(b) end
  if not b or b.none then return "" end
  local r = b.ref
  local what = b.metric == "hps" and "Healing a second" or "Damage a second"
  if not b.enough then
    return "\n" .. DIM .. string.format("%s %s: only %d player(s) logged, too few for a spread.|r", what, BENCH_WHERE[b.context] or "", r.n or 0)
  end
  local s = MB.SourceTag("Warcraft Logs") .. "  " .. string.format("%s of players of your spec %s: P25 %s / median %s / P75 %s%s %s(%d players, %d fights)|r.", what, BENCH_WHERE[b.context] or "",
    Num(r.p25, 0), Num(r.p50, 0), Num(r.p75, 0), r.p90 and (" / P90 " .. Num(r.p90, 0)) or "", DIM, r.n, r.fights or 0)
  s = s .. MB.YoursText(b)
  local dt = MB.DimsText(b.dims, { "placement", "reference" })
  local hn = b.healNote and ("\n" .. DIM .. MB.HEAL_NOTE .. "|r") or ""
  return "\n" .. s .. "\n" .. DIM .. "For context: they have raid buffs, other gear and other fights.|r" .. hn .. (dt and ("\n" .. dt) or "")
end

function MB.VsRows(vs)
  local out = {}
  local I = Ins()
  for _, r in ipairs(vs.rows or {}) do
    local you, ref = r.you and r.you.perMin, r.ref.perMin
    local detail = { GOLD .. MB.PartName(r.name) .. "|r" }
    detail[#detail + 1] = string.format("Raiders: %s of their damage%s.", Pct(r.ref.share), ref and string.format(", %.1f casts a minute", ref) or "")
    detail[#detail + 1] = r.you and string.format("You: %s of your damage%s.", Pct(r.you.share), you and string.format(", %.1f casts a minute", you) or "")
      or DIM .. "You: not seen in your fights.|r"
    detail[#detail + 1] = (r.verdict == "less" and WARN or DIM) .. ((I and I.VERDICT_TEXT[r.verdict]) or "") .. ".|r"
    out[#out + 1] = { MB.PartName(r.name), you and string.format("%.1f", you) or (DIM .. "-|r"), ref and string.format("%.1f", ref) or (DIM .. "-|r"),
      r.diff and string.format("%+d%%", r.diff * 100 + (r.diff >= 0 and 0.5 or -0.5)) or (DIM .. "-|r"),
      (r.verdict == "less" and WARN or DIM) .. (VS_SHORT[r.verdict] or "") .. "|r", key = r.name, detail = table.concat(detail, "\n") }
  end
  return out
end

-- the model's health (Overview)
local HEALTH_COLOR = { ok = "|cff40d040", warn = "|cffffd100", missing = WARN }
function MB.HealthRows(list)
  local out = {}
  for _, h in ipairs(list or {}) do
    out[#out + 1] = { GOLD .. h.what .. "|r", (HEALTH_COLOR[h.state] or "") .. h.text .. "|r" }
  end
  return out
end

-- "Confidence: medium (Warcraft Logs (181 raiders), until yours is learned)"
function MB.ConfidenceText(c)
  if not c then return "" end
  local why = {}
  for _, x in ipairs(c.factors or {}) do if x.level ~= "high" then why[#why + 1] = x.why end end
  return "How sure Equip This! is: " .. MB.ConfidenceWord(c.level) .. (#why > 0 and (DIM .. " (" .. table.concat(why, "; ") .. ")|r") or "")
end

function MB.BuildDPS(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  page.total = B.Text(Part(page, 1, "Total", true).body, "")
  -- (6.0 M4) your fights, by how many enemies: the model next to what was seen
  local fights = Part(page, 4, "Your fights", true).body
  page.gearLine = B.Text(fights, "")
  page.profiles = B.Choices(fights, "Fights:", MB.PROFILE_CHOICES, function(v) MB.profileView = v; page.Refresh(); MB.Relayout() end)
  page.profileText = B.Text(fights, "")
  page.seenTable = B.Table(fights, { { "Ability", 0 }, { "Model", 42, "RIGHT" }, { "Learned", 50, "RIGHT" }, { "Per min", 50, "RIGHT" },
    { "Per hit", 50, "RIGHT" } }, "dps/seen")
  B.Text(fights, SEEN_NOTE)
  local ab = Part(page, 2, "Abilities").body
  page.table = B.Table(ab, ABILITY_COLUMNS, "dps/calc")
  page.none = B.Text(ab, DIM .. "No damage worked out yet.|r")
  B.Text(ab, DIM .. "The model gear is judged with (single target). Dmg/cast: average damage each time. Casts/min: times a minute. Click a row to see how it's worked out.|r")
  local often = Part(page, 3, "How often you use them").body
  page.learn = B.Text(often, "")
  page.rotTable = B.Table(often, { { "Ability", 0 }, { "Yours", 50, "RIGHT" }, { "Default", 50, "RIGHT" }, { "Source", 58 } })
  page.rotNote = B.Text(often, "")
  local vs = Part(page, 5, "You and Warcraft Logs raiders").body
  page.vsText = B.Text(vs, "")
  page.vsTable = B.Table(vs, { { "Ability", 0 }, { "You", 36, "RIGHT" }, { "Raiders", 44, "RIGHT" }, { "Diff", 40, "RIGHT" }, { "", 96 } }, "dps/vs")
  B.Text(vs, DIM .. "You, Raiders: casts a minute of fighting.|r")
  function page.FightsRefresh()
    local I, ctx = Ins(), EngCtx()
    if not (I and ctx) then
      page.gearLine.SetText(""); page.profileText.SetText(""); page.seenTable.SetRows({}); page.vsText.SetText(""); page.vsTable.SetRows({})
      return
    end
    page.profiles.Select(MB.profileView)
    local pr = I.Profiles(ctx)
    page.gearLine.SetText(MB.GearLine(pr))
    page.profileText.SetText(MB.ProfileText(pr, MB.profileView))
    local rows = MB.SeenRows(I.Abilities(ctx, MB.profileView))
    page.seenTable.SetRows(rows)
    page.seenTable.visible = #rows > 0
    local v = I.VsReference(ctx, MB.profileView)
    local okB, bench = pcall(I.Benchmark, ctx, MB.profileView)
    page.vsText.SetText(MB.VsText(v, okB and bench or nil))
    local vr = MB.VsRows(v)
    page.vsTable.SetRows(vr)
    page.vsTable.visible = #vr > 0
  end
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    if not snap.ok then
      NotRead(page, snap)
      page.total.SetText(""); page.table.SetRows({}); page.rotTable.SetRows({}); page.learn.SetText(""); page.rotNote.SetText("")
      page.none.visible = true
      return
    end
    page.status.visible = false
    page.total.SetText(TotalText(snap, "dps"))
    local ok, err = pcall(page.FightsRefresh)
    if not ok then page.profileText.SetText(WARN .. "Couldn't read your fights: " .. tostring(err) .. "|r") end
    local rows = MB.AbilityRows(snap.abilities.dps, snap.default)
    page.table.SetRows(rows)
    page.table.visible, page.none.visible = #rows > 0, #rows == 0
    page.learn.SetText(LearningText(snap))
    local rot = MB.RotationRows(snap, "dps")
    page.rotTable.SetRows(rot)
    page.rotTable.visible = #rot > 0
    local note
    if #rot == 0 then
      note = DIM .. "Your damage is all auto attacks and procs, so how you play doesn't change it.|r"
    elseif snap.default then
      local d = snap.default
      local what = d.source == "none" and "only weapon strikes, whenever ready; no spells"
        or (d.source == "logs" and "Warcraft Logs' rotation for your spec" or "abilities whenever ready, best spells in between")
      note = DIM .. "Yours: times a minute, learned from your fights. Default: what's used until then (" .. what ..
        "). -: not used, or only its share of damage is known.|r"
    else
      note = DIM .. "This is the default (" .. (snap.rotation.note or "") .. "). Once Equip This! learns how you play, yours shows here too.|r"
    end
    page.rotNote.SetText(note)
  end
end

function MB.ManaText(snap)
  local m = snap.manaPlan or {}
  if m.status == "na" then return DIM .. "You don't use mana.|r" end
  local color = ({ sustainable = GOOD, partial = GOLD, unsustainable = BAD })[m.status] or WARN
  local lines = { "Mana: " .. color .. (m.label or "?") .. "|r" }
  local fight = string.format("%d s", m.fight or 180)
  if m.status == "insufficient" then
    lines[#lines + 1] = DIM .. "Not enough to go on: " .. (m.why or "") .. ".|r"
  elseif m.status == "sustainable" then
    if (m.cost or 0) <= 0 then lines[#lines + 1] = DIM .. (m.why or "your rotation casts no spells that cost mana") .. ": nothing to run out of.|r"
    else lines[#lines + 1] = string.format("You get back %s mana a second while casting, and spend %s: you don't run out.",
      Num(m.regen, 1), Num(m.cost, 1)) end
  elseif m.status == "partial" then
    lines[#lines + 1] = string.format("You'd run out after about %d s of nonstop casting. That's longer than a fight (%s), so it's fine, but a longer fight would run short.",
      m.oom + 0.5, fight)
  else
    if m.measured then
      lines[#lines + 1] = string.format("By these numbers you'd run out after about %d s of nonstop casting, before a %s fight ends. But your casting was learned from your real fights, so it's counted as you really did it.",
        m.oom + 0.5, fight)
    else
      lines[#lines + 1] = string.format("You'd run out after about %d s of nonstop casting, before the fight ends (%s), so your spells are counted %d%% as often to make the mana last.",
        m.oom + 0.5, fight, (m.limit or 1) * 100 + 0.5)
    end
  end
  return table.concat(lines, "\n")
end

function MB.ManaRows(snap)
  local m = snap.manaPlan or {}
  if m.status == "na" or m.pool == nil then return {} end
  local rows = {
    { "Mana pool", Num(m.pool), "Game data" },
    { "Mana back while casting", Num(m.regen, 1) .. " a second", "Game data" },
  }
  if m.cost then rows[#rows + 1] = { "Mana you spend", Num(m.cost, 1) .. " a second", "Inferred" } end
  rows[#rows + 1] = { "Fight length (/eqt fight <seconds>)", string.format("%d s", m.fight or 180), "Assumed" }
  if m.cost and m.cost > 0 then rows[#rows + 1] = { "Runs out after", m.oom and string.format("%d s", m.oom + 0.5) or "never", "Inferred" } end
  if m.limit and m.limit < 1 and not m.measured then rows[#rows + 1] = { "Spells cast", string.format("%d%% as often", m.limit * 100 + 0.5), "Inferred" } end
  for _, r in ipairs(rows) do r.colors = { [3] = SOURCE_COLOR[r[3]] } end
  return rows
end

local OVERHEAL = "Effective healing (after overhealing): " .. MB.SourceTag("Unavailable") ..
  DIM .. " - Blizzard's damage meter doesn't say which heals were wasted, so every point of healing counts here.|r"

function MB.BuildHealing(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  local tot = Part(page, 1, "Total", true).body
  page.total = B.Text(tot, "")
  page.overheal = B.Text(tot, OVERHEAL)
  local sp = Part(page, 2, "Spells", true).body
  page.table = B.Table(sp, HEAL_COLUMNS, "hps/calc")
  page.none = B.Text(sp, "")
  page.hint = B.Text(sp, DIM .. "Heal/cast: average healing each time. Casts/min: times a minute. Click a row to see how it's worked out.|r")
  page.manaPart = Part(page, 3, "Mana", true)
  page.mana = B.Text(page.manaPart.body, "")
  page.manaTable = B.Table(page.manaPart.body, { { "Input", 0 }, { "Value", 84, "RIGHT" }, { "Source", 58 } })
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    if not snap.ok then
      NotRead(page, snap)
      page.total.SetText(""); page.table.SetRows({}); page.mana.SetText(""); page.manaTable.SetRows({})
      return
    end
    page.status.visible = false
    local h = snap.metrics.hps
    page.total.SetText(TotalText(snap, "hps"))
    page.overheal.visible = h.state == "ok"
    local rows = MB.AbilityRows(snap.abilities.hps, snap.default)
    page.table.SetRows(rows)
    page.table.visible, page.hint.visible, page.none.visible = #rows > 0, #rows > 0, #rows == 0
    page.none.SetText(DIM .. (h.state == "ok" and "Your rotation has no heals." or ((h.state == "na" and "Not applicable: " or "Unknown: ") .. (h.why or "") .. ".")) .. "|r")
    -- mana: for those who use it
    local m = snap.manaPlan or {}
    page.manaPart.visible = m.status ~= "na"
    page.mana.SetText(MB.ManaText(snap))
    page.manaTable.SetRows(MB.ManaRows(snap))
  end
end

---------------------------------------------------------------------------
-- Survivability (milestone 4): effective health, the defenses behind it, what each stat adds
---------------------------------------------------------------------------
local TABLE_ROWS = {
  { "miss", "Misses you" }, { "dodge", "You dodge" }, { "parry", "You parry" }, { "block", "You block" },
  { "crit", "Critical hit (double damage)" }, { "crush", "Crushing blow (150% damage)" }, { "hit", "Normal hit" },
}
local AVOID_COLOR, HIT_COLOR = { 0.35, 0.55, 0.85 }, { 0.75, 0.2, 0.2 }
local SCHOOL_NAME = { RES_FIRE = "Fire", RES_FROST = "Frost", RES_NATURE = "Nature", RES_SHADOW = "Shadow", RES_ARCANE = "Arcane", RES_HOLY = "Holy" }
local SCHOOL_ORDER = { "RES_FIRE", "RES_FROST", "RES_NATURE", "RES_SHADOW", "RES_ARCANE", "RES_HOLY" }

-- the attack table as bars
function MB.TableBars(t)
  local out = {}
  for _, r in ipairs(TABLE_ROWS) do
    local v = t[r[1]] or 0
    if v > 0 or r[1] == "hit" or r[1] == "miss" or r[1] == "dodge" then
      local bad = r[1] == "crit" or r[1] == "crush" or r[1] == "hit"
      out[#out + 1] = { label = r[2], frac = v / 100, text = string.format("%.1f%%", v), color = bad and HIT_COLOR or AVOID_COLOR }
    end
  end
  return out
end

local function P1(v) return string.format("%.1f%%", (v or 0) * 100) end

-- why a defensive stat changes your effective health: the numbers that moved
function MB.ImpactText(sv, imp)
  if imp.state ~= "ok" then return DIM .. (imp.state == "na" and "Not applicable: " or "Unknown: ") .. (imp.why or "") .. ".|r" end
  local b, a = sv.before, imp.after
  local lines = {}
  local function changed(x, y, eps) return x and y and math.abs(x - y) > (eps or 1e-9) end
  if changed(b.health, a.health, 0.01) then
    local per = imp.key == "STA" and sv.hpPerSTA
    lines[#lines + 1] = string.format("Health: %s -> %s%s", Num(b.health), Num(a.health),
      per and (DIM .. string.format(" (%g a point of Stamina)", math.floor(per * 10 + 0.5) / 10) .. "|r") or "")
  end
  for _, r in ipairs(TABLE_ROWS) do
    local x, y = b.table[r[1]] or 0, a.table[r[1]] or 0
    if changed(x, y, 0.0005) then lines[#lines + 1] = string.format("%s: %.2f%% -> %.2f%%", r[2], x, y) end
  end
  if changed(b.armorReduction, a.armorReduction) then
    lines[#lines + 1] = string.format("Armor cuts melee damage by %s -> %s", P1(b.armorReduction), P1(a.armorReduction))
  end
  if changed(b.blockedTaken, a.blockedTaken) then
    lines[#lines + 1] = string.format("A blocked hit still does %s -> %s of its damage", P1(b.blockedTaken), P1(a.blockedTaken))
  end
  for _, k in ipairs(SCHOOL_ORDER) do
    local x, y = b.schools and b.schools[k], a.schools and a.schools[k]
    if x and y and changed(x.taken, y.taken) then
      lines[#lines + 1] = string.format("%s spells: you take %s -> %s of them %s", SCHOOL_NAME[k], P1(x.taken), P1(y.taken),
        DIM .. string.format("(%s is %s of all the damage you take)", SCHOOL_NAME[k], P1(x.part * sv.info.magicShare)) .. "|r")
    end
  end
  if #lines == 0 then lines[#lines + 1] = DIM .. "Nothing changes, so it's worth nothing to you here.|r" end
  -- (the share you take unchanged, e.g. Stamina: said so, not "53.9% -> 53.9%")
  if math.abs(a.taken - b.taken) < 0.00005 then
    lines[#lines + 1] = string.format("You still take %s of all damage, so effective health grows with your health: %s / %s = %s.",
      P1(b.taken), Num(a.health), string.format("%.3f", a.taken), Num(a.value))
  else
    lines[#lines + 1] = string.format("You take %s -> %s of all damage. Effective health = health / that share: %s / %s = %s.",
      P1(b.taken), P1(a.taken), Num(a.health), string.format("%.3f", a.taken), Num(a.value))
  end
  return table.concat(lines, "\n")
end

function MB.ImpactRows(sv)
  local out = {}
  for _, imp in ipairs(sv.impacts or {}) do
    if imp.state == "ok" then
      out[#out + 1] = { imp.label, Num(imp.ehp), string.format("%+.1f", imp.diff), string.format("%+.2f%%", imp.pct), key = imp.key,
        detail = MB.ImpactText(sv, imp), colors = { [3] = imp.diff > 0.05 and { 0.3, 0.9, 0.4 } or nil } }
    else
      out[#out + 1] = { imp.label, DIM .. (imp.state == "na" and "N/A" or "Unknown") .. "|r", "", "", key = imp.key, detail = MB.ImpactText(sv, imp) }
    end
  end
  return out
end

local function EhpText(snap)
  local sv, m = snap.survival, snap.metrics.ehp
  local value, color = MB.Value(m)
  local lines = { GOLD .. "Effective health|r:  " .. color .. value .. "|r" }
  if sv.state ~= "ok" then
    lines[#lines + 1] = WARN .. "Unknown: " .. (sv.why or "") .. ".|r"
    return table.concat(lines, "\n")
  end
  lines[#lines + 1] = DIM .. m.explain .. "|r"
  lines[#lines + 1] = MB.PreventedText(m)
  local i = sv.info
  lines[#lines + 1] = string.format("Spells are %s of the damage you take%s.", P1(i.magicShare),
    sv.leveling and " (the default while leveling: a raid's mix only counts at the level cap)" or " (your raid's)")
  if m.incomplete then lines[#lines + 1] = WARN .. "Incomplete: " .. m.incomplete .. ".|r" end
  return table.concat(lines, "\n")
end

local function DefenseText(sv)
  local i = sv.info
  local lines = {}
  lines[#lines + 1] = string.format("Armor: %s cuts melee damage by %s. %s", Num(i.armor), P1(i.armorReduction),
    i.assumedK and (MB.SourceTag("Inferred") .. DIM .. " - Classic's armor formula, level " .. i.attacker .. " enemy|r")
      or (MB.SourceTag("Game data") .. DIM .. " - Blizzard's, read in game|r"))
  if sv.hasShield then
    lines[#lines + 1] = string.format("Block value: a block takes %s off a hit. An enemy hits for %s (%s after armor), so a blocked hit still does %s of it.",
      Num(i.blockValue), Num(i.swingRaw), Num(i.swingRaw * (1 - i.armorReduction)), P1(i.blockedTaken))
  else
    lines[#lines + 1] = DIM .. "No shield equipped: you don't block.|r"
  end
  if not sv.canParry then lines[#lines + 1] = DIM .. "No parry on your character sheet: you can't parry.|r" end
  lines[#lines + 1] = string.format("Defense: %d against a level %d enemy (weapon skill %d). Each point above its skill: 0.04%% more misses, dodges, parries and blocks, and 0.04%% fewer crits.",
    i.defense, i.attacker, i.attacker * 5)
  return table.concat(lines, "\n")
end

function MB.ResRows(sv)
  local rows = {}
  for _, k in ipairs(SCHOOL_ORDER) do
    local sc = sv.info.schools and sv.info.schools[k]
    if sc then
      rows[#rows + 1] = { SCHOOL_NAME[k], tostring(math.floor((sv.res and sv.res[k] or 0) + 0.5)), P1(sc.part * sv.info.magicShare), P1(sc.taken) }
    end
  end
  return rows
end

function MB.BuildSurvival(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  local p1 = Part(page, 1, "Effective health", true).body
  page.total = B.Text(p1, "")
  page.takeBars = B.Bars(p1, 132)
  page.inputs = B.Table(p1, { { "Input", 0 }, { "Source", 72 } })
  local p2 = Part(page, 2, "Defenses", true).body
  page.tableHead = B.Text(p2, "")
  page.tableBars = B.Bars(p2, 150)
  page.defense = B.Text(p2, "")
  page.resTable = B.Table(p2, { { "Resistance", 0 }, { "Yours", 44, "RIGHT" }, { "Of all damage", 80, "RIGHT" }, { "You take", 60, "RIGHT" } })
  page.resNote = B.Text(p2, DIM .. "More resistance, less spell damage: on average 75% x resistance / (5 x the enemy's level), at most 75% (Classic's rule).|r")
  local p3 = Part(page, 3, "What each stat adds", true).body
  page.impacts = B.Table(p3, { { "Change", 0 }, { "EHP", 56, "RIGHT" }, { "+EHP", 52, "RIGHT" }, { "%", 52, "RIGHT" } }, "survival/why")
  B.Text(p3, DIM .. "Each line adds just that, on top of your gear now. They don't add up exactly. Click a line to see why.|r")
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    local sv = snap.ok and snap.survival
    if not snap.ok then NotRead(page, snap) else page.status.visible = false end
    local ok = sv and sv.state == "ok"
    page.total.SetText(snap.ok and EhpText(snap) or "")
    for _, k in ipairs({ "takeBars", "inputs", "tableHead", "tableBars", "defense", "resTable", "resNote", "impacts" }) do page[k].visible = ok and true or false end
    if not ok then return end
    local i = sv.info
    page.takeBars.SetBars({
      { label = "Melee damage you take", frac = math.min(1, i.melee), text = P1(i.melee), color = TAKEN_COLOR },
      { label = "Spell damage you take", frac = math.min(1, i.spell), text = P1(i.spell), color = TAKEN_COLOR },
      { label = "All damage you take", frac = math.min(1, i.taken), text = P1(i.taken), color = TAKEN_COLOR },
    })
    local rows = {}
    for _, inp in ipairs(snap.metrics.ehp.inputs or {}) do
      rows[#rows + 1] = { inp.what .. (inp.note and ("\n" .. DIM .. inp.note .. "|r") or ""), inp.source, colors = { [2] = SOURCE_COLOR[inp.source] } }
    end
    page.inputs.SetRows(rows)
    page.tableHead.SetText(string.format("How a level %d enemy's swings land on you %s:", i.attacker,
      DIM .. "(from your character sheet, adjusted for its level)|r"))
    page.tableBars.SetBars(MB.TableBars(i.table))
    page.defense.SetText(DefenseText(sv))
    page.resTable.SetRows(MB.ResRows(sv))
    page.impacts.SetRows(MB.ImpactRows(sv))
  end
end

---------------------------------------------------------------------------
-- Stat Weights (milestone 5): what a few more points of each stat do, and how your stats connect
---------------------------------------------------------------------------
MB.weightStep = 10
MB.STEPS = { { label = "+1", value = 1 }, { label = "+5", value = 5 }, { label = "+10", value = 10 }, { label = "+20", value = 20 } }
local METRIC_KEYS = { "dps", "hps", "tps", "ehp" }
local METRIC_NAMES = { dps = "Damage per second", hps = "Healing per second", tps = "Threat per second", ehp = "Effective health" }

local function Signed(v, dec) return (v >= 0 and "+" or "") .. Num(v, dec) end

-- a weights cell: the change, and under it the change in %
function MB.WeightCell(x, key)
  if not x then return "" end
  if x.state == "unknown" then return WARN .. "?|r" end
  if x.state ~= "ok" then return DIM .. "-|r" end
  if math.abs(x.diff) < 0.00005 then return DIM .. "0|r" end
  local dec = key == "ehp" and 0 or 1
  if math.abs(x.diff) < (key == "ehp" and 0.5 or 0.05) then dec = 2 end
  return Signed(x.diff, dec) .. (x.pct and ("\n" .. DIM .. string.format("%+.2f%%", x.pct) .. "|r") or "")
end

-- a converted stat as text: "attack power 120 -> 140 (+20)"
local function ConvertText(c)
  local d = c.after - c.before
  if c.unit == "%" then return string.format("%s %.2f%% -> %.2f%% (%+.2f%%)", c.what, c.before, c.after, d) end
  local dec = math.abs(d) < 1 and 2 or (math.abs(d) < 10 and 1 or 0)
  return string.format("%s %s -> %s (%s)", c.what, Num(c.before, dec), Num(c.after, dec), Signed(d, dec))
end

function MB.WeightText(w, row)
  local lines = {}
  if row.unknown then return WARN .. "Unknown: " .. row.unknown .. ". Until it's known, this stat can't be valued.|r" end
  if #row.converts > 0 then
    lines[#lines + 1] = GOLD .. string.format("+%d %s becomes:|r", w.step, row.name)
    for _, c in ipairs(row.converts) do lines[#lines + 1] = "  " .. ConvertText(c) end
  else
    lines[#lines + 1] = DIM .. "It does nothing for you.|r"
  end
  -- (6.0 M4) which of your abilities it helps
  local ab = {}
  for i, a in ipairs(row.abilities or {}) do
    if i <= 4 and a.diff > 0 then ab[#ab + 1] = string.format("%s %s", MB.PartName(a.name), Signed(a.diff, a.diff < 0.05 and 2 or 1)) end
  end
  if #ab > 0 then lines[#lines + 1] = GOLD .. "Helps most:|r " .. table.concat(ab, ", ") .. DIM .. string.format(" (%s a second)", w.main == "hps" and "healing" or "damage") .. "|r" end
  for _, m in ipairs(METRIC_KEYS) do
    local x = row.metrics[m]
    if x.state == "ok" and math.abs(x.diff) < 0.00005 then
      lines[#lines + 1] = string.format("%s: %s (no change)", METRIC_NAMES[m], Num(x.before, m == "ehp" and 0 or 1))
    elseif x.state == "ok" then
      local dec = m == "ehp" and 0 or 1
      lines[#lines + 1] = string.format("%s: %s -> %s (%s, %s; %s a point)", METRIC_NAMES[m], Num(x.before, dec), Num(x.after, dec),
        Signed(x.diff, math.abs(x.diff) < 1 and 2 or dec), x.pct and string.format("%+.2f%%", x.pct) or "-", Signed(x.perPoint, m == "ehp" and 1 or 3))
    end
  end
  return table.concat(lines, "\n")
end

function MB.WeightRows(w)
  local out = {}
  for _, row in ipairs(w.rows or {}) do
    local any = false
    for _, m in ipairs(METRIC_KEYS) do local x = row.metrics[m]; if x.state == "ok" and math.abs(x.diff) >= 0.00005 then any = true end end
    out[#out + 1] = { (any or row.unknown) and row.name or (DIM .. row.name .. "|r"), MB.WeightCell(row.metrics.dps, "dps"),
      MB.WeightCell(row.metrics.hps, "hps"), MB.WeightCell(row.metrics.tps, "tps"), MB.WeightCell(row.metrics.ehp, "ehp"),
      key = row.key, detail = MB.WeightText(w, row) }
  end
  return out
end

-- How your stats connect: one line a stat, from 1 point of it
function MB.ConnectText(w)
  local lines = {}
  for _, c in ipairs(w.connections or {}) do
    if c.unknown then
      lines[#lines + 1] = GOLD .. "1 " .. c.name .. "|r: " .. DIM .. "not known (" .. c.unknown .. ")|r"
    elseif #c.converts > 0 then
      local parts = {}
      for _, x in ipairs(c.converts) do
        local d = x.after - x.before
        parts[#parts + 1] = x.unit == "%" and string.format("%.3g%% %s", d, x.what) or string.format("%.3g %s", d, x.what)
      end
      lines[#lines + 1] = GOLD .. "1 " .. c.name .. "|r = " .. table.concat(parts, ", ")
    else
      lines[#lines + 1] = GOLD .. "1 " .. c.name .. "|r: " .. DIM .. "does nothing for you|r"
    end
  end
  return table.concat(lines, "\n")
end

local WEIGHT_NOTE = DIM .. "Each line adds just that stat to your gear now. Good for small changes only: stats affect each other (crit is worth more with more attack power), so adding the lines up doesn't give an item's worth. Click a line to see what the stat turns into.|r"
local CONNECT_NOTE = DIM .. "Read in game for your character (talents included), except two fixed rules from Blizzard's character sheet: 2 armor per Agility, and 1 block value per 20 Strength.|r"

function MB.BuildWeights(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  local p1 = Part(page, 1, "Stat table", true).body
  page.steps = B.Choices(p1, "Add:", MB.STEPS, function(v) MB.weightStep = v; page.Refresh(); MB.Relayout() end, true)
  page.head = B.Text(p1, "")
  page.hit = B.Text(p1, "")
  page.conf = B.Text(p1, "")
  page.table = B.Table(p1, { { "Stat", 0 }, { "DPS", 58, "RIGHT" }, { "HPS", 58, "RIGHT" }, { "TPS", 58, "RIGHT" }, { "EHP", 58, "RIGHT" } }, "weights/why")
  B.Text(p1, WEIGHT_NOTE)
  local p2 = Part(page, 2, "How your stats connect", true).body
  page.connect = B.Text(p2, "")
  B.Text(p2, CONNECT_NOTE)
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    page.steps.Select(MB.weightStep)
    local MI = ns.Engine and ns.Engine.ModelInspector
    local w, why
    if snap.ok and MI then w, why = MI.GetWeights(MB.weightStep) end
    if not w then
      page.status.visible = true
      page.status.SetText(WARN .. (snap.ok and ("Unknown: " .. tostring(why or "couldn't work them out")) or
        ((snap.state == "incomplete" and "Incomplete: " or "Unknown: ") .. (snap.why or ""))) .. ".|r")
      page.table.SetRows({}); page.head.SetText(""); page.hit.SetText(""); page.conf.SetText(""); page.connect.SetText("")
      return
    end
    page.status.visible = snap.incomplete ~= nil
    page.status.SetText(snap.incomplete and (WARN .. "Incomplete: " .. snap.incomplete .. ".|r") or "")
    local main = w.main
    for i, m in ipairs(METRIC_KEYS) do
      local h = page.table.heads[i + 1]
      if m == main then h:SetTextColor(1, 1, 1) else h:SetTextColor(1, 0.82, 0) end
    end
    page.head.SetText(string.format("What +%d of each stat does. Sorted by %s, which matters most for you (in white).", w.step,
      (METRIC_NAMES[main] or main):lower()))
    page.hit.SetText(MB.HitText(snap) or "")
    page.conf.SetText(MB.ConfidenceText(w.confidence))
    page.table.SetRows(MB.WeightRows(w))
    page.connect.SetText(MB.ConnectText(w))
  end
end

---------------------------------------------------------------------------
-- What-If (milestone 6): scenarios of stat changes, worked out on copies (Engine.WhatIf); the
-- recommended stats for your build's weighing; your character next to the scenario, and why
---------------------------------------------------------------------------
-- a block of its own: layout(frame, width) places what's in it and returns its height
function B.Custom(col, layout)
  local f = CreateFrame("Frame", nil, col.frame)
  local b = { frame = f }
  function b.Layout(w) return layout(f, w) end
  return col.Add(b)
end

-- a small flat button (the step choices' look)
local function Flat(parent, text, onClick)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetHeight(20)
  btn.text = Font(btn, "GameFontHighlightSmall", text); btn.text:SetPoint("CENTER")
  local bg = btn:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.35)
  local hl = btn:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
  btn.sel = btn:CreateTexture(nil, "ARTWORK")
  btn.sel:SetPoint("BOTTOMLEFT", 3, 0); btn.sel:SetPoint("BOTTOMRIGHT", -3, 0); btn.sel:SetHeight(2)
  btn.sel:SetColorTexture(1, 0.82, 0, 0.9); btn.sel:Hide()
  btn:SetScript("OnClick", function(self) onClick(self) end)
  function btn.SetLabel(t)
    btn.text:SetText(t)
    btn:SetWidth(math.ceil((btn.text:GetStringWidth() or 20) + 14))
  end
  btn.SetLabel(text)
  return btn
end

-- a button in Blizzard's dropdown-button box (the damage meter's session box; Hereabouts' Zone / All):
-- dark, bronze-rimmed, lighter on hover, pressed while held, the word in gold. The art reaches about 5
-- past its visible box, so it's laid 7 out of the button each way (as WowStyle2DropdownTemplate lays
-- it). Flat's look where the client lacks the art.
local BOX_ART = { "common-dropdown-c-button", "common-dropdown-c-button-hover-1", "common-dropdown-c-button-pressed-1", "common-dropdown-c-button-pressedhover-1" }
local function BoxButton(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(16)
  b.text = Font(b, "GameFontNormalSmall", text); b.text:SetPoint("CENTER", 0, 0)
  b.box = b:CreateTexture(nil, "BACKGROUND")
  local function Art(a) return pcall(b.box.SetAtlas, b.box, a, false) and b.box.GetAtlas and b.box:GetAtlas() ~= nil end
  b.hasArt = Art(BOX_ART[1]) and true or false
  if b.hasArt then
    b.box:SetPoint("TOPLEFT", -7, 7); b.box:SetPoint("BOTTOMRIGHT", 7, -7)
  else
    b.box:SetAllPoints(); b.box:SetColorTexture(0, 0, 0, 0.35)
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
  end
  local function Paint()
    if not b.hasArt then return end
    Art((b.down and b.hover and BOX_ART[4]) or (b.down and BOX_ART[3]) or (b.hover and BOX_ART[2]) or BOX_ART[1])
  end
  b:SetScript("OnEnter", function() b.hover = true; Paint() end)
  b:SetScript("OnLeave", function() b.hover, b.down = false, false; Paint() end)
  b:SetScript("OnMouseDown", function() b.down = true; Paint() end)
  b:SetScript("OnMouseUp", function() b.down = false; Paint() end)
  b:SetScript("OnClick", function(self) onClick(self) end)
  function b.SetLabel(t)
    b.text:SetText(t)
    b:SetWidth(math.max(28, math.ceil((b.text:GetStringWidth() or 20) + 16)))
  end
  b.SetLabel(text)
  return b
end

-- an edit box: InputBoxTemplate where the client has it, a plain one otherwise. onCommit(text) on
-- Enter or leaving it; Escape puts the old text back.
local function Box(parent, width, onCommit)
  local ok, e = pcall(CreateFrame, "EditBox", nil, parent, "InputBoxTemplate")
  if not ok or not e then e = CreateFrame("EditBox", nil, parent) end
  e:SetSize(width, 20); e:SetAutoFocus(false)
  if e.SetFontObject and _G.GameFontHighlightSmall then e:SetFontObject(GameFontHighlightSmall) end
  local undo = false
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self) undo = true; self:ClearFocus() end)
  e:SetScript("OnEditFocusLost", function(self)
    if undo then undo = false; if self.Refresh then self.Refresh() end; return end
    onCommit(self:GetText() or "")
  end)
  return e
end

-- A box for an item: drop one on it, or click in it and shift-click one (bags, chat, quest rewards,
-- the auction house). Shift-click: the client's own link insert (ChatFrameUtil.InsertLink, which
-- Forever's HandleModifiedItemClick calls; ChatEdit_InsertLink on clients that have it), followed with
-- hooksecurefunc while one of these boxes has focus. onItem(link).
MB.itemBoxes = {}
local function Linked(link)
  if type(link) ~= "string" or not link:find("|Hitem:") then return end
  for _, box in ipairs(MB.itemBoxes) do
    if box:IsVisible() and box:HasFocus() then box.onItem(link); return end
  end
end
function MB.ItemBox(col, onItem)
  local holder
  holder = B.Custom(col, function(f, w)
    local e = holder.box
    e:ClearAllPoints(); e:SetPoint("TOPLEFT", f, "TOPLEFT", 6, 0); e:SetWidth(w - 12)
    return 24
  end)
  local e = Box(holder.frame, 200, function(text)
    -- (typed text: a link pasted in, or nothing)
    if text and text:find("|Hitem:") then onItem(text:match("(|c%x+|Hitem:.-|h.-|h|r)") or text) end
    holder.box:SetText("")
  end)
  holder.box, e.onItem = e, onItem
  e.Refresh = function() e:SetText("") end
  local function Dropped()
    if not GetCursorInfo then return end
    local kind, _, link = GetCursorInfo()   -- ("item", itemID, link)
    if kind == "item" and link then if ClearCursor then ClearCursor() end; onItem(link) end
  end
  e:SetScript("OnReceiveDrag", Dropped)
  e:SetScript("OnMouseUp", Dropped)
  MB.itemBoxes[#MB.itemBoxes + 1] = e
  if hooksecurefunc and not MB.linkHooked then
    MB.linkHooked = true
    if type(_G.ChatFrameUtil) == "table" and type(_G.ChatFrameUtil.InsertLink) == "function" then
      pcall(hooksecurefunc, _G.ChatFrameUtil, "InsertLink", Linked)
    end
    if type(_G.ChatEdit_InsertLink) == "function" then pcall(hooksecurefunc, "ChatEdit_InsertLink", Linked) end
  end
  return e
end

MB.whatIfStep = 10
local WI_MAX_BUTTONS = 8

local function WI() return ns.Engine and ns.Engine.WhatIf end
local function Ctx() return ns.Engine and ns.Engine.Context and ns.Engine.Context() end

-- this character's scenarios (kept in Equip This!'s saved data, apart from everything else)
function MB.WhatIfStore()
  local W = WI()
  if not (W and ns.db) then return nil end
  local key = ns.CharKey and ns.CharKey() or "?"
  if not (MB.wiStore and MB.wiKey == key) then
    ns.db.whatif = type(ns.db.whatif) == "table" and ns.db.whatif or {}
    MB.wiStore, MB.wiKey = W.Store(ns.db.whatif[key]), key
    ns.db.whatif[key] = MB.wiStore
  end
  return MB.wiStore
end

-- the damage side's name for the weighing (damage, healing or threat)
local MAIN_WORD = { dps = "damage", hps = "healing", tps = "threat", ehp = "survivability" }
local MAIN_SHORT = { dps = "DPS", hps = "HPS", tps = "TPS", ehp = "EHP" }
function MB.WeighText(main, t)
  return string.format("%d%% %s, %d%% survivability", math.floor((1 - t) * 100 + 0.5), MAIN_WORD[main] or "damage", math.floor(t * 100 + 0.5))
end

-- your build's own weighing (the slider in Settings, Your build): every verdict, Recommended Stats and
-- What-If follow it. Moving it makes the build "Your mix"; the engine is told a moment after the last move.
MB.MIX_SYNC = 0.3
function MB.SetBuildMix(v, now)
  local Br = ns.Bridge
  if not (Br and Br.SetMix) then return end
  Br.SetMix(v)
  MB.mixGen = (MB.mixGen or 0) + 1
  local gen = MB.mixGen
  local function run()
    if gen ~= MB.mixGen then return end
    Br.Sync()
    if ns.Display and ns.Display.MarkRewards then pcall(ns.Display.MarkRewards) end
    MB.Refresh()
  end
  if not now and C_Timer and C_Timer.After then C_Timer.After(MB.MIX_SYNC, run) else run() end
end

-- the slider on the Overview
function MB.BuildMixRow(page, col)
  page.mixRow = B.Custom(col, function(f, w)
    page.mixLabel:ClearAllPoints(); page.mixLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -4); page.mixLabel:SetWidth(w)
    local top = 4 + math.ceil(page.mixLabel:GetStringHeight() or 24)
    if not page.mixSlider then return top + 4 end
    -- the slider's middle as far below the label as it is above the note (the next block, 8 below this one)
    local c = top + 18
    page.mixSlider:ClearAllPoints(); page.mixSlider:SetPoint("LEFT", f, "TOPLEFT", 0, -c)
    page.mixSlider:SetWidth(math.max(120, w - 8))
    return c + 10
  end)
  page.mixLabel = Font(page.mixRow.frame, "GameFontNormalSmall", "Weighing")
  page.mixLabel:SetJustifyH("LEFT")
  local Br = ns.Bridge
  if ns.UI and ns.UI.Slider and Br then
    local ok, sl = pcall(ns.UI.Slider, page.mixRow.frame, 220, 0, 1, 0.05,
      { function() return Br.Mix() end, function(v) MB.SetBuildMix(v) end },
      function() return "" end,   -- (the weighing in words is on the line above)
      function() page.UpdateMix() end)
    if ok then page.mixSlider = sl end
  end
  page.mixNote = B.Text(col, DIM .. "Left: care more about damage (healing for healers, threat for tanks). Right: care more about staying alive. "
    .. "This decides every Upgrade / Downgrade, Recommended Stats and What-If. Moving it sets your build to \"Your mix\" "
    .. "(pick Auto in Settings to undo).|r")
  page.mixNone = B.Text(col, DIM .. "Your gear is judged only by how long you stay alive, so there's nothing to weigh.|r")
  function page.UpdateMix()
    local main = Br and Br.MainMetric and Br.MainMetric() or "dps"
    local on = Br ~= nil and main ~= "ehp"
    page.mixRow.visible, page.mixNote.visible, page.mixNone.visible = on, on, Br ~= nil and not on
    if not on then return end
    page.mixLabel:SetText("Weighing: " .. WHITE .. MB.WeighText(main, Br.Mix()) .. "|r\n" .. DIM .. "Your build: " .. Br.ScoringLabel() .. "|r")
    if page.mixSlider then page.mixSlider.Refresh() end
  end
end

local function SignedPct(v, dec) if v == nil then return DIM .. "-|r" end return string.format("%+." .. (dec or 2) .. "f%%", v) end

-- the scenario's changes as text: "+20 Strength, -10 Crit Rating"
function MB.ChangesText(changes, items)
  local W = WI()
  local out = {}
  for _, k in ipairs(ns.Engine.Evaluator.WEIGHT_STATS) do
    local v = changes[k]
    if v and v ~= 0 then out[#out + 1] = string.format("%+d %s", v, W.StatName(k)) end
  end
  local n = 0
  for _, v in pairs(items or {}) do if v then n = n + 1 end end
  if n > 0 then out[#out + 1] = n == 1 and "1 item" or (n .. " items") end
  return #out > 0 and table.concat(out, ", ") or nil
end

-- the comparison: your character vs the scenario
-- ref (optional): another scenario's result to compare with instead of your character
function MB.CompareRows(res, mixText, ref)
  local rows = {}
  for _, m in ipairs(METRIC_KEYS) do
    local x = res.metrics[m]
    local r = ref and ref.metrics[m]
    local dec = m == "ehp" and 0 or 1
    if x.state == "ok" and (not ref or r.state == "ok") then
      local before = ref and r.after or x.before
      local diff = x.after - before
      local pct = before ~= 0 and diff / before * 100 or nil
      local same = math.abs(diff) < 0.00005
      rows[#rows + 1] = { METRIC_NAMES[m], Num(before, dec), Num(x.after, dec),
        same and (DIM .. "0|r") or (Signed(diff, dec) .. (pct and ("\n" .. DIM .. string.format("%+.2f%%", pct) .. "|r") or "")),
        colors = m == res.main and { [1] = { 1, 1, 1 } } or { [1] = { 1, 0.82, 0 } } }
    else
      rows[#rows + 1] = { METRIC_NAMES[m], DIM .. "N/A|r", DIM .. "N/A|r", "", colors = { [1] = { 0.62, 0.62, 0.62 } } }
    end
  end
  local a, b = res.score, ref and ref.score or 0
  rows[#rows + 1] = { "Score\n" .. DIM .. mixText .. "|r", ref and SignedPct(b) or "", ref and SignedPct(a) or "",
    a and (ref and (a - b >= 0 and "+" or "") .. string.format("%.2f", a - b) .. DIM .. "\npoints|r" or SignedPct(a)) or (DIM .. "-|r") }
  return rows
end

-- every scenario's result in one table (a click switches to it)
function MB.ScenarioRows(store, ctx, mix, onPick)
  local W = WI()
  local rows = {}
  for _, sc in ipairs(store.list) do
    local r = W.Get(ctx, sc.changes, mix, sc.items)
    local cur = sc.id == store.current
    local name = (cur and "|cffffd100> |r" or "") .. sc.name
    if not r or r.status ~= "ok" then rows[#rows + 1] = { name, "?", "?", "?", onClick = function() onPick(sc.id) end }
    elseif r.empty then rows[#rows + 1] = { name .. DIM .. " (no changes)|r", DIM .. "0|r", DIM .. "0|r", DIM .. "0|r", onClick = function() onPick(sc.id) end }
    else
      rows[#rows + 1] = { name, SignedPct(r.metrics[r.main] and r.metrics[r.main].pct), SignedPct(r.metrics.ehp.pct), SignedPct(r.score),
        onClick = function() onPick(sc.id) end }
    end
  end
  return rows
end

-- why it changed: what the changes became, what moved ability by ability, each change on its own,
-- survivability and the verdict score
-- the equipment part of why: what goes in and out, set bonuses, what isn't counted
function MB.GearText(g)
  local lines = {}
  local function list(t) local o = {} for _, x in ipairs(t or {}) do o[#o + 1] = x.link or x.name or "?" end return table.concat(o, ", ") end
  if #(g.added or {}) > 0 then lines[#lines + 1] = GOLD .. "Equipment in:|r " .. list(g.added) end
  if #(g.removed or {}) > 0 then lines[#lines + 1] = GOLD .. "Out:|r " .. list(g.removed) end
  if g.setGained and #g.setGained > 0 then lines[#lines + 1] = GOLD .. "Set bonus gained:|r " .. table.concat(g.setGained, "; ") end
  if g.setLost and #g.setLost > 0 then lines[#lines + 1] = GOLD .. "Set bonus lost:|r " .. table.concat(g.setLost, "; ") end
  if g.setUnknown and #g.setUnknown > 0 then lines[#lines + 1] = WARN .. "Not counted (can't be read): " .. table.concat(g.setUnknown, "; ") .. "|r" end
  local lost = {}
  for _, e in ipairs(g.lost or {}) do if type(e) == "string" then lost[#lost + 1] = e end end
  if #lost > 0 then lines[#lines + 1] = WARN .. "Effects of what comes off (not counted): " .. table.concat(lost, "; ") .. "|r" end
  if g.carry and #g.carry > 0 then lines[#lines + 1] = DIM .. "Enchants on what comes off (they don't move to the new items): " .. table.concat(g.carry, "; ") .. "|r" end
  if g.assumedRates and #g.assumedRates > 0 then lines[#lines + 1] = DIM .. "How often it happens isn't known, so once a minute is guessed: " .. table.concat(g.assumedRates, ", ") .. "|r" end
  for _, n in ipairs(g.notes or {}) do lines[#lines + 1] = DIM .. n .. "|r" end
  return table.concat(lines, "\n")
end

function MB.WhyText(res, mixText)
  if res.empty then return DIM .. "No changes yet: add stats under Changes, or items under Equipment.|r" end
  local lines = {}
  local W = WI()
  if res.gear then lines[#lines + 1] = MB.GearText(res.gear) end
  if next(res.changes) then lines[#lines + 1] = GOLD .. "Stat changes:|r " .. (MB.ChangesText(res.changes) or "") end
  for k, asked in pairs(res.cut or {}) do
    lines[#lines + 1] = WARN .. string.format("%s: %+d asked, but you only have %s, so it stops at 0.", W.StatName(k), asked, Num(-(res.changes[k] or 0))) .. "|r"
  end
  if #res.unknown > 0 then
    local names = {}
    for _, k in ipairs(res.unknown) do names[#names + 1] = W.StatName(k) end
    lines[#lines + 1] = WARN .. "Incomplete: " .. table.concat(names, ", ") .. ": not read from Blizzard's character sheet yet, so it counts as nothing here.|r"
  end
  if #res.converts > 0 then
    lines[#lines + 1] = GOLD .. (res.gear and "Your stats:|r" or "They become:|r")
    for _, c in ipairs(res.converts) do lines[#lines + 1] = "  " .. ConvertText(c) end
  else
    lines[#lines + 1] = DIM .. "They do nothing for you.|r"
  end
  for _, key in ipairs({ "dps", "hps" }) do
    local x = res.metrics[key]
    if x.state == "ok" and math.abs(x.diff) >= 0.005 then
      lines[#lines + 1] = GOLD .. string.format("%s %s -> %s (%s, %s):|r", METRIC_NAMES[key], Num(x.before, 1), Num(x.after, 1), Signed(x.diff, 1), SignedPct(x.pct))
      local parts, shown, rest = res.parts[key] or {}, 0, 0
      for _, p in ipairs(parts) do
        if shown < 6 then
          lines[#lines + 1] = string.format("  %s %s -> %s (%s)", MB.PartName(p.name), Num(p.before, 1), Num(p.after, 1), Signed(p.diff, math.abs(p.diff) < 0.05 and 2 or 1))
          shown = shown + 1
        else rest = rest + p.diff end
      end
      if #parts > 6 then lines[#lines + 1] = string.format("  %d more: %s", #parts - 6, Signed(rest, 2)) end
    end
  end
  local t = res.metrics.tps
  if res.main == "tps" and t.state == "ok" and math.abs(t.diff) >= 0.005 then
    lines[#lines + 1] = GOLD .. string.format("Threat per second %s -> %s (%s, %s): your damage times your threat bonuses.|r", Num(t.before, 1), Num(t.after, 1), Signed(t.diff, 1), SignedPct(t.pct))
  end
  local e, sv = res.metrics.ehp, res.survival
  if e.state == "ok" and math.abs(e.diff) >= 0.5 and sv then
    local line = GOLD .. string.format("Effective health %s -> %s (%s, %s):|r ", Num(e.before), Num(e.after), Signed(e.diff, 0), SignedPct(e.pct))
    if math.abs((sv.healthAfter or 0) - (sv.healthBefore or 0)) >= 0.5 then line = line .. string.format("health %s -> %s; ", Num(sv.healthBefore), Num(sv.healthAfter)) end
    if math.abs(sv.takenAfter - sv.takenBefore) < 0.00005 then
      line = line .. string.format("you still take %s of all damage.", P1(sv.takenBefore))
    else
      line = line .. string.format("you take %s -> %s of all damage.", P1(sv.takenBefore), P1(sv.takenAfter))
    end
    lines[#lines + 1] = line
  end
  if #res.alone > 1 then
    local m = res.main
    local parts, sum = {}, 0
    for _, a in ipairs(res.alone) do
      local x = a.metrics[m]
      if x.state == "ok" then parts[#parts + 1] = string.format("%s %s", a.name, Signed(x.diff, m == "ehp" and 0 or 1)); sum = sum + x.diff end
    end
    local all = res.metrics[m]
    if #parts > 1 and all.state == "ok" then
      local gap = all.diff - sum
      local tail = math.abs(gap) < 0.05 and "about the same as apart." or
        string.format("%s %s than apart, because stats affect each other.",
          Signed(math.abs(gap), m == "ehp" and 0 or 2), gap > 0 and "more" or "less")
      lines[#lines + 1] = DIM .. string.format("Each on its own (%s): %s. Together %s, %s", MAIN_SHORT[m], table.concat(parts, ", "), Signed(all.diff, m == "ehp" and 0 or 1), tail) .. "|r"
    end
  end
  if res.gearAlone and res.statsAlone then
    local m = res.main
    local g, st, all = res.gearAlone[m], res.statsAlone[m], res.metrics[m]
    if g.state == "ok" and st.state == "ok" and all.state == "ok" then
      local dec = m == "ehp" and 0 or 1
      lines[#lines + 1] = DIM .. string.format("Equipment alone %s, stat changes alone %s, together %s (%s).",
        Signed(g.diff, dec), Signed(st.diff, dec), Signed(all.diff, dec), MAIN_SHORT[m]) .. "|r"
    end
  end
  if res.score then
    lines[#lines + 1] = GOLD .. "Score:|r " .. SignedPct(res.score) .. DIM .. " (" .. mixText .. ")|r"
  end
  return table.concat(lines, "\n")
end

function MB.BuildWhatIf(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  local function Changed(now)
    page.UpdateEditors()
    if now then page.Refresh(); MB.Relayout() else MB.WhatIfSoon() end
  end
  ---- Scenarios
  local p1 = Part(page, 1, "Scenarios", true).body
  page.scButtons = {}
  page.scenarios = B.Custom(p1, function(f, w)
    local st = MB.WhatIfStore()
    if not st then return 1 end
    local x, y = 0, 0
    for i = 1, WI_MAX_BUTTONS do
      local sc = st.list[i]
      local btn = page.scButtons[i]
      if sc and not btn then
        btn = Flat(f, "", function(self) WI().Switch(MB.WhatIfStore(), self.id); Changed(true) end)
        page.scButtons[i] = btn
      end
      if btn then
        if sc then
          btn.id = sc.id
          btn.SetLabel(sc.name)
          local on = sc.id == st.current
          btn.sel:SetShown(on)
          if on then btn.text:SetTextColor(1, 0.82, 0) else btn.text:SetTextColor(1, 1, 1) end
          local bw = btn:GetWidth() or 60
          if x > 0 and x + bw > w then x, y = 0, y + 24 end
          btn:ClearAllPoints(); btn:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y); btn:Show()
          x = x + bw + 4
        else btn:Hide() end
      end
    end
    y = y + 26
    page.nameLabel:ClearAllPoints(); page.nameLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y - 4)
    page.nameBox:ClearAllPoints(); page.nameBox:SetPoint("TOPLEFT", f, "TOPLEFT", 48, -y)
    page.nameBox:SetWidth(math.min(180, w - 56))
    if not page.nameBox:HasFocus() then page.nameBox:SetText(WI().Current(st).name) end
    y = y + 26
    local bx = 0
    for _, b in ipairs(page.scActions) do
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", bx, -y)
      bx = bx + (b:GetWidth() or 60) + 4
    end
    page.scActions[1]:SetEnabled(#st.list < WI().MAX_SCENARIOS); page.scActions[2]:SetEnabled(#st.list < WI().MAX_SCENARIOS)
    return y + 24
  end)
  local sf = page.scenarios.frame
  page.nameLabel = Font(sf, "GameFontNormalSmall", "Name:")
  page.nameBox = Box(sf, 160, function(text)
    local st = MB.WhatIfStore()
    if st and WI().Rename(st, nil, text) then Changed(true) else page.nameBox.Refresh() end
  end)
  page.nameBox.Refresh = function() local st = MB.WhatIfStore(); if st then page.nameBox:SetText(WI().Current(st).name) end end
  local function Action(text, fn)
    local b = Flat(sf, text, function() local st = MB.WhatIfStore(); if st then fn(st); Changed(true) end end)
    b:SetWidth(math.max(b:GetWidth() or 0, 56))
    return b
  end
  page.scActions = {
    Action("New", function(st) WI().Create(st) end),
    Action("Copy", function(st) WI().Duplicate(st) end),
    Action("Reset", function(st) WI().Reset(st) end),
    Action("Delete", function(st) WI().Delete(st) end),
  }
  page.scNote = B.Text(p1, DIM .. "Up to 8, saved for this character. New: start fresh. Copy: duplicate this one. Reset: clear it. Delete: remove it. None of this changes your real character.|r")
  ---- Changes
  local p2 = Part(page, 2, "Changes", true).body
  page.steps = B.Choices(p2, "Step:", MB.STEPS, function(v) MB.whatIfStep = v; page.steps.Select(v); Changed(true) end, true)
  page.editRows = {}
  page.editor = B.Custom(p2, function(f, w)
    local st = MB.WhatIfStore()
    if not st then return 1 end
    local stats = ns.Engine.Evaluator.WEIGHT_STATS
    for i, k in ipairs(stats) do
      local r = page.editRows[i]
      if not r then
        r = { key = k }
        r.name = Font(f, "GameFontHighlightSmall", WI().StatName(k))
        r.minus = Flat(f, "-", function() WI().AddChange(MB.WhatIfStore(), nil, k, -MB.whatIfStep); Changed() end)
        r.plus = Flat(f, "+", function() WI().AddChange(MB.WhatIfStore(), nil, k, MB.whatIfStep); Changed() end)
        r.minus:SetWidth(22); r.plus:SetWidth(22)
        r.box = Box(f, 52, function(text)
          local n = tonumber(text)
          if n then WI().SetChange(MB.WhatIfStore(), nil, k, n); Changed() else r.box.Refresh() end
        end)
        if r.box.SetJustifyH then r.box:SetJustifyH("CENTER") end
        r.box.Refresh = function() local v = WI().Current(MB.WhatIfStore()).changes[k]; r.box:SetText(v and string.format("%+d", v) or "0") end
        page.editRows[i] = r
      end
      local y = (i - 1) * 22
      r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y - 4); r.name:SetWidth(w - 110)
      r.minus:ClearAllPoints(); r.minus:SetPoint("TOPLEFT", f, "TOPLEFT", w - 106, -y)
      r.box:ClearAllPoints(); r.box:SetPoint("TOPLEFT", f, "TOPLEFT", w - 80, -y)
      r.plus:ClearAllPoints(); r.plus:SetPoint("TOPLEFT", f, "TOPLEFT", w - 24, -y)
    end
    page.UpdateEditors()
    return #stats * 22
  end)
  function page.UpdateEditors()
    local st = MB.WhatIfStore()
    if not st then return end
    local ch = WI().Current(st).changes
    for _, r in ipairs(page.editRows) do
      local v = ch[r.key]
      if v then r.name:SetTextColor(1, 0.82, 0) else r.name:SetTextColor(0.62, 0.62, 0.62) end
      if not r.box:HasFocus() then r.box.Refresh() end
    end
  end
  B.Text(p2, DIM .. "Use - and + (or type a number and press Enter). Below 0 takes the stat away. For which stats help most, see Recommended Stats.|r")
  ---- Equipment
  local p3 = Part(page, 3, "Equipment", true).body
  page.dropHint = B.Text(p3, "Drop an item on the box (or click the box, then shift-click an item from your bags, chat or the auction house). It goes in the slot its tooltip picks.")
  page.dropBox = MB.ItemBox(p3, function(link) page.AddItem(link) end)
  page.eqMsg = B.Text(p3, ""); page.eqMsg.visible = false
  page.eqRows = {}
  page.eqList = B.Custom(p3, function(f, w)
    local st = MB.WhatIfStore()
    local n = 0
    if st then
      local items = WI().Current(st).items
      for _, slot in ipairs(WI().SLOTS) do
        local v = items[slot]
        if v ~= nil then
          n = n + 1
          local r = page.eqRows[n]
          if not r then
            r = {}
            r.slot = Font(f, "GameFontNormalSmall"); r.item = Font(f, "GameFontHighlightSmall"); r.item:SetWordWrap(false)
            r.verdict = Font(f, "GameFontHighlightSmall"); r.verdict:SetJustifyH("RIGHT")
            r.swap = Flat(f, "Swap", function() WI().SwapSlot(MB.WhatIfStore(), nil, r.slotID); Changed(true) end)
            r.remove = Flat(f, "x", function() WI().RemoveItem(MB.WhatIfStore(), nil, r.slotID); Changed(true) end)
            r.remove:SetWidth(20)
            page.eqRows[n] = r
          end
          r.slotID = slot
          local y = (n - 1) * 22
          r.slot:SetText(WI().SLOT_NAME[slot]); r.slot:ClearAllPoints(); r.slot:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y - 4); r.slot:SetWidth(70)
          r.item:SetText(v and v or (DIM .. "(empty: the two-hander uses both hands)|r"))
          local hasSwap = v and WI().PAIR[slot] ~= nil
          r.item:ClearAllPoints(); r.item:SetPoint("TOPLEFT", f, "TOPLEFT", 74, -y - 4); r.item:SetWidth(math.max(40, w - 74 - 60 - (hasSwap and 44 or 0) - 24))
          r.verdict:SetText(v and MB.ItemVerdictText(slot, v) or "")
          r.verdict:ClearAllPoints(); r.verdict:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(hasSwap and 44 or 0) - 24, -y - 4); r.verdict:SetWidth(58)
          r.swap:SetShown(hasSwap and true or false)
          r.swap:ClearAllPoints(); r.swap:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -y)
          r.remove:SetShown(true)
          r.remove:ClearAllPoints(); r.remove:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -y)
          for _, x in ipairs({ r.slot, r.item, r.verdict }) do x:Show() end
        end
      end
    end
    for i = n + 1, #page.eqRows do
      local r = page.eqRows[i]
      for _, x in ipairs({ r.slot, r.item, r.verdict, r.swap, r.remove }) do x:Hide() end
    end
    page.eqCount = n
    return math.max(1, n * 22)
  end)
  page.eqNone = B.Text(p3, DIM .. "No gear changes: same gear as you.|r")
  page.bagHead = B.Text(p3, GOLD .. "Gear in your bags|r " .. DIM .. "(click one to try it)|r")
  page.bags = B.Table(p3, { { "Item", 0 }, { "Slot", 70 }, { "Verdict", 58, "RIGHT" } }, "whatif/bags")
  page.bagNone = B.Text(p3, DIM .. "Nothing in your bags to wear instead.|r")
  ---- Your character vs What-If
  local p4 = Part(page, 4, "Your character vs What-If", true).body
  page.vsHead = B.Text(p4, "")
  page.refRow = B.Custom(p4, function(f, w)
    page.refLabel:ClearAllPoints(); page.refLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -4)
    page.refBtn:ClearAllPoints(); page.refBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 96, 0)
    return 22
  end)
  page.refLabel = Font(page.refRow.frame, "GameFontNormalSmall", "Compare with:")
  page.refBtn = Flat(page.refRow.frame, "Your character", function()
    -- next: your character, then each other scenario
    local st = MB.WhatIfStore()
    if not st then return end
    local cur = WI().Current(st).id
    local ids = { false }
    for _, sc in ipairs(st.list) do if sc.id ~= cur then ids[#ids + 1] = sc.id end end
    local at = 1
    for i, id in ipairs(ids) do if id == (MB.whatIfRef or false) then at = i end end
    MB.whatIfRef = ids[at % #ids + 1] or nil
    Changed(true)
  end)
  page.vs = B.Table(p4, { { "", 0 }, { "Yours", 62, "RIGHT" }, { "What-If", 62, "RIGHT" }, { "Change", 62, "RIGHT" } })
  page.allHead = B.Text(p4, GOLD .. "All your scenarios|r " .. DIM .. "(compared with you; click one to open it)|r")
  page.all = B.Table(p4, { { "Scenario", 0 }, { "DPS", 56, "RIGHT" }, { "EHP", 56, "RIGHT" }, { "Score", 56, "RIGHT" } }, "whatif/all")
  ---- Why it changed
  local p5 = Part(page, 5, "Why it changed", true).body
  page.why = B.Text(p5, "")

  -- an item into the current scenario (waiting for its data if the client hasn't got it yet)
  function page.AddItem(link)
    local st, ctx = MB.WhatIfStore(), Ctx()
    if not (st and ctx and link) then return end
    local ok, why = WI().Place(ctx, st, nil, link)
    if ok then
      page.pendingLink, page.pendingTries = nil, 0
      page.eqMsg.visible = false
    elseif why == "loading" then
      page.pendingLink, page.pendingTries = link, (page.pendingLink == link and page.pendingTries or 0) + 1
      page.eqMsg.visible = true
      page.eqMsg.SetText(DIM .. "Waiting for the server...|r")
      if page.pendingTries <= 20 and C_Timer and C_Timer.After then
        C_Timer.After(0.5, function() if page.pendingLink == link then page.AddItem(link) end end)
      elseif page.pendingTries > 20 then
        page.pendingLink = nil
        page.eqMsg.SetText(WARN .. "The server didn't send the item: try again in a moment.|r")
      end
    else
      page.pendingLink = nil
      page.eqMsg.visible = true
      page.eqMsg.SetText(WARN .. link .. ": " .. tostring(why) .. ".|r")
    end
    Changed(true)
  end
  page.Changed = Changed

  local function Clear()
    page.vs.SetRows({}); page.all.SetRows({}); page.vsHead.SetText(""); page.why.SetText(""); page.bags.SetRows({})
  end
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    page.steps.Select(MB.whatIfStep)
    local st = MB.WhatIfStore()
    if not snap.ok or not Ctx() or not st then
      NotRead(page, snap.ok and { state = "unknown", why = "the What-If engine isn't loaded" } or snap)
      Clear()
      return
    end
    page.status.visible = snap.incomplete ~= nil
    page.status.SetText(snap.incomplete and (WARN .. "Incomplete: " .. snap.incomplete .. ".|r") or "")
    page.UpdateEditors()
    local ctx, W = Ctx(), WI()
    local sc = W.Current(st)
    -- equipment: the scenario's, and what's in your bags
    local nItems = 0
    for _ in pairs(sc.items) do nItems = nItems + 1 end
    page.eqNone.visible = nItems == 0
    local bag = W.BagGear(ctx)
    local rows = {}
    for i, b in ipairs(bag) do
      if i > 8 then break end
      rows[#rows + 1] = { b.link or b.name, b.slotName or "", MB.VerdictText(b.score), key = b.link, onClick = function() page.AddItem(b.link) end }
    end
    page.bags.SetRows(rows)
    page.bags.visible, page.bagNone.visible = #rows > 0, #rows == 0
    -- (the score: weighed like your verdicts, by your build's slider)
    local main = ns.Engine.Evaluator.MainMetric(ctx)
    local mixText = main == "ehp" and "effective health only" or MB.WeighText(main, ctx.mix or 0)
    local res, why = W.Get(ctx, sc.changes, nil, sc.items)
    page.all.heads[2]:SetText(MAIN_SHORT[main] or "DPS")
    page.all.SetRows(MB.ScenarioRows(st, ctx, nil, function(id) W.Switch(MB.WhatIfStore(), id); Changed(true) end))
    if not res or res.status ~= "ok" then
      local loading = res and res.status == "loading"
      page.vsHead.SetText((loading and DIM or WARN) .. (loading and "Waiting for item data: " or "Can't be worked out: ") .. tostring(res and res.why or why) .. ".|r")
      page.vs.SetRows({}); page.why.SetText("")
      if loading then MB.WhatIfRetry() end
      return
    end
    -- the reference: your character or another scenario
    local ref, refName
    local refSc
    if MB.whatIfRef then
      for _, o in ipairs(st.list) do if o.id == MB.whatIfRef and o.id ~= sc.id then refSc = o end end
      if not refSc then MB.whatIfRef = nil end
    end
    if refSc then
      local r2 = W.Get(ctx, refSc.changes, nil, refSc.items)
      if r2 and r2.status == "ok" then ref, refName = r2, refSc.name end
    end
    page.refBtn.SetLabel(refName and ("\"" .. refName .. "\"") or "Your character")
    page.vs.heads[2]:SetText(refName and (refName:sub(1, 9)) or "Yours")
    page.vsHead.SetText(res.empty and (DIM .. "\"" .. sc.name .. "\" has no changes yet: it's just you.|r")
      or (GOLD .. "\"" .. sc.name .. "\":|r " .. (MB.ChangesText(res.changes, sc.items) or "")))
    page.vs.SetRows(MB.CompareRows(res, mixText, ref))
    page.why.SetText(MB.WhyText(res, mixText))
  end
end

-- an item's own verdict, as its tooltip would give it: "+4.2%" (green), "-1.0%" (red), "~0%" (within
-- the tooltip's Sidegrade)
function MB.VerdictText(score)
  if not score then return DIM .. "-|r" end
  local same = ns.Bridge and ns.Bridge.SAME or 0.2
  if math.abs(score) < same then return DIM .. string.format("%+.1f%%", score) .. "|r" end
  return (score > 0 and "|cff33dd55" or "|cffff5544") .. string.format("%+.1f%%", score) .. "|r"
end
function MB.ItemVerdictText(slot, link)
  local ctx = Ctx()
  local v = ctx and WI().SlotVerdict(ctx, slot, link)
  return MB.VerdictText(v)
end

-- a scenario waiting for item data: asked again shortly (a few times)
function MB.WhatIfRetry()
  MB.whatIfRetries = (MB.whatIfRetries or 0) + 1
  if MB.whatIfRetries > 20 then MB.whatIfRetries = 0; return end
  if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if MB.current == "whatif" and MB.IsOpen() then MB.WhatIfSoon() end end) end
end

-- the What-If numbers again a moment after the last change (a quick run of clicks works it out once)
function MB.WhatIfSoon()
  MB.whatIfGen = (MB.whatIfGen or 0) + 1
  local gen = MB.whatIfGen
  local after = C_Timer and C_Timer.After
  local function run()
    if gen ~= MB.whatIfGen or MB.current ~= "whatif" or not MB.IsOpen() then return end
    local page = MB.pages.whatif
    if page then page.Refresh(); MB.Relayout() end
  end
  if after then after(0.25, run) else run() end
end

---------------------------------------------------------------------------
-- Recommended Stats: the stat weights ranked by the score behind your verdicts, for your build's
-- weighing (or one tried here, never saved). Your character as it is: nothing from What-If.
---------------------------------------------------------------------------
MB.RECOMMEND_STEP = 10
MB.recommendMix = nil     -- a weighing tried here (nil: your build's)
local TIER_COLOR = { Best = { 1, 0.82, 0 }, Good = { 0.3, 0.9, 0.4 }, Some = { 0.6, 0.6, 0.6 } }

-- "Strength > Weapon Damage ~ Crit Rating > ..." (~: within 5% of the one before)
function MB.RecommendLine(ranked, n)
  local out, prev, count = {}, nil, 0
  for _, r in ipairs(ranked.rows) do
    if count >= (n or 5) or not r.score or not r.tier or r.tier == "None" then break end
    if prev then out[#out + 1] = (r.score >= prev * 0.95) and "~" or ">" end
    out[#out + 1] = r.name
    prev, count = r.score, count + 1
  end
  return #out > 0 and table.concat(out, " ") or nil
end

-- a bar a stat that helps, scaled to the best; its tier's color
function MB.RecommendBars(ranked)
  local bars = {}
  for _, r in ipairs(ranked.rows) do
    if r.tier and r.tier ~= "None" then
      bars[#bars + 1] = { label = r.name, frac = r.frac, text = string.format("%+.2f%%", r.score), color = TIER_COLOR[r.tier] }
    end
  end
  return bars
end

-- the stats that do little or nothing for you, and those not known
function MB.RecommendRest(ranked)
  local none, unknown = {}, {}
  for _, r in ipairs(ranked.rows) do
    if r.unknown then unknown[#unknown + 1] = r.name elseif r.tier == "None" then none[#none + 1] = r.name end
  end
  local lines = {}
  if #none > 0 then lines[#lines + 1] = GOLD .. "Little or nothing for you:|r " .. table.concat(none, ", ") end
  if #unknown > 0 then lines[#lines + 1] = WARN .. "Not known:|r " .. table.concat(unknown, ", ") .. DIM .. " (not read from your character sheet yet)|r" end
  return table.concat(lines, "\n")
end

-- a stat's line opened: what it becomes, each number, and the score worked out
function MB.RecommendText(ranked, r)
  if r.unknown then return WARN .. "Not known: " .. r.unknown .. ".|r" end
  local main, t, step = ranked.main, ranked.mix, ranked.step
  local lines = {}
  if r.converts and #r.converts > 0 then
    lines[#lines + 1] = GOLD .. string.format("+%d %s becomes:|r", step, r.name)
    for _, c in ipairs(r.converts) do lines[#lines + 1] = "  " .. ConvertText(c) end
  else
    lines[#lines + 1] = DIM .. "It does nothing for you.|r"
  end
  if main == "ehp" then
    lines[#lines + 1] = string.format("Score: survival %s = %s", SignedPct(r.ehp), SignedPct(r.score))
  else
    lines[#lines + 1] = string.format("%s %s, effective health %s", METRIC_NAMES[main], SignedPct(r.main), SignedPct(r.ehp))
    lines[#lines + 1] = string.format("Score: %d%% of %s (%s) + %d%% of %s (survival) = %s", math.floor((1 - t) * 100 + 0.5), SignedPct(r.main),
      MAIN_WORD[main] or "damage", math.floor(t * 100 + 0.5), SignedPct(r.ehp), SignedPct(r.score))
  end
  return table.concat(lines, "\n")
end

function MB.RecommendRows(ranked)
  local rows = {}
  local n = 0
  for _, r in ipairs(ranked.rows) do
    if r.unknown then
      rows[#rows + 1] = { DIM .. r.name .. "|r", WARN .. "?|r", "", "", key = r.key, detail = MB.RecommendText(ranked, r) }
    else
      n = n + 1
      local none = r.tier == "None"
      rows[#rows + 1] = { (none and DIM or "") .. n .. ". " .. r.name .. (none and "|r" or ""), none and (DIM .. "0|r") or SignedPct(r.score),
        ranked.main ~= "ehp" and SignedPct(r.main) or "", SignedPct(r.ehp), key = r.key, detail = MB.RecommendText(ranked, r),
        colors = (not none and TIER_COLOR[r.tier]) and { [1] = TIER_COLOR[r.tier] } or nil }
    end
  end
  return rows
end

local REC_NOTE = DIM .. "Score: how much +10 of a stat would help, judged like your Upgrade / Downgrade verdicts. Gold: best. Green: good. Grey: a little. Items have different amounts of each stat, so for a real item, trust its tooltip. These change as your gear does. Moving the slider here doesn't change your build.|r"

function MB.BuildRecommend(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  local p1 = Part(page, 1, "Best stats for your build", true).body
  page.head = B.Text(p1, "")
  page.weigh = B.Custom(p1, function(f, w)
    local s = page.slider
    page.weighLabel:ClearAllPoints(); page.weighLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -2); page.weighLabel:SetWidth(w)
    -- the buttons on the right, the slider in what's left of the line under the label
    local x = w - 8
    page.mine:ClearAllPoints(); page.mine:SetPoint("TOPRIGHT", f, "TOPLEFT", x, -26); x = x - page.mine:GetWidth() - 14
    if not s then return 46 end
    -- level with the buttons: the slider's middle on theirs
    s:ClearAllPoints(); s:SetPoint("LEFT", f, "TOPLEFT", 0, -26 - page.mine:GetHeight() / 2)
    s:SetWidth(math.max(100, x - 4))
    return 50
  end)
  local wf = page.weigh.frame
  page.weighLabel = Font(wf, "GameFontNormalSmall", "Weighing")
  local function Mix() local ctx = Ctx(); if MB.recommendMix ~= nil then return MB.recommendMix end return ctx and ctx.mix or 0 end
  local UI = ns.UI
  if UI and UI.Slider then
    local ok, s = pcall(UI.Slider, wf, 220, 0, 1, 0.05, { Mix, function(v) MB.recommendMix = v end },
      function() return "" end,   -- (the weighing in words is on the line above)
      function() page.Refresh(); MB.Relayout() end)
    if ok then page.slider = s end
  end
  -- (test24) one button: "Your build" while the slider is on your build's weighing; moved, it reads
  -- "Save to build" and makes the weighing tried here your build's (the Overview's slider, and Settings')
  page.mine = BoxButton(wf, "Your build", function()
    local v = MB.recommendMix
    MB.recommendMix = nil
    if v ~= nil then MB.SetBuildMix(v, true) end
    page.Refresh(); MB.Relayout()
  end)
  -- (test26) one width for both labels, so the slider beside it never changes size while you drag it
  page.mine.SetLabel("Save to build"); local w1 = page.mine:GetWidth()
  page.mine.SetLabel("Your build"); page.mineWidth = math.max(w1, page.mine:GetWidth())
  page.mine:SetWidth(page.mineWidth)
  page.line = B.Text(p1, "")
  page.bars = B.Bars(p1, 104, 52)
  page.rest = B.Text(p1, "")
  local p2 = Part(page, 2, "Every stat, in detail", true).body
  page.table = B.Table(p2, { { "Stat", 0 }, { "Score", 56, "RIGHT" }, { "DPS", 56, "RIGHT" }, { "EHP", 56, "RIGHT" } }, "recommend/why")
  B.Text(p2, DIM .. "Each for +10 points. Click a stat to see how its score is worked out.|r")
  B.Text(p2, REC_NOTE)
  local function Clear()
    page.head.SetText(""); page.line.SetText(""); page.bars.SetBars({}); page.rest.SetText(""); page.table.SetRows({})
  end
  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    local ctx = Ctx()
    local MI = ns.Engine and ns.Engine.ModelInspector
    if not (snap.ok and ctx and MI) then NotRead(page, snap.ok and { state = "unknown", why = "the engine isn't loaded" } or snap); Clear(); return end
    local w, why = MI.GetWeights(MB.RECOMMEND_STEP)
    if not w then NotRead(page, { state = "unknown", why = tostring(why) }); Clear(); return end
    page.status.visible = snap.incomplete ~= nil
    page.status.SetText(snap.incomplete and (WARN .. "Incomplete: " .. snap.incomplete .. ".|r") or "")
    local ranked = MI.Rank(ctx, w, MB.recommendMix)
    page.ranked = ranked
    local main = ranked.main
    local build = ns.Bridge and ns.Bridge.ScoringLabel and ns.Bridge.ScoringLabel() or "your build"
    local tried = MB.recommendMix ~= nil and math.abs(MB.recommendMix - (ctx.mix or 0)) > 1e-9
    page.head.SetText(string.format("For %s: the stats that help you most, best first.", build))
    page.weigh.visible = main ~= "ehp"
    if page.slider then page.slider.Refresh() end
    page.weighLabel:SetText("Weighing: " .. WHITE .. MB.WeighText(main, ranked.mix) .. "|r")
    if not tried then MB.recommendMix = nil end   -- (moved back onto your build's weighing: nothing to save)
    page.mine.SetLabel(tried and "Save to build" or "Your build")
    page.mine:SetWidth(page.mineWidth)
    if tried then page.mine:Enable(); page.mine:SetAlpha(1) else page.mine:Disable(); page.mine:SetAlpha(0.45) end
    local line = MB.RecommendLine(ranked, 5)
    page.line.SetText(line and (GOLD .. "Best now:|r " .. line) or (DIM .. "No stat helps you right now.|r"))
    page.bars.SetBars(MB.RecommendBars(ranked))
    page.rest.SetText(MB.RecommendRest(ranked))
    page.table.heads[3]:SetText(MAIN_SHORT[main] or "DPS")
    page.table.SetRows(MB.RecommendRows(ranked))
  end
end

-- the open page again (character rescanned, a fight learned from, settings changed), at most every
-- half second; nothing while it's closed (it's read again when opened)
function MB.Refresh()
  if not MB.IsOpen() then return end
  local page = MB.pages[MB.current]
  if page and page.Refresh then page.Refresh() end
  if MB.current ~= "overview" then MB.UpdateGlance(MB.Snapshot()) end
  MB.Relayout()
end
function MB.RefreshSoon()
  if not MB.IsOpen() or MB.refreshPending then return end
  MB.refreshPending = true
  local after = C_Timer and C_Timer.After
  if not after then MB.refreshPending = nil; return MB.Refresh() end
  after(0.5, function() MB.refreshPending = nil; MB.Refresh() end)
end

---------------------------------------------------------------------------
-- Methodology (milestone 8): where each number comes from, how it's worked out (the stages the code
-- takes, with your own numbers in them), how an item is judged, an item taken apart, and what's
-- assumed. Nothing here works anything out that the engine doesn't: the item breakdown is the
-- tooltip's own comparison (Tooltip.Evaluate, kept per item) read by ModelInspector.Verdict.
---------------------------------------------------------------------------
local function Tags(list)
  local t = {}
  for _, s in ipairs(list or {}) do t[#t + 1] = MB.SourceTag(s) end
  return table.concat(t, ", ")
end
local function Lines(t) return table.concat(t, "\n") end
local function Step(i, text) return string.format("%s%d.|r %s", GOLD, i, text) end
local function InputLines(m)
  local L = {}
  for _, i in ipairs(m and m.inputs or {}) do
    L[#L + 1] = "  " .. i.what .. ": " .. MB.SourceTag(i.source) .. (i.note and (DIM .. " (" .. i.note .. ")|r") or "")
  end
  return L
end
local function Value(m, dec)
  if not m then return DIM .. "-|r" end
  if m.state == "ok" then return Num(m.value, dec or 1) end
  if m.state == "na" then return DIM .. "N/A|r" end
  return WARN .. "Unknown|r"
end

-- the stages of each calculation (as Evaluator.Performance and the models do them)
function MB.DpsStages(snap, ctx)
  local L, i = {}, 0
  local function add(t) i = i + 1; L[#L + 1] = Step(i, t) end
  add("Your stats: read from your character sheet (with any buffs on you). New gear's stats are turned into attack power, crit and so on the way the sheet and your talents do it.")
  if snap.melee then
    add(string.format("Each swing at an enemy %d level(s) above you can miss, be dodged, be parried (only tanks, who hit from the front), glance (a weaker hit), crit (double damage) or hit. Misses start at 5-9%% by level (+19%% with two weapons); your hit lowers them.", snap.attacker.offset))
    add("Auto attack: your average swing x swings a second, less for misses and glancing blows, more for crits. Haste (and Flurry, after a crit) makes you swing faster.")
    add("Off-hand: the same, at half damage.")
    add("Weapon strikes (Stormstrike...): a swing's damage x the strike's weapon % x how often you use it. Other abilities: their damage in your fights (or the logs), scaled to your weapon and attack power now.")
    add("Windfury and item procs: how often they happen x the damage of one.")
    add("Effects that give stats for a while (procs, trinkets you use): added to your stats for the share of the time they're up.")
  end
  if snap.ranged then
    add(string.format("Auto Shot: your average shot x shots a second, less for misses and dodges (enemy %d level(s) above you), more for crits (double damage).", snap.attacker.offset))
  end
  local spells = ctx and next(ctx.spells or {}) ~= nil
  if spells then add("Spells: a cast's damage (the spell's own + a share of your spell power), less for misses (4-17% by level, at least 1%, lowered by your spell hit), more for crits (x 1.5), x casts a second.") end
  if spells then add("Mana: if you'd run out before the fight ends, spells are cast less often so the mana lasts (not when your casting was measured in your own fights).") end
  add("Total: every part added up (the DPS section lists them).")
  return L
end
function MB.HpsStages()
  return {
    Step(1, "One heal: the spell's own healing + a share of your healing power, more for crits (x 1.5)."),
    Step(2, "x how often you cast it."),
    Step(3, "Mana: if you'd run out before the fight ends, heals are cast less often so the mana lasts."),
    Step(4, "Total: all heals added up. Every point counts (overhealing isn't known)."),
  }
end
function MB.TpsStages()
  return {
    Step(1, "Start with each part of your damage (from the DPS calculation)."),
    Step(2, "Multiply it by your threat bonuses (talents, stances, forms) that cover that kind of damage."),
    Step(3, "Add them up. Abilities' extra threat (Sunder Armor, Heroic Strike...) and threat from healing aren't counted."),
  }
end
function MB.EhpStages(info)
  info = info or {}
  local L = {
    Step(1, "An enemy's swing can miss you, be dodged, parried or blocked (with a shield), crit (double damage), crush (x 1.5, only enemies well above you) or hit. Each point of defense: 0.04% more misses, 0.04% fewer crits."),
    Step(2, "Armor cuts melee damage by armor / (armor + K), at most 75%. " .. (info.assumedK and "K: Classic's formula (Blizzard's wasn't read)." or "K: Blizzard's, read in game.")),
    Step(3, "Melee you take: the hits, crits and crushes that land (a block takes your block value off), less armor's cut."),
    Step(4, "Spells you take: each resistance cuts its school (at most 75%). The schools are mixed like your raid's at the level cap, else evenly."),
    Step(5, "All you take: melee and spells, mixed by how much of each comes at you."),
    Step(6, "Effective health = health / the share you take."),
  }
  if info.taken then
    L[#L + 1] = DIM .. string.format("Yours: %s health / %.1f%% taken (melee %.1f%%, spells %.1f%%; spells are %d%% of the damage; armor cuts %.1f%%, K %s) = %s.",
      Num(info.health or 0), info.taken * 100, (info.melee or 0) * 100, (info.spell or 0) * 100, (info.magicShare or 0) * 100 + 0.5,
      (info.armorReduction or 0) * 100, Num(info.armorK or 0), Num((info.health or 0) / info.taken)) .. "|r"
  end
  return L
end
function MB.ManaStages(plan)
  local L = {
    Step(1, "Mana you can spend each second = your mana / the fight's length + what you get back while casting."),
    Step(2, "If your spells cost more than that, they're all cast less often so they fit (x what you have / what they cost)."),
    Step(3, "Time until you run out, casting nonstop = mana / (cost - what you get back)."),
  }
  if plan and plan.cost and plan.available then
    L[#L + 1] = DIM .. string.format("Yours: you spend %.1f mana a second and have %.1f%s.", plan.cost, plan.available,
      plan.oom and string.format("; out after %.0f s of nonstop casting", plan.oom) or "") .. "|r"
  end
  return L
end

-- the score in words: "75% of your damage change + 25% of your survival change"
function MB.ScoreWords(main, mix)
  if main == "ehp" then return "your survival change" end
  mix = mix or 0
  return string.format("%d%% of your %s change + %d%% of your survival change", math.floor((1 - mix) * 100 + 0.5),
    MAIN_WORD[main] or "damage", math.floor(mix * 100 + 0.5))
end

-- the rows of "Your calculations": each with what it rests on, and the stages, inputs and limits
function MB.CalcRows(snap, ctx)
  local rows = {}
  local mt = snap.metrics
  local function add(key, name, value, sources, stages, inputs, out, limits)
    local d = { GOLD .. "How it's worked out:|r" }
    for _, l in ipairs(stages) do d[#d + 1] = l end
    if inputs and #inputs > 0 then d[#d + 1] = GOLD .. "What it uses:|r"; for _, l in ipairs(inputs) do d[#d + 1] = l end end
    if out then d[#d + 1] = GOLD .. "Result:|r " .. out end
    if limits then d[#d + 1] = GOLD .. "Keep in mind:|r " .. limits end
    rows[#rows + 1] = { name, value, sources, key = key, detail = Lines(d) }
  end
  local m = mt.dps
  if m.state ~= "na" then
    add("dps", "Damage per second", Value(m), Tags(m.sources), MB.DpsStages(snap, ctx), InputLines(m),
      m.state == "ok" and (Num(m.value, 1) .. " damage a second on one enemy") or (m.why or "not worked out"),
      "one enemy, and averages over many hits, not one real fight.")
  end
  m = mt.hps
  if m.state ~= "na" then
    add("hps", "Healing per second", Value(m), Tags(m.sources), MB.HpsStages(), InputLines(m),
      m.state == "ok" and (Num(m.value, 1) .. " healing a second") or (m.why or "not worked out"), "every point counts: overhealing isn't known.")
  end
  m = mt.tps
  if snap.tank and m.state ~= "na" then
    add("tps", "Threat per second", Value(m), Tags(m.sources), MB.TpsStages(), InputLines(m),
      m.state == "ok" and (Num(m.value, 1) .. " threat a second") or (m.why or "not worked out"), "abilities' extra threat and threat from healing aren't counted.")
  end
  m = mt.ehp
  local info
  if m.info then info = {}; for k, v in pairs(m.info) do info[k] = v end; info.health = m.health end
  add("ehp", "Effective health", Value(m, 0), Tags(m.sources), MB.EhpStages(info), InputLines(m),
    m.state == "ok" and (Num(m.value) .. " damage before you die, with no healing") or (m.why or "not worked out"),
    "an average hit, not a real fight: no healing, no sudden bursts of damage.")
  local plan = snap.manaPlan
  if plan and plan.status and plan.status ~= "na" then
    -- (the state in the name, which has room: "Partially sustainable" doesn't fit a number's column;
    -- the number: how much of the rotation's rate your mana allows)
    local col = (plan.status == "sustainable" and "|cff33dd55") or (plan.status == "unsustainable" and "|cffff5544") or (plan.status == "partial" and WARN) or DIM
    add("mana", "Mana: " .. col .. (plan.label or "?") .. "|r", plan.limit and string.format("%d%%", math.floor(plan.limit * 100 + 0.5)) or (DIM .. "-|r"), MB.SourceTag("Game data") .. ", " .. MB.SourceTag(snap.rotation.class or "Assumed"),
      MB.ManaStages(plan), nil, plan.why or (plan.limit and string.format("%s: you can cast %d%% as often as your rotation wants (the number in Yours)", plan.label or "", math.floor(plan.limit * 100 + 0.5))),
      "the fight's length is a setting (/eqt fight). Drinking between fights isn't counted.")
  end
  add("weights", "Stat weights", DIM .. "per point|r", DIM .. "as the numbers they move|r", {
    Step(1, "Give yourself a few more points of one stat."),
    Step(2, "Work every number out again."),
    Step(3, "Weight = how much each number went up, in %, for each point."),
  }, nil, "the Stat Weights section", "good for small changes only. Each stat is tried alone, so adding them up doesn't give an item's worth.")
  add("verdict", "Upgrade / Downgrade", DIM .. "per item|r", DIM .. "as the numbers they move|r", {
    Step(1, "Try the item in every slot it fits (see How an item is judged)."),
    Step(2, "Score = " .. MB.ScoreWords(snap.main, snap.mix) .. " (your build's slider)."),
    Step(3, string.format("Less than %g%% either way: Sidegrade.", ns.Bridge and ns.Bridge.SAME or 0.2)),
  }, nil, "the verdict on the item's tooltip", "only what Equip This! can read counts. An effect it can't read is named, not guessed.")
  return rows
end

-- How an item is judged: the pipeline, with your numbers in it
function MB.PipelineText(snap)
  local main = snap.main
  local same = ns.Bridge and ns.Bridge.SAME or 0.2
  local L = {
    Step(1, "First, it works out your numbers as you are now."),
    Step(2, "Then it puts the item on you, in every slot it fits (either ring, either trinket, main or off hand). A two-hander takes your off-hand away. Items you wear already are skipped."),
    Step(3, "The old item's stats come off and the new item's go on. Set bonuses you gain or lose count too."),
    Step(4, "A new weapon's damage and speed replace your old one's. If you haven't trained that weapon type, it's judged at your skill today (and the tooltip says so)."),
    Step(5, "Enchants: an item with none (or the same as yours) is judged with yours on it. One with its own enchant is judged as it is, its enchant in and yours out, and the tooltip also gives the verdict with yours instead. Item effects it can read count; ones it can't are named, not guessed."),
    Step(6, "It works out your " .. (snap.tank and "damage, threat" or (snap.healer and "healing, damage" or "damage")) .. " and survival again, and compares each with yours."),
    Step(7, string.format("What matters most to you: %s (tanks: threat; healers: healing; everyone else: damage).", MAIN_WORD[main] or "damage")),
    Step(8, "It mixes them into one score: " .. MB.ScoreWords(main, snap.mix) .. " (your build's slider)."),
    Step(9, "It keeps the slot with the best score."),
    Step(10, string.format("Score up by %g%% or more: Upgrade. Down by %g%% or more: Downgrade. In between: Sidegrade. An empty slot: Upgrade.", same, same)),
    "",
    DIM .. "So an item can add damage and still be a Downgrade if it costs you more survival than your build allows, and the other way round.|r",
  }
  return Lines(L)
end

-- An item, step by step: the tooltip's comparison read out
local KIND_WORD = { upgrade = "Upgrade", new = "Upgrade", downgrade = "Downgrade", same = "Sidegrade" }
function MB.FactorName(f)
  if f.special then return ns.Engine.ModelInspector.FACTOR_NAME[f.stat] end
  return string.format("%+d %s", f.amount or 0, WI().StatName(f.stat))
end
function MB.BreakdownText(v, link, c)
  if not v or v.status ~= "ok" then return nil end
  local L = {}
  local function names(list)
    local t = {}
    for _, it in ipairs(list) do t[#t + 1] = (it.link or it.name or "?") .. (it.slotName and (DIM .. " (" .. it.slotName .. ")|r") or "") end
    return table.concat(t, ", ")
  end
  L[#L + 1] = GOLD .. "In:|r " .. (#v.added > 0 and names(v.added) or link)
  L[#L + 1] = GOLD .. "Out:|r " .. (#v.removed > 0 and names(v.removed) or (DIM .. "nothing: an empty slot|r"))
  if #v.others > 0 then
    local t = {}
    for _, o in ipairs(v.others) do t[#t + 1] = (o.slotName or "?") .. " " .. (o.score and string.format("%+.2f%%", o.score) or (DIM .. (o.status or "") .. "|r")) end
    L[#L + 1] = DIM .. "Also tried: " .. table.concat(t, ", ") .. " (the best one is shown)|r"
  end
  if #v.stats > 0 then
    local t = {}
    for _, s in ipairs(v.stats) do t[#t + 1] = string.format("%+g %s", s.amount, WI().StatName(s.key)) end
    L[#L + 1] = GOLD .. "Stats that change:|r " .. table.concat(t, ", ")
  end
  for _, s in ipairs(v.setGained) do L[#L + 1] = GOLD .. "Set bonus gained:|r " .. s end
  for _, s in ipairs(v.setLost) do L[#L + 1] = GOLD .. "Set bonus lost:|r " .. s end
  for _, s in ipairs(v.setUnknown) do L[#L + 1] = WARN .. "Not counted (can't be read): " .. s .. "|r" end
  for _, s in ipairs(v.carry) do L[#L + 1] = DIM .. "Your enchant stays on the slot: " .. s .. "|r" end
  for _, s in ipairs(v.lost) do L[#L + 1] = WARN .. "Effect of what comes off (not counted): " .. s .. "|r" end
  if #v.assumedRates > 0 then L[#L + 1] = DIM .. "How often it happens isn't known, so once a minute is guessed: " .. table.concat(v.assumedRates, ", ") .. "|r" end
  for _, n in ipairs(v.notes) do L[#L + 1] = DIM .. n .. "|r" end
  L[#L + 1] = GOLD .. "Your numbers with it:|r"
  for _, m in ipairs(v.metrics) do
    L[#L + 1] = string.format("  %s%s %s -> %s (%s)%s", m.main and WHITE or "", METRIC_NAMES[m.key], m.before and Num(m.before, m.key == "ehp" and 0 or 1) or "-",
      m.after and Num(m.after, m.key == "ehp" and 0 or 1) or "-", SignedPct(m.pct), m.main and "|r" or "")
  end
  if #v.factors > 0 then
    L[#L + 1] = GOLD .. "What decided it|r " .. DIM .. "(each change on its own; together they don't add up exactly)|r"
    for i, f in ipairs(v.factors) do
      if i > 8 then L[#L + 1] = DIM .. string.format("  %d more", #v.factors - 8) .. "|r"; break end
      local col = (f.score or 0) > 0.005 and "|cff33dd55" or ((f.score or 0) < -0.005 and "|cffff5544" or DIM)
      L[#L + 1] = string.format("  %s%s|r %s", col, f.score and string.format("%+.2f%%", f.score) or "-", MB.FactorName(f))
    end
  end
  local mainPct, ehpPct
  for _, m in ipairs(v.metrics) do if m.key == v.main then mainPct = m.pct end; if m.key == "ehp" then ehpPct = m.pct end end
  if v.main ~= "ehp" and mainPct and ehpPct then
    L[#L + 1] = GOLD .. "Score:|r " .. string.format("%d%% of %s (%s) + %d%% of %s (survival) = %s", math.floor((1 - v.mix) * 100 + 0.5), SignedPct(mainPct),
      MAIN_WORD[v.main] or "damage", math.floor(v.mix * 100 + 0.5), SignedPct(ehpPct), SignedPct(v.score))
  else
    L[#L + 1] = GOLD .. "Score:|r " .. SignedPct(v.score)
  end
  if c and KIND_WORD[c.kind] then
    local same = ns.Bridge and ns.Bridge.SAME or 0.2
    L[#L + 1] = GOLD .. "Verdict:|r " .. WHITE .. KIND_WORD[c.kind] .. "|r" .. DIM ..
      (c.kind == "new" and " (an empty slot)" or (c.kind == "same" and string.format(" (less than %d%% either way)", same) or "")) .. "|r"
  end
  if #v.reasons > 0 then L[#L + 1] = DIM .. "How sure: " .. tostring(v.confidence) .. " (" .. table.concat(v.reasons, "; ") .. ").|r" end
  return Lines(L)
end

function MB.BuildMethod(page)
  page.status = B.Text(page.col, ""); page.status.visible = false
  ---- 1. sources
  local p1 = Part(page, 1, "Where the numbers come from", true).body
  page.sources = B.Table(p1, { { "Source", 76 }, { "Meaning", 0 } })
  local rows = {}
  for i, s in ipairs(MB.SOURCES) do rows[i] = { s[1], s[3], colors = { [1] = s[2] } } end
  page.sources.SetRows(rows)
  B.Text(p1, DIM .. "You'll see these words next to numbers in this tab, so you know where each one came from.|r")
  ---- 2. each calculation
  local p2 = Part(page, 2, "Your calculations", true).body
  page.calc = B.Table(p2, { { "Calculation", 0 }, { "Yours", 62, "RIGHT" }, { "Rests on", 120 } }, "method/calc")
  B.Text(p2, DIM .. "Click one to see how it's worked out, step by step.|r")
  ---- 3. the pipeline
  local p3 = Part(page, 3, "How an item is judged", false).body
  page.pipeline = B.Text(p3, "")
  ---- 4. an item, step by step
  local p4 = Part(page, 4, "An item, step by step", false).body
  B.Text(p4, "Drop an item on the box (or click the box, then shift-click an item) to see how its verdict was reached.")
  page.itemBox = MB.ItemBox(p4, function(link) page.Show(link) end)
  page.itemHead = B.Text(p4, DIM .. "No item yet.|r")
  page.tooltip = B.Text(p4, ""); page.tooltip.visible = false
  page.verdict = B.Text(p4, ""); page.verdict.visible = false
  page.toWhatIf = B.Custom(p4, function(f, w)
    page.toWhatIfBtn:ClearAllPoints(); page.toWhatIfBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -4)
    return 26
  end)
  page.toWhatIfBtn = BoxButton(page.toWhatIf.frame, "Try it in What-If", function() page.SendToWhatIf() end)
  page.toWhatIf.visible = false
  ---- 5. assumptions
  local p5 = Part(page, 5, "Assumptions and limits", false).body
  page.assume = B.Text(p5, "")

  function page.Show(link)
    page.link, page.tries = link, (page.link == link and page.tries or 0)
    page.Refresh(); MB.Relayout()
  end
  function page.SendToWhatIf()
    local st, ctx = MB.WhatIfStore(), Ctx()
    if not (st and ctx and page.link) then return end
    local W = WI()
    local name = (page.link:match("|h%[(.-)%]|h") or "Item"):sub(1, W.NAME_LEN)
    local sc, why = W.Create(st, name)
    if not sc then page.itemHead.SetText(WARN .. tostring(why) .. ": delete one under What-If first.|r"); MB.Relayout(); return end
    local ok, err = W.Place(ctx, st, sc.id, page.link)
    if not ok then W.Delete(st, sc.id); page.itemHead.SetText(WARN .. tostring(err) .. ".|r"); MB.Relayout(); return end
    MB.Select("whatif")
  end

  function page.ItemRefresh(ctx)
    local link = page.link
    page.tooltip.visible, page.verdict.visible, page.toWhatIf.visible = false, false, false
    if not link then page.itemHead.SetText(DIM .. "No item yet.|r"); return end
    local Eng = ns.Engine
    local ok, res = pcall(Eng.Tooltip.Evaluate, link)
    if not ok or type(res) ~= "table" then page.itemHead.SetText(WARN .. "Couldn't be compared: " .. tostring(res) .. ".|r"); return end
    if res.status == "loading" then
      page.itemHead.SetText(link .. DIM .. ": waiting for the server...|r")
      page.tries = (page.tries or 0) + 1
      if page.tries <= 20 and C_Timer and C_Timer.After then
        C_Timer.After(0.5, function() if page.link == link and MB.current == "method" and MB.IsOpen() then page.Refresh(); MB.Relayout() end end)
      end
      return
    end
    page.tries = 0
    local v = Eng.ModelInspector.Verdict(ctx, res)
    -- the tooltip's own lines (the same function draws them)
    local lines = ns.Display and ns.Display.Lines and select(1, ns.Display.Lines(link))
    local c = ns.Bridge and ns.Bridge.Compare(link)
    if v.status ~= "ok" then
      page.itemHead.SetText(link .. ": " .. DIM .. tostring(v.why or v.status) .. ".|r")
      if lines then page.tooltip.visible = true; page.tooltip.SetText(GOLD .. "The tooltip says:|r\n" .. Lines(lines)) end
      return
    end
    page.itemHead.SetText(link .. DIM .. string.format(": in your %s", v.slotName or "slot") .. "|r")
    if lines then page.tooltip.visible = true; page.tooltip.SetText(GOLD .. "The tooltip says:|r\n" .. Lines(lines)) end
    page.verdict.visible = true
    page.verdict.SetText(MB.BreakdownText(v, link, c))
    page.toWhatIf.visible = true
  end

  function page.Refresh()
    local snap = MB.Snapshot()
    MB.UpdateGlance(snap)
    local ctx = Ctx()
    if not (snap.ok and ctx) then
      NotRead(page, snap.ok and { state = "unknown", why = "the engine isn't loaded" } or snap)
      page.calc.SetRows({}); page.pipeline.SetText(""); page.assume.SetText(""); page.itemHead.SetText(DIM .. "Not available until your character is read.|r")
      page.tooltip.visible, page.verdict.visible, page.toWhatIf.visible = false, false, false
      return
    end
    page.status.visible = snap.incomplete ~= nil
    page.status.SetText(snap.incomplete and (WARN .. "Incomplete: " .. snap.incomplete .. ".|r") or "")
    page.calc.SetRows(MB.CalcRows(snap, ctx))
    page.pipeline.SetText(MB.PipelineText(snap))
    page.assume.SetText(MB.AssumeText(snap, ctx))
    page.ItemRefresh(ctx)
  end
end

-- Assumptions and limits: the settings that stand for what isn't known, and the model's own
-- assumptions for this character (Evaluator.Assumptions, the same list Shift shows on a tooltip)
function MB.AssumeText(snap, ctx)
  local L = { GOLD .. "Guesses you can change|r " .. DIM .. "(in Settings)|r" }
  local info = snap.metrics.ehp and snap.metrics.ehp.info or {}
  L[#L + 1] = string.format("  The enemy: level %d (yours +%d).", snap.attacker.level, snap.attacker.offset)
  local fight = (snap.mana and snap.mana.fight) or ctx.fightLength or (ns.Engine.Evaluator.FIGHT_LENGTH)
  L[#L + 1] = string.format("  A fight lasts %d seconds (for mana).", fight)
  if info.magicShare then L[#L + 1] = string.format("  Spells: %d%% of the damage you take.", math.floor(info.magicShare * 100 + 0.5)) end
  if info.swingRaw then L[#L + 1] = string.format("  An enemy's swing: %s before armor.", Num(info.swingRaw)) end
  L[#L + 1] = "  How often you use each ability: " .. MB.SourceTag(snap.rotation.class or "Assumed") .. (snap.rotation.note and (DIM .. " (" .. snap.rotation.note .. ")|r") or "")
  L[#L + 1] = "  What you care about: " .. MB.WeighText(snap.main, snap.mix or 0) .. "."
  L[#L + 1] = GOLD .. "Rules it assumes for you|r " .. DIM .. "(Classic's, where Forever's aren't known; hold Shift on a tooltip to see them too)|r"
  if #(snap.assumptions or {}) == 0 then L[#L + 1] = DIM .. "  None for your character.|r" end
  for _, a in ipairs(snap.assumptions or {}) do L[#L + 1] = "  - " .. a end
  L[#L + 1] = GOLD .. "Always|r"
  L[#L + 1] = "  - Averages over many hits, not one real fight."
  L[#L + 1] = "  - One enemy at a time, no running around, no breaks."
  L[#L + 1] = "  - Your stats come from your character sheet, with any buffs you have on."
  L[#L + 1] = "  - Item effects it can't read don't count. They're named, not guessed."
  if snap.skillNote then L[#L + 1] = "  - " .. snap.skillNote .. ": weapons are judged at your skill today." end
  return Lines(L)
end

---------------------------------------------------------------------------
-- The sections' pages (each made the first time it's shown)
---------------------------------------------------------------------------
local function MakePage(section)
  local f = CreateFrame("Frame", nil, MB.scroll)
  f:Hide()
  local page = { key = section.key, section = section, frame = f, col = B.Column(f), parts = {} }
  page.col.pad = MB.PAGE_TOP   -- (a gap under the divider at the top of the scroll area)
  B.Text(page.col, section.intro, "GameFontHighlight")
  if section.build then
    section.build(page)
    MB.pages[section.key] = page
    return page
  end
  if section.sources then
    local e = B.Expandable(page.col, "method/sources", "Where the numbers come from", true)
    local t = B.Table(e.body, { { "Source", 76 }, { "Meaning", 0 } })
    local rows = {}
    for i, s in ipairs(MB.SOURCES) do rows[i] = { s[1], s[3], colors = { [1] = s[2] } } end
    t.SetRows(rows)
    page.sources = t
    page.parts[#page.parts + 1] = e
  end
  for i, title in ipairs(section.parts) do
    local e = B.Expandable(page.col, section.key .. "/" .. i, title, i == 1)
    B.Text(e.body, PENDING, nil, GREY)
    page.parts[#page.parts + 1] = e
  end
  MB.pages[section.key] = page
  return page
end

---------------------------------------------------------------------------
-- The page over the panel (made once, when the panel is there)
---------------------------------------------------------------------------
local function NavButton(parent, section, compact)
  local b = CreateFrame("Button", nil, parent)
  b.key = section.key
  if compact then
    b:SetHeight(20)
    b.text = Font(b, "GameFontNormalSmall", section.label)
    b.text:SetPoint("CENTER")
    b:SetWidth(math.ceil((b.text:GetStringWidth() or 40) + 14))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
    b.sel = b:CreateTexture(nil, "ARTWORK")
    b.sel:SetPoint("BOTTOMLEFT", 4, 0); b.sel:SetPoint("BOTTOMRIGHT", -4, 0); b.sel:SetHeight(2)
    b.sel:SetColorTexture(1, 0.82, 0, 0.9)
  else
    b:SetHeight(28)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    Atlas(bg, ART.header, false, function(t) t:SetColorTexture(0.18, 0.15, 0.1, 0.9) end)
    bg:SetAllPoints()
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    Atlas(hl, ART.header, false, function(t) t:SetColorTexture(1, 1, 1, 0.15) end)
    hl:SetAllPoints(); hl:SetBlendMode("ADD"); hl:SetAlpha(0.3)
    b.sel = b:CreateTexture(nil, "ARTWORK")
    Atlas(b.sel, ART.header, false, function(t) t:SetColorTexture(1, 0.82, 0, 0.25) end)
    b.sel:SetAllPoints(); b.sel:SetBlendMode("ADD"); b.sel:SetAlpha(0.45)
    b.text = Font(b, "GameFontNormalLeft", section.label)
    b.text:SetPoint("LEFT", 10, 0)
  end
  b:SetScript("OnClick", function()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    MB.Select(section.key)
  end)
  function b.SetSelected(on)
    b.sel:SetShown(on)
    if on then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(1, 0.82, 0) end
  end
  return b
end

local function MakeOverlay(cf)
  local o = CreateFrame("Frame", "EquipThisModelBreakdown", cf)
  o:Hide()
  o:EnableMouse(true)                                   -- (clicks stay on the page, not the gear under it)
  o:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, -20)          -- the panes' place (LeftPaneHost: TOPLEFT 0,-20)
  o:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", 0, 0)

  -- left pane: the section's title and its scrolling contents
  local left = CreateFrame("Frame", nil, o)
  left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(LEFT_W)
  local lbase = left:CreateTexture(nil, "BACKGROUND", nil, -8)     -- (the art may be smaller than the pane)
  lbase:SetAllPoints(); lbase:SetColorTexture(0.03, 0.03, 0.03, 1)
  local lbg = left:CreateTexture(nil, "BACKGROUND")
  lbg:SetPoint("TOPLEFT")
  Atlas(lbg, ART.left, true, function(t) t:SetColorTexture(0.06, 0.05, 0.04, 1); t:SetAllPoints() end)
  o.left = left
  o.title = Font(left, (_G.GameFontNormalMed3 and "GameFontNormalMed3") or "GameFontNormalLarge", MB.TITLE)
  o.title:SetPoint("TOPLEFT", 72, -14)                  -- (right of the panel's portrait, which hangs over the pane)
  o.navCompact = CreateFrame("Frame", nil, left)       -- the sections, when the right pane is closed
  o.navCompact.buttons = {}
  for i, s in ipairs(MB.SECTIONS) do o.navCompact.buttons[i] = NavButton(o.navCompact, s, true) end

  local scroll = CreateFrame("ScrollFrame", "EquipThisModelBreakdownScroll", left, "ScrollFrameTemplate")
  o.scroll = scroll
  MB.scroll = scroll
  for _, point in ipairs({ "TOP", "BOTTOM" }) do               -- Reputation's lines above and below its list
    local line = left:CreateTexture(nil, "OVERLAY")
    Atlas(line, ART.line, true, function(t) t:SetColorTexture(1, 0.82, 0, 0.25); t:SetSize(330, 1) end)
    line:SetPoint("CENTER", scroll, point, 0, 0)
  end

  -- right pane: the sections and a summary
  local right = CreateFrame("Frame", nil, o)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT"); right:SetPoint("BOTTOMRIGHT")
  local rbase = right:CreateTexture(nil, "BACKGROUND", nil, -8)
  rbase:SetAllPoints(); rbase:SetColorTexture(0.03, 0.03, 0.03, 1)
  local rbg = right:CreateTexture(nil, "BACKGROUND")
  rbg:SetPoint("TOPLEFT")
  Atlas(rbg, ART.right, true, function(t) t:SetColorTexture(0.08, 0.07, 0.06, 1); t:SetAllPoints() end)
  local stone = right:CreateTexture(nil, "ARTWORK")
  stone:SetPoint("TOPLEFT")
  if not Atlas(stone, ART.stone, true) then stone:SetSize(233, 48); stone:SetColorTexture(0.2, 0.2, 0.2, 1) end
  local divider = right:CreateTexture(nil, "OVERLAY")
  Atlas(divider, ART.divider, true, function(t) t:SetColorTexture(0, 0, 0, 0.6); t:SetWidth(2) end)
  divider:SetPoint("TOPLEFT", -6, -1); divider:SetPoint("BOTTOMLEFT", -6, 0)
  local head = Font(right, "GameFontNormal", MB.TITLE)
  head:SetPoint("CENTER", stone, "CENTER", 0, 6); head:SetJustifyH("CENTER")
  local sub = Font(right, "GameFontHighlightSmall", "Equip This!")
  sub:SetPoint("TOP", head, "BOTTOM", 0, -2); sub:SetJustifyH("CENTER")
  o.right = right
  o.nav = {}
  local y = -(math.max(40, stone:GetHeight() or 48) + 8)
  for i, s in ipairs(MB.SECTIONS) do
    local b = NavButton(right, s, false)
    b:SetPoint("TOPLEFT", 12, y); b:SetPoint("TOPRIGHT", -12, y)
    o.nav[i] = b
    y = y - 30
  end
  -- at a glance: the four numbers (MB.UpdateGlance)
  local glance = Font(right, "GameFontNormal", "At a glance")
  glance:SetPoint("TOPLEFT", 16, y - 10)
  o.glance = {}
  local gy = y - 30
  for i, name in ipairs({ "DPS", "HPS", "Threat", "Effective health" }) do
    local l = Font(right, "GameFontHighlightSmall", name)
    l:SetPoint("TOPLEFT", 20, gy - (i - 1) * 16)
    local v = Font(right, "GameFontHighlightSmall", "-")
    v:SetPoint("TOPRIGHT", -20, gy - (i - 1) * 16); v:SetJustifyH("RIGHT"); v:SetTextColor(GREY[1], GREY[2], GREY[3])
    o.glance[i] = { label = l, value = v }
  end

  o:SetScript("OnSizeChanged", function() if o:IsShown() then MB.Relayout() end end)
  o:SetScript("OnHide", function() MB.Uncover(); MB.SetTabChecked(false) end)
  return o
end

-- our side tab: Blizzard's own template (LargeSideTabButtonTemplate, as Forever's side tabs use) if
-- it's there; otherwise a button in the spellbook's side tab look
local function MakeTab(cf)
  local parent = cf.ModeTabs or cf
  local ok, tab = pcall(CreateFrame, "Frame", "EquipThisModelBreakdownTab", parent, "LargeSideTabButtonTemplate")
  if ok and tab then
    MB.tabKind = "template"
    tab.tooltipText = MB.TITLE
    local icon = rawget(tab, "Icon")
    if icon then icon:SetTexture(ICON) end
    local function Clicked() MB.Open() end
    if tab.SetCustomOnMouseUpHandler then
      MB.tabClick = "handler"
      tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button == "LeftButton" and upInside ~= false then Clicked() end
      end)
    else
      MB.tabClick = "script"
      tab:HookScript("OnMouseUp", function(self, button, upInside)
        if upInside == nil then upInside = self:IsMouseOver() end
        if button == "LeftButton" and upInside then Clicked() end
      end)
    end
  else
    MB.tabKind = "fallback"
    MB.tabError = not ok and tostring(tab) or nil
    tab = CreateFrame("CheckButton", "EquipThisModelBreakdownTab", parent)
    local ref = cf.ModeTabs and cf.ModeTabs.Tabs and cf.ModeTabs.Tabs[1]
    local w, h = 43, 55
    if ref and ref.GetSize then w, h = ref:GetSize() end
    tab:SetSize(w, h)
    local bg = tab:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab"); bg:SetSize(w + 21, h + 9); bg:SetPoint("TOPLEFT", -3, 11)
    local icon = tab:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON); icon:SetPoint("TOPLEFT", 6, -10); icon:SetPoint("BOTTOMRIGHT", -6, 10)
    local checked = tab:CreateTexture(nil, "OVERLAY")
    checked:SetTexture("Interface\\Buttons\\CheckButtonHilight"); checked:SetBlendMode("ADD"); checked:SetAllPoints()
    tab:SetCheckedTexture(checked)
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab:SetScript("OnClick", function() MB.Open() end)
    tab:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(MB.TITLE); GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    MB.tabClick = "OnClick"
  end
  return tab
end

-- Blizzard's tabs (only reading them)
local function BlizzardTabs()
  local cf = CharacterFrame
  local mt = cf and rawget(cf, "ModeTabs")
  return mt and rawget(mt, "Tabs") or {}
end

-- under the last of Blizzard's tabs that's showing
function MB.PlaceTab()
  local tab, cf = MB.tab, CharacterFrame
  if not tab then return end
  local last
  for _, t in ipairs(BlizzardTabs()) do if t:IsShown() then last = t end end
  tab:ClearAllPoints()
  if last then tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2)
  elseif cf.ModeTabs then tab:SetPoint("TOPLEFT", cf.ModeTabs, "TOPLEFT")
  else tab:SetPoint("TOPLEFT", cf, "TOPRIGHT", 0, -30) end
  tab:Show()
end

function MB.SetTabChecked(on)
  local tab = MB.tab
  if tab and tab.SetChecked then tab:SetChecked(on and true or false) end
end

-- The page's layer (test 2). The panel draws its border and portrait above its panes' contents; the
-- page goes between: over the gear, model and stats, under the border, portrait and the right pane's
-- arrow, as the panes themselves are. Only if those levels can't be read (or leave no room) does it
-- go over everything at HIGH strata, the panel's own top layer (test 1's way: it covers the border).
local function Level(f) return f and f.GetFrameLevel and f:GetFrameLevel() end
function MB.PageLayer(cf)
  local floor = (Level(cf) or 1) + 1
  for _, f in ipairs({ _G.PaperDollItemsFrame, _G.CharacterModelScene, _G.CharacterStatsPaneScrollBox }) do
    local l = Level(f); if l and l + 2 > floor then floor = l + 2 end
  end
  local ceiling
  for _, key in ipairs({ "NineSlice", "PortraitContainer", "TitleContainer" }) do
    local l = Level(rawget(cf, key)); if l and (not ceiling or l < ceiling) then ceiling = l end
  end
  MB.levels = { floor = floor, ceiling = ceiling }
  if ceiling and ceiling - 3 >= floor then return "MEDIUM", ceiling - 3 end
  return "HIGH", (Level(cf) or 1) + 530
end

-- What draws over the page and is hidden while it shows: the selected Blizzard tab's glow (a
-- texture), and the panel's own HIGH-strata parts (the level line, Reputation's list and detail
-- panes...). Each is put back as it was when the page closes; nothing of Blizzard's data changes.
local covered = {}
function MB.Cover()
  for _, t in ipairs(BlizzardTabs()) do
    local glow = rawget(t, "SelectedTexture")
    if glow and glow.IsShown and glow:IsShown() then glow:Hide() end
  end
  if MB.overlay:GetFrameStrata() == "HIGH" then return end
  local cf = CharacterFrame
  local skip = { [MB.overlay] = true, [rawget(cf, "ModeTabs") or false] = true }
  local function walk(f, depth)
    for _, c in ipairs({ f:GetChildren() }) do
      if not skip[c] and c:IsShown() then
        if c:GetFrameStrata() == "HIGH" then covered[c] = true; c:Hide()
        elseif depth < 3 then walk(c, depth + 1) end
      end
    end
  end
  walk(cf, 1)
end

-- (the panel's side panes: Blizzard shows them only with the right pane open, RefreshRightPane)
function MB.Uncover()
  local cf = CharacterFrame
  local panes = {}
  for _, p in ipairs(rawget(cf, "SidePanes") or {}) do panes[p] = true end
  local collapsed = rawget(cf, "rightPaneCollapsed") == true
  for f in pairs(covered) do
    covered[f] = nil
    if not (panes[f] and collapsed) then f:Show() end
  end
end

function MB.IsOpen() return MB.overlay ~= nil and MB.overlay:IsShown() end

-- Opens the page (the panel must be open: it's never opened from here). Returns true if it opened.
function MB.Open(key)
  if not MB.attached then return false end
  local cf = CharacterFrame
  if not cf:IsShown() then return false end
  local o = MB.overlay
  local strata, level = MB.PageLayer(cf)
  o:SetFrameStrata(strata); o:SetFrameLevel(level)
  if not o:IsShown() and PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
  o:Show()
  MB.Cover()
  MB.SetTabChecked(true)
  MB.Select(key or MB.current)
  return true
end

function MB.Close()
  if MB.overlay and MB.overlay:IsShown() then MB.overlay:Hide() end
  MB.SetTabChecked(false)
end

function MB.Select(key)
  local section = BY_KEY[key] or BY_KEY.overview
  local o = MB.overlay
  if not o then return end
  local old = MB.pages[MB.current]
  if old and MB.current ~= section.key then old.frame:Hide() end
  MB.current = section.key
  local page = MB.pages[section.key] or MakePage(section)
  o.title:SetText(section.label)
  for i, b in ipairs(o.nav) do b.SetSelected(MB.SECTIONS[i].key == section.key) end
  for i, b in ipairs(o.navCompact.buttons) do b.SetSelected(MB.SECTIONS[i].key == section.key) end
  MB.scroll:SetScrollChild(page.frame)
  page.frame:Show()
  if page.Refresh then page.Refresh() else MB.UpdateGlance(MB.Snapshot()) end
  MB.Relayout()
  MB.scroll:SetVerticalScroll(0)
end

-- the page's layout for the panel's width now (the right pane can be closed with the panel's arrow)
function MB.Relayout()
  local o = MB.overlay
  if not o then return end
  local wide = (o:GetWidth() or 0) >= LEFT_W + 100
  o.wide = wide
  o.right:SetShown(wide)
  o.navCompact:SetShown(not wide)
  local top = 40
  if not wide then
    -- the sections in rows across the top
    local x, y, maxW = 0, 0, LEFT_W - 28
    for _, b in ipairs(o.navCompact.buttons) do
      local w = b:GetWidth()
      if x > 0 and x + w > maxW then x, y = 0, y + 22 end
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", o.navCompact, "TOPLEFT", x, -y)
      x = x + w + 2
    end
    o.navCompact:ClearAllPoints(); o.navCompact:SetPoint("TOPLEFT", o.left, "TOPLEFT", 12, -62)   -- (below the portrait)
    o.navCompact:SetSize(maxW, y + 20)
    top = 62 + y + 20 + 8
  end
  o.scroll:ClearAllPoints()
  o.scroll:SetPoint("TOPLEFT", o.left, "TOPLEFT", 10, -top)
  o.scroll:SetPoint("BOTTOMRIGHT", o.left, "BOTTOMRIGHT", -30, 15)
  local page = MB.pages[MB.current]
  if page then
    local width = LEFT_W - 10 - 30 - 6
    page.frame:SetWidth(width)
    page.frame:SetHeight(math.max(1, page.col.Layout(width)))
  end
end

---------------------------------------------------------------------------
-- Joining the panel: when it's there (Blizzard's panel loads before addons; this also waits for it)
---------------------------------------------------------------------------
function MB.TryAttach()
  if MB.attached then return true end
  local cf = CharacterFrame
  if type(cf) ~= "table" or not cf.GetObjectType or not cf.HookScript then return false end
  if _G.EquipThisModelBreakdown then MB.blocked = true; return false end   -- (another copy of Equip This! got there first)
  MB.tab = MakeTab(cf)
  MB.overlay = MakeOverlay(cf)
  -- leaving: Blizzard's tabs, a sub-frame shown (keybindings, other addons), the panel closing
  -- (MB.pressing: a click on Blizzard's tab is under way, so its own selection update isn't undone)
  for _, t in ipairs(BlizzardTabs()) do
    t:HookScript("OnMouseDown", function() MB.pressing = true end)
    t:HookScript("OnMouseUp", function(self, button, upInside)
      MB.pressing = nil
      if upInside == nil then upInside = self:IsMouseOver() end
      if button == "LeftButton" and upInside then MB.Close() end
    end)
  end
  if type(cf.ShowSubFrame) == "function" then hooksecurefunc(cf, "ShowSubFrame", function() MB.Close() end) end
  if type(cf.UpdateTabLayout) == "function" then hooksecurefunc(cf, "UpdateTabLayout", function() MB.PlaceTab() end) end
  if type(cf.SetSelectedModeTabByFrame) == "function" then
    hooksecurefunc(cf, "SetSelectedModeTabByFrame", function() if MB.IsOpen() and not MB.pressing then MB.Cover() end end)
  end
  cf:HookScript("OnHide", function() MB.Close() end)
  cf:HookScript("OnShow", function() MB.PlaceTab() end)
  MB.attached = true
  MB.PlaceTab()
  MB.HookEngine()
  return true
end

-- the engine's own moments the numbers change (post-hooks on Equip This!'s own tables): the
-- character read again (gear, talents, stats, buffs), a fight recorded or learned from, a Retrain,
-- the settings synced into the engine
function MB.HookEngine()
  local E = ns.Engine
  if MB.engineHooked or not E then return end
  MB.engineHooked = true
  local function hook(t, name) if t and type(t[name]) == "function" then hooksecurefunc(t, name, function() MB.RefreshSoon() end) end end
  hook(E.CharacterScanner, "Refresh")
  hook(E.FightRecorder, "Add")
  hook(E.FightRecorder, "Forget")
  hook(ns.Bridge, "Sync")
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self)
  if MB.TryAttach() or MB.blocked then self:UnregisterEvent("ADDON_LOADED"); self:UnregisterEvent("PLAYER_LOGIN") end
end)
MB.TryAttach()

---------------------------------------------------------------------------
-- /eqt breakdown [section | probe]
---------------------------------------------------------------------------
local function Secure(tbl, key)
  if not issecurevariable then return "unknown" end
  local ok, secure, by
  if key then ok, secure, by = pcall(issecurevariable, tbl, key) else ok, secure, by = pcall(issecurevariable, tbl) end
  if not ok then return "unknown" end
  return secure and "secure" or ("TAINTED" .. (by and (" by " .. tostring(by)) or ""))
end

-- what the page found, for in-game checks (and bug reports)
function MB.Probe()
  local out = {}
  local function add(s) out[#out + 1] = s end
  local cf = CharacterFrame
  add("Model Breakdown probe:")
  if type(cf) ~= "table" then add("  CharacterFrame: not there"); return out end
  local tabs, shown = BlizzardTabs(), 0
  for _, t in ipairs(tabs) do if t:IsShown() then shown = shown + 1 end end
  add(format("  panel: %s, %dx%d, level %s; side tabs: %d (%d showing); right pane %s",
    cf.ModeTabs and "Forever side tabs" or "no side tabs", cf:GetWidth() or 0, cf:GetHeight() or 0, tostring(cf:GetFrameLevel()),
    #tabs, shown, (cf.RightPaneHost and cf.RightPaneHost:IsShown()) and "open" or "closed"))
  add(format("  joined: %s; tab: %s (%s)%s", tostring(MB.attached), tostring(MB.tabKind), tostring(MB.tabClick),
    MB.tabError and (" - " .. MB.tabError) or ""))
  local glows = 0
  for _, t in ipairs(tabs) do if rawget(t, "SelectedTexture") then glows = glows + 1 end end
  add(format("  Blizzard tabs with a SelectedTexture: %d of %d", glows, #tabs))
  if MB.overlay then
    add(format("  page: %s, strata %s, level %s, %dx%d, %s", MB.IsOpen() and "showing" or "hidden", MB.overlay:GetFrameStrata(),
      tostring(MB.overlay:GetFrameLevel()), MB.overlay:GetWidth() or 0, MB.overlay:GetHeight() or 0, MB.current))
  end
  local snap = MB.Snapshot()
  if snap.ok then
    local v = {}
    for _, k in ipairs(GLANCE) do v[#v + 1] = k .. " " .. (MB.Value(snap.metrics[k])) end
    add(format("  numbers: %s; verdicts by %s; rotation %s; learning %s%s", table.concat(v, ", "), tostring(snap.main),
      tostring(snap.rotation.class), tostring(snap.learning and snap.learning.status), snap.incomplete and ("; incomplete: " .. snap.incomplete) or ""))
  else
    add("  numbers: " .. tostring(snap.state) .. " - " .. tostring(snap.why))
  end
  local lv = MB.levels or {}
  add(format("  layers: border/portrait %s, gear/model/stats under %s, hidden while open: %d", tostring(lv.ceiling), tostring(lv.floor), (function() local n = 0 for _ in pairs(covered) do n = n + 1 end return n end)()))
  local missing = {}
  for name in pairs(MB.missingArt or {}) do missing[#missing + 1] = name end
  table.sort(missing)
  add("  art missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none"))
  add("  Blizzard's panel: activeSubframe " .. Secure(cf, "activeSubframe") .. ", selectedTab " .. Secure(cf, "selectedTab")
    .. ", CHARACTERFRAME_SUBFRAMES " .. Secure("CHARACTERFRAME_SUBFRAMES") .. ", ToggleCharacter " .. Secure("ToggleCharacter"))
  return out
end

function MB.Command(rest)
  rest = (rest or ""):lower()
  if rest == "probe" then
    for _, line in ipairs(MB.Probe()) do ns.Print(line) end
    return
  end
  if not MB.attached then return ns.Print("the character panel isn't there, so Model Breakdown can't join it.") end
  local key
  if rest ~= "" then
    for _, s in ipairs(MB.SECTIONS) do if not key and (s.key == rest or s.label:lower() == rest) then key = s.key end end
    for _, s in ipairs(MB.SECTIONS) do if not key and s.label:lower():find(rest, 1, true) == 1 then key = s.key end end
  end
  if not MB.Open(key) then ns.Print("open your character panel (C), then the Equip This! tab below its side tabs: " .. MB.TITLE .. ".") end
end
