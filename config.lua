Config = {}

-- Wagon model to spawn
Config.WagonModel = 'wagondairy01x'

-- Job name required to open a mobile shop
Config.ShopJob = 'merchant'

-- Currency type for purchases
Config.Currency = 'cash'

-- Max different item types the wagon can carry
Config.MaxItems = 100

-- Command to spawn the shop wagon
Config.SpawnCommand = 'shopwagon'

-- Owner target options
Config.OwnerTarget = {
    icon = 'fa-solid fa-box-open',
    label = 'Manage Stock',
    distance = 3.0
}

-- Customer target options
Config.CustomerTarget = {
    icon = 'fa-solid fa-shopping-cart',
    label = 'Browse Shop',
    distance = 3.0
}
