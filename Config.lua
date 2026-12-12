-- /hexhud chat commands, and /hexhud dump: a report of what HexHUD sees of the game's gamepad bar and of the hooks
-- stopped on an error, in this session and in the one before the last /reload or login (also saved in the
-- SavedVariables file as HexHUDDB.dump, so it can be read after logging out).

local ADDON, ns = ...
local T = ns.OptionsText

local gamepadTrace = {}
local traceSession = date("%Y-%m-%d %H:%M:%S")

local function TraceValue(value)
  if issecretvalue and issecretvalue(value) then return "secret" end
  local kind = type(value)
  if kind == "string" or kind == "number" or kind == "boolean" then return tostring(value) end
  return kind == "nil" and "-" or kind
end

function ns.TraceGamepad(event, ...)
  if ns.isRetail then return end
  local args = { event }
  for i = 1, select("#", ...) do args[#args + 1] = TraceValue(select(i, ...)) end
  local message = table.concat(args, " ")
  local previous = gamepadTrace[#gamepadTrace]
  if previous and previous.message == message then return end
  if #gamepadTrace == 40 then table.remove(gamepadTrace, 1) end
  gamepadTrace[#gamepadTrace + 1] = { time = GetTime(), message = message }
end

local function ReadGamepadValue(func, ...)
  if not func then return "unavailable" end
  local ok, value = pcall(func, ...)
  return ok and TraceValue(value) or "unavailable"
end

-- One concatenation, no table: the input trace reads this 10 times a second (H11). An unchanged state is the
-- same string as before, which Lua keeps only once.
local function InputState()
  local mode = GamepadMode
  return "RB=" .. ReadGamepadValue(IsKeyDown, "PADRSHOULDER")
    .. " LB=" .. ReadGamepadValue(IsKeyDown, "PADLSHOULDER")
    .. " targeting=" .. ReadGamepadValue(mode and mode.IsTargetingModifierDown)
    .. " targetingVisual=" .. ReadGamepadValue(mode and mode.HasTargetingModifierVisualState)
    .. " menu=" .. ReadGamepadValue(GameMenuFrame and GameMenuFrame.IsShown, GameMenuFrame)
    .. " panel=" .. TraceValue(ns.EngineView and ns.EngineView())
end

local function VariableOrigin(owner, key)
  if not (owner and issecurevariable) then return "unavailable" end
  local ok, secure, addon = pcall(issecurevariable, owner, key)
  if not ok then return "unavailable" end
  return secure and "secure" or ("tainted: " .. TraceValue(addon))
end

local function GamepadFailureState()
  local pu, main = ns.GamepadPageUnit()
  local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
  local stack = manager and manager.bindingSetStack
  local snapshot = {
    input = InputState(),
    page = TraceValue(pu and pu.PageTracker and pu.PageTracker.currentPage),
    layer = TraceValue(pu and ns.BarLayer(pu.activeBar, pu)),
    savedLayout = TraceValue(ns.db.gamepadPanelLayout),
    appliedLayout = TraceValue(ns.GetGamepadPanelLayout and ns.GetGamepadPanelLayout()),
    customPanel = TraceValue(ns.EngineView and ns.EngineView()),
    coreBindingsOnly = ReadGamepadValue(manager and manager.IsOnlyCoreBindingSetActive, manager),
    rbBinding = ReadGamepadValue(GetBindingAction, "PADRSHOULDER", true),
    taint = {
      preferredInteract = VariableOrigin(_G, "SetPreferredGamepadInteractTarget"),
      updateInteract = VariableOrigin(main, "UpdateInteractIcons"),
      activeBar = VariableOrigin(pu, "activeBar"),
      currentPage = VariableOrigin(pu and pu.PageTracker, "currentPage"),
      bindingStack = VariableOrigin(manager, "bindingSetStack"),
      coreBindingActive = VariableOrigin(manager, "currentCoreBindingActive"),
      assumeCoreBindings = VariableOrigin(manager, "assumeCoreBindingsUsable"),
    },
    bindingSets = {},
  }
  if type(stack) == "table" and not (issecretvalue and issecretvalue(stack)) then
    for i = 1, math.min(#stack, 8) do
      local set = stack[i]
      snapshot.bindingSets[i] = {
        name = TraceValue(set and set.name),
        origin = VariableOrigin(stack, i),
        treatAsCore = TraceValue(set and set.treatBindsAsCore),
        treatAsCoreOrigin = VariableOrigin(set, "treatBindsAsCore"),
      }
    end
  end
  return snapshot
end

local function SaveGamepadFailure(event, func, stack)
  if not ns.db then return end
  local reports = ns.db.gamepadFailures
  if type(reports) ~= "table" then
    reports = {}
    ns.db.gamepadFailures = reports
  end
  local version, build = GetBuildInfo()
  local now = date("%Y-%m-%d %H:%M:%S")
  local latest = reports[#reports]
  if type(latest) == "table" and latest.session == traceSession and latest.event == event and latest.stack == stack then
    latest.count = (latest.count or 1) + 1
    latest.lastSeen = now
    return
  end

  if #reports >= 4 then table.remove(reports, 1) end
  local report = { version = version, build = build, session = traceSession, time = now,
    clock = GetTime(), event = event, func = func, stack = stack, count = 1, trace = {} }
  reports[#reports + 1] = report
  for i, entry in ipairs(gamepadTrace) do report.trace[i] = entry end
  local ok, snapshot = pcall(GamepadFailureState)
  if ok then report.state = snapshot else report.snapshotError = TraceValue(snapshot) end
  return true
end

if not ns.isRetail then
  for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_SOFT_ENEMY_CHANGED", "PLAYER_SOFT_INTERACT_CHANGED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    ns.On(event, function(name) ns.TraceGamepad(name) end)
  end
  -- The input state, 10 times a second in the Gamepad UI, always on: the last 40 changes go into the report of a
  -- blocked gamepad action (SaveGamepadFailure, H29), which cannot be foreseen. It only reads, through ns.Guard
  -- (Core.lua): an error stops it instead of repeating (H11).
  ns.On("PLAYER_LOGIN", function()
    local previous
    C_Timer.NewTicker(0.1, ns.Guard("input trace", function()
      if ReadGamepadValue(InputUtil and InputUtil.IsGamepadUIEnabled) ~= "true" then
        previous = nil
        return
      end
      local state = InputState()
      if state ~= previous then
        previous = state
        ns.TraceGamepad("input", state)
      end
    end))
  end)
end

-- settings that only take effect after a /reload
local RELOAD_TOGGLES = {
  units = "units", xp = "xpRing",
  castbar = "castBar", pet = "pet", combo = "comboPoints", tcast = "targetCast",
  auras = "targetAuras", buffskin = "skinBuffs",
  mapbuttontray = "mapButtonTray", barskin = "skinBars", party = "partyFrames",
}
if ns.isRetail then RELOAD_TOGGLES.coords = "coords" end
-- Which optional item types the placement button adds.
local CONSUM_TOGGLES = { bandages = "consumBandages", scrolls = "consumScrolls" }
-- game frames that are made transparent (Hider.lua): immediate
local HIDE_TOGGLES = { xpbar = "xpBar" }
ns.RESOURCE_GLOW_POWERS = {
  { "combo", 4, "GLOW_POWER_COMBO" }, { "holy", 9, "GLOW_POWER_HOLY" },
  { "shards", 7, "GLOW_POWER_SHARDS" }, { "energy", 3, "GLOW_POWER_ENERGY" },
  { "rage", 1, "GLOW_POWER_RAGE" }, { "focus", 2, "GLOW_POWER_FOCUS" }, { "mana", 0, "GLOW_POWER_MANA" },
}
local POWERS = {}
for _, resource in ipairs(ns.RESOURCE_GLOW_POWERS) do POWERS[resource[1]] = resource[2] end
local GetGlowSpellPowerCost = (C_Spell and C_Spell.GetSpellPowerCost) or _G.GetSpellPowerCost

local function ReadableNumber(value)
  return type(value) == "number" and not (issecretvalue and issecretvalue(value))
end

function ns.GetSuggestedGlowPower(spellID)
  local primary = UnitPowerType("player")
  if not ReadableNumber(primary) then primary = nil end
  local _, class = UnitClass("player")
  local legacyCombo = GetComboPoints and (class == "ROGUE" or (class == "DRUID" and primary == POWERS.energy))
  local spellPowers = {}
  if spellID and GetGlowSpellPowerCost then
    local ok, costs = pcall(GetGlowSpellPowerCost, spellID)
    if ok and type(costs) == "table" and not (issecretvalue and issecretvalue(costs)) then
      for _, cost in ipairs(costs) do
        if type(cost) == "table" and not (issecretvalue and issecretvalue(cost)) and ReadableNumber(cost.type) then
          if (ReadableNumber(cost.cost) and cost.cost > 0) or (ReadableNumber(cost.minCost) and cost.minCost > 0) then
            spellPowers[cost.type] = true
          end
        end
      end
    end
  end

  local primarySupported, firstAvailable
  for _, resource in ipairs(ns.RESOURCE_GLOW_POWERS) do
    local power = resource[2]
    local max = UnitPowerMax("player", power)
    if power == primary or (ReadableNumber(max) and max > 0) or (power == POWERS.combo and legacyCombo) then
      if spellPowers[power] then return power end
      if power == primary then primarySupported = true end
      firstAvailable = firstAvailable or power
    end
  end
  return primarySupported and primary or firstAvailable or POWERS.mana
end

function ns.SetResourceGlowRule(spellID, count, power)
  local existing = ns.db.resourceGlow[spellID]
  ns.db.resourceGlow[spellID] = count and {
    count = count,
    power = power or (existing and existing.power) or ns.GetSuggestedGlowPower(spellID),
  } or nil
  if ns.UpdateGamepadResourceGlow then ns.UpdateGamepadResourceGlow() end
end

local function onoff(v) return T(v and "HELP_ON" or "HELP_OFF") end

-- "auto | en | ru": the words /hexhud language takes for the registered languages (LanguageChoice below)
local function LanguageWords()
  local words = { "auto" }
  for _, choice in ipairs(ns.OptionsLanguages()) do words[#words + 1] = choice[1]:sub(1, 2):lower() end
  return table.concat(words, " | ")
end

local function Help()
  local db = ns.db
  ns.Print(T("HELP_TITLE"))
  print(T("HELP_OPEN"))
  print(T("HELP_BARS"))
  if ns.BuildGlowOptions then print(T("HELP_GLOW")) end
  print(T("HELP_GLOW_RULE"))
  print("  /hexhud targetauras all|debuffs|mine")
  if ns.PrintAuraCombat then print(T("HELP_AURADEBUG")) end
  print(T("HELP_LOCK"):format(T(db.locked and "HELP_LOCKED" or "HELP_UNLOCKED")))
  print(T("HELP_SCALE"):format(db.scale))
  print(T("HELP_UNIT_POSITION"))
  print(T("HELP_FADE"))
  print(T("HELP_SHOW_TITLE"))
  print(T("HELP_SHOW"))
  print(T("HELP_SHOW_PARTS"))
  print(T("HELP_SHOW_CONDITIONS"))
  print(T("HELP_SHOW_BUTTON"))
  print(T("HELP_FADED_DELAY"))
  print(T("HELP_CHAT_BG"):format(onoff(not db.hideChatBg)))
  print(T("HELP_NAMEPLATES"))
  print(T("HELP_PET_PLATE"):format(onoff(db.petPlate)))
  print(T("HELP_PET_WIDTH"):format(db.petPlateWidth))
  print(T("HELP_OTHER_PETS"):format(onoff(not db.hideOtherPets)))
  print(T("HELP_HIDDEN_FRAMES"))
  print(T("HELP_XP_BAR"):format(onoff(db.hide.xpBar)))
  print(T("HELP_CDM"):format(onoff(db.hideCooldownTracker)))
  print(T("HELP_MODULES"))
  print("    units " .. onoff(db.units)
    .. ", xp " .. onoff(db.xpRing) .. (ns.isRetail and (", coords " .. onoff(db.coords)) or "")
    .. ", castbar " .. onoff(db.castBar) .. ", pet " .. onoff(db.pet) .. ", combo " .. onoff(db.comboPoints)
    .. ", tcast " .. onoff(db.targetCast) .. ", auras " .. onoff(db.targetAuras)
    .. ", buffskin " .. onoff(db.skinBuffs) .. ", mapbuttontray " .. onoff(db.mapButtonTray)
    .. ", barskin " .. onoff(db.skinBars) .. ", party " .. onoff(db.partyFrames))
  print(T("HELP_TOT"):format(onoff(ns.ShowTargetOfTarget())))
  print(T("HELP_BINDS"))
  print(T("HELP_ENGINE"))
  print(T("HELP_SELECT_MAP"):format(onoff(db.selectMap)))
  print(T("HELP_INFO_SCALE"):format(db.targetInfoScale))
  print(T("HELP_INFO"):format(onoff(db.targetInfo)))
  print(T("HELP_CONSUMABLES"))
  print(T("HELP_BANDAGES"):format(onoff(db.consumBandages)))
  print(T("HELP_SCROLLS"):format(onoff(db.consumScrolls)))
  print(T("HELP_CONSUM"))
  print(T("HELP_DUMP"))
  print(T("HELP_LANGUAGE"):format(LanguageWords()))
end

-- ---------- when each part shows ----------

local function ShowConditions()
  ns.Print(T("MSG_SHOW_CONDITIONS"))
  for _, el in ipairs(ns.FADE_ELEMENTS) do
    local cfg = ns.db.fadeCfg[el.key]
    if cfg then
      local on = {}
      for _, c in ipairs(ns.FADE_CONDITIONS) do if cfg[c] then on[#on + 1] = c end end
      if ns.FADE_BUTTON_NAMES[cfg.holdButton] then on[#on + 1] = cfg.holdButton end
      print(("  %s: %s; %.2f; %ds"):format(el.key, #on > 0 and table.concat(on, " ") or "none",
        cfg.faded or 0, cfg.delay or 0))
    end
  end
end

-- /hexhud show <part> <conditions...>: exactly the listed conditions are switched on
local function SetConditions(part, words)
  local cfg = ns.db.fadeCfg[part]
  if not cfg then return ns.Print(T("MSG_UNKNOWN_PART"):format(tostring(part))) end
  local valid = {}
  for _, c in ipairs(ns.FADE_CONDITIONS) do valid[c] = true end
  local holdButton
  for _, w in ipairs(words) do
    if w ~= "none" and not valid[w] then
      local button = w:upper()
      if not ns.FADE_BUTTON_NAMES[button] then return ns.Print(T("MSG_UNKNOWN_CONDITION"):format(w)) end
      if holdButton and holdButton ~= button then return ns.Print(T("MSG_ONE_BUTTON")) end
      holdButton = button
    end
  end
  for c in pairs(valid) do cfg[c] = false end
  for _, w in ipairs(words) do if valid[w] then cfg[w] = true end end
  cfg.holdButton = holdButton
  ns.UpdateFade()
  ShowConditions()
end

-- ---------- diagnostics ----------

-- a value read from the game for the report: a secret one cannot be tested or formatted (H29), it prints "secret"
-- and the rest of the report goes on (H50)
local function SafeText(value)
  if ns.AnySecret(value) then return "secret" end
  return tostring(value)
end

local function Name(frame)
  if ns.AnySecret(frame) then return "secret" end
  if type(frame) ~= "table" then return tostring(frame) end
  local ok, name = pcall(frame.GetName, frame)
  if ok and ns.AnySecret(name) then return "secret" end
  return (ok and name) or "?"
end

local function TexInfo(tex)
  if not tex then return "-" end
  local atlas = tex.GetAtlas and tex:GetAtlas()
  if ns.AnySecret(atlas) then return "secret" end
  if atlas then return "atlas:" .. atlas end
  return SafeText(tex:GetTexture())
end

-- a game frame's alpha for the report: a secret one cannot be tested or formatted (H29)
local function AlphaText(frame)
  local alpha = frame:GetAlpha()
  if ns.AnySecret(alpha) then return "secret" end
  return ("%.2f"):format(alpha)
end

-- a game frame's shown state for the report: "true", "false", or "secret" for one that cannot be tested (H49)
local function ShownText(frame)
  local shown = frame:IsShown()
  if ns.AnySecret(shown) then return "secret" end
  return tostring(shown)
end

local function Dump()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  local version, build = GetBuildInfo()
  add(("client %s (%s), %s %s"):format(SafeText(version), SafeText(build), ADDON,
    SafeText(C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))))
  local okUI, gpui = pcall(function() return InputUtil.IsGamepadUIEnabled() end)
  add("gamepad UI enabled: " .. SafeText(okUI and gpui))
  local okLabel, labelStyle = pcall(function()
    return C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID()).labelStyle
  end)
  add("controller label style: " .. SafeText(okLabel and labelStyle))
  -- what the game does with the buttons HexHUD reads (for the "show on Select / LB" ideas)
  local binds = {}
  for _, key in ipairs({ "PADBACK", "PADFORWARD", "PADLSHOULDER", "PADRSHOULDER", "PADLSTICK", "PADRSTICK" }) do
    local ok, action = pcall(GetBindingAction, key, true)
    if ok and ns.AnySecret(action) then action = "secret" end
    binds[#binds + 1] = key .. "=" .. tostring(ok and action ~= "" and action or "-")
  end
  add("bindings: " .. table.concat(binds, ", "))
  local pu, main = ns.GamepadPageUnit()
  add(("GamepadMainActionBarFrame: %s, shown %s, alpha %s"):format(main and "yes" or "no",
    main and ShownText(main) or "nil", main and AlphaText(main) or "0.00"))
  if pu then
    local bar = pu.activeBar
    local barName = "?"
    for key, b in pairs(pu.actionBars or {}) do if b == bar then barName = key end end
    add(("active bar: %s (layer %s), paging %s, page %s"):format(barName, tostring(ns.BarLayer(bar, pu)),
      SafeText(bar and bar.supportsActionButtonPaging), SafeText(pu.PageTracker and pu.PageTracker.currentPage)))
    for i, s in ipairs(ns.SLOTS) do
      local btn = ns.GameButton(bar, s)
      if btn then
        local special = btn.SpecialActionIcon
        -- the special icon's texture while it is shown, "no" while hidden, "secret" when that cannot be told
        local specialShown = special and ShownText(special) or "false"
        local specialText = specialShown == "true" and TexInfo(special)
          or (specialShown == "secret" and specialShown or "no")
        add(("  %d %s.%d: action %s, special %s, icon %s, state %s"):format(i, s.group, s.n, SafeText(btn.action),
          specialText, TexInfo(btn.icon),
          SafeText(btn.GetButtonState and btn:GetButtonState())))
      else
        add(("  %d %s.%d: no button"):format(i, s.group, s.n))
      end
    end
  end
  for _, name in ipairs({ "PlayerFrame", "TargetFrame", "PlayerCastingBarFrame", "StatusTrackingBarManager", "MinimapCluster" }) do
    local f = _G[name]
    add(("%s: alpha %s"):format(name, f and AlphaText(f) or "missing"))
  end
  add("Minimap parent: " .. Name(Minimap and Minimap:GetParent()))
  local failures = ns.db.gamepadFailures
  local failure = type(failures) == "table" and failures[#failures]
  if failure then
    add(("last gamepad failure: %s %s at %s (%d times); see %s.gamepadFailures"):format(
      failure.event, failure.func, failure.time, failure.count, ns.SAVED_KEY))
  end
  -- hooks, events and timers ns.Guard (Core.lua) stopped on an error, by name; a long reason is cut. This session's
  -- first, then the last session's: Core.lua moves them to hookFailuresBefore at load
  local generations = {
    { "hookFailures", "stopped hook" },
    { "hookFailuresBefore", "stopped hook before the last /reload or login" },
  }
  for _, generation in ipairs(generations) do
    local key, label = generation[1], generation[2]
    local stopped = type(ns.db[key]) == "table" and ns.db[key] or {}
    local names = {}
    for name, stop in pairs(stopped) do
      if type(stop) == "table" then names[#names + 1] = tostring(name) end
    end
    table.sort(names)
    for _, name in ipairs(names) do
      local stop = stopped[name]
      local reason = tostring(stop.reason):gsub("%s+", " ")
      if #reason > 160 then reason = reason:sub(1, 157) .. "..." end
      add(("%s: %s at %s: %s; see %s.%s"):format(label, name, tostring(stop.time), reason, ns.SAVED_KEY, key))
    end
  end
  for _, line in ipairs(lines) do print("  " .. line) end
  ns.db.dump = { time = date("%Y-%m-%d %H:%M:%S"), lines = lines }
  ns.Print(("saved in the SavedVariables file too (%s.dump) after you log out."):format(ns.SAVED_KEY))
end

-- When the game blocks HexHUD, its popup does not say what was blocked: print the function and the HexHUD line
-- that led to it (the event fires while the call is being blocked).
for _, e in ipairs({ "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
  ns.On(e, function(event, addon, func)
    if addon ~= ADDON then return end
    if ns.RecordAuraBlock then ns.RecordAuraBlock(func) end
    local stack = debugstack(2, 70, 15) or ""
    local reportSaved = not ns.isRetail and type(func) == "string"
      and func:find("SetPreferredGamepadInteractTarget", 1, true) and SaveGamepadFailure(event, func, stack)
    ns.Print(T(InCombatLockdown() and "MSG_BLOCKED_IN_COMBAT" or "MSG_BLOCKED"):format(event, tostring(func)))
    if reportSaved then ns.Print(T("MSG_GAMEPAD_REPORT_SAVED")) end
    for line in stack:gmatch("[^\n]+") do
      if line:find("AddOns/HexHUD/") and not line:find("Config.lua") and not line:find("Core.lua") then
        print("    " .. line:gsub("^.-AddOns/HexHUD/", ""))
        break
      end
    end
  end)
end

-- ---------- commands ----------

-- /hexhud language: "auto", or a registered language by its code (enus, ruru) or the code's first two letters
-- (en, ru, the words of 1.1). The value saved in db.optionsLanguage, as the settings header saves it; nil if none
local function LanguageChoice(word)
  if word == "auto" then return "auto" end
  for _, choice in ipairs(ns.OptionsLanguages()) do
    local code = choice[1]
    if word == code:lower() or word == code:sub(1, 2):lower() then return code end
  end
end

function ns.RunConfigCommand(msg, quiet)
  local db = ns.db
  local cmd, a = strsplit(" ", strtrim(msg or ""):lower())

  if cmd == "" and ns.ToggleOptions then
    ns.ToggleOptions()
  elseif cmd == "unlock" or cmd == "lock" then
    -- owner's decision: the HUD moves only with HexHUD's gamepad panels on (ns.SetLocked keeps it locked)
    if cmd == "unlock" and not (type(db.engine) == "table" and db.engine.enabled) then
      return ns.Print(T("MSG_UNLOCK_NEEDS_PANELS"))
    end
    ns.SetLocked(cmd == "lock")
  elseif cmd == "scale" and tonumber(a) then
    db.scale = math.max(0.5, math.min(2, tonumber(a)))
    ns.ApplyPosition()
  elseif cmd == "unitposition" and (a == "top" or a == "middle" or a == "bottom") then
    db.unitPlacement = a
    ns.ApplyUnitPlacement()
  elseif cmd == "show" then
    local words = { strsplit(" ", strtrim(msg or ""):lower()) }
    local part = words[2]
    if not part or part == "" then return ShowConditions() end
    local conds = {}
    for i = 3, #words do if words[i] ~= "" then conds[#conds + 1] = words[i] end end
    SetConditions(part, conds)
  elseif (cmd == "faded" or cmd == "delay") and a and db.fadeCfg[a] then
    local value = tonumber((select(3, strsplit(" ", strtrim(msg or ""):lower()))))
    if not value then return Help() end
    if cmd == "faded" then
      db.fadeCfg[a].faded = math.max(0, math.min(1, value))
    else
      db.fadeCfg[a].delay = math.max(0, math.min(60, math.floor(value + 0.5)))
    end
    ns.UpdateFade()
    ShowConditions()
  elseif (cmd == "petplate" or cmd == "otherpets") and (a == "on" or a == "off") then
    if cmd == "petplate" then db.petPlate = (a == "on") else db.hideOtherPets = (a == "off") end
    if ns.RefreshNameplates then ns.RefreshNameplates() elseif not quiet then ns.Print(T("MSG_RELOAD_TO_APPLY")) end
  elseif cmd == "petwidth" and tonumber(a) then
    db.petPlateWidth = math.max(20, math.min(200, math.floor(tonumber(a) + 0.5)))
    if ns.RefreshNameplates then ns.RefreshNameplates() end
  elseif cmd == "chatbg" and (a == "on" or a == "off") then
    db.hideChatBg = (a == "off")
    ns.ApplyChatBg()
  elseif CONSUM_TOGGLES[cmd] and (a == "on" or a == "off") then
    db[CONSUM_TOGGLES[cmd]] = (a == "on")
  elseif cmd == "consum" then
    if ns.DumpConsumables then ns.DumpConsumables() end
  elseif cmd == "info" and (a == "on" or a == "off") then
    db.targetInfo = (a == "on")
    if ns.RefreshTargetInfo then ns.RefreshTargetInfo() end
  elseif cmd == "infoscale" and tonumber(a) then
    db.targetInfoScale = math.max(0.6, math.min(2, tonumber(a)))
    if _G.HexHUDTargetInfo then _G.HexHUDTargetInfo:SetScale(db.targetInfoScale) end
  elseif cmd == "fade" and (a == "on" or a == "off" or tonumber(a)) then
    for _, cfg in pairs(db.fadeCfg) do
      if tonumber(a) then
        cfg.faded = math.max(0, math.min(1, tonumber(a)))
      else
        cfg.always = (a == "off")
      end
    end
    ns.UpdateFade()
  elseif HIDE_TOGGLES[cmd] and (a == "on" or a == "off") then
    db.hide[HIDE_TOGGLES[cmd]] = (a == "on")
    ns.ApplyHider()
  elseif cmd == "cdm" and (a == "on" or a == "off") then
    -- the hidden Cooldown Manager: its own key, not in db.hide; the same calls as its check box (GlowOptions.lua)
    db.hideCooldownTracker = (a == "on")
    ns.ApplyHider()
    ns.UpdateFade()
  elseif cmd == "enginedebug" then
    local pu = ns.GamepadPageUnit and ns.GamepadPageUnit()
    if pu and pu.GetCurrentPage then
      ns.Print("native page " .. tostring(pu:GetCurrentPage()) .. ", HexHUD panel " .. TraceValue(ns.EngineView()))
    end
  elseif cmd == "binds" then
    if ns.ToggleBinds then ns.ToggleBinds() end
  elseif cmd == "bars" then
    if ns.ToggleDesktopOptions then ns.ToggleDesktopOptions() end
  elseif cmd == "glow" then
    if not a or a == "" then
      if ns.BuildGlowOptions then ns.ShowGlowOptions() else Help() end
      return
    end
    local _, _, amount, power = strsplit(" ", strtrim(msg):lower())
    local id, count = tonumber(a), tonumber(amount)
    if not id or not (amount == "off" or (count and count >= 1 and (not power or POWERS[power]))) then return Help() end
    ns.SetResourceGlowRule(id, count, POWERS[power])
  elseif cmd == "targetauras" and (a == "all" or a == "debuffs" or a == "mine") then
    db.targetAuraFilter = a
    if ns.RefreshTargetAuras then ns.RefreshTargetAuras() end
  elseif cmd == "engine" then
    if a == "on" or a == "off" then
      if InCombatLockdown() then return ns.Print(T("MSG_NOT_IN_COMBAT")) end
      if type(db.engine) ~= "table" then db.engine = {} end
      db.engine.enabled = (a == "on")
      if not db.engine.enabled and not db.locked then ns.SetLocked(true) end
      if ns.ApplyEngine then ns.ApplyEngine() end
      if not quiet then ns.Print(T(db.engine.enabled and "MSG_ENGINE_ON" or "MSG_ENGINE_OFF")) end
    else
      ns.Print("/hexhud engine on|off")
    end
  elseif cmd == "selectmap" and (a == "on" or a == "off") then
    db.selectMap = (a == "on")
    if ns.ApplySelectMap then ns.ApplySelectMap() end
  elseif cmd == "tot" and (a == "on" or a == "off") then
    if ns.SetShowTargetOfTarget(a == "on") then
      db.targetTarget = nil
    else
      ns.Print(T("MSG_TOT_FAILED"))
    end
  elseif RELOAD_TOGGLES[cmd] and (a == "on" or a == "off") then
    db[RELOAD_TOGGLES[cmd]] = (a == "on")
    if not quiet then ns.Print(T("MSG_RELOAD_TO_APPLY")) end
  elseif cmd == "auradebug" and ns.PrintAuraCombat then
    ns.PrintAuraCombat()
  elseif cmd == "language" and LanguageChoice(a) then
    db.optionsLanguage = LanguageChoice(a)
    -- the language changes with the next /reload: the same hint as the settings footer's
    if not quiet and ns.ResolveOptionsLanguage(db.optionsLanguage) ~= ns.OptionsLanguage() then
      ns.Print(T("OPT_RELOAD_LANGUAGE"))
    end
  elseif cmd == "dump" then
    Dump()
  else
    Help()
  end
end

SLASH_HEXHUD1 = "/hexhud"
SlashCmdList.HEXHUD = function(msg)
  ns.RunConfigCommand(msg)
  if ns.RefreshOptions then ns.RefreshOptions() end
end
