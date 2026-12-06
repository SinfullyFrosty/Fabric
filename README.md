# Fabric

A small, typed service/controller framework for Roblox, with **Tether**, its networking layer.

- **Fabric** registers single-instance services (server) and controllers (client), runs them through a fixed lifecycle, and lets them wait on each other with promises.
- **Tether** gives each service its own network namespace with three primitives: `RemoteSignal`, `RemoteFunction` and `RemoteProperty`.

Everything is written in `--!strict` Luau and documented with [Moonwave](https://eryn.io/moonwave/) comments.

## Layout

```
src/
├── Server/                 ServerScriptService.Server, boots services
│   └── Services/
├── Client/                 ReplicatedStorage.Client (RunContext = Client), boots controllers
│   └── Controllers/
└── Shared/
    ├── Framework/
    │   ├── Fabric/         ReplicatedStorage.Framework.Fabric
    │   └── Tether/         ReplicatedStorage.Framework.Tether
    ├── Types/Tether.luau   ReplicatedStorage.Types.Tether
    └── Utilities/          Promise, Signal, Trove (vendored)
```

Fabric and Tether require their dependencies from these `ReplicatedStorage` paths, so keep the folder names if you drop them into another project.

## Getting started

Tools are pinned in `rokit.toml`.

```bash
rokit install
rojo serve
```

Put service modules in `src/Server/Services` and controller modules in `src/Client/Controllers`. The boot scripts require every module in those folders, then call `Fabric:Init()`.

## Services

```luau
--!strict

-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local Framework = ReplicatedStorage.Framework
local Types = ReplicatedStorage.Types

-- // REQUIRES
local Fabric = require(Framework.Fabric)

local TetherTypes = require(Types.Tether)

-- // TYPES
type PointsService = Fabric.Service<{
    AddPointsFor: (self: PointsService, player: Player, amount: number) -> (),

    NetworkLayer: {
        Points: TetherTypes.ServerProperty<number>
    }
}>

-- // MAIN
local PointsService: PointsService = {} :: PointsService

----------------

function PointsService:AddPointsFor(player: Player, amount: number)
    local points: number = PointsService.NetworkLayer.Points:GetFor(player)
    PointsService.NetworkLayer.Points:SetFor(player, points + amount)
end

function PointsService:CreateNetwork()
    PointsService.NetworkLayer = {
        Points = PointsService.Network:CreateProperty("Points", 0)
    }
end

function PointsService:OnStart()

end


return Fabric:CreateService{
    Name = "Points Service",
    Class = PointsService
}
```

Every service gets a `Network` field, a Tether namespace named after the service (`"Points Service"` above). Create remotes on it in `CreateNetwork`.

## Controllers

```luau
--!strict

-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local Framework = ReplicatedStorage.Framework

-- // REQUIRES
local Fabric = require(Framework.Fabric)
local Tether = require(Framework.Tether)

-- // TYPES
type PointsController = Fabric.Controller<{}>

-- // MAIN
local PointsController: PointsController = {} :: PointsController

----------------

function PointsController:OnStart()
    Tether.GetNetwork("Points Service"):GetProperty("Points"):Observe(function(points: number)
        print(`Points: {points}`)
    end)
end


return Fabric:CreateController{
    Name = "Points Controller",
    Class = PointsController
}
```

## Lifecycle

`Fabric:Init()` returns a promise and runs every registered object through these steps:

1. **`OnInit`**: runs for every object in parallel. It should not yield.
2. **`CreateNetwork`**: server only. Each service gets its `Network` namespace, then `CreateNetwork` is called.
3. **`OnStart`**: runs one object at a time and may yield.

The client waits for the server to finish starting its services before it initialises any controllers.

### Start order

Services and controllers are stored by name in a dictionary, so **there is no guaranteed order** between objects within a step. Don't rely on one service starting before another. If an object needs another one to have started, wait on it:

```luau
Fabric:GetServiceStartedPromiseFor("Points Service"):andThen(function()
    -- Points Service has finished OnStart
end)
```

On the client, use `Fabric:GetControllerStartedPromiseFor(name)`. `Fabric:OnFrameworkStarted()` resolves once the whole cycle has finished.

## Tether

| Primitive | Server | Client |
|---|---|---|
| `RemoteSignal` | `Network:CreateSignal(name)`. `FireFor`, `FireAll`, `FireForEach`, `FireFiltered`, `OnServerSignal` | `GetNetwork(ns):GetSignal(name)`. `Fire`, `OnClientSignal` |
| `RemoteFunction` | `Network:CreateFunction(name)`. `BindFunction`, `GetClientAsync` | `GetNetwork(ns):GetFunction(name)`. `GetAsync`, `BindClientFunction` |
| `RemoteProperty` | `Network:CreateProperty(name, initialValue)`. `Set`, `SetFor`, `GetFor` | `GetNetwork(ns):GetProperty(name)`. `Get`, `IsReady`, `OnReady`, `Observe`, `Changed` |

`RemoteProperty` values are server-owned. `Set` updates everyone, and `SetFor` overrides the value for one player until the next `Set`. On the client, read through `Observe` or after `OnReady`, because the first value may not have arrived yet.

## Docs

```bash
moonwave dev
```
