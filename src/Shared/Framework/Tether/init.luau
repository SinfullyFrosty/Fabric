--[=[
	@class Tether
	@tag Framework

	The framework's networking layer — a thin, type-safe abstraction over Roblox
	remotes, grouped into named namespaces.

	Each service gets its own **network namespace** (a folder under
	`ReplicatedStorage.Network`) created for it by the framework via
	[Tether.new]. Within a namespace you create three kinds of communication
	primitives:

	- [RemoteSignal] — fire-and-forget, one-way events.
	- [RemoteFunction] — two-way, yielding request/response calls.
	- [RemoteProperty] — a replicated, server-owned value clients can observe.

	The server **creates** these primitives (`CreateSignal`, `CreateProperty`,
	`CreateFunction`); the client **resolves** the matching ones by name through
	[Tether.GetNetwork] (`GetSignal`, `GetFunction`, `GetProperty`).

	:::info
	Namespace creation is driven by the framework during startup — you should not
	call [Tether.new] yourself.
	:::
]=]--

-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- // VARIABLES
local IS_SERVER = RunService:IsServer()

local Methods = script.Methods
local RemoteSignal = require(Methods.RemoteSignal)
local RemoteProperty = require(Methods.RemoteProperty)
local RemoteFunction = require(Methods.RemoteFunction)


-- // TYPES
export type RemoteProperty<T> = RemoteProperty.Property<T>

--[=[
    @type Method RemoteSignal | RemoteFunction | RemoteProperty
    @within Tether

    Any of the three communication primitives a namespace can hold.
]=]--
export type ServerNetwork = {
    CreateSignal: (self: ServerNetwork, name: string) -> RemoteSignal.ServerSignal<...any>,
    CreateProperty: (self: ServerNetwork, name: string, initial: any) -> RemoteProperty.ServerProperty<any>,
    CreateFunction: (self: ServerNetwork, name: string) -> RemoteFunction.ServerFunction<(...any), (...any)>,

    GetProperty: (self: ServerNetwork, name: string) -> RemoteProperty.Property<any>,
}

export type ClientNetworkGetter = {
    GetSignal: (self: ClientNetworkGetter, name: string) -> RemoteSignal.ClientSignal<...any>,
    GetFunction: (self: ClientNetworkGetter, name: string) -> RemoteFunction.ClientFunction<(...any), (...any)>,
    GetProperty: (self: ClientNetworkGetter, name: string) -> RemoteProperty.ClientProperty<any>   
}

export type ServerNetworkGetter = {
    GetProperty: (self: ServerNetworkGetter, name: string) -> RemoteProperty<any>?  
}

local Network = {}

if IS_SERVER then
    --[=[
        @function new
        @within Tether
        @server
        @private
        @param namespace string -- The unique name for this network namespace.
        @return ServerNetwork -- A handle for creating primitives within the namespace.

        Creates a new network namespace: a folder under
        `ReplicatedStorage.Network` that scopes all the signals, properties, and
        functions a single service owns. Returns a [ServerNetwork] handle for
        populating it.

        :::caution
        Namespace names must be unique — creating one that already exists errors.
        This is handled by the framework during startup and should not be called
        directly.
        :::
    ]=]--
    function Network.new(namespace: string): ServerNetwork
        assert(IS_SERVER, `[Network]: cannot create new network {namespace} on client.`)
        assert(not ReplicatedStorage.Network:FindFirstChild(namespace), `[Network]: cannot create new network {namespace} as the network group has already been created.`)

        local folder
        folder = Instance.new("Folder")
        folder.Name = namespace
        folder.Parent = ReplicatedStorage.Network

        local public: ServerNetwork = {} :: ServerNetwork

        --[=[
            @method CreateSignal
            @server
            @within Tether
            @param name string -- The name of the signal, unique within this namespace.
            @return RemoteSignal -- The server-side signal handle.

            Creates a [RemoteSignal] in this namespace for one-way, fire-and-forget
            events. The client resolves the matching signal with
            [Tether:GetSignal].
        ]=]--
        function public:CreateSignal(name: string): RemoteSignal.ServerSignal<...any>
            local remoteSignal = RemoteSignal:CreateSignal(folder, name)
            return remoteSignal
        end

        --[=[
            @method CreateProperty
            @server
            @within Tether
            @param name string -- The name of the property, unique within this namespace.
            @param initialValue any -- The starting value replicated to clients.
            @return RemoteProperty -- The server-side property handle.

            Creates a [RemoteProperty] in this namespace: a server-owned value
            that replicates to clients. The client resolves the matching property
            with [Tether:GetProperty].
        ]=]--
        function public:CreateProperty(name: string, initialValue: any): RemoteProperty.ServerProperty<any>
            local remoteProperty = RemoteProperty:CreateProperty(folder, name, initialValue)
            return remoteProperty
        end

        --[=[
            @method CreateFunction
            @server
            @within Tether
            @param name string -- The name of the function, unique within this namespace.
            @return RemoteFunction -- The server-side function handle.

            Creates a [RemoteFunction] in this namespace for two-way, yielding
            request/response calls. The client resolves the matching function with
            [Tether:GetFunction].
        ]=]--
        function public:CreateFunction(name: string): RemoteFunction.ServerFunction<...any, ...any>
            local remoteFunction = RemoteFunction:CreateFunction(folder, name)
            return remoteFunction
        end

        return public
    end

    -- Server-side getter. Documented under the client branch's `GetNetwork` /
    -- `GetProperty` to avoid duplicate Moonwave entries; on the server only
    -- `GetProperty` is exposed (reads a property created in this context).
    function Network.GetNetwork(namespace: string): ServerNetworkGetter
        local public = {}

        function public:GetProperty(name: string): RemoteProperty.Property<any>?
            return RemoteProperty:GetProperty(`{namespace}/{name}`)
        end

        return public
    end

else
    --[=[
        @function GetNetwork
        @within Tether
        @param namespace string -- The name of the namespace to resolve.
        @return ClientNetworkGetter | ServerNetworkGetter -- A getter for the namespace's primitives.

        Resolves an existing network namespace by name and returns a getter for
        the primitives inside it. On the **client** the getter exposes
        `GetSignal`, `GetFunction`, and `GetProperty`; on the **server** it
        exposes only `GetProperty` (for reading a property created elsewhere).
    ]=]--
    function Network.GetNetwork(namespace: string): ClientNetworkGetter

        local public = {}

        --[=[
            @method GetFunction
            @client
            @within Tether
            @param name string -- The name of the function to resolve, as created on the server.
            @return RemoteFunction -- The client-side function handle.

            Resolves a [RemoteFunction] the server created with
            [Tether:CreateFunction] in this namespace. Yields on first access if
            the instance hasn't replicated yet.
        ]=]--
        function public:GetFunction(name: string): RemoteFunction.ClientFunction<...any, ...any>
            return RemoteFunction:CreateFunction(ReplicatedStorage.Network[namespace], name)
        end

        --[=[
            @method GetSignal
            @client
            @within Tether
            @param name string -- The name of the signal to resolve, as created on the server.
            @return RemoteSignal -- The client-side signal handle.

            Resolves a [RemoteSignal] the server created with
            [Tether:CreateSignal] in this namespace. Yields on first access if the
            instance hasn't replicated yet.
        ]=]--
        function public:GetSignal(name: string): RemoteSignal.ClientSignal<...any>
            return RemoteSignal:CreateSignal(ReplicatedStorage.Network[namespace], name)
        end

        --[=[
            @method GetProperty
            @within Tether
            @param name string -- The name of the property to resolve, as created on the server.
            @return RemoteProperty -- The property handle.

            Resolves a [RemoteProperty] the server created with
            [Tether:CreateProperty] in this namespace. Available from both the
            client and server getters; on the client it yields on first access if
            the instance hasn't replicated yet.
        ]=]--
        function public:GetProperty(name: string): RemoteProperty.ClientProperty<any>
            return RemoteProperty:CreateProperty(ReplicatedStorage.Network[namespace], name) :: RemoteProperty.ClientProperty<any>
        end

        return public
    end
end


local function OnRequired()
    if IS_SERVER then
        local comFolder = Instance.new("Folder")
        comFolder.Name = "Network"
        comFolder.Parent = ReplicatedStorage
    end
end; OnRequired()

return Network