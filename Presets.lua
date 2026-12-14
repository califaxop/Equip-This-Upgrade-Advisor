-- Build presets (5.5.0): your build (spec, build, weighing, tanking) saved under a name, and linked to
-- sets in Blizzard's Equipment Manager. Putting a linked set on switches Equip This! to its preset, so
-- a tank set is judged for tanking, a healing set for healing.
--
-- Kept per character (sets are): EquipThisDB.presets["Name-Realm"] =
--   { list = { { name, spec, build, survival, tank } }, sets = { [setID] = preset name }, last = setID }
-- `last`: the linked set last applied, so it's applied once when you put it on (a change you make in
-- the settings afterwards stays until you change sets), and not again at every login.
--
-- The set's own menu (the gear icon on a set: "Change Name/Icon") gets Equip This!'s entries through
-- Blizzard's Menu.ModifyMenu on its tag (MENU_PAPERDOLL_FRAME, PaperDollFrame.lua); which set it was
-- opened for is the set button under the mouse (the menu is opened on its gear icon's mouse-down).
local _, ns = ...
local P = {}
ns.Presets = P

local function B() return ns.Bridge end

function P.Store()
  ns.db.presets = type(ns.db.presets) == "table" and ns.db.presets or {}
  local key = ns.CharKey()
  local st = ns.db.presets[key]
  if type(st) ~= "table" then st = {}; ns.db.presets[key] = st end
  st.list = type(st.list) == "table" and st.list or {}
  st.sets = type(st.sets) == "table" and st.sets or {}
  return st
end

function P.Find(name)
  for i, p in ipairs(P.Store().list) do if p.name == name then return p, i end end
  return nil
end

-- your build as it is now
function P.Snapshot(name)
  local c = ns.db.builds and ns.db.builds[B().SpecKey()] or {}
  return { name = name, spec = B().SpecChoice(), build = c.build or "auto", survival = c.survival, tank = c.tank and true or nil }
end

P.NAME_LEN = 24   -- (fits the settings' preset selector)

-- a short name for your build as it is now: what you're judged for
function P.RoleName()
  if B().IsTank() then return "Tanking" end
  local Ev = ns.Engine and ns.Engine.Evaluator
  if Ev and Ev.HEAL_TREES and Ev.HEAL_TREES[B().Tree() or ""] then return "Healing" end
  return "Damage"
end

-- give a preset a new name (its sets follow it). Returns true, or nil and why.
function P.Rename(old, new)
  new = tostring(new or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local p = P.Find(old)
  if not p then return nil, "no such preset" end
  if new == "" then return nil, "a preset needs a name" end
  if #new > P.NAME_LEN then return nil, string.format("names can be %d letters at most", P.NAME_LEN) end
  if new == old then return true end
  if P.Find(new) then return nil, string.format("there's already a preset called \"%s\"", new) end
  p.name = new
  for id, n in pairs(P.Store().sets) do if n == old then P.Store().sets[id] = new end end
  return true
end

-- save (or replace) a preset under a name; returns it
function P.Save(name)
  name = tostring(name or ""):sub(1, P.NAME_LEN)
  local p = P.Snapshot(name)
  local old, i = P.Find(name)
  local list = P.Store().list
  if old then list[i] = p else list[#list + 1] = p end
  return p
end

-- a free name: "Protection, Tanking", "Protection, Tanking 2"...
function P.FreeName(base)
  if not P.Find(base) then return base end
  local n = 2
  while P.Find(base .. " " .. n) do n = n + 1 end
  return base .. " " .. n
end

function P.Delete(name)
  local st = P.Store()
  local _, i = P.Find(name)
  if i then table.remove(st.list, i) end
  for id, n in pairs(st.sets) do if n == name then st.sets[id] = nil end end
end

-- in words: "Restoration, Balanced", "Auto spec, Tanking", "Fury, Your mix (60% survival), tanking"
function P.Describe(p)
  local spec = (p.spec and p.spec ~= "auto") and p.spec or "Auto spec"
  local tank = p.tank or p.spec == "Protection"
  local build
  if p.build == "auto" then build = "Auto"
  elseif p.build == "custom" then build = string.format("Your mix (%d%% survival)", (p.survival or 0) * 100 + 0.5)
  elseif p.build == "survival" and tank then build = "Tanking"
  else
    build = p.build
    for _, b in ipairs(B().BUILDS) do if b[1] == p.build then build = b[2] end end
  end
  return spec .. ", " .. build .. ((p.tank and p.spec ~= "Protection") and ", tanking" or "")
end

-- the sets linked to a preset, by name
function P.SetsOf(name)
  local out = {}
  for id, n in pairs(P.Store().sets) do
    if n == name then out[#out + 1] = P.SetName(id) or ("set " .. id) end
  end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- Equipment Manager
---------------------------------------------------------------------------
local function ES() return type(C_EquipmentSet) == "table" and C_EquipmentSet or nil end

function P.SetName(id)
  local es = ES()
  if not (es and es.GetEquipmentSetInfo) then return nil end
  local ok, name = pcall(es.GetEquipmentSetInfo, id)
  return ok and name or nil
end

function P.Link(setID, name)
  P.Store().sets[setID] = name
  if name and P.WornSet() == setID then P.Apply(setID) end
end

-- the linked set you're wearing (all its items on): the one last put on if several are, else the one
-- with the most items
function P.WornSet()
  local es = ES()
  if not (es and es.GetEquipmentSetIDs and es.GetEquipmentSetInfo) then return nil end
  local st = P.Store()
  local best, most
  for _, id in ipairs(es.GetEquipmentSetIDs() or {}) do
    local ok, _, _, _, worn, numItems = pcall(es.GetEquipmentSetInfo, id)
    if ok and worn and st.sets[id] and P.Find(st.sets[id]) then
      if id == st.last then return id end
      if not most or (numItems or 0) > most then best, most = id, numItems or 0 end
    end
  end
  return best
end

-- make a preset your build
function P.Use(p)
  ns.db.spec = p.spec or "auto"
  ns.db.builds = ns.db.builds or {}
  ns.db.builds[B().SpecKey()] = { build = p.build or "auto", survival = p.survival, tank = p.tank }
  P.Changed()
end

-- switch to a linked set's preset
function P.Apply(setID, quiet)
  local st = P.Store()
  local p = st.sets[setID] and P.Find(st.sets[setID])
  if not p then return false end
  st.last = setID
  P.Use(p)
  if not quiet then
    ns.Print(string.format("wearing \"%s\": comparing gear for %s (preset \"%s\").", P.SetName(setID) or "?", B().ScoringLabel(), p.name))
  end
  return true
end

-- everything that shows your build, brought up to date
function P.Changed()
  B().Sync()
  if ns.Display then pcall(ns.Display.MarkRewards) end
  if ns.RefreshOptions then pcall(ns.RefreshOptions) end
  local MB = ns.ModelBreakdown
  if MB and MB.RefreshSoon then pcall(MB.RefreshSoon) end
end

-- what you're wearing now: a linked set newly on is applied; none on forgets the last one (so it's
-- applied again when you put it back on)
function P.Check()
  local id = P.WornSet()
  local st = P.Store()
  if id then
    if id ~= st.last then P.Apply(id) end
  else
    st.last = nil
  end
end

-- links to sets that no longer exist, or to deleted presets, dropped
function P.Prune()
  local es = ES()
  if not (es and es.GetEquipmentSetIDs) then return end
  local have = {}
  for _, id in ipairs(es.GetEquipmentSetIDs() or {}) do have[id] = true end
  local st = P.Store()
  for id, name in pairs(st.sets) do
    if not have[id] or not P.Find(name) then st.sets[id] = nil end
  end
  if st.last and not st.sets[st.last] then st.last = nil end
end

---------------------------------------------------------------------------
-- The set's own menu
---------------------------------------------------------------------------
-- the set the menu was opened for: the set button under the mouse (its gear icon, or the button)
function P.MenuSetID()
  local f
  if GetMouseFoci then local t = GetMouseFoci(); f = t and t[1] end
  if not f and GetMouseFocus then f = GetMouseFocus() end
  for _ = 1, 4 do
    if type(f) ~= "table" then return nil end
    local id = f.setID
    if type(id) == "number" then return id end
    f = f.GetParent and f:GetParent() or nil
  end
  return nil
end

function P.AddMenuEntries(_, root)
  local setID = P.MenuSetID()
  if not (setID and root) then return end
  local st = P.Store()
  root:CreateDivider()
  root:CreateTitle("Equip This! build")
  root:CreateRadio("None (don't change)", function() return st.sets[setID] == nil end, function() P.Link(setID, nil) end)
  for _, p in ipairs(st.list) do
    local name = p.name
    local r = root:CreateRadio(name, function() return st.sets[setID] == name end, function() P.Link(setID, name) end)
    if r and r.SetTooltip then
      r:SetTooltip(function(tip) tip:SetText(name, 1, 1, 1); tip:AddLine(P.Describe(p), nil, nil, nil, true) end)
    end
  end
  local save = root:CreateButton("Use my current build", function()
    local name = P.SetName(setID) or "Set"
    P.Save(name)
    P.Store().sets[setID] = name
    if P.WornSet() == setID then P.Store().last = setID end
    ns.Print(string.format("\"%s\" now uses %s.", name, P.Describe(P.Find(name))))
    if ns.RefreshOptions then pcall(ns.RefreshOptions) end
  end)
  if save and save.SetTooltip then
    save:SetTooltip(function(tip)
      tip:SetText("Use my current build", 1, 1, 1)
      tip:AddLine("Saves your build as it is now (" .. P.Describe(P.Snapshot()) .. ") as a preset named after this set, and links it: putting this set on switches Equip This! to it.", nil, nil, nil, true)
    end)
  end
end

---------------------------------------------------------------------------
-- Start-up
---------------------------------------------------------------------------
local soon = false
local function CheckSoon()
  if soon then return end
  soon = true
  C_Timer.After(0.5, function() soon = false; P.Check() end)
end

function P.OnEvent(event, a, b)
  if event == "EQUIPMENT_SWAP_FINISHED" then
    if a and b and P.Store().sets[b] then P.Apply(b) else CheckSoon() end
  elseif event == "EQUIPMENT_SETS_CHANGED" then
    P.Prune()
  else
    CheckSoon()
  end
end

function P.Start()
  if P.started then return end
  P.started = true
  if Menu and Menu.ModifyMenu then pcall(Menu.ModifyMenu, "MENU_PAPERDOLL_FRAME", P.AddMenuEntries) end
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "EQUIPMENT_SWAP_FINISHED", "EQUIPMENT_SETS_CHANGED", "PLAYER_EQUIPMENT_CHANGED" }) do pcall(f.RegisterEvent, f, e) end
  f:SetScript("OnEvent", function(_, event, a, b) P.OnEvent(event, a, b) end)
  C_Timer.After(2, function() P.Prune(); P.Check() end)
end
