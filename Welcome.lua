-- Welcome (5.3.1): on a new install, a window (the settings' design) telling each character that
-- Equip This! learns how they play, how many fights it takes, and what it uses until then. "Don't
-- show this again" turns it into one chat line for the characters after. Installs from before 5.3.1
-- get the chat line. Once per character either way.
local _, ns = ...
local W = {}
ns.Welcome = W
local UI = ns.UI
local function E() return ns.Engine end

-- what comparisons use until your own rotation is learned
local function StartText(ctx, now)
  local rot = ctx and ctx.rotation or {}
  local lead = now and "For now" or "Until then"
  if rot.source == "measured" then return "It has learned your rotation already." end
  if rot.source == "logs" then
    if rot.borrowed then
      return string.format("%s it uses the rotation raid players of %s use (Warcraft Logs; the closest logged spec of your class), with the abilities you have.",
        lead, tostring(rot.borrowed:match(":(.+)$") or rot.borrowed))
    end
    return lead .. " it uses the rotation raid players of your spec use (Warcraft Logs)."
  end
  if rot.source == "none" then
    return lead .. " your spells aren't counted, only your auto attacks and weapon abilities: spell power and Intellect can look worth less than they are."
  end
  return lead .. " it uses a default rotation for your spells."
end

function W.Text()
  local Eng = E()
  local ctx = Eng and Eng.Context and Eng.Context()
  local need = Eng and Eng.FightRecorder and Eng.FightRecorder.LEARN_AFTER or 8
  local learn = not (Eng and Eng.db) or Eng.db.learn ~= false
  local out = { "Equip This! shows on item tooltips whether gear is an upgrade for you: your damage (healing, or threat as a tank) and your survivability, worked out from your own character." }
  if learn then
    out[#out + 1] = string.format("It learns how you play: after each fight against a single enemy it reads the game's damage meter, and after %d such fights comparisons follow your own rotation. %s It stays on your computer (/eqt, Fight Logs).",
      need, StartText(ctx))
  else
    out[#out + 1] = "Learning from your fights is off (/eqt, Fight Logs): turn it on for comparisons that follow your own rotation. " .. StartText(ctx, true)
  end
  local l = ns.Bridge.Learning()
  if l and l.fights > 0 then out[#out + 1] = string.format("So far: %d of %d fights.", l.fights, l.need) end
  out[#out + 1] = "Hold Shift on an item for where its numbers come from, and how far the learning has got."
  return table.concat(out, "\n\n")
end

-- the one chat line (after "Don't show this again", and for installs from before 5.3.1)
function W.ChatText()
  local Eng = E()
  local ctx = Eng and Eng.Context and Eng.Context()
  local need = Eng and Eng.FightRecorder and Eng.FightRecorder.LEARN_AFTER or 8
  if Eng and Eng.db and Eng.db.learn == false then return nil end
  local rot = ctx and ctx.rotation or {}
  if rot.source == "measured" then return nil end
  return string.format("learns how you play: after %d fights against a single enemy, comparisons follow your own rotation%s. Shift on an item shows how far it's got.",
    need, rot.source == "none" and " (until then your spells aren't counted)" or "")
end

local win
local function Build()
  win = UI.Popup("EquipThisWelcome", 480, 330, "Equip This!")
  local head = UI.Font(win, "GameFontNormalLarge", "Welcome to Equip This!")
  head:SetPoint("TOPLEFT", 24, -34)
  win.body = UI.Font(win, "GameFontHighlight", "")
  win.body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -12)
  win.body:SetWidth(432); win.body:SetJustifyV("TOP"); win.body:SetSpacing(3)
  local check = UI.Check(win, { function() return ns.db.welcome.chat end, function(v) ns.db.welcome.chat = v end })
  check:SetPoint("BOTTOMLEFT", 18, 14)
  local label = UI.Font(win, "GameFontHighlightSmall", "Don't show this again (new characters get a chat message instead)")
  label:SetPoint("LEFT", check, "RIGHT", 2, 0)
  win.check = check
  local ok = UI.Button(win, "Got it", 96, function() win:Hide() end)
  ok:SetPoint("BOTTOMRIGHT", -18, 18)
end

function W.Open()
  if not win then Build() end
  win.body:SetText(W.Text())
  win:SetHeight(math.max(260, 34 + 30 + (win.body:GetStringHeight() or 160) + 70))
  win.check.Refresh()
  win:Show()
  return win
end

-- once per character: the window, or the chat line. Returns what it did ("window", "chat") or nil.
function W.Check()
  local db = ns.db and ns.db.welcome
  if not db then return nil end
  local me = ns.CharKey()
  if db.chars[me] then return nil end
  local Eng = E()
  if not (Eng and Eng.Context and Eng.Context()) then return nil end   -- (not read yet: tried again)
  db.chars[me] = true
  if db.chat then
    local t = W.ChatText()
    if t then ns.Print(t) end
    return "chat"
  end
  W.Open()
  return "window"
end

-- after login: once the engine has read your character, out of combat (tried for about a minute)
function W.Start()
  local tries = 0
  local function try()
    tries = tries + 1
    local inCombat = InCombatLockdown and InCombatLockdown()
    local done = not inCombat and W.Check()
    local db = ns.db and ns.db.welcome
    if not done and tries < 12 and db and not db.chars[ns.CharKey()] then C_Timer.After(5, try) end
  end
  C_Timer.After(6, try)
end
