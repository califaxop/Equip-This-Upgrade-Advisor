-- Equip This! 5.5.0 Model Breakdown (milestone 1): the character-panel tab, its page and sections, on a
-- stand-in for Forever's character panel (Blizzard_UIPanels_Game/Camelot/CharacterFrame.lua: side tabs
-- in ModeTabs.Tabs, CHARACTERFRAME_SUBFRAMES, ShowSubFrame -> RefreshDisplay -> SetSelectedModeTabByFrame).
-- Runs only where the repository root is Equip This! (ModelBreakdown.lua there).
local EQT = ROOT .. "../"
local fh0 = io.open(EQT .. "ModelBreakdown.lua", "r")
if not fh0 then OUT("  (skipped: the repository root isn't Equip This!)") return end
fh0:close()

-- widgets: enough of the game's frames for the page (shown state, scripts and hooks, anchors, sizes,
-- regions); anything else is accepted
local made = 0
local function permissive()
  return setmetatable({}, { __index = function(t, k)
    if type(k) ~= "string" then return nil end
    if k:find("^Get") then return function() return 100 end end
    if k:find("^Is") or k:find("^Has") then return function() return false end end
    return function() return t end
  end })
end
local Widget = {}
local function Region(kind, parent)
  local r = setmetatable({ kind = kind, parent = parent, shown = true, text = "", points = {} }, { __index = function(t, k)
    local v = Widget[k]; if v then return v end
    if type(k) == "string" and k:find("^%u") then return permissive()[k] end
  end })
  return r
end
function Widget:Show() if not self.shown then self.shown = true; local s = self.scripts and self.scripts.OnShow; if s then s(self) end end end
function Widget:Hide() if self.shown then self.shown = false; local s = self.scripts and self.scripts.OnHide; if s then s(self) end end end
function Widget:SetShown(on) if on then self:Show() else self:Hide() end end
function Widget:IsShown() return self.shown end
function Widget:IsVisible() local f = self; while f do if not f.shown then return false end f = f.parent end return true end
function Widget:SetText(t) self.text = t or "" end
function Widget:GetText() return self.text end
function Widget:SetAtlas(name) if MISSING_ART and MISSING_ART[name] then self.atlas = nil; return end self.atlas = name end
function Widget:GetAtlas() return self.atlas end
function Widget:SetTexture(t) self.texture = t end
function Widget:GetStringHeight() return 12 end
function Widget:GetStringWidth() return #(self.text or "") * 6 end
function Widget:SetPoint(p, rel, rp, x, y) self.points[#self.points + 1] = { p, rel, rp, x, y } end
function Widget:ClearAllPoints() self.points = {} end
function Widget:SetSize(w, h) self.w, self.h = w, h end
function Widget:SetWidth(w) self.w = w end
function Widget:SetHeight(h) self.h = h end
function Widget:GetWidth() return self.w or 0 end
function Widget:GetHeight() return self.h or 0 end
function Widget:GetSize() return self.w or 0, self.h or 0 end
function Widget:SetFrameLevel(l) self.level = l end
function Widget:GetFrameLevel() return self.level or 1 end
function Widget:SetFrameStrata(s) self.strata = s end
function Widget:GetFrameStrata() return self.strata or "MEDIUM" end
function Widget:CreateTexture() return Region("Texture", self) end
function Widget:CreateFontString() return Region("FontString", self) end
function Widget:SetScript(k, fn) self.scripts[k] = fn end
function Widget:GetScript(k) return self.scripts[k] end
function Widget:HookScript(k, fn)
  local old = self.scripts[k]
  self.scripts[k] = function(...) if old then old(...) end fn(...) end
  self.hooked = (self.hooked or 0) + 1
end
function Widget:GetChildren() return unpack(self.children or {}) end
function Widget:SetScrollChild(c) self.child = c end
function Widget:SetVerticalScroll(v) self.scrollY = v end
function Widget:SetChecked(on) self.checked = on end
function Widget:GetChecked() return self.checked end
function Widget:Click(button) local s = self.scripts.OnClick; if s then s(self, button or "LeftButton") end end

local baseCreateFrame
local TEMPLATES = {}
NO_TEMPLATE = {}   -- templates the client "lacks" in a test
local function NewFrame(kind, name, parent, template)
  local f = baseCreateFrame()      -- (events: MOCK.Fire reaches it)
  f.kind, f.parent, f.shown, f.points, f.name = kind, parent, true, {}, name
  setmetatable(f, { __index = function(t, k)
    local v = Widget[k]; if v then return v end
    if type(k) == "string" and k:find("^%u") then return permissive()[k] end
  end })
  made = made + 1
  if parent then parent.children = parent.children or {}; parent.children[#parent.children + 1] = f end
  if template then
    local apply = TEMPLATES[template]
    if not apply and NO_TEMPLATE[template] then error("Couldn't find inherited node \"" .. template .. "\"") end
    if apply then apply(f) end   -- (other templates: Equip This!'s own windows, accepted as they are)
  end
  if name then _G[name] = f end
  return f
end

-- Blizzard's side tab (SidePanelTabButtonMixin's shape: Icon, SelectedTexture, SetChecked,
-- SetCustomOnMouseUpHandler; OnMouseUp calls the handler)
TEMPLATES.LargeSideTabButtonTemplate = function(f)
  f.Icon = f:CreateTexture()
  f.SelectedTexture = f:CreateTexture(); f.SelectedTexture.shown = false
  f.w, f.h = 43, 55
  function f:SetChecked(on) self.isChecked = on; self.SelectedTexture:SetShown(on) end
  function f:SetCustomOnMouseUpHandler(fn) self.customOnMouseUp = fn end
  f.scripts.OnMouseUp = function(self, button, upInside) if self.customOnMouseUp then self.customOnMouseUp(self, button, upInside) end end
end
TEMPLATES.ScrollFrameTemplate = function() end

-- a stand-in for Forever's character panel (its code's shape, CharacterFrame.lua)
local function MakeCharacterFrame()
  local cf = NewFrame("Frame", "CharacterFrame", UIParent)
  cf.shown = false
  cf.w, cf.h, cf.level = 631, 484, 3
  cf.RightPaneHost = NewFrame("Frame", nil, cf)
  cf.NineSlice = NewFrame("Frame", nil, cf); cf.NineSlice.level = 500            -- (the border, over the panes)
  cf.PortraitContainer = NewFrame("Frame", nil, cf); cf.PortraitContainer.level = 500
  cf.ModeTabs = NewFrame("Frame", "CharacterFrameModeTabs", cf)
  cf.ModeTabs.Tabs = {}
  local FRAMES = { "PaperDollFrame", "ReputationFrame", "SkillsFrame", "PVPRankFrame", "TokenFrame", "StatisticsFrame" }
  CHARACTERFRAME_SUBFRAMES = { "PaperDollFrame", "ReputationFrame", "TokenFrame", "PVPRankFrame", "SkillsFrame", "StatisticsFrame" }
  for _, n in ipairs(CHARACTERFRAME_SUBFRAMES) do local sf = NewFrame("Frame", n, cf); sf.shown = false end
  local items = NewFrame("Frame", "PaperDollItemsFrame", PaperDollFrame); items.level = 100
  local lvl = NewFrame("Frame", "PaperDollLevelInfo", PaperDollFrame); lvl.strata, lvl.level = "HIGH", 520
  local list = NewFrame("Frame", nil, ReputationFrame); list.strata = "HIGH"; ReputationFrame.ScrollBox = list
  local detail = NewFrame("Frame", nil, ReputationFrame); detail.strata = "HIGH"; ReputationFrame.ReputationDetailFrame = detail
  cf.SidePanes = { detail }
  for i = 1, 6 do
    local t = NewFrame("Frame", "CharacterFrameModeTab" .. i, cf.ModeTabs, "LargeSideTabButtonTemplate")
    t.id, t.frameName = i, FRAMES[i]
    function t:GetID() return self.id end
    t:SetCustomOnMouseUpHandler(function(tab, button, upInside) if button == "LeftButton" and upInside then cf:OnModeTabClicked(tab) end end)
    cf.ModeTabs.Tabs[i] = t
  end
  function cf:ShowSubFrame(frameName)
    self.activeSubframe = frameName
    for _, v in pairs(CHARACTERFRAME_SUBFRAMES) do if v ~= frameName then _G[v]:Hide() end end
    for _, v in pairs(CHARACTERFRAME_SUBFRAMES) do if v == frameName then _G[v]:Show() end end
  end
  function cf:SetSelectedModeTabByFrame(frameName)
    for _, tab in ipairs(self.ModeTabs.Tabs) do
      local sel = tab.frameName == frameName
      tab:SetChecked(sel)
      if sel then self.selectedTab = tab:GetID() end
    end
  end
  function cf:RefreshDisplay() self:SetSelectedModeTabByFrame(self.activeSubframe) end
  function cf:UpdateTabLayout()
    local prev
    for _, tab in ipairs(self.ModeTabs.Tabs) do
      tab:ClearAllPoints()
      if tab:IsShown() then
        if prev then tab:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2) else tab:SetPoint("TOPLEFT", self.ModeTabs, "TOPLEFT") end
        prev = tab
      end
    end
  end
  function cf:OnModeTabClicked(tab)
    self.selectedTab = tab:GetID()
    ToggleCharacter(tab.frameName, true)
  end
  function ToggleCharacter(tab, onlyShow)
    local sub = _G[tab]
    if cf:IsShown() then
      if sub:IsShown() then if not onlyShow then cf:Hide() end else cf:ShowSubFrame(tab) end
    else
      cf:ShowSubFrame(tab); cf:Show()
    end
    cf:RefreshDisplay()
  end
  return cf
end

local function hooksecurefuncReal(tbl, name, fn)
  if type(tbl) == "string" then tbl, name, fn = _G, tbl, name end
  local old = tbl[name]
  tbl[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
end

-- loads Equip This! (its .toc) with or without the panel there first
local function loadEQT(opts)
  opts = opts or {}
  MOCK.Reset()
  made = 0
  if not baseCreateFrame then baseCreateFrame = CreateFrame end
  CreateFrame = function(kind, name, parent, template) return NewFrame(kind, name, parent, template) end
  _G.EquipThisModelBreakdown, _G.EquipThisModelBreakdownTab, _G.CharacterFrame = nil, nil, nil
  UIParent = NewFrame("Frame", nil, nil); ChatFontNormal = {}; Settings = nil; InterfaceOptions_AddCategory = function() end
  GameTooltip = permissive()
  hooksecurefunc = hooksecurefuncReal
  UISpecialFrames = {}
  MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
  format, tinsert, tremove, wipe = string.format, table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
  issecurevariable = nil
  local cf = not opts.late and MakeCharacterFrame() or nil
  local saved = TEMPLATES.LargeSideTabButtonTemplate
  if opts.noTemplate then TEMPLATES.LargeSideTabButtonTemplate = nil; NO_TEMPLATE.LargeSideTabButtonTemplate = true end
  EquipThisDB, EquipThisEngineDB = nil, nil
  local ns = {}
  local fh = assert(io.open(EQT .. "EquipThis.toc"))
  local ok, err = pcall(function()
    for line in fh:lines() do
      line = line:gsub("%s+$", "")
      if line ~= "" and not line:match("^#") then assert(loadfile(EQT .. line:gsub("\\", "/")))("EquipThis", ns) end
    end
  end)
  fh:close()
  TEMPLATES.LargeSideTabButtonTemplate = saved; NO_TEMPLATE.LargeSideTabButtonTemplate = nil
  assert(ok, err)
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThis"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  return ns, cf
end

-- the player's clicks
local function ClickTab(tab) tab.scripts.OnMouseDown = tab.scripts.OnMouseDown or function() end; tab.scripts.OnMouseDown(tab, "LeftButton"); tab.scripts.OnMouseUp(tab, "LeftButton", true) end
local function OpenPanel() ToggleCharacter("PaperDollFrame") end
local function Anchor(f) local p = f.points[1]; return p and p[2], p and p[1], p and p[3] end

T.Test("5.5.0: Model Breakdown joins the character panel once: its own tab under Blizzard's last, nothing of Blizzard's added to", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  T.Ok(MB.attached, "joined")
  T.Eq(MB.tabKind, "template", "Blizzard's side tab template")
  T.Eq(MB.tabClick, "handler", "its own mouse-up handler, not Blizzard's OnModeTabClicked")
  T.Eq(_G.EquipThisModelBreakdownTab, MB.tab)
  T.Eq(#cf.ModeTabs.Tabs, 6, "Blizzard's tab list untouched")
  T.Eq(#CHARACTERFRAME_SUBFRAMES, 6, "Blizzard's sub-frame list untouched")
  T.Eq(MB.tab.parent, cf.ModeTabs)
  T.Eq(Anchor(MB.tab), cf.ModeTabs.Tabs[6], "under the last tab")
  T.Eq(MB.tab.Icon.texture, "Interface\\AddOns\\EquipThis\\media\\Logo")
  T.Eq(MB.tab.tooltipText, "Model Breakdown")
  -- a hidden tab (the panel lays them out again): ours follows
  cf.ModeTabs.Tabs[6]:Hide(); cf:UpdateTabLayout()
  T.Eq(Anchor(MB.tab), cf.ModeTabs.Tabs[5], "re-placed after UpdateTabLayout")
  cf.ModeTabs.Tabs[6]:Show(); cf:UpdateTabLayout()
  -- attaching again does nothing (another event, or a second call)
  local n, tab, page = made, MB.tab, MB.overlay
  T.Ok(MB.TryAttach(), "still joined")
  T.Eq(made, n, "no new frames")
  MOCK.Fire("ADDON_LOADED", "Other"); MOCK.Fire("PLAYER_LOGIN")
  T.Ok(MB.tab == tab and MB.overlay == page and _G.EquipThisModelBreakdownTab == tab, "the same tab and page")
  T.Eq(cf.ModeTabs.Tabs[1].hooked, 2, "one set of hooks on Blizzard's tab (mouse down, mouse up)")
end)

T.Test("5.5.0: the tab opens the page over the panel; Blizzard's state isn't written", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  T.Ok(not MB.Open(), "the panel's closed: nothing opens (it's never opened from here)")
  OpenPanel()
  T.Ok(cf:IsShown() and PaperDollFrame:IsShown())
  T.Ok(cf.ModeTabs.Tabs[1].SelectedTexture:IsShown(), "Blizzard: Character selected")
  local active, selected = cf.activeSubframe, cf.selectedTab
  ClickTab(MB.tab)
  local o = MB.overlay
  T.Ok(o:IsShown(), "the page shows")
  T.Eq(o:GetFrameStrata(), "MEDIUM", "the panes' layer")
  T.Eq(o:GetFrameLevel(), 497, "under the border and portrait (500), over the gear (100)")
  T.Ok(not PaperDollLevelInfo:IsShown(), "the panel's HIGH level line hidden while open")
  T.Eq(o.parent, cf)
  T.Ok(MB.tab.isChecked, "our tab selected")
  T.Ok(not cf.ModeTabs.Tabs[1].SelectedTexture:IsShown(), "Blizzard's glow hidden while ours shows")
  T.Eq(cf.ModeTabs.Tabs[1].isChecked, true, "Blizzard's own checked state untouched")
  T.Eq(cf.activeSubframe, active); T.Eq(cf.selectedTab, selected)
  T.Ok(PaperDollFrame:IsShown(), "the model and gear stay as they were, underneath")
  T.Eq(MB.current, "overview"); T.Eq(o.title:GetText(), "Overview")
  T.Eq(MB.scroll.child, MB.pages.overview.frame)
  -- Blizzard's update while ours shows (a portrait update...): the glow stays hidden
  cf:RefreshDisplay()
  T.Ok(not cf.ModeTabs.Tabs[1].SelectedTexture:IsShown(), "still hidden after Blizzard's refresh")
  PaperDollLevelInfo:Show(); cf:RefreshDisplay()                    -- (the right pane's arrow: Expand shows it again)
  T.Ok(not PaperDollLevelInfo:IsShown(), "hidden again")
  MB.Close()
  T.Ok(PaperDollLevelInfo:IsShown(), "back when the page closes")
  -- over Reputation: its HIGH list and detail pane hidden, then back; the detail pane stays hidden if
  -- the right pane was closed meanwhile (Blizzard shows side panes only with it open)
  ClickTab(cf.ModeTabs.Tabs[2]); ReputationFrame.ScrollBox:Show(); ReputationFrame.ReputationDetailFrame:Show()
  ClickTab(MB.tab)
  T.Ok(not ReputationFrame.ScrollBox:IsShown() and not ReputationFrame.ReputationDetailFrame:IsShown(), "covered")
  ClickTab(cf.ModeTabs.Tabs[2])
  T.Ok(ReputationFrame.ScrollBox:IsShown() and ReputationFrame.ReputationDetailFrame:IsShown(), "back")
  ClickTab(MB.tab); cf.rightPaneCollapsed = true; MB.Close(); cf.rightPaneCollapsed = nil
  T.Ok(ReputationFrame.ScrollBox:IsShown() and not ReputationFrame.ReputationDetailFrame:IsShown(), "the side pane follows the closed right pane")
  -- no border to read: over everything (test 1's way)
  cf.NineSlice, cf.PortraitContainer = nil, nil
  ClickTab(MB.tab)
  T.Eq(MB.overlay:GetFrameStrata(), "HIGH"); T.Eq(MB.overlay:GetFrameLevel(), cf:GetFrameLevel() + 530)
end)

T.Test("5.5.0: leaving: Blizzard's tabs, the same tab, a keybinding, the panel closing", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  OpenPanel(); ClickTab(MB.tab)
  ClickTab(cf.ModeTabs.Tabs[2])                                           -- Reputation
  T.Ok(not MB.overlay:IsShown(), "closed")
  T.Ok(ReputationFrame:IsShown() and not PaperDollFrame:IsShown(), "Blizzard switched")
  T.Ok(cf.ModeTabs.Tabs[2].SelectedTexture:IsShown() and not cf.ModeTabs.Tabs[1].SelectedTexture:IsShown(), "Blizzard's glow on Reputation")
  T.Ok(not MB.tab.isChecked, "ours unselected")
  ClickTab(MB.tab); T.Ok(MB.overlay:IsShown(), "over Reputation too")
  ClickTab(cf.ModeTabs.Tabs[2])                                           -- the tab that was selected underneath
  T.Ok(not MB.overlay:IsShown(), "closed")
  T.Ok(cf.ModeTabs.Tabs[2].SelectedTexture:IsShown(), "and Blizzard's glow is back (its own refresh, not undone)")
  ClickTab(MB.tab)
  ToggleCharacter("PaperDollFrame", true)                                 -- a keybinding / another addon showing a sub-frame
  T.Ok(not MB.overlay:IsShown(), "closed by ShowSubFrame")
  ClickTab(MB.tab)
  -- a mouse-up off Blizzard's tab isn't a click
  cf.ModeTabs.Tabs[3].scripts.OnMouseDown(cf.ModeTabs.Tabs[3], "LeftButton"); cf.ModeTabs.Tabs[3].scripts.OnMouseUp(cf.ModeTabs.Tabs[3], "LeftButton", false)
  T.Ok(MB.overlay:IsShown(), "still open")
  cf:Hide()
  T.Ok(not MB.overlay:IsShown() and not MB.tab.isChecked, "the panel closing closes it")
  OpenPanel()
  T.Ok(not MB.overlay:IsShown(), "the panel opens on Blizzard's page, as always")
  T.Ok(cf.ModeTabs.Tabs[1].SelectedTexture:IsShown())
end)

T.Test("5.5.0: eight sections; each page is made once and kept", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  OpenPanel(); ClickTab(MB.tab)
  local labels = {}
  for i, s in ipairs(MB.SECTIONS) do labels[i] = s.label end
  T.Eq(table.concat(labels, ","), "Overview,DPS,Healing,Survivability,Stat Weights,Recommended Stats,What-If,Methodology")
  T.Eq(#MB.overlay.nav, 8); T.Eq(#MB.overlay.navCompact.buttons, 8)
  for _, s in ipairs(MB.SECTIONS) do
    MB.overlay.nav[s.index]:Click()
    T.Eq(MB.current, s.key); T.Eq(MB.overlay.title:GetText(), s.label)
    T.Ok(MB.pages[s.key].frame:IsShown() and MB.scroll.child == MB.pages[s.key].frame, s.key .. " shown")
    T.Eq(MB.scroll.scrollY, 0, "from the top")
    for _, o in ipairs(MB.SECTIONS) do if o.key ~= s.key and MB.pages[o.key] then T.Ok(not MB.pages[o.key].frame:IsShown(), o.key .. " hidden") end end
    for i, b in ipairs(MB.overlay.nav) do T.Eq(b.sel:IsShown(), i == s.index, "nav selection") end
  end
  local n = made
  for _ = 1, 3 do for _, s in ipairs(MB.SECTIONS) do MB.Select(s.key) end end
  cf:Hide(); OpenPanel(); ClickTab(MB.tab)
  T.Eq(made, n, "no frames made on switching, refreshing or reopening")
  -- each page starts a little under the scroll area's top divider
  for _, s in ipairs(MB.SECTIONS) do
    local first = MB.pages[s.key].col.blocks[1].frame
    local y = first.points[1][5]
    T.Eq(y, -MB.PAGE_TOP, s.key .. ": a gap at the top")
  end
  T.Eq(MB.current, "method", "reopens on the section you left")
  -- every section's parts start with the first open (Methodology: the sources and your calculations;
  -- DPS: the total and the abilities; Healing and Survivability: all three; Stat Weights and Recommended Stats: both; What-If: all four)
  local OPEN = { method = 2, dps = 2, healing = 3, survival = 3, weights = 2, recommend = 2, whatif = 5 }
  for _, s in ipairs(MB.SECTIONS) do
    local p = MB.pages[s.key]
    T.Ok(#p.parts >= 2, s.key .. " has parts")
    local first = OPEN[s.key] or 1
    for i, part in ipairs(p.parts) do T.Eq(part.IsOpen(), i <= first, s.key .. " part " .. i .. " open") end
  end
  T.Ok(MB.pages.method.sources, "Methodology: the source classes")
  T.Eq(#MB.pages.method.sources.data, #MB.SOURCES)
  T.Eq(MB.pages.method.sources.data[#MB.pages.method.sources.data][1], "Unavailable")
end)

T.Test("5.5.0: parts open and close; tables reuse their rows", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  OpenPanel(); ClickTab(MB.tab)
  local page = MB.pages.overview
  local h1 = page.frame:GetHeight()
  page.parts[2].header:Click()
  T.Ok(page.parts[2].IsOpen(), "opened")
  local h2 = page.frame:GetHeight()
  T.Ok(h2 > h1, "the page grows: " .. h1 .. " -> " .. h2)
  page.parts[2].header:Click()
  T.Eq(page.frame:GetHeight(), h1, "and shrinks back")
  T.Eq(MB.expanded["overview/2"], false, "remembered for the session")
  -- a table: rows made once, reused; extra rows hidden
  MB.Select("method")
  local t = MB.pages.method.sources
  local rows = #t.rows
  T.Eq(rows, #MB.SOURCES)
  local n = made
  t.SetRows({ { "a", "b" }, { "c", "d" } }); MB.Relayout()
  T.Eq(made, n, "no new frames for fewer rows")
  T.Ok(t.rows[2]:IsShown() and not t.rows[3]:IsShown(), "the rest hidden")
  t.SetRows({ { "a", "b" }, { "c", "d" }, { "e", "f" }, { "g", "h" }, { "i", "j" }, { "k", "l" } }); MB.Relayout()
  T.Eq(made, n, "none for the same count either")
end)

T.Test("5.5.0: the panel's right pane closed (its arrow): the sections move to the top", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  OpenPanel(); ClickTab(MB.tab)
  MB.overlay.w = 631; MB.Relayout()
  T.Ok(MB.overlay.right:IsShown() and not MB.overlay.navCompact:IsShown(), "wide: sections on the right")
  MB.overlay.w = 398; MB.overlay.scripts.OnSizeChanged(MB.overlay)
  T.Ok(not MB.overlay.right:IsShown() and MB.overlay.navCompact:IsShown(), "narrow: across the top")
  local scrollTop = MB.overlay.scroll.points[1][5]
  T.Ok(scrollTop < -40, "the list starts below them: " .. scrollTop)
  -- rows for eight sections in 370 pixels
  local rows = {}
  for _, b in ipairs(MB.overlay.navCompact.buttons) do rows[b.points[1][5]] = true end
  local n = 0; for _ in pairs(rows) do n = n + 1 end
  T.Ok(n >= 2, "wrapped into " .. n .. " rows")
end)

T.Test("5.5.0: load orders: the panel after the addon; Blizzard's template missing; a second copy", function()
  local ns = loadEQT({ late = true })
  local MB = ns.ModelBreakdown
  T.Ok(not MB.attached, "no panel yet")
  local cf = MakeCharacterFrame()
  MOCK.Fire("ADDON_LOADED", "Blizzard_UIPanels_Game")
  T.Ok(MB.attached, "joined when it came")
  T.Eq(Anchor(MB.tab), cf.ModeTabs.Tabs[6])
  -- no LargeSideTabButtonTemplate: a button of our own, same place, same job
  local ns2, cf2 = loadEQT({ noTemplate = true })
  local MB2 = ns2.ModelBreakdown
  T.Eq(MB2.tabKind, "fallback"); T.Ok(MB2.tabError and MB2.tabError:find("inherited"), tostring(MB2.tabError))
  T.Eq(MB2.tab:GetWidth(), 43, "Blizzard's tab size")
  OpenPanel(); MB2.tab:Click()
  T.Ok(MB2.overlay:IsShown() and MB2.tab.checked, "opens from it")
  -- another copy of Equip This! already joined: no second tab
  local ns3 = {}
  local before = _G.EquipThisModelBreakdownTab
  assert(loadfile(EQT .. "ModelBreakdown.lua"))("EquipThis", ns3)
  T.Ok(not ns3.ModelBreakdown.attached and ns3.ModelBreakdown.blocked, "the second copy stands aside")
  T.Eq(_G.EquipThisModelBreakdownTab, before, "one tab")
end)

T.Test("5.5.0: /eqt breakdown: opens a section when the panel's open; says how otherwise; probe", function()
  local ns, cf = loadEQT()
  local MB = ns.ModelBreakdown
  PRINTS = {}
  SlashCmdList.EQUIPTHIS("breakdown")
  T.Ok(PRINTS[1] and PRINTS[1]:find("open your character panel"), tostring(PRINTS[1]))
  T.Ok(not cf:IsShown(), "it doesn't open the panel itself")
  OpenPanel()
  SlashCmdList.EQUIPTHIS("breakdown what-if"); T.Eq(MB.current, "whatif")
  SlashCmdList.EQUIPTHIS("breakdown s"); T.Eq(MB.current, "survival", "the first that starts so")
  SlashCmdList.EQUIPTHIS("breakdown stat weights"); T.Eq(MB.current, "weights")
  SlashCmdList.EQUIPTHIS("breakdown dps"); T.Eq(MB.current, "dps")
  PRINTS = {}
  SlashCmdList.EQUIPTHIS("breakdown probe")
  local all = table.concat(PRINTS, "\n")
  OUT("    " .. all:gsub("\n", "\n    "))
  T.Ok(all:find("joined: true; tab: template %(handler%)"), "probe: how it joined")
  T.Ok(all:find("SelectedTexture: 6 of 6"), "probe: Blizzard's glows")
  T.Ok(all:find("art missing: none"), "probe: art")
  T.Ok(all:find("activeSubframe unknown"), "probe: taint (no issecurevariable here)")
  issecurevariable = function(t, k) if k == "selectedTab" then return false, "EquipThis" end return true end
  PRINTS = {}; SlashCmdList.EQUIPTHIS("breakdown probe")
  T.Ok(table.concat(PRINTS, "\n"):find("selectedTab TAINTED by EquipThis"), "a taint would show")
  issecurevariable = nil
  -- art the client lacks: a plain fallback, named in the probe
  MISSING_ART = { ["common-button-list-collapseExpand"] = true }
  local ns2 = loadEQT(); OpenPanel(); ns2.ModelBreakdown.Open()
  PRINTS = {}; SlashCmdList.EQUIPTHIS("breakdown probe")
  T.Ok(table.concat(PRINTS, "\n"):find("art missing: common%-button%-list%-collapseExpand"), "named")
  MISSING_ART = nil
  T.Eq(ns.Engine.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M2: Overview and At a glance show the inspector's numbers; N/A, Unknown and Incomplete, never a made-up 0", function()
  local ns, cf = loadEQT()
  local MB, MI = ns.ModelBreakdown, ns.Engine.ModelInspector
  OpenPanel(); ClickTab(MB.tab)
  local snap = MI.Get()
  T.Ok(snap.ok, tostring(snap.why))
  local page = MB.pages.overview
  for i, key in ipairs({ "dps", "hps", "tps", "ehp" }) do
    local m = snap.metrics[key]
    local shown = MB.overlay.glance[i].value:GetText()
    local want = m.state == "ok" and MB.Num(m.value, key == "ehp" and 0 or 1) or (m.state == "na" and "N/A" or "Unknown")
    T.Ok(shown:find(want, 1, true), key .. ": " .. shown .. " (want " .. want .. ")")
    T.Ok(page.metricText[key].fs:GetText():find(want, 1, true), key .. " on the page")
    if m.state == "ok" then T.Eq(m.value, ns.Engine.Context().base[key] or 0, key .. " = the evaluator's") end
    OUT("    " .. key .. ": " .. shown:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " (" .. m.state .. ")")
  end
  T.Ok(page.charText.fs:GetText():find("Thrall"), "the character")
  local ht = page.hitText.fs:GetText()
  T.Ok(ht:find("Hit cap", 1, true) ~= nil, "6.0.5: your hit cap at the top of Your numbers: " .. ht)
  T.Ok(not page.charText.fs:GetText():find("Hit cap", 1, true), "and not under Your character too")
  T.Ok(#page.srcTable.data > 4, "where the numbers come from")
  T.Ok(page.learnText.fs:GetText():find("learns how you play", 1, true), page.learnText.fs:GetText())
  -- below 60: no raid's numbers for effective health
  local all = {}
  for _, r in ipairs(page.srcTable.data) do all[#all + 1] = r[1] end
  local text = table.concat(all, " ")
  -- (5.7.0: the rotation's source, in brackets, names Forever's raids: not a raid's numbers)
  T.Ok(text:find("default while leveling") and not text:gsub("%b()", ""):find("raid"), "leveling: " .. text)
  -- Biggest contributors as bars: every part's share, largest first
  page.parts[5].SetOpen(true)
  local d = snap.metrics.dps
  local bars = page.topDmg.data
  T.Ok(page.topDmg.visible ~= false and #bars > 0, "damage bars")
  local total = 0
  for i, bar in ipairs(bars) do
    total = total + bar.frac
    T.Eq(bar.frac, d.parts[i].share, bar.label .. "'s bar = its share")
    T.Eq(bar.label, MB.PartName(d.parts[i].name), "its name")
    T.Ok(not bar.label:find("^%l"), "capitalized: " .. bar.label)
  end
  T.Eq(#bars, #d.parts, "every part, none lumped together")
  T.Near(total, 1, 1e-9, "the bars add up to the whole")
  T.Eq(#page.topDmg.rows, #bars, "one row a bar")
  for i = 1, #bars do T.Ok(page.topDmg.rows[i]:IsShown(), "shown") end
  T.Eq(page.topHeal.visible, snap.metrics.hps.state == "ok" and snap.metrics.hps.parts ~= nil and #snap.metrics.hps.parts > 0, "healing bars only with healing")
  local e = page.topEhp.data
  T.Eq(#e, 2); T.Near(e[1].segments[1][1] + e[1].segments[2][1], 1, 1e-9, "taken + prevented = all")
  T.Near(e[1].segments[1][1], snap.metrics.ehp.info.taken, 1e-12, "taken: Survival's")
  local note = page.topEhpNote.fs:GetText()
  OUT("    " .. note:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", "\n    "))
  T.Ok(page.topEhpNote.visible ~= false and note:find("Prevented") and note:find("dodges") and note:find("Effective health = "), note)
  T.Ok(note:find(MB.Num(snap.metrics.ehp.value), 1, true) and note:find(MB.Num(snap.metrics.ehp.health), 1, true), "with your numbers")
  T.Eq(MB.PartName("auto attack"), "Auto Attack"); T.Eq(MB.PartName("off-hand"), "Off-Hand"); T.Eq(MB.PartName("auto shot"), "Auto Shot")
  T.Eq(MB.PartName("Windfury 3"), "Windfury 3"); T.Eq(MB.PartName("Lesser Healing Wave"), "Lesser Healing Wave")
  T.Eq(MB.Pct(0.001), "<1%", "a sliver isn't 0%"); T.Eq(MB.Pct(0), "0%")
  -- many parts: a bar each
  local many = { state = "ok", value = 10, parts = {} }
  for i = 1, 12 do many.parts[i] = { name = "p" .. i, share = 1 / 12 } end
  local mb = MB.PartBars(many, { 1, 0, 0 })
  T.Eq(#mb, 12, "a bar for each of 12 parts"); T.Eq(mb[12].label, "P12")
  T.Eq(MB.PartBars({ state = "na" }), nil, "no bars for N/A")
  -- refreshing makes no frames
  local n = made
  for _ = 1, 3 do MB.Refresh() end
  T.Eq(made, n, "no frames on refresh")
  -- no character read: Incomplete, not 0
  local saved = ns.Engine.profile
  ns.Engine.profile, ns.Engine.evalContext = nil, nil
  MI.Forget(); MB.Refresh()
  T.Ok(MB.overlay.glance[1].value:GetText():find("Incomplete"), MB.overlay.glance[1].value:GetText())
  T.Ok(page.status.fs:GetText():find("Incomplete"), "said on the page")
  ns.Engine.profile = saved; MB.Refresh()
  T.Ok(not MB.overlay.glance[1].value:GetText():find("Incomplete"), "back")
  T.Eq(ns.Engine.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M2: the page reads the numbers again when they change, only while it's open", function()
  local ns, cf = loadEQT()
  local MB, MI = ns.ModelBreakdown, ns.Engine.ModelInspector
  OpenPanel(); ClickTab(MB.tab)
  local b = MI.builds
  ns.Engine.CharacterScanner.Refresh(true)            -- (gear, talents or stats read again)
  T.Ok(MB.refreshPending, "a refresh on its way")
  MOCK.RunTimers()
  T.Eq(MI.builds, b + 1, "the new context's snapshot")
  MB.Refresh(); T.Eq(MI.builds, b + 1, "and kept: the same context, no new snapshot")
  -- closed: nothing
  cf:Hide()
  ns.Engine.CharacterScanner.Refresh(true); MOCK.RunTimers()
  T.Eq(MI.builds, b + 1, "nothing worked out while closed")
  OpenPanel(); ClickTab(MB.tab)
  T.Eq(MI.builds, b + 2, "read again when opened")
  -- the settings synced (build, raid, spec): the context starts over, the page follows
  ns.Bridge.Sync(); MOCK.RunTimers()
  T.Eq(MI.builds, b + 3)
end)

local function plain(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

T.Test("5.5.0 M3: DPS: a row per ability with the inspector's numbers; a row opens on its calculation", function()
  local ns, cf = loadEQT()
  local MB, MI, E = ns.ModelBreakdown, ns.Engine.ModelInspector, ns.Engine
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("dps")
  local page = MB.pages.dps
  local snap = MI.Get()
  T.Ok(snap.ok, tostring(snap.why))
  local rows = page.table.data
  T.Ok(#rows > 0, "rows"); T.Eq(#rows, #snap.abilities.dps, "a row per ability")
  for i, r in ipairs(snap.abilities.dps) do
    T.Eq(rows[i].key, r.name); T.Eq(rows[i][1], MB.PartName(r.name)); T.Eq(rows[i][4], MB.Num(r.value, 1), r.name .. "'s DPS")
    T.Eq(rows[i][6], r.source, r.name .. "'s source")
    OUT(string.format("    %s | %s | %s | %s | %s | %s", plain(rows[i][1]), plain(rows[i][2]), plain(rows[i][3]), rows[i][4], rows[i][5], rows[i][6]))
  end
  T.Ok(page.total.fs:GetText():find(MB.Num(snap.metrics.dps.value, 1), 1, true), "the total")
  -- a row opens on a click: its calculation under it; another click closes it; no frames made
  -- (6.0 M4: Abilities, the calculations, is closed at first: "Your fights" comes before it)
  page.parts[3].SetOpen(true)
  local r1 = page.table.rows[1]
  T.Ok(r1 and r1:IsShown(), "the first row shows")
  local n = made
  r1:Click()
  T.Ok(MB.expanded["dps/calc/" .. rows[1].key], "remembered open")
  local text = r1.detail:GetText() or ""
  T.Ok(r1.detail:IsShown() and text:find("How:") and text:find("Game data"), text)
  for line in plain(text):gmatch("[^\n]+") do OUT("      " .. line) end
  T.Ok(plain(r1.cells[1]:GetText()):find("^%- "), "marked open")
  r1:Click()
  T.Ok(not r1.detail:IsShown() and plain(r1.cells[1]:GetText()):find("^%+ "), "closed again")
  T.Eq(made, n, "no frames made opening and closing a row")
  -- how often: the default rotation's text while nothing is learned
  T.Ok(page.rotNote.fs:GetText() ~= "", "how often: said")
  -- a learned rotation: shown next to the default one
  local ctx = E.Context()
  local spell
  for name, sp in pairs(ctx.spells or {}) do if sp.kind == "damage" and not spell then spell = name end end
  if spell then
    local key = E.Evaluator.RotationKey(E.profile)
    E.db.rotation = { [key] = { source = "measured", auto = true, fights = 14, uptime = 0.6, rates = { [spell] = 0.05 }, strikes = {} } }
    E.evalContext = nil
    MB.Refresh()
    snap = MI.Get()
    T.Eq(snap.rotation.class, "Learned")
    T.Ok(snap.default, "a default to compare with")
    T.Ok(page.total.fs:GetText():find("Without what it learned"), page.total.fs:GetText())
    local found
    for _, r in ipairs(page.rotTable.data) do if r[1] == MB.PartName(spell) then found = r end end
    T.Ok(found and found[2] == "3.0" and found[4] == "Learned", spell .. " at 3 a minute, learned")
    -- damage abilities only: heals are on the Healing page
    local heals = {}
    for _, r in ipairs(snap.abilities.hps) do heals[MB.PartName(r.name)] = true end
    for _, r in ipairs(page.rotTable.data) do T.Ok(not heals[r[1]], r[1] .. ": a heal on the DPS page") end
    local hrot = MB.RotationRows({ abilities = { dps = {}, hps = { { name = "Healing Wave", kind = "heal", perMin = 2, source = "Learned" } } } }, "dps")
    T.Eq(#hrot, 0, "no heal rows in the DPS table")
    OUT("    learned: " .. plain(page.total.fs:GetText()):gsub("\n", " / "))
    E.db.rotation = nil; E.evalContext = nil; MB.Refresh()
  else
    OUT("    (no damage spells read on this character: the learned rotation isn't checked here)")
  end
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M3: Healing: theoretical, overhealing unavailable; mana for those who use it", function()
  local ns, cf = loadEQT()
  local MB, MI, E = ns.ModelBreakdown, ns.Engine.ModelInspector, ns.Engine
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("healing")
  local page = MB.pages.healing
  local snap = MI.Get()
  local h = snap.metrics.hps
  T.Eq(#page.table.data, #snap.abilities.hps, "a row per heal")
  if h.state == "ok" then T.Ok(page.overheal.visible ~= false and page.overheal.fs:GetText():find("Unavailable"), "overhealing: unavailable")
  else T.Ok(page.none.fs:GetText():find(h.state == "na" and "Not applicable" or "Unknown"), page.none.fs:GetText()) end
  local m = snap.manaPlan
  OUT("    mana: " .. tostring(m.status) .. "; " .. plain(page.mana.fs:GetText()):gsub("\n", " / "))
  T.Eq(page.manaPart.visible ~= false, m.status ~= "na", "the mana part for mana users only")
  T.Ok(page.mana.fs:GetText():find(m.label or "You don't use mana", 1, true), "its status")
  for _, r in ipairs(page.manaTable.data) do OUT("      " .. r[1] .. ": " .. r[2] .. " (" .. r[3] .. ")") end
  -- heals in the rotation: rows with their calculation, mana per cast
  local ctx = E.Context()
  local heal
  for name, sp in pairs(ctx.spells or {}) do if sp.kind == "heal" and (sp.mana or 0) > 0 and not heal then heal = name end end
  if heal then
    local key = E.Evaluator.RotationKey(E.profile)
    E.db.rotation = { [key] = { source = "measured", auto = true, fights = 12, uptime = 1, rates = { [heal] = 0.2 }, strikes = {} } }
    E.evalContext = nil
    MB.Refresh()
    snap = MI.Get()
    T.Eq(snap.metrics.hps.state, "ok")
    T.Eq(page.table.data[1].key, heal); T.Eq(page.table.data[1][3], "12.0", "12 casts a minute")
    page.table.rows[1]:Click()
    local text = plain(page.table.rows[1].detail:GetText())
    T.Ok(text:find("Mana a cast") and text:find("per point of mana") and text:find("healing power"), text)
    T.Ok(page.overheal.fs:GetText():find("Unavailable"), "overhealing said")
    m = snap.manaPlan
    T.Ok(m.status == "sustainable" or m.status == "partial" or m.status == "unsustainable" or m.status == "insufficient", tostring(m.status))
    OUT("    with " .. heal .. ": mana " .. tostring(m.status) .. "; " .. plain(page.mana.fs:GetText()):gsub("\n", " / "))
    E.db.rotation = nil; E.evalContext = nil; MB.Refresh()
  else
    OUT("    (no heals with a mana cost read on this character: heal rows aren't checked here)")
  end
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M3: a step's value and an ability's calculation as text", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  T.Eq(MB.StepValue(12.345, "%"), "12.3%"); T.Eq(MB.StepValue(2.6, "s"), "2.6 s"); T.Eq(MB.StepValue(3, "s"), "3 s")
  T.Eq(MB.StepValue(17.24, "/min"), "17.2 a minute"); T.Eq(MB.StepValue(0.4286, "x"), "0.429")
  T.Eq(MB.StepValue(1234.6, ""), "1,235"); T.Eq(MB.StepValue(42.26, ""), "42.3")
  T.Ok(MB.StepValue(nil, "%"):find("not known"), "nil: not known, never 0")
  local r = { name = "Lightning Bolt", steps = { { what = "Base damage", value = 200, unit = "", source = "Game data", note = "Blizzard's spell data" } },
    formula = "damage a cast = base x ..." }
  local t = plain(MB.CalcText(r, { perMin = { ["Lightning Bolt"] = 4 }, value = { ["Lightning Bolt"] = 30 } }))
  T.Ok(t:find("Base damage: 200  Game data %- Blizzard's spell data") and t:find("How: damage a cast") and t:find("30.0 a second, 4.0 a minute"), t)
  T.Ok(plain(MB.CalcText(r, { perMin = {}, value = {} })):find("not used"), "the default doesn't use it")
  -- an ability without a cast count (its damage share only): a dash, not 0
  local rows = MB.AbilityRows({ { name = "Mortal Strike", value = 40, share = 0.3, source = "Assumed", steps = {} } })
  T.Eq(plain(rows[1][2]), "-"); T.Eq(plain(rows[1][3]), "-"); T.Eq(rows[1][4], "40.0")
  -- every class and spec: rows, calculations and mana text without an error
  local E, n = ns.Engine, 0
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local ctx = E.Evaluator.Context(MakeClassProfile(E, class, tree), { targetOffset = 3, maxLevel = 60 })
      local snap = E.ModelInspector.Snapshot(ctx)
      for _, key in ipairs({ "dps", "hps" }) do
        for _, row in ipairs(MB.AbilityRows(snap.abilities[key], snap.default)) do
          T.Ok(row.detail ~= "" and not row.detail:find("nil"), class .. " " .. tree .. " " .. row.key)
          n = n + 1
        end
      end
      T.Ok(MB.ManaText(snap) ~= "", class .. " " .. tree .. ": mana")
      MB.ManaRows(snap); MB.RotationRows(snap)
    end
  end
  OUT("    " .. n .. " rows' calculations")
end)

T.Test("5.5.0 M4: Survivability: effective health, the attack table, defenses and what each stat adds", function()
  local ns, cf = loadEQT()
  local MB, MI, E = ns.ModelBreakdown, ns.Engine.ModelInspector, ns.Engine
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("survival")
  local page = MB.pages.survival
  local snap = MI.Get()
  local sv = snap.survival
  T.Eq(sv.state, "ok")
  local total = plain(page.total.fs:GetText())
  T.Ok(total:find(MB.Num(sv.value), 1, true) and total:find("Prevented") and total:find("default while leveling"), total)
  for line in total:gmatch("[^\n]+") do OUT("    " .. line) end
  -- the attack table: bars adding up to 100%
  local sum = 0
  for _, b in ipairs(page.tableBars.data) do sum = sum + b.frac; OUT("      " .. b.label .. " " .. b.text) end
  T.Near(sum, 1, 1e-9, "the table's bars: 100%")
  T.Eq(page.tableBars.data[#page.tableBars.data].label, "Normal hit")
  T.Ok(plain(page.defense.fs:GetText()):find("Armor: "), "armor")
  for line in plain(page.defense.fs:GetText()):gmatch("[^\n]+") do OUT("    " .. line) end
  T.Eq(#page.resTable.data, 5, "five schools while leveling")
  T.Ok(#page.inputs.data >= 5, "the inputs with their sources")
  -- what each stat adds: a line each, the inspector's numbers; N/A said, not 0
  local rows = page.impacts.data
  T.Eq(#rows, #MI.DEFENSIVE)
  for i, imp in ipairs(sv.impacts) do
    if imp.state == "ok" then T.Eq(rows[i][2], MB.Num(imp.ehp)); T.Eq(rows[i][3], string.format("%+.1f", imp.diff))
    else T.Ok(plain(rows[i][2]) == "N/A" or plain(rows[i][2]) == "Unknown", imp.key) end
    OUT(string.format("    %s | %s | %s | %s", rows[i][1], plain(rows[i][2]), rows[i][3], rows[i][4]))
  end
  -- a click shows why
  local n = made
  page.impacts.rows[1]:Click()
  local why = plain(page.impacts.rows[1].detail:GetText())
  T.Ok(why:find("Health: ") and why:find("a point of Stamina") and why:find("You still take") and not why:find("character sheet"), why)
  T.Ok(not why:find("(%d+%.%d%%) %-> %1"), "no unchanged 'x -> x'")
  for line in why:gmatch("[^\n]+") do OUT("      " .. line) end
  page.impacts.rows[2]:Click()
  local why2 = plain(page.impacts.rows[2].detail:GetText())
  T.Ok(why2:find("Misses you:") and not why2:find("Health:"), why2)
  for line in why2:gmatch("[^\n]+") do OUT("      " .. line) end
  T.Eq(made, n, "no frames made")
  -- no character read: nothing made up
  local saved = E.profile
  E.profile, E.evalContext = nil, nil
  MB.Refresh()
  T.Eq(page.impacts.visible, false, "no stat lines without a character"); T.Ok(page.status.visible ~= false)
  E.profile = saved; MB.Refresh()
  T.Ok(page.impacts.visible ~= false, "back")
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M5: Stat Weights: the inspector's weights, a step to choose, a line opens on what a stat becomes", function()
  local ns = loadEQT()
  local MB, MI, E = ns.ModelBreakdown, ns.Engine.ModelInspector, ns.Engine
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("weights")
  local page = MB.pages.weights
  T.Eq(MB.weightStep, 10, "+10 at first")
  T.Eq(page.steps.selected, 10)
  local w = MI.GetWeights(10)
  T.Ok(w, "weights")
  local rows = page.table.data
  T.Eq(#rows, #w.rows, "a line a stat")
  local cols = { "dps", "hps", "tps", "ehp" }
  for i, r in ipairs(w.rows) do
    T.Eq(rows[i].key, r.key)
    for j, m in ipairs(cols) do T.Eq(rows[i][j + 1], MB.WeightCell(r.metrics[m], m), r.key .. " " .. m) end
    local x = r.metrics[w.main]
    if r.unknown then T.Eq(plain(rows[i][2]), "?", "unknown: ?, never 0") end
    OUT(string.format("    %-16s | %s | %s | %s | %s", plain(rows[i][1]), plain(rows[i][2]):gsub("\n", " "), plain(rows[i][3]),
      plain(rows[i][4]):gsub("\n", " "), plain(rows[i][5]):gsub("\n", " ")))
  end
  T.Ok(plain(page.head.fs:GetText()):find("+10", 1, true), "the step said")
  -- a cell: the change and its %
  local c = MB.WeightCell({ state = "ok", diff = 3.26, pct = 1.234 }, "dps")
  T.Eq(plain(c), "+3.3\n+1.23%")
  T.Eq(plain(MB.WeightCell({ state = "ok", diff = 12.4, pct = 0.5 }, "ehp")), "+12\n+0.50%")
  T.Eq(plain(MB.WeightCell({ state = "na" }, "hps")), "-"); T.Eq(plain(MB.WeightCell({ state = "unknown" }, "dps")), "?")
  T.Eq(plain(MB.WeightCell({ state = "ok", diff = 0, pct = 0 }, "dps")), "0")
  -- a click: what it becomes and the numbers before and after; no frames made
  local n = made
  local sta
  for i, r in ipairs(w.rows) do if r.key == "STA" then sta = i end end
  page.table.rows[sta]:Click()
  local why = plain(page.table.rows[sta].detail:GetText())
  T.Ok(why:find("+10 Stamina becomes:", 1, true) and why:find("health ") and why:find("Effective health: ") and why:find("Damage per second: [%d.,]+ %(no change%)"), why)
  for line in why:gmatch("[^\n]+") do OUT("      " .. line) end
  T.Eq(made, n, "no frames made")
  -- how your stats connect
  local con = plain(page.connect.fs:GetText())
  T.Ok(con:find("1 Stamina", 1, true) and con:find("health"), con)
  for line in con:gmatch("[^\n]+") do OUT("    " .. line) end
  -- another step: +1, then a number of your own
  page.steps.buttons[1]:Click()
  T.Eq(MB.weightStep, 1); T.Eq(page.steps.selected, 1)
  T.Eq(page.table.data[1].key, MI.GetWeights(1).rows[1].key)
  T.Ok(plain(page.head.fs:GetText()):find("+1 ", 1, true))
  local box = page.steps.box
  T.Ok(box, "a box for a number")
  box:SetText("37"); box:GetScript("OnEnterPressed")(box)
  T.Eq(MB.weightStep, 37, "your own number")
  T.Ok(plain(page.head.fs:GetText()):find("+37", 1, true))
  box:SetText("0"); box:GetScript("OnEnterPressed")(box)
  T.Eq(MB.weightStep, 37, "0: not taken")
  box:SetText("5000"); box:GetScript("OnEnterPressed")(box)
  T.Eq(MB.weightStep, 37, "too many: not taken")
  page.steps.buttons[3]:Click(); T.Eq(MB.weightStep, 10)
  -- no character read: nothing made up
  local saved = E.profile
  E.profile, E.evalContext = nil, nil
  MB.Refresh()
  T.Eq(#page.table.data, 0, "no lines without a character"); T.Ok(page.status.visible ~= false)
  E.profile = saved; MB.Refresh()
  T.Ok(#page.table.data > 0, "back")
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M6: What-If: scenarios, changes, the comparison and why", function()
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local WI, Ev = E.WhatIf, E.Evaluator
  local function Dump(v, seen)
    seen = seen or {}
    if type(v) == "number" then return string.format("%.17g", v) end
    if type(v) ~= "table" then return type(v) == "function" and "fn" or tostring(v) end
    if seen[v] then return "<loop>" end
    seen[v] = true
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Dump(v[k], seen) end
    seen[v] = nil
    return "{" .. table.concat(out, ",") .. "}"
  end
  local ctx = E.Context()
  local before = { Dump(ctx.state), Dump(ctx.base), Dump(E.profile), Dump(EquipThisEngineDB) }
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("whatif")
  local dbBefore = {}
  -- (welcome: marked on a login timer, which the test's timers run)
  for k, v in pairs(EquipThisDB) do if k ~= "whatif" and k ~= "welcome" then dbBefore[k] = Dump(v) end end
  local page = MB.pages.whatif
  local st = MB.WhatIfStore()
  T.Ok(st and #st.list == 1, "one scenario to start")
  T.Eq(EquipThisDB.whatif[ns.CharKey()], st, "kept for this character")
  T.Ok(plain(page.vsHead.fs:GetText()):find("no changes yet"), "empty: your character as it is")
  T.Ok(plain(page.why.fs:GetText()):find("No changes yet"))
  -- + on Strength: the box at once, the numbers after a moment (one recalculation for a run of clicks)
  local sta, str
  for i, r in ipairs(page.editRows) do if r.key == "STR" then str = r elseif r.key == "STA" then sta = r end end
  local n0 = WI.builds
  str.plus:Click(); str.plus:Click(); str.plus:Click()
  T.Eq(WI.Current(st).changes.STR, 30, "three steps of 10"); T.Eq(str.box:GetText(), "+30", "the box at once")
  T.Eq(WI.builds, n0, "not worked out yet")
  MOCK.RunTimers()
  T.Eq(WI.builds, n0 + 1, "worked out once")
  local res = WI.Get(ctx, WI.Current(st).changes)
  local rows = page.vs.data
  T.Eq(rows[1][3], MB.Num(res.metrics.dps.after, 1), "What-If DPS: the engine's")
  T.Ok(plain(page.vsHead.fs:GetText()):find("+30 Strength", 1, true))
  local why = plain(page.why.fs:GetText())
  T.Ok(why:find("Stat changes: +30 Strength", 1, true) and why:find("attack power") and why:find("Damage per second"), why)
  for line in why:gmatch("[^\n]+") do OUT("      " .. line) end
  -- a number typed
  sta.box:SetText("25"); sta.box:GetScript("OnEditFocusLost")(sta.box); MOCK.RunTimers()
  T.Eq(WI.Current(st).changes.STA, 25)
  sta.box:SetText("abc"); sta.box:GetScript("OnEditFocusLost")(sta.box)
  T.Eq(WI.Current(st).changes.STA, 25, "not a number: unchanged"); T.Eq(sta.box:GetText(), "+25")
  why = plain(page.why.fs:GetText())
  T.Ok(why:find("Each on its own") and why:find("Effective health"), why)
  -- the step
  page.steps.buttons[1]:Click(); T.Eq(MB.whatIfStep, 1)
  str.minus:Click(); T.Eq(WI.Current(st).changes.STR, 29)
  page.steps.buttons[3]:Click()
  MOCK.RunTimers()
  -- the score: your build's weighing
  local r2 = WI.Get(ctx, WI.Current(st).changes)
  T.Near(r2.score, Ev.Score(ctx, r2.pcts), 1e-12)
  T.Eq(page.vs.data[#page.vs.data][4], string.format("%+.2f%%", r2.score), "the verdict score row")
  T.Eq(page.recTable, nil, "no recommended stats here (their own section)")
  -- scenarios: copy, rename, new, switch, reset, delete
  local name = page.nameBox
  name:SetText("Strength test"); name:GetScript("OnEditFocusLost")(name)
  T.Eq(WI.Current(st).name, "Strength test")
  page.scActions[2]:Click()
  T.Eq(#st.list, 2); T.Eq(WI.Current(st).name, "Strength test copy"); T.Eq(WI.Current(st).changes.STR, 29)
  page.scActions[1]:Click()
  T.Eq(#st.list, 3); T.Eq(next(WI.Current(st).changes), nil, "new: empty")
  T.Eq(#page.all.data, 3, "all scenarios compared")
  page.all.rows[1]:Click()
  T.Eq(WI.Current(st).id, st.list[1].id, "switched by clicking it")
  page.scButtons[2]:Click(); T.Eq(WI.Current(st).id, st.list[2].id, "or its button")
  page.scActions[3]:Click(); T.Eq(next(WI.Current(st).changes), nil, "reset")
  page.scActions[4]:Click(); T.Eq(#st.list, 2, "deleted")
  -- nothing of yours changed: stats, numbers, profile, engine data, Equip This!'s other saved data
  T.Eq(Dump(ctx.state), before[1], "your stats"); T.Eq(Dump(ctx.base), before[2], "your numbers")
  T.Eq(Dump(E.profile), before[3], "your character as read"); T.Eq(Dump(EquipThisEngineDB), before[4], "the engine's saved data (fights, learning)")
  for k, v in pairs(dbBefore) do T.Eq(Dump(EquipThisDB[k]), v, "saved " .. k) end
  -- saved: a reload reads the same scenarios
  MB.wiStore = nil
  local again = MB.WhatIfStore()
  T.Eq(#again.list, 2); T.Eq(again.list[1].name, "Strength test")
  -- no character read: nothing made up
  local saved = E.profile
  E.profile, E.evalContext = nil, nil
  MB.Refresh()
  T.Eq(#page.vs.data, 0); T.Ok(page.status.visible ~= false)
  E.profile = saved; MB.Refresh()
  T.Ok(#page.vs.data > 0, "back")
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0: Recommended Stats: your build's best stats, by its weighing; a weighing tried changes nothing", function()
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local MI = E.ModelInspector
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("recommend")
  local page = MB.pages.recommend
  local ctx = E.Context()
  local mix0 = ctx.mix
  local ranked = MI.Rank(ctx, MI.GetWeights(10))
  T.Eq(#page.table.data, #ranked.rows)
  for i, r in ipairs(ranked.rows) do T.Eq(page.table.data[i].key, r.key, "row " .. i) end
  local head = plain(page.head.fs:GetText())
  T.Ok(head:find(ns.Bridge.ScoringLabel(), 1, true), head)
  T.Ok(plain(page.weighLabel:GetText()):find(MB.WeighText(ranked.main, mix0), 1, true), "your build's weighing")
  T.Ok(plain(page.line.fs:GetText()):find("Best now: " .. ranked.rows[1].name, 1, true), plain(page.line.fs:GetText()))
  -- bars: the stats that help, scaled to the best
  local bars = page.bars.data
  T.Ok(#bars > 0); T.Eq(bars[1].label, ranked.rows[1].name); T.Near(bars[1].frac, 1, 1e-12)
  for _, b in ipairs(bars) do T.Ok(b.frac > 0 and b.frac <= 1) end
  OUT("    " .. head); OUT("    " .. plain(page.weighLabel:GetText())); OUT("    " .. plain(page.line.fs:GetText()))
  for _, b in ipairs(bars) do OUT(string.format("      %-16s %s (%.0f%%)", b.label, b.text, b.frac * 100)) end
  OUT("    " .. plain(page.rest.fs:GetText()))
  -- a stat opened: what it becomes and the score worked out
  local n = made
  page.table.rows[1]:Click()
  local why = plain(page.table.rows[1].detail:GetText())
  T.Ok(why:find("becomes:", 1, true) and why:find("Score: ", 1, true), why)
  for line in why:gmatch("[^\n]+") do OUT("      " .. line) end
  T.Eq(made, n, "no frames made")
  -- a weighing tried: re-ranked, said, and your build's unchanged
  T.Ok(page.slider, "the weighing slider")
  MB.recommendMix = 1; page.Refresh()
  local tank = MI.Rank(ctx, MI.GetWeights(10), 1)
  T.Eq(page.table.data[1].key, tank.rows[1].key, "all survivability: re-ranked")
  -- (test24) no "tried here" line; the one button says what it'll do
  T.Ok(not plain(page.head.fs:GetText()):find("tried here", 1, true), "no 'tried here' line")
  T.Eq(page.mine.text:GetText(), "Save to build")
  local wTried = page.mine:GetWidth()
  T.Eq(ctx.mix, mix0); T.Eq(ns.Bridge.Mix(), mix0, "your build's weighing unchanged until saved")
  MB.recommendMix = mix0; page.Refresh()
  T.Eq(page.mine.text:GetText(), "Your build", "back on your build's weighing: nothing to save")
  T.Eq(page.mine:GetWidth(), wTried, "(test26) the button keeps its width: the slider doesn't move")
  T.Eq(MB.recommendMix, nil)
  MB.recommendMix = 1; page.Refresh(); page.mine:Click()
  T.Near(ns.Bridge.Mix(), 1, 1e-9, "Save to build: your build's weighing now")
  T.Eq(MB.recommendMix, nil); T.Eq(page.mine.text:GetText(), "Your build")
  MB.SetBuildMix(mix0, true); page.Refresh()
  T.Eq(page.table.data[1].key, ranked.rows[1].key)
  -- What-If changes don't reach it: your character as it is
  local st = MB.WhatIfStore()
  ns.Engine.WhatIf.SetChange(st, nil, "STR", 200)
  page.Refresh()
  T.Eq(page.table.data[1].key, ranked.rows[1].key, "a scenario changes nothing here")
  -- no character read: nothing made up
  local saved = E.profile
  E.profile, E.evalContext = nil, nil
  MB.Refresh()
  T.Eq(#page.table.data, 0); T.Eq(#page.bars.data, 0); T.Ok(page.status.visible ~= false)
  E.profile = saved; MB.Refresh()
  T.Ok(#page.table.data > 0, "back")
  T.Eq(E.errors.count, 0, "no engine errors")
end)

T.Test("5.5.0 M7: What-If equipment: drop, shift-click, gear in your bags, compare with another scenario", function()
  local BLADE = "|cff0070dd|Hitem:1010::::::::42|h[Blade of Bags]|h|r"
  local SHIELD = "|cff0070dd|Hitem:1011::::::::42|h[Shield of Bags]|h|r"
  MOCK.BAGS = { [1] = BLADE, [2] = SHIELD }
  -- (Forever's client: HandleModifiedItemClick calls ChatFrameUtil.InsertLink)
  ChatFrameUtil = { InsertLink = function() return false end }
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local WI, Ev = E.WhatIf, E.Evaluator
  local ctx = E.Context()
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("whatif")
  local page = MB.pages.whatif
  local st = MB.WhatIfStore()
  T.Ok(page.eqNone.visible ~= false, "no equipment yet")
  -- gear in your bags: each with its tooltip verdict
  local bag = WI.BagGear(ctx)
  T.Ok(#bag >= 1, "bag gear found"); T.Eq(#page.bags.data, math.min(8, #bag))
  T.Eq(page.bags.data[1].key, bag[1].link)
  -- dropped on the box (the cursor holding an item)
  GetCursorInfo = function() return "item", 1011, SHIELD end
  local cleared = false
  ClearCursor = function() cleared = true end
  page.dropBox:GetScript("OnReceiveDrag")(page.dropBox)
  GetCursorInfo, ClearCursor = nil, nil
  T.Ok(cleared, "the cursor emptied")
  local sc = WI.Current(st)
  local res = Ev.Compare(ctx, WI.Item(SHIELD))
  for slot, it in pairs(res.best.changes) do T.Eq(sc.items[slot], it and it.link or false, "slot " .. slot .. ": as its tooltip") end
  T.Eq(sc.items[17], SHIELD)
  if res.best.changes[16] then T.Eq(sc.items[16], BLADE, "the one-hander from your bags with it, under your two-hander") end
  MOCK.RunTimers()
  local r = WI.Get(ctx, sc.changes, nil, sc.items)
  T.Eq(r.status, "ok"); T.Near(r.score, Ev.Score(ctx, res.best), 1e-6, "the score: the tooltip verdict's")
  T.Ok(plain(page.vsHead.fs:GetText()):find("item", 1, true), plain(page.vsHead.fs:GetText()))
  T.Eq(page.vs.data[#page.vs.data][4], string.format("%+.2f%%", r.score))
  local why = plain(page.why.fs:GetText())
  T.Ok(why:find("Shield of Bags", 1, true), why)
  for line in why:gmatch("[^\n]+") do OUT("      " .. line) end
  T.Ok(page.eqCount >= 1 and page.eqNone.visible == false, "listed")
  -- removed with its x
  local function count() local n = 0 for _ in pairs(WI.Current(st).items) do n = n + 1 end return n end
  local n1 = count()
  page.eqRows[1].remove:Click()
  T.Eq(count(), n1 - 1, "one fewer"); T.Eq(page.eqCount, n1 - 1, "and its row gone")
  WI.Reset(st); MOCK.RunTimers(); MB.Refresh()
  T.Eq(next(WI.Current(st).items), nil)
  -- shift-click: the client's link insert while the box has focus (and only then)
  local insert = ChatFrameUtil.InsertLink
  page.dropBox.HasFocus = function() return false end
  insert(BLADE); T.Eq(next(WI.Current(st).items), nil, "box not focused: nothing")
  page.dropBox.HasFocus = function() return true end
  insert(BLADE)
  T.Ok(next(WI.Current(st).items) ~= nil, "added by shift-click")
  -- a bag row clicked
  WI.Reset(st); MB.Refresh()
  page.bags.rows[1]:Click()
  T.Ok(next(WI.Current(st).items) ~= nil, "added from the bag list")
  -- an item whose data isn't in yet: waits, then goes in
  MOCK.ITEMS[9201] = { "Ring of Later", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_STAMINA_SHORT = 30 } }
  MOCK.cached[9201] = nil
  local LATER = "|cff1eff00|Hitem:9201::::::::42|h[Ring of Later]|h|r"
  page.AddItem(LATER)
  T.Ok(plain(page.eqMsg.fs:GetText()):find("Waiting", 1, true))
  MOCK.cached[9201] = true
  MOCK.RunTimers()
  local has = false
  for _, l in pairs(WI.Current(st).items) do if l == LATER then has = true end end
  T.Ok(has, "in once its data came"); T.Eq(page.eqMsg.visible, false)
  -- refused: said why, nothing changed
  page.AddItem(GetInventoryItemLink("player", 1))
  T.Ok(plain(page.eqMsg.fs:GetText()):find("wearing it already", 1, true))
  -- compare with another scenario
  local a = WI.Current(st)
  local b = WI.Create(st); WI.SetChange(st, nil, "STR", 40)
  MB.Refresh()
  T.Eq(page.refBtn.text:GetText(), "Your character")
  page.refBtn:Click()
  T.Eq(MB.whatIfRef, a.id)
  T.Ok(page.refBtn.text:GetText():find(a.name, 1, true))
  local ra, rb = WI.Get(ctx, a.changes, nil, a.items), WI.Get(ctx, b.changes, nil, b.items)
  T.Eq(page.vs.data[1][2], MB.Num(ra.metrics.dps.after, 1), "column 2: the other scenario")
  T.Eq(page.vs.data[1][3], MB.Num(rb.metrics.dps.after, 1))
  page.refBtn:Click(); T.Eq(MB.whatIfRef, nil, "back to your character")
  T.Eq(E.errors.count, 0, "no engine errors")
  MOCK.BAGS, ChatFrameUtil = {}, nil
end)

T.Test("5.5.0 M7: your build's weighing on the Overview; Recommended Stats can save a weighing tried", function()
  local ns = loadEQT()
  local MB, E, Br = ns.ModelBreakdown, ns.Engine, ns.Bridge
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("overview")
  local page = MB.pages.overview
  T.Ok(page.mixSlider, "the slider")
  local label = plain(page.mixLabel:GetText())
  T.Ok(label:find("Weighing: ", 1, true) and label:find(Br.ScoringLabel(), 1, true), label)
  local mix0 = Br.Mix()
  -- moved (the slider's setter): your build's, said at once, the engine told a moment later
  MB.SetBuildMix(0.5)
  T.Eq(Br.Mix(), 0.5); T.Eq(Br.Build(), "custom", "your build is now Your mix")
  page.UpdateMix()
  T.Ok(plain(page.mixLabel:GetText()):find("50% survivability", 1, true))
  T.Ok(math.abs((E.Context().mix or 0) - mix0) < 1e-9 or mix0 == 0.5, "not yet synced")
  MOCK.RunTimers()
  T.Eq(E.Context().mix, 0.5, "the engine's weighing: every verdict follows")
  -- Recommended Stats: a weighing tried, then saved as your build's
  MB.Select("recommend")
  local rp = MB.pages.recommend
  -- (test24) one button: "Your build", then "Save to build" once the slider moves
  T.Eq(rp.mine.text:GetText(), "Your build", "nothing tried: nothing to save")
  MB.recommendMix = 1; rp.Refresh()
  T.Eq(rp.mine.text:GetText(), "Save to build")
  T.Eq(Br.Mix(), 0.5, "trying changes nothing")
  rp.mine:Click()
  T.Eq(MB.recommendMix, nil); T.Eq(Br.Mix(), 1); T.Eq(E.Context().mix, 1, "saved and synced at once")
  T.Eq(rp.mine.text:GetText(), "Your build")
  T.Eq(E.errors.count, 0)
end)

T.Test("5.5.0 M8: Methodology: each calculation, how an item is judged, an item taken apart, assumptions", function()
  ChatFrameUtil = { InsertLink = function() return false end }
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local WI, Ev, MI = E.WhatIf, E.Evaluator, E.ModelInspector
  local ctx = E.Context()
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("method")
  local page = MB.pages.method
  local snap = MB.Snapshot()
  -- each calculation, with what it rests on
  local keys = {}
  for _, r in ipairs(page.calc.data) do keys[r.key] = r end
  T.Ok(keys.dps and keys.ehp and keys.weights and keys.verdict, "the calculations")
  T.Eq(keys.dps[2], MB.Num(snap.metrics.dps.value, 1), "DPS: yours")
  for _, src in ipairs(snap.metrics.dps.sources) do T.Ok(plain(keys.dps[3]):find(src, 1, true), src) end
  local d = plain(keys.dps.detail)
  T.Ok(d:find("How it's worked out:", 1, true) and d:find("What it uses:", 1, true) and d:find("Keep in mind:", 1, true), d)
  local e = plain(keys.ehp.detail)
  T.Ok(e:find("= " .. MB.Num(snap.metrics.ehp.value), 1, true), "EHP: health / taken = the number shown: " .. e)
  for line in e:gmatch("[^\n]+") do OUT("      " .. line) end
  T.Ok(plain(keys.verdict.detail):find(MB.ScoreWords(snap.main, snap.mix), 1, true), "your weighing")
  -- how an item is judged
  local pipe = plain(page.pipeline.fs:GetText())
  T.Ok(pipe:find("one score: " .. MB.ScoreWords(snap.main, snap.mix), 1, true), pipe)
  -- an item, step by step: shift-clicked into the box
  MOCK.ITEMS[9301] = { "Ring of Method", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_AGILITY_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 6 } }
  MOCK.cached[9301] = true
  local RING = "|cff1eff00|Hitem:9301::::::::42|h[Ring of Method]|h|r"
  page.itemBox.HasFocus = function() return true end
  ChatFrameUtil.InsertLink(RING)
  T.Eq(page.link, nil, "part closed: its box isn't showing")
  page.parts[4].SetOpen(true)
  ChatFrameUtil.InsertLink(RING)
  T.Eq(page.link, RING)
  T.Ok(page.verdict.visible and page.tooltip.visible and page.toWhatIf.visible)
  local lines = ns.Display.Lines(RING)
  T.Eq(plain(page.tooltip.fs:GetText()), plain("The tooltip says:\n" .. table.concat(lines, "\n")), "the tooltip's own lines")
  local c = ns.Bridge.Compare(RING)
  local v = plain(page.verdict.fs:GetText())
  T.Ok(v:find(string.format("= %+.2f%%", c.pct), 1, true), "the score: the tooltip verdict's " .. string.format("%+.2f", c.pct) .. "\n" .. v)
  T.Ok(v:find("Verdict: " .. (c.kind == "downgrade" and "Downgrade" or (c.kind == "same" and "Sidegrade" or "Upgrade")), 1, true))
  T.Ok(v:find("What decided it", 1, true) and v:find("Stats that change:", 1, true), v)
  for line in v:gmatch("[^\n]+") do OUT("      " .. line) end
  -- into What-If: a new scenario named after it, with it in, and the page switched
  local st = MB.WhatIfStore()
  local n0 = #st.list
  page.toWhatIfBtn:Click()
  T.Eq(#st.list, n0 + 1); T.Eq(WI.Current(st).name, "Ring of Method")
  local has = false
  for _, l in pairs(WI.Current(st).items) do if l == RING then has = true end end
  T.Ok(has, "the item in it"); T.Eq(MB.current, "whatif")
  MOCK.RunTimers()
  local r = WI.Get(ctx, {}, nil, WI.Current(st).items)
  T.Near(r.score, c.pct, 1e-6, "What-If's score: the same")
  -- something that can't be compared: said
  MB.Select("method")
  page.Show(GetInventoryItemLink("player", 1))
  T.Ok(not page.verdict.visible); T.Ok(plain(page.itemHead.fs:GetText()):find("equipped", 1, true) or plain(page.tooltip.fs:GetText()):find("Equipped", 1, true))
  -- an item not loaded yet: waits
  MOCK.ITEMS[9302] = { "Ring of Later", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_STAMINA_SHORT = 3 } }
  MOCK.cached[9302] = nil
  page.Show("|cff1eff00|Hitem:9302::::::::42|h[Ring of Later]|h|r")
  T.Ok(plain(page.itemHead.fs:GetText()):find("waiting", 1, true))
  MOCK.cached[9302] = true; E.Cache.Invalidate("item"); MOCK.RunTimers()
  T.Ok(page.verdict.visible, "shown once its data came")
  -- assumptions
  local a = plain(page.assume.fs:GetText())
  T.Ok(a:find(string.format("The enemy: level %d", snap.attacker.level), 1, true) and a:find("Averages over many hits", 1, true), a)
  for _, x in ipairs(snap.assumptions) do T.Ok(a:find(x, 1, true), x) end
  -- no character read: nothing made up
  local saved = E.profile
  E.profile, E.evalContext = nil, nil
  MB.Refresh()
  T.Eq(#page.calc.data, 0); T.Ok(not page.verdict.visible)
  E.profile = saved; MB.Refresh()
  T.Ok(#page.calc.data > 0, "back")
  T.Eq(E.errors.count, 0, "no engine errors")
  ChatFrameUtil = nil
end)

-- milestone 9: final validation
local function Dump(v, seen, depth)
  seen, depth = seen or {}, depth or 0
  local t = type(v)
  if t == "number" then return string.format("%.17g", v) end
  if t ~= "table" then return t == "function" and "fn" or tostring(v) end
  if seen[v] then return "<loop>" end
  if depth > 14 then return "<deep>" end
  seen[v] = true
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Dump(v[k], seen, depth + 1) end
  seen[v] = nil
  return "{" .. table.concat(out, ",") .. "}"
end
T.Test("5.5.0 M9: every class and spec, every section: built and refreshed, no errors, no frames made, nothing changed", function()
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local Ev, MI, WI = E.Evaluator, E.ModelInspector, E.WhatIf
  OpenPanel(); ClickTab(MB.tab)
  for _, sec in ipairs(MB.SECTIONS) do MB.Select(sec.key) end   -- (every page made once)
  local RING = { link = "item:1", itemID = 1, name = "Test Ring", loaded = true, equipLoc = "INVTYPE_FINGER", classID = 4, subclassID = 0,
    canUse = true, effects = {}, modeled = {}, stats = { ITEM_MOD_STAMINA_SHORT = 10, ITEM_MOD_STRENGTH_SHORT = 10, ITEM_MOD_AGILITY_SHORT = 10,
      ITEM_MOD_INTELLECT_SHORT = 10, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 10 } }
  local saved, savedCtx = E.profile, E.evalContext
  local n0, specs, worst, worstName = made, 0, 0, ""
  local st = MB.WhatIfStore()
  WI.SetChange(st, nil, "STR", 20); WI.SetChange(st, nil, "STA", 15)
  local nPass1
  for pass = 1, 2 do
  if pass == 2 then nPass1 = made end
  for class, trees in pairs(FOREVER_SPECS) do
    for _, tree in ipairs(trees) do
      local p = MakeClassProfile(E, class, tree)
      local ctx = Ev.Context(p, { targetOffset = 3, maxLevel = 60, mix = 0.25 })
      local before = Dump(ctx)
      E.profile, E.evalContext = p, ctx
      local t0 = os.clock()
      for _, sec in ipairs(MB.SECTIONS) do
        MB.Select(sec.key)
        MOCK.RunTimers()
      end
      local dt = (os.clock() - t0) * 1000
      if dt > worst then worst, worstName = dt, class .. " " .. tree end
      local snap = MB.Snapshot()
      T.Ok(snap.ok, class .. " " .. tree .. ": read")
      T.Ok(#MB.pages.method.calc.data >= 4, class .. " " .. tree .. ": calculations")
      T.Ok(#MB.pages.recommend.table.data == #Ev.WEIGHT_STATS, class .. " " .. tree .. ": every stat ranked")
      T.Ok(#MB.pages.whatif.vs.data > 0, class .. " " .. tree .. ": What-If worked out")
      local v = MI.Verdict(ctx, Ev.Compare(ctx, RING))
      T.Eq(v.status, "ok", class .. " " .. tree .. ": a ring's verdict")
      T.Ok(MB.BreakdownText(v, "x", nil):find("Score:", 1, true))
      T.Eq(Dump(ctx), before, class .. " " .. tree .. ": its context unchanged")
      if pass == 1 then specs = specs + 1 end
    end
  end
  end
  E.profile, E.evalContext = saved, savedCtx
  MB.Refresh()
  T.Ok(made - n0 <= 40, "a few rows more for the specs with more abilities: " .. (made - n0))
  T.Eq(made, nPass1, "and none the second time round: rows are kept and reused")
  T.Eq(E.errors.count, 0, "no engine errors")
  OUT(string.format("    %d specs; all eight sections worked out from scratch in at most %.0f ms (%s), offline", specs, worst, worstName))
end)

T.Test("5.5.0 M9: the whole tab used end to end changes nothing of yours but What-If's own scenarios", function()
  ChatFrameUtil = { InsertLink = function() return false end }
  MOCK.BAGS = { [1] = "|cff0070dd|Hitem:1010::::::::42|h[Blade of Bags]|h|r" }
  local ns = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  local ctx = E.Context()
  local function snapshot()
    local db = {}
    for k, v in pairs(EquipThisDB) do if k ~= "whatif" and k ~= "welcome" then db[#db + 1] = k .. "=" .. Dump(v) end end
    table.sort(db)
    return { Dump(ctx.state), Dump(ctx.base), Dump(ctx.profile), Dump(E.profile), Dump(EquipThisEngineDB), table.concat(db, ";"), tostring(E.Context()) }
  end
  local before = snapshot()
  OpenPanel(); ClickTab(MB.tab)
  -- every section, every part opened
  for _, sec in ipairs(MB.SECTIONS) do
    MB.Select(sec.key)
    for _, part in ipairs(MB.pages[sec.key].parts) do part.SetOpen(true) end
  end
  -- every row's detail opened
  for _, sec in ipairs(MB.SECTIONS) do
    MB.Select(sec.key)
    for _, b in pairs(MB.pages[sec.key]) do
      if type(b) == "table" and b.rows and b.data then for i = 1, #b.data do if b.rows[i] and not b.data[i].onClick then b.rows[i]:Click() end end end
    end
  end
  -- Stat Weights' steps, Recommended's weighing tried (not saved)
  MB.Select("weights"); for _, btn in ipairs(MB.pages.weights.steps and MB.pages.weights.steps.buttons or {}) do btn:Click() end
  MB.Select("recommend"); MB.recommendMix = 0.8; MB.pages.recommend.Refresh(); MB.recommendMix = nil; MB.pages.recommend.Refresh()   -- (tried, then the slider back: not saved)
  -- What-If: stats, equipment, compare, scenarios
  MB.Select("whatif")
  local wp, st = MB.pages.whatif, MB.WhatIfStore()
  for _, r in ipairs(wp.editRows) do r.plus:Click() end
  MOCK.RunTimers()
  wp.bags.rows[1]:Click()
  wp.scActions[2]:Click(); wp.refBtn:Click(); MOCK.RunTimers()
  -- Methodology: an item taken apart and tried in What-If
  MB.Select("method")
  MOCK.ITEMS[9401] = { "Ring of Ends", "INVTYPE_FINGER", 4, 0, 3, 45, nil, { ITEM_MOD_STAMINA_SHORT = 9 } }
  MOCK.cached[9401] = true
  MB.pages.method.Show("|cff1eff00|Hitem:9401::::::::42|h[Ring of Ends]|h|r")
  MB.pages.method.toWhatIfBtn:Click()
  MOCK.RunTimers()
  -- closed and opened again
  CharacterFrame:Hide(); OpenPanel(); ClickTab(MB.tab); MOCK.RunTimers()
  local after = snapshot()
  local what = { "your stats", "your numbers", "your character as read (the context's)", "your character as read", "the engine's saved data (fights, learning)", "Equip This!'s other saved data", "the evaluation context (not rebuilt)" }
  for i = 1, #before do T.Eq(after[i], before[i], what[i]) end
  T.Ok(#st.list >= 3, "What-If's own scenarios kept")
  T.Eq(E.errors.count, 0, "no engine errors")
  MOCK.BAGS, ChatFrameUtil = {}, nil
end)

T.Test("5.6.0: build presets: the set's menu opens the Build Presets window; create, edit, delete, choose; applied when the set goes on", function()
  -- Blizzard's Equipment Manager and menu, as Forever has them (C_EquipmentSet, Menu.ModifyMenu)
  local sets = { [1] = { name = "Tank", worn = false, n = 17 }, [2] = { name = "DPS", worn = true, n = 17 } }
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() local t = {} for id in pairs(sets) do t[#t + 1] = id end table.sort(t) return t end,
    GetEquipmentSetInfo = function(id) local x = sets[id]; if not x then return nil end return x.name, 0, id, x.worn, x.n end,
  }
  local modify = {}
  Menu = { ModifyMenu = function(tag, fn) modify[tag] = fn end }
  local focus
  GetMouseFoci = function() return { focus } end
  local ns = loadEQT()
  local P, PU, B = ns.Presets, ns.PresetsUI, ns.Bridge
  T.Ok(modify.MENU_PAPERDOLL_FRAME, "the set menu is added to")
  local said = {}
  local print0 = ns.Print
  ns.Print = function(m) said[#said + 1] = m end
  -- the set's menu: one entry, naming the set's preset, opening the window for that set
  local function Menu(setID)
    local root = { items = {} }
    local function item(kind, text, a)
      local it = { kind = kind, text = text, a = a }
      function it.SetTooltip(_, f) it.tip = f end
      root.items[#root.items + 1] = it
      return it
    end
    function root.CreateDivider() return item("divider") end
    function root.CreateTitle(_, t) return item("title", t) end
    function root.CreateRadio(_, t, a) return item("radio", t, a) end
    function root.CreateButton(_, t, f) return item("button", t, f) end
    local btn = { setID = setID }
    focus = { GetParent = function() return btn end }   -- (the gear icon, on the set's button)
    modify.MENU_PAPERDOLL_FRAME(nil, root)
    return root
  end
  T.Eq(#Menu(nil).items, 0, "the New Set button (no set): nothing added")
  local m = Menu(1)
  T.Eq(m.items[2].text, "Equip This! build: none")
  m.items[2].a()
  local w = PU.Window()
  T.Ok(w and w:IsShown(), "the window opens")
  T.Eq(PU.Selected(), "", "for a set with none: None selected")
  -- + New preset: the editor, starting from your build as it is; nothing added until Apply
  B.SetBuild("survival"); B.SetTank(true)
  local ed = PU.Edit(true)
  T.Ok(ed:IsShown()); T.Eq(#P.Store().list, 0, "not added before Apply")
  -- your own name, typed and Apply clicked (the box keeps its focus: read from it)
  ed.nameBox:SetText("Tank Shaman")
  T.Ok(PU.ApplyEdit()); T.Ok(not ed:IsShown())
  local tank = P.Find("Tank Shaman")
  T.Ok(tank, "saved under the name typed"); T.Ok(tank.tank and tank.build == "survival")
  T.Eq(PU.Selected(), "Tank Shaman")
  -- refused: a clash, nothing, too long (said in the editor, which stays open)
  PU.Edit(true); ed.nameBox:SetText("Tank Shaman"); T.Ok(not PU.ApplyEdit()); T.Ok(ed.err:GetText():find("already", 1, true))
  ed.nameBox:SetText("   "); T.Ok(not PU.ApplyEdit())
  ed.nameBox:SetText(string.rep("x", P.NAME_LEN + 1)); T.Ok(not PU.ApplyEdit()); T.Ok(ed:IsShown())
  -- a damage preset
  B.SetTank(false); B.SetBuild("damage")
  PU.Edit(true); ed.nameBox:SetText("Damage"); T.Ok(PU.ApplyEdit())
  T.Ok(not P.Find("Damage").tank)
  -- choose for the Tank set (not worn): linked, build unchanged until it's put on
  PU.Select("Tank Shaman"); PU.Choose()
  T.Eq(P.Store().sets[1], "Tank Shaman"); T.Eq(B.Build(), "damage")
  T.Eq(Menu(1).items[2].text, "Equip This! build: Tank Shaman", "the menu names it")
  -- the DPS set (worn): linked to Damage, used at once
  B.SetBuild("balanced")
  Menu(2).items[2].a()
  PU.Select("Damage"); PU.Choose()
  T.Eq(B.Build(), "damage", "linked to the set you're wearing: used now")
  -- the Tank set put on (Equipment Manager's swap): tanking
  sets[1].worn, sets[2].worn = true, false
  MOCK.Fire("EQUIPMENT_SWAP_FINISHED", true, 1); MOCK.Fire("PLAYER_EQUIPMENT_CHANGED"); MOCK.RunTimers()
  T.Eq(B.Build(), "survival"); T.Ok(B.IsTank(), "tanking")
  T.Ok(said[#said]:find("wearing \"Tank\"", 1, true) and said[#said]:find("Tank Shaman", 1, true), said[#said])
  -- edit the preset in use (rename, Balanced): its set follows the name, and it's used again at once
  Menu(1).items[2].a()
  PU.Select("Tank Shaman")
  PU.Edit(false); ed.nameBox:SetText("Bear")
  local d = P.Find("Tank Shaman")
  T.Ok(d, "unchanged until Apply")
  T.Ok(PU.ApplyEdit())
  T.Eq(P.Find("Tank Shaman"), nil); T.Ok(P.Find("Bear")); T.Eq(P.Store().sets[1], "Bear", "the set follows the new name")
  -- a change made afterwards stays (not put back at every equipment change)
  B.SetBuild("balanced")
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED"); MOCK.RunTimers()
  T.Eq(B.Build(), "balanced", "your own change stays while you wear the same set")
  -- the DPS set put on piece by piece (no swap event): applied once it's all on
  sets[1].worn, sets[2].worn = false, false
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED"); MOCK.RunTimers()
  T.Eq(B.Build(), "balanced", "half on: nothing yet")
  sets[2].worn = true
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED"); MOCK.RunTimers()
  T.Eq(B.Build(), "damage"); T.Ok(not B.IsTank())
  -- None for the DPS set: unlinked; putting it on changes nothing
  Menu(2).items[2].a()
  PU.Select(""); PU.Choose()
  T.Eq(P.Store().sets[2], nil)
  B.SetBuild("leveling")
  MOCK.Fire("EQUIPMENT_SWAP_FINISHED", true, 2); MOCK.RunTimers()
  T.Eq(B.Build(), "leveling", "an unlinked set: your build as it was")
  -- on its own (Settings' Manage presets): Use now
  PU.Open(nil)
  PU.Select("Bear"); PU.Choose()
  T.Ok(B.IsTank(), "used now")
  -- Delete: gone, unlinked
  PU.Select("Bear"); PU.Window()  -- (selected)
  P.Delete("Bear")
  T.Eq(P.Find("Bear"), nil); T.Eq(P.Store().sets[1], nil)
  -- a deleted set: its link dropped
  P.Store().sets[1] = "Damage"
  sets[1] = nil
  MOCK.Fire("EQUIPMENT_SETS_CHANGED")
  T.Eq(P.Store().sets[1], nil, "the set's gone: so is its link")
  -- Settings, Your Build: the Presets part (Manage presets...)
  local okW, win = pcall(ns.OpenOptions)
  T.Ok(okW and win, "the settings window: " .. tostring(win))
  local labels = {}
  for _, e in ipairs(okW and win.index or {}) do labels[e.label] = true end
  T.Ok(labels.Presets and labels["Your presets"], "the Presets part's rows")
  -- kept per character
  T.Ok(ns.db.presets[ns.CharKey()] and ns.db.presets[ns.CharKey()].list, "under this character")
  -- no Equipment Manager or menu: nothing breaks
  C_EquipmentSet, Menu, GetMouseFoci = nil, nil, nil
  T.Eq(P.WornSet(), nil); P.Check(); P.Prune()
  local ok = pcall(function() local ns2 = loadEQT(); ns2.Presets.Check() end)
  T.Ok(ok, "without them: no errors")
  ns.Print = print0
end)

-- (put the plain mock back for the files after this)
CreateFrame = baseCreateFrame or CreateFrame
hooksecurefunc = function() end

T.Test("5.7.0: the Overview's build lines: talents and enchants next to other raiders', for you to judge", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local b = { players = 18, tank = false, common = 3, have = 1,
    missing = { { name = "Conviction", rank = 3, maxRank = 3, share = 1 } },
    lower = { { name = "Benediction", rank = 5, mine = 3, maxRank = 5, share = 0.9 } },
    enchants = { { slot = 5, slotName = "Chest", name = "All Stats +3", share = 0.44, same = true },
      { slot = 9, slotName = "Wrist", name = "+9 Strength", share = 0.5, none = true },
      { slot = 15, slotName = "Back", name = "+5 Agility", share = 0.5, mineText = "+3 Agility" } } }
  local t = MB.BuildText(b)
  OUT("    " .. t:gsub("\n", " / "))
  T.Ok(t:find("From 18 raiders of your spec in WoW: Forever's raids", 1, true), "who it's from")
  T.Ok(t:find("you have 1 of the 3", 1, true))
  T.Ok(t:find("Not taken:|r Conviction 3/3", 1, true)); T.Ok(t:find("Fewer ranks:|r Benediction 3/5, most take 5", 1, true))
  T.Ok(t:find("Chest: All Stats +3", 1, true) and t:find("yours too", 1, true))
  T.Ok(t:find("you have none", 1, true)); T.Ok(t:find("yours: +3 Agility", 1, true))
  T.Ok(t:find("For you to judge", 1, true), "changes no number")
  b.tank = true
  T.Ok(MB.BuildText(b):find("who tank", 1, true))
  T.Ok(MB.BuildText({ none = true }):find("nothing to compare", 1, true))
  T.Ok(not MB.BuildText(nil):gsub("|c%x%x%x%x%x%x%x%x", ""):find("%d"), "no data: no number")
end)

T.Test("6.0 M4: DPS: your fights by profile, the model next to them, you next to raiders; Overview: confidence and model health; weights: what a stat helps", function()
  local ns, cf = loadEQT()
  local MB, E = ns.ModelBreakdown, ns.Engine
  OpenPanel(); ClickTab(MB.tab)
  MB.Select("dps")
  local page = MB.pages.dps
  T.Ok(plain(page.gearLine.fs:GetText()):find("^Gear is judged on single target: "), page.gearLine.fs:GetText())
  T.Ok(plain(page.profileText.fs:GetText()):find("No single target fights recorded yet", 1, true), page.profileText.fs:GetText())
  T.Eq(page.profiles.selected, "single")
  -- some fights: the table fills; a row opens on what was seen
  local ctx = E.Context()
  local key = E.Evaluator.RotationKey(E.profile)
  local by = {}
  for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p end
  E.db.learn = true
  for _ = 1, 4 do E.FightRecorder.Add(ctx, key, { Attack = by["auto attack"].dps * 24 }, {}, 30, 1, {}, "high") end
  for _ = 1, 3 do E.FightRecorder.Add(ctx, key, { Attack = by["auto attack"].dps * 20 }, {}, 30, 4, {}, "medium") end
  MB.Refresh()
  T.Ok(plain(page.profileText.fs:GetText()):find("4 fight(s), about 30 s each", 1, true), page.profileText.fs:GetText())
  T.Ok(#page.seenTable.data > 0, "rows")
  local auto
  for _, r in ipairs(page.seenTable.data) do if r.key == "auto attack" then auto = r end end
  T.Ok(auto and plain(auto[3]) ~= "-", "auto attack seen in your fights")
  T.Ok(plain(auto.detail):find("Your fights:", 1, true), auto.detail)
  -- (6.0.2) DPS: its damage a second in your fights, also for auto attacks and procs (no casts)
  -- (6.0.2) Model, Learned, DPS, Dmg/cast: auto attack's damage a second, no damage a cast
  T.Ok(plain(auto[4]):match("^[%d,]+$"), "auto attack's DPS: " .. plain(auto[4]))
  T.Eq(plain(auto[5]), "-", "no damage a cast")
  T.Eq(auto[6], nil, "4 columns after the name")
  T.Ok(plain(auto.detail):find(" a second", 1, true) and plain(auto.detail):find("aren't cast", 1, true), auto.detail)
  local rows = MB.SeenRows({ rows = {
    { name = "Lightning Bolt", model = { share = 0.13 }, seen = { share = 0.12, dps = 31, perMin = 2.4, perCast = 817 } },
    { name = "Windfury Totem", model = { share = 0.05 }, seen = { share = 0.05, dps = 13, summon = true } } } })
  T.Eq(plain(rows[1][4]), "31"); T.Eq(plain(rows[1][5]), "817")
  T.Eq(plain(rows[2][4]), "13"); T.Eq(plain(rows[2][5]), "-", "a totem: no damage a cast")
  T.Ok(plain(rows[2].detail):find("putting it down", 1, true), rows[2].detail)
  page.profiles.buttons[3]:Click()
  T.Eq(MB.profileView, "large")
  T.Ok(plain(page.profileText.fs:GetText()):find("3 fight(s)", 1, true) and plain(page.profileText.fs:GetText()):find("Gear isn't judged on this one", 1, true))
  page.profiles.buttons[1]:Click()
  -- (test16) in packs, one cast can hit several enemies: that's why it reads high
  local d = MB.SeenDetail({ name = "Fire Nova", model = { share = 0.28, basePerCast = 280 }, seen = { share = 0.28, perMin = 3.6, perCast = 1170 } }, "large")
  T.Ok(plain(d):find("several enemies", 1, true) and not plain(d):find("harder on Forever", 1, true), d)
  d = MB.SeenDetail({ name = "Lightning Bolt", model = { share = 0.2, basePerCast = 492 }, seen = { share = 0.2, perMin = 3, perCast = 946 } }, "single")
  T.Ok(plain(d):find("harder on Forever", 1, true), d)
  -- (6.0.1) lower than the model: a DoT spell's reason is its ticks cut short, not armor and dodges
  d = MB.SeenDetail({ name = "Flame Shock", model = { share = 0.15, basePerCast = 578, spell = true, dot = true }, seen = { share = 0.14, perMin = 4.9, perCast = 477 } }, "single")
  T.Ok(plain(d):find("damage over time was cut short", 1, true) and not plain(d):find("armor", 1, true), d)
  d = MB.SeenDetail({ name = "Earth Shock", model = { share = 0.12, basePerCast = 600, spell = true }, seen = { share = 0.12, perMin = 3.5, perCast = 528 } }, "single")
  T.Ok(plain(d):find("missed or was resisted", 1, true) and not plain(d):find("armor", 1, true), d)
  d = MB.SeenDetail({ name = "Stormstrike", model = { share = 0.11, basePerCast = 345 }, seen = { share = 0.1, perMin = 7.4, perCast = 230 } }, "single")
  T.Ok(plain(d):find("armor", 1, true), d)
  local seenRows = 0
  for _, r in ipairs(E.Insights.Abilities(E.Context(), "single").rows) do
    if r.name == "Lightning Bolt" then T.Ok(r.model.spell and not r.model.dot, "Insights marks a spell (no DoT)"); seenRows = seenRows + 1 end
    if r.name == "Stormstrike" then T.Eq(r.model.spell, nil, "a strike isn't a spell"); seenRows = seenRows + 1 end
  end
  T.Eq(seenRows, 2)
  -- you and raiders
  T.Ok(plain(page.vsText.fs:GetText()):find("^Raiders: %d+"), page.vsText.fs:GetText())
  T.Ok(#page.vsTable.data > 0)
  for _, r in ipairs(page.vsTable.data) do T.Ok(not plain(r.detail):lower():find("mistake"), r.detail) end
  -- Overview: how sure, and model health
  MB.Select("overview")
  local o = MB.pages.overview
  T.Ok(plain(o.confidence.fs:GetText()):find("^How sure Equip This! is: %a+"), o.confidence.fs:GetText())
  local whats = {}
  for _, r in ipairs(o.healthTable.data) do whats[plain(r[1])] = plain(r[2]) end
  T.Ok(whats["Character"] and whats["Your fights"] and whats["Warcraft Logs"] and whats["Confidence"], "health rows")
  -- weights: what a stat helps
  MB.Select("weights")
  local w = MB.pages.weights
  T.Ok(plain(w.conf.fs:GetText()):find("How sure", 1, true))
  local helps
  for _, r in ipairs(w.table.data) do if plain(r.detail or ""):find("Helps most:", 1, true) then helps = r end end
  T.Ok(helps, "a stat that helps an ability says which")
  -- the tooltip's confidence line: only what makes it less sure
  local L = ns.Display.DetailLines({ confidence = "medium", confidenceWhy = { "a close call" }, parts = {}, metrics = {} })
  local found
  for _, l in ipairs(L) do if plain(l):find("Confidence: medium (a close call)", 1, true) then found = true end end
  T.Ok(found, table.concat(L, " | "))
  E.db.personal = nil; E.db.rotation = nil
end)

T.Test("6.0 M5: Model Breakdown: where your damage sits among players of your spec, and weapons, items and sets next to raiders'", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local ref = { n = 96, fights = 181, p25 = 459, p50 = 603, p75 = 721, p90 = 847 }
  local t = plain(MB.BenchText({ context = "raid", metric = "dps", ref = ref, enough = true, you = 512, band = "P25 to the median" }))
  T.Ok(t:find("P25 459 / median 603 / P75 721 / P90 847", 1, true) and t:find("Yours: 512 (P25 to the median)", 1, true), t)
  T.Ok(t:find("For context", 1, true), "said to be context only")
  t = plain(MB.BenchText({ context = "small", metric = "dps", ref = ref, enough = true, why = "you're level 42: these players are 60" }))
  T.Ok(t:find("pulls of 2-3 enemies", 1, true) and t:find("isn't placed: you're level 42", 1, true), t)
  T.Ok(plain(MB.BenchText({ context = "raid", ref = { n = 4 }, enough = false })):find("too few for a spread", 1, true))
  T.Eq(MB.BenchText(nil), ""); T.Eq(MB.BenchText({ none = true }), "")
  local b = { players = 96, have = 1, common = 1, missing = {}, lower = {}, enchants = {},
    weapons = { mine = "one-hand", list = { { setup = "two-hand", share = 1, perf = { n = 96, vsMedian = 1 } } } },
    items = { { slot = "back", slotName = "Back", id = 272411, share = 0.46, perf = { n = 44, vsMedian = 1.1 } } },
    sets = { { id = 77, pieces = 3, share = 0.4, mine = 0 } } }
  t = plain(MB.BuildText(b))
  T.Ok(t:find("two-hand (100%)", 1, true) and t:find("Yours: one-hand", 1, true), t)
  T.Ok(t:find("Back: ", 1, true) and t:find("1.10x the spec's median (44 players)", 1, true), t)
  T.Ok(t:find("set 77: 3 pieces", 1, true) and t:find("you wear none", 1, true), t)
  T.Ok(t:find("correlation, not a cause", 1, true), "popularity isn't optimal: said so")
  local v = plain(MB.VsText({ packs = true, profile = "large", players = 30, fights = 40, yourFights = 2, rows = {} }, nil))
  T.Ok(v:find("pulls of 4+ enemies", 1, true) and v:find("level 55-60 dungeons", 1, true), v)
  -- (test22) item names: C_Item.GetItemInfo (Forever has no global GetItemInfo: test21 showed "item N")
  local iid, it = next(MOCK.ITEMS)
  local was = MOCK.cached[iid]
  MOCK.cached[iid] = nil
  T.Eq(MB.ItemName(iid), "item " .. iid, "not cached yet")
  T.Ok((MOCK.requested[iid] or 0) > 0 and MB.waitingItems[iid], "asked for, and waited on")
  MOCK.cached[iid] = true
  T.Eq(MB.ItemName(iid), "[" .. it[1] .. "]", "its name once it's there")
  MOCK.cached[iid] = was
  -- (test23) attacking a fifth of the fight: only the model's number over the whole fight, next to yours
  local pr = { list = { { name = "large", fights = 3, seconds = 33, enemies = 5, seenDps = 254, modelDps = 1249.1, attacking = 0.2, ready = true } } }
  local pt = plain(MB.ProfileText(pr, "large"))
  T.Ok(pt:find("~250 damage a second (over the whole fight", 1, true) and pt:find("auto-attacking ~20% of it", 1, true), pt)
  T.Ok(not pt:find("1,249", 1, true) and not pt:find("1249", 1, true), "the number while attacking isn't shown")
  pr.list[1].attacking = 1
  pt = plain(MB.ProfileText(pr, "large"))
  T.Ok(pt:find("~1,249 damage a second", 1, true) and not pt:find("auto-attacking ~", 1, true), pt)
end)

T.Test("6.0.1 H: Model Breakdown: a tank next to tanks of the spec (damage, swings avoided and blocked), or none, never damage dealers", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local t = plain(MB.BenchText({ tank = true, none = true, profile = "single", context = "raid" }))
  T.Ok(t:find("No tanks of your spec logged", 1, true) and t:find("never used for a tank", 1, true), t)
  t = plain(MB.BenchText({ tank = true, none = true, profile = "large", context = "large" }))
  T.Ok(t:find("left out of the logged dungeon pulls", 1, true), t)
  local b = { tank = true, profile = "single", context = "raid", metric = "dps", enough = true, you = 250, band = "the median to P75",
    ref = { n = 79, fights = 162, p25 = 204, p50 = 249, p75 = 306, p90 = 383 },
    avoid = { n = 75, p25 = 0.27, p50 = 0.33, p75 = 0.41 }, block = { n = 75, p25 = 0.36, p50 = 0.47, p75 = 0.58 },
    sheet = { avoid = 0.31, block = 0.05, attacker = 63 } }
  t = plain(MB.BenchText(b))
  T.Ok(t:find("tanks of your spec on raid bosses: P25 204 / median 249 / P75 306 / P90 383", 1, true), t)
  T.Ok(t:find("Yours: 250 (the median to P75)", 1, true), t)
  T.Ok(t:find("avoided (miss, dodge, parry): median 33% (P25 27% to P75 41%)", 1, true) and t:find("Your sheet: 31% (Inferred, estimated)", 1, true), t)
  T.Ok(t:find("blocked: median 47%", 1, true) and t:find("level 63 attacker", 1, true) and t:find("no threat", 1, true), t)
  -- bears don't block: no blocked line
  b.block = { n = 31, p25 = 0, p50 = 0, p75 = 0 }
  T.Ok(not plain(MB.BenchText(b)):find("blocked", 1, true))
end)

T.Test("6.0.1 F: Model Breakdown says how sure, each on its own; not placed shows your number and why", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local t = plain(MB.DimsText({ rotation = { level = "high" }, damage = { level = "moderate" }, healing = { level = "insufficient", why = "healing read in 0 fight(s)" } },
    { "rotation", "damage", "healing" }))
  T.Eq(t, "How sure: rotation high, damage moderate.", "no healing at all: left out")
  T.Eq(MB.DimsText(nil, { "rotation" }), nil)
  local ref = { n = 96, fights = 181, p25 = 459, p50 = 603, p75 = 721, p90 = 847 }
  t = plain(MB.BenchText({ context = "raid", metric = "dps", ref = ref, enough = true, you = 512, match = "approximate",
    why = "fewer than 3 of your fights were on raid bosses, as theirs are",
    dims = { placement = { level = "low" }, reference = { level = "high" } } }))
  T.Ok(t:find("Yours: 512, not placed: fewer than 3 of your fights were on raid bosses", 1, true) and t:find("out in the world", 1, true), t)
  T.Ok(t:find("How sure: your place among them low, their numbers high.", 1, true), t)
end)

T.Test("6.0.1 G: Model Breakdown: a healer's healing a second next to healers', with the overhealing caveat", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local ref = { n = 67, fights = 135, p25 = 302, p50 = 368, p75 = 425, p90 = 523 }
  local t = plain(MB.BenchText({ context = "raid", metric = "hps", ref = ref, enough = true, you = 400, band = "the median to P75", match = "direct", healNote = true }))
  T.Ok(t:find("Healing a second of players of your spec on raid bosses: P25 302", 1, true) and t:find("Yours: 400 (the median to P75)", 1, true), t)
  T.Ok(t:find("leaves out overhealing (Warcraft Logs)", 1, true) and t:find("/eqt probe heal", 1, true), t)
  T.Ok(not plain(MB.BenchText({ context = "raid", metric = "dps", ref = ref, enough = true })):find("overhealing", 1, true), "not for damage")
end)

T.Test("6.0.1 M5: each number says where it's from: yours (Observed), Warcraft Logs, the model (Inferred), or Unavailable", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local pr = { healer = true, list = { { name = "single", label = "Single target", fights = 4, seconds = 30, seenDps = 300, modelDps = 350, attacking = 1,
    gear = true, dims = { damage = { level = "moderate" } } } } }
  local t = plain(MB.ProfileText(pr, "single"))
  T.Ok(t:find("Observed  In your fights: 300", 1, true), t)
  T.Ok(t:find("Inferred  The model, playing as you did here", 1, true), t)
  T.Ok(t:find("Unavailable  Healing: not read", 1, true), "a healer with no healing read: unavailable, not 0")
  pr.list[1].seenHps = 410
  t = plain(MB.ProfileText(pr, "single"))
  T.Ok(t:find("Observed  Healing: 410", 1, true) and not t:find("Unavailable", 1, true), t)
  pr.healer = nil; pr.list[1].seenHps = nil
  T.Ok(not plain(MB.ProfileText(pr, "single")):find("Healing", 1, true), "not a healer: no healing line")
  local ref = { n = 96, fights = 181, p25 = 459, p50 = 603, p75 = 721 }
  T.Ok(plain(MB.BenchText({ context = "raid", metric = "dps", ref = ref, enough = true })):find("Warcraft Logs  Damage a second of players", 1, true))
  T.Ok(plain(MB.BenchText({ tank = true, none = true, profile = "single" })):find("Unavailable  No tanks", 1, true))
  local sh = plain(MB.BenchText({ tank = true, none = true, notTankClass = true, profile = "single" }))
  T.Ok(sh:find("doesn't list your class as a tank", 1, true) and sh:find("survival (effective health) and threat still count", 1, true), sh)
end)

T.Test("6.0.4: the Overview says when you're hit capped (green): melee 8%, spells 17% vs a raid boss", function()
  local ns = loadEQT()
  local MB = ns.ModelBreakdown
  local function plain(s) return (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  T.Eq(MB.CappedText({ kind = "melee", cap = 8, have = 9, need = 0, over = 1, offset = 3 }) and
    plain(MB.CappedText({ kind = "melee", cap = 8, have = 9, need = 0, over = 1, offset = 3 })),
    "Hit capped: your attacks won't miss raid bosses (8% hit, you have 9%). More hit does nothing: pick other stats.")
  T.Eq(plain(MB.CappedText({ kind = "spell", cap = 17, have = 17, need = 0, over = 0, offset = 3 })),
    "Hit capped: your spells won't miss raid bosses (17% hit, you have 17%). More hit does nothing: pick other stats.")
  T.Eq(plain(MB.CappedText({ kind = "melee", cap = 8, have = 8, need = 0, over = 0, offset = 3, white = 19 })),
    "Hit capped: your special attacks won't miss raid bosses (8% hit, you have 8%). More hit only lowers your auto attacks' misses (dual wielding).")
  T.Eq(plain(MB.CappedText({ kind = "spell", cap = 4, have = 5, need = 0, over = 1, offset = 0 })):match("won't miss (.-) %("), "enemies of your level")
  T.Ok(MB.CappedText({ kind = "spell", cap = 17, have = 3, need = 14, over = 0, offset = 3 }) == nil, "under the cap: no reminder")
  T.Ok(MB.CappedText(nil) == nil, "healers: none")
  T.Ok(MB.CappedText({ kind = "melee", cap = 8, have = 9, need = 0, over = 1, offset = 3 }):find("|cff60ff60", 1, true), "green")
end)
