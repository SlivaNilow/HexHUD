-- /hexhud chat commands, and /hexhud dump: a report of what HexHUD sees of the game's gamepad bar (also saved
-- in the SavedVariables file as HexHUDDB.dump, so it can be read after logging out).

local ADDON, ns = ...
local T = ns.Translate

-- settings that only take effect after a /reload
local RELOAD_TOGGLES = {
  units = "units", tot = "targetTarget", xp = "xpRing", clock = "clock",
  coords = "coords", castbar = "castBar", pet = "pet", combo = "comboPoints", tcast = "targetCast",
  auras = "targetAuras", mapicons = "mapIcons", info = "targetInfo", buffskin = "skinBuffs",
  consumables = "consumables", mapbuttontray = "mapButtonTray", consumvertical = "consumVertical", barskin = "skinBars", party = "partyFrames",
}
-- what the consumables honeycomb includes: immediate (out of combat)
local CONSUM_TOGGLES = { bandages = "consumBandages", scrolls = "consumScrolls" }
-- game frames that are made transparent (Hider.lua): immediate
local HIDE_TOGGLES = { gamepadbar = "gamepadBar", frames = "unitFrames", gamecast = "castBar", xpbar = "xpBar" }

local function onoff(v)
  return v and "|cff40ff40" .. T("on") .. "|r" or "|cffff5050" .. T("off") .. "|r"
end

local function Help()
  local db = ns.db
  ns.Print(T("commands:"))
  print(T("  /hexhud  - open the settings window"))
  print(T("  /hexhud language auto | en | ru  - HexHUD language (/reload after changing)"))
  print(T("  /hexhud unlock | lock  - move the HUD (now %s)"):format(db.locked and T("locked") or T("unlocked")))
  print(T("  /hexhud scale 0.5-2  - size (now %s)"):format(db.scale))
  print(T("  /hexhud unitposition top | middle | bottom  - player and target frame placement"))
  print(T("  /hexhud glyphs auto | xbox | ps  - controller icons (now %s, detected %s)"):format(db.glyphs, ns.GlyphSet()))
  print(T("  /hexhud icons color | mono | small | off  - style of the controller icons (now %s)"):format(db.glyphStyle))
  print(T("  /hexhud fade on|off | <0-1>  - fade out of combat, or the faded opacity"))
  print(T("  when each part shows (/hexhud show lists them):"))
  print(T("    /hexhud show <part> <conditions>  - e.g. /hexhud show chat lb hover messages, /hexhud show minimap always"))
  print(T("      parts: buttons units minimap mapbuttons consumables chat quests"))
  print(T("      conditions: always hover combat outofcombat party raid target casting lb select messages (or none)"))
  print(T("      controller: add one key such as PADRSHOULDER or PADLTRIGGER"))
  print(T("    /hexhud faded <part> 0-1  - opacity while hidden;  /hexhud delay <part> <seconds>  - stays up this long"))
  print(T("  /hexhud chatbg on|off  - background behind the chat windows (%s)"):format(onoff(not db.hideChatBg)))
  print(T("  nameplates (outside dungeons; the game locks them inside):"))
  print(T("    /hexhud petplate on|off  - your pet's nameplate made narrower (%s)"):format(onoff(db.petPlate)))
  print(T("    /hexhud petwidth 20-200  - its width (now %s)"):format(db.petPlateWidth))
  print(T("    /hexhud otherpets on|off  - other players' pets' nameplates (%s)"):format(onoff(not db.hideOtherPets)))
  print(T("  game frames made transparent (they keep working):"))
  print(T("    /hexhud gamepadbar on|off  - the game's gamepad bar (%s)"):format(onoff(db.hide.gamepadBar)))
  print(T("    /hexhud frames on|off  - the game's player, target and pet frames (%s)"):format(onoff(db.hide.unitFrames)))
  print(T("    /hexhud gamecast on|off  - the game's cast bar (%s)"):format(onoff(db.hide.castBar)))
  print(T("    /hexhud xpbar on|off  - the XP bars at the bottom (%s)"):format(onoff(db.hide.xpBar)))
  print(T("  parts of the HUD (/reload after changing):"))
  print("    units " .. onoff(db.units) .. ", tot " .. onoff(db.targetTarget)
    .. ", xp " .. onoff(db.xpRing) .. ", clock " .. onoff(db.clock) .. ", coords " .. onoff(db.coords)
    .. ", castbar " .. onoff(db.castBar) .. ", pet " .. onoff(db.pet) .. ", combo " .. onoff(db.comboPoints)
    .. ", tcast " .. onoff(db.targetCast) .. ", auras " .. onoff(db.targetAuras) .. ", mapicons " .. onoff(db.mapIcons)
    .. ", info " .. onoff(db.targetInfo) .. ", buffskin " .. onoff(db.skinBuffs) .. ", mapbuttontray " .. onoff(db.mapButtonTray)
    .. ", consumvertical " .. onoff(db.consumVertical) .. ", barskin " .. onoff(db.skinBars) .. ", party " .. onoff(db.partyFrames))
  print(T("  /hexhud minimap center | corner  - position of the HexHUD minimap"))
  print(T("  /hexhud binds  - open the Binds tab for assigning spells and macros to buttons"))
  print(T("  /hexhud engine on|off  - button engine: pages by target (1 none, 2 enemy, 3 friend), L2 / R2 layers (beta)"))
  print(T("  /hexhud selectmap on|off  - Select opens the world map (%s)"):format(onoff(db.selectMap)))
  print(T("  /hexhud layersreset  - LB+LT / RB+RT buttons and consumables back to their default spots (for this layout)"))
  print(T("  /hexhud infoscale 0.6-2  - text size of the target info under the target portrait (now %s)"):format(db.targetInfoScale))
  print(T("  consumables strip (%s, /hexhud consumables on|off and /reload):"):format(onoff(db.consumables)))
  print(T("    /hexhud bandages on|off  - include bandages (%s)"):format(onoff(db.consumBandages)))
  print(T("    /hexhud scrolls on|off  - include scrolls (%s)"):format(onoff(db.consumScrolls)))
  print(T("    /hexhud consum  - list the bag items and which ones the strip shows"))
  print(T("  /hexhud dump  - report what HexHUD sees of the game's gamepad bar"))
  print(T("  /hexhud reset  - restore all defaults"))
end

-- ---------- when each part shows ----------

local function ShowConditions()
  ns.Print(T("when each part shows (conditions; opacity while hidden; seconds it stays up):"))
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
  if not cfg then return ns.Print(T("Unknown part: %s"):format(tostring(part))) end
  local valid = {}
  for _, c in ipairs(ns.FADE_CONDITIONS) do valid[c] = true end
  local holdButton
  for _, w in ipairs(words) do
    if w ~= "none" and not valid[w] then
      local button = w:upper()
      if not ns.FADE_BUTTON_NAMES[button] then return ns.Print(T("Unknown condition: %s"):format(w)) end
      if holdButton and holdButton ~= button then return ns.Print(T("Choose one controller button.")) end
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

local function Name(frame)
  if type(frame) ~= "table" then return tostring(frame) end
  local ok, name = pcall(frame.GetName, frame)
  return (ok and name) or "?"
end

local function TexInfo(tex)
  if not tex then return "-" end
  local atlas = tex.GetAtlas and tex:GetAtlas()
  if atlas then return "atlas:" .. atlas end
  return tostring(tex:GetTexture())
end

local function Dump()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  local version, build = GetBuildInfo()
  add(("client %s (%s), %s %s"):format(tostring(version), tostring(build), ADDON,
    tostring(C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))))
  local okUI, gpui = pcall(function() return InputUtil.IsGamepadUIEnabled() end)
  add("gamepad UI enabled: " .. tostring(okUI and gpui) .. ", glyphs " .. ns.GlyphSet())
  local okLabel, labelStyle = pcall(function()
    return C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID()).labelStyle
  end)
  add("controller label style: " .. tostring(okLabel and labelStyle))
  -- what the game does with the buttons HexHUD reads (for the "show on Select / LB" ideas)
  local binds = {}
  for _, key in ipairs({ "PADBACK", "PADFORWARD", "PADLSHOULDER", "PADRSHOULDER", "PADLSTICK", "PADRSTICK" }) do
    local ok, action = pcall(GetBindingAction, key, true)
    binds[#binds + 1] = key .. "=" .. tostring(ok and action ~= "" and action or "-")
  end
  add("bindings: " .. table.concat(binds, ", "))
  local pu, main = ns.GamepadPageUnit()
  add(("GamepadMainActionBarFrame: %s, shown %s, alpha %.2f"):format(main and "yes" or "no",
    tostring(main and main:IsShown()), main and main:GetAlpha() or 0))
  if pu then
    local bar = pu.activeBar
    local barName = "?"
    for key, b in pairs(pu.actionBars or {}) do if b == bar then barName = key end end
    add(("active bar: %s (layer %s), paging %s, page %s"):format(barName, tostring(ns.BarLayer(bar, pu)),
      tostring(bar and bar.supportsActionButtonPaging), tostring(pu.PageTracker and pu.PageTracker.currentPage)))
    for i, s in ipairs(ns.SLOTS) do
      local btn = ns.GameButton(bar, s)
      if btn then
        local special = btn.SpecialActionIcon
        add(("  %d %s.%d: action %s, special %s, icon %s, state %s"):format(i, s.group, s.n, tostring(btn.action),
          special and special:IsShown() and TexInfo(special) or "no", TexInfo(btn.icon),
          tostring(btn.GetButtonState and btn:GetButtonState())))
      else
        add(("  %d %s.%d: no button"):format(i, s.group, s.n))
      end
    end
  end
  for _, name in ipairs({ "PlayerFrame", "TargetFrame", "PlayerCastingBarFrame", "StatusTrackingBarManager", "MinimapCluster" }) do
    local f = _G[name]
    add(("%s: alpha %s"):format(name, f and ("%.2f"):format(f:GetAlpha()) or "missing"))
  end
  add("Minimap parent: " .. Name(Minimap and Minimap:GetParent()))
  for _, line in ipairs(lines) do print("  " .. line) end
  ns.db.dump = { time = date("%Y-%m-%d %H:%M:%S"), lines = lines }
  ns.Print(T("The report is also saved as HexHUDDB.dump in SavedVariables after you log out."))
end

-- When the game blocks HexHUD, its popup does not say what was blocked: print the function and the HexHUD line
-- that led to it (the event fires while the call is being blocked).
for _, e in ipairs({ "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
  ns.On(e, function(event, addon, func)
    if addon ~= ADDON then return end
    ns.Print(("|cffff5555%s|r: %s%s"):format(event, tostring(func), InCombatLockdown() and T(" (in combat)") or ""))
    for line in (debugstack(2, 30, 0) or ""):gmatch("[^\n]+") do
      if line:find("AddOns/HexHUD/") and not line:find("Config.lua") and not line:find("Core.lua") then
        print("    " .. line:gsub("^.-AddOns/HexHUD/", ""))
        break
      end
    end
  end)
end

-- ---------- commands ----------

function ns.RunConfigCommand(msg, quiet)
  local db = ns.db
  local cmd, a = strsplit(" ", strtrim(msg or ""):lower())

  if cmd == "" and ns.ToggleOptions then
    ns.ToggleOptions()
  elseif cmd == "language" and (a == "auto" or a == "en" or a == "ru") then
    db.language = a
    if not quiet and ns.IsLanguageChangePending() then ns.Print(T("Enter /reload to apply this.")) end
  elseif cmd == "unlock" or cmd == "lock" then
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
    local value = tonumber(select(3, strsplit(" ", strtrim(msg or ""):lower())))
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
    if ns.RefreshNameplates then ns.RefreshNameplates() elseif not quiet then ns.Print(T("Enter /reload to apply this.")) end
  elseif cmd == "petwidth" and tonumber(a) then
    db.petPlateWidth = math.max(20, math.min(200, math.floor(tonumber(a) + 0.5)))
    if ns.RefreshNameplates then ns.RefreshNameplates() end
  elseif cmd == "chatbg" and (a == "on" or a == "off") then
    db.hideChatBg = (a == "off")
    ns.ApplyChatBg()
  elseif CONSUM_TOGGLES[cmd] and (a == "on" or a == "off") then
    db[CONSUM_TOGGLES[cmd]] = (a == "on")
    if not quiet and InCombatLockdown() then
      ns.Print(T("This change will apply after combat."))
    end
    if ns.RefreshConsumables then ns.RefreshConsumables() end
  elseif cmd == "consum" then
    if ns.DumpConsumables then ns.DumpConsumables() end
  elseif cmd == "infoscale" and tonumber(a) then
    db.targetInfoScale = math.max(0.6, math.min(2, tonumber(a)))
    if _G.HexHUDTargetInfo then _G.HexHUDTargetInfo:SetScale(db.targetInfoScale) end
  elseif cmd == "glyphs" and (a == "auto" or a == "xbox" or a == "ps") then
    db.glyphs = a
    ns.ApplyButtons()
  elseif cmd == "icons" and (a == "color" or a == "mono" or a == "small" or a == "off") then
    db.glyphStyle = a
    ns.ApplyButtons()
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
  elseif cmd == "enginedebug" then
    if ns.EngineDebug then ns.EngineDebug() end
  elseif cmd == "binds" then
    if ns.ToggleBinds then ns.ToggleBinds() end
  elseif cmd == "engine" then
    if a == "on" or a == "off" then
      if InCombatLockdown() then return ns.Print(T("Unavailable in combat.")) end
      if type(db.engine) ~= "table" then db.engine = {} end
      db.engine.enabled = (a == "on")
      if ns.ApplyEngine then ns.ApplyEngine() end
      if ns.UpdateAllButtons then ns.UpdateAllButtons() end
      if not quiet then ns.Print(T("Button engine: %s"):format(T(a))) end
    else
      ns.Print("/hexhud engine on|off")
    end
  elseif cmd == "selectmap" and (a == "on" or a == "off") then
    db.selectMap = (a == "on")
    if ns.ApplySelectMap then ns.ApplySelectMap() end
  elseif cmd == "layersreset" then
    if InCombatLockdown() then return ns.Print(T("Unavailable in combat.")) end
    if ns.ResetLayersPos then ns.ResetLayersPos() end
    if ns.ResetConsumablesPos then ns.ResetConsumablesPos() end
  elseif cmd == "minimap" and (a == "center" or a == "corner" or a == "on" or a == "off") then
    db.minimapPlacement = (a == "corner" or a == "off") and "corner" or "center"
    if not quiet then ns.Print(T("Enter /reload to apply this.")) end
  elseif RELOAD_TOGGLES[cmd] and (a == "on" or a == "off") then
    db[RELOAD_TOGGLES[cmd]] = (a == "on")
    if not quiet then ns.Print(T("Enter /reload to apply this.")) end
  elseif cmd == "dump" then
    Dump()
  elseif cmd == "reset" then
    ns.ResetDB()
    ns.ApplyPosition()
    ns.ApplyUnitPlacement()
    ns.SetLocked(true)
    ns.ApplyButtons()
    ns.ApplyHider()
    ns.ApplyChatBg()
    if ns.RefreshNameplates then ns.RefreshNameplates() end
    if ns.RefreshConsumables then ns.RefreshConsumables() end
    if _G.HexHUDTargetInfo then _G.HexHUDTargetInfo:SetScale(db.targetInfoScale) end
    if not quiet then ns.Print(T("Defaults restored. Enter /reload to refresh the HUD modules.")) end
  else
    Help()
  end
end

SLASH_HEXHUD1 = "/hexhud"
SlashCmdList.HEXHUD = function(msg)
  ns.RunConfigCommand(msg)
  if ns.RefreshOptions then ns.RefreshOptions() end
end
