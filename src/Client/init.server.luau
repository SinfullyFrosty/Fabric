-- // SERVICES
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // VARIABLES
local Framework = require(ReplicatedStorage.Framework.Fabric)


local function InitClient()

    -- Load Controllers
    for _, module in script.Controllers:GetChildren() do
        require(module)
    end

    -- Start framework
    Framework:Init():andThen(function()
        print("[Framework Client] Loaded all Controllers!")
    end)
end; InitClient()
