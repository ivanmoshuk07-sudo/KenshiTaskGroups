-- KenshiTaskGroups
-- Кнопка группы в каждой строке списка задач + панель групп + сортировка задач.
-- Порядок: группа 0 -> активная группа -> остальные группы по номеру; внутри группы порядок не меняется.
-- Группы хранятся в сохранении игры (OrdersReceiver::_NV_serialise / Character::_NV_loadFromSerialise).
-- Подпись панели переводится по языку игры (LocaleManager), иначе английский.
-- Написано под KenshiLua 0.3.13 (API MyGUI.create*/widget:createWidget).

local VERSION = '0.2.0-test1'
local TAG = '[TaskGroups]'

local TG = {}
_G.TaskGroups = TG -- доступ из консоли KenshiLua: TaskGroups.dump()
TG.version = VERSION
TG.jobGroup = {}   -- [charKey][jobKey] = 0..3
TG.active = {}     -- [charKey] = 1..3
TG.cellButtons = 0

---------------------------------------------------------------------------
-- Лог
---------------------------------------------------------------------------
local errorsSeen = {}
local function log(level, msg)
    local line = TAG .. '[' .. level .. '] ' .. tostring(msg)
    local ok = false
    if KenshiLua then
        local fn = (level == 'ERROR' and KenshiLua.logError) or (level == 'WARN' and KenshiLua.logWarn) or KenshiLua.log
        if type(fn) == 'function' then ok = pcall(fn, line) end
    end
    if not ok then print(line) end
end
local function info(m) log('INFO', m) end
-- подробный лог (по умолчанию выключен): в консоли KenshiLua TaskGroups.verbose = true
TG.verbose = false
local function dbg(m) if TG.verbose then log('DEBUG', m) end end
-- ошибка с одинаковым кодом пишется только первые 3 раза
local function err(code, detail)
    local n = (errorsSeen[code] or 0) + 1
    errorsSeen[code] = n
    if n <= 3 then log('ERROR', code .. ' ' .. tostring(detail)) end
end
TG.log = info

---------------------------------------------------------------------------
-- Ключи
---------------------------------------------------------------------------
local function handKey(h)
    if not h then return nil end
    local ok, s = pcall(function() return h:toString() end)
    if ok and s and s ~= '' then return s end
    return nil
end

local function jobKey(task)
    if not task then return nil end
    local parts = {}
    local ok, t = pcall(function() return task:key() end)
    parts[#parts + 1] = ok and tostring(t) or '?'
    local okS, subj = pcall(function() return task.subject end)
    local sk = nil
    if okS and subj then
        local okN, isNull = pcall(function() return subj:isNull() end)
        if not (okN and isNull) then sk = handKey(subj) end
    end
    parts[#parts + 1] = sk or '-'
    local okL, loc = pcall(function() return task.location end)
    if okL and loc then
        local okX, x, y, z = pcall(function() return loc.x, loc.y, loc.z end)
        if okX and x then
            parts[#parts + 1] = string.format('%d,%d,%d', math.floor(x), math.floor(y), math.floor(z))
        end
    end
    return table.concat(parts, '|')
end

local function getGroup(charKey, jKey)
    local t = charKey and TG.jobGroup[charKey]
    return (t and jKey and t[jKey]) or 0
end

local function setGroup(charKey, jKey, g)
    if not charKey or not jKey then return end
    TG.jobGroup[charKey] = TG.jobGroup[charKey] or {}
    TG.jobGroup[charKey][jKey] = (g ~= 0) and g or nil
end

local function alignRightVStretch()
    local ok, a = pcall(function() return bit.bor(MyGUI.Align.Right, MyGUI.Align.VStretch) end)
    if ok and a then return a end
    return MyGUI.Align.Right
end

---------------------------------------------------------------------------
-- Персонаж, чей список задач сейчас показан
---------------------------------------------------------------------------
local lastPanelChar = nil
Events.on('OrdersPanel::update', function(panel, character)
    TG.ordersPanel = panel
    local ok, h = pcall(function() return panel.ordersCharacter end)
    local key = ok and handKey(h) or nil
    if key ~= lastPanelChar then
        lastPanelChar = key
        dbg('ORDERS_PANEL char=' .. tostring(key))
    end
end)

local function currentCharKey()
    local p = TG.ordersPanel
    if not p then return nil end
    local ok, h = pcall(function() return p.ordersCharacter end)
    return ok and handKey(h) or nil
end


---------------------------------------------------------------------------
-- Сортировка задач персонажа (permajobs)
---------------------------------------------------------------------------
local function charKeyOf(c)
    local ok, h = pcall(function() return c:getHandle() end)
    return ok and handKey(h) or nil
end

local function rankOf(g, active)
    if g == 0 then return 0 end
    if g == active then return 1 end
    return 1 + g -- 1..3 -> 2..4 (активная группа уже отсеяна)
end

-- список задач: { {key=, name=, group=} }, индексы слотов с 0
local function readJobs(c, charKey)
    local n = c:getPermajobCount()
    local list = {}
    for i = 0, n - 1 do
        local t = c:getPermajobData(i)
        if not t then return nil, 'getPermajobData(' .. i .. ')=nil n=' .. n end
        local k = jobKey(t) or ('?' .. i)
        local okN, nm = pcall(function() return c:getPermajobName(i) end)
        list[#list + 1] = { key = k, name = (okN and nm) or '?', group = getGroup(charKey, k) }
    end
    -- одинаковые ключи (одинаковые задачи без цели) различаем по номеру вхождения
    local seen = {}
    for _, j in ipairs(list) do
        seen[j.key] = (seen[j.key] or 0) + 1
        j.id = j.key .. '#' .. seen[j.key]
    end
    return list
end

-- индексы (в cur) элементов наибольшей возрастающей подпоследовательности по позиции в desired:
-- эти задачи уже стоят в правильном взаимном порядке и не двигаются
local function lisKeep(seq)
    local n = #seq
    local len, prev = {}, {}
    local best, bestEnd = 0, nil
    for i = 1, n do
        len[i], prev[i] = 1, nil
        for j = 1, i - 1 do
            if seq[j] < seq[i] and len[j] + 1 > len[i] then len[i], prev[i] = len[j] + 1, j end
        end
        if len[i] > best then best, bestEnd = len[i], i end
    end
    local keep = {}
    local i = bestEnd
    while i do keep[i] = true; i = prev[i] end
    return keep
end

local function fmtJobs(list)
    local parts = {}
    for i, j in ipairs(list) do parts[i] = tostring(j.name) .. ':' .. j.group end
    return '[' .. table.concat(parts, ', ') .. ']'
end

-- quiet: не используется с test4b (каждый шаг пишется в лог)
local function sortCharacter(c, charKey, reason, quiet)
    if not c or not charKey then err('SORT_NO_CHAR', reason); return end
    local list, why = readJobs(c, charKey)
    if not list then err('SORT_READ_FAIL', charKey .. ' ' .. tostring(why)); return end
    local n = #list
    local active = TG.active[charKey] or 1
    if TG.verbose then dbg('SORT_START char=' .. charKey .. ' reason=' .. reason .. ' active=' .. active .. ' n=' .. n .. ' jobs=' .. fmtJobs(list)) end

    -- желаемый порядок: устойчивая сортировка по рангу
    local idx = {}
    for i = 1, n do idx[i] = i end
    table.sort(idx, function(a, b)
        local ra, rb = rankOf(list[a].group, active), rankOf(list[b].group, active)
        if ra ~= rb then return ra < rb end
        return a < b
    end)
    local desired = {}
    for i = 1, n do desired[i] = list[idx[i]].id end
    local before = fmtJobs(list)

    -- test7: двигаем только задачи вне наибольшей возрастающей подпоследовательности,
    -- каждую одним movePermajob (вставка): ставим сразу после предыдущей в desired
    local wantPos = {}
    for i, id in ipairs(desired) do wantPos[id] = i end
    local seq = {}
    for i, j in ipairs(list) do seq[i] = wantPos[j.id] end
    local keepIdx = lisKeep(seq)
    local stay = {}
    for i in pairs(keepIdx) do stay[list[i].id] = true end

    -- ведём свою копию списка (sim) с постоянными id; после каждого переноса сверяем с игрой по ключам
    -- (у одинаковых задач ключи одинаковые — они взаимозаменяемы, номер вхождения мог измениться)
    local sim = {}
    for i, j in ipairs(list) do sim[i] = j end
    local function indexOf(id)
        for i, j in ipairs(sim) do if j.id == id then return i end end
    end
    local function sameKeys(a, b)
        for i = 1, n do if a[i].key ~= b[i].key then return false end end
        return true
    end

    local moves = 0
    local cur = list
    for k = 1, n do
        local id = desired[k]
        if not stay[id] then
            local from = indexOf(id)
            if not from then err('SORT_LOST', charKey .. ' want=' .. id); return end
            local to = 1
            if k > 1 then
                local p = indexOf(desired[k - 1])
                if not p then err('SORT_LOST', charKey .. ' prev=' .. desired[k - 1]); return end
                to = (from < p) and p or (p + 1) -- после удаления из from всё правее сдвигается на 1
            end
            if from ~= to then
                dbg('SORT_MOVE char=' .. charKey .. ' movePermajob(' .. (from - 1) .. ',' .. (to - 1) .. ') job=' .. tostring(sim[from].name))
                c:movePermajob(from - 1, to - 1)
                moves = moves + 1
                table.insert(sim, to, table.remove(sim, from))
                local nl, why2 = readJobs(c, charKey)
                if not nl or #nl ~= n then err('SORT_COUNT_CHANGED', charKey .. ' ' .. tostring(why2)); return end
                cur = nl
                if not sameKeys(cur, sim) then
                    err('SORT_MOVE_UNEXPECTED', charKey .. ' movePermajob(' .. (from - 1) .. ',' .. (to - 1) .. ') -> ' .. fmtJobs(cur))
                    return
                end
            end
        end
    end
    -- итоговая проверка всего порядка
    local want = {}
    for i, id in ipairs(desired) do want[i] = { key = id:match('^(.*)#%d+$') } end
    if not sameKeys(cur, want) then err('SORT_RESULT_MISMATCH', charKey .. ' ' .. fmtJobs(cur)); return end

    if moves > 0 then
        info('SORT char=' .. charKey .. ' reason=' .. reason .. ' active=' .. active .. ' before=' .. before .. ' after=' .. fmtJobs(cur) .. ' moves=' .. moves)
    end
    -- обновить список задач на экране, если он показывает этого персонажа
    if moves > 0 and TG.ordersPanel and currentCharKey() == charKey then
        dbg('SORT_REFRESH char=' .. charKey)
        local ok, e = pcall(function() TG.ordersPanel:refreshOrders() end)
        if not ok then err('SORT_REFRESH_FAIL', e) else dbg('SORT_REFRESH_DONE char=' .. charKey) end
    end
end

local function safeSort(c, charKey, reason, quiet)
    local ok, e = pcall(sortCharacter, c, charKey, reason, quiet)
    if not ok then err('SORT_ERROR', reason .. ' ' .. tostring(e)) end
end
TG.sort = safeSort

-- test4b: событие Character::addJob убрано (подозрение на вылет purecall в test4).
-- Новая задача (группа 0) встаёт на место при следующем нажатии стрелки или смене номера.

---------------------------------------------------------------------------
-- Выбор группы (всплывающий список 0..3)
---------------------------------------------------------------------------
local PICKER_NAME = 'TaskGroups_Picker'
local picker = nil
local pickerFor = nil -- имя кнопки, для которой открыт список

local function closePicker()
    if picker then
        pcall(function() MyGUI.destroyWidget(picker) end)
        picker = nil
    end
    pickerFor = nil
end

local function openPicker(sender)
    local name = sender:getName()
    if pickerFor == name then closePicker(); return end
    closePicker()
    local charKey = sender:getUserString('TG_char')
    local jKey = sender:getUserString('TG_job')
    local okC, pickChar = pcall(function() return TG.ordersPanel.ordersCharacter:getCharacter() end)
    if not okC then pickChar = nil end
    local ax, ay, aw, ah = sender:getAbsoluteCoord()
    local skin = MyGUI.isSkinExist('Kenshi_FloatingPanelSkin') and 'Kenshi_FloatingPanelSkin' or 'PanelEmpty'
    local pad = 2
    local h = 4 * ah + 2 * pad
    picker = MyGUI.createWidget('Widget', skin, ax - pad, ay - h, aw + 2 * pad, h, MyGUI.Align.Default, 'Popup', PICKER_NAME)
    if not picker then err('PICKER_CREATE_FAIL', name); return end
    pickerFor = name
    for g = 0, 3 do
        local b = picker:createWidget('Button', 'Kenshi_Button1', pad, pad + (3 - g) * ah, aw, ah, MyGUI.Align.Default, PICKER_NAME .. '_' .. g)
        if b then
            b:setCaption(tostring(g))
            b:on('eventMouseButtonClick', function()
                local old = getGroup(charKey, jKey)
                setGroup(charKey, jKey, g)
                local icon = MyGUI.findWidget(name)
                if icon then icon:setCaption(tostring(g)) end
                info('GROUP_SET char=' .. tostring(charKey) .. ' job=' .. tostring(jKey) .. ' ' .. tostring(old) .. '->' .. g)
                closePicker()
                if old ~= g then safeSort(pickChar, charKey, 'groupSet', false) end
            end)
        end
    end
    dbg('PICKER_OPEN char=' .. tostring(charKey) .. ' job=' .. tostring(jKey) .. ' group=' .. getGroup(charKey, jKey))
end

---------------------------------------------------------------------------
-- Кнопка группы в строке списка задач (рядом с крестиком)
---------------------------------------------------------------------------
local function findCellButton(root)
    local okC, count = pcall(function() return root:getChildCount() end)
    if not okC or not count then return nil end
    for i = 0, count - 1 do
        local okW, w = pcall(function() return root:getChildAt(i) end)
        if okW and w then
            local okU, isOurs = pcall(function() return w:getUserString('TG') == 'btn' end)
            if okU and isOurs then return w end
        end
    end
    return nil
end

local function onCellUpdate(cell, info_, data)
    local root = cell:getWidget()
    local remove = cell.removeButton
    if not root or not remove then err('CELL_NO_WIDGETS', tostring(root) .. ' ' .. tostring(remove)); return end
    local rx, ry, rw, rh = remove:getCoord()

    local btn = findCellButton(root)
    if not btn then
        TG.cellButtons = TG.cellButtons + 1
        local name = 'TaskGroups_Cell_' .. TG.cellButtons
        btn = root:createWidget('Button', 'Kenshi_Button1', rx - rw, ry, rw, rh, alignRightVStretch(), name)
        if not btn then err('CELL_BUTTON_CREATE_FAIL', name); return end
        btn:setUserString('TG', 'btn')
        btn:on('eventMouseButtonClick', function(sender)
            local ok, e = pcall(openPicker, sender)
            if not ok then err('PICKER_ERROR', e) end
        end)
        dbg('CELL_BUTTON_CREATED ' .. name .. ' at ' .. (rx - rw) .. ',' .. ry .. ' ' .. rw .. 'x' .. rh)
    end

    -- текст задачи не должен заходить под нашу кнопку
    local text = cell.orderText
    if text then
        local tx, ty, tw, th = text:getCoord()
        local maxW = (rx - rw - 2) - tx
        if maxW > 20 and tw > maxW then text:setSize(maxW, th) end
    end

    local charKey = currentCharKey()
    local okT, task = pcall(function() return data and data.task end)
    local jKey = okT and jobKey(task) or nil
    btn:setUserString('TG_char', charKey or '')
    btn:setUserString('TG_job', jKey or '')
    btn:setCaption(tostring(getGroup(charKey, jKey)))
end

Events.on('OrderCellView::update', function(cell, info_, data)
    local ok, e = pcall(onCellUpdate, cell, info_, data)
    if not ok then err('CELL_UPDATE_ERROR', e) end
end)

---------------------------------------------------------------------------
-- Панель групп (как панель этажей)
---------------------------------------------------------------------------
local PANEL_NAME = 'TaskGroups_Panel'
local panel, panelText = nil, nil
local lastCaption = nil

local function playerInterface()
    if type(getPlayerInterface) == 'function' then
        local ok, p = pcall(getPlayerInterface)
        if ok and p then return p end
    end
    local w = getGameWorld()
    return w and w.player or nil
end

-- выделенные персонажи игрока: список ключей (+ персонажи, если нужно)
local function selectedKeys(withChars)
    local keys, chars = {}, {}
    local pi = playerInterface()
    if not pi then return keys, chars end
    local ok, set = pcall(function() return pi.selectedCharacters end)
    if not ok or not set then return keys, chars end
    local okT, tbl = pcall(function() return set:toTable() end)
    if not okT or not tbl then return keys, chars end
    for h, _ in pairs(tbl) do
        local okC, c = pcall(function() return h:getCharacter() end)
        if okC and c then
            local okP, isPlayer = pcall(function() return c:isPlayerCharacter() end)
            if (not okP) or isPlayer then
                local k = handKey(h)
                if k then keys[#keys + 1] = k; chars[#chars + 1] = c end
            end
        end
    end
    if withChars then return keys, chars end
    return keys
end

-- общая активная группа выделенных: число, 'mix' или nil (никого)
local function commonGroup(keys)
    if #keys == 0 then return nil end
    local g = nil
    for _, k in ipairs(keys) do
        local a = TG.active[k] or 1
        if g == nil then g = a elseif g ~= a then return 'mix' end
    end
    return g
end

---------------------------------------------------------------------------
-- Перевод подписи панели. Слово «задачи» — как в переводе самой игры (кнопка Jobs).
-- Ключ — LocaleInfo.id из LocaleManager; неизвестный язык -> английский.
---------------------------------------------------------------------------
local L10N = {
    en = { jobs = 'Jobs', mixed = 'mixed' },
    ru = { jobs = 'Задачи', mixed = 'разные' },
    --@@L10N@@
}
local FALLBACK_LANG = 'en'
local lang = nil -- { id=, jobs=, mixed= }

local function detectLanguage(reason)
    local id, name, how = nil, nil, 'none'
    local ok, e = pcall(function()
        if type(LocaleManager) ~= 'table' or type(LocaleManager.getInstance) ~= 'function' then how = 'no_api'; return end
        local lm = LocaleManager.getInstance()
        if not lm then how = 'no_instance'; return end
        local cur = lm:getCurrentLocale()
        if not cur then how = 'no_locale'; return end
        id, name, how = cur.id, cur.name, 'api'
    end)
    if not ok then how = 'error ' .. tostring(e) end
    local entry = id and L10N[id]
    if not entry and id then entry = L10N[(tostring(id):match('^(%a+)') or ''):lower()] end
    local used = entry and id or FALLBACK_LANG
    entry = entry or L10N[FALLBACK_LANG]
    local new = { id = used, jobs = entry.jobs, mixed = entry.mixed }
    if not lang or lang.id ~= new.id then
        info('LANG reason=' .. reason .. ' how=' .. how .. ' game=' .. tostring(id) .. ' (' .. tostring(name) .. ') use=' .. used
            .. (used ~= id and ' (fallback)' or '') .. ' text="' .. new.jobs .. ' N" / "' .. new.mixed .. '"')
    end
    lang = new
end
TG.detectLanguage = detectLanguage

local function captionFor(g)
    if not lang then detectLanguage('caption') end
    if g == nil then return '-' end
    if g == 'mix' then return lang.mixed end
    return lang.jobs .. ' ' .. g
end
TG._captionFor = captionFor

local function refreshPanel()
    if not panelText then return end
    local cap = captionFor(commonGroup(selectedKeys()))
    if cap ~= lastCaption then
        lastCaption = cap
        panelText:setCaption(cap)
        dbg('PANEL_CAPTION ' .. cap)
    end
end

local function switchGroup(dir)
    local keys, chars = selectedKeys(true)
    if #keys == 0 then info('PANEL_SWITCH no selected characters'); return end
    local g = commonGroup(keys)
    local new
    if g == 'mix' then
        new = (dir > 0) and 1 or 3
    else
        new = (dir > 0) and (g % 3 + 1) or ((g - 2) % 3 + 1)
    end
    for _, k in ipairs(keys) do TG.active[k] = new end
    info('PANEL_SWITCH ' .. tostring(g) .. '->' .. new .. ' chars=' .. #keys)
    refreshPanel()
    for i, k in ipairs(keys) do safeSort(chars[i], k, 'switch', false) end
end

-- Размещение панели: над панелью времени (SpeedButtonsPanel), справа от панели этажей.
-- Размер и пропорции стрелок/текста берутся с живой панели этажей (UI-моды её меняют).
-- Никаких периодических проверок: пересчёт только по событиям игры.

local VANILLA = { -- Kenshi_MainPanel.layout (ваниль), доли экрана
    floor = { 0.684896, 0.657407, 0.0625, 0.101852 },
    speed = { 0.747917, 0.67963, 0.110417, 0.075 },
    up = { 0.325, 0.0909091, 0.416667, 0.309091 },
    down = { 0.325, 0.645455, 0.408333, 0.281818 },
    text = { 0.0833333, 0.4, 0.85, 0.236364 },
}

local function wname(w)
    local ok, n = pcall(function() return w:getName() end)
    return ok and n or '?'
end

local function endsWith(s, suffix)
    return type(s) == 'string' and #s >= #suffix and s:sub(-#suffix) == suffix
end

local function absRect(w)
    local x, y, ww, hh = w:getAbsoluteCoord()
    return { x, y, ww, hh }
end

local function overlaps(a, b)
    return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]
end

-- ищет панель этажей и панель времени через MainBarGUI
-- строки FIND_* пишутся только если результат поиска изменился с прошлого раза
local findLines, lastFindLog = {}, nil
local function flog(m) findLines[#findLines + 1] = m end
local function flushFindLog()
    local all = table.concat(findLines, '\n')
    if all ~= lastFindLog then
        lastFindLog = all
        for _, m in ipairs(findLines) do info(m) end
    end
    findLines = {}
end

-- запасной поиск: обход корневых виджетов MyGUI (глубина до 3), имя оканчивается на 'FloorPanel'
local function findFloorByWalk()
    local okG, gui = pcall(function() return MyGUI.Gui.getInstance() end)
    if not (okG and gui) then return nil end
    local okE, e = pcall(function() return gui:getEnumerator() end)
    if not (okE and e) then return nil end
    local function walk(w, depth)
        if depth > 3 then return nil end
        local n = w:getChildCount()
        for i = 0, n - 1 do
            local c = w:getChildAt(i)
            if c then
                if endsWith(wname(c), 'FloorPanel') then return c, w end
                local f, r = walk(c, depth + 1)
                if f then return f, r end
            end
        end
        return nil
    end
    while e:next() do
        local w = e:current()
        if w then
            local okW, f, r = pcall(walk, w, 1)
            if okW and f then return f, r end
        end
    end
    return nil
end

local function findGamePanels(mainbar)
    local floor, root, way = nil, nil, nil
    if not mainbar then
        flog('FIND_FLOOR fail way=mainbar reason=no-mainbar')
    else
        local okB, upBtn = pcall(function() return mainbar.floorUpButton end)
        if not (okB and upBtn) then
            flog('FIND_FLOOR fail way=floorUpButton reason=' .. tostring(upBtn))
        else
            local okP, f = pcall(function() return upBtn:getParent() end)
            if not (okP and f and type(f) ~= 'number') then
                flog('FIND_FLOOR fail way=getParent button=' .. wname(upBtn) .. ' reason=' .. tostring(f))
            else
                local okR, r = pcall(function() return f:getParent() end)
                if not (okR and r and type(r) ~= 'number') then
                    flog('FIND_FLOOR fail way=getParent(floor) floor=' .. wname(f) .. ' reason=' .. tostring(r))
                else
                    floor, root, way = f, r, 'mainbar'
                end
            end
        end
    end
    if not floor then
        local okW, f, r = pcall(findFloorByWalk)
        if okW and f and r then floor, root, way = f, r, 'walk'
        else flog('FIND_FLOOR fail way=walk reason=' .. tostring(okW and 'not-found' or f)); return nil end
    end
    flog('FIND_FLOOR ok way=' .. way .. ' floor=' .. wname(floor) .. ' root=' .. wname(root))
    local res = { floor = floor, root = root, siblings = {} }
    local count = root:getChildCount()
    for i = 0, count - 1 do
        local w = root:getChildAt(i)
        if w then
            local n = wname(w)
            if endsWith(n, 'SpeedButtonsPanel') then res.speed = w end
            res.siblings[#res.siblings + 1] = w
        end
    end
    if res.speed then flog('FIND_SPEED ok name=' .. wname(res.speed))
    else flog('FIND_SPEED fail siblings=' .. count) end
    -- пропорции стрелок и текста внутри панели этажей
    local f = absRect(floor)
    local fc = floor:getChildCount()
    for i = 0, fc - 1 do
        local c = floor:getChildAt(i)
        if c then
            local n = wname(c)
            local r = absRect(c)
            local rel = { (r[1] - f[1]) / f[3], (r[2] - f[2]) / f[4], r[3] / f[3], r[4] / f[4] }
            if endsWith(n, 'FloorArrowUp') then res.up = rel
            elseif endsWith(n, 'FloorArrowDown') then res.down = rel
            elseif endsWith(n, 'FloorText') then res.text = rel end
        end
    end
    flog('FIND_FLOOR children up=' .. tostring(res.up ~= nil) .. ' down=' .. tostring(res.down ~= nil) .. ' text=' .. tostring(res.text ~= nil))
    return res
end

local lastRect = nil


local function buildPanel(x, y, w, h, up, down, text)
    panel = MyGUI.createWidget('Widget', 'Kenshi_FloorPanelSkin', x, y, w, h, MyGUI.Align.Default, 'Middle', PANEL_NAME)
    if not panel then err('PANEL_CREATE_FAIL', 'root'); return false end
    local u = panel:createWidgetReal('Button', 'Kenshi_FloorArrowUpSkin', up[1], up[2], up[3], up[4], MyGUI.Align.Default, PANEL_NAME .. '_Up')
    local d = panel:createWidgetReal('Button', 'Kenshi_FloorArrowDownSkin', down[1], down[2], down[3], down[4], MyGUI.Align.Default, PANEL_NAME .. '_Down')
    panelText = panel:createWidgetReal('TextBox', 'Kenshi_TextboxStandardText', text[1], text[2], text[3], text[4], MyGUI.Align.Default, PANEL_NAME .. '_Text')
    if panelText then pcall(function() panelText:setProperty('TextAlign', 'Center') end) end
    if u then u:on('eventMouseButtonClick', function()
        local ok, e = pcall(switchGroup, 1); if not ok then err('PANEL_UP_ERROR', e) end
    end) end
    if d then d:on('eventMouseButtonClick', function()
        local ok, e = pcall(switchGroup, -1); if not ok then err('PANEL_DOWN_ERROR', e) end
    end) end
    lastCaption = nil
    refreshPanel()
    return true
end

local function destroyPanel()
    if panel then pcall(function() MyGUI.destroyWidget(panel) end) end
    panel, panelText, lastCaption = nil, nil, nil
end

-- reason: load / mainbar / scaling / select
local function placePanel(reason, mainbar)
    if mainbar then TG.mainbar = mainbar end
    -- панель могла исчезнуть вместе с интерфейсом игры
    if panel and not MyGUI.findWidget(PANEL_NAME) then panel, panelText, lastRect = nil, nil, nil end

    local sw, sh = MyGUI.getViewSize()
    local g = findGamePanels(TG.mainbar)
    flushFindLog()
    local x, y, w, h, up, down, text, how
    if g and g.speed and absRect(g.floor)[3] > 0 and absRect(g.speed)[3] > 0 then
        local f, sp = absRect(g.floor), absRect(g.speed)
        w, h = f[3], f[4]
        y = sp[2] - h
        x = sp[1] + math.floor((sp[3] - w) / 2)
        if overlaps({ x, y, w, h }, f) then x = f[1] + f[3] end
        up, down, text = g.up or VANILLA.up, g.down or VANILLA.down, g.text or VANILLA.text
        how = 'live'
        for _, s in ipairs(g.siblings) do
            if s ~= g.floor and s ~= g.speed then
                local okV, vis = pcall(function() return s:getVisible() end)
                if okV and vis and overlaps({ x, y, w, h }, absRect(s)) then info('PANEL_OVERLAP with=' .. wname(s)) end
            end
        end
    else
        local fl, sp = VANILLA.floor, VANILLA.speed
        w, h = math.floor(fl[3] * sw), math.floor(fl[4] * sh)
        x = math.floor((sp[1] + (sp[3] - fl[3]) / 2) * sw)
        y = math.floor((sp[2] - fl[4]) * sh)
        up, down, text = VANILLA.up, VANILLA.down, VANILLA.text
        how = 'fallback'
        info('PANEL_FALLBACK view=' .. sw .. 'x' .. sh)
    end

    -- test8: без центрирования — точь-в-точь как у живой панели этажей (текстура ромба в ванили
    -- не по центру прямоугольника, стрелки «Этаж» стоят на 53% — так совпадают с рисунком)

    local rect = table.concat({ x, y, w, h }, ',')
    if panel and rect == lastRect then return end -- позиция не изменилась: ничего не делаем и не пишем
    destroyPanel()
    if buildPanel(x, y, w, h, up, down, text) then
        lastRect = rect
        TG.placedHow = how
        info('PANEL_PLACE reason=' .. reason .. ' how=' .. how .. ' at ' .. x .. ',' .. y .. ' ' .. w .. 'x' .. h .. ' view=' .. sw .. 'x' .. sh
            .. string.format(' arrows x=%.4f/%.4f text x=%.4f (as floor panel)', up[1], down[1], text[1]))
    end
end

local function safePlace(reason, mainbar)
    local ok, e = pcall(placePanel, reason, mainbar)
    if not ok then err('PANEL_PLACE_ERROR', reason .. ' ' .. tostring(e)) end
end

-- нижняя панель игры создана (загрузка игры / пересоздание интерфейса)
Events.on('MainBarGUI::_CONSTRUCTOR', function(mainbar)
    info('EVENT MainBarGUI::_CONSTRUCTOR')
    local ok, e = pcall(detectLanguage, 'mainbar')
    if not ok then err('LANG_ERROR', tostring(e)) end
    safePlace('mainbar', mainbar)
end)

-- игра настраивает масштаб интерфейса
Events.on('ForgottenGUI::setupGuiScaling', function(gui)
    info('EVENT ForgottenGUI::setupGuiScaling')
    local ok, mb = pcall(function() return gui.mainbar end)
    safePlace('scaling', ok and mb or nil)
end)

Events.on('MainBarGUI::ordersPanelFill', function(mainbar) TG.mainbar = mainbar end)

-- смена выделения: обновить надпись; если панели ещё нет (скрипт перезагружен в игре) или она стоит
-- по запасным координатам — попробовать поставить по живым панелям
Events.on('ForgottenGUI::selectedObjectsChanged', function(gui)
    if not panel or TG.placedHow ~= 'live' then
        local ok, mb = pcall(function() return gui.mainbar end)
        safePlace('select', ok and mb or nil)
        return
    end
    local ok, e = pcall(refreshPanel)
    if not ok then err('PANEL_REFRESH_ERROR', e) end
end)


---------------------------------------------------------------------------
-- Хранение групп в сохранении игры (test5)
-- Запись: OrdersReceiver::_NV_serialise -> data.sdata['TaskGroups'] (GameData 'ai', тип 67),
--   только у персонажей игрока, у которых есть группы или активная группа ~= 1.
-- Чтение: Character::_NV_loadFromSerialise -> saveState:getAllStates() -> sdata['TaskGroups'].
-- Формат: v1;a=<активная>;<ключ задачи>=<группа>;...
---------------------------------------------------------------------------
local SAVE_KEY = 'TaskGroups'

local function hasData(charKey)
    if (TG.active[charKey] or 1) ~= 1 then return true end
    local jobs = TG.jobGroup[charKey]
    return jobs ~= nil and next(jobs) ~= nil
end

local function encodeGroups(charKey)
    local parts = { 'v1', 'a=' .. tostring(TG.active[charKey] or 1) }
    local jobs = TG.jobGroup[charKey]
    if jobs then
        for k, g in pairs(jobs) do parts[#parts + 1] = k .. '=' .. g end
    end
    return table.concat(parts, ';')
end

-- возвращает active, jobs, count  или nil, причина
local function decodeGroups(str)
    if type(str) ~= 'string' then return nil, 'not-string' end
    local items = {}
    for part in str:gmatch('[^;]+') do items[#items + 1] = part end
    if items[1] ~= 'v1' then return nil, 'version=' .. tostring(items[1]) end
    local active, jobs, n = 1, {}, 0
    for i = 2, #items do
        local k, v = items[i]:match('^(.*)=(%d+)$')
        local g = tonumber(v)
        if k == 'a' then
            if g and g >= 1 and g <= 3 then active = g end
        elseif k and g and g >= 1 and g <= 3 then
            jobs[k] = g
            n = n + 1
        end
    end
    return active, jobs, n
end
TG.decode = decodeGroups

local saveStats = { calls = 0, player = 0, written = 0, failed = 0 }
Events.on('OrdersReceiver::_NV_serialise', function(orders, data)
    saveStats.calls = saveStats.calls + 1
    local ok, e = pcall(function()
        local c = orders.me
        if not c then return end
        local okP, isPlayer = pcall(function() return c:isPlayerCharacter() end)
        if not (okP and isPlayer) then return end
        saveStats.player = saveStats.player + 1
        local key = charKeyOf(c)
        if not key or not hasData(key) then return end
        local payload = encodeGroups(key)
        data.sdata[SAVE_KEY] = payload
        if data.sdata[SAVE_KEY] == payload then
            saveStats.written = saveStats.written + 1
            info('SAVE_WRITE char=' .. key .. ' payload=' .. payload)
        else
            saveStats.failed = saveStats.failed + 1
            err('SAVE_VERIFY_FAIL', key)
        end
    end)
    if not ok then err('SAVE_ERROR', e) end
end)

local loadStats = { calls = 0, applied = 0, cleared = 0 }

local function findSaved(saveState)
    local okS, states = pcall(function() return saveState:getAllStates() end)
    if not (okS and states) then return nil end
    local found = nil
    pcall(function()
        for k, gd in pairs(states) do
            local okH, has = pcall(function() return gd.sdata:has(SAVE_KEY) end)
            if okH and has then found = gd.sdata[SAVE_KEY]; return end
        end
    end)
    return found
end

Events.on('Character::_NV_loadFromSerialise', function(c, saveState)
    loadStats.calls = loadStats.calls + 1
    local ok, e = pcall(function()
        local okP, isPlayer = pcall(function() return c:isPlayerCharacter() end)
        if not (okP and isPlayer) then return end
        local key = charKeyOf(c)
        if not key then return end
        local str = findSaved(saveState)
        if str then
            local active, jobs, n = decodeGroups(str)
            if not active then err('LOAD_DECODE_FAIL', key .. ' ' .. tostring(jobs) .. ' str=' .. str); return end
            TG.active[key] = (active ~= 1) and active or nil
            TG.jobGroup[key] = (n > 0) and jobs or nil
            loadStats.applied = loadStats.applied + 1
            if n > 0 or active ~= 1 then
                info('LOAD_APPLY char=' .. key .. ' groups=' .. n .. ' active=' .. active)
            else
                dbg('LOAD_APPLY char=' .. key .. ' groups=0 active=1')
            end
        elseif hasData(key) then
            -- в этом сохранении групп нет, а в памяти остались от прошлой игры
            TG.active[key], TG.jobGroup[key] = nil, nil
            loadStats.cleared = loadStats.cleared + 1
            info('LOAD_CLEAR char=' .. key)
        end
    end)
    if not ok then err('LOAD_ERROR', e) end
end)

function TG.saveStats()
    info('SAVE_STATS save calls=' .. saveStats.calls .. ' player=' .. saveStats.player .. ' written=' .. saveStats.written .. ' failed=' .. saveStats.failed
        .. ' | load calls=' .. loadStats.calls .. ' applied=' .. loadStats.applied .. ' cleared=' .. loadStats.cleared)
end
Events.on('MainBarGUI::_CONSTRUCTOR', function() TG.saveStats() end)

function TG.dump()
    local n = 0
    for c, jobs in pairs(TG.jobGroup) do
        for j, g in pairs(jobs) do
            n = n + 1
            info('DUMP char=' .. c .. ' job=' .. j .. ' group=' .. g)
        end
    end
    for c, a in pairs(TG.active) do info('DUMP active char=' .. c .. ' group=' .. a) end
    info('DUMP total=' .. n .. ' cellButtons=' .. TG.cellButtons)
end

info('LOADED ' .. VERSION)
