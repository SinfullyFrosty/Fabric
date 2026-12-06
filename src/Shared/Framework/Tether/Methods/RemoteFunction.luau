--[=[
    @class RemoteFunction
    @tag Network

    A thin, type-safe wrapper around Roblox's `RemoteFunction` instance.

    `RemoteFunction` represents a **two-way, yielding** request/response channel:
    the caller blocks until the other side returns a value. Use it when you need
    a reply (querying server state, validating an action). For fire-and-forget
    messaging, reach for a signal instead.

    The shape you get back from [RemoteFunction:CreateFunction] depends on where
    you call it:

    - On the **server** you receive a [ServerFunction] — bind a handler with
      `BindFunction` and call clients with `GetClientAsync`.
    - On the **client** you receive a [ClientFunction] — invoke the server with
      `GetAsync` and (rarely) answer the server with `BindClientFunction`.

    :::warning Trust the client, never
    `OnServerInvoke` runs with whatever arguments the client sends. Always
    validate them inside your bound function before acting on them.
    :::
]=]--

-- // SERVICES
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local IS_SERVER = RunService:IsServer()

-- // REQUIREs
local NetworkTypes = require(ReplicatedStorage.Types.Tether)

-- // TYPES
--[=[
    @interface ServerFunction
    @within RemoteFunction
    .Name string -- The name of the underlying `RemoteFunction` instance.
    .BindFunction (func: (player: Player, T...) -> R...) -> () -- Registers the handler invoked when a client calls in.
    .GetClientAsync (player: Player, T...) -> R... -- Invokes a specific client and yields for its reply.

    The server-side handle returned by [RemoteFunction:CreateFunction].
]=]--
export type ServerFunction<T..., R...> = NetworkTypes.ServerFunction<T..., R...>

--[=[
    @interface ClientFunction
    @within RemoteFunction
    .GetAsync (T...) -> R... -- Invokes the server and yields for its reply.
    .BindClientFunction (func: (T...) -> R...) -> () -- Registers the handler invoked when the server calls in.

    The client-side handle returned by [RemoteFunction:CreateFunction].
]=]--
export type ClientFunction<T..., R...> = NetworkTypes.ClientFunction<T..., R...>

local RemoteFunction = {}


--[=[
    @method BindFunction
    @within RemoteFunction
    @server
    @param func (player: Player, T...) -> R... -- The handler to run when a client invokes the server.

    Sets the server's `OnServerInvoke` callback. The handler receives the calling
    `Player` followed by the client's arguments, and whatever it returns is sent
    back as the reply. Only one handler may be bound at a time — binding again
    replaces the previous one.

    :::caution
    The handler yields the calling client until it returns. Keep it fast, and
    validate every argument: the client controls them.
    :::
]=]

--[=[
    @method GetClientAsync
    @within RemoteFunction
    @server
    @yields
    @param player Player -- The client to invoke.
    @param ... T... -- Arguments forwarded to the client's bound handler.
    @return R... -- Whatever the client returns.

    Invokes `player`'s client handler and yields until it replies. Use sparingly:
    a malicious or disconnecting client can stall or never return, so prefer
    server-authoritative flows where possible.
]=]

--[=[
    @method GetAsync
    @within RemoteFunction
    @client
    @yields
    @param ... T... -- Arguments forwarded to the server's bound handler.
    @return R... -- Whatever the server returns.

    Invokes the server and yields until it replies. This is the everyday way a
    client asks the server for something.
]=]

--[=[
    @method BindClientFunction
    @within RemoteFunction
    @client
    @param func (T...) -> R... -- The handler to run when the server invokes this client.

    Sets the client's `OnClientInvoke` callback, used to answer a server-side
    [GetClientAsync] call. Rarely needed — most traffic flows client → server.
]=]

--[=[
    @method CreateFunction
    @within RemoteFunction
    @private
    @param parent Instance -- The container the `RemoteFunction` instance lives under.
    @param name string -- The name of the `RemoteFunction` instance.
    @return ServerFunction | ClientFunction -- A [ServerFunction] on the server, a [ClientFunction] on the client.

    Creates (server) or resolves (client) the underlying `RemoteFunction` instance
    and returns the appropriate typed wrapper for the current context. On the
    server the instance is built and parented; on the client it is located via
    `FindFirstChild`, falling back to `WaitForChild` if it hasn't replicated yet.
]=]
function RemoteFunction:CreateFunction(parent: Instance, name: string)
    local remoteFunction: RemoteFunction
    local wrappedRemoteFunctions = {}

    if IS_SERVER then
        remoteFunction = Instance.new("RemoteFunction")
        remoteFunction.Name = name
        remoteFunction.Parent = parent  

        function wrappedRemoteFunctions:BindFunction(func: (player: Player, ...any) -> ...any)
            remoteFunction.OnServerInvoke = func
        end

        function wrappedRemoteFunctions:GetClientAsync(player: Player, ...: any): ...any
            return remoteFunction:InvokeClient(player, ...)
        end 

        return wrappedRemoteFunctions :: ServerFunction<(...any), (...any)>
    else
        remoteFunction = ( parent:FindFirstChild(name) or parent:WaitForChild(name) ) :: RemoteFunction

        function wrappedRemoteFunctions:GetAsync(...: any): ...any
            return remoteFunction:InvokeServer(...)
        end

        function wrappedRemoteFunctions:BindClientFunction(func: (...any) -> ...any)
            remoteFunction.OnClientInvoke = func
        end

        return wrappedRemoteFunctions :: ClientFunction<(...any), (...any)>
    end
end

return RemoteFunction