-- HexHUD: HexPad's honeycomb look as a skin over the game's own gamepad UI and Blizzard's frames.
--
-- Rules this addon keeps. HexHUD dresses Blizzard's frames (its textures and masks on them, their own art made
-- transparent, some parts placed anew) and draws its HUD over them; the game keeps their logic, events, secure
-- actions and Edit Mode places. The same with file:line references: HexHUD.md in the working notes (outside the
-- addon), section "Rules the addon keeps".
--
-- What it does to the game's frames, and where (anything else of the game is only read):
--   Core.lua          the fades: SetAlpha on MinimapCluster and on Hider.lua's frames (put back if the game changes)
--   Hider.lua         XP bars: alpha 0 and mouse off; chat, quest list, action bars, BuffFrame, Cooldown Manager
--                     icons: fade alpha; the hidden Cooldown Manager (option hideCooldownTracker): its viewers and
--                     icons alpha 0, the icons' mouse off; chat background: vertex alpha; post-hooks Layout / OnShow
--                     on the viewers
--   Buttons.lua       GamepadMainActionBarFrame: SetScale by HexHUD's size, HookScript OnShow (wakes HexHUD's panel
--                     follower, H11); its PageUnit: alpha 0 under HexHUD's panel; its buttons: hex masks and art,
--                     post-hooks SetShapeToCircle / SetShapeToSquare
--   Engine.lua        own secure header: override bindings to its own buttons, to the game's top bar buttons
--                     (special keys) and stance bar buttons (forms); secure show / hide watchers (own child frames)
--                     on the targeting, possess and shortcut bars and on GamepadRadial; action slots 169-180 (bar 8)
--                     own secure buttons over the cells: a /click macro on the game's top bar buttons (special keys)
--   Binds.lua         action slots written from the bindings tab: gamepad pages, stance bars, 169-180
--   MapKey.lua        priority override binding Select (PADBACK) -> TOGGLEWORLDMAP
--   DesktopBars.lua   keyboard bars: their buttons' "actionpage" attribute (secure state driver), Shift / Ctrl / Alt
--                     override bindings to their buttons
--   Consumables.lua   bag consumables into free slots of the chosen keyboard bar; post-hooks OnShow / OnHide on it
--   BarSkin.lua       keyboard action buttons: hex mask and art, HotKey / Count / Name SetParent to an own frame on
--                     the button, post-hooks Border:Show / Border:Hide; its passes through ns.Guard (H54)
--   ActionAuras.lua   own aura outline frames on the gamepad and keyboard action buttons
--   Units.lua         player, target, focus, boss, target of target and pet frames: their art alpha 0 under HexHUD's,
--                     boss name and level placed anew, ToT portrait art Hide; HookScript OnValueChanged, OnShow,
--                     OnHide, OnSizeChanged; hooksecurefunc PlayerFrame_UpdateStatus (its status texture Hide);
--                     CVar showTargetOfTarget; nameplates: your pet's narrowed, other players' pets alpha 0
--   Party.lua         PartyFrame members: hex portrait, bar masks, name placed anew; hooksecurefunc
--                     PartyFrame.UpdateMemberFrames and each member's UpdateAurasInternal
--   Auras.lua         BuffFrame / DebuffFrame buttons: hex mask and border, their square borders alpha 0
--   CastBar.lua       player, focus and boss cast bars: HexHUD art, text placed anew; HookScript OnShow and
--                     OnEvent. The target's: its regions alpha 0 (the frame's alpha untouched), HookScript OnShow,
--                     OnHide and OnEvent for HexHUD's own copy under its power bar (H56)
--   PlateSkin.lua     nameplate health bar: hex mask and art; nameplate cast bar: placed under it in HexHUD art;
--                     hooksecurefunc on its ApplyStyleAndAnchoring and UpdateAnchors, HookScript OnShow
--   DesktopChrome.lua micro menu and bag buttons (hooksecurefunc BagsBar.UpdateDividers), XP / swing / personal
--                     resource bars, damage meter, Cooldown Manager icons, game menu buttons (hooksecurefunc
--                     GameMenuFrame.Layout / InitButtons): hex masks and art, their own art alpha 0
--   Options.lua       own HexHUD_GameMenuButton in GameMenuFrame: a Layout post-hook moves the buttons under it
--                     down and makes the menu taller; the settings window added to UISpecialFrames
--   Minimap.lua       Minimap: SetMaskTexture (octagon), HookScript OnSizeChanged; compass and day/night art alpha 0
--   Layout.lua        hooksecurefunc on EditModeManagerFrame's layout rename / delete (read only)
--   Ellesmere.lua     hooksecurefunc on EllesmereUI's chat fade API (SetChatAlpha, SetIdleFadeAlpha)
--   MapButtons.lua    other addons' minimap buttons SetParent to HexHUD's tray (not protected ones, not Blizzard's)
--
-- Never, in or out of combat:
--   * SetScript, UnregisterEvent / UnregisterAllEvents on game frames, game functions or methods replaced, fields
--     written into game frames: hooks are post-hooks only (hooksecurefunc, HookScript)
--   * the game's layout run from addon code (ApplyStyleAndAnchoring, UpdateAnchors): see secret values below
--   * Blizzard's windows and menus opened or closed from addon code in the Gamepad UI: no MenuUtil menu, no
--     spellbook (Binds.lua), the game menu is not closed (Options.lua), HexHUD's windows do not go through
--     Blizzard's panel system (Nav.lua), the world map toggles by the game's own TOGGLEWORLDMAP binding (MapKey.lua)
--   * the game's chat functions (FCF_SetWindowAlpha) called from addon code (Hider.lua)
--
-- In combat:
--   * allowed on game frames: SetAlpha, colors, new textures and masks (the glows, the buffs, nameplates; on a
--     nameplate also an own overlay frame), the PlayerFrame status texture's Hide, and placing nameplate parts
--     that are not protected (PlateSkin.lua and Units.lua check IsProtected); the secure handlers (state drivers,
--     snippets) work as always
--   * the rest runs at load or waits for combat to end (InCombatLockdown checks): SetScale, SetPoint, SetSize,
--     SetParent, Hide, EnableMouse and new frames on other game frames; bindings set from Lua, PlaceAction /
--     PickupAction, SetCVar; moving or scaling the HUD root (its click areas are secure buttons)
--
-- Secret values and errors in hooks (H29):
--   * the client keeps some data secret from addons: a cast's interrupt status, other units' spell data, at times
--     UnitPower. A test on a secret value (if, and / or, a comparison) is an error: check it with issecretvalue
--     first, and hand it only to API that takes secret values (SetVertexColorFromBoolean, SetAlphaFromBoolean)
--   * an error repeated in a hook on a game frame (each event) opens the game's "too many errors" popup; its
--     gamepad handling runs on the tainted path and the game blocks protected calls (ADDON_ACTION_FORBIDDEN:
--     SetPreferredGamepadInteractTarget). Code in hooks on game frames cannot error, or turns itself off after
--     its first error (CastCall, PlateSkin.lua)
--   * the other hooks on game frames that can fail, and the events and timers that change game frames, run through
--     ns.Guard (Core.lua): reason in HexHUDDB.hookFailures (the session before: hookFailuresBefore), listed by
--     /hexhud dump
--   * a secret size, place or scale of a game frame (ns.AnySecret) skips that layout pass: the next one tries again
--   * a stopped Sync (Engine, MapKey) gives the keys back to the game; no frame level (H51) or strata (H52) is set
--     from a secret one; a game button with a secret level is skinned on a later pass, before anything is made (H52)
--   * a secret alpha of a game frame is not compared: where HexHUD only puts its own alpha back, it sets it all the
--     same; where it keeps the game's alpha to give back, it keeps none and leaves that part as it is (H47). Once
--     one is kept, a secret read hides that part all the same and leaves the kept alpha as it is (H48)
--   * a secret shown state of a game region is not tested: ns.ShownNotSecret counts it as hidden for that pass
--     (H48). SetShown takes none from addon code: HexHUD's part that follows such a region is shown and its alpha
--     follows the state (SetAlphaFromBoolean: Party.lua, Units.lua, Minimap.lua, DesktopChrome.lua); a part whose
--     alpha is the fades' is left as it is that pass, and the gamepad panel keeps the bar's last readable visibility
--     (H49). Where "hidden" would make a part blink or go, it keeps the last readable state (hover) or counts as
--     shown (native fades, tracker windows, aura outlines; a window that may be open keeps the gamepad's keys) (H50)
--   * the game's layout called from addon code writes fields that the game reads later with secret values
--   * an action slot changed by addon code (PlaceAction, PickupAction): ACTIONBAR_SLOT_CHANGED is a synchronous
--     event, so what the game's gamepad bar writes then stays HexHUD's; a HUD cell lets the game do it (secure
--     buttons and wraps, Engine.lua, H57, H59); the bindings window and the consumables button still do it (H58)
--   * the cause is in HexHUDDB.gamepadFailures (Config.lua): the bottom of the saved stack
--
-- Work each frame and on frequent events (H11):
--   * an OnUpdate runs only while it has something to do: its frame hides itself and is shown again by what
--     changes that (Buttons.lua: the panel's follower, ns.WakeGamepadPanel; Hider.lua; Nav.lua)
--   * a unit event wanted for a few units: RegisterUnitEvent on a frame of its own, not ns.On (events below)
--   * code run on each redraw or tick makes no closures or tables (Buttons.lua: Try; Config.lua: InputState)
--
-- Files (load order of HexHUD.toc)
--   Core.lua          settings, events, the fades, hex texture helpers, the root frame, moving
--   OptionsLocale.lua texts by key (ns.OptionsText) for every file after it: the language tables, the language
--                     chosen (db.optionsLanguage); a missing text falls back to English, then to the key
--   Locale-enUS.lua   English texts; a new language is one more such file, listed here and in the .toc
--   Locale-ruRU.lua   Russian texts
--   Layout.lua        sizes and positions (same numbers as HexPad), unit placement, Edit Mode layout copies
--   Hider.lua         the game's frames made transparent or faded: XP bars, chat, quest list, bars, buffs, cooldowns
--   Buttons.lua       the game's gamepad buttons in the hex look, and HexHUD's own gamepad panels over them
--   Engine.lua        HexHUD's gamepad panels by target: secure override bindings, pages, forms, the slot pool, the
--                     cells' mouse
--   Units.lua         HexHUD art on Blizzard's player, target, focus, boss, ToT and pet frames; pet nameplates
--   Party.lua         the game's party frames (PartyFrame) in the same look
--   Auras.lua         target auras, target info tooltip, hexagon look for the player buffs
--   ActionAuras.lua   outline on action buttons: the action's buff or debuff up (with its time left) or missing
--   DesktopBars.lua   page rules for the keyboard action bars (modifiers, mouse-over, target)
--   BarSkin.lua       hexagon look for the standard action bars without the Gamepad UI
--   DesktopChrome.lua HexHUD look for the micro menu, bags, game menu, status bars, damage meter, cooldown icons
--   PlateSkin.lua     HexHUD look for the nameplates' health and cast bars, target and quest marks
--   Consumables.lua   place bag consumables on a native keyboard bar
--   JunkSale.lua      sells grey junk at vendors
--   Minimap.lua       octagon look for the game's minimap, XP ring, dragging HexHUD's minimap buttons
--   CastBar.lua       HexHUD look for Blizzard's player, focus and boss cast bars; the target's: HexHUD's own copy
--   Config.lua        /hexhud commands, the diagnostic dump, reports of blocked actions (gamepadFailures)
--   Nav.lua           gamepad navigation in HexHUD's windows
--   Options.lua       the settings window, its game menu and minimap buttons
--   Binds.lua         the bindings tab: spells and macros onto HexHUD's panels and the forms' slots
--   GlowOptions.lua   the glow tab: resource glow rules per spell, the glow's look
--   MapButtons.lua    addon minimap buttons collected next to the map
--   MapKey.lua        Select opens the world map
--   Ellesmere.lua     shows / hides EllesmereUI's chat with HexHUD's fade settings

local ADDON, ns = ...
_G[ADDON] = ns
ns.isRetail = ADDON == "HexHUDRetail"
-- the SavedVariables table of this build (its .toc); /hexhud dump names it in its lines
ns.SAVED_KEY = ns.isRetail and "HexHUDRetailDB" or "HexHUDDB"
local savedKey = ns.SAVED_KEY

ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

ns.defaults = {
  pos = { "CENTER", "BOTTOM", 0, 130 },
  scale = 1.3,
  locked = true,
  gamepadScale = 1,
  gamepadBorderColor = "purple",
  gamepadPanelLayout = "single",
  gamepadPanelSpots = {},
  gamepadCustomProfiles = {},
  classSpots = {},
  optionsLanguage = "auto",
  hideGamepadPanelLabels = false,
  units = true,         -- player and target frames
  unitPlacement = "top", -- top, middle (beside the minimap), or bottom
  gamepadLayoutCopies = {}, -- native Edit Mode copies and their HexHUD button layout
  pet = true,           -- small pet portrait above the player (Blizzard's pet frame hides with the player frame)
  comboPoints = true,   -- combo points above the target's health bar
  targetCast = true,    -- HexHUD look for the game's target, focus and boss cast bars (CastBar.lua, with units on);
                        -- the nameplate's cast bar goes with plateSkin (PlateSkin.lua)
  targetAuras = true,   -- the target's debuffs and buffs below its power bar, or above with "Buffs on top" (H55)
  targetAuraFilter = "all",
  targetInfo = true,    -- the target's tooltip text (level, class, guild, quests) under its portrait
  targetInfoScale = 1,  -- text size of that panel
  skinBuffs = true,     -- the game's own player buffs and debuffs drawn as hexagons (they keep working as before)
  consumBandages = false, -- ... with bandages
  consumScrolls = false,  -- ... with scrolls
  autoSellJunk = false,  -- sell poor-quality vendor trash when opening a merchant
  optionsScale = 1,     -- size of the settings window (/hexhud)
  bindsTopRank = true,  -- the binds window lists only the highest rank of each spell
  selectMap = true,     -- Select opens / closes the world map while no other window is open
  partyFrames = true,   -- party frames in HexHUD's look (when the game's party frames are not raid-style)
  skinBars = true,      -- hexagon look for the standard action bars when the Gamepad UI is off
  desktopBars = { bars = {} },
  layoutOffsets = {},
  plateSkin = true,
  styleDesktopChrome = true,
  skinCooldownIcons = true,
  resourceGlow = {},
  glowStyle = "retail", -- look of the proc and resource rule glows: retail, sparks or simple (Buttons.lua)
  actionAuraKinds = {},
  actionAuraCombat = {},
  auraAutoReport = false, -- the aura report after combat: off unless chosen (owner's decision; a saved choice stays)
  consumableActionBar = 0, -- native action bar with the placement button (0 = off)
  mapButtonTray = true, -- collect addon buttons next to the minimap
  mapButtonAngles = {}, -- angles around the minimap rim, in radians
  xpRing = true,        -- XP as a ring around the minimap
  coords = true,        -- coordinates below the minimap
  castBar = true,       -- HexHUD look for the game's own player cast bar (CastBar.lua)
  -- game frames made transparent while HexHUD draws the same thing (Hider.lua)
  hide = {
    xpBar = false,      -- the XP / reputation bars at the bottom
  },
  -- the game's Cooldown Manager made invisible, its icons without tooltips (Hider.lua). It stays on and shown: the
  -- outlines on the buttons read aura times from it (ActionAuras.lua). Off by default (owner's decision)
  hideCooldownTracker = false,
  hideChatBg = true,    -- no background behind the chat windows
  petPlate = true,      -- your pet's nameplate made narrower (outside dungeons)
  petPlateWidth = 70,   -- its width
  hideOtherPets = true, -- other players' pets get no nameplate (outside dungeons)
  fadeCfg = {
    actionbars = { always = true, hover = true, faded = 0.7, delay = 2 },
    units = { always = true, hover = true, combat = true, target = true, casting = false, faded = 0.7, delay = 2 },
    minimap = { always = true, hover = false, combat = false, target = false, casting = false, faded = 0.7, delay = 2 },
    -- the game's chat and quest list: hidden, shown while LB is held or the mouse is over them; the chat also
    -- for a few seconds after a message from a person (whisper, party, raid, guild) and while you type
    chat = { always = false, hover = true, lb = true, messages = true, faded = 0, delay = 6 },
    quests = { always = false, hover = true, lb = true, faded = 0, delay = 2 },
    buffs = { always = true, hover = true, faded = 0, delay = 2 },
    cooldowns = { always = true, hover = true, faded = 0, delay = 2 },
  },
}

ns.COOLDOWN_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer", "EssentialCooldownViewer", "UtilityCooldownViewer" }

-- Layer and target colors used by the binding editor.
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

function ns.IsGamepadUIMode()
  if ns.isRetail then return false end
  if InputUtil and InputUtil.IsGamepadUIEnabled then
    local ok, enabled = pcall(InputUtil.IsGamepadUIEnabled)
    if ok and type(enabled) == "boolean" and not (issecretvalue and issecretvalue(enabled)) then return enabled end
  end
end

-- ---------- events ----------

-- Events for every handler that wants them. A unit event wanted for a few units only is not registered here: its
-- module registers it with RegisterUnitEvent on a frame of its own, so the client does not send it every unit's
-- (nameplates, group) (H11).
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

-- ---------- hooks on game frames ----------

-- A hook on a game frame runs on the game's events: an error there repeats on every one of them, and a burst of
-- errors opens the game's "too many errors" popup, whose gamepad handling then runs on the tainted path (H29).
-- ns.Guard(name, fn, onStop) returns the hook to install: it runs fn in a pcall. The first error turns off every
-- hook guarded under this name until /reload, keeps the reason in HexHUDDB.hookFailures[name] and prints one line.
-- hookFailures holds this session's stops only: at the next load (/reload or login) they move to
-- hookFailuresBefore, replacing the ones there (ADDON_LOADED below), and /hexhud dump lists both apart. onStop
-- (optional) gives a game frame its own look back: each one given under the name runs once when it stops, or at
-- once when the name has already stopped.
local guardStopped, guardStops = {}, {}

local function StopGuard(name, err)
  guardStopped[name] = true
  local reason = tostring(err)
  if ns.db then
    if type(ns.db.hookFailures) ~= "table" then ns.db.hookFailures = {} end
    ns.db.hookFailures[name] = { time = date("%Y-%m-%d %H:%M:%S"), reason = reason }
  end
  for _, onStop in ipairs(guardStops[name] or {}) do pcall(onStop) end
  guardStops[name] = nil
  ns.Print(name .. " stopped: " .. reason)
end

function ns.Guard(name, fn, onStop)
  if onStop then
    if guardStopped[name] then
      pcall(onStop)
    else
      guardStops[name] = guardStops[name] or {}
      table.insert(guardStops[name], onStop)
    end
  end
  return function(...)
    if guardStopped[name] then return end
    local ok, err = pcall(fn, ...)
    if not ok then StopGuard(name, err) end
  end
end

-- True when one of the values is secret. The client may keep a game frame's size, place or scale secret from
-- addons: such a value cannot be tested, compared or counted with, so the caller skips that pass and keeps its
-- last layout; the next call tries again.
function ns.AnySecret(...)
  if not issecretvalue then return false end
  for i = 1, select("#", ...) do
    if issecretvalue((select(i, ...))) then return true end
  end
  return false
end

-- True when the game's region is shown and the client does not keep that secret. A secret shown state (an
-- indicator the game shows by secret data) cannot be tested: it counts as hidden for that pass, the next one reads
-- it again (H48).
function ns.ShownNotSecret(region)
  local shown = region:IsShown()
  if ns.AnySecret(shown) then return false end
  return shown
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
  if ns.RefreshMinimapLayout then ns.RefreshMinimapLayout() end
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
mover:SetScript("OnShow", function() moverText:SetText(ns.OptionsText("HUD_MOVE_HINT")) end)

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
  if ns.RefreshMinimapLayout then ns.RefreshMinimapLayout() end
end)

function ns.SetLocked(locked)
  if not locked and ns.IsLayoutEditing and ns.IsLayoutEditing() then return end
  if not locked and not (type(ns.db.engine) == "table" and ns.db.engine.enabled) then locked = true end
  ns.db.locked = locked
  mover:SetShown(not locked)
  if ns.SetLayersUnlocked then ns.SetLayersUnlocked(not locked) end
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
-- names: keys of the locale tables (OptionsLocale.lua), or the buttons' own names, which pass through as they are
ns.FADE_BUTTONS = {
  { "PADLSHOULDER", "LB / L1" }, { "PADRSHOULDER", "RB / R1" },
  { "PADLTRIGGER", "LT / L2" }, { "PADRTRIGGER", "RT / R2" },
  { "PADBACK", "Select / View" }, { "PADFORWARD", "Start / Menu" },
  { "PADLSTICK", "LS / L3" }, { "PADRSTICK", "RS / R3" },
  { "PAD1", "FADE_PAD_A" }, { "PAD2", "FADE_PAD_B" },
  { "PAD3", "FADE_PAD_X" }, { "PAD4", "FADE_PAD_Y" },
  { "PADDUP", "FADE_PAD_UP" }, { "PADDDOWN", "FADE_PAD_DOWN" },
  { "PADDLEFT", "FADE_PAD_LEFT" }, { "PADDRIGHT", "FADE_PAD_RIGHT" },
}
ns.FADE_BUTTON_NAMES = {}
for _, choice in ipairs(ns.FADE_BUTTONS) do ns.FADE_BUTTON_NAMES[choice[1]] = choice[2] end
ns.FADE_ELEMENTS = {
  { key = "units", name = "Player and target" },
  { key = "actionbars", name = "Action bars", enforce = true },
  { key = "minimap", name = "Minimap" },
  -- the game's own frames: their alpha is put back every tick in case the game changes it
  { key = "chat", name = "Chat", enforce = true },
  { key = "quests", name = "Quest list", enforce = true },
  { key = "buffs", name = "Player buffs", enforce = true },
  { key = "cooldowns", name = "Cooldown tracker", enforce = true },
}

local elements = {}
for _, e in ipairs(ns.FADE_ELEMENTS) do elements[e.key] = { frames = {}, alpha = 1, enforce = e.enforce } end

-- force(): optional per element, true while it must show fully whatever the settings (typing in chat)
function ns.FadeForce(key, fn) elements[key].force = fn end

-- hidden(): optional per element, true while it stays at alpha 0 whatever its conditions (the hidden Cooldown
-- Manager, Hider.lua); force() still shows it
function ns.FadeHide(key, fn) elements[key].hidden = fn end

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

-- A game frame's visibility (native bars, Minimap), or its mouse-over when its anchor is secret, can be secret: a
-- test on one would stop every fade (ns.Guard "fades", H29). That frame then keeps the hover of its last readable
-- pass, so nothing blinks; the next pass reads it again (H50).
local function Hovered(e)
  if e.hovered then return e.hovered() end
  for _, f in ipairs(e.frames) do
    local h = f.hover
    local visible = h:IsVisible()
    if not ns.AnySecret(visible) then
      local over = visible and h:IsMouseOver(8, -8, -8, 8)
      if not ns.AnySecret(over) then f.wasHovered = over and true or false end
    end
    if f.wasHovered then return true end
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
    local want, hidden = 1, false
    if e.hidden and e.hidden() and not (e.force and e.force()) then
      want, hidden = 0, true
    elseif cfg and db.locked and not cfg.always and not (e.force and e.force())
      and not (key == "units" and ns.IsLayoutEditing and ns.IsLayoutEditing()) then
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
      -- a hidden element goes at once: it is not seen fading out after a /reload or after Edit Mode
      local step = hidden and 1 or (want > e.alpha and 0.25 or 0.12)
      e.alpha = want > e.alpha and math.min(want, e.alpha + step) or math.max(want, e.alpha - step)
      for _, f in ipairs(e.frames) do
        if f.apply then f.apply(e.alpha) else f.frame:SetAlpha(e.alpha) end
      end
    elseif e.enforce then
      -- the game sets these frames' alpha itself now and then (chat fading, the tracker): put ours back. A secret
      -- alpha cannot be compared (H29): ours is set all the same
      for _, f in ipairs(e.frames) do
        if f.apply then
          f.apply(e.alpha)
        else
          local alpha = f.frame:GetAlpha()
          if ns.AnySecret(alpha) or math.abs(alpha - e.alpha) > 0.01 then f.frame:SetAlpha(e.alpha) end
        end
      end
    end
  end
end
-- The fades run 20 times a second on the game's frames: through ns.Guard, an error stops them instead of repeating
-- (H29). Then every part is shown fully: the game's frames get their own alpha back (Hider.lua), a fade driver 1.
local function ShowAllFaded()
  for _, e in pairs(elements) do
    e.alpha = 1
    if e.drive then pcall(e.drive, 1) end
    for _, f in ipairs(e.frames) do
      if f.apply then pcall(f.apply, 1) else pcall(f.frame.SetAlpha, f.frame, 1) end
    end
  end
end
local GuardedTick = ns.Guard("fades", Tick, ShowAllFaded)
C_Timer.NewTicker(0.05, GuardedTick)
function ns.UpdateFade() GuardedTick() end

-- ---------- startup ----------

ns.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON then return end
  local db = _G[savedKey] or {}
  -- the quest list skin is gone: the quest list is EllesmereUI's, HexHUD only fades it
  db.skinQuests, db.questBackdropOpacity = nil, nil
  -- the full layout (all layers at once) was tried and removed: it did not fit with readable hexes
  db.fullLayout, db.layersPos, db.layerSpots = nil, nil, nil
  -- the pet panels (replacing the game's pet wheels) were removed: the wheels stay the game's
  db.petPanel, db.petSlot = nil, nil
  -- Old profiles hid the native bars while the addon drew replacements.
  if db.desktopProgress ~= nil and type(db.hide) == "table" then db.hide.xpBar = false end
  db.desktopProgress = nil
  if db.consumableActionBar == nil then db.consumableActionBar = db.foodActionBar end
  db.foodActionBar = nil
  db.minimapShape = nil
  db.hideGamepadShoulders = nil
  db.skinCooldowns = nil
  db.bindsScale = nil
  if type(db.fadeCfg) == "table" then db.fadeCfg.mapbuttons = nil end
  if db.visibilityPart == "mapbuttons" then db.visibilityPart = "minimap" end
  -- 1.1 kept the language in db.language ("auto", "en", "ru"): it moves to optionsLanguage unless a language is
  -- chosen there already; dropped after, so "auto" chosen later stays
  local oldLanguage = ({ en = "enUS", ru = "ruRU" })[db.language]
  if oldLanguage and (db.optionsLanguage == nil or db.optionsLanguage == ns.defaults.optionsLanguage) then
    db.optionsLanguage = oldLanguage
  end
  db.language = nil
  -- 1.x let the player pick the controller glyphs (/hexhud glyphs, /hexhud icons); 2.0 has no way to change them:
  -- an old choice is dropped, the glyphs follow the controller (H66)
  db.glyphs, db.glyphStyle = nil, nil
  -- H63 kept the enemy / ally panels on unless engine.panelOff said so; they are off unless engine.panelOn (H64)
  if type(db.engine) == "table" then db.engine.panelOff = nil end
  -- the hooks ns.Guard stopped: one session back is kept. The last session's move to hookFailuresBefore (older ones
  -- are dropped) and this one's start empty, before ns.db is set: StopGuard writes only through ns.db
  db.hookFailuresBefore = type(db.hookFailures) == "table" and db.hookFailures or nil
  db.hookFailures = {}
  merge(db, ns.defaults)
  _G[savedKey], ns.db = db, db
end)

ns.On("PLAYER_REGEN_ENABLED", function()
  if positionPending then ns.ApplyPosition() end
end)

ns.On("PLAYER_LOGIN", function()
  ns.mapInCorner = true
  ns.ApplyPosition()
  ns.ApplyUnitPlacement()
  ns.SetLocked(ns.db.locked)
  for _, init in ipairs({ "InitMinimap", "InitNativeGamepadSkin", "InitEngine", "InitUnits", "InitParty", "InitAuras", "InitConsumables", "InitCastBar",
    "InitHider", "InitDesktopBars", "InitBarSkin", "InitActionAuras", "InitDesktopChrome", "InitPlateSkin", "InitJunkSale", "InitOptions", "InitMapButtons",
    "InitSelectMap", "InitGamepadLayoutCopies" }) do
    if ns[init] then
      local ok, err = pcall(ns[init])
      if not ok then
        ns.Print(ns.OptionsText("MSG_INIT_FAILED"):format(init, tostring(err)))
      end
    end
  end
  ns.UpdateFade()
  if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("HexPad") then
    ns.Print(ns.OptionsText("MSG_HEXPAD_CONFLICT"))
  end
end)
