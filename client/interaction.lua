TwLib = TwLib or {}
local Interaction = { shown = false }
TwLib.Interaction = Interaction

local lastSig

local function stripTokens(text)
    if type(text) ~= 'string' then return text end
    text = text:gsub('~[%w_]+~[^~]+~[%w_]+~', '')
    text = text:gsub('~[^~]+~', '')
    return (text:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function toCards(textOrCards)
    if type(textOrCards) == 'table' then
        local out = {}
        for i, card in ipairs(textOrCards) do
            out[i] = { key = card.key, text = stripTokens(card.text) }
        end
        return out
    end
    local text = tostring(textOrCards)
    local key, rest = text:match('^%[(%w+)%]%s*(.+)$')
    if key then return { { key = key, text = stripTokens(rest) } } end
    return { { key = 'E', text = stripTokens(text) } }
end

local function sig(cards, position, color)
    local parts = { position, color or '' }
    for _, card in ipairs(cards) do
        parts[#parts + 1] = (card.key or '?') .. ':' .. (card.text or '')
    end
    return table.concat(parts, '|')
end

local style = 'card'
local function readStyle(rows)
    style = 'native'
    for _, row in ipairs(rows or {}) do
        if row.path[1] == 'promptStyle' and #row.path == 1 then style = row.value end
    end
    if style == 'native' then style = TwLib.Detect.get('framework') == 'whip' and 'whip' or 'card' end
end
readStyle(GlobalState['twlib:manual'])
AddStateBagChangeHandler('twlib:manual', 'global', function(_, _, value)
    Interaction.Hide()
    readStyle(value)
end)

local world = {}
Interaction.world = world
local drawing, utils = false, nil

local function module(name)
    local path = name:gsub('^@tw%-lib%.', ''):gsub('%.', '/') .. '.lua'
    local env = setmetatable({ require = module }, { __index = _G })
    return assert(load(LoadResourceFile('tw-lib', path), '@@tw-lib/' .. path, 't', env))()
end

local function drawLoop()
    utils = utils or module('@tw-lib.interact.client.utils')
    while world.cards do
        local now = GetGameTimer()
        if IsControlJustPressed(0, 38) then world.pop = now end
        local at = world.coords and vector3(world.coords.x, world.coords.y, world.coords.z)
            or GetOffsetFromEntityInWorldCoords(PlayerPedId(), 0.0, 0.6, 0.3)
        local cam = GetFinalRenderedCamCoord()
        local toCam = cam - at
        local dist = #toCam
        if dist > 0.5 then at = at + toCam / dist * 0.3 end
        utils.drawWorldPrompt(at, world.cards, math.min(1.0, (now - world.at) / 150), now - world.pop)
        Wait(0)
    end
    drawing = false
end

local whip = {}

local function whipClear()
    if whip.id then exports.whip_core:RemoveAction(whip.id) end
    if whip.text then exports.whip_core:HideText() end
    whip.id, whip.text, whip.at = nil, nil, nil
end

local function showWhip(cards, coords, current)
    local ped, parts, labels = PlayerPedId(), {}, {}
    local at = coords and vector3(coords.x, coords.y, coords.z)
    local me = at and GetEntityCoords(ped)
    local onlyE = at ~= nil and not IsPedInAnyVehicle(ped, false) and (me.x - at.x) ^ 2 + (me.y - at.y) ^ 2 + (me.z - at.z) ^ 2 <= 9.0
    for i, card in ipairs(cards) do
        if card.key ~= 'E' then onlyE = false end
        parts[i], labels[i] = '[' .. tostring(card.key) .. '] ' .. tostring(card.text), card.text
    end
    if Interaction.shown and lastSig == current and ((whip.text and not onlyE) or (onlyE and whip.at and (whip.at.x - at.x) ^ 2 + (whip.at.y - at.y) ^ 2 + (whip.at.z - at.z) ^ 2 < 0.25)) then return end
    if whip.text and onlyE then exports.whip_core:HideText() end
    if whip.id then exports.whip_core:RemoveAction(whip.id) end
    whip.id, whip.text, whip.at = nil, nil, nil
    Interaction.shown, lastSig = true, current
    if onlyE then
        whip.at = at
        whip.id = exports.whip_core:AddAction({ id = 'tw-lib:prompt', at = { coords = at }, label = table.concat(labels, ' / '),
            reach = 3.0, onSelect = function() end })
        return
    end
    whip.text = table.concat(parts, '  |  ')
    exports.whip_core:ShowText(whip.text)
end

function Interaction.Show(textOrCards, position, color, coords)
    position = position or 'right-center'
    local cards = toCards(textOrCards)
    local current = sig(cards, position, color)
    if style == 'whip' then return showWhip(cards, coords, current) end
    if style == 'world' then
        world.coords = coords
        if Interaction.shown and lastSig == current then return end
        if not world.cards then world.at, world.pop = GetGameTimer(), -1e9 end
        world.cards, Interaction.shown, lastSig = cards, true, current
        if not drawing then
            drawing = true
            CreateThread(drawLoop)
        end
        return
    end
    if Interaction.shown and lastSig == current then return end
    Interaction.shown, lastSig = true, current
    SendNuiMessage(json.encode({ action = 'twlib:show', cards = cards, position = position, color = color }))
end

function Interaction.Hide()
    if not Interaction.shown then return end
    Interaction.shown, lastSig = false, nil
    if whip.id or whip.text then return whipClear() end
    if world.cards then
        world.cards, world.coords = nil, nil
        return
    end
    SendNuiMessage(json.encode({ action = 'twlib:hide' }))
end

local shownBy
local colorByResource = {}

exports('SetPromptColor', function(color)
    local resource = GetInvokingResource()
    if resource then colorByResource[resource] = color end
end)

exports('ShowDrawText', function(textOrCards, position, color, coords)
    local resource = GetInvokingResource()
    shownBy = resource or shownBy
    Interaction.Show(textOrCards, position, color or colorByResource[resource or ''], coords)
end)
exports('HideDrawText', function() Interaction.Hide() end)

AddEventHandler('onClientResourceStop', function(resource)
    colorByResource[resource] = nil
    if resource ~= shownBy then return end
    shownBy = nil
    Interaction.Hide()
end)
