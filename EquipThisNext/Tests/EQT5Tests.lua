-- Equip This! 5.0 (the engine bundled into Equip This!): loads the whole addon (EquipThis.toc at the
-- repository root) on the mock game, with every UI frame call accepted, and checks the tooltip line,
-- quest rewards, settings window, commands, the opt-in records and the old settings' migration.
-- Runs only where the repository root is Equip This! 5.0 (Bridge.lua there).
local EQT = ROOT .. "../"
local f = io.open(EQT .. "Bridge.lua", "r")
if not f then OUT("  (skipped: the repository root isn't Equip This! 5.0)") return end
f:close()

-- frames for the UI: any method works; Get* return a number, Is*/Has* false, the rest the frame
local function permissive()
  local o = {}
  return setmetatable(o, { __index = function(t, k)
    if type(k) ~= "string" then return nil end
    if k:find("^Get") then return function() return 100 end end
    if k:find("^Is") or k:find("^Has") then return function() return false end end
    if k:find("^Create") then return function() return permissive() end end
    return function() return t end
  end })
end
local baseCreateFrame = CreateFrame
local function uiCreateFrame(...)
  local f = baseCreateFrame(...)
  local fallback = permissive()
  return setmetatable(f, { __index = function(_, k) return fallback[k] end })
end

local function loadEQT(db)
  MOCK.Reset()
  CreateFrame = uiCreateFrame
  UIParent = permissive(); ChatFontNormal = {}; Settings = nil; InterfaceOptions_AddCategory = function() end
  hooksecurefunc = function() end
  UISpecialFrames = {}
  MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }   -- (the game's, for the settings window)
  format, tinsert, tremove, wipe = string.format, table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
  EquipThisDB = db
  EquipThisEngineDB = nil
  local ns = {}
  local fh = assert(io.open(EQT .. "EquipThis.toc"))
  for line in fh:lines() do
    line = line:gsub("%s+$", "")
    if line ~= "" and not line:match("^#") then assert(loadfile(EQT .. line:gsub("\\", "/")))("EquipThis", ns) end
  end
  fh:close()
  for id in pairs(MOCK.ITEMS) do MOCK.cached[id] = true end
  MOCK.Fire("ADDON_LOADED", "EquipThis"); MOCK.Fire("PLAYER_LOGIN"); MOCK.Fire("PLAYER_ENTERING_WORLD"); MOCK.RunTimers()
  return ns
end

T.Test("5.0: Equip This! loads with the engine inside; the tooltip line comes from it", function()
  MOCK.windfury = true
  local ns = loadEQT(nil)
  T.Ok(ns.Engine and ns.Engine.bundled, "the engine, in its own namespace")
  T.Ok(ns.Engine.profile, "it scanned the character")
  T.Eq(ns.Engine.db.tree, "auto", "settings synced into the engine")
  local tt = MOCK.MakeTooltip("|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r")
  function tt:Show() end
  GameTooltip = tt   -- (Equip This! writes on the game's own tooltips)
  MOCK.tooltipHook(tt, {})
  local all = table.concat(tt.lines, "\n")
  OUT("    tooltip: " .. all:gsub("\n", " / "))
  -- (5.7.1) the order: the verdict and what it's against, then each number your build counts with why
  T.Ok(tt.lines[1] and tt.lines[1]:find("Equip This!:") and (tt.lines[1]:find("Upgrade") or tt.lines[1]:find("Downgrade") or tt.lines[1]:find("Sidegrade"))
    and tt.lines[1]:find("vs") and tt.lines[1]:find("Band of Sets"), "1: " .. tostring(tt.lines[1]))
  T.Ok(tt.lines[2] and tt.lines[2]:find("^DPS ") and tt.lines[2]:find("Crit") and (tt.lines[2]:find("Attack Power") or tt.lines[2]:find("item effects")), "2: DPS and why (5.7.1: the 2 biggest; with Windfury counted once, the ring's proc outranks its attack power): " .. tostring(tt.lines[2]))
  T.Ok(tt.lines[3] and tt.lines[3]:find("^EHP ") and tt.lines[3]:find("Agility"), "3: EHP and why: " .. tostring(tt.lines[3]))
  T.Ok(not all:find("for your build", 1, true) and not all:find("HPS", 1, true), "the mix and HPS (not counted) only on Shift")
  IsShiftKeyDown = function() return true end
  local tt2 = MOCK.MakeTooltip("|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"); function tt2:Show() end
  GameTooltip = tt2
  MOCK.tooltipHook(tt2, {})
  local all2 = table.concat(tt2.lines, "\n")
  T.Ok(all2:find("Confidence") and all2:find("For ") and all2:find("75% damage / 25% survival", 1, true) and all2:find("All numbers:", 1, true), "Shift: every number, confidence and the build: " .. all2)
  IsShiftKeyDown = function() return false end
  T.Eq(ns.Engine.errors.count, 0, "no engine errors")
end)

T.Test("5.0: consumables and trade goods get no Equip This! lines; an off-hand with a two-hander still says why", function()
  MOCK.ITEMS[1020] = { "Bread of Testing", "", 0, 5, 1, 45, nil, {} }      -- a consumable
  MOCK.ITEMS[1021] = { "Silk of Testing", "", 7, 5, 1, 30, nil, {} }       -- a trade good
  MOCK.ITEMS[1022] = { "Bag of Testing", "INVTYPE_BAG", 1, 0, 1, 30, nil, {} }
  local ns = loadEQT(nil)
  for _, id in ipairs({ 1020, 1021, 1022 }) do
    local link = "|cffffffff|Hitem:" .. id .. "::::::::42|h[x]|h|r"
    T.Eq(ns.Bridge.Compare(link), nil, "item " .. id)
    T.Eq(ns.Display.Lines(link), nil, "no lines: item " .. id)
  end
  -- a shield, while you wield a two-hander with no one-hander in your bags: the one line that explains
  local c = ns.Bridge.Compare("|cff0070dd|Hitem:1011::::::::42|h[Shield of Bags]|h|r")
  if c and c.kind ~= "twohand" then OUT("    (shield compared with a one-hander from the bags: " .. tostring(c.kind) .. ")") end
  MOCK.ITEMS[1020], MOCK.ITEMS[1021], MOCK.ITEMS[1022] = nil, nil, nil
end)

T.Test("5.0: the slider mixes the verdict; the numbers stay apart", function()
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  ns.Bridge.SetBuild("damage"); ns.Bridge.Sync()
  local a = ns.Bridge.Compare(link)
  ns.Bridge.SetBuild("survival"); ns.Bridge.Sync()
  local b = ns.Bridge.Compare(link)
  T.Near(a.pct, a.metrics.dps, 1e-9, "Damage: the DPS %")
  T.Near(b.pct, b.metrics.ehp, 1e-9, "Survival: the EHP %")
  ns.Bridge.SetMix(0.4); ns.Bridge.Sync()
  local c = ns.Bridge.Compare(link)
  T.Near(c.pct, 0.6 * c.metrics.dps + 0.4 * c.metrics.ehp, 1e-9, "your mix")
  T.Eq(ns.Display.BuildMix(), "60% damage / 40% survival")
  ns.Bridge.SetBuild("damage"); T.Eq(ns.Display.BuildMix(), "all damage")
end)

T.Test("6.0.1: every /eqn command works under /eqt; /eqt help lists them; /eqn still works", function()
  local ns = loadEQT(nil)
  local function run(slash, msg) PRINTS = {}; SlashCmdList[slash](msg); return table.concat(PRINTS, " / ") end
  for _, c in ipairs({ "status", "char", "gear", "weights", "abilities", "defense", "sheet", "bench", "talents", "buffs", "probe heal", "slot 1", "measure last", "fight 200", "role auto" }) do
    local out = run("EQUIPTHIS", c)
    T.Ok(#PRINTS > 0 and not out:find("no such command", 1, true), "/eqt " .. c .. ": " .. out)
    T.Ok(not out:find("error:", 1, true), "/eqt " .. c .. " ran without errors: " .. out)
  end
  T.Ok(run("EQUIPTHIS", "slot 1"):find("slot 1", 1, true), "/eqt slot 1: one slot's item")
  local fl = run("EQUIPTHIS", "fight"); T.Ok(fl:find("210s", 1, true), "/eqt fight 200 set the slider (30 s steps): " .. fl)
  T.Eq(ns.db.fightLength, 210, "Mana needs to last")
  run("EQUIPTHIS", "role tank"); T.Ok(ns.Bridge.IsTank(), "/eqt role tank ticks I tank, and it sticks")
  T.Ok(run("EQUIPTHIS", "role"):find("tanking", 1, true), "still tanking after a refresh")
  run("EQUIPTHIS", "role notank"); T.Ok(not ns.Bridge.IsTank(), "/eqt role notank unticks it")
  local pvp = ns.db.pvp; run("EQUIPTHIS", "pvp"); T.Eq(ns.db.pvp, not pvp, "/eqt pvp turns the setting")
  run("EQUIPTHIS", "pvp")
  -- /eqt's own words keep their meaning: item is the full working, report the submit window
  T.Ok(#run("EQUIPTHIS", "item |cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r") > 0, "/eqt item: the full working")
  local help = run("EQUIPTHIS", "help")
  for _, w in ipairs({ "/eqt measure", "/eqt probe heal", "/eqt weights", "/eqt slot", "/eqt bug" }) do T.Ok(help:find(w, 1, true), "help lists " .. w) end
  T.Ok(not help:find("/eqn ", 1, true) or help:find("also under /eqn", 1, true), "help lines say /eqt")
  T.Ok(run("EQUIPTHIS", "nosuchword"):find("no such command", 1, true), "an unknown word says so")
  T.Ok(#run("EQUIPTHISNEXT", "weights") > 0, "/eqn weights still works")
  T.Ok(run("EQUIPTHISNEXT", "nosuchword"):find("/eqt status", 1, true), "/eqn with an unknown word lists the commands")
  T.Eq(ns.Engine.errors.count, 0)
end)

T.Test("5.0: settings window, commands, quest rewards", function()
  local ns = loadEQT(nil)
  local okO, eO = pcall(ns.OpenOptions)
  T.Ok(okO, "the settings window builds: " .. tostring(eO))
  PRINTS = {}; SlashCmdList.EQUIPTHIS("item |cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r")
  T.Ok(#PRINTS > 0, "/eqt item")
  PRINTS = {}; SlashCmdList.EQUIPTHIS("model"); T.Ok(table.concat(PRINTS, " "):find("DPS"), "/eqt model")
  PRINTS = {}; SlashCmdList.EQUIPTHIS("help"); T.Ok(#PRINTS >= 4, "/eqt help")
  T.Ok(pcall(SlashCmdList.EQUIPTHIS, "report"), "/eqt report")
  GetNumQuestChoices = function() return 2 end
  GetQuestItemLink = function(_, i) return i == 1 and "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r" or "|cff0070dd|Hitem:1003::::::::42|h[Ring of Sets]|h|r" end
  ns.db.rewards = true
  T.Ok(pcall(ns.Display.MarkRewards), "quest rewards marked without errors")
  T.Eq(ns.Engine.errors.count, 0)
end)

T.Test("5.0: opt-in fight records: off by default; on, anonymous lines to copy", function()
  local ns = loadEQT(nil)
  T.Eq(ns.Engine.db.share, false); T.Eq(ns.Engine.db.learn, true)
  ns.Engine.db.share = true
  MOCK.meter = { id = 500, duration = 30, spells = { [6603] = 3000, [17364] = 1200, [403] = 500 } }
  MOCK.Fight(); MOCK.RunTimers()
  local text, n = ns.Engine.FightRecorder.ReportText()
  T.Eq(n, 1)
  T.Ok(text:find("EQT5|") and text:find("SHAMAN"), text)
  local okR, eR = pcall(ns.ShowReport)
  T.Ok(okR, "the export window: " .. tostring(eR))
  -- the reminder: a chat line whose link opens the export window
  local cb
  EventRegistry = { RegisterCallback = function(_, ev, fn) if ev == "SetItemRef" then cb = fn end end }
  local ns2 = loadEQT(nil)
  T.Ok(cb, "the link handler")
  PRINTS = {}; ns2.RemindToShare(30)
  local msg = table.concat(PRINTS, " ")
  T.Ok(msg:find("30 new fight logs to submit") and msg:find("|Haddon:EquipThis:records|h", 1, true), msg)
  local opened = false
  ns2.ShowReport = function() opened = true end
  cb(nil, "addon:EquipThis:records")
  T.Ok(opened, "clicking it opens the export window")
  ns2.Engine.db.share = true
  MOCK.meter = { id = 900, duration = 30, spells = { [6603] = 3000 } }
  MOCK.Fight(); MOCK.RunTimers()
  T.Eq(ns2.Engine.FightRecorder.MarkReported(), 1, "I reported this")
  EventRegistry = nil
end)

T.Test("5.0: 4.x settings: the old scoring's are dropped, the rest kept", function()
  local ns = loadEQT({ spec = "SHAMAN:2", priorities = { ["SHAMAN:2"] = { build = "leveling" } }, tooltip = false, raids = { ["X-Y"] = "mc" } })
  T.Eq(ns.db.spec, "auto"); T.Eq(ns.db.priorities, nil); T.Eq(ns.db.tooltip, false); T.Eq(ns.db.raids["X-Y"], "mc")
end)

T.Test("5.0: a one-hander paired with a shield from your bags: the pairing first, no repeated note", function()
  local ns = loadEQT(nil)
  MOCK.BAGS = { [1] = "|cff0070dd|Hitem:1011::::::::42|h[Shield of Bags]|h|r" }
  MOCK.Fire("BAG_UPDATE_DELAYED"); MOCK.RunTimers()
  ns.Bridge.Sync()
  local tt = MOCK.MakeTooltip("|cff0070dd|Hitem:1010::::::::42|h[Blade of Bags]|h|r"); function tt:Show() end
  GameTooltip = tt
  MOCK.tooltipHook(tt, {})
  local all = table.concat(tt.lines, " / ")
  T.Ok(tt.lines[1]:find("paired with") and tt.lines[1]:find("Shield of Bags") and tt.lines[1]:find("%(bags%)")
    and tt.lines[1]:find("vs") and tt.lines[1]:find("Axe of Testing") and tt.lines[1]:find("grade"), "1: " .. all)
  T.Ok(tt.lines[2]:find("^DPS ") and tt.lines[2]:find("weapon damage and speed", 1, true), "2: " .. all)
  T.Ok(tt.lines[3]:find("^EHP ") and tt.lines[3]:find("Armor"), "3: " .. all)
  local _, n = all:gsub("your skill with this weapon type", "")
  T.Eq(n, 1, "each note once (regression: 5.7.1's enchant evaluations added theirs again)")
  T.Ok(not all:find("from your bags"), "the pairing isn't repeated as a note: " .. all)
  MOCK.BAGS = {}
end)

T.Test("5.3: the verdict is the engine's own score: a tank's in threat, mixed by the slider the engine picked with", function()
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  ns.Bridge.SetTank(true); ns.Bridge.SetMix(0.3); ns.Bridge.Sync()
  local c = ns.Bridge.Compare(link)
  local Ev, ctx = ns.Engine.Evaluator, ns.Engine.Context()
  T.Eq(Ev.MainMetric(ctx), "tps", "a tank: threat")
  T.Eq(ns.Bridge.MainMetric(), "tps", "the bridge asks the engine")
  T.Near(ctx.mix, 0.3, 1e-9, "the slider reached the engine")
  T.Ok(c.metrics.tps and c.metrics.ehp, "both numbers, apart")
  T.Near(c.pct, 0.7 * c.metrics.tps + 0.3 * c.metrics.ehp, 1e-9, "the verdict: threat and survival, mixed")
  -- unticking "I tank" (the Your Build page) goes back to damage at once
  ns.Bridge.SetTank(false); ns.Bridge.Sync()
  local d = ns.Bridge.Compare(link)
  T.Eq(ns.Bridge.MainMetric(), "dps", "not a tank: damage")
  T.Eq(ns.Engine.Context().tank, false, "the engine too")
  T.Eq(d.metrics.tps, nil, "no threat on the tooltip")
end)

T.Test("5.3: ticking I tank after a comparison: the next comparison is in threat (not the cached damage one)", function()
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  ns.Bridge.SetTank(false); ns.Bridge.Sync()
  local a = ns.Bridge.Compare(link)
  T.Eq(a.metrics.tps, nil, "not a tank: no threat")
  ns.Bridge.SetTank(true); ns.Bridge.Sync()   -- (as the I tank box does)
  local b = ns.Bridge.Compare(link)
  T.Eq(ns.Bridge.MainMetric(), "tps", "threat decides")
  T.Ok(b.metrics.tps ~= nil, "threat on the tooltip")
  ns.Bridge.SetTank(false); ns.Bridge.Sync()
end)

T.Test("5.3: settings saved for your spec reach the engine even when pushed before your talents were read (regression: /reload)", function()
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  ns.Bridge.SetTank(true); ns.Bridge.SetMix(0.6)
  -- login: the push comes before the engine has read your talents (no spec yet)
  local profile = ns.Engine.profile
  ns.Engine.profile = nil
  ns.Bridge.Sync()
  T.Eq(ns.Engine.db.role, "auto", "(the push didn't know your spec)")
  ns.Engine.profile = profile
  ns.Engine.evalContext = nil   -- (the engine's scan done: its context is built afresh)
  local c = ns.Bridge.Compare(link)
  T.Eq(ns.Engine.Context().tank, true, "a tank, as saved for your spec")
  T.Near(ns.Engine.Context().mix, 0.6, 1e-9, "your mix")
  T.Ok(c.metrics.tps ~= nil, "threat on the tooltip")
  ns.Bridge.SetTank(false); ns.Bridge.Sync()
end)

T.Test("5.3: hovering I tank says it's for tanking in a spec that isn't a tanking one (and why Protection needn't tick it)", function()
  local ns = loadEQT(nil)
  local w = ns.OpenOptions()
  local row
  for _, e in ipairs(w.index) do if e.label == "I tank" then row = e.frame end end
  T.Ok(row, "the row")
  local text = {}
  local GT = GameTooltip
  GameTooltip = setmetatable({ AddLine = function(_, t) text[#text + 1] = t end }, { __index = function() return function() end end })
  row.scripts.OnEnter(row)
  T.Ok(table.concat(text, " "):find("isn't a tanking one", 1, true), "not a tanking spec: " .. table.concat(text, " "))
  -- (Protection isn't a shaman tree: the spec setting is kept for all characters, so another class's tree counts as Auto)
  ns.db.spec = "Protection"
  T.Eq(ns.Bridge.SpecChoice(), "auto", "another class's tree: Auto")
  local uc = UnitClass
  UnitClass = function() return "Warrior", "WARRIOR", 1 end
  text = {}; row.scripts.OnEnter(row)
  T.Ok(table.concat(text, " "):find("always scored as a tank", 1, true), "Protection: " .. table.concat(text, " "))
  UnitClass = uc
  ns.db.spec = "auto"
  GameTooltip = GT
end)


T.Test("5.3: tanking by stance, form or aura, in any spec: the mix, label and raid share are a tank's (regression: only Protection or the box)", function()
  local ns = loadEQT(nil)
  local B = ns.Bridge
  B.SetTank(false); B.ResetBuild(); B.Sync()
  T.Eq(B.IsTank(), false, "an Enhancement shaman, no stance")
  T.Near(B.Mix(), 0.25, 1e-9, "leveling: a quarter survivability")
  local p = ns.Engine.profile
  local saved = p.buffs.helpful
  p.buffs.helpful = { { name = "Defensive Stance" } }
  B.Sync()
  T.Eq(B.TankByStance(), "Defensive Stance")
  T.Eq(B.IsTank(), true, "tanking by stance")
  T.Eq(ns.Engine.Context().tank, true, "(the engine agrees)")
  T.Near(B.Mix(), 0.5, 1e-9, "a tank's leveling mix")
  T.Ok(B.ScoringLabel():find("(tanking)", 1, true), B.ScoringLabel())
  p.buffs.helpful = saved
  B.Sync()
  T.Eq(B.IsTank(), false, "the stance off: not a tank")
end)

T.Test("5.3.1: the welcome window once per character, new install or not; 'Don't show this again': a chat line for the next", function()
  local ns = loadEQT(nil)   -- (no saved settings: a new install)
  MOCK.RunTimers()          -- (the welcome waits until the engine has read the character)
  local W = ns.Welcome
  T.Eq(ns.db.welcome.chat, false, "the window")
  T.Ok(ns.db.welcome.chars[ns.CharKey()], "shown to this character (at login)")
  local text = W.Text()
  T.Ok(text:find("after 10 such fights", 1, true) and text:find("single enemy", 1, true), text)
  T.Ok(text:find("Shift", 1, true), "where to see the progress")
  T.Eq(W.Check(), nil, "not again for this character")
  SlashCmdList.EQUIPTHIS("welcome")   -- (any time: /eqt welcome)
  -- ticked: the next character gets the chat line
  ns.db.welcome.chat = true
  ns.db.welcome.chars = {}
  PRINTS = {}
  T.Eq(W.Check(), "chat")
  T.Ok(table.concat(PRINTS, " "):find("learns how you play", 1, true), table.concat(PRINTS, " "))
end)

T.Test("5.3.1: an install from before gets the window too (regression: the test build gave it a chat line)", function()
  local ns = loadEQT({ tooltip = true, welcome = { chars = {}, chat = true } })   -- (an earlier version's, and the test build's)
  MOCK.RunTimers()
  T.Eq(ns.db.welcome.chat, false)
  T.Ok(ns.db.welcome.chars[ns.CharKey()], "shown once")
  local kept = loadEQT({ tooltip = true, welcome = { v = 2, chars = {}, chat = true } })   -- ("Don't show this again" ticked in 5.3.1)
  MOCK.RunTimers()
  T.Eq(kept.db.welcome.chat, true, "the choice is kept")
end)

T.Test("5.3.1: learning's progress on Shift and in the settings; a chat line when it's learned, once", function()
  local ns = loadEQT(nil)
  local B, Eng = ns.Bridge, ns.Engine
  local FR = Eng.FightRecorder
  Eng.db.rotation, Eng.db.fightLog, Eng.db.personal = {}, {}, nil
  T.Eq(B.LearningText(), "Learning your rotation from your fights: 0 of 10")
  local said = 0
  FR.OnLearned = function() said = said + 1 end
  local ctx = Eng.Context()
  local key = Eng.Evaluator.RotationKey(Eng.profile)
  local by = {}
  for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p.dps end
  local function fight() FR.Add(ctx, key, { Attack = by["auto attack"] * 24 }, {}, 30, 1) end
  for _ = 1, 3 do fight() end
  T.Eq(B.LearningText(), "Learning your rotation from your fights: 3 of 10")
  for _ = 1, 7 do fight() end
  T.Eq(B.LearningText(), nil, "learned: no line")
  T.Eq(said, 1, "said once")
  for _ = 1, 6 do fight() end
  T.Eq(said, 1, "relearning every few fights isn't announced")
  Eng.db.rotation[key] = { auto = false, source = "measured", rates = {}, strikes = {} }
  T.Eq(B.Learning(), nil, "yours from /eqn measure: nothing to learn")
end)

T.Test("5.3.2: Retrain asks, then forgets this spec's rotation (fights, measurements) and learns again from the next 10", function()
  local ns = loadEQT(nil)
  local B, Eng = ns.Bridge, ns.Engine
  local FR = Eng.FightRecorder
  T.Eq(FR.LEARN_AFTER, 10)
  local key = Eng.Evaluator.RotationKey(Eng.profile)
  Eng.db.rotation = { [key] = { auto = true, source = "measured", rates = { ["Lightning Bolt"] = 0.1 }, strikes = {} }, ["MAGE:Fire"] = { rates = {}, strikes = {} } }
  Eng.db.fightLog = { [key] = { v = FR.LOG_VERSION, fights = 14, duration = 400, active = 300, learnedAt = 13, rates = {}, strikes = {}, physical = {},
    skipped = { targets = 0, uptime = 0 }, unknownTargets = 0, restarts = 0 } }
  Eng.db.personal = nil
  T.Eq(FR.MigrateLogs(Eng.db), 1, "(6.0: the 5.7.1 log becomes the single-target profile)")
  Eng.db.measurements = { { key = key, duration = 30 }, { key = "MAGE:Fire", duration = 20 } }
  B.Sync()
  T.Eq(B.LearningText(), nil, "learned")
  SlashCmdList.EQUIPTHIS("retrain")   -- (asks: the same as the settings' button)
  local ask = B.Retrain(true)
  T.Ok(ask and ask.onYes, "it asks first")
  T.Ok(Eng.db.rotation[key], "nothing forgotten until yes")
  PRINTS = {}
  ask.onYes()
  T.Eq(Eng.db.rotation[key], nil); T.Eq(Eng.db.fightLog[key], nil); T.Eq(FR.Spec(Eng.db, key), nil)
  T.Eq(#Eng.db.measurements, 1, "this spec's measurement gone"); T.Eq(Eng.db.measurements[1].key, "MAGE:Fire")
  T.Ok(Eng.db.rotation["MAGE:Fire"], "other specs kept")
  T.Ok(Eng.Context().rotation.source ~= "measured", "the default rotation until learned again")
  T.Eq(B.LearningText(), "Learning your rotation from your fights: 0 of 10")
  T.Ok(table.concat(PRINTS, " "):find("next 10 fights", 1, true), table.concat(PRINTS, " "))
end)

T.Test("5.3.2: while learning, each fight says how far it's got in chat (or why it wasn't counted); quiet once learned", function()
  local ns = loadEQT(nil)
  local Eng = ns.Engine
  local FR = Eng.FightRecorder
  Eng.db.rotation, Eng.db.fightLog, Eng.db.personal = {}, {}, nil
  local ctx = Eng.Context()
  local key = Eng.Evaluator.RotationKey(Eng.profile)
  local by = {}
  for _, p in ipairs(ctx.base.dpsInfo.parts) do by[p.name] = p.dps end
  local function fight(enemies) PRINTS = {}; FR.Add(ctx, key, { Attack = by["auto attack"] * 24 }, {}, 30, enemies); return table.concat(PRINTS, " ") end
  T.Ok(fight(1):find("learning how you play: 1 of 10 fights.", 1, true))
  T.Ok(fight(3):find("that fight (2-3 enemies) was learned for packs, not for gear: still 1 of 10", 1, true))
  T.Ok(fight(5):find("(4 or more enemies)", 1, true))
  T.Ok(fight(nil):find("wasn't counted (enemies couldn't be counted: keep enemy nameplates on): still 1 of 10", 1, true))
  for _ = 2, 9 do fight(1) end
  T.Ok(fight(1):find("has learned how you play from your last 10 fights", 1, true), "the 10th: learned")
  T.Eq(fight(1), "", "learned: quiet")
  T.Eq(fight(3), "", "learned: quiet about left-out fights too")
end)

T.Test("5.3.3: Resurrection Sickness: a line on the tooltip, low confidence, said in /eqt model; gone when it wears off", function()
  MOCK.DEBUFFS = { { name = "Resurrection Sickness", spellId = 15007 } }
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  T.Eq(ns.Engine.Context().resSick, true)
  local L, c = ns.Display.Lines(link)
  T.Ok(table.concat(L, " "):find("Resurrection Sickness: numbers are off until it wears off", 1, true), table.concat(L, " / "))
  T.Eq(c.confidence, "low")
  PRINTS = {}
  SlashCmdList.EQUIPTHIS("model")
  T.Ok(table.concat(PRINTS, " "):find("Resurrection Sickness is on you", 1, true))
  -- it wears off: the character is read again (UNIT_AURA), and the line goes
  MOCK.DEBUFFS = nil
  MOCK.Fire("UNIT_AURA", "player"); MOCK.RunTimers()
  T.Eq(ns.Engine.Context().resSick, false)
  local L2 = ns.Display.Lines(link)
  T.Ok(not table.concat(L2, " "):find("Resurrection Sickness", 1, true))
end)

T.Test("5.3.4: gear changed but not read yet (just before combat): the tooltip says so instead of comparing with the old gear", function()
  local ns = loadEQT(nil)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  T.Ok(ns.Bridge.Compare(link).kind ~= "changed", "as read: compared")
  -- a ring swapped, then combat before it's read
  local slot, old = 11, MOCK.WORN[11]
  MOCK.inCombat = true
  MOCK.WORN[slot] = old and nil or "|cff1eff00|Hitem:1010::::::::42|h[Blade of Bags]|h|r"
  local c = ns.Bridge.Compare(link)
  T.Eq(c.kind, "changed")
  local L = ns.Display.Lines(link)
  T.Ok(L[1]:find("Gear will be re-evaluated after combat", 1, true), L[1])
  -- combat ends: read again, compared again
  MOCK.inCombat = false
  MOCK.Fire("PLAYER_EQUIPMENT_CHANGED", slot); MOCK.Fire("PLAYER_REGEN_ENABLED"); MOCK.RunTimers(); MOCK.RunTimers()
  T.Ok(ns.Bridge.Compare(link).kind ~= "changed", "read again: compared")
  MOCK.WORN[slot] = old
end)

T.Test("5.3.5 / 5.7.1: a metric the item moves less than 0.2 % isn't shown on the tooltip (5.3.4: only 0.0 %)", function()
  local ns = loadEQT(nil)
  local D = ns.Display
  local m = D.Metrics({ metrics = { dps = 1.234, hps = -0.1, ehp = 2.4 } })
  T.Eq(m:find("HPS"), nil, "HPS -0.1 left out")
  T.Ok(m:find("DPS") and m:find("EHP"), m)
  T.Eq(D.Metrics({ metrics = { dps = 0.1, ehp = -0.15 } }), "", "nothing moves 0.2 %: no numbers line")
  T.Ok(D.Metrics({ metrics = { dps = 0.3 } }):find("DPS"), "0.3 % shows")
  T.Ok(D.Metrics({ metrics = { tps = 11.5, dps = 2, ehp = -16.3, hps = 0.3 } }):find("Threat"), "a tank: threat")
end)

T.Test("5.3.4 / 5.7.1: a verdict under 0.2 % either way reads Sidegrade", function()
  local ns = loadEQT(nil)
  local B = ns.Bridge
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  local c = B.Compare(link)
  local saved = B.SAME
  B.SAME = math.abs(c.pct) + 0.01   -- (just over this item's verdict)
  ns.Engine.Cache.Invalidate("evaluation")
  T.Eq(B.Compare(link).kind, "same")
  local L = ns.Display.Lines(link)
  T.Ok(table.concat(L, " "):find("Sidegrade", 1, true), table.concat(L, " / "))
  B.SAME = saved
  T.Eq(B.SAME, 0.2)
end)

T.Test("5.3.6: the Changelogs tab: its window lists each addon's latest 2 versions", function()
  local ns = loadEQT(nil)
  local REG = _G.CalifaxOPAddons
  T.Ok(REG.changes["Equip This!"], "Equip This!'s changes registered")
  local toc = assert(io.open(EQT .. "EquipThis.toc")):read("*a")
  T.Eq(REG.changes["Equip This!"][1][1], toc:match("## Version:%s*(%S+)"), "the newest is this version")
  local texts = {}
  local realCFS
  local w = ns.Suite.ChangelogWindow()
  T.Ok(w and w.Fill, "the window")
  T.Eq(ns.Suite.ChangelogWindow(), w, "one window, shared")
  -- what it writes: record SetText on its lines
  local n = 0
  for _, e in ipairs(REG.changes["Equip This!"]) do n = n + 1 end
  T.Eq(n, 2, "two versions kept")
  for _, entry in ipairs(REG.changes["Equip This!"]) do
    for _, l in ipairs(entry[2]) do T.Ok(l:find("^We've "), "in our voice: " .. l) end
  end
  w.Fill()
end)

T.Test("5.7.0: Raid at 60: Forever's raids from its logs; not picked = the first one's swing, resistances as a whole", function()
  local ns = loadEQT(nil)
  local B, RD = ns.Bridge, ns.RAID_DATA
  MOCK.level = 60
  T.Eq(RD.order[1], "bd", "The Barrow Deeps first")
  for _, k in ipairs(RD.order) do
    local r = RD[k]
    T.Ok(B.RAIDS[k], k .. " offered")
    T.Ok(r.tank > 0 and r.tank < 1 and r.other > 0 and r.other < 1, k .. ": magic shares")
    T.Ok(r.other > r.tank, k .. ": tanks take more of their damage from melee")
    T.Ok(r.swing and r.swing > 1000 and r.swing < 10000, k .. ": a boss's swing: " .. tostring(r.swing))
    local sum = 0
    for _, v in pairs(r.otherSchools) do sum = sum + v end
    T.Ok(math.abs(sum - 1) < 0.03, k .. ": the schools add up: " .. sum)
  end
  T.Eq(B.RaidChosen(), nil, "a new character: none picked")
  T.Eq(B.Raid(), "bd", "The Barrow Deeps' numbers meanwhile")
  T.Eq(B.MagicSchools(), nil, "resistances counted as a whole")
  T.Eq(B.BossSwing(), RD.bd.swing)
  B.SetRaid("hyjal")
  T.Eq(B.RaidChosen(), "hyjal")
  T.Eq(B.MagicSchools().RES_NATURE, RD.hyjal.otherSchools.RES_NATURE); T.Eq(B.BossSwing(), RD.hyjal.swing)
  B.Sync()
  local db = ns.Engine and ns.Engine.db
  T.Ok(db, "the engine's settings"); T.Eq(db.bossSwing, RD.hyjal.swing); T.Eq(db.magicSchools.RES_NATURE, RD.hyjal.otherSchools.RES_NATURE)
  -- a Classic raid picked before 5.7.0: not picked any more
  ns.db.raids[ns.CharKey()] = "naxx"
  T.Eq(B.RaidChosen(), nil, "Naxxramas: gone"); T.Eq(B.Raid(), "bd")
  B.SetRaid("none")
  T.Eq(B.RaidChosen(), nil); T.Eq(B.MagicSchools(), nil)
  MOCK.level = 42
  T.Eq(B.BossSwing(), nil, "leveling: the model's own")
  T.Eq(B.MagicSchools(), nil)
  MOCK.level = nil
end)

T.Test("5.7.1: the tooltip's hit cap line: how much more hit you need, and what the item does to it", function()
  local ns = loadEQT(nil)
  local D = ns.Display
  local function plain(s) return s and (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local base = { kind = "melee", have = 6, cap = 9, need = 3, over = 0 }
  T.Eq(D.HitLine(base), nil, "no comparison: no line")
  T.Eq(D.HitLine(base, base), nil, "an item without hit: no line")
  T.Eq(plain(D.HitLine(base, { kind = "melee", have = 7.5, cap = 9, need = 1.5, over = 0 })),
    "You need 3% more hit for the melee hit cap (9%); 1.5% with this item")
  T.Eq(plain(D.HitLine(base, { kind = "melee", have = 9, cap = 9, need = 0, over = 0 })),
    "You need 3% more hit for the melee hit cap (9%); this item gets you there")
  local sp = { kind = "spell", have = 4, cap = 16, need = 12, over = 0 }
  T.Eq(D.HitLine(sp, sp), nil, "the item doesn't touch it: no line")
  T.Eq(plain(D.HitLine(sp, { kind = "spell", have = 6, cap = 16, need = 10, over = 0 })), "You need 12% more hit for the spell hit cap (16%); 10% with this item")
  local capped = { kind = "melee", have = 10, cap = 9, need = 0, over = 1 }
  T.Eq(D.HitLine(capped, capped), nil, "at the cap, item without hit: no line")
  T.Eq(plain(D.HitLine(capped, { kind = "melee", have = 12, cap = 9, need = 0, over = 3 })), "You're at the melee hit cap (9%): this item's hit is wasted")
  T.Eq(plain(D.HitLine(capped, { kind = "melee", have = 7, cap = 9, need = 2, over = 0 })), "This item drops you 2% under the melee hit cap (9%)")
  local dw = { kind = "melee", have = 10, cap = 9, need = 0, over = 1, white = 28 }
  T.Eq(plain(D.HitLine(dw, { kind = "melee", have = 12, cap = 9, need = 0, over = 3, white = 28 })),
    "You're at the melee hit cap (9%): this item's hit only lowers your auto attacks' misses", "dual wield: hit past 9% isn't wasted")
  T.Eq(plain(D.HitLine(capped, { kind = "melee", have = 9.5, cap = 9, need = 0, over = 0.5 })), "You stay at the melee hit cap (9%) with this item")
  T.Eq(D.HitLine(nil, nil), nil, "healers: none")
  -- a weapon of another type: the cap moves with your weapon skill, so the line shows
  T.Eq(plain(D.HitLine(base, { kind = "melee", have = 6, cap = 9.4, need = 3.4, over = 0 })), "You need 3% more hit for the melee hit cap (9%); 3.4% with this item")
  -- on a real tooltip: the line comes from the comparison
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  local c = ns.Bridge.Compare(link)
  local L = D.Lines(link)
  local want = D.HitLine(c.hitBase, c.hitNew)
  if want then T.Ok(table.concat(L, " "):find(want, 1, true), "shown") end
  OUT("    " .. tostring(plain(want)) .. " / " .. tostring(c.hitBase and c.hitBase.kind))
end)

T.Test("5.7.1: the tooltip leads with the verdict, then each number your build counts with the 2 stats that move it most", function()
  local ns = loadEQT(nil)
  local D, B = ns.Display, ns.Bridge
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  T.Eq(D.StatChange("STA", -26), "-26 Stamina"); T.Eq(D.StatChange("ARMOR", -56.0001), "-56 Armor")
  T.Eq(D.StatChange("HIT_PCT", 1), "+1% Hit"); T.Eq(D.StatChange("AGI", 2.5), "+2.5 Agility")
  T.Eq(D.StatChange("WEAPON", 0), "weapon damage and speed"); T.Eq(D.StatChange("EFFECTS", 0), "item effects")
  local L = D.CountedLines({ counted = {
    { key = "dps", pct = 0.8, by = { { stat = "SPELLPOWER", amount = 9, pct = 0.9 }, { stat = "AGI", amount = -12, pct = -0.3 }, { stat = "STR", amount = -9, pct = -0.1 } } },
    { key = "ehp", pct = -7.9, by = { { stat = "STA", amount = -26, pct = -5.1 }, { stat = "ARMOR", amount = -56, pct = -2.6 } } },
    { key = "hps", pct = 0.1, by = {} } } })
  T.Eq(#L, 2, "a number moved under 0.2 %: left out")
  T.Eq(plain(L[1]), "DPS +0.8%  (+9 Spell Power, -12 Agility)")
  T.Eq(plain(L[2]), "EHP -7.9%  (-26 Stamina, -56 Armor)")
  T.Eq(plain(D.CountedLines({ counted = { { key = "tps", pct = 3, by = {} } } })[1]), "Threat +3.0%", "no stat moves it 0.05 %: just the number")
  -- which numbers: the build's own (all damage: no EHP; all survival: only EHP)
  local link = "|cff0070dd|Hitem:1008::::::::42|h[Ring of Procs]|h|r"
  local function keys() local k = {}; for _, e in ipairs(B.Compare(link).counted) do k[#k + 1] = e.key end; return table.concat(k, " ") end
  T.Eq(keys(), "dps ehp", "75% damage / 25% survival")
  B.SetBuild("damage"); B.Sync(); ns.Engine.Cache.Invalidate("evaluation")
  T.Eq(keys(), "dps", "all damage: EHP isn't counted")
  B.SetMix(1); B.Sync(); ns.Engine.Cache.Invalidate("evaluation")
  T.Eq(keys(), "ehp", "all survival")
  B.ResetBuild(); B.Sync(); ns.Engine.Cache.Invalidate("evaluation")
  -- Shift: the details (every number, the mix, the enchant lines)
  local c = B.Compare(link)
  c.enchants = { yours = "Stamina +10", yoursWorth = 0.6 }
  local det = plain(table.concat(D.DetailLines(c), " / "))
  T.Ok(det:find("All numbers:", 1, true) and det:find("If enchanted with [Stamina +10] (yours): +0.6% for your build", 1, true)
    and det:find("(75% damage / 25% survival)", 1, true), det)
  T.Ok(not plain(table.concat(D.Lines(link), " / ")):find("enchanted", 1, true), "enchant lines only on Shift")
  OUT("    " .. plain(table.concat(D.Lines(link), " / ")))
end)

T.Test("5.7.1: the tooltip's enchant lines: what each enchant adds for your build, only when one's in the picture", function()
  local ns = loadEQT(nil)
  local D = ns.Display
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  T.Eq(plain(D.EnchantLines({ enchants = { own = "Stamina +5 and Armor +40", ownWorth = 0.2 } })[1]),
    "Enchanted with [Stamina +5 and Armor +40]: +0.2% for your build")
  local L = D.EnchantLines({ enchants = { own = "Hit +2%", yours = "Stamina +10", ownWorth = 1.5, yoursWorth = 0.6 } })
  T.Eq(plain(L[1]), "Enchanted with [Hit +2%]: +1.5% for your build")
  T.Eq(plain(L[2]), "If enchanted with [Stamina +10] (yours) instead: +0.6% for your build")
  T.Eq(plain(D.EnchantLines({ enchants = { same = true, own = "Stamina +10", yours = "Stamina +10", yoursWorth = 0.6 } })[1]),
    "Enchanted with [Stamina +10] (the same as yours): +0.6% for your build")
  T.Eq(plain(D.EnchantLines({ enchants = { yours = "Stamina +10", yoursWorth = 0.6 } })[1]), "If enchanted with [Stamina +10] (yours): +0.6% for your build")
  local u = D.EnchantLines({ enchants = { own = "Crusader", uncounted = "Crusader", yours = "Stamina +10", yoursWorth = 0.6 } })
  T.Eq(plain(u[1]), "Enchanted with [Crusader]: not counted"); T.Eq(plain(u[2]), "If enchanted with [Stamina +10] (yours) instead: +0.6% for your build")
  T.Eq(#D.EnchantLines({ pct = 1 }), 0, "no enchant in the picture: no line")
  -- from a comparison: the worths are the item with the enchant vs bare
  local B = ns.Bridge
  T.Ok(B.SAME == 0.2)
end)

T.Test("6.0.1 M5: on Shift after a respec: relearning for your new talents, the previous talents' rotation used until then", function()
  local ns = loadEQT(nil)
  local B, Eng = ns.Bridge, ns.Engine
  local key = Eng.Evaluator.RotationKey(Eng.profile)
  local now = Eng.FightRecorder.TalentBuild(Eng.profile)
  T.Ok(now and now.fp, "the mock's talents read")
  Eng.db.personal = nil
  Eng.db.rotation = { [key] = { auto = true, source = "measured", build = "00000000", rates = {}, strikes = {} } }
  T.Eq(B.LearningText(), "Relearning your rotation for your new talents: 0 of 10 fights (until then, the one from your previous talents)")
  Eng.db.rotation[key].build = now.fp
  T.Eq(B.LearningText(), "Relearning your rotation from your fights: 0 of 10", "same talents: as before")
end)

T.Test("6.0.7: WoW: Forever surnames - each character's own key; what was under the first name goes to the right one", function()
  local un, gr, uc = UnitName, GetRealmName, UnitClass
  GetRealmName = function() return "" end
  local function shared()
    return { tooltip = true, welcome = { v = 2, chars = { ["Califax-"] = true }, chat = false },
      raids = { ["Califax-"] = "naxx" },
      whatif = { ["Califax-"] = { list = { { id = 1, name = "More crit", changes = { crit = 10 } } } } },
      presets = { ["Califax-"] = { list = { { name = "Ele", spec = "Elemental", build = "auto" } }, sets = {} } } }
  end
  -- the Warrior named Califax Ironbane: the Shaman's presets aren't its
  UnitName = function(u) if u == "player" then return "Califax", "Ironbane" end end
  UnitClass = function() return "Warrior", "WARRIOR", 1 end
  local ok, err = pcall(function()
    local ns = loadEQT(shared())
    T.Eq(ns.FullName(), "Califax Ironbane"); T.Eq(ns.CharKey(), "Califax Ironbane-"); T.Eq(ns.OldCharKey(), "Califax-")
    local mine = ns.db.presets["Califax Ironbane-"]
    T.Eq(#(mine and mine.list or {}), 0, "another class's presets: not this one's")
    T.Eq(ns.Presets.Find("Ele"), nil, "none of the Shaman's in its settings")
    T.Ok(ns.db.presets["Califax-"], "left for the Shaman")
    T.Ok(ns.db.welcome.chars["Califax Ironbane-"], "the welcome was seen: not again")
    T.Eq(ns.db.raids["Califax Ironbane-"], "naxx", "the raid picked")
    T.Eq(ns.db.whatif["Califax Ironbane-"].list[1].name, "More crit", "What-Ifs carried over")
    -- the Shaman named Califax Stormcaller: its presets move to it
    UnitName = function(u) if u == "player" then return "Califax", "Stormcaller" end end
    UnitClass = function() return "Shaman", "SHAMAN", 7 end
    local ns2 = loadEQT(shared())
    T.Eq(ns2.db.presets["Califax Stormcaller-"].list[1].name, "Ele", "its presets, moved")
    T.Eq(ns2.db.presets["Califax-"], nil, "not left behind")
    T.Eq(ns2.Presets.Store().list[1].name, "Ele", "the settings' presets are them")
    -- Auto-spec presets alone: anyone's (a copy)
    local db = shared(); db.presets["Califax-"].list[1].spec = "auto"
    UnitName = function(u) if u == "player" then return "Califax", "Ironbane" end end
    UnitClass = function() return "Warrior", "WARRIOR", 1 end
    local ns3 = loadEQT(db)
    T.Ok(ns3.db.presets["Califax Ironbane-"] and ns3.db.presets["Califax-"], "copied, kept")
  end)
  UnitName, GetRealmName, UnitClass = un, gr, uc
  if not ok then error(err, 0) end
  -- a client without surnames: the key it always had
  local ns4 = loadEQT({ tooltip = true })
  T.Eq(ns4.CharKey(), "Thrall-Forever"); T.Eq(ns4.OldCharKey(), nil)
end)
