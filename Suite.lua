---------------------------------------------------------------------------
-- CalifaxOP's addons together (the same file in each): every installed one's settings window shows
-- all of them as icon tabs at its top left. Clicking another opens that addon's settings in the
-- same place. They find each other through one shared list (CalifaxOPAddons), which holds only
-- each addon's name, icon, tagline and how to get its settings window; and (Changelogs, last in the
-- row) each one's latest changes, in one window.
---------------------------------------------------------------------------
local _, ns = ...
local REG = type(_G.CalifaxOPAddons) == "table" and _G.CalifaxOPAddons or {}
_G.CalifaxOPAddons = REG
local Suite = {}
ns.Suite = Suite

local SIZE, GAP = 34, 6 -- the icon tabs
-- the tagline stops this far in from the window's right: clear of the settings window's search box
-- (260 wide, 18 in from the right) with a gap. Too long for one line, it takes the small font on up to
-- two lines (with many addons installed, the tabs leave it less room).
local RIGHT_ROOM = 290

-- Each addon's latest changes (its Changes.lua): REG.changes[key] = { { version, { line, ... } }, ... },
-- newest first. Shown in the Changelogs window, the last tab: the latest 2 versions of each.
REG.changes = type(REG.changes) == "table" and REG.changes or {}
function Suite.Changes(key, list) REG.changes[key] = list end
Suite.SHOW_VERSIONS = 2
local LOG_KEY = "*changelogs"

-- e: { key, name, tagline, icon, order, window = function() return the settings window (built if needed) end }
function Suite.Register(e)
  for i, x in ipairs(REG) do if x.key == e.key then REG[i] = e; return end end
  REG[#REG + 1] = e
end

-- puts window w where window at is (the same centre and scale)
function Suite.Place(w, at)
  local x, y = at:GetCenter()
  if not x then return end
  local s = at:GetEffectiveScale()
  w:SetScale(at:GetScale())
  local ws = w:GetEffectiveScale()
  w:ClearAllPoints(); w:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * s / ws, y * s / ws)
end

-- the tab row on settings window w (key: its own addon's), at x, y from its top left; with the
-- addon's tagline after it. Refreshed every time w shows (another addon may have loaded since).
function Suite.Tabs(w, key, x, y)
  local tabs = {}
  local tagline = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  tagline:SetJustifyH("LEFT"); tagline:SetWordWrap(true)
  if tagline.SetMaxLines then tagline:SetMaxLines(2) end
  local function Tab(i)
    local b = CreateFrame("Button", nil, w)
    b:SetSize(SIZE, SIZE); b:SetPoint("TOPLEFT", x + (i - 1) * (SIZE + GAP), y)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    -- the selected one: a gold frame round it
    b.sel = {}
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, -2 },
      { "TOPLEFT", "BOTTOMLEFT", -2, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 2, 0 } }) do
      local t = b:CreateTexture(nil, "OVERLAY")
      t:SetColorTexture(1, 0.82, 0, 1)
      t:SetPoint(side[1], b, side[1], side[3], side[4]); t:SetPoint(side[2], b, side[2], side[3], side[4])
      if side[3] == 0 then t:SetHeight(2) else t:SetWidth(2) end
      b.sel[#b.sel + 1] = t
    end
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT"); GameTooltip:SetText(self.entry.name, 1, 1, 1)
      GameTooltip:AddLine(self.entry.tagline, nil, nil, nil, true)
      if self.entry.key ~= key then GameTooltip:AddLine("Click for its settings.", 0.6, 0.6, 0.6) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
      if self.entry.key == key then return end
      local ok, other = pcall(self.entry.window)
      if not (ok and other) then return end
      Suite.Place(other, w)
      other:Show(); w:Hide()
    end)
    return b
  end
  local function refresh()
    local list = {}
    for _, e in ipairs(REG) do list[#list + 1] = e end
    table.sort(list, function(a, b) return (a.order or 99) < (b.order or 99) end)
    if next(REG.changes) then
      list[#list + 1] = { key = LOG_KEY, name = "Changelogs", tagline = "What's new in our addons.",
        icon = "Interface\\Icons\\INV_Misc_Note_01", window = Suite.ChangelogWindow }
    end
    for i, e in ipairs(list) do
      tabs[i] = tabs[i] or Tab(i)
      local b, on = tabs[i], e.key == key
      b.entry = e
      b.icon:SetTexture(e.icon); b.icon:SetAlpha((on or #list == 1) and 1 or 0.75)
      for _, t in ipairs(b.sel) do t:SetShown(on and #list > 1) end
      b:Show()
      if on then tagline:SetText(e.tagline) end
    end
    for i = #list + 1, #tabs do tabs[i]:Hide() end
    local left = x + #list * (SIZE + GAP) + 6
    tagline:ClearAllPoints()
    tagline:SetPoint("LEFT", w, "TOPLEFT", left, y - SIZE / 2)
    tagline:SetPoint("RIGHT", w, "TOPRIGHT", -RIGHT_ROOM, y - SIZE / 2)
    tagline:SetFontObject(GameFontHighlight)
    local room = (w:GetWidth() or 0) - RIGHT_ROOM - left
    local need = tagline.GetUnboundedStringWidth and tagline:GetUnboundedStringWidth() or tagline:GetStringWidth()
    if room > 0 and need and need > room then tagline:SetFontObject(GameFontHighlightSmall) end
  end
  w:HookScript("OnShow", refresh)
  refresh()
end

---------------------------------------------------------------------------
-- The Changelogs window: every installed addon's latest changes, in the tab order. One window,
-- shared by all of them (the first to open it builds it), in the game's Settings frame.
---------------------------------------------------------------------------
local function Line(parent, font, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetJustifyH("LEFT"); fs:SetWordWrap(true)
  if color then fs:SetTextColor(color[1], color[2], color[3]) end
  return fs
end
function Suite.ChangelogWindow()
  if REG.logWindow then return REG.logWindow end
  local w = CreateFrame("Frame", "CalifaxOPChangelogs", UIParent, "SettingsFrameTemplate")
  w:SetSize(680, 580); w:SetFrameStrata("DIALOG"); w:SetToplevel(true); w:SetClampedToScreen(true)
  w:SetMovable(true); w:EnableMouse(true); w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", w.StartMoving); w:SetScript("OnDragStop", w.StopMovingOrSizing)
  local under = w:CreateTexture(nil, "BACKGROUND", nil, -8)   -- (as the settings windows: slightly see-through)
  under:SetColorTexture(0.05, 0.045, 0.04, 0.55)
  under:SetPoint("TOPLEFT", 4, -4); under:SetPoint("BOTTOMRIGHT", -4, 4)
  local nine = rawget(w, "NineSlice")   -- (only the template's own parts: never a made-up one)
  local title = type(nine) == "table" and rawget(nine, "Text")
  if type(title) == "table" and title.SetText then title:SetText("Changelogs") end
  tinsert(UISpecialFrames, "CalifaxOPChangelogs")
  w:HookScript("OnShow", function(self) self:Raise() end)
  Suite.Tabs(w, LOG_KEY, 30, -27)
  local scroll = CreateFrame("ScrollFrame", nil, w, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 30, -78); scroll:SetPoint("BOTTOMRIGHT", -40, 22)
  local body = CreateFrame("Frame", nil, scroll)
  body:SetSize(600, 1)
  scroll:SetScrollChild(body)
  local pool = {}
  local function Fill()
    for _, fs in ipairs(pool) do fs:Hide() end
    local n, y = 0, 0
    local function put(font, color, text, indent, gap)
      n = n + 1
      local fs = pool[n] or Line(body, font, color)
      pool[n] = fs
      fs:SetFontObject(font); fs:SetTextColor(color[1], color[2], color[3])
      fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", indent, -y); fs:SetWidth(600 - indent)
      fs:SetText(text); fs:Show()
      y = y + (fs:GetStringHeight() or 14) + gap
    end
    local list = {}
    for _, e in ipairs(REG) do if REG.changes[e.key] then list[#list + 1] = e end end
    table.sort(list, function(a, b) return (a.order or 99) < (b.order or 99) end)
    for i, e in ipairs(list) do
      if i > 1 then y = y + 14 end
      put("GameFontNormalLarge", { 1, 0.82, 0 }, e.name, 0, 8)
      for v, entry in ipairs(REG.changes[e.key]) do
        if v > Suite.SHOW_VERSIONS then break end
        put("GameFontHighlight", { 1, 1, 1 }, "Version " .. tostring(entry[1]), 6, 4)
        for _, l in ipairs(entry[2] or {}) do put("GameFontHighlightSmall", { 0.82, 0.82, 0.82 }, "\226\128\162 " .. l, 16, 4) end
        y = y + 6
      end
    end
    body:SetHeight(math.max(1, y))
  end
  w.Fill = Fill
  w:HookScript("OnShow", Fill)
  local close = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
  close:SetSize(96, 22); close:SetText(CLOSE or "Close"); close:SetPoint("BOTTOMRIGHT", -16, 14)
  close:SetScript("OnClick", function() w:Hide() end)
  scroll:SetPoint("BOTTOMRIGHT", -40, 46)
  w:Hide()
  REG.logWindow = w
  return w
end