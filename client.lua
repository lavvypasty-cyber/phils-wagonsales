local RSGCore = exports['rsg-core']:GetCoreObject()

local myWagon = nil
local myWagonNetId = nil
local myHorses = {}
local wagonBlip = nil
local currentTargetWagon = nil
local uiOpen = false
local uiMode = nil -- 'owner' | 'customer'
local uiSellerRef = nil

local function DespawnWagon()
    if myWagon and DoesEntityExist(myWagon) then
        SetEntityAsMissionEntity(myWagon, true, true)
        DeleteEntity(myWagon)
    end
    -- Clean up the auto-spawned draft team as well (else they stay as strays)
    for _, horse in ipairs(myHorses) do
        if horse and DoesEntityExist(horse) then
            SetEntityAsMissionEntity(horse, true, true)
            DeleteEntity(horse)
        end
    end
    local netId = myWagonNetId
    myWagon = nil
    myWagonNetId = nil
    myHorses = {}
    -- Tell the server to drop the registry entry (and delete by netId as backup)
    TriggerServerEvent('phil_wagonshop:despawnWagon', netId)
    if wagonBlip then
        RemoveBlip(wagonBlip)
        wagonBlip = nil
    end
end

-- The game auto-attaches a draft team when a wagon is spawned client-side.
-- Grab those horse handles shortly after spawn so despawn can remove them.
-- Best effort: if none are found, despawn just removes the wagon.
local function CaptureDraftTeam(wagon)
    local found = {}
    if not wagon or not DoesEntityExist(wagon) then return found end
    local wx, wy, wz = table.unpack(GetEntityCoords(wagon))
    local myMount = GetMount(PlayerPedId())
    local start = GetGameTimer()
    while GetGameTimer() - start < 2500 and #found < 2 do
        local handle, ped = FindFirstPed()
        local ok = true
        local candidates = {}
        repeat
            if ped and ped ~= 0 and DoesEntityExist(ped)
                and ped ~= PlayerPedId() and ped ~= myMount
                and not IsPedHuman(ped) then
                local px, py, pz = table.unpack(GetEntityCoords(ped))
                local dist = #(vector3(px, py, pz) - vector3(wx, wy, wz))
                if dist < 9.0 then
                    local already = false
                    for _, f in ipairs(found) do
                        if f == ped then already = true break end
                    end
                    if not already then
                        candidates[#candidates + 1] = { ped = ped, dist = dist }
                    end
                end
            end
            ok, ped = FindNextPed(handle)
        until not ok
        EndFindPed(handle)
        table.sort(candidates, function(a, b) return a.dist < b.dist end)
        for _, c in ipairs(candidates) do
            if #found < 2 then
                found[#found + 1] = c.ped
            end
        end
        if #found < 2 then Wait(500) end
    end
    return found
end

local function HasShopJob()
    local PlayerData = RSGCore.Functions.GetPlayerData()
    if not PlayerData or not PlayerData.job then return false end
    return PlayerData.job.name == Config.ShopJob
end

local function GetCash()
    local PlayerData = RSGCore.Functions.GetPlayerData()
    if not PlayerData or not PlayerData.money then return 0 end
    if type(PlayerData.money) == 'table' then
        return PlayerData.money['cash'] or PlayerData.money.cash or 0
    end
    return 0
end

local function GetCitizenId()
    local PlayerData = RSGCore.Functions.GetPlayerData()
    if PlayerData and PlayerData.citizenid then
        return PlayerData.citizenid
    end
    return nil
end

local function BuildInventoryList(stock)
    local PlayerData = RSGCore.Functions.GetPlayerData()
    local listedByName = {}
    if stock then
        for _, s in ipairs(stock) do
            if s.name then listedByName[s.name] = s.qty or 0 end
        end
    end
    local out = {}
    if PlayerData and PlayerData.items then
        for _, item in pairs(PlayerData.items) do
            if item and item.name and item.amount and item.amount > 0 then
                out[#out + 1] = {
                    name = item.name,
                    label = item.label or item.name,
                    amount = item.amount,
                    listed = listedByName[item.name] or 0,
                }
            end
        end
    end
    table.sort(out, function(a, b) return (a.label or a.name) < (b.label or b.name) end)
    return out
end

local function CloseShopUI()
    if not uiOpen then return end
    uiOpen = false
    uiMode = nil
    uiSellerRef = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
end

local function RefreshOwnerUI()
    if not uiOpen or uiMode ~= 'owner' then return end
    local stock = lib.callback.await('phil_wagonshop:getStock', false) or {}
    SendNUIMessage({
        action = 'refresh',
        stock = stock,
        inventory = BuildInventoryList(stock),
        cash = GetCash(),
        maxItems = Config.MaxItems,
    })
end

local function RefreshCustomerUI()
    if not uiOpen or uiMode ~= 'customer' then return end
    local stock = lib.callback.await('phil_wagonshop:getSellerStock', false, uiSellerRef) or {}
    SendNUIMessage({
        action = 'refresh',
        stock = stock,
        cash = GetCash(),
        maxItems = Config.MaxItems,
    })
end

function OpenOwnerMenu()
    -- MERCHANT ONLY: full management UI
    if not HasShopJob() then
        lib.notify({ title = 'Wagon Shop', description = 'Only merchants can manage a shop wagon.', type = 'error' })
        return
    end
    local stock = lib.callback.await('phil_wagonshop:getStock', false) or {}
    uiOpen = true
    uiMode = 'owner'
    uiSellerRef = nil
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'openOwner',
        stock = stock,
        inventory = BuildInventoryList(stock),
        cash = GetCash(),
        citizenid = GetCitizenId(),
        maxItems = Config.MaxItems,
    })
end

function OpenCustomerMenu()
    if not currentTargetWagon or not DoesEntityExist(currentTargetWagon) then
        lib.notify({ title = 'Wagon Shop', description = 'Wagon not found.', type = 'error' })
        return
    end

    -- Primary path: resolve the seller via the server's netId map (deterministic).
    local sellerRef = nil
    local netId = NetworkGetNetworkIdFromEntity(currentTargetWagon)
    if netId and netId ~= 0 then
        local shop = lib.callback.await('phil_wagonshop:getShopByNetId', false, netId)
        if shop and shop.sellerCid then
            sellerRef = shop.sellerCid
        end
    end
    -- Fallback: replicated state bags (legacy / edge cases)
    if not sellerRef then
        local st = Entity(currentTargetWagon).state
        sellerRef = st.shopOwnerCid or st.shopOwner
    end
    if not sellerRef then
        lib.notify({ title = 'Wagon Shop', description = 'Cannot find shop owner.', type = 'error' })
        return
    end

    local stock = lib.callback.await('phil_wagonshop:getSellerStock', false, sellerRef) or {}

    uiOpen = true
    uiMode = 'customer'
    uiSellerRef = sellerRef
    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'openCustomer',
        stock = stock,
        sellerCid = sellerRef,
        cash = GetCash(),
        maxItems = Config.MaxItems,
    })
end

-- NUI callbacks (custom leather & gold UI)
RegisterNUICallback('closeUI', function(_, cb)
    CloseShopUI()
    cb('ok')
end)

RegisterNUICallback('addStock', function(data, cb)
    cb('ok')
    if not HasShopJob() then return end
    if data and data.name then
        TriggerServerEvent('phil_wagonshop:addStock', data.name, tonumber(data.price), tonumber(data.qty))
        SetTimeout(600, RefreshOwnerUI)
    end
end)

RegisterNUICallback('removeStock', function(data, cb)
    cb('ok')
    if not HasShopJob() then return end
    if data and data.name then
        TriggerServerEvent('phil_wagonshop:removeStock', data.name)
        SetTimeout(600, RefreshOwnerUI)
    end
end)

RegisterNUICallback('buyItem', function(data, cb)
    cb('ok')
    if data and data.name then
        TriggerServerEvent('phil_wagonshop:buyItem', data.sellerCid or uiSellerRef, data.name, tonumber(data.qty))
        SetTimeout(800, function()
            RefreshCustomerUI()
        end)
    end
end)

-- Register targets once for ALL clients on resource start
-- MERCHANT (Config.ShopJob) on their own wagon: ALL options (Manage + Browse + Remove).
-- ANYONE ELSE with any other job: ONLY the shop target (Browse).
CreateThread(function()
    local modelHash = joaat(Config.WagonModel)

    exports.ox_target:addModel({ modelHash }, {
        {
            name = 'phil_wagonshop_owner',
            icon = Config.OwnerTarget.icon,
            label = Config.OwnerTarget.label,
            distance = Config.OwnerTarget.distance,
            -- Merchant-only: manage your own shop wagon
            canInteract = function(entity)
                return HasShopJob() and myWagon and entity == myWagon
            end,
            onSelect = function(data)
                currentTargetWagon = data.entity
                OpenOwnerMenu()
            end
        },
        {
            name = 'phil_wagonshop_customer',
            icon = Config.CustomerTarget.icon,
            label = Config.CustomerTarget.label,
            distance = Config.CustomerTarget.distance,
            -- Everyone sees just the shop. Merchants ALSO see it on their own
            -- wagon (so they get Manage + Browse + Remove = all options).
            -- NOTE: no state-bag check here on purpose — state replication
            -- isn't guaranteed at target time, and filtering here hid the
            -- prompt for everyone. OpenCustomerMenu() validates the owner.
            canInteract = function(entity)
                if myWagon and entity == myWagon then
                    return HasShopJob() -- owner preview: merchant can browse own shop
                end
                return true -- anyone else: shop only
            end,
            onSelect = function(data)
                currentTargetWagon = data.entity
                OpenCustomerMenu()
            end
        },
        {
            name = 'phil_wagonshop_despawn',
            icon = 'fa-solid fa-xmark',
            label = 'Remove Wagon',
            distance = Config.OwnerTarget.distance,
            -- Merchant-only: remove your own shop wagon
            canInteract = function(entity)
                return HasShopJob() and myWagon and entity == myWagon
            end,
            onSelect = function()
                CloseShopUI()
                DespawnWagon()
                lib.notify({ title = 'Wagon Shop', description = 'Your shop wagon has been despawned.', type = 'success' })
            end
        }
    })
end)

local function SpawnWagon()
    if myWagon and DoesEntityExist(myWagon) then
        CloseShopUI()
        DespawnWagon()
        lib.notify({ title = 'Wagon Shop', description = 'Your shop wagon has been despawned.', type = 'success' })
        return
    end
    -- Clear any stale handle (e.g. wagon deleted while we were away)
    myWagon = nil
    myWagonNetId = nil
    myHorses = {}

    local hash = joaat(Config.WagonModel)
    if not lib.requestModel(hash, 10000) then
        lib.notify({ title = 'Wagon Shop', description = 'Could not load wagon model: ' .. Config.WagonModel, type = 'error' })
        return
    end

    local ped = PlayerPedId()
    local pedCoords = GetEntityCoords(ped)
    local pedHeading = GetEntityHeading(ped)

    -- Find a nearby road node to spawn on
    local found, roadCoords = GetClosestVehicleNode(pedCoords.x, pedCoords.y, pedCoords.z, 0, 3.0, 0.0)
    local spawnX, spawnY, spawnZ, spawnHeading

    if found and roadCoords then
        spawnX, spawnY, spawnZ = roadCoords.x, roadCoords.y, roadCoords.z
        local _, _, heading = GetNthClosestVehicleNodeWithHeading(roadCoords.x, roadCoords.y, roadCoords.z, 1, 1, 0, 0)
        spawnHeading = heading or pedHeading
    else
        -- Fallback: spawn 5 units in front of the player
        local rad = math.rad(pedHeading)
        spawnX = pedCoords.x + 5.0 * math.sin(-rad)
        spawnY = pedCoords.y + 5.0 * math.cos(-rad)
        spawnZ = pedCoords.z
        spawnHeading = pedHeading
        -- Try to get ground Z
        local foundZ, groundZ = GetGroundZFor_3dCoord(spawnX, spawnY, spawnZ + 10.0, false)
        if foundZ then
            spawnZ = groundZ
        end
    end

    -- CLIENT-SIDE spawn: the game auto-attaches the wagon's draft horse team
    -- (server-created wagons come out horseless). Network setup below makes
    -- sure every other player can see and target it.
    local wagon = CreateVehicle(hash, spawnX, spawnY, spawnZ, spawnHeading, true, false)
    if wagon == 0 or not DoesEntityExist(wagon) then
        lib.notify({ title = 'Wagon Shop', description = 'Failed to spawn wagon.', type = 'error' })
        return
    end

    Wait(100)

    SetVehicleDirtLevel(wagon, 0.0)
    Citizen.InvokeNative(0x75F90E4051CC084C, wagon, 0)
    Citizen.InvokeNative(0xE31C0CB1C3186D40, wagon)
    Citizen.InvokeNative(0xAD738C3085FE7E11, wagon, true, true)
    Citizen.InvokeNative(0x9617B6E5F65329A5, wagon)

    SetEntityAsMissionEntity(wagon, true, true)
    NetworkRegisterEntityAsNetworked(wagon)

    Citizen.InvokeNative(0xBB5A3FA8ED3979C5, wagon, true)

    -- Make sure the netId propagates to every client
    local netId = 0
    local nTries = 0
    while nTries < 40 do
        netId = NetworkGetNetworkIdFromEntity(wagon)
        if netId and netId ~= 0 then
            SetNetworkIdExistsOnAllMachines(netId, true)
            break
        end
        Wait(50)
        nTries = nTries + 1
    end

    myWagon = wagon
    myWagonNetId = netId ~= 0 and netId or nil

    -- Owner identity: replicated state bags + deterministic server registry.
    -- Customers resolve the seller via getShopByNetId first (never races).
    Entity(wagon).state:set('shopOwner', GetPlayerServerId(PlayerId()), true)
    local cid = GetCitizenId()
    if cid then
        Entity(wagon).state:set('shopOwnerCid', cid, true)
    end
    if myWagonNetId then
        TriggerServerEvent('phil_wagonshop:registerWagon', myWagonNetId)
    end

    -- Capture the auto-spawned draft team so despawn can clean it up
    myHorses = CaptureDraftTeam(wagon)

    wagonBlip = Citizen.InvokeNative(0x23F74C2FDA6E7C61, -1230993421, wagon)
    SetBlipSprite(wagonBlip, joaat('blip_player_coach'), true)
    Citizen.InvokeNative(0x9CB1A1623062F402, wagonBlip, 'Shop Wagon')

    lib.notify({ title = 'Wagon Shop', description = 'Your shop wagon is ready! Target it to manage stock.', type = 'success' })
end

RegisterCommand(Config.SpawnCommand, function()
    if not HasShopJob() then
        lib.notify({ title = 'Wagon Shop', description = 'You do not have the required job.', type = 'error' })
        return
    end
    SpawnWagon()
end, false)

AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    CloseShopUI()
    DespawnWagon()
end)

RegisterNetEvent('phil_wagonshop:notify', function(msg, ntype)
    ntype = ntype or 'inform'
    lib.notify({ title = 'Wagon Shop', description = msg, type = ntype })
    -- Mirror into the custom UI as a toast + refresh lists
    if uiOpen then
        local toastType = 'info'
        if ntype == 'success' then toastType = 'success'
        elseif ntype == 'error' then toastType = 'error' end
        SendNUIMessage({ action = 'toast', title = 'WAGON SHOP', message = msg, type = toastType })
        if uiMode == 'owner' then
            SetTimeout(400, RefreshOwnerUI)
        elseif uiMode == 'customer' then
            SetTimeout(400, RefreshCustomerUI)
        end
    end
end)
