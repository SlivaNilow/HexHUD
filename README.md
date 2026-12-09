<img src="logo.png" alt="HexHUD" width="128" align="right">

# HexHUD

A honeycomb HUD for **WoW Forever** played with a **gamepad** (the game's Gamepad UI). Your gamepad action
bar, player / target / pet / party frames, minimap and consumables, drawn as hexagons in one cluster at the
bottom of the screen.

A fork of [HexPad](https://www.curseforge.com/wow/addons/hexpad) (MIT): same look and textures, rebuilt as a
**skin over the game's own gamepad UI** instead of a replacement for it.

**[English](#english) · [Русский](#русский)**

---

# English

## Why a fork

HexPad took the gamepad buttons over and hid game frames, which broke the game's own controls (the target
menu on Y, "addon blocked" errors). HexHUD does the opposite: the game keeps every button, its layers (LT,
RT, LT+RT), its pages and its targeting bars. HexHUD reads what the game's gamepad bar shows right now and
draws it as hexagons. Game frames it draws over are only made transparent and click-through, never hidden or
moved.

## What you get

- **Honeycomb action bar** mirroring the game's gamepad bar: D-pad and X / Y / B / A, the layer in use
  (colored border per layer), cooldowns, charges, usability, procs, page number. Hexes are clickable with the
  mouse too.
- **LB+LT / RB+RT buttons** (pet portrait, class flyout) as two small hexes, each movable.
- **Player and target frames**: hexagon portrait, slanted health and power bars, level, rest / combat /
  leader / raid mark icons, combo points, target cast bar, target auras, a target info tooltip under the
  target, target of target, pet.
- **Party frames** in the same look (when the game's party frames are not raid-style).
- **Minimap in a hexagon**, in the middle of the HUD or in the corner: zone, clock, coordinates, XP ring,
  mail / tracking / calendar, addon buttons collected in a tray.
- **Consumables strip**: one hexagon per food, drink, potion, elixir and flask in your bags, clickable (also in
  combat), as a row or a column.
- **Fading per part**: in the Visibility tab, choose when each part shows at full opacity. Conditions include
  in or out of combat, in a party or raid, mouse over, target, casting, holding a chosen controller button,
  and a new chat message for chat. Chat and the quest list use LB by default, including with EllesmereUI.
- **Six layouts**: minimap in the middle or in the corner × unit frames top / middle / bottom.
- **Select opens the world map** while no other window is open (the game's own map command).
- **Hexagon look for the standard action bars** when the Gamepad UI is off.
- **Gamepad navigation in the settings window**: D-pad moves, A presses, B closes, LB / RB switch tabs.
  The window has its own scale slider and a **HexHUD** button in the game menu (Esc).
- Optional: **button engine** (beta, off by default). Instead of the game's pages, HexHUD picks a set of
  panels by your target — no target, enemy, friend — with four layers each (base, LT, RT, LT+RT): 12 panels.
  Any button can also be Jump, Interact, Cancel or the target menu. A set with nothing bound shows the one
  before it. The engine steps aside for vehicles, possess, pet battles and while a game window is open.
  Set it up on the **Binds** tab: drag spells and macros from the list (spellbook groups, ranks, tooltips)
  onto the buttons, or click a button for its menu.

## Requirements

- **WoW Forever** with the **Gamepad UI** turned on. Without it only the minimap, unit frames, consumables
  and the bar skin do anything.
- EllesmereUI is optional. When its chat or quest tracker run, HexHUD only shows / hides them.

## Getting started

Install, log in, done. `/hexhud` opens the settings window. To move things: `/hexhud unlock`, drag, then
`/hexhud lock` (or A / B on the gamepad). `/hexhud help` lists every command.

Set **HexHUD language** on the **General** tab to Auto, English or Русский. Reload the UI to apply it.

| Command | What it does |
|---|---|
| `/hexhud` | settings window |
| `/hexhud unlock` · `lock` | move the HUD, the LB+LT / RB+RT buttons, consumables, party frames |
| `/hexhud scale 0.5-2` | size |
| `/hexhud minimap center` · `corner` | where the minimap sits (`/reload`) |
| `/hexhud unitposition top` · `middle` · `bottom` | player and target frame placement |
| `/hexhud consumvertical on` · `off` | consumables as a column (`/reload`) |
| `/hexhud selectmap on` · `off` | Select opens the world map |
| `/hexhud engine on` · `off` | button engine (beta) |
| `/hexhud binds` | settings window on the Binds tab |
| `/hexhud layersreset` | default spots for this layout |
| `/hexhud dump` | diagnostic report, saved to SavedVariables |
| `/hexhud reset` | all defaults |

## Key bindings

HexHUD binds keys in exactly two places, both of which you can turn off:

- **Select → world map**, only while no other window is open (with a window open Select switches windows as
  the game does).
- **Button engine** (off by default): the D-pad, X / Y / B / A and the triggers press HexHUD's buttons
  for the current set and layer. Done with Blizzard's secure handlers, so it also works in combat; LB / RB
  and the LB+LT / RB+RT wheels stay the game's.

## Status

Built and played on one setup: WoW Forever 1.60, ruRU client, Xbox controller, a few characters. The
party frames, the button engine and the standard bar skin are written from the game's code and only lightly
tested. Bug reports with the output of `/hexhud dump` are very welcome.

## Credits and license

Design and textures: **HexPad** (CurseForge project by Jun54, addon author field Robert-Jan), MIT License.
HexHUD: SLCode, MIT License — see [LICENSE](LICENSE).

---

# Русский

## Зачем форк

HexPad забирал себе кнопки геймпада и прятал фреймы игры, из-за чего ломалось управление самой игры (меню
цели на Y, ошибки «аддон заблокирован»). HexHUD делает наоборот: все кнопки, слои (LT, RT, LT+RT),
страницы и панели прицеливания остаются у игры. HexHUD читает, что сейчас показывает панель геймпада, и
рисует это сотами. Фреймы игры под ним только становятся прозрачными и не ловят клики, их никто не прячет и
не двигает.

## Что внутри

- **Соты панели** повторяют панель геймпада: D-pad и X / Y / B / A, текущий слой (цвет рамки), кулдауны,
  заряды, доступность, проки, номер страницы. По сотам можно кликать мышкой.
- **Кнопки LB+LT / RB+RT** (портрет пета, классовое меню) — две маленькие соты, каждую можно передвинуть.
- **Рамки игрока и цели**: шестиугольный портрет, скошенные полосы здоровья и ресурса, уровень, значки
  отдыха / боя / лидера / метки, очки серии, полоса каста цели, эффекты цели, подсказка о цели, цель цели,
  пет.
- **Рамки группы** в том же стиле (если у игры не включены рамки группы в стиле рейда).
- **Миникарта в шестиугольнике** — в центре HUD или в углу: зона, часы, координаты, кольцо опыта, почта /
  отслеживание / календарь, кнопки аддонов в лотке.
- **Панель расходников**: по соте на каждую еду, питьё, зелье, эликсир и настой в сумках, нажимаются и в
  бою; рядом или столбиком.
- **Прозрачность по частям**: во вкладке «Видимость» для каждого элемента можно выбрать условия показа.
  Среди них нахождение в бою или вне боя, группа, рейд, наведение, цель, каст, удержание выбранной кнопки геймпада
  и новое сообщение для чата. Для чата и списка заданий по умолчанию назначена LB, в том числе с EllesmereUI.
- **Шесть компоновок**: карта в центре или в углу × рамки сверху / посередине / снизу.
- **Select открывает карту мира**, пока не открыто другое окно (командой самой игры).
- **Соты на обычных панелях** при выключенном геймпадном интерфейсе.
- **Управление окном настроек с геймпада**: D-pad — перемещение, A — нажать, B — закрыть, LB / RB —
  вкладки. У окна свой ползунок масштаба, а в меню игры (Esc) есть кнопка **HexHUD**.
- По желанию: **движок кнопок** (бета, по умолчанию выключен). Вместо страниц игры HexHUD выбирает набор
  панелей по цели — без цели, враг, союзник — по четыре слоя в каждом (база, LT, RT, LT+RT): 12 панелей.
  На любую кнопку можно поставить Прыжок, Взаимодействие, Отмену или меню цели. Пустой набор показывает
  предыдущий. Движок уступает транспорту, контролю, битвам питомцев и открытым окнам игры. Настраивается на
  вкладке **«Бинды»**: заклинания и макросы перетаскиваются из списка (группы как в книге, ранги,
  подсказки) на кнопки, или клик по кнопке открывает её меню.

## Требования

- **WoW Forever** с включённым **геймпадным интерфейсом**. Без него работают только миникарта, рамки,
  расходники и соты на обычных панелях.
- EllesmereUI — по желанию. Если работают его чат или трекер заданий, HexHUD их только показывает и прячет.

## Начало

Поставить, зайти, всё. `/hexhud` — окно настроек. Двигать: `/hexhud unlock`, перетащить, `/hexhud lock`
(или A / B на геймпаде). `/hexhud help` — все команды (таблица выше).

На вкладке **«Оформление»** в настройке **«Язык HexHUD»** выберите автоопределение, английский или русский.
Перезагрузите интерфейс, чтобы применить изменение.

## Бинды

HexHUD назначает клавиши ровно в двух местах, оба отключаются:

- **Select → карта мира**, только пока не открыто другое окно (с открытым окном Select переключает окна,
  как в игре).
- **Движок кнопок** (выключен по умолчанию): D-pad, X / Y / B / A и курки нажимают кнопки HexHUD текущего
  набора и слоя. Сделано через безопасные обработчики Blizzard, работает и в бою; LB / RB и колёса
  LB+LT / RB+RT остаются игровыми.

## Состояние

Сделано и опробовано на одной конфигурации: WoW Forever 1.60, клиент ruRU, геймпад Xbox, несколько
персонажей. Рамки группы, движок кнопок и соты на обычных панелях написаны по коду игры и проверены мало. Сообщения
об ошибках с выводом `/hexhud dump` очень помогают.

## Авторы и лицензия

Дизайн и текстуры: **HexPad** (проект CurseForge Jun54, автор в аддоне — Robert-Jan), лицензия MIT.
HexHUD: SLCode, лицензия MIT — см. [LICENSE](LICENSE).
