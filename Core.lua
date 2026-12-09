-- HexHUD: HexPad's honeycomb look as a pure skin over the game's own gamepad UI.
--
-- Rules this addon keeps, so it can never break the game the way HexPad did:
--   * no key bindings, with two opt-outs you can turn off: Select opens the world map (MapKey.lua) and the
--     button engine (Engine.lua, beta, off by default: enemy / friendly panels); everything else stays the
--     game's, LB / RB and the pet and stance wheels always
--   * secure buttons only for the mouse (click a portrait to target it / right-click for its menu, click a
--     hex to cast what it shows); they are only changed out of combat, and the root only moves out of combat
--   * no SetParent / UnregisterAllEvents / hooksecurefunc on the game's frames, no global functions replaced
--   * game frames we draw over are only made transparent (SetAlpha), see Hider.lua
--   * the only game frames that move are the Minimap (into the hexagon) and its tracking button; the minimap
--     also gets one post-hook (HookScript) for the right-click tracking menu. The pet's nameplate is narrowed
--     (Units.lua), and the standard action buttons get a hexagon look when the Gamepad UI is off (BarSkin.lua)
--
-- Files
--   Core.lua     settings, events, hex texture helpers, the root frame, moving, fading
--   Layout.lua   sizes and positions (same numbers as HexPad)
--   Hider.lua    makes the game's duplicate frames transparent (visual only)
--   Buttons.lua  the honeycomb: mirrors whatever the game's gamepad action bar shows right now
--   Units.lua    player and target: hexagon portrait, slanted health and power bars, target of target
--   Minimap.lua  the minimap as a hexagon, zone, coordinates, clock, XP ring
--   CastBar.lua  slim cast bar above the minimap
--   Party.lua    party frames in the same look (when the game's are not raid-style)
--   Auras.lua    target auras, target info tooltip, hexagon look for the player buffs
--   BarSkin.lua  hexagon look for the standard action bars without the Gamepad UI
--   Consumables.lua  food / drink / potions strip (secure item buttons)
--   MapButtons.lua   addon minimap buttons collected next to the map
--   MapKey.lua   Select opens the world map
--   Ellesmere.lua    shows / hides EllesmereUI's chat with HexHUD's fade settings
--   JunkSale.lua sells grey junk at vendors
--   Config.lua   /hexhud commands and the diagnostic dump; Options.lua the settings window

local ADDON, ns = ...
local T = ns.Translate
_G.HexHUD = ns

ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

ns.defaults = {
  pos = { "CENTER", "BOTTOM", 0, 130 },
  scale = 1.3,
  locked = true,
  language = "auto",    -- "auto" (game locale) | "en" | "ru"
  glyphs = "auto",      -- "auto" (from the connected controller) | "xbox" | "ps"
  glyphStyle = "color", -- controller icons on the hexes: "color" | "mono" | "small" | "off"
  units = true,         -- player and target frames
  unitPlacement = "top", -- top, middle (beside the minimap), or bottom
  targetTarget = true,  -- small target-of-target portrait above the target
  pet = true,           -- small pet portrait above the player (Blizzard's pet frame hides with the player frame)
  comboPoints = true,   -- combo points under the target's power bar
  targetCast = true,    -- the target's cast bar above its name
  targetAuras = true,   -- the target's debuffs and buffs in a row above its name
  targetInfo = true,    -- the target's tooltip text (level, class, guild, quests) under its portrait
  targetInfoScale = 1,  -- text size of that panel
  skinBuffs = true,     -- the game's own player buffs and debuffs drawn as hexagons (they keep working as before)
  consumables = true,   -- honeycomb of the food, drink, potions, elixirs and flasks in your bags
  consumBandages = false, -- ... with bandages
  consumScrolls = false,  -- ... with scrolls
  autoSellJunk = false,  -- sell poor-quality vendor trash when opening a merchant
  consumSpots = {},     -- the consumables strip per layout: ["center:top"] = { x, y }
  classSpots = {},      -- the LB+LT / RB+RT buttons per layout: ["corner:middle"].lblt = { x, y }
  consumPos = { x = 0, y = -108 }, -- center of the strip, relative to the minimap center (under the map)
  bindsScale = 1.15,
  optionsScale = 1,     -- size of the settings window (/hexhud)
  bindsTopRank = true,  -- the binds window lists only the highest rank of each spell    -- size of the binds window (/hexhud binds)
  selectMap = true,     -- Select opens / closes the world map while no other window is open
  partyFrames = true,   -- party frames in HexHUD's look (when the game's party frames are not raid-style)
  partyPos = { x = 30, y = -300 }, -- top-left of that column, from the screen's top-left
  skinBars = true,      -- hexagon look for the standard action bars when the Gamepad UI is off
  consumVertical = false, -- consumables as a column (for a screen edge) instead of a row
  consumMax = 24,       -- most items on the strip
  mapIcons = true,      -- mail, tracking and calendar next to the minimap
  mapButtonTray = true, -- collect addon buttons next to the minimap
  minimapPlacement = "center", -- the HexHUD map in the center or upper-right corner
  xpRing = true,        -- XP as a ring around the minimap
  clock = true,         -- clock inside the minimap
  coords = true,        -- coordinates below the minimap
  castBar = true,       -- own cast bar above the minimap
  -- game frames made transparent while HexHUD draws the same thing (Hider.lua)
  hide = {
    gamepadBar = true,  -- the game's gamepad action bar (it keeps working, it is only invisible)
    unitFrames = true,  -- the game's player and target frames
    castBar = true,     -- the game's own cast bar
    xpBar = true,       -- the XP / reputation bars at the bottom
  },
  hideChatBg = true,    -- no background behind the chat windows
  petPlate = true,      -- your pet's nameplate made narrower (outside dungeons)
  petPlateWidth = 70,   -- its width
  hideOtherPets = true, -- other players' pets get no nameplate (outside dungeons)
  fadeCfg = {
    buttons = { always = true, hover = true, combat = true, target = true, casting = false, faded = 0.7, delay = 2 },
    units = { always = true, hover = true, combat = true, target = true, casting = false, faded = 0.7, delay = 2 },
    minimap = { always = true, hover = false, combat = false, target = false, casting = false, faded = 0.7, delay = 2 },
    mapbuttons = { followMinimap = true, always = false, hover = true, faded = 0.7, delay = 2 },
    consumables = { always = true, hover = true, combat = false, target = false, casting = false, faded = 0, delay = 2 },
    -- the game's chat and quest list: hidden, shown while LB is held or the mouse is over them; the chat also
    -- for a few seconds after a message from a person (whisper, party, raid, guild) and while you type
    chat = { always = false, hover = true, lb = true, messages = true, faded = 0, delay = 6 },
    quests = { always = false, hover = true, lb = true, faded = 0, delay = 2 },
  },
}

-- Colors per layer: 1 base, 2 left (L2), 3 right (R2), 4 both, then the game's override bars.
ns.LAYER_COLORS = {
  { 1.00, 0.77, 0.30 },
  { 0.20, 0.85, 1.00 },
  { 1.00, 0.31, 0.75 },
  { 0.60, 0.45, 1.00 },
  friendly = { 0.35, 1.00, 0.55 },
  hostile = { 1.00, 0.35, 0.30 },
  other = { 0.92, 0.95, 1.00 },
}

function ns.Print(text)
  print("|cffffc54dHex|rHUD: " .. text)
end

-- Full name of a unit. WoW Forever characters carry a surname, which UnitName hands back as its second value
-- (on retail that value is the realm, so it is only joined where the client has surnames). Joined with the
-- game's own separator, like Blizzard's frames show it. A secret name comes back as it is.
local HAS_SURNAMES = C_PlayerInfo and C_PlayerInfo.ShouldDisplaySurname ~= nil
local SURNAME_SEP = Constants and Constants.CharacterNameSeparatorConsts
  and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
function ns.FullName(unit)
  local name, surname = UnitName(unit)
  if not HAS_SURNAMES then return name end
  local ok, full = pcall(function()
    if type(name) ~= "string" or type(surname) ~= "string" or surname == "" then return name end
    local tail = SURNAME_SEP .. surname
    if name:sub(-#tail) == tail then return name end -- some units already carry it
    return name .. tail
  end)
  return ok and full or name
end

-- ---------- settings ----------

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      merge(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
  return dst
end

function ns.ResetDB()
  wipe(HexHUDDB)
  merge(HexHUDDB, ns.defaults)
end

-- ---------- events ----------

local handlers = {}
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...)
  -- each handler on its own: one that fails reports its error and the others still run
  for _, fn in ipairs(handlers[event]) do xpcall(fn, geterrorhandler(), event, ...) end
end)

function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return end -- event missing on this client
  end
  table.insert(handlers[event], fn)
end

-- ---------- hex textures ----------

-- A white texture from Media, tinted.
function ns.Tex(parent, layer, file, w, h, r, g, b, a, blend)
  local t = parent:CreateTexture(nil, layer)
  t:SetTexture(ns.MEDIA .. file)
  t:SetSize(w, h or w)
  t:SetPoint("CENTER")
  t:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
  if blend then t:SetBlendMode(blend) end
  return t
end

function ns.Mask(parent, file, target)
  local m = parent:CreateMaskTexture()
  m:SetTexture(ns.MEDIA .. file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  m:SetAllPoints(target)
  target:AddMaskTexture(m)
  return m
end

-- Border texture whose line is about 1 pixel thick at this size.
function ns.HexBorder(size)
  if size < 34 then return "hex_border_s" end
  if size < 64 then return "hex_border" end
  if size < 130 then return "hex_border_l" end
  return "hex_border_xl"
end

-- Stand-alone hexagon with background, sheen and border: indicators, portraits, the minimap.
function ns.HexFrame(parent, size, name)
  local f = CreateFrame("Frame", name, parent)
  f:SetSize(size, size)
  f.bg = ns.Tex(f, "BACKGROUND", "hex", size, size, 0.05, 0.06, 0.09, 0.88)
  f.glow = ns.Tex(f, "BACKGROUND", "hex_glow", size * 1.6, size * 1.6, 1, 1, 1, 0, "ADD")
  f.glow:SetDrawLayer("BACKGROUND", -1)
  local over = CreateFrame("Frame", nil, f)
  over:SetAllPoints()
  over:SetFrameLevel(f:GetFrameLevel() + 5)
  f.over = over
  f.sheen = ns.Tex(over, "ARTWORK", "hex_sheen", size, size, 1, 1, 1, 0.16)
  f.inner = ns.Tex(over, "ARTWORK", "hex_inner", size, size, 1, 1, 1, 0.12)
  f.border = ns.Tex(over, "OVERLAY", ns.HexBorder(size), size, size, 0.36, 0.39, 0.48, 1)
  return f
end

-- Short glow flash, e.g. on a button press.
function ns.AddFlash(tex)
  local ag = tex:CreateAnimationGroup()
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0.95)
  a:SetToAlpha(0)
  a:SetDuration(0.35)
  a:SetSmoothing("OUT")
  ag:SetToFinalAlpha(true)
  return ag
end

-- Slowly pulsing glow (procs).
function ns.AddPulse(tex)
  local ag = tex:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(0.35)
  a:SetToAlpha(1)
  a:SetDuration(0.6)
  a:SetSmoothing("IN_OUT")
  return ag
end

-- ---------- root ----------

-- A plain frame (not secure): it can be moved, scaled and faded at any time, also in combat.
local root = CreateFrame("Frame", "HexHUDRoot", UIParent)
ns.root = root
root:SetSize(820, 260)
root:SetClampedToScreen(true)
root:SetFrameStrata("MEDIUM")
root:SetFrameLevel(10)

-- The mouse click areas (portraits, hexes) are secure buttons on the root, so the root may only be moved or
-- scaled out of combat: a move asked for in combat waits until combat ends.
local positionPending
function ns.ApplyPosition()
  if InCombatLockdown() then
    positionPending = true
    return
  end
  positionPending = nil
  local p = ns.db.pos
  root:ClearAllPoints()
  root:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  root:SetScale(ns.db.scale)
end

-- Drag overlay while the HUD is unlocked.
local mover = CreateFrame("Frame", nil, root, "BackdropTemplate")
mover:SetAllPoints()
mover:SetFrameLevel(root:GetFrameLevel() + 60)
mover:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
mover:SetBackdropColor(1, 0.77, 0.3, 0.08)
mover:SetBackdropBorderColor(1, 0.77, 0.3, 0.8)
mover:EnableMouse(true)
mover:Hide()
local moverText = mover:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
moverText:SetPoint("TOP", 0, -6)

-- controller while unlocked: D-pad nudges the HUD, A or B locks it again
local NUDGE = { PADDUP = { 0, 1 }, PADDDOWN = { 0, -1 }, PADDLEFT = { -1, 0 }, PADDRIGHT = { 1, 0 } }
if mover.EnableGamePadButton then
  mover:EnableGamePadButton(true)
  mover:SetScript("OnGamePadButtonDown", function(_, button)
    local d = NUDGE[button]
    if d then
      if InCombatLockdown() then return end
      local p = ns.NormalizePosition()
      p[3], p[4] = p[3] + d[1] * 5, p[4] + d[2] * 5
      ns.ApplyPosition()
    elseif button == "PAD1" or button == "PAD2" then
      ns.SetLocked(true)
    end
  end)
end

-- Dragging with the mouse snaps to the horizontal center; a thin line shows where the center is.
local SNAP = 24 -- screen pixels
local guide = UIParent:CreateTexture(nil, "OVERLAY")
guide:SetWidth(1)
guide:SetPoint("TOP", UIParent, "TOP")
guide:SetPoint("BOTTOM", UIParent, "BOTTOM")
guide:Hide()

-- Stores the position as "center of the HUD relative to the bottom center of the screen". Returns db.pos.
function ns.NormalizePosition()
  local cx, cy = root:GetCenter()
  if cx then
    local ratio = UIParent:GetEffectiveScale() / root:GetEffectiveScale()
    local mid = UIParent:GetWidth() / 2 * ratio
    ns.db.pos = { "CENTER", "BOTTOM", math.floor(cx - mid + 0.5), math.floor(cy + 0.5) }
  end
  return ns.db.pos
end

local drag
mover:SetScript("OnMouseDown", function()
  if InCombatLockdown() then return end
  local p = ns.NormalizePosition()
  local mx, my = GetCursorPosition()
  drag = { mx = mx, my = my, x = p[3], y = p[4] }
  guide:Show()
end)
mover:SetScript("OnUpdate", function()
  if not drag then return end
  if InCombatLockdown() then -- combat started while dragging: stop here
    drag = nil
    guide:Hide()
    return
  end
  local scale = root:GetEffectiveScale()
  local mx, my = GetCursorPosition()
  local x = drag.x + (mx - drag.mx) / scale
  local y = drag.y + (my - drag.my) / scale
  local snapped = math.abs(x * scale) < SNAP
  if snapped then x = 0 end
  guide:SetColorTexture(1, 0.77, 0.3, snapped and 0.9 or 0.3)
  local p = ns.db.pos
  p[3], p[4] = math.floor(x + 0.5), math.floor(y + 0.5)
  root:ClearAllPoints()
  root:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end)
mover:SetScript("OnMouseUp", function()
  drag = nil
  guide:Hide()
end)

function ns.SetLocked(locked)
  ns.db.locked = locked
  mover:SetShown(not locked)
  if ns.SetConsumablesUnlocked then ns.SetConsumablesUnlocked(not locked) end
  if ns.SetLayersUnlocked then ns.SetLayersUnlocked(not locked) end
  if ns.SetPartyUnlocked then ns.SetPartyUnlocked(not locked) end
  if ns.UpdateFade then ns.UpdateFade() end
end

-- ---------- fading, per element ----------

-- Every part of the HUD has its own fade settings (db.fadeCfg[key]). It shows fully when one of its
-- conditions is true, and at its "faded" opacity otherwise (0 = gone):
--   always    always fully shown
--   hover     the mouse is over it
--   combat    you are in combat
--   target    you have a target
--   casting   you are casting or channeling
--   lb        the left shoulder button (LB / L1) is held
--   select    the Select / View / Share button is held
--   messages  (chat) a person wrote in chat a moment ago
-- delay: seconds an element stays fully shown after its last condition stopped.
-- Controller buttons are read without changing their bindings. The lb and select flags support
-- existing settings and slash commands.
ns.FADE_CONDITIONS = {
  "always", "hover", "combat", "outofcombat", "party", "raid", "target", "casting", "lb", "select", "messages",
}
ns.FADE_BUTTONS = {
  { "PADLSHOULDER", "LB / L1" }, { "PADRSHOULDER", "RB / R1" },
  { "PADLTRIGGER", "LT / L2" }, { "PADRTRIGGER", "RT / R2" },
  { "PADBACK", "Select / View" }, { "PADFORWARD", "Start / Menu" },
  { "PADLSTICK", "LS / L3" }, { "PADRSTICK", "RS / R3" },
  { "PAD1", "A / Cross" }, { "PAD2", "B / Circle" },
  { "PAD3", "X / Square" }, { "PAD4", "Y / Triangle" },
  { "PADDUP", "D-pad Up" }, { "PADDDOWN", "D-pad Down" },
  { "PADDLEFT", "D-pad Left" }, { "PADDRIGHT", "D-pad Right" },
}
ns.FADE_BUTTON_NAMES = {}
for _, choice in ipairs(ns.FADE_BUTTONS) do ns.FADE_BUTTON_NAMES[choice[1]] = choice[2] end
ns.FADE_ELEMENTS = {
  { key = "buttons", name = "Action buttons" },
  { key = "units", name = "Player and target" },
  { key = "minimap", name = "Minimap" },
  { key = "mapbuttons", name = "Minimap buttons" },
  { key = "consumables", name = "Consumables" },
  -- the game's own frames: their alpha is put back every tick in case the game changes it
  { key = "chat", name = "Chat", enforce = true },
  { key = "quests", name = "Quest list", enforce = true },
}

local elements = {}
for _, e in ipairs(ns.FADE_ELEMENTS) do elements[e.key] = { frames = {}, alpha = 1, enforce = e.enforce } end

-- force(): optional per element, true while it must show fully whatever the settings (typing in chat)
function ns.FadeForce(key, fn) elements[key].force = fn end

-- shows an element now, as if one of its conditions had just been true (its delay keeps it up)
function ns.FadePulse(key)
  local e = elements[key]
  if e then e.shownAt = GetTime() end
end

local function KeyDown(key)
  local ok, down = pcall(IsKeyDown, key)
  return ok and down and true or false
end

-- frame: gets the alpha. apply(a): optional, sets the alpha instead. hover: the area that counts as "mouse over".
function ns.FadeRegister(key, frame, apply, hover)
  local e = elements[key]
  e.frames[#e.frames + 1] = { frame = frame, apply = apply, hover = hover or frame }
  if e.alpha < 1 then
    if apply then apply(e.alpha) else frame:SetAlpha(e.alpha) end
  end
end

function ns.FadeUnregister(key, frame)
  local frames = elements[key].frames
  for i = #frames, 1, -1 do
    if frames[i].frame == frame then table.remove(frames, i) end
  end
end

-- A module with its own animation and mouse handling can consume the fade target.
function ns.SetFadeDriver(key, drive, hovered)
  local e = elements[key]
  e.drive, e.hovered = drive, hovered
end

local function Hovered(e)
  if e.hovered then return e.hovered() end
  for _, f in ipairs(e.frames) do
    local h = f.hover
    if h:IsVisible() and h:IsMouseOver(8, -8, -8, 8) then return true end
  end
  return false
end

local function Tick()
  local db = ns.db
  if not db then return end
  local combat = InCombatLockdown() or UnitAffectingCombat("player")
  local target = UnitExists("target")
  local casting = UnitCastingInfo("player") or UnitChannelInfo("player")
  local raid = IsInRaid()
  local party = not raid and IsInGroup()
  local lb, selectHeld = KeyDown("PADLSHOULDER"), KeyDown("PADBACK")
  for _, element in ipairs(ns.FADE_ELEMENTS) do
    local key = element.key
    local e = elements[key]
    local cfg = db.fadeCfg[key]
    local want = 1
    if key == "mapbuttons" and cfg.followMinimap then
      -- Give the mouse time to reach the panel when its launcher reveals it.
      local now = GetTime()
      local hovered = Hovered(e)
      if hovered then e.shownAt = now end
      local recentlyShown = e.shownAt and now - e.shownAt < (cfg.delay or 0)
      want = (hovered or recentlyShown) and 1 or elements.minimap.alpha
    elseif cfg and db.locked and not cfg.always and not (e.force and e.force()) then
      local show = (cfg.combat and combat) or (cfg.outofcombat and not combat)
        or (cfg.party and party) or (cfg.raid and raid)
        or (cfg.target and target) or (cfg.casting and casting) or (cfg.hover and Hovered(e))
        or (cfg.lb and lb) or (cfg.select and selectHeld)
        or (ns.FADE_BUTTON_NAMES[cfg.holdButton] and KeyDown(cfg.holdButton))
      local now = GetTime()
      if show then
        e.shownAt = now
      elseif e.shownAt and now - e.shownAt < (cfg.delay or 0) then
        show = true
      end
      want = show and 1 or (cfg.faded or 0)
    else
      e.shownAt = GetTime()
    end
    if e.drive then
      e.drive(want)
    elseif e.alpha ~= want then
      local step = want > e.alpha and 0.25 or 0.12
      e.alpha = want > e.alpha and math.min(want, e.alpha + step) or math.max(want, e.alpha - step)
      for _, f in ipairs(e.frames) do
        if f.apply then f.apply(e.alpha) else f.frame:SetAlpha(e.alpha) end
      end
    elseif e.enforce then
      -- the game sets these frames' alpha itself now and then (chat fading, the tracker): put ours back
      for _, f in ipairs(e.frames) do
        if not f.apply and math.abs(f.frame:GetAlpha() - e.alpha) > 0.01 then f.frame:SetAlpha(e.alpha) end
      end
    end
  end
end
C_Timer.NewTicker(0.05, Tick)
function ns.UpdateFade() Tick() end

-- ---------- startup ----------

ns.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON then return end
  HexHUDDB = HexHUDDB or {}
  if HexHUDDB.minimapPlacement == nil and HexHUDDB.minimap == false then
    HexHUDDB.minimapPlacement = "corner"
  end
  -- the quest list skin is gone: the quest list is EllesmereUI's, HexHUD only fades it
  HexHUDDB.skinQuests, HexHUDDB.questBackdropOpacity = nil, nil
  -- the full layout (all layers at once) was tried and removed: it did not fit with readable hexes
  HexHUDDB.fullLayout, HexHUDDB.layersPos, HexHUDDB.layerSpots = nil, nil, nil
  -- the pet panels (replacing the game's pet wheels) were removed: the wheels stay the game's
  HexHUDDB.petPanel, HexHUDDB.petSlot = nil, nil
  merge(HexHUDDB, ns.defaults)
  ns.db = HexHUDDB
  ns.InitLocale()
  moverText:SetText(T("HexHUD: drag me (snaps to the center), or nudge with the D-pad. A / B or /hexhud lock when done"))
end)

ns.On("PLAYER_REGEN_ENABLED", function()
  if positionPending then ns.ApplyPosition() end
end)

ns.On("PLAYER_LOGIN", function()
  ns.mapInCorner = ns.db.minimapPlacement == "corner"
  ns.ApplyPosition()
  ns.ApplyUnitPlacement()
  ns.SetLocked(ns.db.locked)
  for _, init in ipairs({ "InitMinimap", "InitButtons", "InitEngine", "InitUnits", "InitParty", "InitAuras", "InitConsumables", "InitCastBar",
    "InitHider", "InitBarSkin", "InitJunkSale", "InitOptions", "InitMapButtons", "InitSelectMap" }) do
    if ns[init] then
      local ok, err = pcall(ns[init])
      if not ok then
        ns.Print(T("|cffff5555%s failed:|r %s"):format(init, tostring(err)))
        if init == "InitButtons" then ns.mirrorFailed = true end -- keep the game's own bar visible then
      end
    end
  end
  ns.UpdateFade()
  if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("HexPad") then
    ns.Print(T("HexPad is enabled too: disable it, both draw the same HUD and HexPad takes over the gamepad buttons."))
  end
end)
