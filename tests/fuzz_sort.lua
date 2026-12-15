-- Фазз-тест сортировки: случайные списки, проверка итогового порядка и числа переносов.
local SCRIPT = ...
local logs = {}
KenshiLua = { log = function(l) logs[#logs+1] = l end, logError = function(l) logs[#logs+1] = l end }
local handlers = {}
Events = { on = function(name, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end }
MyGUI = { Align = { Default = 0, Right = 2, VStretch = 12 }, findWidget = function() end, isSkinExist = function() return true end }
getGameWorld = function() return nil end
assert(loadfile(SCRIPT))()
math.randomseed(12345)
local function hand(s) return { toString = function() return s end, isNull = function() return false end } end
local total, totalMoves = 0, 0
for iter = 1, 3000 do
    local n = math.random(0, 12)
    local jobs = {}
    TaskGroups.jobGroup['c'] = {}
    for i = 1, n do
        local typ = math.random(1, 6) -- одинаковые типы = одинаковые ключи
        jobs[i] = { name = 'J' .. i, typ = typ, task = { key = function() return typ end, location = { x = 0, y = 0, z = 0 } } }
        TaskGroups.jobGroup['c'][typ .. '|-|0,0,0'] = math.random(0, 3)
    end
    for k, g in pairs(TaskGroups.jobGroup['c']) do if g == 0 then TaskGroups.jobGroup['c'][k] = nil end end
    TaskGroups.active['c'] = math.random(1, 3)
    local c = { jobs = jobs }
    function c:getHandle() return hand('c') end
    function c:getPermajobCount() return #self.jobs end
    function c:getPermajobData(i) return self.jobs[i + 1] and self.jobs[i + 1].task end
    function c:getPermajobName(i) return self.jobs[i + 1].name end
    function c:movePermajob(f, t) local j = table.remove(self.jobs, f + 1); table.insert(self.jobs, t + 1, j) end
    -- ожидаемый порядок
    local act = TaskGroups.active['c']
    local function rank(j) local g = TaskGroups.jobGroup['c'][j.typ .. '|-|0,0,0'] or 0; if g == act then return 0 elseif g == 0 then return 1 else return 1 + g end end
    local exp = {}
    for i, j in ipairs(jobs) do exp[i] = { j = j, i = i } end
    table.sort(exp, function(a, b) local ra, rb = rank(a.j), rank(b.j); if ra ~= rb then return ra < rb end return a.i < b.i end)
    local nlog = #logs
    TaskGroups.sort(c, 'c', 'fuzz')
    for i = nlog + 1, #logs do if logs[i]:find('ERROR') then error('iter ' .. iter .. ' ' .. logs[i]) end end
    for i = 1, n do
        if c.jobs[i].name ~= exp[i].j.name then
            -- одинаковые ключи взаимозаменяемы
            if c.jobs[i].typ ~= exp[i].j.typ then error('iter ' .. iter .. ' order mismatch at ' .. i) end
        end
    end
    for i = nlog + 1, #logs do local m = logs[i]:match('moves=(%d+)'); if m then totalMoves = totalMoves + tonumber(m) end end
    total = total + 1
end
print('fuzz ok iterations=' .. total .. ' totalMoves=' .. totalMoves)
