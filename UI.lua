-- Equip This!'s windows are the game's own Settings design (Settings.lua, shared with the author's
-- other addons), whatever UI is installed. Here: the one window of its own, a text to copy.
local _, ns = ...
local UI = {}
ns.UI = UI

-- A Yes / No question (5.3.2: Retrain asks first)
local confirms = {}
function UI.Confirm(name, text, onYes)
  local w = confirms[name]
  if not w then
    w = UI.Popup(name, 400, 160, "Equip This!")
    w.text = UI.Font(w, "GameFontHighlight")
    w.text:SetPoint("TOP", 0, -40); w.text:SetWidth(360); w.text:SetJustifyH("CENTER")
    local yes = UI.Button(w, YES or "Yes", 100, function() w:Hide(); if w.onYes then w.onYes() end end)
    yes:SetPoint("BOTTOMRIGHT", w, "BOTTOM", -4, 16)
    local no = UI.Button(w, NO or "No", 100, function() w:Hide() end)
    no:SetPoint("BOTTOMLEFT", w, "BOTTOM", 4, 16)
    confirms[name] = w
  end
  w.onYes = onYes
  w.text:SetText(text)
  w:Show()
  return w
end

-- A window with text to copy (several lines), selected and ready: Ctrl+C. onClose (optional): called
-- once when it closes (to bring back the window it was opened from).
function UI.ShowText(name, title, note, text, onClose)
  local win = _G[name]
  if not win then
    win = UI.Popup(name, 560, 340, "")
    win.note = UI.Note(win, "", 520)
    win.note:SetPoint("TOPLEFT", 20, -36)
    local scroll = CreateFrame("ScrollFrame", nil, win, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 20, -84); scroll:SetPoint("BOTTOMRIGHT", -36, 48)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject(ChatFontNormal); edit:SetWidth(490)
    scroll:SetScrollChild(edit)
    edit:SetScript("OnEscapePressed", function() win:Hide() end)
    edit:SetScript("OnTextChanged", function(self, user) if user and self:GetText() ~= win.text then self:SetText(win.text); self:HighlightText() end end)
    edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    win.edit = edit
    local close = UI.Button(win, CLOSE or "Close", 96, function() win:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -16, 16)
    win:HookScript("OnHide", function() local fn = win.onClose; win.onClose = nil; if fn then fn() end end)
  end
  win.onClose = onClose
  win.text = text
  win:SetTitle(title)
  win.note:SetText(note or "")
  win.edit:SetText(text)
  win:Place(); win:Show()
  win.edit:SetFocus()
  win.edit:HighlightText()
end
