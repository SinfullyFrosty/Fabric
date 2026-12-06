--[=[
    @class RemoteSignal
    @tag Network

    A thin, typed wrapper around a `RemoteEvent` for fire-and-forget messaging.

    A `RemoteSignal` carries no state — unlike [RemoteProperty], it does not
    remember the last value. It simply relays events between server and client.
    The server can push to a single player (`FireFor`), to everyone (`FireAll`),
    or to a filtered subset (`FireFiltered`); the client pushes up with `Fire`.

    Each side exposes the receiving signal it actually needs and nothing else:
    listen on `OnServerSignal` (server) or `OnClientSignal` (client). The two
    handles are different shapes — server-only and client-only members are
    absent in the wrong context rather than erroring.

    :::caution
    As with any remote, never trust client-fired data: validate everything that
    arrives on `OnServerSignal` before acting on it.
    :::
]=]--

-- // SERVICES
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local IS_SERVER = RunService:IsServer()

local NetworkTypes = require(ReplicatedStorage.Types.Tether)

-- // TYPES
--[=[
    @interface ServerSignal
    @within RemoteSignal
    .Name string -- The name of the underlying `RemoteEvent`.
    .FireFor (player: Player, ...) -> () -- Send to a single player.
    .FireAll (...) -> () -- Broadcast to every player.
    .FireFiltered (filter: (player: Player) -> boolean, ...) -> () -- Send to players that pass the filter.
    .OnServerSignal PlayerSignal -- Fires with `(player, ...)` when a client fires up.

    The handle returned by [RemoteSignal:CreateSignal] on the **server**. It can
    only send downward and listen for client traffic.
]=]--

--[=[
    @interface ClientSignal
    @within RemoteSignal
    .Fire (...) -> () -- Send up to the server.
    .OnClientSignal Signal -- Fires with `(...)` when the server fires down.

    The handle returned by [RemoteSignal:CreateSignal] on the **client**. It can
    only send upward and listen for server traffic.
]=]--
export type ServerSignal<T...> = NetworkTypes.ServerSignal<T...>
export type ClientSignal<T...> = NetworkTypes.ClientSignal<T...>

local RemoteSignal = {}

--[=[
    @method CreateSignal
    @within RemoteSignal
    @private
    @param parent Instance -- The container the `RemoteEvent` lives under.
    @param name string -- The unique name of the signal.
    @return ServerSignal | ClientSignal -- The handle for the current context.

    Creates (server) or resolves (client) the signal and returns its wrapper.
    On the server a fresh `RemoteEvent` is built, named, and parented; on the
    client the instance is located via `FindFirstChild`, falling back to
    `WaitForChild`. Returns a [ServerSignal] on the server and a [ClientSignal]
    on the client.
]=]
function RemoteSignal:CreateSignal(parent: Instance, name: string)

    local remoteEvent: RemoteEvent
    local wrappedRemoteEvent = {}

    if IS_SERVER then
        remoteEvent = Instance.new("RemoteEvent")
        remoteEvent.Name = name
        remoteEvent.Parent = parent
           
        --[=[
            @method FireFor
            @within RemoteSignal
            @server
            @param client Player -- The player to send to.
            @param ... any -- The arguments to deliver to that client.

            Fires the signal for a single player. Only that client's
            [RemoteSignal:OnClientSignal] receives the arguments.
        ]=]
        function wrappedRemoteEvent:FireFor(client: Player, ...:any)
            remoteEvent:FireClient(client, ...)
        end

        --[=[
            @method FireAll
            @within RemoteSignal
            @server
            @param ... any -- The arguments to broadcast.

            Fires the signal for every connected player at once. Each client's
            [RemoteSignal:OnClientSignal] receives the same arguments.
        ]=]
        function wrappedRemoteEvent:FireAll(...:any)
            remoteEvent:FireAllClients(...)
        end

        --[=[
            @method FireFiltered
            @within RemoteSignal
            @server
            @param shouldFireForPlayer (player: Player) -> boolean -- Predicate run per player; return `true` to send.
            @param ... any -- The arguments to deliver to players that pass the filter.

            Fires the signal only for players the predicate accepts. Each current
            player is tested with `shouldFireForPlayer`, and those returning
            `true` receive the arguments on their [RemoteSignal:OnClientSignal].
        ]=]
        function wrappedRemoteEvent:FireFiltered(shouldFireForPlayer: (player: Player) -> (boolean), ...:any)
            for _, player in Players:GetPlayers() do
                if not shouldFireForPlayer(player) then continue end -- Filtered

                remoteEvent:FireClient(player, ...)
            end
        end

        --[=[
            @method FireForEach
            @within RemoteSignal
            @server
            @param players {Player} -- The players to fire the signal for.
            @param ... any -- The arguments to deliver to players that pass the filter.

            Fires the signal only for players in list.
        ]=]
        function wrappedRemoteEvent:FireForEach(players: {Player}, ...:any)
            for _, player in players do
                remoteEvent:FireClient(player, ...)
            end
        end

        --[=[
            @prop OnServerSignal PlayerSignal
            @within RemoteSignal
            @server

            Fires with `(player, ...)` whenever a client calls
            [RemoteSignal:Fire]. The firing player is always passed as the first
            argument. Validate any client-supplied arguments before trusting them.
        ]=]--
        wrappedRemoteEvent.OnServerSignal = remoteEvent.OnServerEvent

        return wrappedRemoteEvent :: ServerSignal<...any>
    else
        remoteEvent = ( parent:FindFirstChild(name) or parent:WaitForChild(name) ) :: RemoteEvent

        --[=[
            @method Fire
            @within RemoteSignal
            @client
            @param ... any -- The arguments to send to the server.

            Fires the signal up to the server. The arguments arrive on the
            server's [RemoteSignal:OnServerSignal], prefixed with the firing
            player.
        ]=]
        function wrappedRemoteEvent:Fire(...:any)
            remoteEvent:FireServer(...)
        end

        --[=[
            @prop OnClientSignal Signal
            @within RemoteSignal
            @client

            Fires with `(...)` whenever the server sends to this client via
            [RemoteSignal:FireFor], [RemoteSignal:FireAll], or
            [RemoteSignal:FireFiltered].
        ]=]--
        wrappedRemoteEvent.OnClientSignal = remoteEvent.OnClientEvent

        return wrappedRemoteEvent :: ClientSignal<...any>
    end
end

return RemoteSignal