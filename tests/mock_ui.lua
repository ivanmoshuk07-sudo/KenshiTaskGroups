-- Мок-тест шага 2: запускает TaskGroups.lua с поддельными Events/MyGUI/игрой.
local SCRIPT = ...
local logs = {}
KenshiLua = { log = function(l) logs[#logs+1] = l end, logError = function(l) logs[#logs+1] = l end }

-- язык игры (KenshiLua LocaleManager)
local gameLocale = { id = 'ru_RU', name = 'Русский' }
LocaleManager = { getInstance = function() return { getCurrentLocale = function() return gameLocale end } end }

local handlers = {}
Events = { on = function(name, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn); return #handlers[name] end }
local function fire(name, ...) for _, fn in ipairs(handlers[name] or {}) do fn(...) end end

-- MyGUI
local byName = {}
local Widget = {}
Widget.__index = Widget
local function newWidget(t, skin, l, tp, w, h, name)
    local o = setmetatable({type=t, skin=skin, x=l, y=tp, w=w, h=h, name=name, children={}, us={}, ev={}, caption=''}, Widget)
    if name then byName[name] = o end
    return o
end
function Widget:createWidget(t, skin, l, tp, w, h, align, name) local c = newWidget(t, skin, l, tp, w, h, name); c.parent=self; table.insert(self.children, c); return c end
function Widget:createWidgetReal(t, skin, l, tp, w, h, align, name) return self:createWidget(t, skin, l, tp, w, h, align, name) end
function Widget:getChildCount() return #self.children end
function Widget:getChildAt(i) return self.children[i+1] end
function Widget:setUserString(k, v) self.us[k] = v end
function Widget:getUserString(k) return self.us[k] or '' end
function Widget:on(e, fn) self.ev[e] = fn; return 1 end
function Widget:click() self.ev.eventMouseButtonClick(self) end
function Widget:getCoord() return self.x, self.y, self.w, self.h end
function Widget:setSize(w, h) self.w, self.h = w, h end
function Widget:getAbsoluteCoord() return 1000 + self.x, 900 + self.y, self.w, self.h end
function Widget:setCaption(c) self.caption = c end
function Widget:getName() return self.name end
function Widget:setProperty() end
function Widget:getVisible() return true end
function Widget:getParent() return self.parent end
MyGUI = {
    Align = { Default = 0, Right = 2, VStretch = 12 },
    createWidget = function(t, skin, l, tp, w, h, align, layer, name) return newWidget(t, skin, l, tp, w, h, name) end,
    createWidgetReal = function(t, skin, l, tp, w, h, align, layer, name) return newWidget(t, skin, l, tp, w, h, name) end,
    findWidget = function(n) return byName[n] end,
    destroyWidget = function(w) if w.name then byName[w.name] = nil end; for _, c in ipairs(w.children) do byName[c.name] = nil end end,
    isSkinExist = function() return true end,
    getViewSize = function() return 1920, 1080 end,
}
function Widget:getAbsoluteCoord()
    if self.abs then return (table.unpack or unpack)(self.abs) end
    return 1000 + self.x, 900 + self.y, self.w, self.h
end

-- Игра
local chars = {}
local function hand(s) return { toString = function() return s end, isNull = function() return false end,
    getCharacter = function() return chars[s] or { isPlayerCharacter = function() return true end } end } end
-- персонаж с задачами; movePermajob = вставка (как предполагаем в игре)
local function makeChar(id, jobs)
    local c = { jobs = jobs }
    function c:isPlayerCharacter() return true end
    function c:getHandle() return hand(id) end
    function c:getPermajobCount() return #self.jobs end
    function c:getPermajobData(i) return self.jobs[i + 1] and self.jobs[i + 1].task end
    function c:getPermajobName(i) return self.jobs[i + 1] and self.jobs[i + 1].name end
    function c:movePermajob(from, to) local j = table.remove(self.jobs, from + 1); table.insert(self.jobs, to + 1, j) end
    chars[id] = c
    return c
end
local function job(name, typ) return { name = name, task = { key = function() return typ end, subject = nil, location = { x = 0, y = 0, z = 0 } } } end
local function names(c) local t = {} for i, j in ipairs(c.jobs) do t[i] = j.name end return table.concat(t, ',') end
local selected = { [hand('charA')] = true, [hand('charB')] = true }
local world = { initialized = true, player = { selectedCharacters = { toTable = function() return selected end } } }
getGameWorld = function() return world end

local chunk = assert(loadfile(SCRIPT))
chunk()

local function check(cond, msg) if not cond then for _, l in ipairs(logs) do print(l) end; error('FAIL: ' .. msg, 2) end; print('ok  ' .. msg) end

-- 1) панель над панелью времени, справа от панели этажей (раскладка Dark UI - 2 Rows при 1920x1080)
local mainRoot = newWidget('Widget', 'PanelEmpty', 0, 0, 1920, 1080, 'MainPanel_Root')
local floor = mainRoot:createWidget('Widget', 'Kenshi_FloorPanelSkin', 0, 0, 101, 101, 0, 'MainPanel_FloorPanel'); floor.abs = {1374, 743, 101, 101}
local speed = mainRoot:createWidget('Widget', 'x', 0, 0, 206, 62, 0, 'MainPanel_SpeedButtonsPanel'); speed.abs = {1436, 823, 206, 62}
local cs = mainRoot:createWidget('Widget', 'x', 0, 0, 101, 101, 0, 'MainPanel_CharacterSpeedPanel'); cs.abs = {1334, 812, 101, 101}
local up = floor:createWidget('Button', 'Kenshi_FloorArrowUpSkin', 0, 0, 40, 27, 0, 'MainPanel_FloorArrowUp'); up.abs = {1405, 751, 40, 27}
local fdown = floor:createWidget('Button', 'Kenshi_FloorArrowDownSkin', 0, 0, 38, 24, 0, 'MainPanel_FloorArrowDown'); fdown.abs = {1405, 812, 38, 24}
local ftext = floor:createWidget('TextBox', 'x', 0, 0, 108, 26, 0, 'MainPanel_FloorText'); ftext.abs = {1371, 781, 108, 26}
local mainbar = { floorUpButton = up }
fire('MainBarGUI::_CONSTRUCTOR', mainbar)
check(byName['TaskGroups_Panel'] ~= nil, 'panel created on MainBarGUI::_CONSTRUCTOR')
local P = byName['TaskGroups_Panel']
check(P.y == 823 - 101 and P.w == 101 and P.h == 101, 'panel above speed panel, floor size')
check(P.x == 1488, 'panel centered over speed panel, not overlapping floor')
floor.abs = {1450, 743, 101, 101}; speed.abs = {1436, 824, 206, 62}
fire('ForgottenGUI::setupGuiScaling', { mainbar = mainbar })
check(byName['TaskGroups_Panel'].x == 1551, 'shifted right when centered spot overlaps floor')
floor.abs = {1374, 743, 101, 101}; speed.abs = {1436, 823, 206, 62}
fire('ForgottenGUI::setupGuiScaling', { mainbar = mainbar })
local U = byName['TaskGroups_Panel_Up']
check(math.abs(U.w - 40/101) < 1e-9, 'arrow width copied from live floor panel')
local D, T = byName['TaskGroups_Panel_Down'], byName['TaskGroups_Panel_Text']
check(math.abs(U.x - 31/101) < 1e-9 and math.abs(D.x - 31/101) < 1e-9 and math.abs(T.x - (-3/101)) < 1e-9, 'arrows and text copied as in floor panel')
check(math.abs(U.y - 8/101) < 1e-9, 'vertical position kept')
local nlog = #logs
fire('ForgottenGUI::setupGuiScaling', { mainbar = mainbar })
local placed = 0
for i = nlog + 1, #logs do if logs[i]:find('PANEL_PLACE') then placed = placed + 1 end end
check(placed == 0, 'same position -> no rebuild, no PANEL_PLACE line')
speed.abs = {1600, 900, 206, 62}
fire('ForgottenGUI::setupGuiScaling', { mainbar = mainbar })
check(byName['TaskGroups_Panel'].y == 900 - 101, 'moved after scaling event')
-- 2) список задач персонажа charA, строка с задачей
local CA = makeChar('charA', { job('A', 1), job('B', 2), job('C', 3) })
makeChar('charB', {})
local panelObj = { ordersCharacter = hand('charA'), refreshOrders = function(self) self.refreshed = (self.refreshed or 0) + 1 end }
fire('OrdersPanel::update', panelObj, {})
local root = newWidget('Widget', 'Kenshi_ConnectBarSkin', 0, 0, 300, 20, 'cellRoot1')
local cell = { getWidget = function() return root end,
    removeButton = root:createWidget('Button', 'Kenshi_Button1', 270, 0, 30, 19, 0, 'RemoveButton'),
    orderText = root:createWidget('TextBox', 'x', 10, 0, 255, 20, 0, 'OrderText') }
local task = { key = function() return 42 end, subject = hand('bench1'), location = { x = 1.5, y = 2.2, z = -3.7 } }
fire('OrderCellView::update', cell, nil, { task = task })
local btn = byName['TaskGroups_Cell_1']
check(btn ~= nil and btn.x == 240 and btn.w == 30 and btn.h == 19, 'cell button 30x19 at x=240')
check(cell.orderText.w == 228, 'order text shrunk to 228')
check(btn.caption == '0', 'default group 0')
fire('OrderCellView::update', cell, nil, { task = task })
check(TaskGroups.cellButtons == 1, 'no duplicate button on second update')

-- 3) выбор группы 2
btn:click()
check(byName['TaskGroups_Picker'] ~= nil, 'picker opened')
byName['TaskGroups_Picker_2']:click()
check(btn.caption == '2', 'caption 2 after pick')
check(byName['TaskGroups_Picker'] == nil, 'picker closed')
check(TaskGroups.jobGroup['charA']['42|bench1|1,2,-4'] == 2, 'stored by job key')
fire('OrderCellView::update', cell, nil, { task = task })
check(btn.caption == '2', 'caption kept after redraw')

check(byName['TaskGroups_Panel_Text'].caption == 'Задачи 1', 'panel shows Задачи 1 (default, ru)')
-- 4) панель: стрелка вверх → 2, потом смешанные группы → mix
byName['TaskGroups_Panel_Up']:click()
check(byName['TaskGroups_Panel_Text'].caption == 'Задачи 2', 'up -> Задачи 2')
TaskGroups.active['charB'] = 3
fire('ForgottenGUI::selectedObjectsChanged', { mainbar = mainbar })
check(byName['TaskGroups_Panel_Text'].caption == 'разные', 'mixed -> разные')
byName['TaskGroups_Panel_Down']:click()
check(byName['TaskGroups_Panel_Text'].caption == 'Задачи 3', 'down from mix -> Задачи 3')

-- 5) getParent не работает (вернул число) -> поиск обходом корневых виджетов
local roots = { newWidget('Widget', 'x', 0, 0, 10, 10, 'Other'), mainRoot }
MyGUI.Gui = { getInstance = function() return { getEnumerator = function()
    local i = 0
    return { next = function() i = i + 1; return roots[i] ~= nil end, current = function() return roots[i] end }
end } end }
up.getParent = function() return 0, 0 end
speed.abs = {1436, 700, 206, 62}
fire('ForgottenGUI::setupGuiScaling', { mainbar = mainbar })
check(byName['TaskGroups_Panel'].y == 700 - 101, 'found floor panel by walking widget tree')
local walkLogged = false
for _, l in ipairs(logs) do if l:find('FIND_FLOOR ok way=walk') then walkLogged = true end end
check(walkLogged, 'log says way=walk')

-- 6) сортировка: C -> группа 1 (активная 1) => C,A,B
local function cellFor(jb)
    local r = newWidget('Widget', 'x', 0, 0, 300, 20, nil)
    local cl = { getWidget = function() return r end,
        removeButton = r:createWidget('Button', 'Kenshi_Button1', 270, 0, 30, 19, 0, nil),
        orderText = r:createWidget('TextBox', 'x', 10, 0, 255, 20, 0, nil) }
    fire('OrderCellView::update', cl, nil, { task = jb.task })
    return findBtn and findBtn(r) or r.children[3]
end
TaskGroups.active['charA'] = 1
TaskGroups.active['charB'] = 1
local bC = cellFor(CA.jobs[3]); bC:click(); byName['TaskGroups_Picker_1']:click()
check(names(CA) == 'A,B,C', 'group 1 job stays below group 0: ' .. names(CA))
-- B -> группа 2; переключаем панель на 2 у выделенных => B,A,C
local bB = cellFor(CA.jobs[2]); bB:click(); byName['TaskGroups_Picker_2']:click()
check(names(CA) == 'A,C,B', 'group 2 job below active group 1: ' .. names(CA))
check((panelObj.refreshed or 0) >= 1, 'orders panel refreshed')
selected = { [hand('charA')] = true }
world.player.selectedCharacters = { toTable = function() return selected end }
byName['TaskGroups_Panel_Up']:click()
check(TaskGroups.active['charA'] == 2 and names(CA) == 'A,B,C', 'switch to 2 -> A,B,C: ' .. names(CA))
-- test4b: Character::addJob не используется; новая задача D встаёт на место при следующей смене номера/стрелке
check(handlers['Character::addJob'] == nil, 'no Character::addJob handler')
table.insert(CA.jobs, job('D', 4))
byName['TaskGroups_Panel_Up']:click(); byName['TaskGroups_Panel_Down']:click()
check(names(CA) == 'A,D,B,C', 'new job placed on next switch: ' .. names(CA))

-- 7) test5: запись в GameData при сохранении, применение при загрузке
local function smap()
    local t = {}
    return setmetatable({}, { __index = function(_, k)
        if k == 'size' then return function() local n = 0 for _ in pairs(t) do n = n + 1 end return n end end
        if k == 'has' then return function(_, key) return t[key] ~= nil end end
        return t[k] end, __newindex = function(_, k, v) t[k] = v end })
end
local gd = { sdata = smap(), name = 'ai', type = 67 }
fire('OrdersReceiver::_NV_serialise', { me = CA }, gd)
local saved = gd.sdata.TaskGroups
check(saved ~= nil and saved:find('^v1;a=') ~= nil, 'payload written: ' .. tostring(saved))
local CB = chars['charB']
local gdB = { sdata = smap(), name = 'ai', type = 67 }
fire('OrdersReceiver::_NV_serialise', { me = CB }, gdB)
check(gdB.sdata.TaskGroups == nil or TaskGroups.active['charB'] ~= 1, 'no payload for char without groups')
-- имитация загрузки другого состояния: стираем память и загружаем
local before = {}
for k, g in pairs(TaskGroups.jobGroup['charA']) do before[k] = g end
local beforeActive = TaskGroups.active['charA']
TaskGroups.jobGroup['charA'] = nil; TaskGroups.active['charA'] = nil
fire('Character::_NV_loadFromSerialise', CA, { getAllStates = function() return { [67] = gd } end })
local same = true
for k, g in pairs(before) do if TaskGroups.jobGroup['charA'][k] ~= g then same = false end end
check(same and TaskGroups.active['charA'] == beforeActive, 'groups and active restored after load')
-- загрузка сохранения без групп очищает память
fire('Character::_NV_loadFromSerialise', CA, { getAllStates = function() return { [67] = { sdata = smap() } } end })
check(TaskGroups.jobGroup['charA'] == nil and TaskGroups.active['charA'] == nil, 'cleared when save has no groups')
local a, j, n = TaskGroups.decode('v1;a=2;57|-|0,0,0=1;87|998-1-2-3-0|0,0,0=3;bad;x=9')
check(a == 2 and n == 2 and j['87|998-1-2-3-0|0,0,0'] == 3, 'decode payload')

-- язык: английский, неизвестный (-> английский), нет API (-> английский)
gameLocale = { id = 'en_GB', name = 'English' }; TaskGroups.detectLanguage('test')
local function capOf(g) TaskGroups.detectLanguage('test'); return TaskGroups._captionFor(g) end
check(capOf(2) == 'Jobs 2' and capOf('mix') == 'mixed', 'en caption: ' .. capOf(2))
gameLocale = { id = 'xx_YY', name = 'Mod language' }
check(capOf(1) == 'Jobs 1', 'unknown -> en: ' .. capOf(1))
local saved = LocaleManager; LocaleManager = nil
check(capOf(3) == 'Jobs 3', 'no API -> en')
LocaleManager = saved; gameLocale = { id = 'ru_RU', name = 'Русский' }
check(capOf(1) == 'Задачи 1', 'back to ru')

print('--- log ---')
for _, l in ipairs(logs) do print(l) end
