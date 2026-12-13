<img src="logo.png" alt="HexHUD" width="128" align="right">

# HexHUD

A honeycomb HUD for **WoW Forever** with gamepad action buttons, styled unit frames and a hexagonal minimap.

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
  (colored border per layer), cooldowns, charges, usability, procs, page number. With HexHUD panels on, the
  hexes take the mouse like the game's buttons, in combat too: click, drag, drop, tooltips.
- **LB+LT / RB+RT buttons** (pet portrait, class flyout) as two small hexes, each movable.
- **Unit frames**: hexagon portraits and styled bars for the player, target, focus, pet and target of target.
  The persistent target tooltip appears in Gamepad UI. Move the native frames and player cast bar in Edit Mode.
- **Native party frames** in the same look, with the game's raid-style frames left available.
- **Native boss frames** with styled health, power and cast bars. They can be previewed and moved in Edit Mode.
- **Native minimap in a hexagon**, with the game's zone, clock, mail, tracking and calendar, plus optional
  coordinates, XP ring and an addon-button tray. Position the minimap and party frames in Edit Mode.
- **Consumable placement**: choose a native bar in `/hexhud bars`. Click the refresh icon beside it to fill
  free slots with food, drinks, potions, elixirs and flasks. Bandages and scrolls are optional.
- **Fading per part**: in the Visibility tab, choose when each part shows at full opacity. Conditions include
  in or out of combat, in a party or raid, mouse over, target, casting, holding a chosen controller button,
  and a new chat message for chat. Chat and the quest list use LB by default, including with EllesmereUI.
- **Hide tracker** on the Glow tab makes the game's cooldown tracker invisible; it stays on for the button outlines.
- **HexHUD control layouts** at the top, middle or bottom, adjusted to the position of the native minimap.
- **Select opens the world map** while no other window is open (the game's own map command).
- **Page rules for built-in keyboard and mouse action bars** when the Gamepad UI is off. Use `/hexhud bars`
  to configure paging by target, mouseover or modifier keys. Use the game's Edit Mode to place and size bars.
- **Hexagonal player auras** on the game's buff and debuff frames. Position them in the game's Edit Mode.
- **Native nameplate styling** with a beveled health bar, a current-target marker and icons for active quest objectives.
- **Gamepad navigation in the settings window**: D-pad moves, A presses, B closes, LB / RB switch tabs.
  Open it from the **HexHUD** button in the game menu, the **H** button on the minimap,
  or with `/hexhud`.
- Optional **HexHUD panels by target** use actions for no target, a living enemy or a living ally, with
  a base, LT, RT and LT+RT layer for each. The game handles its own targeting and special bars. Use the
  **Gamepad** editor to assign actions and **Copy from** to make an editable copy of another tab.
  In stealth or a form one layer of every set plays the game's stance bar, as the game's own bar does. The layer
  comes from the game's stance bar setting in the gamepad options (`GamepadStanceBarOverride`): left bar — LT,
  right — RT, bottom — LT+RT, top — base; the page in it does not matter.

## Requirements

- **WoW Forever** in keyboard and mouse or Gamepad UI mode. The interface mode selects the matching bars.
- EllesmereUI is optional. When its chat or quest tracker run, HexHUD only shows / hides them.

## Getting started

Install, log in, done. `/hexhud` opens the settings window. To move things (with HexHUD gamepad panels on):
`/hexhud unlock`, drag, then `/hexhud lock` (or A / B on the gamepad). `/hexhud help` lists every command.

Choose Game language, English or Русский using **Language** next to the HexHUD title, then reload the UI.

| Command | What it does |
|---|---|
| `/hexhud` | settings window |
| `/hexhud unlock` · `lock` | move the HUD and the LB+LT / RB+RT buttons (needs HexHUD gamepad panels on) |
| `/hexhud scale 0.5-2` | size |
| `/hexhud tot on` · `off` | show or hide the game's target of target |
| `/hexhud xpbar on` · `off` | make the game's XP bars at the bottom transparent (they keep working) |
| `/hexhud cdm on` · `off` | hide the cooldown tracker, as **Hide tracker** on the Glow tab (stays on for outlines) |
| `/hexhud unitposition top` · `middle` · `bottom` | HexHUD controls layout |
| `/hexhud selectmap on` · `off` | Select opens the world map |
| `/hexhud engine on` · `off` | HexHUD gamepad panels by target |
| `/hexhud binds` | settings window on the Gamepad tab |
| `/hexhud bars` | page rules for built-in keyboard and mouse action bars |
| `/hexhud glow <spellID> <count\|off> [combo\|mana\|rage\|focus\|energy\|shards\|holy]` | highlight an action when its resource reaches the threshold |
| `/hexhud dump` | diagnostic report, saved to SavedVariables |

## Key bindings

HexHUD handles bindings in three places, each with its own switch.

- **Select → world map**, only while no other window is open (with a window open Select switches windows as
  the game does).
- **Gamepad panels by target** route actions on the D-pad and face buttons through HexHUD's secure buttons.
- **Keyboard and mouse bars**: the keys assigned to the game's bars also activate HexHUD's current page.

## Status

Built and played on one setup: WoW Forever 1.60, ruRU client, Xbox controller, a few characters. The
party frames and the standard bar skin are written from the game's code and only lightly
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
  заряды, доступность, проки, номер страницы. При включённых панелях HexHUD соты работают с мышью, как кнопки
  игры, и в бою: клик, перетаскивание, подсказки.
- **Кнопки LB+LT / RB+RT** (портрет пета, классовое меню) — две маленькие соты, каждую можно передвинуть.
- **Рамки персонажей**: шестиугольные портреты и оформление полос игрока, цели, фокуса, питомца и цели цели.
  Постоянная подсказка о цели показывается в режиме геймпада. Штатные рамки и полоса каста игрока передвигаются в режиме «Редактировать».
- **Штатные рамки группы** в том же стиле. Рейдовый вариант выбирается в игре.
- **Штатные рамки боссов** с оформленными полосами здоровья, ресурса и каста. Их можно показать и переместить в режиме «Редактировать».
- **Штатная миникарта в шестиугольнике**: зона, часы, почта, отслеживание и календарь от WoW,
  координаты, кольцо опыта и лоток значков от HexHUD. Миникарта и группа перемещаются в режиме «Редактировать».
- **Размещение расходников**: выбери штатную панель в `/hexhud bars`. Иконка обновления рядом с ней
  добавляет еду, питьё, зелья, эликсиры и настои в свободные ячейки. Бинты и свитки включаются отдельно.
- **Прозрачность по частям**: во вкладке «Видимость» для каждого элемента можно выбрать условия показа.
  Среди них нахождение в бою или вне боя, группа, рейд, наведение, цель, каст, удержание выбранной кнопки геймпада
  и новое сообщение для чата. Для чата и списка заданий по умолчанию назначена LB, в том числе с EllesmereUI.
- **«Скрыть трекер»** на вкладке «Подсветка» делает трекер перезарядок невидимым; он остаётся включённым для обводок.
- **Компоновки блоков HexHUD** сверху, посередине или снизу подстраиваются под положение штатной миникарты.
- **Select открывает карту мира**, пока не открыто другое окно (командой самой игры).
- **Правила смены страниц штатных панелей ПК** при выключенном геймпадном интерфейсе. `/hexhud bars`
  задаёт переключение по цели, наведению и клавишам-модификаторам. Раскладка панелей настраивается в режиме «Редактировать».
- **Бафы и дебафы в сотах** на штатных панелях. Их расположение настраивается в режиме «Редактировать».
- **Оформление штатных неймплейтов** со скошенной полоской здоровья, маркером цели и значками активных заданий.
- **Управление окном настроек с геймпада**: D-pad — перемещение, A — нажать, B — закрыть, LB / RB —
  вкладки. Откройте настройки кнопкой **HexHUD** в меню игры, кнопкой **H** на миникарте
  или командой `/hexhud`.
- По желанию можно включить **панели HexHUD по цели**. У наборов «Без цели», «Враг» и «Союзник» по четыре
  слоя (база, LT, RT, LT+RT). Выбор цели и специальные панели обрабатывает игра. В редакторе на вкладке
  **«Геймпад»** можно назначить действия и сделать редактируемую копию другого набора через **«Скопировать с»**.
  В стелсе и в формах один слой каждого набора берёт действия панели стойки, как родная панель игры. Какой —
  задаёт настройка игры **«Наложение индикатора стойки»** (настройки геймпада, раздел «Панели команд»): левая
  панель — LT, правая — RT, нижняя — LT+RT, верхняя — база; страница в ней не важна.

## Требования

- **WoW Forever**. Режим интерфейса определяет, какие панели показывает HexHUD.
- EllesmereUI — по желанию. Если работают его чат или трекер заданий, HexHUD их только показывает и прячет.

## Начало

Поставить, зайти, всё. `/hexhud` — окно настроек. Двигать (при включённых панелях HexHUD): `/hexhud unlock`,
перетащить, `/hexhud lock` (или A / B на геймпаде). `/hexhud help` — все команды (таблица выше).

В шапке окна рядом с названием HexHUD выберите язык аддона: «Как в игре», English или Русский. Перезагрузите
интерфейс, чтобы применить изменение.

## Бинды

У HexHUD три отключаемые настройки биндов.

- **Select → карта мира**, только пока не открыто другое окно (с открытым окном Select переключает окна,
  как в игре).
- **Панели HexHUD по цели** назначают действия на крестовину и лицевые кнопки через безопасные обработчики игры.
- **Панели ПК** используют игровые бинды для действий на текущей странице панели.

## Состояние

Сделано и опробовано на одной конфигурации: WoW Forever 1.60, клиент ruRU, геймпад Xbox, несколько
персонажей. Рамки группы и соты на обычных панелях написаны по коду игры и проверены мало. Сообщения
об ошибках с выводом `/hexhud dump` очень помогают.

## Авторы и лицензия

Дизайн и текстуры: **HexPad** (проект CurseForge Jun54, автор в аддоне — Robert-Jan), лицензия MIT.
HexHUD: SLCode, лицензия MIT — см. [LICENSE](LICENSE).

## Локальные сборки

`./sync.ps1` копирует HexHUD в WoW Forever. `./sync.ps1 -Retail` копирует отдельную пробную сборку
HexHUD Retail с собственными настройками. Для проверки панелей и неймплейтов выключите соответствующие
модули EllesmereUI. Новые файлы аддона подхватываются при следующем полном запуске клиента.
