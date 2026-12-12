-- Localization: HexHUD's texts by neutral keys (TAB_APPEARANCE, MSG_JUNK_SOLD), one table per language. Each
-- table is its own file (Locale-enUS.lua, Locale-ruRU.lua) that hands it to ns.AddLocale; a new language is one
-- more such file and its line in the .toc, after this one (owner's decision, Q1). ns.OptionsText(key) gives the
-- chosen language's text, else the English one (Q2), else the key itself: names of controller and keyboard keys
-- ("LB / L1", "Shift") have no key and pass through as they are.

local _, ns = ...

local locales, order = {}, {}

-- code: as GetLocale() names the language; nativeName: its name in the settings header, in that language
function ns.AddLocale(code, nativeName, strings)
  local locale = locales[code]
  if not locale then
    locale = { strings = {} }
    locales[code] = locale
    order[#order + 1] = code
  end
  locale.name = nativeName
  for key, text in pairs(strings) do locale.strings[key] = text end
end

-- the registered languages in load order: { code, nativeName } each
function ns.OptionsLanguages()
  local list = {}
  for i, code in ipairs(order) do list[i] = { code, locales[code].name } end
  return list
end

-- the saved choice (db.optionsLanguage): a registered code, or "auto": the game's language when there is a table
-- for it, else English
function ns.ResolveOptionsLanguage(preference)
  if locales[preference] then return preference end
  local game = GetLocale()
  if locales[game] then return game end
  return "enUS"
end

-- the language of this session: a change waits for /reload (the settings footer says so)
local activeLanguage
function ns.OptionsLanguage()
  if not ns.db then return ns.ResolveOptionsLanguage() end
  if not activeLanguage then activeLanguage = ns.ResolveOptionsLanguage(ns.db.optionsLanguage) end
  return activeLanguage
end

function ns.OptionsText(key)
  local locale = locales[ns.OptionsLanguage()]
  local text = locale and locale.strings[key]
  if text == nil and locales.enUS then text = locales.enUS.strings[key] end
  if text == nil then return key end
  return text
end

function ns.FoldOptionsText(text)
  -- Lua's lowercase conversion only handles ASCII on some clients.
  return (text:lower():gsub("Ё", "ё"):gsub("\208[\144-\175]", function(letter)
    local low = letter:byte(2) + 32
    if low < 192 then return string.char(208, low) end
    return string.char(209, low - 64)
  end))
end
