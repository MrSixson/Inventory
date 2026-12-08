# Caspian Inventory - Native DX migration

This branch replaces the inventory's CEF bridge with an MTA-native Lua/DX panel.

## What changed

- Replaced `client/panel_inventory.lua` with a native `dxDraw` renderer.
- Removed the inventory's `guiCreateBrowser`, browser JavaScript bridge, and CEF page loading.
- Removed `inventory.html` and `inventory-tailwind.css` from the resource.
- Removed the HTML/CSS file entries from `meta.xml`.
- Reused the original graphics under `assets/inventory-ref/`: Caspian frame, logo, capacity, bank/cash, category tabs, search field, slot textures, close button, and action-button artwork.
- Rendering is attached only while the inventory is open; textures are created once on resource start and released on resource stop.
- Kept the existing external inventory event contract so the gameplay inventory resource remains the authority for item state.

## Controls

- `E`: open / close inventory.
- `Escape`: close inventory, or dismiss the active action prompt.
- Left click: select an item or activate a control.
- Drag between slots: request a server-side move.
- Search field and category tabs: filter visible items.

## Event contract retained

The panel still requests data through:

- `caspian:inventory:request`

It sends actions through:

- `caspian:inventory:action`

Supported action names are `use`, `move`, `split`, `give`, and `drop`.

The expected data payload remains compatible with the previous client bridge:

- `catalog[]`: item definitions with `key`, `name`, `category`, `weight`, and optional `description`.
- `slots[]`: item slots with `slot`, `item`, and `count`.
- `money`, optional `bank`, and `maxWeight`.
- Optional `maxSlots` / `slotLimit`; the UI defaults to 30 slots to match the current Caspian inventory configuration.

## Important integration note

This repository contains the UI resource, not the implementation of the separate `caspian_inventory` gameplay resource. The panel preserves the previous request/action event names and payload shape, but the live server must still be tested against the actual gameplay resource. The server remains responsible for validating ownership, target player, item quantity, capacity, distance, and permissions for every action.

## Validation status

The source has been reviewed for removal of CEF calls and HTML/CSS manifest references. A live MTA client/server runtime test has not yet been performed in this environment.
