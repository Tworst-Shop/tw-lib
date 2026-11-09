local interactions = require '@tw-lib.interact.client.interactions'
local utils = require '@tw-lib.interact.client.utils'
local settings = require '@tw-lib.interact.shared.settings'
local CURRENT_SELECTION = 1
local CURRENT_OPTION = 0

local Wait = Wait
local IsControlJustPressed = IsControlJustPressed
local IsNuiFocused = IsNuiFocused
local IsPedDeadOrDying = IsPedDeadOrDying
local IsPedCuffed = IsPedCuffed

local visibleOptions = {}

local function getVisibleOptions(interaction)
    table.wipe(visibleOptions)
    local amount = 0
    local options = interaction.options
    for i = 1, #options do
        local option = options[i]
        local ok = true
        if option.canInteract then
            local s, r = pcall(option.canInteract, interaction.entity, interaction.coords, option.args)
            ok = s and r
        end
        if ok then
            amount += 1
            visibleOptions[amount] = option
        end
    end
    return amount
end

local function triggerOption(interaction, option)
    if option.action then
        pcall(function() option.action(interaction.entity, interaction.coords, option.args) end)
    elseif option.serverEvent then
        TriggerServerEvent(option.serverEvent, option.args)
    elseif option.event then
        TriggerEvent(option.event, option)
    end
end

local nearby = {}
local screenCoords, screenCount = {}, 0
local hoverRadius = settings.Prompt.hoverRadius
local GetAspectRatio = GetAspectRatio
local GetGameTimer = GetGameTimer
local math_sqrt = math.sqrt
local VIS_MS = 150   -- noktalarin canInteract sonucu bu kadar tutulur; aktif prompt her kare tazelenir

local function CreateInteractions()
    local aspect, now = GetAspectRatio(false), GetGameTimer()
    local active, activeCoords, activeIndex
    local bestDist = hoverRadius
    screenCount = 0

    for i = 1, #nearby do
        local interaction = nearby[i]
        local coords = interaction.coords or utils.getCoordsFromInteract(interaction)
        local onScreen, sx, sy = GetScreenCoordFromWorldCoord(coords.x, coords.y, coords.z)

        if onScreen then
            -- her kare her secenegin canInteract'i (12+ secenekli standda) donguyu 0.18 ms'e cikariyordu (profiler 2026-11-08)
            local amount = interaction._visAt and now < interaction._visAt and interaction._visN
            if not amount then
                amount = getVisibleOptions(interaction)
                interaction._visN, interaction._visAt = amount, now + VIS_MS
            end

            if amount > 0 then
                screenCount += 1
                screenCoords[screenCount] = coords

                if interaction.curDist <= interaction.interactDst then
                    local dx, dy = (sx - 0.5) * aspect, sy - 0.5
                    local dist = math_sqrt(dx * dx + dy * dy)
                    if dist < bestDist then
                        bestDist = dist
                        active, activeCoords, activeIndex = interaction, coords, screenCount
                    end
                end
            end
        end
    end

    if screenCount == 0 then
        CURRENT_OPTION = 0
        return
    end

    for i = 1, screenCount do
        if i ~= activeIndex then
            utils.drawDot(screenCoords[i], aspect)
        end
    end

    if settings.Prompt.crosshair then
        utils.drawCrosshair()
    end

    if not active then
        CURRENT_OPTION = 0
        return
    end

    local activeAmount = getVisibleOptions(active)
    active._visN, active._visAt = activeAmount, now + VIS_MS
    if activeAmount == 0 then
        CURRENT_OPTION = 0
        return
    end

    local key = active.id or active.entity
    if key ~= CURRENT_OPTION then
        CURRENT_OPTION = key
        CURRENT_SELECTION = 1
    end

    if CURRENT_SELECTION > activeAmount then
        CURRENT_SELECTION = activeAmount
    end

    if CURRENT_SELECTION > 1 and (IsControlJustPressed(0, 172) or IsControlJustPressed(0, 15)) then
        CURRENT_SELECTION -= 1
    elseif CURRENT_SELECTION < activeAmount and (IsControlJustPressed(0, 173) or IsControlJustPressed(0, 14)) then
        CURRENT_SELECTION += 1
    end

    utils.drawPrompt(activeCoords, visibleOptions, CURRENT_SELECTION)

    if IsControlJustPressed(0, 38) then
        triggerOption(active, visibleOptions[CURRENT_SELECTION])
    end
end

local function isDisabled()
    if LocalPlayer.state.interactionsDisabled then
        return true
    end

    if settings.Disable.onDeath and (IsPedDeadOrDying(cache.ped) or LocalPlayer.state.isDead) then
        return true
    end

    if settings.Disable.onNuiFocus and IsNuiFocused() then
        return true
    end

    if settings.Disable.onVehicle and cache.vehicle then
        return true
    end

    if settings.Disable.onHandCuff and IsPedCuffed(cache.ped) then
        return true
    end

    return false
end

CreateThread(function ()
    lib.requestStreamedTextureDict('twlib_interact')
    while true do
        local wait = 500
        if next(nearby) and not isDisabled() then
            wait = 0
            CreateInteractions()
        end
        Wait(wait)
    end
end)

CreateThread(function()
    while true do
        nearby = interactions.getNearbyInteractions()
        utils.warm(nearby)
        Wait(500)
    end
end)
