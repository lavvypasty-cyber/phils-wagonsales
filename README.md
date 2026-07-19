# phil_wagonshop - Mobile Wagon Shop

A mobile shop system for RedM where players with the right job can spawn a wagon, stock it with items from their inventory, drive it around the map, and sell goods to other players.

## Setup

1. Ensure `rsg-core`, `ox_lib`, and `ox_target` are started before this resource.
2. Add the `merchant` job to `rsg-core/shared/jobs.lua` (or change `Config.ShopJob` in `config.lua` to use an existing job).
3. Start the resource: `ensure phil_wagonshop`

## Usage

### Shop Owner
- Run `/shopwagon` to spawn your wagon (run again to despawn).or add to radial menu

['merchant'] = {
        {
            id = 'Merchant',
            title = 'wagon',
            icon = 'exclamation',
            type = 'command',
            event = 'shopwagon',
            shouldClose = true
        },
    },
	
- Drive to any location and stop.
- **Target the wagon** to see three options:
  - **Manage Stock** - Add items from your inventory, set prices, and manage quantities.
  - **Browse Shop** - Preview what your customers will see.
  - **Remove Wagon** - Despawn the wagon.
- When adding items, select from your inventory, set a price, and choose how many to stock.

### Customers
- Walk up to any shop wagon and target it.
- **Browse Shop** - See all items for sale with prices and availability.
- Select an item, choose quantity, and confirm to buy with cash.

## Configuration

All settings are in `config.lua`:

| Setting | Default | Description |
|---------|---------|-------------|
| `Config.WagonModel` | `wagondairy01x` | Wagon model to spawn |
| `Config.ShopJob` | `merchant` | Job name required to open a shop |
| `Config.Currency` | `cash` | Payment currency type |
| `Config.MaxItems` | `100` | Max different item types per wagon |
| `Config.SpawnCommand` | `shopwagon` | Command to spawn/despawn the wagon |

## Stock Persistence

- Stock is saved to `stock.json` in the resource folder.
- Stock persists across server restarts.
- Stock is linked to the player's license, so it follows them across reconnections.

## Dependencies

- [rsg-core](https://github.com/Rexshack-RedM/rsg-core)
- [ox_lib](https://github.com/overextended/ox_lib)
- [ox_target](https://github.com/overextended/ox_target)
