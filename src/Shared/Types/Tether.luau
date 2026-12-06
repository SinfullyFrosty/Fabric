--!strict

-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // REQUIRES

local SignalTypes = require(ReplicatedStorage.Utilities.Signal)
local PromiseTypes = require(ReplicatedStorage.Utilities.Promise)

-- // Functions
export type ServerFunction<T..., R...> = {
    Name: string,

    -- Server
    BindFunction: (self: ServerFunction<T..., R...>, func: (player: Player, T...) -> R...) -> (),
    GetClientAsync: (self: ServerFunction<T..., R...>, player: Player, T...) -> R...,
}

export type ClientFunction<T..., R...> = {
    GetAsync: (self: ClientFunction<T..., R...>, T...) -> R...,
    BindClientFunction: (self: ClientFunction<T..., R...>, func: (T...) -> R...) -> (),
}

-- // Signals
export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> RBXScriptConnection,
	ConnectParallel: (self: Signal<T...>, fn: (T...) -> ()) -> RBXScriptConnection,
	Once: (self: Signal<T...>, fn: (T...) -> ()) -> RBXScriptConnection,
	Wait: (self: Signal<T...>) -> T...,
}

export type PlayerSignal<T...> = {
	Connect: (self: PlayerSignal<T...>, fn: (player: Player, T...) -> ()) -> RBXScriptConnection,
	ConnectParallel: (self: PlayerSignal<T...>, fn: (player: Player, T...) -> ()) -> RBXScriptConnection,
	Once: (self: PlayerSignal<T...>, fn: (player: Player, T...) -> ()) -> RBXScriptConnection,
	Wait: (self: PlayerSignal<T...>) -> (Player, T...),
}

export type ServerSignal<T...> = {
    Name: string,

    FireFor: (self: ServerSignal<T...>, player: Player, T...) -> (),
    FireAll: (self: ServerSignal<T...>, T...) -> (),
    FireForEach: (self: ServerSignal<T...>, players: {Player}, T...) -> (),
    FireFiltered: (self: ServerSignal<T...>, filterFunc: (player: Player) ->(boolean), T...) -> (),
    OnServerSignal: PlayerSignal<T...>,
}

export type ClientSignal<T...> = {
    Fire: (self: ClientSignal<T...>, T...) -> (),
    OnClientSignal: Signal<T...>
}

-- // Property
export type ServerProperty<T> = {
    Name: string,

    Set: (self: ServerProperty<T>, value: T) -> (),
    SetFor: (self: ServerProperty<T>, player: Player, value: T) -> (),
    GetFor: (self: ServerProperty<T>, player: Player) -> T,
}

export type ClientProperty<T> = {
    Name: string,

    Get: (self: ClientProperty<T>) -> T,

    Changed: SignalTypes.Signal<T>,
    IsReady: (self: ClientProperty<T>) -> boolean,
    OnReady: (self: ClientProperty<T>) -> PromiseTypes.Promise,
    Observe: (self: ClientProperty<T>, onChanged: (value: T) -> ()) -> SignalTypes.Connection
}

return nil