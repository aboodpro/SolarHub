--!strict
local Arcane = {}

function Arcane.Init(Shared, UI, Modules)
    if type(Modules) ~= "table" then
        error("[Arcane] Feature modules are missing.")
    end

    local arcaneSessionId =
        tostring(os.clock()) .. "_" .. tostring(math.random(100000000, 999999999))
    local arcaneSessionActive = true
    local cleanups = {}

    if type(getgenv) == "function" then
        local env = getgenv()
        local previousCleanup = env.SolarHubArcaneCleanup

        if type(previousCleanup) == "function" then
            pcall(previousCleanup)
        end

        env.SolarHubArcaneSession = arcaneSessionId
    end

    local function isSessionActive()
        if not arcaneSessionActive then
            return false
        end

        if type(getgenv) ~= "function" then
            return true
        end

        return getgenv().SolarHubArcaneSession == arcaneSessionId
    end

    local function registerCleanup(fn)
        if type(fn) == "function" then
            table.insert(cleanups, fn)
        end
    end

    local function cleanupArcane()
        if not arcaneSessionActive then
            return
        end

        arcaneSessionActive = false

        for index = #cleanups, 1, -1 do
            pcall(cleanups[index])
        end

        table.clear(cleanups)

        if type(getgenv) == "function" then
            local env = getgenv()

            if env.SolarHubArcaneSession == arcaneSessionId then
                env.SolarHubArcaneSession = nil
            end

            if env.SolarHubArcaneCleanup == cleanupArcane then
                env.SolarHubArcaneCleanup = nil
            end
        end
    end

    -- Roblox renders at most 31 Highlights at once and silently drops the
    -- rest. Every ESP registers its Highlights here; the nearest ones stay
    -- enabled and the rest are switched off until they come into range,
    -- leaving a few slots for the game's own Highlights.
    local HIGHLIGHT_BUDGET = 28
    local trackedHighlights = setmetatable({}, {__mode = "k"})

    local function trackHighlight(highlight)
        if typeof(highlight) == "Instance" and highlight:IsA("Highlight") then
            trackedHighlights[highlight] = true
        end
    end

    task.spawn(function()
        local Players = game:GetService("Players")
        while isSessionActive() do
            task.wait(1)

            local player = Players.LocalPlayer
            local character = player and player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            local entries = {}

            for highlight in pairs(trackedHighlights) do
                if not highlight.Parent then
                    trackedHighlights[highlight] = nil
                elseif highlight.Adornee then
                    local adornee = highlight.Adornee
                    local ok, position = pcall(function()
                        if adornee:IsA("BasePart") then
                            return adornee.Position
                        end
                        return adornee:GetPivot().Position
                    end)
                    local distance = (ok and root and position)
                        and (root.Position - position).Magnitude
                        or math.huge
                    entries[#entries + 1] = {highlight = highlight, distance = distance}
                end
            end

            if #entries > HIGHLIGHT_BUDGET then
                table.sort(entries, function(a, b)
                    return a.distance < b.distance
                end)
            end

            for index, entry in ipairs(entries) do
                local shouldShow = index <= HIGHLIGHT_BUDGET
                if entry.highlight.Enabled ~= shouldShow then
                    entry.highlight.Enabled = shouldShow
                end
            end
        end
    end)

    local Context = {
        sessionId = arcaneSessionId,
        isSessionActive = isSessionActive,
        registerCleanup = registerCleanup,
        trackHighlight = trackHighlight,
    }

    if type(getgenv) == "function" then
        getgenv().SolarHubArcaneCleanup = cleanupArcane
    end

    if not Modules.Misc or type(Modules.Misc.Init) ~= "function" then
        cleanupArcane()
        error("[Arcane] ArcaneMisc module is missing or invalid.")
    end

    if not Modules.Farming or type(Modules.Farming.Init) ~= "function" then
        cleanupArcane()
        error("[Arcane] ArcaneFarming module is missing or invalid.")
    end

    Modules.Misc.Init(Shared, UI, Context)

    -- Wanted Criminal ESP lives in its own module. A failure there must not
    -- take down the rest of the Arcane features.
    if Modules.Wanted and type(Modules.Wanted.Init) == "function" then
        local ok, err = pcall(Modules.Wanted.Init, Shared, UI, Context)
        if not ok then
            warn("[Arcane] ArcaneWanted failed: " .. tostring(err))
        end
    end
    if Modules.Treasure and type(Modules.Treasure.Init) == "function" then
        local ok, err = pcall(Modules.Treasure.Init, Shared, UI, Context)
        if not ok then
            warn("[Arcane] ArcaneTreasure failed: " .. tostring(err))
        end
    end
    Modules.Farming.Init(Shared, UI, Context)

    if Modules.Tools and type(Modules.Tools.Init) == "function" then
        Modules.Tools.Init(Shared, UI, Context)
    end

    return true
end

return Arcane
