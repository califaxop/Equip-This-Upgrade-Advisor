-- Where Equip This! shows up: a line on item tooltips, and a glow on the best quest reward.
local _, ns = ...
local B = ns.Bridge
local D = {}
ns.Display = D

local GREEN, RED, GREY, GOLD = "|cff40ff40", "|cffff5050", "|cff9d9d9d", "|cffffd200"

local ORANGE = "|cffff9933"

-- an item's name in its quality color
local function Named(link)
  local name = type(link) == "string" and link:match("%[(.-)%]")
  if not name then return nil end
  return (link:match("^(|c%x%x%x%x%x%x%x%x)") or "|cffffffff") .. name .. "|r"
end

local function pct(x) return x and format("%s%+.1f%%|r", x >= 0 and GREEN or RED, x) or nil end
-- every number (5.7.1: Shift's "All numbers:" line; the tooltip itself has the ones your build counts):
-- "DPS +5.1%  EHP -0.3%"
-- (a metric the item moves less than 1 % either way is left out: "HPS -0.4%"; 5.3.4 left out
-- only 0.0 %. The same 0.2 % as a Sidegrade verdict: Bridge.SAME. Shift's "From:" keeps them.)
local function moves(v) return v and math.abs(v) >= B.SAME end
function D.Metrics(c)
  local m, out = c.metrics or {}, {}
  if moves(m.dps) and not m.tps then out[#out + 1] = "DPS " .. pct(m.dps) end
  if moves(m.hps) then out[#out + 1] = "HPS " .. pct(m.hps) end
  if moves(m.tps) then out[#out + 1] = "Threat " .. pct(m.tps) end
  if moves(m.ehp) then out[#out + 1] = "EHP " .. pct(m.ehp) end
  return table.concat(out, GREY .. "  ·  |r")
end

local STAT_SHORT = { EFFECTS = "Effects" }
-- the biggest parts of a comparison: "Weapon DPS -8.2%, Strength -1.1%, Stamina +0.2%"
function D.Parts(c, n)
  local list = {}
  for k, v in pairs(c.parts or {}) do
    if math.abs(v) >= 0.05 then list[#list + 1] = { k, v } end
  end
  table.sort(list, function(a, b) return math.abs(a[2]) > math.abs(b[2]) end)
  local out = {}
  for i = 1, math.min(n or 4, #list) do
    local k, v = list[i][1], list[i][2]
    local name = STAT_SHORT[k] or B.StatName(k)
    out[#out + 1] = format("%s %s%+.1f%%|r", name, v > 0 and GREEN or RED, v)
  end
  return out
end

-- "75% damage / 25% survival", "all damage", "all survival": what your build's verdict weighs
function D.BuildMix()
  local t = B.Mix()
  local _, unit = B.MainMetric()
  local word = unit == "HPS" and "healing" or (unit == "Threat" and "threat" or "damage")
  if t <= 0 then return "all " .. word end
  if t >= 1 then return "all survival" end
  return format("%d%% %s / %d%% survival", (1 - t) * 100 + 0.5, word, t * 100 + 0.5)
end

-- (5.7.1) a stat change as the item's own words: "+9 Spell Damage", "-56 Armor", "+1% Hit"
local STAT_WORDS = { WEAPON = "weapon damage and speed", EFFECTS = "item effects" }
function D.StatChange(stat, amount)
  if STAT_WORDS[stat] then return STAT_WORDS[stat] end
  local a = tonumber(amount) or 0
  local r = math.floor(a + 0.5)
  local n = math.abs(a - r) < 0.05 and format("%+d", r) or format("%+.1f", a)
  local name = B.StatName(stat)
  if name:sub(-2) == " %" then return n .. "% " .. name:sub(1, -3) end
  return n .. " " .. name
end

-- (5.7.1) the numbers your build counts, each with the 2 stats that move it most:
--   "DPS +0.8%  (+9 Spell Damage, -12 Agility)"   "EHP -7.9%  (-26 Stamina, -56 Armor)"
-- (each stat green when it helps that number, red when it hurts; a number moved less than the
-- Sidegrade 0.2 % is left out)
local LABEL = { dps = "DPS", hps = "HPS", tps = "Threat", ehp = "EHP" }
function D.CountedLines(c)
  local L = {}
  for _, e in ipairs(c.counted or {}) do
    if moves(e.pct) then
      local by = {}
      for i = 1, math.min(2, #(e.by or {})) do
        local d = e.by[i]
        by[#by + 1] = (d.pct > 0 and GREEN or RED) .. D.StatChange(d.stat, d.amount) .. "|r"
      end
      local l = (LABEL[e.key] or e.key) .. " " .. pct(e.pct)
      if #by > 0 then l = l .. "  " .. GREY .. "(|r" .. table.concat(by, GREY .. ", |r") .. GREY .. ")|r" end
      L[#L + 1] = l
    end
  end
  return L
end

-- The lines for an item, in order (5.7.1: the answer first, the rest on Shift):
--   1. the verdict, what it's against: "Equip This!: Downgrade -1.0% vs [Royal Decorated Armor]"
--   2. one line per number your build counts, with why: "EHP -7.9%  (-26 Stamina, -56 Armor)"
--   3. only when they matter: Resurrection Sickness, the hit cap
-- An item that can't be compared gets one line ("Equipped", "Can't use it"...). Returns the lines, the comparison.
function D.Lines(link)
  local c = B.Compare(link)
  if not c then return nil end
  local one
  if c.kind == "unusable" then one = GREY .. "Can't use it|r"
  elseif c.kind == "unique" then one = GREY .. "Unique: you already wear one|r"
  elseif c.kind == "equipped" then one = GREY .. "Equipped|r"
  elseif c.kind == "twohand" then one = GREY .. "Off-hand: you use a two-hander (no one-hander in your bags to pair it with)|r"
  elseif c.kind == "armortype" then one = GREY .. "Not " .. c.best .. " (your setting)|r"
  elseif c.kind == "changed" then one = GREY .. "Gear will be re-evaluated after combat|r" end
  if one then return { GOLD .. "Equip This!:|r " .. one }, c end
  local vs = Named(c.vs)
  local hand = c.hand == "oh" and (" " .. GREY .. "(off-hand)|r") or ""
  local partner = Named(c.partner)
  local col = (c.kind == "upgrade" or c.kind == "new") and GREEN or (c.kind == "downgrade" and RED or GREY)
  local word = (c.kind == "upgrade" or c.kind == "new") and "Upgrade" or (c.kind == "downgrade" and "Downgrade" or "Sidegrade")
  local l = GOLD .. "Equip This!:|r " .. col .. word .. format(" %+.1f%%", c.pct or 0) .. "|r"
  if c.kind == "new" and not partner then
    l = l .. " " .. GREY .. "into your empty slot|r" .. hand
  else
    if vs then l = l .. " " .. GREY .. "vs|r " .. vs .. hand end
    if partner then l = l .. GREY .. ", paired with|r " .. partner .. " " .. GREY .. "(bags)|r" end
  end
  if c.confidence == "low" then l = l .. GREY .. "  ·  " .. ORANGE .. "rough|r" end
  local L = { l }
  for _, x in ipairs(D.CountedLines(c)) do L[#L + 1] = x end
  if c.resSick then L[#L + 1] = GREY .. "Resurrection Sickness: numbers are off until it wears off|r" end
  local hit = D.HitLine(c.hitBase, c.hitNew)
  if hit then L[#L + 1] = hit end
  return L, c
end

-- (5.7.1) enchants, only when one is in the picture: what each adds for your build (the item with it
-- vs the item with none).
--   on it:           "Enchanted with [Stamina +5 and Armor +40]: +0.2% for your build"
--   yours, not on it: "If enchanted with [Stamina +10] (yours) instead: +0.6% for your build"
--   the same as yours: "Enchanted with [Stamina +10] (the same as yours): +0.6% for your build"
--   can't be weighed: "Enchanted with [Crusader]: not counted"
local function worth(v)
  if not v then return GREY .. "not counted|r" end
  return (v > 0.05 and GREEN or (v < -0.05 and RED or GREY)) .. format("%+.1f%%", v) .. "|r" .. GREY .. " for your build|r"
end
function D.EnchantLines(c)
  local L, e = {}, c.enchants
  if not e then return L end
  local function br(n) return "[" .. n .. "]" end
  if e.same then
    L[1] = GREY .. "Enchanted with " .. br(e.yours) .. " (the same as yours):|r " .. worth(e.yoursWorth)
  elseif e.uncounted then
    L[1] = GREY .. "Enchanted with " .. br(e.uncounted) .. ":|r " .. worth(nil)
    if e.yours then L[2] = GREY .. "If enchanted with " .. br(e.yours) .. " (yours) instead:|r " .. worth(e.yoursWorth) end
  elseif e.own then
    L[1] = GREY .. "Enchanted with " .. br(e.own) .. ":|r " .. worth(e.ownWorth)
    if e.yours then L[2] = GREY .. "If enchanted with " .. br(e.yours) .. " (yours) instead:|r " .. worth(e.yoursWorth) end
  elseif e.yours then
    L[1] = GREY .. "If enchanted with " .. br(e.yours) .. " (yours):|r " .. worth(e.yoursWorth)
  end
  return L
end

-- (5.7.1) the hit cap, on items that change your hit (or, a weapon of another type, the cap through
-- your weapon skill): how much more hit you need so your attacks stop missing, and what this item
-- does to it. Nothing for healers, nor for items that leave your hit alone.
local function hitPct(x)
  local s = format("%.1f", x or 0)
  return (s:gsub("%.0$", ""))
end
function D.HitLine(base, new)
  if not (base and new) then return nil end
  local gain = new.have - base.have
  if math.abs(gain) < 0.05 and math.abs(new.need - base.need) < 0.05 then return nil end
  local what = base.kind == "spell" and "spell" or (base.kind == "ranged" and "ranged" or "melee")
  local cap = format("the %s hit cap (%s%%)", what, hitPct(base.cap))
  if base.need > 0.05 then
    local t = format("You need %s%% more hit for %s", hitPct(base.need), cap)
    if math.abs(new.need - base.need) >= 0.05 then
      t = t .. (new.need <= 0.05 and "; this item gets you there" or format("; %s%% with this item", hitPct(new.need)))
    end
    return ORANGE .. t .. "|r"
  end
  if new.need > 0.05 then
    return ORANGE .. format("This item drops you %s%% under %s", hitPct(new.need), cap) .. "|r"
  end
  if gain < 0 then return GREY .. format("You stay at %s with this item", cap) .. "|r" end
  if base.white then return GREY .. format("You're at %s: this item's hit only lowers your auto attacks' misses", cap) .. "|r" end
  return GREY .. format("You're at %s: this item's hit is wasted", cap) .. "|r"
end

-- (5.7.1) holding Shift: every number, the enchants, where it comes from, effects it couldn't count,
-- how sure it is, what it assumes, the build it's for
function D.DetailLines(c)
  local L = {}
  local m = D.Metrics(c)
  if m ~= "" then L[#L + 1] = GREY .. "All numbers:|r " .. m end
  for _, l in ipairs(D.EnchantLines(c)) do L[#L + 1] = l end
  local parts = D.Parts(c, 5)
  if #parts > 0 then L[#L + 1] = GREY .. "From:|r " .. table.concat(parts, ", ") end
  if c.unread then L[#L + 1] = ORANGE .. "Not counted: " .. c.unread .. "|r" end
  -- (6.0 M4) how sure, and only what makes it less sure (Model Breakdown's Methodology has every note)
  if c.confidence then
    local why = c.confidenceWhy or c.reasons
    L[#L + 1] = GREY .. "Confidence: " .. c.confidence .. ((why and #why > 0) and (" (" .. table.concat(why, "; ") .. ")") or "") .. "|r"
  end
  -- what the model assumes for you (Classic mechanics not confirmed for Forever, what isn't counted)
  if c.assumptions and #c.assumptions > 0 then
    L[#L + 1] = GREY .. "Assumed: " .. table.concat(c.assumptions, "; ") .. "|r"
  end
  -- (a custom build's label has its survival % already)
  L[#L + 1] = GREY .. "For " .. B.ScoringLabel() .. (B.Build() == "custom" and "" or (" (" .. D.BuildMix() .. ")")) .. "|r"
  local learning = B.LearningText()
  if learning then L[#L + 1] = GREY .. learning .. "|r" end
  return L
end

---------------------------------------------------------------------------
-- Item tooltips
---------------------------------------------------------------------------
local function OnItemTooltip(tip, data)
  if not (ns.db and ns.db.tooltip) then return end
  local link
  if tip.GetItem then
    local ok, _, l = pcall(tip.GetItem, tip)
    if ok and type(l) == "string" then link = l end
  end
  -- comparison tooltips may not answer GetItem: use what the tooltip was built from
  if not link and type(data) == "table" then
    if type(data.hyperlink) == "string" then link = data.hyperlink
    elseif data.guid and C_Item and C_Item.GetItemLinkByGUID then
      local ok, l = pcall(C_Item.GetItemLinkByGUID, data.guid)
      if ok and type(l) == "string" then link = l end
    end
  end
  if not link then return end
  local L, c = D.Lines(link)
  if L then
    -- each line wraps at the tooltip's own width (it never makes the tooltip wider)
    for _, l in ipairs(L) do tip:AddLine(l, 1, 1, 1, true) end
    if c and c.metrics then
      if c.pvp then
        local pv = {}
        if c.pvp.burst then pv[#pv + 1] = "burst " .. pct(c.pvp.burst) end
        if c.pvp.sustained then pv[#pv + 1] = "sustained " .. pct(c.pvp.sustained) end
        if c.pvp.ehp then pv[#pv + 1] = "survival " .. pct(c.pvp.ehp) end
        if #pv > 0 then tip:AddLine(GREY .. "PvP:|r " .. table.concat(pv, "  "), 1, 1, 1, true) end
      end
      -- the engine's notes (the pairing is the first line already)
      local shown = 0
      for _, n in ipairs(c.notes or {}) do
        if shown < 3 and not n:find("from your bags") then shown = shown + 1; tip:AddLine(GREY .. n .. "|r", 1, 1, 1, true) end
      end
    end
    -- holding Shift: the details
    if IsShiftKeyDown and IsShiftKeyDown() and c and c.metrics then
      for _, l in ipairs(D.DetailLines(c)) do tip:AddLine(l, 1, 1, 1, true) end
    end
    tip:Show()
  end
end

function D.HookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      if tip == GameTooltip or tip == ItemRefTooltip or (tip.GetName and (tip:GetName() or ""):find("ShoppingTooltip")) then
        OnItemTooltip(tip, data)
      end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", OnItemTooltip)
    if ItemRefTooltip then pcall(ItemRefTooltip.HookScript, ItemRefTooltip, "OnTooltipSetItem", OnItemTooltip) end
  end
end

---------------------------------------------------------------------------
-- Quest rewards: the best upgrade among the choices glows; with no upgrade, the one that sells
-- for most gets a coin
---------------------------------------------------------------------------
local marks = {}

local function Mark(button, kind, text)
  local m = marks[button]
  if not m then
    m = CreateFrame("Frame", nil, button)
    m:SetAllPoints(button.Icon or button.icon or button)
    m:SetFrameLevel(button:GetFrameLevel() + 5)
    m.glow = m:CreateTexture(nil, "OVERLAY")
    m.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    m.glow:SetBlendMode("ADD")
    m.glow:SetPoint("CENTER")
    m.label = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.label:SetPoint("TOPLEFT", m, "TOPRIGHT", 4, 2)
    m.coin = m:CreateTexture(nil, "OVERLAY")
    m.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    m.coin:SetSize(14, 14)
    m.coin:SetPoint("TOPLEFT", -4, 4)
    m.pulse = m:CreateAnimationGroup()
    m.pulse:SetLooping("BOUNCE")
    local a = m.pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.35); a:SetDuration(0.7)
    marks[button] = m
  end
  local w = (button.Icon or button.icon or button):GetWidth() or 36
  m.glow:SetSize(w * 1.9, w * 1.9)
  if kind == "best" then
    m.glow:SetVertexColor(0.3, 1, 0.3); m.glow:Show(); m.coin:Hide(); m.pulse:Play()
  else
    m.glow:Hide(); m.coin:Show(); m.pulse:Stop()
  end
  m.label:SetText(text or "")
  m:Show()
end

local function ClearMarks() for _, m in pairs(marks) do m:Hide(); m.pulse:Stop() end end

-- the reward buttons for the choices, by choice index
local function ChoiceButtons()
  local out = {}
  local frame = QuestInfoRewardsFrame or QuestInfoFrame and QuestInfoFrame.rewardsFrame
  if not frame then return out end
  local list = frame.RewardButtons
  if type(list) ~= "table" then
    list = {}
    for i = 1, 10 do
      local b = _G["QuestInfoRewardsFrameQuestInfoItem" .. i] or _G["QuestInfoItem" .. i]
      if b then list[#list + 1] = b end
    end
  end
  for _, b in ipairs(list) do
    if b:IsShown() and b.type == "choice" and b.GetID then out[b:GetID()] = b end
  end
  return out
end

local pendingLoad = false
function D.MarkRewards()
  ClearMarks()
  if not (ns.db and ns.db.rewards) then return end
  local n = GetNumQuestChoices and GetNumQuestChoices() or 0
  if n < 2 then return end -- one reward (or none): nothing to choose
  local best, bestDelta, rich, richSell, missing = nil, 0, nil, 0, false
  for i = 1, n do
    local link = GetQuestItemLink and GetQuestItemLink("choice", i)
    local c = link and B.Compare(link)
    local f = link and B.Facts(link)
    if link and not f then missing = true end
    if c and (c.kind == "upgrade" or c.kind == "new") and (c.pct or 0) > bestDelta then best, bestDelta = i, c.pct end
    if f and f.sell > richSell then rich, richSell = i, f.sell end
  end
  if missing and not pendingLoad then -- item data still loading: try again in a moment
    pendingLoad = true
    C_Timer.After(0.5, function() pendingLoad = false; D.MarkRewards() end)
  end
  local buttons = ChoiceButtons()
  if best and buttons[best] then
    Mark(buttons[best], "best", "|cff40ff40Upgrade for your build|r")
  elseif rich and ns.db.sellFallback and buttons[rich] then
    Mark(buttons[rich], "sell", "|cffffd200Best Vendor Price|r")
  end
end

function D.HookRewards()
  if hooksecurefunc and QuestInfo_Display then
    hooksecurefunc("QuestInfo_Display", function() C_Timer.After(0, D.MarkRewards) end)
  end
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "QUEST_COMPLETE", "QUEST_DETAIL", "QUEST_FINISHED" }) do pcall(ev.RegisterEvent, ev, e) end
  ev:SetScript("OnEvent", function(_, e)
    if e == "QUEST_FINISHED" then ClearMarks() else C_Timer.After(0.1, D.MarkRewards) end
  end)
end
