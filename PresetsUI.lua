-- The Build Presets window (5.6.0), in Proc This!'s manner: your presets in a list, with + New preset,
-- Edit and Delete beside it, and each preset edited in its own window (Apply saves, Cancel drops).
-- Opened from a set's gear icon in Equipment Manager (then it's for that set: choose its preset), or
-- from Settings, Your Build (Manage presets).
local _, ns = ...
local UI = ns.UI
local P = ns.Presets
local PU = {}
ns.PresetsUI = PU

local LIST_W, LIST_H, ROW_H = 250, 236, 34
local WIN_W, WIN_H = 460, 400
local GREEN = "|cff40d040"

local win, editWin, list, editor
local selected          -- the preset's name selected in the list (or "" for None)
local forSet            -- the set the window was opened for (setID), or nil
local draft, draftOld   -- the preset in the editor (a copy), and its name before (nil: a new one)

local function B() return ns.Bridge end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
-- the rows: None first when it's for a set, then each preset
local function Entries()
  local out = {}
  if forSet then out[1] = { name = "", label = "None (don't change)", desc = "Putting this set on leaves your build as it is." } end
  for _, p in ipairs(P.Store().list) do
    local sets = P.SetsOf(p.name)
    out[#out + 1] = { name = p.name, label = p.name, desc = P.Describe(p) .. (#sets > 0 and ("  - " .. table.concat(sets, ", ")) or "") }
  end
  return out
end

local function Linked() return forSet and (P.Store().sets[forSet] or "") or nil end

local rows = {}
local function PaintRow(row)
  local on = row.name == selected
  row.sel:SetShown(on or row.hover)
  if on or row.hover then row.sel:SetAtlas(on and "Options_List_Active" or "Options_List_Hover") end
end

local function BuildList(p)
  local l = {}
  l.box = CreateFrame("Frame", nil, p, "BackdropTemplate")
  l.box:SetPoint("TOPLEFT", 18, -70); l.box:SetSize(LIST_W, LIST_H)
  if l.box.SetBackdrop then
    l.box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    l.box:SetBackdropColor(0, 0, 0, 0.3); l.box:SetBackdropBorderColor(0.45, 0.45, 0.45, 0.8)
  end
  local scroll = CreateFrame("ScrollFrame", nil, l.box, "ScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -4); scroll:SetPoint("BOTTOMRIGHT", -26, 4)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(LIST_W - 32, 1)
  scroll:SetScrollChild(content)
  l.content = content

  -- the buttons, in a column right of the list
  local X = LIST_W + 34
  l.use = UI.Button(p, "Use for this set", 150, function() PU.Choose() end)
  l.use:SetPoint("TOPLEFT", X, -70)
  l.new = UI.Button(p, "+ New preset", 150, function() PU.Edit(true) end)
  l.new.tip = "A new preset, starting from your build as it is now. It's added when you click Apply."
  l.edit = UI.Button(p, "Edit", 150, function() PU.Edit(false) end)
  l.edit.tip = "Change the selected preset: its name, spec, build, weighing and tanking (or double-click it)."
  l.delete = UI.Button(p, "Delete", 150, function()
    if selected and P.Find(selected) then P.Delete(selected); selected = nil; PU.Refresh() end
  end)
  l.delete.tip = "Delete the selected preset. The sets that used it stop changing your build; your build stays as it is."
  l.new:SetPoint("TOPLEFT", l.use, "BOTTOMLEFT", 0, -16)
  l.edit:SetPoint("TOPLEFT", l.new, "BOTTOMLEFT", 0, -6)
  l.delete:SetPoint("TOPLEFT", l.edit, "BOTTOMLEFT", 0, -6)
  l.info = UI.Note(p, "", WIN_W - 40)
  l.info:SetPoint("TOPLEFT", l.box, "BOTTOMLEFT", 0, -10)

  function l.Refresh()
    local entries = Entries()
    local linked = Linked()
    for i, e in ipairs(entries) do
      local row = rows[i]
      if not row then
        row = CreateFrame("Button", nil, content)
        row:SetSize(LIST_W - 32, ROW_H)
        row.sel = row:CreateTexture(nil, "BACKGROUND"); row.sel:SetAllPoints()
        row.text = UI.Font(row, "GameFontNormal")
        row.text:SetPoint("TOPLEFT", 8, -4); row.text:SetPoint("RIGHT", -6, 0); row.text:SetWordWrap(false)
        row.desc = UI.Font(row, "GameFontHighlightSmall")
        row.desc:SetTextColor(0.65, 0.65, 0.65)
        row.desc:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -2); row.desc:SetPoint("RIGHT", -6, 0); row.desc:SetWordWrap(false)
        row:SetScript("OnEnter", function(self)
          self.hover = true; PaintRow(self)
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(self.label or "", 1, 1, 1)
          GameTooltip:AddLine(self.tipText or "", nil, nil, nil, true); GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hover = false; PaintRow(self); GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self) selected = self.name; PU.Refresh() end)
        row:SetScript("OnDoubleClick", function(self)
          selected = self.name
          if forSet then PU.Choose() elseif self.name ~= "" then PU.Edit(false) end
        end)
        rows[i] = row
      end
      row.name, row.label, row.tipText = e.name, e.label, e.desc
      row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      row.text:SetText(e.label .. ((linked ~= nil and e.name == linked) and (GREEN .. "  (this set)|r") or ""))
      row.text:SetFontObject(e.name == selected and "GameFontHighlight" or "GameFontNormal")
      row.desc:SetText(e.desc)
      PaintRow(row)
      row:Show()
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #entries * ROW_H))
    local p = selected and selected ~= "" and P.Find(selected)
    l.use:SetText(forSet and "Use for this set" or "Use now")
    l.use.tip = forSet and "This set switches Equip This! to the selected preset when you put it on (or double-click it)."
      or "Make the selected preset your build now, whatever you're wearing."
    if forSet then l.use.SetActive(selected ~= nil and (selected == "" or p ~= nil) and selected ~= linked)
    else l.use.SetActive(p and true or false) end
    l.edit.SetActive(p and true or false); l.delete.SetActive(p and true or false)
    if #P.Store().list == 0 then
      l.info:SetText("No presets yet: + New preset starts one from your build as it is now.")
    elseif p then
      local sets = P.SetsOf(p.name)
      l.info:SetText(p.name .. ": " .. P.Describe(p) .. ". " .. (#sets > 0 and ("Used by: " .. table.concat(sets, ", ") .. ".") or "Not used by a set yet."))
    else
      l.info:SetText(forSet and "Pick the preset this set switches Equip This! to, then Use for this set (or double-click it)." or "Select a preset.")
    end
  end
  return l
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Build()
  win = UI.Window("EquipThisPresets", WIN_W, WIN_H, "Build Presets")
  win.head = UI.Note(win, "", WIN_W - 40)
  win.head:SetPoint("TOPLEFT", 20, -34)
  list = BuildList(win)
  local close = UI.Button(win, CLOSE or "Close", 96, function() win:Hide() end)
  close:SetPoint("BOTTOMRIGHT", -16, 14)
  win:HookScript("OnHide", function() if editWin then editWin:Hide() end end)
  win:Hide()
end

function PU.Refresh()
  if not win then return end
  if forSet then
    local name = P.SetName(forSet) or "this set"
    win:SetTitle("Build Presets: " .. name)
    win.head:SetText(string.format("Which build Equip This! switches to when you put \"%s\" on. Now: %s.", name,
      (P.Store().sets[forSet] and ("\"" .. P.Store().sets[forSet] .. "\"")) or "none"))
  else
    win:SetTitle("Build Presets")
    win.head:SetText("Your builds, saved. To make an equipment set switch to one, click the gear icon on the set in Equipment Manager and pick Equip This! build.")
  end
  list.Refresh()
  if ns.RefreshOptions then pcall(ns.RefreshOptions) end
end

-- open: for a set (setID), or on its own; near the frame it was opened from
function PU.Open(setID, from)
  if not win then Build() end
  forSet = setID
  selected = setID and (P.Store().sets[setID] or "") or (P.Store().list[1] and P.Store().list[1].name)
  win:ClearAllPoints()
  local cf = _G.CharacterFrame
  if from and pcall(ns.Suite.Place, win, from) then -- (beside the window it came from)
  elseif setID and cf and cf.IsShown and cf:IsShown() then win:SetPoint("TOPLEFT", cf, "TOPRIGHT", 8, 0)
  else win:SetPoint("CENTER") end
  win:Show(); win:Raise()
  PU.Refresh()
  return win
end

-- (the list's selection: a preset's name, "" for None)
function PU.Select(name) selected = name; PU.Refresh() end
function PU.Selected() return selected end
function PU.Window() return win end
function PU.Editor() return editWin end

-- the selected preset for the set (or, on its own, made your build now)
function PU.Choose()
  if selected == nil then return end
  if forSet then
    P.Link(forSet, selected ~= "" and selected or nil)
    local name = P.SetName(forSet) or "?"
    ns.Print(selected ~= "" and string.format("\"%s\" now switches Equip This! to \"%s\" (%s).", name, selected, P.Describe(P.Find(selected)))
      or string.format("\"%s\" no longer changes your build.", name))
  else
    local p = P.Find(selected)
    if p then P.Use(p); ns.Print(string.format("comparing gear for %s (preset \"%s\").", B().ScoringLabel(), p.name)) end
  end
  PU.Refresh()
end

---------------------------------------------------------------------------
-- The editor
---------------------------------------------------------------------------
local function BuildEditor()
  editWin = UI.Window("EquipThisPresetEditor", 520, 330, "Edit Preset")
  local body = CreateFrame("Frame", nil, editWin)
  body:SetPoint("TOPLEFT", 10, -40); body:SetPoint("BOTTOMRIGHT", -10, 50)
  local R = UI.Rows(body, { width = 500, label = 20, control = 190 })
  local function D(key) return { function() return draft and draft[key] end, function(v) if draft then draft[key] = v end end } end
  local function changed() R.Refresh() end
  editWin.nameBox = R:Edit("Name", 250, { function() return draft and draft.name or "" end, function(v) if draft then draft.name = v end; R.Refresh() end },
    "A name for it", "Up to " .. P.NAME_LEN .. " letters.")
  -- (what's typed goes into the draft as it's typed: a refresh of the rows while typing keeps it)
  editWin.nameBox:HookScript("OnTextChanged", function(self, user) if user and draft then draft.name = self:GetText() end end)
  local specOpts = { { "auto", "Auto: from my talents" } }
  for _, t in ipairs(B().TREES[ns.Class()] or {}) do specOpts[#specOpts + 1] = { t, t } end
  R:Selector("Spec", 250, specOpts, D("spec"), changed, "Auto uses the talent tree you've put the most points in. A healing tree (Holy, Restoration, Discipline) judges gear for healing.")
  local buildOpts = {}
  for _, b in ipairs(B().BUILDS) do buildOpts[#buildOpts + 1] = { b[1], b[2] } end
  R:Selector("Build", 250, buildOpts, D("build"), changed, "What \"better\" means: Auto, Damage, Leveling, Balanced, Survival (Tanking for tanks) or Your mix (the slider below).")
  local function mix()
    if not draft then return 0 end
    if draft.build == "custom" then return draft.survival or 0 end
    for _, b in ipairs(B().BUILDS) do
      if b[1] == draft.build then return (draft.tank or draft.spec == "Protection") and (b[4] or b[3] or 0) or (b[3] or 0) end
    end
    return 0
  end
  local slider = R:Slider("Weighing", 0, 1, 0.05, { mix, function(v) if draft then draft.build = "custom"; draft.survival = v end end },
    function(t) return string.format("%d%% survival", t * 100 + 0.5) end, changed, "Left: more damage (healing, threat); right: more survivability. Moving it makes the build Your mix.", nil, 180)
  local sr = slider.Refresh
  slider.Refresh = function() sr(); slider.SetActive(draft ~= nil and draft.build ~= "auto") end
  R:Check("I tank", { function() return draft and draft.tank and true or false end, function(v) if draft then draft.tank = v or nil end end }, changed,
    "Judge gear for threat and a tank's survivability with this preset (Protection always is).")
  editWin.err = UI.Font(editWin, "GameFontNormalSmall", "")
  editWin.err:SetTextColor(1, 0.35, 0.3)
  editWin.err:SetPoint("BOTTOMLEFT", 22, 20)
  editWin.R = R
  local cancel = UI.Button(editWin, CANCEL or "Cancel", 96, function() editWin:Hide() end)
  cancel.tip = "Close without saving."
  cancel:SetPoint("BOTTOMRIGHT", -16, 14)
  local apply = UI.Button(editWin, "Apply", 96, function() PU.ApplyEdit() end)
  apply.tip = "Save this preset and close."
  apply:SetPoint("RIGHT", cancel, "LEFT", -8, 0)
  editWin:HookScript("OnHide", function() draft, draftOld = nil, nil; editWin.err:SetText("") end)
  editWin:Hide()
end

-- edit the selected preset (a copy), or a new one from your build as it is now
function PU.Edit(new)
  if not editWin then BuildEditor() end
  if new then
    draft, draftOld = P.Snapshot(P.FreeName(P.RoleName())), nil
  else
    local p = selected and P.Find(selected)
    if not p then return end
    draft, draftOld = ns.Copy(p), p.name
  end
  editWin:SetTitle(draftOld and ("Edit Preset: " .. draftOld) or "New Preset")
  editWin.err:SetText("")
  if win and win:IsShown() then pcall(ns.Suite.Place, editWin, win) end
  editWin:Show(); editWin:Raise()
  editWin.R.Refresh()
  return editWin
end

-- Apply: the draft saved (a new one added, an edited one replaced; its sets follow a new name); a
-- preset in use by the set you're wearing is used again at once
function PU.ApplyEdit()
  if not draft then return false end
  -- (what's typed in the box: clicking Apply doesn't take its focus, so it may not be in the draft yet)
  local box = editWin.nameBox
  if box and box.GetText and box:GetText() then draft.name = box:GetText() end
  local name = tostring(draft.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local why
  if name == "" then why = "Give it a name."
  elseif #name > P.NAME_LEN then why = string.format("Names can be %d letters at most.", P.NAME_LEN)
  elseif name ~= draftOld and P.Find(name) then why = string.format("There's already a preset called \"%s\".", name) end
  if why then editWin.err:SetText(why); return false end
  draft.name = name
  local st = P.Store()
  if draftOld then
    local _, i = P.Find(draftOld)
    if i then st.list[i] = draft else st.list[#st.list + 1] = draft end
    for id, n in pairs(st.sets) do if n == draftOld then st.sets[id] = name end end
  else
    st.list[#st.list + 1] = draft
  end
  selected = name
  local worn = P.WornSet()
  if worn and st.sets[worn] == name then P.Apply(worn, true) end
  editWin:Hide()
  PU.Refresh()
  return true
end
