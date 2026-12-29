-- Start-up, events and slash commands.
local _, ns = ...

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
-- (the engine reads your character itself; these change the settings it gets: level (Auto build,
-- raid at 60) and talents (spec, tanking))
for _, e in ipairs({ "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
local pending = false
local function SyncSoon()
  if pending then return end
  pending = true
  C_Timer.After(1, function() pending = false; ns.Bridge.Sync() end)
end
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ns.name then
    ns.LoadDB()
    pcall(ns.MoveOldName)   -- (6.0.7: settings kept under the first name alone, before surnames; before the settings read them)
    ns.CreateOptions()
  elseif event == "PLAYER_LOGIN" then
    ns.Print("loaded. Type |cffffff00/eqt|r for settings.")
    ns.Bridge.Sync()
    ns.Display.HookTooltips()
    ns.Display.HookRewards()
    ns.Welcome.Start()
    ns.Presets.Start()
    -- sharing: the reminder's link opens the export window
    local FR = ns.Engine and ns.Engine.FightRecorder
    if FR then
      FR.OnRemind = ns.RemindToShare
      if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("SetItemRef", function(_, link)
          if type(link) == "string" and link:find("^addon:EquipThis:records") then ns.ShowReport() end
        end, ns)
      end
      C_Timer.After(30, function() pcall(FR.MaybeRemind) end)   -- (records waiting from before)
      -- while learning: after each fight, how far it's got (counted, or left out and why)
      local WHY = { uptime = "too little auto-attacking", unknown = "enemies couldn't be counted: keep enemy nameplates on" }
      local PACK = { small = "2-3 enemies", large = "4 or more enemies" }
      FR.OnFight = function(f)
        if PACK[f.why] then
          ns.Print(format("that fight (%s) was learned for packs, not for gear: still %d of %d single-target fights.", PACK[f.why], f.fights, f.need))
        elseif f.why then
          ns.Print(format("that fight wasn't counted (%s): still %d of %d fights.", WHY[f.why] or f.why, f.fights, f.need))
        else
          ns.Print(format("learning how you play: %d of %d fights.", f.fights, f.need))
        end
      end
      FR.OnLearned = function(rot)
        ns.Print(format("has learned how you play from your last %d fights: comparisons now follow your own rotation.", math.floor(rot.fights or 0)))
      end
    end
    -- the test build is part of Equip This! now
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EquipThisNext")
    if loaded then ns.Print("Equip This! Next (the test build) is part of Equip This! now: you can remove it from your AddOns folder.") end
  elseif event ~= "ADDON_LOADED" then
    SyncSoon()
  end
end)

local HELP = {
  "/eqt - settings",
  "/eqt item <shift-click an item> - the full working: each slot, each stat's part, effects, confidence",
  "/eqt report - submit your fight logs (if you've ticked \"Help improve Equip This!\")",
  "/eqt bug - the bug report: the form's link and a line to paste into it",
  "/eqt retrain - forget how you play in this spec and learn it again from your next fights (asks first)",
  "/eqt welcome - the welcome window again (how Equip This! learns how you play)",
  "/eqt model - your character as Equip This! sees it: damage parts, rotation, threat, PvP, effective health",
  "/eqt breakdown [section] - Model Breakdown on your character panel (open the panel first); /eqt breakdown probe - how it joined the panel",
}

SLASH_EQUIPTHIS1, SLASH_EQUIPTHIS2 = "/equipthis", "/eqt"
SlashCmdList.EQUIPTHIS = function(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local Diag = ns.Engine and ns.Engine.Diagnostics
  if cmd == "item" then
    if not rest:match("|Hitem:") and not tonumber(rest) then return ns.Print("usage: /eqt item <shift-click an item>") end
    ns.Bridge.Sync()
    if Diag then Diag.Compare(rest) end
  elseif cmd == "report" then
    ns.ShowReport()
  elseif cmd == "bug" then
    ns.ShowBugReport()
  elseif cmd == "retrain" then
    ns.Bridge.Retrain(true)
  elseif cmd == "welcome" then
    ns.Welcome.Open()
  elseif cmd == "model" then
    if Diag then Diag.Model() end
  elseif cmd == "breakdown" then
    ns.ModelBreakdown.Command(rest)
  elseif cmd == "help" then
    for _, h in ipairs(HELP) do ns.Print(h) end
    ns.Print("The engine's checks (also under /eqn, as before):")
    for _, h in ipairs(Diag and Diag.HELP or {}) do ns.Print(h) end
  elseif cmd == "" then
    local ok, e = pcall(ns.OpenOptions)
    if not ok then ns.Print("settings error: " .. tostring(e)) end
  elseif not (Diag and Diag.Run(cmd, rest)) then
    -- (6.0.1: every /eqn command works under /eqt)
    ns.Print("/eqt " .. cmd .. ": no such command. /eqt help lists them.")
  end
end
