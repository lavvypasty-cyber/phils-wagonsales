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

-- Get persistent key for a player (license or steam)
local function GetPlayerKey(src)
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

-- Get stock for the requesting player
lib.callback.register('phil_wagonshop:getStock', function(source)
    local key = GetPlayerKey(source)
    local stock = ShopStock[key]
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

-- Get stock for a specific seller (by their server ID, for customer purchases)
lib.callback.register('phil_wagonshop:getSellerStock', function(source, sellerId)
    local key = GetPlayerKey(sellerId)
    local stock = ShopStock[key]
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

-- Add stock
RegisterServerEvent('phil_wagonshop:addStock', function(itemName, price, qty)
    local src = source
    local key = GetPlayerKey(src)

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

-- Remove stock
RegisterServerEvent('phil_wagonshop:removeStock', function(itemName)
    local src = source
    local key = GetPlayerKey(src)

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
RegisterServerEvent('phil_wagonshop:buyItem', function(sellerId, itemName, qty)
    local src = source

    if src == sellerId then
        TriggerClientEvent('phil_wagonshop:notify', src, 'You cannot buy from your own shop.', 'error')
        return
    end

    local sellerKey = GetPlayerKey(sellerId)
    local stock = ShopStock[sellerKey]
    if not stock then
        TriggerClientEvent('phil_wagonshop:notify', src, 'That shop has no stock.', 'error')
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

    local Seller = RSGCore.Functions.GetPlayer(sellerId)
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

    if Seller then
        TriggerClientEvent('phil_wagonshop:notify', sellerId, ('Sold %dx %s for $%d!'):format(qty, itemData and itemData.label or itemName, totalPrice), 'success')
    end

    print(('[phil_wagonshop] Player %d bought %dx %s from Player %d for $%d'):format(src, qty, itemName, sellerId, totalPrice))
end)

AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    SaveStock()
end)
