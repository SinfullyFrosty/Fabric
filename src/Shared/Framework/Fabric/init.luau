--!strict

--[=[
    @class Fabric
    @tag Framework
]=]

-- // SERVICES
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local IsServer = RunService:IsServer()

-- // REQUIRES
local Promise = require(ReplicatedStorage.Utilities.Promise)
local Network = require(ReplicatedStorage.Framework.Tether)

local Initiated: boolean = false

-- // Types
type FrameworkPackage<Class> = {
    OnInit: ((self: Class) -> ())?,
    OnStart: ((self: Class) -> ())?,
}

type ServerFrameworkPackage<Class> = {
    CreateNetwork: ((self: Class) -> ())?,
    Network: Network.ServerNetwork, --Network.Network,
}

type FrameworkDefinition<Class> = {
    Name: string,
    Class: Class
}

type StoredObject<Class> = {
    Object: Service<Class> | Controller<Class>,

    StartedPromise: Promise.Promise?,
    ResolveStarted: (() -> ())?,

    ObjectNotStarted: boolean?
}


export type Service<Class> = Class & FrameworkPackage<Class> & ServerFrameworkPackage<Class>
export type Controller<Class> = Class & FrameworkPackage<Class>

-- // STORAGE
local Services: {[string]: StoredObject<any>} = {}
local Controllers: {[string]: StoredObject<any>} = {}

-- // CONFIGS
local ON_SERVICE_CREATED: boolean = false
local ON_CONTROLLER_CREATED: boolean = false

local ON_OBJECT_INIT: boolean = false
local ON_OBJECT_STARTED: boolean = false

-- // MAIN
local Framework = {}
local ResolveFrameworkStarted: () -> ()

local FrameworkStartedPromise: Promise.Promise = Promise.new(function(resolve: () -> ())
    ResolveFrameworkStarted = resolve
end)

local function checkRequirements<Class>(frameworkObject: FrameworkDefinition<Class>):boolean?
    assert(frameworkObject.Class, `[Framework]: Failed to validate new framework. Framework object '{frameworkObject.Name}' did not pass a valid class through.`)
    assert(frameworkObject.Name, `[Framework]: Failed to validate new framework. Framework object 'unknown' did not pass a name through.`)
    assert(typeof(frameworkObject.Name) == "string", `[Framework]: Failed to validate new framework. Framework object '{frameworkObject.Name}' is not a valid name. (Must be string type)`)
    return true
end

--[=[
    @within Fabric
    @server
    @param service FrameworkDefinition<Class> -- The service definition containing a `Name` and `Class`.
    @return Class -- The registered service class.

    Registers a new service with the framework. Services are server-only objects
    whose `OnInit`, `CreateNetwork`, and `OnStart` lifecycle methods are invoked
    during [Fabric:Init]. Errors if called on the client or if the definition
    fails validation.
]=]
function Framework:CreateService<Class>(service: FrameworkDefinition<Class>): Class
    -- // Guards
    assert(IsServer, `[Framework]: Failed to construct new service. Cannot call CreateService for '{service.Name}' on client.`)
    assert(checkRequirements(service))

    if ON_SERVICE_CREATED then print(`[Framework]: Created new service '{service.Name}'`) end

    -- // Store
    Services[service.Name] = {Object = service.Class, ObjectNotStarted = true} :: StoredObject<Class>

    return service.Class
end

--[=[
    @within Fabric
    @client
    @param controller FrameworkDefinition<Class> -- The controller definition containing a `Name` and `Class`.
    @return Class -- The registered controller class.

    Registers a new controller with the framework. Controllers are client-only
    objects whose `OnInit` and `OnStart` lifecycle methods are invoked during
    [Fabric:Init]. Errors if called on the server or if the definition fails
    validation.
]=]
function Framework:CreateController<Class>(controller: FrameworkDefinition<Class>): Class
    assert(not IsServer, `[Framework]: Failed to construct a new controller. Cannot call CreateController for '{controller.Name}' on server.`)
    assert(checkRequirements(controller))

    if ON_CONTROLLER_CREATED then print(`[Framework]: Created new controller '{controller.Name}'`) end

    -- // Store
    Controllers[controller.Name] = {Object = controller.Class, ObjectNotStarted = true} :: StoredObject<Class>

    return controller.Class
end

--[=[
    @within Fabric
    @server
    @param serviceName string -- The name of the service to wait on.
    @return Promise -- A promise that resolves once the named service has started.

    Returns a promise that resolves when the given service has finished its
    `OnStart` lifecycle step. If the service has already started, a resolved
    promise is returned immediately. Errors if called on the client or if the
    service name is invalid or unregistered.
]=]
function Framework:GetServiceStartedPromiseFor(serviceName: string): Promise.Promise
    assert(IsServer, `[Framework]: Failed to get service started promise. Cannot call GetServiceStartedPromiseFor for '{serviceName}' on client.`)
    assert(serviceName, `[Framework]: Failed to get service started promise. Service name argument was empty.`)
    assert(typeof(serviceName) == "string", `[Framework]: Failed to get service started promise. Service argument '{serviceName}' is not a valid name.`)
    assert(Services[serviceName], `[Framework]: Failed to get service started promise. Service '{serviceName}' is not a valid service.`)

    local serviceTable: StoredObject<any> = Services[serviceName]
    if not serviceTable.ObjectNotStarted then return Promise.resolve() end

    if not serviceTable.StartedPromise then
        serviceTable.StartedPromise = Promise.new(function(resolve: () -> ())
            serviceTable.ResolveStarted = resolve
        end)
    end

    return serviceTable.StartedPromise :: Promise.Promise
end

--[=[
    @within Fabric
    @client
    @param controllerName string -- The name of the controller to wait on.
    @return Promise -- A promise that resolves once the named controller has started.

    Returns a promise that resolves when the given controller has finished its
    `OnStart` lifecycle step. If the controller has already started, a resolved
    promise is returned immediately. Errors if called on the server or if the
    controller name is invalid or unregistered.
]=]
function Framework:GetControllerStartedPromiseFor(controllerName: string): Promise.Promise
    assert(not IsServer, `[Framework]: Failed to get controller started promise. Cannot call GetControllerStartedPromiseFor for '{controllerName}' on server.`)
    assert(controllerName, `[Framework]: Failed to get controller started promise. Controller name argument was empty.`)
    assert(typeof(controllerName) == "string", `[Framework]: Failed to get controller started promise. Controller argument '{controllerName}' is not a valid name.`)
    assert(Controllers[controllerName], `[Framework]: Failed to get controller started promise. Controller '{controllerName}' is not a valid controller.`)

    local controllerTable: StoredObject<any> = Controllers[controllerName]
    if not controllerTable.ObjectNotStarted then return Promise.resolve() end

    if not controllerTable.StartedPromise then
        controllerTable.StartedPromise = Promise.new(function(resolve: () -> ())
            controllerTable.ResolveStarted = resolve
        end)
    end

    return controllerTable.StartedPromise :: Promise.Promise    
end

--[=[
    @within Fabric
    @return Promise -- A promise that resolves once the framework has fully started.

    Returns a promise that resolves once the framework has completed its full
    init, network creation, and start cycle. If the framework has already
    started, a resolved promise is returned immediately.
]=]
function Framework:OnFrameworkStarted(): Promise.Promise
    if FrameworkStartedPromise:getStatus() == "Resolved" then 
        return Promise.resolve()
    else
        return FrameworkStartedPromise
    end
end

--[=[
    @within Fabric
    @return Promise -- Resolves with a load-time message, or rejects with an error string.

    Boots the framework. Runs every registered object through its lifecycle in
    order: `OnInit` (parallel, non-yielding), `CreateNetwork` (server only), then
    `OnStart` (sequential, may yield). On the client, this yields until the
    server has signalled that its services have started. Rejects if the framework
    has already been initiated or if any lifecycle step throws.

    :::note
    Objects are stored in a dictionary keyed by name, so `OnInit` and `OnStart`
    run in no guaranteed order between objects. If one object depends on
    another having started, wait on it with [Fabric:GetServiceStartedPromiseFor]
    or [Fabric:GetControllerStartedPromiseFor] instead of relying on order.
    :::
]=]
function Framework:Init(): Promise.Promise
    return Promise.new(function(resolve: (string) -> (), reject: (string) -> ())
        if Initiated then return reject("Framework has already been initiated") end
        Initiated = true

        -- // Wait for server to finish init before client start
        if not IsServer then
            if not script:GetAttribute("ServicesStarted") then script:GetAttributeChangedSignal("ServicesStarted"):Wait() end
        end

        local timeStamp: number = os.clock()

        local FrameworkObjects: {[string]: StoredObject<any>} = if IsServer then Services else Controllers

        -- // Does not Yield
        local init: () -> Promise.Promise = Promise.promisify(function() 
            -- // Get all objects and create an init promise
            local promises: {Promise.Promise} = {}
            for frameworkName: string, frameworkObject: StoredObject<any> in FrameworkObjects do
                local onInit: ((any) -> ())? = frameworkObject.Object.OnInit -- Used to fix type issues
                if not onInit then continue end -- // If no OnInit has been declared, then skip
                table.insert(promises, Promise.try(function()
                    local loadTime: number = os.clock()
                    onInit(frameworkObject.Object)

                    if ON_OBJECT_INIT then print(`[Framework]: Finished initializing '{frameworkName}' in {os.clock() - loadTime}s`) end
                end))
            end

            return Promise.all(promises)
        end)

        -- // Does not Yield
        local createNetwork: () -> Promise.Promise = Promise.promisify(function()
            if not IsServer then return end
            local promises: {Promise.Promise} = {}
            for frameworkName: string, frameworkObject: StoredObject<any> in FrameworkObjects do
                (frameworkObject.Object :: Service<any>).Network = Network.new(frameworkName)
                if not (frameworkObject.Object :: Service<any>).CreateNetwork then continue end
                table.insert(promises, Promise.try(function()
                    (frameworkObject.Object :: Service<any>):CreateNetwork()
                end))
            end

            return Promise.all(promises)
        end)

        -- // Yield
        local start: () -> Promise.Promise = Promise.promisify(function()
            for frameworkName: string, frameworkObject: StoredObject<any> in FrameworkObjects do
                local onStart: ((any) -> ())? = frameworkObject.Object.OnStart -- Used to fix type issues
                if onStart then
                    local loadTime: number = os.clock()
                    onStart(frameworkObject.Object)
                    if ON_OBJECT_STARTED then print(`[Framework]: Finished starting '{frameworkName}' in {os.clock() - loadTime}s`) end
                end -- // If no OnStart has been declared, then skip

                frameworkObject.ObjectNotStarted = false
                if frameworkObject.ResolveStarted then frameworkObject.ResolveStarted() end
            end
        end)

        -- // Run
        return init():andThen(createNetwork):andThen(start):andThen(function() 
            -- // Wrap up
            if IsServer then script:SetAttribute("ServicesStarted", true) end

            ResolveFrameworkStarted()
            resolve(`Finished loading in {os.clock() - timeStamp}s`)
        end):catch(function(err: string)
            return reject(err)
        end)
    end)
end


return Framework