local RSGCore = exports['rsg-core']:GetCoreObject()
local ShopStock = {}
local StockFile = 'stock.json'

-- JSON persistence
local function SaveStock()
    local data = json.encode(ShopStock)
    SaveResourceFile(GetCurrentResourceName(), StockFile, data, -1)
end

local function LoadStock()
    local raw = LoadResourceFile(GetCurrentResourceName(), StockFile)
    if raw and raw ~= '' then
        local data = json.decode(raw)
        if data then
            ShopStock = data
        end
    end
end

local function TableCount(t)
    local count = 0
    for _ in pairs(t) do count = count + 1 end
    return count
end

-- Create empty stock file if it doesn't exist
CreateThread(function()
    local existing = LoadResourceFile(GetCurrentResourceName(), StockFile)
    if not existing or existing == '' then
        SaveResourceFile(GetCurrentResourceName(), StockFile, '{}', -1)
        print('[phil_wagonshop] Created empty stock.json')
    end
    LoadStock()
    print('[phil_wagonshop] Stock loaded - ' .. tostring(TableCount(ShopStock)) .. ' shop owners with data')
end)

-- Get persistent key for a player: RSGCore citizenid (saves per character)
local function GetLicenseKey(src)
    local identifiers = GetPlayerIdentifiers(src)
    for _, id in ipairs(identifiers) do
        if string.find(id, 'license:') then
            return id
        end
    end
    for _, id in ipairs(identifiers) do
        if string.find(id, 'steam:') then
            return id
        end
    end
    return 'player_' .. src
end

local function GetPlayerKey(src)
    local Player = RSGCore.Functions.GetPlayer(src)
    if Player and Player.PlayerData and Player.PlayerData.citizenid then
        return Player.PlayerData.citizenid
    end
    -- Fallback (player loading): use license so callbacks never nil-error
    return GetLicenseKey(src)
end

-- If stock was saved under the old license: key, migrate it to the citizenid key
local function GetStockForSrc(src)
    local cid = GetPlayerKey(src)
    if ShopStock[cid] then
        return ShopStock[cid], cid
    end
    local lic = GetLicenseKey(src)
    if lic ~= cid and ShopStock[lic] then
        ShopStock[cid] = ShopStock[lic]
        ShopStock[lic] = nil
        SaveStock()
        return ShopStock[cid], cid
    end
    return ShopStock[cid], cid
end

-- Active shop wagon registry: one wagon per merchant (keyed by citizenid).
-- The wagon itself is spawned CLIENT-side so the game auto-attaches its draft
-- horse team (server-created wagons come out horseless). The owner reports the
-- wagon's netId here, which gives customers a deterministic seller lookup.
local ActiveWagons = {} -- [citizenid] = wagon netId
local WagonSrcToCid = {} -- [serverId] = citizenid (for disconnect cleanup)
local WagonNetToCid = {} -- [netId] = citizenid (deterministic seller lookup, no state-bag race)

local function DeleteWagonByNetId(netId)
    netId = tonumber(netId)
    if not netId or netId == 0 then return end
    local veh = NetworkGetEntityFromNetworkId(netId)
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        DeleteEntity(veh)
    end
    WagonNetToCid[netId] = nil
end

-- Owner reports its (client-spawned, horse-teamed) wagon. Merchant-only.
RegisterServerEvent('phil_wagonshop:registerWagon', function(netId)
    local src = source
    local Player = RSGCore.Functions.GetPlayer(src)
    if not Player or not Player.PlayerData.job or Player.PlayerData.job.name ~= Config.ShopJob then
        return
    end
    local cid = Player.PlayerData.citizenid
    if not cid or not tonumber(netId) then return end
    netId = tonumber(netId)

    -- Clean up any previous wagon for this merchant first
    local old = ActiveWagons[cid]
    if old and old ~= netId then
        DeleteWagonByNetId(old)
    end
    ActiveWagons[cid] = netId
    WagonSrcToCid[src] = cid
    WagonNetToCid[netId] = cid
end)

-- Deterministic seller lookup by wagon netId (primary path for customers).
-- State bags are kept as fallback but can race replication; this cannot.
lib.callback.register('phil_wagonshop:getShopByNetId', function(_, netId)
    local cid = WagonNetToCid[tonumber(netId)]
    if not cid then return nil end
    return { sellerCid = cid }
end)

-- Despawn the caller's shop wagon (delete by netId, best effort on every client)
RegisterServerEvent('phil_wagonshop:despawnWagon', function(netId)
    local src = source
    local Player = RSGCore.Functions.GetPlayer(src)
    local cid = Player and Player.PlayerData.citizenid or WagonSrcToCid[src]
    if not cid then return end
    local stored = ActiveWagons[cid]
    ActiveWagons[cid] = nil
    WagonSrcToCid[src] = nil
    DeleteWagonByNetId(netId or stored)
    if stored and stored ~= tonumber(netId) then
        DeleteWagonByNetId(stored)
    end
end)

-- Merchant disconnected: remove their wagon for everyone
AddEventHandler('playerDropped', function()
    local src = source
    local cid = WagonSrcToCid[src]
    if not cid then return end
    WagonSrcToCid[src] = nil
    local dropped = ActiveWagons[cid]
    ActiveWagons[cid] = nil
    DeleteWagonByNetId(dropped)
end)

-- Get stock for the requesting player (keyed by citizenid)
lib.callback.register('phil_wagonshop:getStock', function(source)
    local stock = GetStockForSrc(source)
    if not stock then return {} end

    local result = {}
    for _, item in ipairs(stock) do
        local itemData = RSGCore.Shared.Items[item.name]
        result[#result + 1] = {
            name = item.name,
            label = itemData and itemData.label or item.name,
            price = item.price,
            qty = item.qty
        }
    end

    return result
end)

-- Get stock for a specific seller. Accepts a citizenid string (preferred, from NUI)
-- or a server ID number (legacy ox_target state path). Stock is keyed by citizenid.
lib.callback.register('phil_wagonshop:getSellerStock', function(source, sellerRef)
    local stock = nil
    if type(sellerRef) == 'string' and not tonumber(sellerRef) then
        stock = ShopStock[sellerRef]
        -- Fallback: seller may still have stock under old license key
        if not stock and type(sellerRef) == 'string' then
            for k, v in pairs(ShopStock) do
                if k == sellerRef then stock = v break end
            end
        end
    elseif sellerRef ~= nil then
        local sellerId = tonumber(sellerRef)
        if sellerId then
            local cid = GetPlayerKey(sellerId)
            stock = ShopStock[cid]
            if not stock then
                stock = ShopStock[GetLicenseKey(sellerId)]
            end
        else
            stock = ShopStock[sellerRef]
        end
    end
    if not stock then return {} end

    local result = {}
    for _, item in ipairs(stock) do
        local itemData = RSGCore.Shared.Items[item.name]
        result[#result + 1] = {
            name = item.name,
            label = itemData and itemData.label or item.name,
            price = item.price,
            qty = item.qty
        }
    end

    return result
end)

-- Add stock (keyed by citizenid, MERCHANT ONLY)
RegisterServerEvent('phil_wagonshop:addStock', function(itemName, price, qty)
    local src = source
    local Player = RSGCore.Functions.GetPlayer(src)
    if not Player or not Player.PlayerData.job or Player.PlayerData.job.name ~= Config.ShopJob then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Only merchants can stock a shop wagon.', 'error')
        return
    end
    local stock, key = GetStockForSrc(src)
    price = tonumber(price)
    qty = tonumber(qty)

    local itemData = RSGCore.Shared.Items[itemName]
    if not itemData then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Invalid item name.', 'error')
        return
    end

    if not price or price <= 0 then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Price must be greater than 0.', 'error')
        return
    end

    if not qty or qty <= 0 then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Quantity must be greater than 0.', 'error')
        return
    end

    local Player = RSGCore.Functions.GetPlayer(src)
    local hasItem = Player.Functions.GetItemByName(itemName)
    if not hasItem or hasItem.amount < qty then
        TriggerClientEvent('phil_wagonshop:notify', src, ('You don\'t have enough %s in your inventory.'):format(itemData.label or itemName), 'error')
        return
    end

    Player.Functions.RemoveItem(itemName, qty)

    if not ShopStock[key] then
        ShopStock[key] = {}
    end

    local found = false
    for _, item in ipairs(ShopStock[key]) do
        if item.name == itemName then
            item.qty = item.qty + qty
            item.price = price
            found = true
            break
        end
    end

    if not found then
        if #ShopStock[key] >= Config.MaxItems then
            TriggerClientEvent('phil_wagonshop:notify', src, 'Wagon is full! Max ' .. Config.MaxItems .. ' item types.', 'error')
            return
        end
        ShopStock[key][#ShopStock[key] + 1] = {
            name = itemName,
            price = price,
            qty = qty
        }
    end

    SaveStock()
    TriggerClientEvent('phil_wagonshop:notify', src, ('Added %dx %s at $%d each.'):format(qty, itemData.label or itemName, price), 'success')
end)

-- Remove stock (keyed by citizenid, MERCHANT ONLY)
RegisterServerEvent('phil_wagonshop:removeStock', function(itemName)
    local src = source
    local Player = RSGCore.Functions.GetPlayer(src)
    if not Player or not Player.PlayerData.job or Player.PlayerData.job.name ~= Config.ShopJob then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Only merchants can manage a shop wagon.', 'error')
        return
    end
    local stock, key = GetStockForSrc(src)

    if not ShopStock[key] then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Your wagon has no stock.', 'error')
        return
    end

    for i, item in ipairs(ShopStock[key]) do
        if item.name == itemName then
            local itemData = RSGCore.Shared.Items[itemName]
            table.remove(ShopStock[key], i)
            SaveStock()
            TriggerClientEvent('phil_wagonshop:notify', src, ('Removed %s from stock.'):format(itemData and itemData.label or itemName), 'success')
            return
        end
    end

    TriggerClientEvent('phil_wagonshop:notify', src, 'Item not found in your stock.', 'error')
end)

-- Buy item (customer purchases from a specific seller's wagon)
-- sellerRef can be a citizenid string (NUI path) or a server ID number (legacy path)
RegisterServerEvent('phil_wagonshop:buyItem', function(sellerRef, itemName, qty)
    local src = source
    qty = tonumber(qty)

    local sellerKey = nil
    local sellerIdNum = tonumber(sellerRef)
    local Seller = nil

    if type(sellerRef) == 'string' and not sellerIdNum then
        sellerKey = sellerRef
        -- Resolve online seller for payout / self-buy check
        for _, pid in ipairs(GetPlayers()) do
            local P = RSGCore.Functions.GetPlayer(tonumber(pid))
            if P and P.PlayerData and P.PlayerData.citizenid == sellerRef then
                Seller = P
                sellerIdNum = tonumber(pid)
                break
            end
        end
    else
        sellerIdNum = sellerIdNum or tonumber(sellerRef)
        if sellerIdNum then
            if src == sellerIdNum then
                TriggerClientEvent('phil_wagonshop:notify', src, 'You cannot buy from your own shop.', 'error')
                return
            end
            sellerKey = GetPlayerKey(sellerIdNum)
            Seller = RSGCore.Functions.GetPlayer(sellerIdNum)
        end
    end

    if not sellerKey then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Cannot find shop owner.', 'error')
        return
    end

    -- Self-buy check via citizenid as well
    local buyerCid = GetPlayerKey(src)
    if buyerCid and buyerCid == sellerKey then
        TriggerClientEvent('phil_wagonshop:notify', src, 'You cannot buy from your own shop.', 'error')
        return
    end

    local stock = ShopStock[sellerKey]
    -- Fallback to old license-keyed stock
    if not stock and sellerIdNum then
        stock = ShopStock[GetLicenseKey(sellerIdNum)]
    end
    if not stock then
        TriggerClientEvent('phil_wagonshop:notify', src, 'That shop has no stock.', 'error')
        return
    end

    if not qty or qty <= 0 then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Invalid quantity.', 'error')
        return
    end

    local foundItem = nil
    for _, item in ipairs(stock) do
        if item.name == itemName and item.qty >= qty then
            foundItem = item
            break
        end
    end

    if not foundItem then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Item not available or insufficient stock.', 'error')
        return
    end

    local totalPrice = foundItem.price * qty

    local Player = RSGCore.Functions.GetPlayer(src)
    if not Player then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Player data not found.', 'error')
        return
    end

    if Player.PlayerData.money['cash'] < totalPrice then
        TriggerClientEvent('phil_wagonshop:notify', src, 'Not enough cash! Need $' .. totalPrice .. '.', 'error')
        return
    end

    local itemData = RSGCore.Shared.Items[itemName]

    Player.Functions.RemoveMoney(Config.Currency, totalPrice, 'wagon-shop-purchase')
    Player.Functions.AddItem(itemName, qty, false, { reason = 'wagon shop purchase' })

    if not Seller and sellerIdNum then
        Seller = RSGCore.Functions.GetPlayer(sellerIdNum)
    end
    if Seller then
        Seller.Functions.AddMoney(Config.Currency, totalPrice, 'wagon-shop-sale')
    end

    foundItem.qty = foundItem.qty - qty
    if foundItem.qty <= 0 then
        for i, item in ipairs(stock) do
            if item.name == itemName then
                table.remove(stock, i)
                break
            end
        end
    end

    SaveStock()

    TriggerClientEvent('phil_wagonshop:notify', src, ('Purchased %dx %s for $%d.'):format(qty, itemData and itemData.label or itemName, totalPrice), 'success')

    if Seller and sellerIdNum then
        TriggerClientEvent('phil_wagonshop:notify', sellerIdNum, ('Sold %dx %s for $%d!'):format(qty, itemData and itemData.label or itemName, totalPrice), 'success')
    end

    print(('[phil_wagonshop] Player %d bought %dx %s from shop %s for $%d'):format(src, qty, itemName, tostring(sellerKey), totalPrice))
end)

AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    for _, netId in pairs(ActiveWagons) do
        DeleteWagonByNetId(netId)
    end
    ActiveWagons = {}
    WagonSrcToCid = {}
    WagonNetToCid = {}
    SaveStock()
end)
