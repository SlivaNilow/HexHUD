-- Makes the game's own frames that HexHUD draws over transparent. Visual only:
--   * only SetAlpha: no SetParent, no Hide, no UnregisterAllEvents, no hooks, nothing written into their tables
--   * the frames keep working exactly as before (events, Edit Mode, the target menu on Y that anchors to
--     TargetFrame, ...); they are just not drawn
--   * the game sometimes sets their alpha back (fades, casts), so it is checked every frame; that only reads
--     GetAlpha() on a handful of frames
-- Turning an option off gives the frame its alpha back (only frames HexHUD made transparent itself).

local _, ns = ...

local entries = {}   -- { name = global frame name, enabled = function() -> bool }
local active = {}    -- frames transparent right now
local touched = {}   -- frames HexHUD ever made transparent (to restore)

-- name: global name of a game frame; enabled: function telling whether it should be transparent now.
function ns.HideRegister(name, enabled)
  entries[#entries + 1] = { name = name, enabled = enabled }
end

local function DB() return ns.db and ns.db.hide or {} end

-- not while the honeycomb could not follow it (Buttons.lua sets ns.mirrorFailed)
ns.HideRegister("GamepadMainActionBarFrame", function() return DB().gamepadBar and not ns.mirrorFailed end)
ns.HideRegister("PlayerFrame", function() return ns.db.units and DB().unitFrames end)
ns.HideRegister("TargetFrame", function() return ns.db.units and DB().unitFrames end)
-- the pet frame is a child of the player frame, but Edit Mode can move it on its own (then the player frame's
-- alpha no longer reaches it); only while HexHUD shows its own pet portrait
ns.HideRegister("PetFrame", function() return ns.db.units and DB().unitFrames and ns.db.pet end)
-- the party frames, while HexHUD draws its own (Party.lua: not when they are raid-style)
ns.HideRegister("PartyFrame", function() return ns.PartyFramesWanted and ns.PartyFramesWanted() or false end)
ns.HideRegister("PlayerCastingBarFrame", function() return ns.db.castBar and DB().castBar end)
ns.HideRegister("OverlayPlayerCastingBarFrame", function() return ns.db.castBar and DB().castBar end)
-- XP bars: the modern manager, and the older names in case this client still uses them (missing ones are skipped)
for _, name in ipairs({ "StatusTrackingBarManager", "MainMenuExpBar", "MainMenuBarMaxLevelBar", "ReputationWatchBar" }) do
  ns.HideRegister(name, function() return _G.HexHUDMap and ns.db.xpRing and DB().xpBar end)
end

-- Transparent frames still take the mouse at their old spots. While the player / target frames are
-- transparent their mouse is turned off too (the pet frame is a child of the player frame and goes with it),
-- the way EllesmereUI does it; HexHUD's own portraits take those clicks. Out of combat only (they are secure
-- unit buttons); turned back on when the option is turned off.
local MOUSE = { PlayerFrame = { "PlayerFrame", "PetFrame" }, TargetFrame = { "TargetFrame" },
  PartyFrame = { "PartyFrame", "PartyMemberFrame1", "PartyMemberFrame2", "PartyMemberFrame3", "PartyMemberFrame4" } }
local mouseOff = {}  -- frame -> true while HexHUD has its mouse off
local mousePending

local function SetMouse(f, off)
  if type(f) ~= "table" or not f.EnableMouse or (f.IsForbidden and f:IsForbidden()) then return end
  if off and not mouseOff[f] then
    if f:IsMouseEnabled() then
      f:EnableMouse(false)
      mouseOff[f] = true
    end
  elseif not off and mouseOff[f] then
    f:EnableMouse(true)
    mouseOff[f] = nil
  end
end

local function ApplyMouse()
  if InCombatLockdown() then
    mousePending = true
    return
  end
  mousePending = nil
  for owner, names in pairs(MOUSE) do
    local f = _G[owner]
    local off = false
    for _, a in ipairs(active) do if a == f then off = true end end
    for _, name in ipairs(names) do
      local frame = _G[name]
      SetMouse(frame, off)
      -- the party frame's members are fields, not globals, on newer clients
      if name == "PartyFrame" and type(frame) == "table" then
        for i = 1, 4 do SetMouse(frame["MemberFrame" .. i], off) end
      end
      -- their health and mana bars show text on hover: no hover either while transparent
      if type(frame) == "table" then
        for _, bar in ipairs({ frame.healthbar, frame.manabar }) do
          if type(bar) == "table" and bar.SetMouseMotionEnabled then
            pcall(bar.SetMouseMotionEnabled, bar, not off)
          end
        end
      end
    end
  end
end

-- Recomputes which frames are transparent; frames that no longer should be get their alpha back.
function ns.ApplyHider()
  wipe(active)
  for _, e in ipairs(entries) do
    local f = _G[e.name]
    if type(f) == "table" and f.SetAlpha and not (f.IsForbidden and f:IsForbidden()) then
      if e.enabled() then
        active[#active + 1] = f
        touched[f] = true
      elseif touched[f] then
        touched[f] = nil
        f:SetAlpha(1)
      end
    end
  end
  ApplyMouse()
end

local enforcer = CreateFrame("Frame")
enforcer:SetScript("OnUpdate", function()
  for i = 1, #active do
    local f = active[i]
    if f:GetAlpha() > 0.001 then f:SetAlpha(0) end
  end
end)

-- ---------- chat and quest list: shown on conditions ----------
-- The game's chat windows and quest list fade with the "chat" and "quests" settings (Core.lua): hidden,
-- and shown while LB is held, the mouse is over them, you type (chat), or a person just wrote (chat).
-- Only their alpha changes; the game's own chat fading is left alone.
-- With EllesmereUI the chat and the quest list are EllesmereUI's: HexHUD draws nothing on them and only
-- shows / hides them (its chat through its own fade controller, Ellesmere.lua; its tracker frame by alpha).

local registered = {}
local function Register(key, frame)
  if type(frame) == "table" and frame.SetAlpha and not registered[frame]
    and not (frame.IsForbidden and frame:IsForbidden()) then
    registered[frame] = true
    ns.FadeRegister(key, frame)
    return true
  end
end

local CHAT_EXTRAS = { "GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton",
  "ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton", "ChatAlertFrame" }
local QUEST_FRAMES = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame", "Questie_BaseFrame" }

local stockChat = {} -- the game's chat frames faded by HexHUD itself (no EllesmereUI chat)

local function RegisterChatAndQuests()
  if ns.AttachEllesmereChat() then
    if not ns.ellesmereChat then
      ns.ellesmereChat = true
      -- Frames taken before EllesmereUI's chat was ready: give them back to it, fully shown.
      for frame in pairs(stockChat) do
        ns.FadeUnregister("chat", frame)
        registered[frame] = nil
        frame:SetAlpha(1)
      end
      wipe(stockChat)
      ns.ApplyChatBg() -- puts back a chat background HexHUD cleared before
    end
  else
    local function Stock(frame)
      if Register("chat", frame) then stockChat[frame] = true end
    end
    for i = 1, NUM_CHAT_WINDOWS or 10 do
      Stock(_G["ChatFrame" .. i])
      Stock(_G["ChatFrame" .. i .. "ButtonFrame"])
    end
    -- The stock tabs follow their dock.
    for _, name in ipairs(CHAT_EXTRAS) do Stock(_G[name]) end
  end

  local tracker = _G.EUI_CustomQuestTracker
  for _, name in ipairs(QUEST_FRAMES) do
    local frame = _G[name]
    if tracker and name ~= "Questie_BaseFrame" then
      if frame and registered[frame] then
        ns.FadeUnregister("quests", frame)
        registered[frame] = nil
      end
    else
      Register("quests", frame)
    end
  end
  Register("quests", tracker)
end

-- a person wrote: show the chat for its delay
local PERSON_EVENTS = { "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_SAY", "CHAT_MSG_YELL" }

-- No background behind the chat windows. This must not go through the game's chat functions
-- (FCF_SetWindowAlpha): called from an addon they store a tainted value on the chat frame. Only the vertex
-- alpha of the textures changes, which the game's own chat fading leaves alone.
local function SetTexAlpha(tex, a)
  if type(tex) ~= "table" or not tex.SetVertexColor then return end
  local r, g, b = tex:GetVertexColor()
  tex:SetVertexColor(r or 1, g or 1, b or 1, a)
end

function ns.ApplyChatBg()
  -- EllesmereUI draws its own chat background: leave the chat alone
  local hide = ns.db.hideChatBg and not ns.ellesmereChat
  if not hide and not ns.chatBgChanged then return end -- only restore what we changed ourselves
  local a = hide and 0 or 1
  for i = 1, NUM_CHAT_WINDOWS or 10 do
    local name = "ChatFrame" .. i
    if _G[name] then
      for _, part in ipairs(CHAT_FRAME_TEXTURES or { "Background" }) do SetTexAlpha(_G[name .. part], a) end
      for _, part in ipairs({ "EditBoxLeft", "EditBoxMid", "EditBoxRight" }) do SetTexAlpha(_G[name .. part], a) end
    end
  end
  ns.chatBgChanged = hide or nil
end

local function InitChatAndQuests()
  RegisterChatAndQuests()
  C_Timer.After(0, RegisterChatAndQuests)
  ns.On("PLAYER_ENTERING_WORLD", RegisterChatAndQuests)
  ns.On("ADDON_LOADED", function(_, name)
    if name == "EllesmereUIChat" or name == "EllesmereUIQuestTracker" or name == "Blizzard_ObjectiveTracker" then
      C_Timer.After(0, RegisterChatAndQuests)
    end
  end)
  C_Timer.After(5, RegisterChatAndQuests)
  ns.FadeForce("chat", function()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
      local box = _G["ChatFrame" .. i .. "EditBox"]
      local focused = box and box:HasFocus()
      if not (issecretvalue and issecretvalue(focused)) and focused then return true end
    end
    return false
  end)
  for _, e in ipairs(PERSON_EVENTS) do
    ns.On(e, function()
      local cfg = ns.db.fadeCfg.chat
      if cfg and cfg.messages then ns.FadePulse("chat") end
    end)
  end
  ns.ApplyChatBg()
  ns.On("PLAYER_ENTERING_WORLD", ns.ApplyChatBg)
  C_Timer.After(3, ns.ApplyChatBg)
end

function ns.InitHider()
  ns.ApplyHider()
  -- some of these frames are created later (load-on-demand UI, connecting a controller)
  ns.On("PLAYER_ENTERING_WORLD", ns.ApplyHider)
  ns.On("PLAYER_REGEN_ENABLED", function() if mousePending then ApplyMouse() end end)
  C_Timer.After(3, ns.ApplyHider)
  InitChatAndQuests()
end
