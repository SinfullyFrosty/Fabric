--[=[
    @class RemoteProperty
    @tag Network

    A replicated, server-owned value that clients can read and observe.

    A `RemoteProperty` holds a single value on the server and keeps every client
    in sync with it. The server is always the source of truth: only it may write
    (`Set`/`SetFor`), while clients read the last replicated value (`Get`) or
    react to changes (`Observe`, `Changed`).

    Values can be **global** or **per-player**. `Set` broadcasts one value to
    everyone; `SetFor` overrides it for a single player. A per-player override
    shadows the global value until cleared by the next `Set`, and is dropped
    automatically when that player leaves.

    Because the client starts before its first value has replicated, reads are
    gated behind readiness: check `IsReady`, await `OnReady`, or use `Observe`,
    which fires once the initial value arrives and on every change after.

    :::info
    Despite the name, this is built on a `RemoteEvent` under the hood — the value
    is pushed to clients via events rather than polled.
    :::
]=]--

-- // SERVICES
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

-- // VARIABLES
local IS_SERVER = RunService:IsServer()


local Signal = require(ReplicatedStorage.Utilities.Signal)
local Promise = require(ReplicatedStorage.Utilities.Promise)
local Trove = require(ReplicatedStorage.Utilities.Trove)




-- // TYPES
--[=[
    @interface Property
    @within RemoteProperty
    .Name string -- The name of the underlying replication instance.
    .Set (value: T) -> () -- _Server._ Broadcast a new global value to every client.
    .SetFor (player: Player, value: T) -> () -- _Server._ Override the value for a single player.
    .GetFor (player: Player) -> T -- _Server._ Read a player's effective value (override or global).
    .Get () -> T -- Read the current value. On the client, errors before the first value arrives.
    .Changed Signal<T> -- _Client._ Fires with the new value whenever it changes (not on first init).
    .IsReady () -> boolean -- _Client._ Whether the first value has replicated yet.
    .OnReady () -> Promise -- _Client._ Resolves once the first value has replicated.
    .Observe (onChanged: (value: T) -> ()) -> Connection -- _Client._ Run a callback with the initial value and on every change.

    The handle returned by [RemoteProperty:CreateProperty]. The same shape is
    returned on both sides, but server-only and client-only members error (or are
    absent) when called from the wrong context.
]=]--
export type ServerProperty<T> = {
    Name: string,

    Get: (self: ServerProperty<T>) -> T,
    Set: (self: ServerProperty<T>, value: T) -> (),
    SetFor: (self: ServerProperty<T>, player: Player, value: T) -> (),
    GetFor: (self: ServerProperty<T>, player: Player) -> T,
}

export type ClientProperty<T> = {
    Get: (self: ClientProperty<T>) -> T,

    Changed: Signal.Signal<T>,
    IsReady: (self: ClientProperty<T>) -> boolean,
    OnReady: (self: ClientProperty<T>) -> Promise.Promise,
    Observe: (self: ClientProperty<T>, onChanged: (value: T) -> ()) -> Signal.Connection
}

export type Property<T> = ServerProperty<T> | ClientProperty<T>

local RemoteProperty = {}
local CreatedRemoteProperties: {[string]: Property<any>} = {}

-- // PRIVATE

--[=[
    @function createServerProperty
    @within RemoteProperty
    @private
    @server
    @param remoteEvent RemoteEvent -- The replication instance backing this property.
    @param initialValue any? -- The starting global value.
    @return ServerProperty -- The server-side handle.

    Builds the authoritative half of the property: the global value, the
    per-player override table, and the replication hooks that keep joining and
    existing players in sync.
]=]--
local function createServerProperty(remoteEvent: RemoteEvent, initialValue: any?): ServerProperty<any>
    local property = {} :: ServerProperty<any>

    local trove = Trove.new()
    trove:AttachToInstance(remoteEvent)

    local validValue: any = initialValue
    local playerToValue: {[Player]: any} = {}

    --[=[
        @method Get
        @within RemoteProperty
        @return any -- The current value.

        Reads the current value. On the **server** this is always the global
        value. On the **client** it is the last value replicated from the
        server, and errors if called before the first value has arrived —
        guard it with [RemoteProperty:IsReady] or [RemoteProperty:OnReady].
    ]=]--
    function property:Get(): any
        return validValue
    end

    -- Wrapper set up
    --[=[
        @method Set
        @within RemoteProperty
        @server
        @param value any -- The new global value to broadcast.

        Sets the global value and pushes it to every client immediately.

        :::caution
        `Set` clears all per-player overrides from [RemoteProperty:SetFor] —
        after this call, everyone is back on the same global value.
        :::
    ]=]--
    function property:Set(value: any)
        validValue = value
        for player in playerToValue do
            playerToValue[player] = nil
        end
        remoteEvent:FireAllClients(value)
    end

    --[=[
        @method SetFor
        @within RemoteProperty
        @server
        @param player Player -- The player whose value to override.
        @param value any -- The value to send to that player only.

        Overrides the value for a single player and pushes it to just
        them. The override shadows the global value until the next
        [RemoteProperty:Set], and is cleared automatically when the
        player leaves.
    ]=]--
    function property:SetFor(player: Player, value: any)
        playerToValue[player] = value
        remoteEvent:FireClient(player, value)
    end

    --[=[
        @method GetFor
        @within RemoteProperty
        @server
        @param player Player -- The player whose effective value to read.
        @return any -- The player's override if one is set, otherwise the global value.

        Reads the value a given player currently sees: their
        [RemoteProperty:SetFor] override if one exists, falling back to
        the global value otherwise.
    ]=]--
    function property:GetFor(player: Player): any
        local override: any = playerToValue[player]
        return if override ~= nil then override else validValue
    end

    -- Communication

    -- Player Leaving
    trove:Connect(Players.PlayerRemoving, function(player: Player)
        playerToValue[player] = nil
    end)

    -- Update Existing
    remoteEvent:FireAllClients(initialValue)

    -- Update new Players
    trove:Connect(Players.PlayerAdded, function(player: Player)
        remoteEvent:FireClient(player, property:GetFor(player))
    end)

    return property
end

--[=[
    @function createClientProperty
    @within RemoteProperty
    @private
    @client
    @param remoteEvent RemoteEvent -- The replication instance backing this property.
    @param name string -- The unique name of the property.
    @return ClientProperty -- The client-side handle.

    Builds the read-only half of the property: the locally cached value, the
    readiness promise, and the listener that keeps both up to date as the server
    replicates changes.
]=]--
local function createClientProperty(remoteEvent: RemoteEvent, name: string): ClientProperty<any>
    local property = {} :: ClientProperty<any>

    local trove = Trove.new()
    trove:AttachToInstance(remoteEvent)

    local localValue: any
    local localValueInit: boolean = false

    local onChanged: Signal.Signal<any> = Signal.new()

    local resolvedReady
    local readyPromise: Promise.Promise = Promise.new(function(resolve)
        resolvedReady = resolve
    end)

    trove:Add(function()
        readyPromise:cancel()
    end)

    -- Wrapper
    -- See the `Get` doc block on the server property above.
    function property:Get(): any
        if not localValueInit then error("Attempted to get value before property was init.") end

        return localValue
    end

    --[=[
        @method IsReady
        @within RemoteProperty
        @client
        @return boolean -- `true` once the first value has replicated.

        Returns whether the property has received its initial value from
        the server yet. Until this is `true`, [RemoteProperty:Get] will
        error.
    ]=]--
    function property:IsReady(): boolean
        return localValueInit
    end

    --[=[
        @method OnReady
        @within RemoteProperty
        @client
        @return Promise -- Resolves with the initial value once it replicates.

        Returns a promise that resolves the moment the first value arrives
        from the server (resolving immediately if it already has). Prefer
        this over polling [RemoteProperty:IsReady]. The promise is
        cancelled if the property is destroyed before a value arrives.
    ]=]--
    function property:OnReady(): Promise.Promise
        return readyPromise
    end

    --[=[
        @method Observe
        @within RemoteProperty
        @client
        @param onChanged (value: any) -> () -- Called with the value, now and on every change.
        @return Connection -- Disconnect to stop observing.

        Runs `onChanged` once the initial value is ready, then again on
        every subsequent change. This is the most convenient way to keep
        client UI in sync with a property. Disconnect the returned
        connection when you're done to avoid leaks.

        :::caution
        The first call is deferred until the property has initialized — if
        the value hasn't replicated yet, `onChanged` won't run immediately.
        :::
    ]=]--
    function property:Observe(_func: (any) -> ()): Signal.Connection
        --warn(`Property {name} observer has been connected to.`)
        local connection: Signal.Connection?

        local wrappedFunc = function()
            if connection and connection.Connected then
                _func(property:Get())
            end
        end

        connection = onChanged:Connect(wrappedFunc)

        property:OnReady():andThen(wrappedFunc):catch(function(err: any): ...any
            warn("`RemoteProperty` observer callback encountered an error trying to fetch its initial value.\nError:", err)
        end)

        return connection :: Signal.Connection
    end

    -- Communication
    trove:Connect(remoteEvent.OnClientEvent, function(value: any)
        if not localValueInit then
            localValueInit = true
            localValue = value
            resolvedReady(value)
        else
            localValue = value
            onChanged:Fire(value)
        end
    end)

    --[=[
        @prop Changed Signal<any>
        @within RemoteProperty
        @client

        A [Signal] fired with the new value whenever the property changes.
        Unlike [RemoteProperty:Observe], it does **not** fire for the
        initial value — only for changes after the property is ready. Use
        it when you want change notifications without the initial replay.
    ]=]--
    property.Changed = onChanged

    return property
end

-- // PUBLIC

--[=[
    @method CreateProperty
    @within RemoteProperty
    @private
    @param parent Instance -- The container the replication instance lives under.
    @param name string -- The unique name of the property.
    @param initialValue any? -- The starting global value (server only).
    @return Property -- The typed property handle for the current context.

    Creates (server) or resolves (client) the property and returns its wrapper.
    On the server a fresh `RemoteEvent` is built, parented, and seeded with
    `initialValue`; on the client the instance is located via `FindFirstChild`,
    falling back to `WaitForChild`. Results are cached by namespace and `name`, so
    repeated client calls return the same handle.
]=]
function RemoteProperty:CreateProperty(parent: Instance, name: string, initialValue: any?): Property<any>
    local key: string = `{parent.Name}/{name}`
    if not IS_SERVER and CreatedRemoteProperties[key] then return CreatedRemoteProperties[key] end

    local remoteEvent: RemoteEvent
    local property: Property<any>

    if IS_SERVER then
        remoteEvent = Instance.new("RemoteEvent")
        remoteEvent.Name = name
        remoteEvent.Parent = parent

        property = createServerProperty(remoteEvent, initialValue)
    else
        remoteEvent = ( parent:FindFirstChild(name) or parent:WaitForChild(name) ) :: RemoteEvent

        property = createClientProperty(remoteEvent, name)
    end

    CreatedRemoteProperties[key] = property

    return property
end

--[=[
    @method GetProperty
    @within RemoteProperty
    @param key string -- The property's `namespace/name`.
    @return Property? -- The existing property handle, or `nil` if none has been created.

    Looks up an already-created property from the local cache. Returns
    `nil` if [RemoteProperty:CreateProperty] hasn't been called for that key in
    this context yet.
]=]
function RemoteProperty:GetProperty(key: string): Property<any>?
    return CreatedRemoteProperties[key]
end


return RemoteProperty
