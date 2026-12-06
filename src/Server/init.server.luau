-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local Framework = require(ReplicatedStorage.Framework.Fabric)


local function InitServer()

    -- Load Services
    for _, module in script.Services:GetChildren() do
        require(module)
    end

    -- Start framework
    Framework:Init():andThen(function()
        print("[Framework Server] Loaded all Services!")
    end)
end; InitServer()
