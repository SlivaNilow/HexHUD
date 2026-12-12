-- Gamepad navigation for HexHUD's own windows (settings, binds). The Gamepad UI only drives Blizzard's
-- windows, and an addon must not open its windows through Blizzard's panel system (that taints the
-- Gamepad UI's binding stack), so HexHUD brings its own: while one of its windows is open
--   D-pad   moves a gold frame along the controls in reading order (rows, see Move)
--   A on a slider: change it with left / right (the frame turns green), A or B when done
--   A       presses the control     X  the control's second action (clear a button in the binds window)
--   B       closes the open menu, else the window      LB / RB  previous / next tab
-- The window takes the gamepad buttons itself while it is open (see "on / off" below); out of combat only
-- (settings are not changed in a fight anyway).

local _, ns = ...

local KEYS = { PADDUP = "up", PADDDOWN = "down", PADDLEFT = "left", PADDRIGHT = "right",
  PAD1 = "a", PAD2 = "b", PAD3 = "x", PADLSHOULDER = "lb", PADRSHOULDER = "rb" }

local owner = CreateFrame("Frame", "HexHUDNav", UIParent)
local active, focus, highlight, pending
local editing   -- a slider being changed (A starts / ends it)
local menuShown, opener -- the window's open menu, and the control that had the focus when it appeared

-- ---------- what can be focused ----------

local function Usable(f)
  if f.navSkip or not f:IsVisible() or not f:IsMouseEnabled() then return false end
  if f.IsEnabled and not f:IsEnabled() then return false end
  local kind = f:GetObjectType()
  local parent = f:GetParent()
  if kind == "Slider" then return not (parent and parent:IsObjectType("ScrollFrame")) end -- not scroll bars
  if kind == "Button" or kind == "CheckButton" then return not (parent and parent:IsObjectType("Slider")) end
  return false
end

local function Collect(frame, out)
  for _, child in ipairs({ frame:GetChildren() }) do
    if Usable(child) then out[#out + 1] = child end
    if child:IsVisible() then Collect(child, out) end
  end
  return out
end

local function OpenMenu()
  local menu = active and active.navMenu and active.navMenu()
  if menu and menu:IsShown() then return menu end
end

-- the window's open menu (if any) takes the controls over
local function Root()
  return OpenMenu() or active
end

local function Center(f)
  local x, y = f:GetCenter()
  if not x then return end
  local s = f:GetEffectiveScale()
  return x * s, y * s
end

local function First(list)
  local best, bx, by
  for _, c in ipairs(list) do
    local x, y = Center(c)
    if x and (not best or y > by + 4 or (math.abs(y - by) <= 4 and x < bx)) then best, bx, by = c, x, y end
  end
  return best
end

-- ---------- the gold frame ----------

local function ShowHighlight()
  if not highlight then
    highlight = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    highlight:SetFrameStrata("TOOLTIP")
    highlight:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    highlight:SetBackdropBorderColor(1, 0.77, 0.3, 1)
    highlight:EnableMouse(false)
  end
  if not focus then highlight:Hide() return end
  if editing then highlight:SetBackdropBorderColor(0.45, 1, 0.55, 1) else highlight:SetBackdropBorderColor(1, 0.77, 0.3, 1) end
  highlight:ClearAllPoints()
  highlight:SetPoint("TOPLEFT", focus, "TOPLEFT", -3, 3)
  highlight:SetPoint("BOTTOMRIGHT", focus, "BOTTOMRIGHT", 3, -3)
  highlight:Show()
end

-- a control inside a scroll frame (the spell list) is scrolled into view
local function ScrollTo(f)
  local parent = f:GetParent()
  while parent and parent ~= UIParent do
    if parent:IsObjectType("ScrollFrame") then
      local child = parent:GetScrollChild()
      if child and child:GetTop() and f:GetTop() then
        local top = child:GetTop() - f:GetTop()
        local height = f:GetHeight()
        local view = parent:GetHeight()
        local scroll = parent:GetVerticalScroll()
        if top < scroll then
          parent:SetVerticalScroll(math.max(0, top))
        elseif top + height > scroll + view then
          parent:SetVerticalScroll(top + height - view)
        end
      end
      return
    end
    parent = parent:GetParent()
  end
end

local function SetFocus(f)
  focus = f
  editing = nil
  if f then
    ScrollTo(f)
    if f:GetScript("OnEnter") then pcall(f:GetScript("OnEnter"), f) end
  elseif not GameTooltip:IsForbidden() then
    GameTooltip:Hide()
  end
  ShowHighlight()
end

-- ---------- moving and pressing ----------

-- Reading order: the controls are put in rows (top to bottom, a row = centres within ROW_TOLERANCE of each
-- other), each row left to right. Left / right: the neighbour in the row (at a row's end, the previous /
-- next row). Up / down: the next row above / below that has a control near the same x (rows with nothing
-- near are skipped, so the binds grid does not drop into the spell list beside it); the nearest one there.
local ROW_TOLERANCE, NEAR_X = 10, 160

local function Rows(list)
  local items = {}
  for _, c in ipairs(list) do
    local x, y = Center(c)
    if x then items[#items + 1] = { c = c, x = x, y = y } end
  end
  table.sort(items, function(p, q) return p.y > q.y end)
  local rows = {}
  for _, it in ipairs(items) do
    local row = rows[#rows]
    if row and math.abs(row.y - it.y) <= ROW_TOLERANCE * (it.c:GetEffectiveScale()) then
      row[#row + 1] = it
    else
      rows[#rows + 1] = { y = it.y, it }
    end
  end
  for _, row in ipairs(rows) do table.sort(row, function(p, q) return p.x < q.x end) end
  return rows
end

local function Move(dir)
  local list = Collect(Root(), {})
  if not (focus and focus:IsVisible() and Usable(focus)) then return SetFocus(First(list)) end
  local rows = Rows(list)
  local r, c
  for ri, row in ipairs(rows) do
    for ci, it in ipairs(row) do if it.c == focus then r, c = ri, ci end end
  end
  if not r then return SetFocus(First(list)) end
  local target
  if dir == "left" or dir == "right" then
    local step = dir == "right" and 1 or -1
    target = rows[r][c + step]
    if not target then
      local row = rows[r + step]
      target = row and row[step == 1 and 1 or #row]
    end
  else
    local fx = rows[r][c].x
    local near = NEAR_X * focus:GetEffectiveScale()
    local step = dir == "down" and 1 or -1
    local fallback
    local ri = r + step
    while rows[ri] do
      local best, bestDx
      for _, it in ipairs(rows[ri]) do
        local dx = math.abs(it.x - fx)
        if not bestDx or dx < bestDx then best, bestDx = it, dx end
      end
      fallback = fallback or best
      if bestDx <= near then target = best break end
      ri = ri + step
    end
    target = target or fallback
  end
  if target then
    if focus:GetScript("OnLeave") then pcall(focus:GetScript("OnLeave"), focus) end
    SetFocus(target.c)
  end
end

local function Nudge(slider, dir)
  local step = slider:GetValueStep()
  if not step or step <= 0 then step = 1 end
  local lo, hi = slider:GetMinMaxValues()
  local v = math.min(hi, math.max(lo, slider:GetValue() + (dir == "right" and step or -step)))
  slider:SetValue(v)
  local up = slider:GetScript("OnMouseUp") -- a slider that applies on release (the windows' scale)
  if up then up(slider, "LeftButton") end
end

local function Act(action)
  if not active then return end
  if editing and (action == "a" or action == "b") then -- done with the slider
    editing = nil
    return ShowHighlight()
  end
  if action == "b" then
    local menu = active.navMenu and active.navMenu()
    if menu and menu:IsShown() then menu:Hide() else active:Hide() end
    return
  end
  if action == "lb" or action == "rb" then
    if active.navTab then active.navTab(action == "lb" and -1 or 1) end
    if not (focus and focus:IsVisible()) then SetFocus(First(Collect(Root(), {}))) end
    return
  end
  if not (focus and focus:IsVisible() and Usable(focus)) then return SetFocus(First(Collect(Root(), {}))) end
  if editing and (action == "left" or action == "right") then return Nudge(focus, action) end
  if action == "up" or action == "down" or action == "left" or action == "right" then return Move(action) end
  if action == "a" and focus:IsObjectType("Slider") then -- A starts changing it, left / right then move it
    editing = true
    return ShowHighlight()
  elseif action == "a" then
    focus:Click("LeftButton")
  elseif action == "x" and focus.navRightClick then
    focus:Click("RightButton")
  end
  -- a press may open a menu or change what is shown: keep a focus that still exists
  C_Timer.After(0, function()
    if active and not (focus and focus:IsVisible() and Usable(focus)) then SetFocus(First(Collect(Root(), {}))) end
    ShowHighlight()
  end)
end

-- ---------- on / off with the windows ----------
-- The window itself takes the gamepad buttons while it is open (EnableGamePadButton, and no passing them on:
-- SetPropagateKeyboardInput(false) covers the gamepad too), the way TyomaBarPad does it. Key bindings could
-- not do this: the Gamepad UI's own binding stack wins over an addon's priority bindings while a window of
-- its kind is up. Changing input propagation is not allowed in combat, so it waits for the fight to end.

local function Capture(frame, on)
  if InCombatLockdown() then pending = frame return end
  pending = nil
  if frame.EnableGamePadButton then pcall(frame.EnableGamePadButton, frame, on) end
  if frame.SetPropagateKeyboardInput then pcall(frame.SetPropagateKeyboardInput, frame, not on) end
end

local function Open(frame)
  active = frame
  owner:Show() -- its OnUpdate runs while a window is open (below)
  Capture(frame, true)
  C_Timer.After(0, function() if active == frame then SetFocus(First(Collect(Root(), {}))) end end)
end

local function Close(frame)
  if active == frame then
    active = nil
    SetFocus(nil)
  end
  Capture(frame, false)
end

-- frame: a HexHUD window. Optional fields on it: navTab(delta) switches tabs, navMenu() returns its open menu.
function ns.NavAttach(frame)
  frame:SetScript("OnGamePadButtonDown", function(self, button)
    local action = KEYS[button]
    if action and active == self then Act(action) end
  end)
  frame:HookScript("OnShow", Open)
  frame:HookScript("OnHide", Close)
  if frame:IsShown() then Open(frame) end
end

-- the gold frame hides when its control scrolls away; input capture asked for in a fight is set after it.
-- A menu closed in any way (B, a choice, the mouse) gives the focus back to the control that had it when the
-- menu appeared, if that control is still there; otherwise the next D-pad starts from the top as before.
-- Each frame only while a window is open: with none, once the menu is forgotten, the owner hides until Open (H11).
-- Hidden, it still gets its event.
owner:SetScript("OnUpdate", function(self)
  local menu = OpenMenu()
  if menu ~= menuShown then
    local back = not menu and active and opener
    menuShown, opener = menu, menu and focus or nil
    if back and back:IsVisible() and Usable(back) then SetFocus(back) end
  end
  if active and highlight and highlight:IsShown() and focus and not focus:IsVisible() then highlight:Hide() end
  if not active then self:Hide() end
end)
owner:RegisterEvent("PLAYER_REGEN_ENABLED")
owner:SetScript("OnEvent", function()
  if pending then Capture(pending, pending:IsShown()) end
end)
