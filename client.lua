local RSGCore = exports['rsg-core']:GetCoreObject()

local myWagon = nil
local wagonBlip = nil
local currentTargetWagon = nil

local function DespawnWagon()
    if myWagon and DoesEntityExist(myWagon) then
        SetEntityAsMissionEntity(myWagon, true, true)
        DeleteEntity(myWagon)
        myWagon = nil
    end
    if wagonBlip then
        RemoveBlip(wagonBlip)
        wagonBlip = nil
    end
end

local function HasShopJob()
    local PlayerData = RSGCore.Functions.GetPlayerData()
    if not PlayerData or not PlayerData.job then return false end
    return PlayerData.job.name == Config.ShopJob
end

-- Register targets once for ALL clients on resource start
CreateThread(function()
    local modelHash = joaat(Config.WagonModel)

    exports.ox_target:addModel({ modelHash }, {
        {
            name = 'phil_wagonshop_owner',
            icon = Config.OwnerTarget.icon,
            label = Config.OwnerTarget.label,
            distance = Config.OwnerTarget.distance,
            canInteract = function(entity)
                return myWagon and entity == myWagon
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
            canInteract = function(entity)
                return not myWagon or entity ~= myWagon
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
            canInteract = function(entity)
                return myWagon and entity == myWagon
            end,
            onSelect = function()
                DespawnWagon()
                lib.notify({ title = 'Wagon Shop', description = 'Your shop wagon has been despawned.', type = 'success' })
            end
        }
    })
end)

local function SpawnWagon()
    if myWagon and DoesEntityExist(myWagon) then
        DespawnWagon()
        lib.notify({ title = 'Wagon Shop', description = 'Your shop wagon has been despawned.', type = 'success' })
        return
    end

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

    myWagon = wagon

    Entity(wagon).state:set('shopOwner', GetPlayerServerId(PlayerId()), true)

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

function OpenOwnerMenu()
    lib.registerContext({
        id = 'phil_wagonshop_owner_menu',
        title = 'Stock Management',
        options = {
            {
                title = 'Add Item',
                description = 'Add a new item to your stock',
                icon = 'fa-solid fa-plus',
                arrow = true,
                onSelect = function()
                    AddItemDialog()
                end
            },
            {
                title = 'View Stock',
                description = 'See your current inventory and prices',
                icon = 'fa-solid fa-list',
                arrow = true,
                onSelect = function()
                    ViewStockMenu()
                end
            },
            {
                title = 'Remove Item',
                description = 'Remove an item from your stock',
                icon = 'fa-solid fa-trash',
                arrow = true,
                onSelect = function()
                    RemoveItemMenu()
                end
            }
        }
    })
    lib.showContext('phil_wagonshop_owner_menu')
end

function AddItemDialog()
    local PlayerData = RSGCore.Functions.GetPlayerData()
    if not PlayerData or not PlayerData.items then
        lib.notify({ title = 'Wagon Shop', description = 'Could not read inventory.', type = 'error' })
        return
    end

    local options = {}
    for _, item in pairs(PlayerData.items) do
        if item and item.name and item.amount and item.amount > 0 then
            options[#options + 1] = {
                title = item.label or item.name,
                description = ('You have %d'):format(item.amount),
                icon = 'fa-solid fa-box',
                onSelect = function()
                    PriceQuantityDialog(item.name, item.label or item.name, item.amount)
                end
            }
        end
    end

    if #options == 0 then
        lib.notify({ title = 'Wagon Shop', description = 'Your inventory is empty.', type = 'inform' })
        return
    end

    lib.registerContext({
        id = 'phil_wagonshop_inventory',
        title = 'Item from Inventory',
        options = options
    })
    lib.showContext('phil_wagonshop_inventory')
end

function PriceQuantityDialog(itemName, itemLabel, maxQty)
    local input = lib.inputDialog('Add ' .. itemLabel .. ' to Stock', {
        { type = 'number', label = 'Price ($)', required = true, min = 1 },
        { type = 'number', label = ('Quantity (max %d)'):format(maxQty), required = true, min = 1, max = maxQty }
    })

    if not input then return end

    TriggerServerEvent('phil_wagonshop:addStock', itemName, input[1], input[2])
end

function ViewStockMenu()
    local stock = lib.callback.await('phil_wagonshop:getStock', false)

    if not stock or #stock == 0 then
        lib.notify({ title = 'Wagon Shop', description = 'Your wagon is empty. Add some items!', type = 'inform' })
        return
    end

    local options = {}
    for _, item in ipairs(stock) do
        options[#options + 1] = {
            title = item.label or item.name,
            description = ('Price: $%d | Stock: %d'):format(item.price, item.qty),
            icon = 'fa-solid fa-box'
        }
    end

    lib.registerContext({
        id = 'phil_wagonshop_stock',
        title = 'Current Stock',
        options = options
    })
    lib.showContext('phil_wagonshop_stock')
end

function RemoveItemMenu()
    local stock = lib.callback.await('phil_wagonshop:getStock', false)

    if not stock or #stock == 0 then
        lib.notify({ title = 'Wagon Shop', description = 'Your wagon is empty.', type = 'inform' })
        return
    end

    local options = {}
    for _, item in ipairs(stock) do
        options[#options + 1] = {
            title = item.label or item.name,
            description = ('Remove %d units'):format(item.qty),
            icon = 'fa-solid fa-trash',
            onSelect = function()
                TriggerServerEvent('phil_wagonshop:removeStock', item.name)
            end
        }
    end

    lib.registerContext({
        id = 'phil_wagonshop_remove',
        title = 'Remove Item',
        options = options
    })
    lib.showContext('phil_wagonshop_remove')
end

function OpenCustomerMenu()
    if not currentTargetWagon or not DoesEntityExist(currentTargetWagon) then
        lib.notify({ title = 'Wagon Shop', description = 'Wagon not found.', type = 'error' })
        return
    end

    local sellerId = Entity(currentTargetWagon).state.shopOwner
    if not sellerId then
        lib.notify({ title = 'Wagon Shop', description = 'Cannot find shop owner.', type = 'error' })
        return
    end

    local stock = lib.callback.await('phil_wagonshop:getSellerStock', false, sellerId)

    if not stock or #stock == 0 then
        lib.notify({ title = 'Wagon Shop', description = 'This shop has no items for sale.', type = 'inform' })
        return
    end

    local options = {}
    for _, item in ipairs(stock) do
        options[#options + 1] = {
            title = item.label or item.name,
            description = ('Price: $%d | Available: %d'):format(item.price, item.qty),
            icon = 'fa-solid fa-cart-shopping',
            onSelect = function()
                BuyItemConfirm(item, sellerId)
            end
        }
    end

    lib.registerContext({
        id = 'phil_wagonshop_browse',
        title = 'Browse Shop',
        options = options
    })
    lib.showContext('phil_wagonshop_browse')
end

function BuyItemConfirm(item, sellerId)
    local input = lib.inputDialog('Buy ' .. (item.label or item.name), {
        { type = 'number', label = ('Price: $%d - How many?'):format(item.price), required = true, min = 1, max = item.qty }
    })

    if not input then return end

    TriggerServerEvent('phil_wagonshop:buyItem', sellerId, item.name, input[1])
end

AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    DespawnWagon()
end)

RegisterNetEvent('phil_wagonshop:notify', function(msg, type)
    lib.notify({ title = 'Wagon Shop', description = msg, type = type or 'inform' })
end)
