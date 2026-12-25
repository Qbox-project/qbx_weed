---@type WeedSharedConfig
local sharedConfig = require 'config.shared'
---@type WeedClientConfig
local config = require 'config.client'
---@type WeedPlant[]
local plants = {}
---@type table<integer, { prop: integer, model: integer, grounded: boolean }>
local plantProps = {}
---@type table<integer, true>
local removedPlants = {}
local currentProperty = exports.qbx_core:GetPlayerData()?.metadata?.currentPropertyId
local refreshId = 0
local closestTarget = 0
---@type table<number, vector3>?
local pendingPlantCoords
local maxOutsidePlants = 100 -- The server refuses larger requests

currentProperty = currentProperty and tostring(currentProperty) or nil

---@param plantId integer
local function deletePlantProp(plantId)
    DeleteObject(plantProps[plantId].prop)
    plantProps[plantId] = nil
end

local function clearPlants()
    refreshId += 1
    plants = {}
    for plantId in pairs(plantProps) do
        deletePlantProp(plantId)
    end
end

---@param prop integer
---@return boolean isFinal false while the ground around the plant is not loaded
local function placeOnGround(prop)
    local isFinal = HasCollisionLoadedAroundEntity(prop)
    PlaceObjectOnGroundProperly(prop)
    FreezeEntityPosition(prop, true)
    return isFinal
end

---@param newPlants WeedPlant[]
---@param request integer
local function showPlants(newPlants, request)
    for i = #newPlants, 1, -1 do
        if removedPlants[newPlants[i].id] then table.remove(newPlants, i) end
    end

    local shown = {}
    for i = 1, #newPlants do
        shown[newPlants[i].id] = true
    end

    for plantId in pairs(plantProps) do
        if not shown[plantId] then
            deletePlantProp(plantId)
        end
    end

    plants = newPlants

    for i = 1, #newPlants do
        local plant = newPlants[i]
        local current = plantProps[plant.id]
        local model = joaat(sharedConfig.plants[plant.sort].stages[plant.stage])

        if not current or current.model ~= model or not DoesEntityExist(current.prop) then
            local loaded = pcall(lib.requestModel, model, 5000)
            if request ~= refreshId then return end

            if (loaded or not current) and not removedPlants[plant.id] then
                if current then deletePlantProp(plant.id) end

                local prop = CreateObject(model, plant.coords.x, plant.coords.y, plant.coords.z, false, false, false)
                SetModelAsNoLongerNeeded(model)
                if prop ~= 0 then
                    plantProps[plant.id] = { prop = prop, model = model, grounded = placeOnGround(prop) }
                end

                Wait(0)
                if request ~= refreshId then return end
            end
        elseif not current.grounded then
            SetEntityCoords(current.prop, plant.coords.x, plant.coords.y, plant.coords.z, false, false, false, false)
            current.grounded = placeOnGround(current.prop)
        end
    end
end

---@param property string
local function refreshPropertyPlants(property)
    if not property or currentProperty ~= property then return end

    refreshId += 1
    local request = refreshId
    local newPlants = lib.callback.await('qbx_weed:server:getPropertyPlants', false, property)
    if request ~= refreshId then return end

    showPlants(newPlants, request)
end

local function updatePlantStats()
    local tbl = plants
    local sleep = 1000
    for i = 1, #tbl do
        local plant = tbl[i]
        local gender = plant.gender == 'female' and 'F' or 'M'
        local plyDistance = #(GetEntityCoords(cache.ped) - plant.coords)
        if plyDistance < 0.8 then
            closestTarget = i
            if plant.health > 0 then
                sleep = 0
                if plant.stage ~= #sharedConfig.plants[plant.sort].stages then
                    local label = ('%s%s~w~ [%s] | %s ~b~%s~w~ | %s ~b~%s~w~'):format(locale('text.sort'), sharedConfig.plants[plant.sort].label, gender, locale('text.nutrition'), plant.food, locale('text.health'), plant.health)
                    qbx.drawText3d({text = label, coords = plant.coords})
                else
                    local label = ('%s ~g~%s~w~ [%s] | %s ~b~%s~w~ | %s ~b~%s~w~'):format(locale('text.sort'), sharedConfig.plants[plant.sort].label, gender, locale('text.nutrition'), plant.food, locale('text.health'), plant.health)
                    qbx.drawText3d({text = locale('text.harvest_plant'), coords = vec3(plant.coords.x, plant.coords.y, plant.coords.z + 0.2)})
                    qbx.drawText3d({text = label, coords = plant.coords})
                    if IsControlJustPressed(0, 38) then
                        if lib.progressCircle({
                            duration = 8000,
                            position = 'bottom',
                            label = locale('text.harvesting_plant'),
                            useWhileDead = false,
                            canCancel = true,
                            disable = {
                                move = true,
                                car = true,
                                mouse = false,
                                combat = true,
                            },
                            anim = {
                                dict = 'amb@world_human_gardener_plant@male@base',
                                clip = 'base',
                            },
                        })
                        then
                            TriggerServerEvent('qbx_weed:server:harvestPlant', currentProperty, plant.id)
                        else
                            exports.qbx_core:Notify(locale('error.process_canceled'), 'error')
                        end

                        ClearPedTasks(cache.ped)
                    end
                end
            elseif plant.health == 0 then
                sleep = 0
                qbx.drawText3d({text = locale('error.plant_has_died'), coords = plant.coords})
                if IsControlJustPressed(0, 38) then
                    if lib.progressCircle({
                            duration = 8000,
                            position = 'bottom',
                            label = locale('text.removing_the_plant'),
                            useWhileDead = false,
                            canCancel = true,
                            disable = {
                                move = true,
                                car = true,
                                mouse = false,
                                combat = true,
                            },
                            anim = {
                                dict = 'amb@world_human_gardener_plant@male@base',
                                clip = 'base',
                            },
                        })
                    then
                        TriggerServerEvent('qbx_weed:server:removeDeadPlant', currentProperty, plant.id)
                    else
                        exports.qbx_core:Notify(locale('error.process_canceled'), 'error')
                    end

                    ClearPedTasks(cache.ped)
                end
            end
        end
    end

    return sleep
end

local function placePlant(type, item)
    local plyCoords = GetOffsetFromEntityInWorldCoords(cache.ped, 0, 0.75, 0)
    local closestPlant = 0
    for i = 1, #sharedConfig.stageProps do
        if closestPlant == 0 then
            closestPlant = GetClosestObjectOfType(plyCoords.x, plyCoords.y, plyCoords.z, 0.8, joaat(sharedConfig.stageProps[i]), false, false, false)
        end
    end

    if closestPlant ~= 0 then
        return exports.qbx_core:Notify(locale('error.cant_place_here'), 'error')
    end

    if lib.progressCircle({
        duration = 8000,
        position = 'bottom',
        label = locale('text.planting'),
        useWhileDead = false,
        canCancel = true,
        disable = {
            move = true,
            car = true,
            mouse = false,
            combat = true,
        },
        anim = {
            dict = 'amb@world_human_gardener_plant@male@base',
            clip = 'base',
        },
    })
    then
        TriggerServerEvent('qbx_weed:server:placePlant', plyCoords, type, currentProperty, item.slot, item.name)
    else
        exports.qbx_core:Notify(locale('error.process_canceled'), 'error')
    end

    ClearPedTasks(cache.ped)
end

exports('placePlant', placePlant)
RegisterNetEvent('qbx_weed:client:placePlant', placePlant)

local function foodPlant()
    local data = plants[closestTarget]
    if not data then
        return exports.qbx_core:Notify(locale('error.not_safe_here'), 'error')
    end

    local plyDistance = #(GetEntityCoords(cache.ped) - data.coords)
    if plyDistance >= 1.0 then
        return exports.qbx_core:Notify(locale('error.cant_place_here'), 'error')
    end

    if data.food == 100 then
        return exports.qbx_core:Notify(locale('error.not_need_nutrition'), 'error')
    end

    if lib.progressCircle({
            duration = math.random(4000, 8000),
            position = 'bottom',
            label = locale('text.feeding_plant'),
            useWhileDead = false,
            canCancel = true,
            disable = {
                move = true,
                car = true,
                mouse = false,
                combat = true,
            },
            anim = {
                dict = 'timetable@gardener@filling_can',
                clip = 'gar_ig_5_filling_can',
            },
        })
    then
        TriggerServerEvent('qbx_weed:server:foodPlant', currentProperty, data.id)
    else
        exports.qbx_core:Notify(locale('error.process_canceled'), 'error')
    end

    ClearPedTasks(cache.ped)
end

exports('foodPlant', foodPlant)
RegisterNetEvent('qbx_weed:client:foodPlant', foodPlant)

RegisterNetEvent('qbx_core:client:onSetMetaData', function(meta, _, value)
    if meta ~= 'currentPropertyId' then return end

    currentProperty = value and tostring(value) or nil
    clearPlants()

    if not currentProperty then return end

    local property = currentProperty
    Wait(1000)
    refreshPropertyPlants(property)
end)

RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    currentProperty = nil
    clearPlants()
end)

RegisterNetEvent('qbx_weed:client:refreshPropertyPlants', refreshPropertyPlants)

-- Outside plants are updated by the next refreshOutsidePlants
RegisterNetEvent('qbx_weed:client:refreshPlantStats', function()
    refreshPropertyPlants(currentProperty)
end)

---@param plantId integer
RegisterNetEvent('qbx_weed:client:outsidePlantRemoved', function(plantId)
    removedPlants[plantId] = true
    if plantProps[plantId] then deletePlantProp(plantId) end

    local remaining = {}
    for i = 1, #plants do
        if plants[i].id ~= plantId then remaining[#remaining + 1] = plants[i] end
    end
    plants = remaining
end)

---@param plantCoords table<number, vector3>
RegisterNetEvent('qbx_weed:client:refreshOutsidePlants', function(plantCoords)
    if source == '' or GetInvokingResource() then return end
    if currentProperty then return end

    local isWaiting = pendingPlantCoords ~= nil
    pendingPlantCoords = plantCoords
    if isWaiting then return end

    Wait(1000) -- The player may still be teleporting out of a property
    plantCoords, pendingPlantCoords = pendingPlantCoords, nil
    if currentProperty then return end

    refreshId += 1
    local request = refreshId

    local closePlants = {}
    local distances = {}
    local playerCoords = GetEntityCoords(cache.ped)
    for k, v in pairs(plantCoords) do
        distances[k] = #(playerCoords - v)
        if distances[k] < config.outsidePlantsDistance then
            closePlants[#closePlants + 1] = k
        end
    end

    if #closePlants > maxOutsidePlants then
        table.sort(closePlants, function(a, b) return distances[a] < distances[b] end)
        closePlants = table.move(closePlants, 1, maxOutsidePlants, 1, {})
    end

    local newPlants = lib.callback.await('qbx_weed:server:getOutsidePlants', false, closePlants)
    if request ~= refreshId then return end

    showPlants(newPlants, request)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end

    clearPlants()
end)

CreateThread(function()
    while true do
        Wait(updatePlantStats())
    end
end)
