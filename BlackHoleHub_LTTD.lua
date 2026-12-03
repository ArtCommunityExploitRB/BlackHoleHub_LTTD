--[[
    BlackHoleHub_LTTD  by  ART1XL1S      (UI: Rayfield)
    Игра: Legacy   PlaceId игры 131703399727686 | лобби 93712201161812

    Папка MacrosBHL_LTTD/
        Player/Settings.json   настройки скрипта
        Player/Player.json     выбранный макрос, AutoPlay
        Macros/<имя>.json      макрос (Actions: Place / Upgrade / Target / Sell / Skip / Vote ...)
        Macros/<имя>.bak       резервная копия

    ПК:      F8 = запись старт/стоп, F5 = запуск/стоп макроса
    Телефон: кнопки Record / Play

    Для Auto Execute: SELF_URL (raw-ссылка на этот файл) ИЛИ файл MacrosBHL_LTTD/BlackHoleHub_LTTD.lua
]]

local SELF_URL = "https://raw.githubusercontent.com/ArtCommunityExploitRB/BlackHoleHub_LTTD/refs/heads/main/BlackHoleHub_LTTD.lua"

if not game:IsLoaded() then game.Loaded:Wait() end

local genv = (getgenv and getgenv()) or _G
if genv.BHL_LTTD and type(genv.BHL_LTTD.Cleanup) == "function" then
    pcall(genv.BHL_LTTD.Cleanup)
end
local State = { Alive = true, Conns = {} }
genv.BHL_LTTD = State
local function track(c) State.Conns[#State.Conns + 1] = c return c end

---------------------------------------------------------------------
-- Сервисы
---------------------------------------------------------------------
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UIS               = game:GetService("UserInputService")
local HttpService       = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService        = game:GetService("GuiService")
local VirtualUser       = game:GetService("VirtualUser")
local okVIM, VIM = pcall(function() return game:GetService("VirtualInputManager") end)
if not okVIM then VIM = nil end

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui")

local GAME_PLACE  = 131703399727686
local LOBBY_PLACE = 93712201161812
local IN_GAME     = (game.PlaceId == GAME_PLACE)

-- Устройство определяется автоматически
local function pcMode()
    return not (UIS.TouchEnabled and not UIS.KeyboardEnabled)
end

---------------------------------------------------------------------
-- Файлы
---------------------------------------------------------------------
local ROOT          = "MacrosBHL_LTTD"
local PLAYER_DIR    = ROOT .. "/Player"
local MACROS_DIR    = ROOT .. "/Macros"
local SETTINGS_FILE = PLAYER_DIR .. "/Settings.json"
local PLAYER_FILE   = PLAYER_DIR .. "/Player.json"
local MAIN_FILE     = ROOT .. "/BlackHoleHub_LTTD.lua"

local FS_OK = (writefile and readfile and isfile and isfolder and makefolder) and true or false
if FS_OK then
    for _, d in ipairs({ ROOT, PLAYER_DIR, MACROS_DIR }) do
        if not isfolder(d) then pcall(makefolder, d) end
    end
end

local function readJson(path, default)
    if FS_OK and isfile(path) then
        local ok, data = pcall(function() return HttpService:JSONDecode(readfile(path)) end)
        if ok and type(data) == "table" then return data end
    end
    return default
end

local function writeJson(path, data)
    if not FS_OK then return false end
    return (pcall(function() writefile(path, HttpService:JSONEncode(data)) end))
end

local function mergeDefaults(t, defaults)
    for k, v in pairs(defaults) do
        if t[k] == nil then t[k] = v end
    end
    return t
end

local NO_MACRO = "(нет макросов)"

local cfg = mergeDefaults(readJson(SETTINGS_FILE, {}), {
    antiAfk      = true,
    autoExecute  = false,
    clickMode    = "Roblox", -- "Roblox" (внутри игры) | "Human" (реальный курсор ПК)
    clickOffsetY = 0,
    recordRemote = true,  -- писать вызовы сервера (Remote) при записи
    showMarkers  = true,  -- точки кликов на экране (зелёная = запись, красная = повтор)
})
local pcfg = mergeDefaults(readJson(PLAYER_FILE, {}), {
    selectedMacro = "",
    autoPlay      = false,
})

local saveQueued = false
local function saveAll()
    if saveQueued then return end
    saveQueued = true
    task.delay(0.4, function()
        saveQueued = false
        writeJson(SETTINGS_FILE, cfg)
        writeJson(PLAYER_FILE, pcfg)
    end)
end

---------------------------------------------------------------------
-- Утилиты
---------------------------------------------------------------------
local Rayfield -- загружается позже, в потоке интерфейса
local function notify(title, content, duration)
    if not Rayfield then return end
    pcall(function()
        Rayfield:Notify({ Title = tostring(title), Content = tostring(content or ""), Duration = duration or 3 })
    end)
end

local setStatus = function() end

local function r3(x) return math.floor(x * 1000 + 0.5) / 1000 end

local function curWave()
    local md = ReplicatedStorage:FindFirstChild("MatchData")
    local v = md and md:FindFirstChild("CurrentWave")
    return v and v.Value or 0
end

local function viewport()
    local cam = workspace.CurrentCamera
    return cam and cam.ViewportSize or Vector2.new(1920, 1080)
end

local function toScreen(rx, ry)
    local vp = viewport()
    return Vector2.new(rx * vp.X, ry * vp.Y + (cfg.clickOffsetY or 0))
end

local function isShown(obj)
    if not obj then return false end
    local cur = obj
    while cur and cur ~= PlayerGui do
        if cur:IsA("GuiObject") and not cur.Visible then return false end
        if cur:IsA("ScreenGui") and not cur.Enabled then return false end
        cur = cur.Parent
    end
    return true
end

-- точка внутри GUI-объекта (ox, oy от 0 до 1) в координатах экрана
local function guiPoint(obj, ox, oy)
    local ap, sz = obj.AbsolutePosition, obj.AbsoluteSize
    local pos = Vector2.new(ap.X + sz.X * ox, ap.Y + sz.Y * oy)
    local sg = obj:FindFirstAncestorOfClass("ScreenGui")
    if sg and not sg.IgnoreGuiInset then pos = pos + GuiService:GetGuiInset() end
    return pos
end

local function inputToPos(input)
    local vp = viewport()
    local pos
    if input.UserInputType == Enum.UserInputType.Touch then
        pos = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
    else
        pos = UIS:GetMouseLocation()
    end
    return {
        x = math.floor(pos.X), y = math.floor(pos.Y),
        rx = math.floor(pos.X / vp.X * 10000 + 0.5) / 10000,
        ry = math.floor(pos.Y / vp.Y * 10000 + 0.5) / 10000,
    }
end

local function comps12(cf)
    local c = { cf:GetComponents() }
    for i = 1, #c do c[i] = r3(c[i]) end
    return c
end

local function sameComps(a, b)
    if not a or not b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local function resolveFrom(root, path)
    local cur = root
    for _, n in ipairs(path) do
        cur = cur and cur:FindFirstChild(n)
        if not cur then return nil end
    end
    return cur
end

-- Деньги из Match.MoneyFrame.GameMoney ("$1,234", "$1.2K" ...)
local function getMoney()
    local lbl = resolveFrom(PlayerGui, { "Match", "MoneyFrame", "GameMoney" })
    if not lbl or not lbl:IsA("TextLabel") then return nil end
    local txt = lbl.Text:gsub(",", "")
    local num, suf = txt:match("([%d%.]+)%s*([KkMmBb]?)")
    num = tonumber(num)
    if not num then return nil end
    local mult = ({ k = 1e3, m = 1e6, b = 1e9 })[(suf or ""):lower()] or 1
    return math.floor(num * mult + 0.5)
end

---------------------------------------------------------------------
-- Макро-файлы
---------------------------------------------------------------------
local function sanitize(name)
    name = tostring(name or "")
    name = name:gsub("[\\/:%*%?\"<>|%c]", "")
    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", "_")
    return name
end

local function macroPath(name) return MACROS_DIR .. "/" .. name .. ".json" end
local function macroBak(name)  return MACROS_DIR .. "/" .. name .. ".bak" end

local function listMacros()
    local out = {}
    if FS_OK and listfiles then
        local ok, files = pcall(listfiles, MACROS_DIR)
        if ok and files then
            for _, f in ipairs(files) do
                local n = tostring(f):match("([^/\\]+)%.json$")
                if n then out[#out + 1] = n end
            end
        end
    end
    table.sort(out)
    return out
end

local function saveMacro(name, data)
    if not FS_OK then return false end
    local ok, json = pcall(function() return HttpService:JSONEncode(data) end)
    if not ok then return false end
    local path = macroPath(name)
    -- .bak = предыдущая версия файла (если была), иначе копия текущей
    local bak = json
    if isfile(path) then
        local okr, old = pcall(readfile, path)
        if okr and old and #old > 50 then bak = old end
    end
    pcall(writefile, macroBak(name), bak)
    return (pcall(writefile, path, json))
end

local function loadMacro(name)
    if not name or name == "" or name == NO_MACRO then return nil end
    return readJson(macroPath(name), nil)
end

local function newMacroData(name)
    local vp = viewport()
    return {
        Name = name, Game = "LegacyTD", Version = 2, Created = os.time(),
        Device = pcMode() and "PC" or "Mobile",
        Viewport = { X = vp.X, Y = vp.Y },
        TimeOrigin = "Start", TimeBasis = "Seconds",
        Duration = 0, ActionCount = 0, Actions = {},
    }
end

local function createMacro(name)
    name = sanitize(name)
    if name == "" then notify("Macros", "Введи название макроса", 3) return nil end
    if FS_OK and isfile(macroPath(name)) then notify("Macros", "«" .. name .. "» уже существует", 3) return nil end
    if not saveMacro(name, newMacroData(name)) then notify("Macros", "Не удалось создать файл", 3) return nil end
    notify("Macros", "Создан: " .. name, 3)
    return name
end

---------------------------------------------------------------------
-- Поиск целей клика: GUI-кнопка / точка в мире / юнит
---------------------------------------------------------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function guiPathOf(obj)
    local p, cur = {}, obj
    while cur and cur ~= PlayerGui do
        table.insert(p, 1, cur.Name)
        cur = cur.Parent
    end
    if cur ~= PlayerGui then return nil end
    return p
end

-- реальные элементы интерфейса, а не прозрачные контейнеры
local function meaningful(o)
    if o:IsA("GuiButton") then return true end
    if o:IsA("TextLabel") then return o.Text ~= "" end
    if o:IsA("ImageLabel") then return o.ImageTransparency < 1 end
    return o.BackgroundTransparency < 1
end

-- возвращает путь к самому «точному» элементу под курсором и смещение внутри него
local function guiTargetAt(x, y)
    local vp = viewport()
    local inset = GuiService:GetGuiInset()
    local best, bestBtn
    for _, ignore in ipairs({ false, true }) do
        local ok, list = pcall(function()
            return PlayerGui:GetGuiObjectsAtPosition(x, ignore and y or (y - inset.Y))
        end)
        if ok and list then
            for _, o in ipairs(list) do
                local sg = o:FindFirstAncestorOfClass("ScreenGui")
                local sz = o.AbsoluteSize
                if sg and sg.Name:sub(1, 4) ~= "BHL_" and sg.IgnoreGuiInset == ignore and sz.X > 0 and sz.Y > 0
                    and sz.X < vp.X * 0.6 and sz.Y < vp.Y * 0.6 and meaningful(o) then
                    local area = sz.X * sz.Y
                    local item = { o = o, a = area, gy = ignore and y or (y - inset.Y) }
                    if o:IsA("GuiButton") and (not bestBtn or area < bestBtn.a) then bestBtn = item end
                    if not best or area < best.a then best = item end
                end
            end
        end
    end
    local pick = bestBtn or best
    if not pick then return nil end
    local o = pick.o
    local ap, sz = o.AbsolutePosition, o.AbsoluteSize
    local ox = math.clamp((x - ap.X) / sz.X, 0, 1)
    local oy = math.clamp((pick.gy - ap.Y) / sz.Y, 0, 1)
    return guiPathOf(o), { r3(ox), r3(oy) }
end

local function worldInfo(x, y)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local ok, res = pcall(function()
        local filter = {}
        local char = LocalPlayer.Character
        if char then filter[#filter + 1] = char end
        local pm = workspace:FindFirstChild("PlacingModels")
        if pm then filter[#filter + 1] = pm end
        rayParams.FilterDescendantsInstances = filter
        local ray = cam:ViewportPointToRay(x, y)
        local hit = workspace:Raycast(ray.Origin, ray.Direction * 2000, rayParams)
        local pt = hit and hit.Position or (ray.Origin + ray.Direction * 500)
        local info = { Pos = { r3(pt.X), r3(pt.Y), r3(pt.Z) } }
        local troops = workspace:FindFirstChild("Troops")
        if hit and troops then
            local cur = hit.Instance
            while cur and cur ~= workspace do
                if cur.Parent == troops then
                    local pv = cur:GetPivot().Position
                    info.Model = cur
                    info.UnitPos = { r3(pv.X), r3(pv.Y), r3(pv.Z) }
                    info.Off = { r3(pt.X - pv.X), r3(pt.Y - pv.Y), r3(pt.Z - pv.Z) }
                    break
                end
                cur = cur.Parent
            end
        end
        return info
    end)
    return ok and res or nil
end

-- Вид действия по GUI-элементу
local function classifyGui(path)
    local s = table.concat(path, "/")
    if s:find("SkipWave") then return "Skip" end
    if s:find("AutoSkip") then return "AutoSkip" end
    if path[1] == "VotingFrame" or s:find("VoteFrame") then return "Vote" end
    if s:find("PlayAgain") then return "PlayAgain" end
    if s:find("ReturnToLobby") then return "Lobby" end
    if s:find("Upgrade") then return "Upgrade" end
    if s:find("Target") then return "Target" end
    if s:find("Sell") then return "Sell" end
    if s:find("Troop%d") then return "Slot" end
    return "Click"
end

---------------------------------------------------------------------
-- Ввод (воспроизведение): Roblox / Human / Touch
---------------------------------------------------------------------
local HUMAN_OK = (mousemoveabs and mouse1press and mouse1release) and true or false
local function humanMode()
    return cfg.clickMode == "Human" and HUMAN_OK and pcMode()
end

local VK = {
    Space = 0x20, Return = 0x0D, Tab = 0x09, Backspace = 0x08, Escape = 0x1B,
    LeftShift = 0xA0, RightShift = 0xA1, LeftControl = 0xA2, RightControl = 0xA3,
    LeftAlt = 0xA4, RightAlt = 0xA5, Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28,
    Delete = 0x2E, End = 0x23, Home = 0x24, PageUp = 0x21, PageDown = 0x22, Insert = 0x2D,
    Backquote = 0xC0, Minus = 0xBD, Equals = 0xBB, Comma = 0xBC, Period = 0xBE, Slash = 0xBF,
    One = 0x31, Two = 0x32, Three = 0x33, Four = 0x34, Five = 0x35,
    Six = 0x36, Seven = 0x37, Eight = 0x38, Nine = 0x39, Zero = 0x30,
}
local function vkOf(kc)
    local n = kc.Name
    if #n == 1 and n:match("%a") then return string.byte(n:upper()) end
    local f = n:match("^F(%d+)$")
    if f and tonumber(f) >= 1 and tonumber(f) <= 12 then return 0x6F + tonumber(f) end
    return VK[n]
end

local heldKeys = {}

local function sendKey(kc, down)
    local vk = humanMode() and keypress and keyrelease and vkOf(kc)
    if vk then
        pcall(down and keypress or keyrelease, vk)
    elseif VIM then
        pcall(function() VIM:SendKeyEvent(down, kc, false, game) end)
    end
end

local function sendMouse(button, down, pos)
    local hp, hr
    if button == 1 then hp, hr = mouse1press, mouse1release
    elseif button == 2 then hp, hr = mouse2press, mouse2release end
    if humanMode() and hp and hr then
        pcall(mousemoveabs, pos.X, pos.Y)
        pcall(down and hp or hr)
    elseif VIM then
        pcall(function()
            VIM:SendMouseMoveEvent(pos.X, pos.Y, game)
            VIM:SendMouseButtonEvent(pos.X, pos.Y, button - 1, down, game, 0)
        end)
    end
end

local function sendMove(pos)
    if humanMode() then
        pcall(mousemoveabs, pos.X, pos.Y)
    elseif VIM then
        pcall(function() VIM:SendMouseMoveEvent(pos.X, pos.Y, game) end)
    end
end

local function sendWheel(pos, d)
    if humanMode() and mousescroll then
        pcall(mousescroll, d > 0 and 120 or -120)
    elseif VIM then
        pcall(function() VIM:SendMouseWheelEvent(pos.X, pos.Y, d > 0, game) end)
    end
end

local markerGui
local function marker(pos, color)
    if not cfg.showMarkers or not pos then return end
    pcall(function()
        if not markerGui or not markerGui.Parent then
            markerGui = Instance.new("ScreenGui")
            markerGui.Name = "BHL_Marker"
            markerGui.IgnoreGuiInset = true
            markerGui.ResetOnSpawn = false
            markerGui.DisplayOrder = 2147483000
            markerGui.Parent = PlayerGui
        end
        local f = Instance.new("Frame")
        f.Size = UDim2.fromOffset(16, 16)
        f.AnchorPoint = Vector2.new(0.5, 0.5)
        f.Position = UDim2.fromOffset(pos.X, pos.Y)
        f.BackgroundColor3 = color
        f.BorderSizePixel = 0
        f.Active = false
        pcall(function() f.Interactable = false end)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = f
        f.Parent = markerGui
        game:GetService("Debris"):AddItem(f, 0.6)
    end)
end

local heldClicks = {}

local function pressDown(a, pos)
    local useTouch = (not pcMode()) and VIM and a.Button == 1 and not humanMode()
    a._touch = false
    if useTouch then
        a._touch = pcall(function() VIM:SendTouchEvent(1, 0, pos.X, pos.Y) end)
    end
    if not a._touch then sendMouse(a.Button, true, pos) end
    a._down = true
    heldClicks[a] = true
    marker(pos, Color3.fromRGB(255, 50, 50))
end

local function pressUp(a)
    if not a._down then return end
    local pos = a._pos
    if a._touch then
        pcall(function() VIM:SendTouchEvent(1, 2, pos.X, pos.Y) end)
    else
        sendMouse(a.Button, false, pos)
    end
    a._down = false
    heldClicks[a] = nil
end

---------------------------------------------------------------------
-- Запись
---------------------------------------------------------------------
local Recorder = {
    active = false, starting = false, t0 = 0, actions = {},
    pendClick = {}, pendKey = {}, unitKey = {}, nextKey = 0,
    selectedKey = nil, lastWorld = nil, lastWorldClock = 0,
    lastMove = nil, lastCam = nil, lastFov = nil,
    lastMouseT = -1, lastMouseX = -100, lastMouseY = -100,
    conns = {}, waveStart = 0, snapshot = nil,
    seen = 0, skipped = { ui = 0, touch = 0, err = 0 },
}
local Replay = { playing = false, token = 0, sameView = false, cross = false, cal = Vector2.new(0, 0) }

local function nowSec() return math.floor((os.clock() - Recorder.t0) * 1000 + 0.5) / 1000 end

-- light = true: только Time (Move / Camera / Mouse / State). Иначе + Wave, WaveTime, Money
local function addAction(a, light)
    a.Time = nowSec()
    if not light then
        a.Wave = curWave()
        a.WaveTime = r3(os.clock() - Recorder.waveStart) -- секунда внутри текущей волны
        local m = getMoney()
        if m then a.Money = m end
    end
    Recorder.actions[#Recorder.actions + 1] = a
    return a
end

local function unitKeyFor(model)
    local k = Recorder.unitKey[model]
    if not k then
        Recorder.nextKey = Recorder.nextKey + 1
        k = "T" .. Recorder.nextKey
        Recorder.unitKey[model] = k
    end
    return k
end

-- Rayfield: ищем окно где бы оно ни лежало (gethui / CoreGui / PlayerGui)
local rfGui
local function findRayfield()
    if rfGui and rfGui.Parent then return rfGui end
    rfGui = nil
    local roots = {}
    pcall(function() if gethui then roots[#roots + 1] = gethui() end end)
    pcall(function() roots[#roots + 1] = game:GetService("CoreGui") end)
    roots[#roots + 1] = PlayerGui
    for _, root in ipairs(roots) do
        pcall(function()
            for _, g in ipairs(root:GetChildren()) do
                if g:IsA("ScreenGui") then
                    local m = g:FindFirstChild("Main")
                    if m and (m:FindFirstChild("Topbar") or g.Name == "Rayfield") then rfGui = g return end
                end
            end
        end)
        if rfGui then return rfGui end
    end
    return nil
end

-- Скрываем Rayfield на время записи / воспроизведения и возвращаем после
local rfPrev
local function hideRayfield()
    local g = findRayfield()
    if g and rfPrev == nil then rfPrev = g.Enabled g.Enabled = false end
end
local function restoreRayfield()
    local g = findRayfield()
    if g and rfPrev ~= nil then g.Enabled = rfPrev end
    rfPrev = nil
end

-- Плашка «● REC» / «▶ PLAY» — наша собственная, кликабельна как «Стоп» (нужна на телефоне).
-- Клики по ней не записываются.
local recGui, recBtn
local function hideRecOverlay()
    pcall(function() if recGui then recGui:Destroy() end end)
    recGui, recBtn = nil, nil
end

local function showOverlay(kind)
    hideRecOverlay()
    pcall(function()
        local isRec = (kind == "REC")
        recGui = Instance.new("ScreenGui")
        recGui.Name = "BHL_Rec"
        recGui.IgnoreGuiInset = true
        recGui.ResetOnSpawn = false
        recGui.DisplayOrder = 2147483001
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(180, 34)
        b.AnchorPoint = Vector2.new(1, 0)
        b.Position = UDim2.new(1, -10, 0, 10)
        b.BackgroundColor3 = isRec and Color3.fromRGB(170, 25, 25) or Color3.fromRGB(30, 130, 60)
        b.TextColor3 = Color3.new(1, 1, 1)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 15
        b.Text = isRec and "● REC" or "▶ PLAY"
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 8)
        c.Parent = b
        b.Parent = recGui
        recGui.Parent = PlayerGui
        recBtn = b
        b.Activated:Connect(function()
            if isRec then
                if Recorder.active then Recorder.stop(false) end
            else
                if Replay.playing then Replay.stop() end
            end
        end)
        local t0 = os.clock()
        task.spawn(function()
            while recBtn == b do
                local alive = isRec and Recorder.active or ((not isRec) and Replay.playing)
                if not alive then break end
                local sec = math.floor(os.clock() - t0)
                local key = pcMode() and (isRec and "F8" or "F5") or "STOP"
                b.Text = ("%s %d:%02d  [%s]"):format(isRec and "● REC" or "▶ PLAY", sec // 60, sec % 60, key)
                task.wait(0.5)
            end
        end)
    end)
end

local function overRec(x, y)
    if not recBtn or not recBtn.Parent then return false end
    local ap, sz = recBtn.AbsolutePosition, recBtn.AbsoluteSize
    return x >= ap.X - 4 and x <= ap.X + sz.X + 4 and y >= ap.Y - 4 and y <= ap.Y + sz.Y + 4
end

-- клик по нашей плашке или по открытому окну Rayfield
local function overUI(x, y)
    if overRec(x, y) then return true end
    local g = findRayfield()
    if not g or not g.Enabled then return false end
    local main = g:FindFirstChild("Main")
    if not main or not main.Visible then return false end
    local pos, size = main.AbsolutePosition, main.AbsoluteSize
    local inset = GuiService:GetGuiInset()
    for _, off in ipairs({ Vector2.new(0, 0), inset }) do
        local p = pos + off
        if x >= p.X - 6 and x <= p.X + size.X + 6 and y >= p.Y - 6 and y <= p.Y + size.Y + 6 then
            return true
        end
    end
    return false
end

---------------------------------------------------------------------
-- Remote: запись вызовов сервера (точнее кликов — не зависит от экрана)
---------------------------------------------------------------------
local function instPath(inst)
    local p, cur = {}, inst
    while cur and cur ~= game do
        local n = cur.Name
        if n == LocalPlayer.Name then n = "%LP%" end
        table.insert(p, 1, n)
        cur = cur.Parent
    end
    if cur ~= game then return nil end
    return p
end

local function resolvePath(p)
    local cur = game
    for _, n in ipairs(p) do
        if n == "%LP%" then n = LocalPlayer.Name end
        cur = cur and cur:FindFirstChild(n)
        if not cur then return nil end
    end
    return cur
end

local function unitModelOf(inst)
    local troops = workspace:FindFirstChild("Troops")
    if not troops then return nil end
    local cur = inst
    while cur and cur ~= workspace do
        if cur.Parent == troops then return cur end
        cur = cur.Parent
    end
    return nil
end

local function findUnit(name, pos)
    local troops = workspace:FindFirstChild("Troops")
    if not troops then return nil end
    local want = Vector3.new(pos[1], pos[2], pos[3])
    local best, bestD
    for _, m in ipairs(troops:GetChildren()) do
        local okp, pv = pcall(function() return m:GetPivot().Position end)
        if okp then
            local d = (pv - want).Magnitude
            if d < 8 and (not bestD or d < bestD) and (not name or m.Name == name) then
                best, bestD = m, d
            end
        end
    end
    return best
end

local function ser(v, depth)
    depth = depth or 0
    if depth > 6 then return { t = "nil" } end
    local ty = typeof(v)
    if ty == "nil" then return { t = "nil" }
    elseif ty == "boolean" or ty == "string" then return v
    elseif ty == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return { t = "num", v = tostring(v) } end
        return v
    elseif ty == "Vector3" then return { t = "v3", v = { v.X, v.Y, v.Z } }
    elseif ty == "Vector2" then return { t = "v2", v = { v.X, v.Y } }
    elseif ty == "CFrame" then return { t = "cf", v = { v:GetComponents() } }
    elseif ty == "Color3" then return { t = "c3", v = { v.R, v.G, v.B } }
    elseif ty == "EnumItem" then return { t = "en", v = tostring(v) }
    elseif ty == "Instance" then
        if v == LocalPlayer then return { t = "lp" } end
        local u = unitModelOf(v)
        if u == v then
            local pv = u:GetPivot().Position
            return { t = "unit", key = unitKeyFor(u), name = u.Name, pos = { r3(pv.X), r3(pv.Y), r3(pv.Z) } }
        end
        return { t = "inst", p = instPath(v), n = v.Name }
    elseif ty == "table" then
        local n = #v
        local arr, hash = {}, nil
        for i = 1, n do arr[i] = ser(v[i], depth + 1) end
        for k, val in pairs(v) do
            if not (type(k) == "number" and k >= 1 and k <= n and math.floor(k) == k) then
                hash = hash or {}
                hash[#hash + 1] = { ser(k, depth + 1), ser(val, depth + 1) }
            end
        end
        return { t = "tbl", n = n, a = arr, h = hash }
    end
    return { t = "unsup", ty = ty }
end

local function deser(v)
    if type(v) ~= "table" then return v end
    local t = v.t
    if t == "nil" or t == "unsup" then return nil
    elseif t == "num" then return tonumber(v.v)
    elseif t == "v3" then return Vector3.new(v.v[1], v.v[2], v.v[3])
    elseif t == "v2" then return Vector2.new(v.v[1], v.v[2])
    elseif t == "cf" then return CFrame.new(unpack(v.v))
    elseif t == "c3" then return Color3.new(v.v[1], v.v[2], v.v[3])
    elseif t == "en" then
        local en, item = tostring(v.v):match("^Enum%.([^%.]+)%.(.+)$")
        local ok, res = pcall(function() return Enum[en][item] end)
        return ok and res or nil
    elseif t == "lp" then return LocalPlayer
    elseif t == "unit" then return findUnit(v.name, v.pos)
    elseif t == "inst" then return v.p and resolvePath(v.p) or nil
    elseif t == "tbl" then
        local out = {}
        for i = 1, (v.n or #v.a) do out[i] = deser(v.a[i]) end
        if v.h then
            for _, kv in ipairs(v.h) do
                local k = deser(kv[1])
                if k ~= nil then out[k] = deser(kv[2]) end
            end
        end
        return out
    end
    return nil
end

local function isExcludedRemotePath(path)
    for _, seg in ipairs(path) do
        local sg = tostring(seg)
        if sg:find("Test Remotes", 1, true) or sg == "CmdrClient" or sg == "AdminTools" then return true end
    end
    return false
end

-- логгер вызывается из хука (ставится один раз за сессию, ТОЛЬКО при первой записи)
genv.BHL_RemoteLogger = function(remote, method, ...)
    if not Recorder.active then return end
    local packed = table.pack(...)
    pcall(function()
        if typeof(remote) ~= "Instance" then return end
        local cn = remote.ClassName
        if cn ~= "RemoteEvent" and cn ~= "RemoteFunction" and cn ~= "UnreliableRemoteEvent" then return end
        local path = instPath(remote)
        if not path or isExcludedRemotePath(path) then return end
        local args = {}
        for i = 1, packed.n do args[i] = ser(packed[i]) end
        addAction({ Kind = "Remote", Remote = path, Method = method, N = packed.n, Args = args })
    end)
end

local HOOK_OK = false
local function installHook()
    if genv.BHL_HookInstalled then HOOK_OK = true return true end
    if not (hookmetamethod and getnamecallmethod and newcclosure and checkcaller) then return false end
    local ok = pcall(function()
        local old
        old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
            local m = getnamecallmethod()
            if (m == "FireServer" or m == "InvokeServer") and not checkcaller() then
                local lg = genv.BHL_RemoteLogger
                if lg then
                    lg(self, m, ...)
                    if setnamecallmethod then setnamecallmethod(m) end
                end
            end
            return old(self, ...)
        end))
    end)
    if ok then genv.BHL_HookInstalled = true HOOK_OK = true end
    return ok
end

function Recorder.start()
    if Recorder.active or Recorder.starting then return end
    if Recorder.saving then notify("Запись", "Подожди, идёт сохранение…", 2) return end
    if os.clock() < (Recorder.busyUntil or 0) then return end
    if Replay.playing then notify("Запись", "Сначала останови макрос", 3) return end
    local name = pcfg.selectedMacro
    if not name or name == "" or name == NO_MACRO then
        notify("Запись", "Сначала создай и выбери макрос", 3) return
    end
    if not FS_OK then notify("Запись", "Executor без writefile", 4) return end

    Recorder.actions, Recorder.pendClick, Recorder.pendKey = {}, {}, {}
    Recorder.unitKey, Recorder.nextKey, Recorder.selectedKey = {}, 0, nil
    Recorder.lastWorld, Recorder.lastMove, Recorder.lastCam, Recorder.lastFov = nil, nil, nil, nil
    Recorder.lastMouseT, Recorder.lastMouseX, Recorder.lastMouseY = -1, -100, -100
    Recorder.conns = {}
    Recorder.seen, Recorder.skipped = 0, { ui = 0, touch = 0, err = 0 }
    if cfg.recordRemote then pcall(installHook) end
    Recorder.t0 = os.clock()
    Recorder.name = name
    Recorder.active = true
    -- окно Rayfield скрываем на время записи, чтобы клики по нему не попали в макрос
    hideRayfield()
    showOverlay("REC")
    hookRecorderSources()

    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp then
        Recorder.lastMove = comps12(hrp.CFrame)
        addAction({ Kind = "Move", CFrame = Recorder.lastMove }, true)
    end
    local cam = workspace.CurrentCamera
    if cam then
        Recorder.lastCam, Recorder.lastFov = comps12(cam.CFrame), r3(cam.FieldOfView)
        addAction({ Kind = "Camera", CFrame = Recorder.lastCam, Fov = Recorder.lastFov }, true)
    end
    notify("Запись", "● ИДЁТ ЗАПИСЬ «" .. name .. "»", 3)
    setStatus("● Запись: " .. name)
end

-- Стоп: запись выключается СРАЗУ, а тяжёлое сохранение идёт в фоне.
-- Пока идёт сохранение (и ещё пару секунд после) новая запись не стартует —
-- раньше повторное нажатие F8 во время «зависания» запускало запись заново.
function Recorder.stop(byUi, sync)
    if not Recorder.active then return end
    Recorder.active = false
    Recorder.saving = true
    Recorder.busyUntil = os.clock() + 3
    hideRecOverlay()
    restoreRayfield()
    Recorder.endT = nowSec()
    for _, c in ipairs(Recorder.conns or {}) do pcall(function() c:Disconnect() end) end
    Recorder.conns = {}
    if sync then -- телепорт: сохраняем сразу, фоновый поток может не успеть
        pcall(Recorder.finish, byUi)
        Recorder.saving = false
        return
    end
    notify("Запись", "■ Остановлено, сохраняю…", 3)
    setStatus("Сохраняю…")
    task.spawn(function()
        task.wait(0.1)
        local ok, err = pcall(Recorder.finish, byUi)
        if not ok then
            warn("[BHL] save error:", err)
            notify("Запись", "Ошибка сохранения!", 4)
        end
        Recorder.saving = false
        Recorder.busyUntil = os.clock() + 1
    end)
end

function Recorder.finish(byUi)
    local endT = Recorder.endT or nowSec()

    -- закрываем незавершённые нажатия
    for _, a in pairs(Recorder.pendClick) do a.Hold = r3(math.max(endT - a.Time, 0.05)) end
    for _, a in pairs(Recorder.pendKey) do a.Hold = r3(math.max(endT - a.Time, 0.05)) end
    Recorder.pendClick, Recorder.pendKey = {}, {}

    local actions = Recorder.actions
    if byUi then
        -- вырезаем клик по кнопке «Record» (последние 0.6 сек)
        local clean = {}
        for _, a in ipairs(actions) do
            if not (a.Button and a.Time >= endT - 0.6) then clean[#clean + 1] = a end
        end
        actions = clean
    end

    local stats = {}
    for _, a in ipairs(actions) do stats[a.Kind] = (stats[a.Kind] or 0) + 1 end
    stats.ClicksSeen = Recorder.seen
    stats.ClicksSkippedMenu = Recorder.skipped.ui
    stats.ClicksSkippedTouch = Recorder.skipped.touch
    stats.ClicksFallback = Recorder.skipped.err

    local data = newMacroData(Recorder.name)
    local md = ReplicatedStorage:FindFirstChild("MatchData")
    local mapId = md and md:FindFirstChild("MapId")
    data.Map = mapId and mapId.Value or nil
    data.Snapshot = Recorder.snapshot
    data.Stats = stats
    data.Duration = endT
    data.ActionCount = #actions
    data.Actions = actions

    local ok = saveMacro(Recorder.name, data)
    if ok then
        notify("Запись", ("■ Сохранено «%s»: %d действий, %.0f сек\nКликов нажато: %d (мимо меню: %d, тач без кнопки: %d)"):format(Recorder.name, #actions, endT, Recorder.seen, Recorder.skipped.ui, Recorder.skipped.touch), 5)
    else
        notify("Запись", "Ошибка сохранения!", 4)
    end
    setStatus(("Сохранено: %s (%d действий)"):format(Recorder.name, #actions))
    Recorder.actions = {}
end

-- каждый кадр: движение, камера (позиция + FOV)
track(RunService.Heartbeat:Connect(function()
    if not Recorder.active then return end
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp then
        local c = comps12(hrp.CFrame)
        if not sameComps(c, Recorder.lastMove) then
            Recorder.lastMove = c
            addAction({ Kind = "Move", CFrame = c }, true)
        end
    end
    local cam = workspace.CurrentCamera
    if cam then
        local c, fov = comps12(cam.CFrame), r3(cam.FieldOfView)
        if not sameComps(c, Recorder.lastCam) or fov ~= Recorder.lastFov then
            Recorder.lastCam, Recorder.lastFov = c, fov
            addAction({ Kind = "Camera", CFrame = c, Fov = fov }, true)
        end
    end
end))

local function buttonIndex(ut)
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then return 1 end
    if ut == Enum.UserInputType.MouseButton2 then return 2 end
    if ut == Enum.UserInputType.MouseButton3 then return 3 end
    return nil
end

-- сборка действия-клика (цель: кнопка GUI / юнит / точка в мире)
local function buildClick(input, ut, b, p, gp)
    local gui, go = guiTargetAt(p.x, p.y)
    -- тач, который съела игра и не привязан к кнопке (джойстик, прыжок) — пропускаем
    if ut == Enum.UserInputType.Touch and gp and not gui then return false end

    local a = { Kind = "Click", Button = b, Hold = 0, Rx = p.rx, Ry = p.ry, X = p.x, Y = p.y }
    if gui then
        a.Gui, a.Go = gui, go
        a.Kind = classifyGui(gui)
        if a.Kind == "Vote" then a.Name = gui[#gui] end
        if a.Kind == "Upgrade" or a.Kind == "Target" or a.Kind == "Sell" then a.Key = Recorder.selectedKey end
    else
        local w = worldInfo(p.x, p.y)
        if w then
            a.Pos = w.Pos
            if w.Model then
                a.Kind = "Select"
                a.Key = unitKeyFor(w.Model)
                a.Name = w.Model.Name
                a.UnitPos, a.Off = w.UnitPos, w.Off
                Recorder.selectedKey = a.Key
            else
                Recorder.lastWorld, Recorder.lastWorldClock = a, os.clock()
            end
        end
    end
    return a
end

local function onInput(input, down, gp)
    if not Recorder.active then return end
    local ut = input.UserInputType

    if ut == Enum.UserInputType.Keyboard then
        if input.KeyCode == Enum.KeyCode.Unknown then return end
        local kn = input.KeyCode.Name
        if pcMode() and (kn == "F8" or kn == "F5") then return end
        if UIS:GetFocusedTextBox() then return end
        if down then
            local a = addAction({ Kind = "Key", Key = kn, Hold = 0 })
            Recorder.pendKey[kn] = a
        else
            local a = Recorder.pendKey[kn]
            if a then a.Hold = r3(math.max(nowSec() - a.Time, 0.03)) Recorder.pendKey[kn] = nil end
        end
        return
    end

    local b = buttonIndex(ut)
    if not b then return end
    local p = inputToPos(input)

    if down then
        Recorder.seen = Recorder.seen + 1
        if overUI(p.x, p.y) then
            Recorder.skipped.ui = Recorder.skipped.ui + 1
            return
        end
        local ok, a = pcall(buildClick, input, ut, b, p, gp)
        if ok and a == false then
            Recorder.skipped.touch = Recorder.skipped.touch + 1
            return
        end
        if not ok or not a then
            -- ошибка при разборе цели: клик всё равно записываем (по координатам), чтобы ничего не терять
            Recorder.skipped.err = Recorder.skipped.err + 1
            a = { Kind = "Click", Button = b, Hold = 0, Rx = p.rx, Ry = p.ry, X = p.x, Y = p.y }
        end
        addAction(a)
        Recorder.pendClick[b] = a
        marker(Vector2.new(p.x, p.y), Color3.fromRGB(0, 255, 80))
        if a.Kind == "Upgrade" or a.Kind == "Sell" then
            task.delay(0.5, function()
                local m = getMoney()
                if m and a.Money then a.Cost = a.Money - m end -- минус = получили деньги
            end)
        end
    else
        local a = Recorder.pendClick[b]
        if a then
            a.Hold = r3(math.max(nowSec() - a.Time, 0.04))
            Recorder.pendClick[b] = nil
        end
    end
end

-- Юниты: любой новый юнит пишем (UnitAdded), а если он появился сразу после
-- моего клика по земле — этот клик помечается как Place (название, позиция, цена)
if IN_GAME then
    task.spawn(function()
        local troops = workspace:WaitForChild("Troops", 15)
        if not troops or not State.Alive then return end
        track(troops.ChildAdded:Connect(function(child)
            if not Recorder.active then return end
            local placeA
            local a0 = Recorder.lastWorld
            if a0 and os.clock() - Recorder.lastWorldClock <= 2.5 then
                placeA = a0
                Recorder.lastWorld = nil
            end
            local added = addAction({ Kind = "UnitAdded", Name = child.Name, Key = unitKeyFor(child) })
            task.wait(0.1)
            pcall(function()
                local pv = child:GetPivot().Position
                added.Pos = { r3(pv.X), r3(pv.Y), r3(pv.Z) }
                added.Attrs, added.Values = snapAttrs(child)
                if Recorder.active then hookUnit(child) end
                if placeA then
                    placeA.Kind = "Place"
                    placeA.Name = child.Name
                    placeA.Key = added.Key
                    placeA.UnitPos = added.Pos
                    Recorder.selectedKey = placeA.Key
                    task.delay(0.5, function()
                        local m = getMoney()
                        if m and placeA.Money then placeA.Cost = placeA.Money - m end
                    end)
                end
            end)
        end))
        track(troops.ChildRemoved:Connect(function(child)
            if not Recorder.active then return end
            addAction({ Kind = "UnitRemoved", Name = child.Name, Key = Recorder.unitKey[child] })
        end))
    end)
end

---------------------------------------------------------------------
-- Воспроизведение: TimeTask — точный планировщик по времени записи
---------------------------------------------------------------------
local prevCamType, prevFov
local LEAD = 0.05 -- курсор приходит в точку за 50 мс до клика

function Replay.stop(silent)
    if not Replay.playing then return end
    Replay.playing = false
    Replay.token = Replay.token + 1
    if Replay.conn then Replay.conn:Disconnect() Replay.conn = nil end
    pcall(function() RunService:UnbindFromRenderStep("BHL_Cam") end)
    Replay.camTarget = nil
    for a in pairs(heldClicks) do pcall(pressUp, a) end
    for kc in pairs(heldKeys) do sendKey(kc, false) end
    heldClicks, heldKeys = {}, {}
    local cam = workspace.CurrentCamera
    if cam then
        if prevCamType then pcall(function() cam.CameraType = prevCamType end) end
        if prevFov then pcall(function() cam.FieldOfView = prevFov end) end
    end
    prevCamType, prevFov = nil, nil

    -- возвращаем персонажа туда, где он стоял до запуска; скорость обнуляем
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp then
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
        if Replay.startCF and not Replay.noMove then hrp.CFrame = Replay.startCF end
    end
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if cam and hum then pcall(function() cam.CameraSubject = hum end) end
    Replay.startCF = nil

    hideRecOverlay()
    restoreRayfield()
    if not silent then notify("Macros", "■ Остановлено", 2) end
    setStatus("Остановлено")
end

-- Куда кликнуть на ЭТОМ экране
local function resolveClick(a)
    -- тот же размер окна: повторяем точку записи
    if Replay.sameView and a.Rx and a.Ry then return toScreen(a.Rx, a.Ry) end

    local off = Vector2.new(0, cfg.clickOffsetY or 0)

    -- 1) кнопка интерфейса (Skip / Vote / Upgrade / Target / Slot ...)
    if a.Gui then
        local obj = resolveFrom(PlayerGui, a.Gui)
        if obj and obj:IsA("GuiObject") and isShown(obj) then
            local ox = a.Go and a.Go[1] or 0.5
            local oy = a.Go and a.Go[2] or 0.5
            return guiPoint(obj, ox, oy) + off
        end
        if a.Rx and a.Ry then return toScreen(a.Rx, a.Ry) end
        return nil
    end

    local cam = workspace.CurrentCamera
    if not cam then return nil end

    -- 2) юнит: ищем заново рядом с записанной позицией
    if a.UnitPos then
        local troops = workspace:FindFirstChild("Troops")
        if troops then
            local want = Vector3.new(a.UnitPos[1], a.UnitPos[2], a.UnitPos[3])
            local best, bestD
            for _, m in ipairs(troops:GetChildren()) do
                local okp, pv = pcall(function() return m:GetPivot().Position end)
                if okp then
                    local d = (pv - want).Magnitude
                    if d < 8 and (not bestD or d < bestD) and (not a.Name or m.Name == a.Name) then
                        best, bestD = pv, d
                    end
                end
            end
            if best then
                local o = a.Off and Vector3.new(a.Off[1], a.Off[2], a.Off[3]) or Vector3.zero
                local v, on = cam:WorldToViewportPoint(best + o)
                if on and v.Z > 0 then return Vector2.new(v.X, v.Y) + off end
            end
        end
    end

    -- 3) точка в мире (постановка юнита и т.п.)
    if a.Pos then
        local v, on = cam:WorldToViewportPoint(Vector3.new(a.Pos[1], a.Pos[2], a.Pos[3]))
        if on and v.Z > 0 then return Vector2.new(v.X, v.Y) + off end
    end

    if a.Rx and a.Ry then return toScreen(a.Rx, a.Ry) end
    return nil
end

-- Самопроверка: куда реально попадает виртуальный курсор.
-- Если ввод смещён относительно координат записи — смещение запоминается и добавляется к кликам.
local function autoCalibrate()
    Replay.cal = Vector2.new(0, 0)
    if not VIM or humanMode() or not pcMode() then return end
    local vp = viewport()
    local pts = {
        Vector2.new(vp.X * 0.5, vp.Y * 0.5),
        Vector2.new(vp.X * 0.3, vp.Y * 0.35),
        Vector2.new(vp.X * 0.7, vp.Y * 0.6),
    }
    local d = {}
    for _, pt in ipairs(pts) do
        pcall(function() VIM:SendMouseMoveEvent(pt.X, pt.Y, game) end)
        task.wait(0.08)
        d[#d + 1] = pt - UIS:GetMouseLocation()
    end
    local function close(a, b) return (a - b).Magnitude <= 2 end
    if close(d[1], d[2]) and close(d[2], d[3]) and d[1].Magnitude >= 1 and d[1].Magnitude <= 80 then
        Replay.cal = d[1]
        notify("Macros", ("Калибровка кликов: %+d, %+d px"):format(d[1].X, d[1].Y), 3)
    end
end

-- Все действия раскладываются в одну временную шкалу (нажатие, удержание, отпускание)
local function buildTimeline(actions, remoteMode)
    local tl, n = {}, 0
    local function push(t, f, a)
        n = n + 1
        tl[n] = { t = t, i = n, f = f, a = a }
    end
    for _, a in ipairs(actions) do
        local k, t = a.Kind, (a.Time or 0)
        if k == "Move" or k == "Camera" then
            push(t, k, a)
        elseif k == "Remote" then
            if remoteMode then push(t, "Remote", a) end
        elseif not remoteMode then
            if k == "Mouse" or k == "Wheel" then
                push(t, k, a)
            elseif k == "Key" then
                push(t, "KeyDown", a)
                push(t + math.max(a.Hold or 0.05, 0.03), "KeyUp", a)
            elseif a.Button then
                push(math.max(t - LEAD, 0), "ClickMove", a)
                push(t, "ClickDown", a)
                push(t + math.max(a.Hold or 0.08, 0.04), "ClickUp", a)
            end
        end
        -- Wave / State / Money / Unit* — журнал, при запуске не исполняется
    end
    table.sort(tl, function(x, y)
        if x.t ~= y.t then return x.t < y.t end
        return x.i < y.i
    end)
    return tl
end

local function keyOf(a)
    local ok, kc = pcall(function() return Enum.KeyCode[a.Key] end)
    return ok and kc or nil
end

local function fireRemote(a)
    if type(a.Remote) ~= "table" or isExcludedRemotePath(a.Remote) then return end
    local remote = resolvePath(a.Remote)
    if not remote then return end
    local args = {}
    local n = a.N or #a.Args
    for i = 1, n do args[i] = deser(a.Args[i]) end
    if a.Method == "InvokeServer" then
        task.spawn(function() pcall(function() remote:InvokeServer(unpack(args, 1, n)) end) end)
    else
        pcall(function() remote:FireServer(unpack(args, 1, n)) end)
    end
end

-- Нажатие кнопки интерфейса событиями (без координат): Down / Up / Click / Activated
local function fireButton(obj)
    if not firesignal then return false end
    local fired = false
    for _, sig in ipairs({ "MouseButton1Down", "MouseButton1Up", "MouseButton1Click", "Activated" }) do
        local ok = pcall(function() firesignal(obj[sig]) end)
        fired = fired or ok
    end
    return fired
end

local function runEntry(e)
    local a, f = e.a, e.f
    if f == "Move" then
        if Replay.noMove then return end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if hrp and a.CFrame then
            local cf = CFrame.new(unpack(a.CFrame))
            -- не телепортируем в пустоту / под карту
            if cf.Position.Y < workspace.FallenPartsDestroyHeight + 30 then return end
            hrp.CFrame = cf
            -- гасим скорость: иначе гравитация копится между кадрами и персонаж улетает/проваливается
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    elseif f == "Camera" then
        local cam = workspace.CurrentCamera
        if cam and a.CFrame then
            if cam.CameraType ~= Enum.CameraType.Scriptable then cam.CameraType = Enum.CameraType.Scriptable end
            cam.CFrame = CFrame.new(unpack(a.CFrame))
            if a.Fov then cam.FieldOfView = a.Fov end
            Replay.camTarget = { cf = cam.CFrame, fov = a.Fov }
        end
    elseif f == "Remote" then
        fireRemote(a)
    elseif f == "Mouse" then
        if pcMode() and not Replay.cross then sendMove(toScreen(a.Rx, a.Ry) + Replay.cal) end
    elseif f == "Wheel" then
        if not Replay.cross then sendWheel(toScreen(a.Rx or 0.5, a.Ry or 0.5) + Replay.cal, a.Dir or 0) end
    elseif f == "KeyDown" then
        local kc = keyOf(a)
        if kc then heldKeys[kc] = true sendKey(kc, true) end
    elseif f == "KeyUp" then
        local kc = keyOf(a)
        if kc then sendKey(kc, false) heldKeys[kc] = nil end
    elseif f == "ClickMove" then
        local pos = resolveClick(a)
        if pos then pos = pos + Replay.cal end
        a._pos = pos
        if pos and pcMode() then sendMove(pos) end
    elseif f == "ClickDown" then
        -- режим Signal: кнопки интерфейса жмём событиями, остальное — как обычно
        if cfg.clickMode == "Signal" and a.Gui and a.Button == 1 then
            local obj = resolveFrom(PlayerGui, a.Gui)
            while obj and obj ~= PlayerGui and not obj:IsA("GuiButton") do obj = obj.Parent end
            if obj and obj ~= PlayerGui and isShown(obj) and fireButton(obj) then
                marker(guiPoint(obj, 0.5, 0.5), Color3.fromRGB(255, 200, 0))
                return
            end
        end
        local pos = a._pos
        if not pos then
            pos = resolveClick(a)
            if pos then pos = pos + Replay.cal end
        end
        if pos then a._pos = pos pressDown(a, pos) end
    elseif f == "ClickUp" then
        pressUp(a)
    end
end

function Replay.start(name)
    if Replay.playing then Replay.stop(true) end
    if Recorder.active then notify("Macros", "Идёт запись", 3) return end
    local macro = loadMacro(name)
    if not macro or type(macro.Actions) ~= "table" or #macro.Actions == 0 then
        notify("Macros", "Макрос пуст или в старом формате — запиши заново", 4) return
    end

    local remoteMode = (cfg.clickMode == "Remote")
    if remoteMode then
        local has = false
        for _, a in ipairs(macro.Actions) do if a.Kind == "Remote" then has = true break end end
        if not has then
            notify("Macros", "В макросе нет Remote-действий — запускаю кликами", 4)
            remoteMode = false
        end
    end
    if not remoteMode and not VIM and not humanMode() then
        notify("Macros", "Нет способа ввода (VirtualInputManager)", 4) return
    end

    local vp = viewport()
    local mv = macro.Viewport
    Replay.sameView = (mv and math.abs((mv.X or 0) - vp.X) <= 2 and math.abs((mv.Y or 0) - vp.Y) <= 2) and true or false
    Replay.cross = (macro.Device ~= nil and macro.Device ~= (pcMode() and "PC" or "Mobile"))
    Replay.cal = Vector2.new(0, 0)

    local tl = buildTimeline(macro.Actions, remoteMode)
    if #tl == 0 then notify("Macros", "В макросе нет исполняемых действий", 3) return end

    -- движение отключаем, если макрос записан на другой карте (иначе персонаж окажется за картой / упадёт)
    local mdata = ReplicatedStorage:FindFirstChild("MatchData")
    local mapV = mdata and mdata:FindFirstChild("MapId")
    local curMap = mapV and mapV.Value
    Replay.noMove = (not IN_GAME) or (macro.Map ~= nil and curMap ~= nil and macro.Map ~= curMap)
    if Replay.noMove then
        notify("Macros", ("Движение отключено: карта макроса «%s», сейчас «%s»"):format(tostring(macro.Map), tostring(curMap)), 5)
    end
    local ch0 = LocalPlayer.Character
    local hrp0 = ch0 and ch0:FindFirstChild("HumanoidRootPart")
    Replay.startCF = hrp0 and hrp0.CFrame or nil

    hideRayfield()
    showOverlay("PLAY")
    Replay.playing = true
    Replay.token = Replay.token + 1
    local myToken = Replay.token
    local cam = workspace.CurrentCamera
    prevCamType = cam and cam.CameraType
    prevFov = cam and cam.FieldOfView
    notify("Macros", ("▶ «%s» — %d действий, %.0f сек (%s)"):format(name, #macro.Actions, tl[#tl].t, remoteMode and "Remote" or "клики"), 3)

    task.spawn(function()
        if not remoteMode then autoCalibrate() end
        if not Replay.playing or Replay.token ~= myToken or not State.Alive then return end

        -- камера держится принудительно (игровой скрипт камеры не сможет её сдвинуть)
        pcall(function() RunService:UnbindFromRenderStep("BHL_Cam") end)
        Replay.camTarget = nil
        RunService:BindToRenderStep("BHL_Cam", Enum.RenderPriority.Camera.Value + 1, function()
            local t, c = Replay.camTarget, workspace.CurrentCamera
            if t and c and Replay.playing then
                c.CameraType = Enum.CameraType.Scriptable
                c.CFrame = t.cf
                if t.fov then c.FieldOfView = t.fov end
            end
        end)

        local i, lastStatus = 1, 0
        local startClock = os.clock()
        Replay.conn = RunService.Heartbeat:Connect(function()
            if not Replay.playing or Replay.token ~= myToken then return end
            local now = os.clock() - startClock
            local e = tl[i]
            while e and e.t <= now do
                local ok, err = pcall(runEntry, e)
                if not ok then warn("[BHL] action error:", err) end
                i = i + 1
                e = tl[i]
            end
            if not e then
                Replay.stop(true)
                notify("Macros", "✔ Готово", 3)
                setStatus("Готово: " .. name)
                return
            end
            if os.clock() - lastStatus > 0.5 then
                lastStatus = os.clock()
                setStatus(("▶ %d/%d | %.0f с | волна %d"):format(i - 1, #tl, now, curWave()))
            end
        end)
    end)
end

---------------------------------------------------------------------
-- Ввод: горячие клавиши и запись
---------------------------------------------------------------------
track(UIS.InputBegan:Connect(function(input, gp)
    if pcMode() and input.UserInputType == Enum.UserInputType.Keyboard and not UIS:GetFocusedTextBox() then
        local kn = input.KeyCode.Name
        if kn == "F8" then
            if Recorder.active then Recorder.stop(false) else task.spawn(Recorder.start) end
            return
        elseif kn == "F5" then
            if Replay.playing then Replay.stop() else Replay.start(pcfg.selectedMacro) end
            return
        end
    end
    onInput(input, true, gp)
end))
track(UIS.InputEnded:Connect(function(input, gp) onInput(input, false, gp) end))
track(UIS.InputChanged:Connect(function(input)
    if not Recorder.active then return end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseWheel then
        local p = inputToPos(input)
        addAction({ Kind = "Wheel", Dir = input.Position.Z > 0 and 1 or -1, Rx = p.rx, Ry = p.ry })
    elseif ut == Enum.UserInputType.MouseMovement then
        -- путь курсора: не чаще 50 раз/сек и сдвиг от 2 px
        local t = nowSec()
        if t - Recorder.lastMouseT < 0.02 then return end
        local p = inputToPos(input)
        if math.abs(p.x - Recorder.lastMouseX) + math.abs(p.y - Recorder.lastMouseY) < 2 then return end
        if overUI(p.x, p.y) then return end
        Recorder.lastMouseT, Recorder.lastMouseX, Recorder.lastMouseY = t, p.x, p.y
        addAction({ Kind = "Mouse", Rx = p.rx, Ry = p.ry, X = p.x, Y = p.y }, true)
    end
end))

---------------------------------------------------------------------
-- Anti AFK
---------------------------------------------------------------------
track(LocalPlayer.Idled:Connect(function()
    if not cfg.antiAfk then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end))

---------------------------------------------------------------------
-- Auto Execute
---------------------------------------------------------------------
local queueFn = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
local queued = false

local function buildQueueSource()
    local loader
    if SELF_URL ~= "" then
        loader = ("loadstring(game:HttpGet(%q))()"):format(SELF_URL)
    elseif FS_OK and isfile(MAIN_FILE) then
        loader = ("loadstring(readfile(%q))()"):format(MAIN_FILE)
    else
        return nil
    end
    return ([[
if not game:IsLoaded() then game.Loaded:Wait() end
local okc, c = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile(%q)) end)
if okc and type(c) == "table" and c.autoExecute then
    task.wait(1)
    %s
end
]]):format(SETTINGS_FILE, loader)
end

local function queueSelf(showNotify)
    if queued then return true end
    if not queueFn then
        if showNotify then notify("Auto Execute", "Нет queue_on_teleport", 4) end
        return false
    end
    local src = buildQueueSource()
    if not src then
        if showNotify then notify("Auto Execute", "Укажи SELF_URL или сохрани скрипт как " .. MAIN_FILE, 6) end
        return false
    end
    queued = true
    pcall(queueFn, src)
    if showNotify then notify("Auto Execute", "Запустится после телепорта", 3) end
    return true
end

track(LocalPlayer.OnTeleport:Connect(function()
    if Recorder.active then Recorder.stop(false, true) end -- запись не теряется при телепорте
    if cfg.autoExecute then queueSelf(false) end
end))
if cfg.autoExecute then task.defer(queueSelf, false) end

---------------------------------------------------------------------
-- AutoPlay every match: скрипт загрузился в матче -> через 5 сек запуск макроса
-- (стартует сразу при загрузке, не ждёт интерфейс)
---------------------------------------------------------------------
if IN_GAME and pcfg.autoPlay and pcfg.selectedMacro ~= "" then
    task.spawn(function()
        task.wait(5)
        if State.Alive and not Replay.playing and not Recorder.active then
            Replay.start(pcfg.selectedMacro)
        end
    end)
end

---------------------------------------------------------------------
-- Интерфейс Rayfield (создаётся последним, в отдельном потоке)
---------------------------------------------------------------------
function State.Cleanup()
    State.Alive = false
    Recorder.active = false
    pcall(function() Replay.stop(true) end)
    for _, c in ipairs(State.Conns) do pcall(function() c:Disconnect() end) end
    pcall(function() if Rayfield then Rayfield:Destroy() end end)
end

task.spawn(function()
    local urls = {
        "https://sirius.menu/rayfield",
        "https://raw.githubusercontent.com/SiriusSoftwareLtd/Rayfield/main/source.lua",
    }
    for _, url in ipairs(urls) do
        local ok, lib = pcall(function() return loadstring(game:HttpGet(url))() end)
        if ok and lib then Rayfield = lib break end
    end
    if not Rayfield or not State.Alive then
        warn("[BlackHoleHub_LTTD] Rayfield не загрузился (скрипт работает по F8 / F5)")
        return
    end

    -- уменьшаем окно как только оно появится
    task.spawn(function()
        for _ = 1, 100 do
            local done = false
            pcall(function()
                local root = (gethui and gethui()) or game:GetService("CoreGui")
                local g = root:FindFirstChild("Rayfield")
                local main = g and g:FindFirstChild("Main")
                if main then
                    if not main:FindFirstChild("BHL_Scale") then
                        local sc = Instance.new("UIScale")
                        sc.Name = "BHL_Scale"
                        sc.Scale = pcMode() and 0.78 or 0.6
                        sc.Parent = main
                    end
                    done = true
                end
            end)
            if done then break end
            task.wait(0.05)
        end
    end)

    local Window = Rayfield:CreateWindow({
        Name = "BlackHoleHub_LTTD by ART1XL1S",
        LoadingTitle = "BlackHoleHub_LTTD",
        LoadingSubtitle = "by ART1XL1S",
        ConfigurationSaving = { Enabled = false },
        Discord = { Enabled = false },
        KeySystem = false,
        DisableRayfieldPrompts = true,
        DisableBuildWarnings = true,
    })
    if not State.Alive then return end

    local function optName(o)
        if type(o) == "table" then return o.Title or o.Name or o[1] end
        return o
    end

    local MacrosTab   = Window:CreateTab("Macros", "video")
    local SettingsTab = Window:CreateTab("Settings", "settings")

    ---------------------------------------------- Macros
    local newMacroName = ""
    local MacroDropdown
    local statusLabel

    setStatus = function(text)
        if statusLabel then pcall(function() statusLabel:Set(tostring(text)) end) end
    end

    local function refreshMacros(selectName)
        local list = listMacros()
        local values = #list > 0 and list or { NO_MACRO }
        if selectName then pcfg.selectedMacro = selectName end
        if not table.find(values, pcfg.selectedMacro) then
            pcfg.selectedMacro = (values[1] ~= NO_MACRO) and values[1] or ""
        end
        if MacroDropdown then
            pcall(function() MacroDropdown:Refresh(values) end)
            pcall(function() MacroDropdown:Set({ pcfg.selectedMacro ~= "" and pcfg.selectedMacro or NO_MACRO }) end)
        end
        saveAll()
    end

    MacrosTab:CreateInput({
        Name = "Macros Name", PlaceholderText = "Название макроса",
        RemoveTextAfterFocusLost = false,
        Callback = function(txt) newMacroName = txt end,
    })
    MacrosTab:CreateButton({
        Name = "Create",
        Callback = function()
            local n = createMacro(newMacroName)
            if n then refreshMacros(n) end
        end,
    })

    do
        local initial = listMacros()
        local values = #initial > 0 and initial or { NO_MACRO }
        if not table.find(values, pcfg.selectedMacro) then
            pcfg.selectedMacro = (values[1] ~= NO_MACRO) and values[1] or ""
        end
        MacroDropdown = MacrosTab:CreateDropdown({
            Name = "Select", Options = values,
            CurrentOption = { pcfg.selectedMacro ~= "" and pcfg.selectedMacro or NO_MACRO },
            MultipleOptions = false,
            Callback = function(o)
                o = optName(o)
                if o and o ~= NO_MACRO then pcfg.selectedMacro = o saveAll() end
            end,
        })
    end

    -- ПК: кнопки меню отключены (только F8 / F5), чтобы клик не включал запись. Телефон: кнопки.
    local function buttonsAllowed()
        if pcMode() then
            notify("Macros", "ПК: F8 — запись, F5 — запуск/стоп", 3)
            return false
        end
        return true
    end

    MacrosTab:CreateButton({
        Name = "Record",
        Callback = function()
            if not buttonsAllowed() then return end
            if Recorder.active then Recorder.stop(false) else task.spawn(Recorder.start) end
        end,
    })
    MacrosTab:CreateButton({
        Name = "Play",
        Callback = function()
            if not buttonsAllowed() then return end
            if Recorder.active then notify("Macros", "Идёт запись", 3) return end
            if Replay.playing then Replay.stop() else Replay.start(pcfg.selectedMacro) end
        end,
    })
    MacrosTab:CreateDropdown({
        Name = "Click Mode (Roblox / Signal / Human / Remote)",
        Options = { "Roblox", "Signal", "Human", "Remote" }, CurrentOption = { cfg.clickMode },
        MultipleOptions = false,
        Callback = function(o)
            local m = optName(o)
            if m == "Signal" and not firesignal then
                cfg.clickMode = "Roblox"
                notify("Click", "Signal недоступен (нет firesignal) — Roblox", 4)
            elseif m == "Human" and not (HUMAN_OK and pcMode()) then
                cfg.clickMode = "Roblox"
                notify("Click", "Human недоступен (нужен ПК и mousemoveabs) — Roblox", 4)
            else
                cfg.clickMode = m
                if m == "Human" then notify("Click", "Human: Roblox в полноэкранном режиме (F11)", 4) end
                if m == "Signal" then notify("Click", "Signal: кнопки интерфейса нажимаются событиями, без координат", 4) end
                if m == "Remote" then notify("Click", "Remote: повтор вызовов сервера (макрос должен быть записан с Record Remotes)", 5) end
            end
            saveAll()
        end,
    })
    MacrosTab:CreateToggle({
        Name = "Auto Execute", CurrentValue = cfg.autoExecute,
        Callback = function(v)
            cfg.autoExecute = v
            saveAll()
            if v then task.delay(0.6, function() queueSelf(true) end) end
        end,
    })
    MacrosTab:CreateToggle({
        Name = "AutoPlay every match", CurrentValue = pcfg.autoPlay,
        Callback = function(v) pcfg.autoPlay = v saveAll() end,
    })
    statusLabel = MacrosTab:CreateLabel(pcMode() and "ПК: F8 запись | F5 запуск/стоп" or "Телефон: Record / Play")

    ---------------------------------------------- Settings
    SettingsTab:CreateToggle({
        Name = "Anti AFK", CurrentValue = cfg.antiAfk,
        Callback = function(v) cfg.antiAfk = v saveAll() end,
    })
    SettingsTab:CreateToggle({
        Name = "Record Remotes (вызовы сервера)", CurrentValue = cfg.recordRemote,
        Callback = function(v) cfg.recordRemote = v saveAll() end,
    })
    SettingsTab:CreateToggle({
        Name = "Click markers (точки кликов)", CurrentValue = cfg.showMarkers,
        Callback = function(v) cfg.showMarkers = v saveAll() end,
    })
    SettingsTab:CreateSlider({
        Name = "Калибровка Y кликов (px)", Range = { -60, 60 }, Increment = 1, Suffix = " px",
        CurrentValue = math.clamp(cfg.clickOffsetY or 0, -60, 60),
        Callback = function(v) cfg.clickOffsetY = math.floor(v) saveAll() end,
    })

    refreshMacros()
    if Replay.playing or Recorder.active then task.defer(hideRayfield) end
    notify("BlackHoleHub_LTTD", "by ART1XL1S — загружено", 2)
end)
