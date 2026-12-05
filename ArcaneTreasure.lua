-- Arcane Odyssey: Treasure Chart locator.
--
-- A Treasure Chart is a Tool. Per the game wiki the buried treasure sits on
-- one specific Part, and digging anywhere on that Part with a Shovel brings
-- it up. This module looks inside the chart the player carries for data that
-- points at that Part or position (an ObjectValue, a Vector3/CFrame value or
-- attribute) and marks it in green with the distance in studs.
--
-- If the chart only holds text, nothing is guessed: the panel says so, and
-- SCAN CHART copies everything about the chart so the reader can be built
-- from what the game really stores.

local ArcaneTreasure = {}

local function normalizeName(value)
    return (tostring(value or ""):lower():gsub("[^%w]+", ""))
end

local GREEN = Color3.fromRGB(60, 230, 110)

local function isChartTool(tool)
    if not tool or not tool:IsA("Tool") then
        return false
    end
    local name = normalizeName(tool.Name)
    local tip = normalizeName(tool.ToolTip)
    return name:find("chart", 1, true) ~= nil
        or tip:find("treasurechart", 1, true) ~= nil
end

function ArcaneTreasure.Init(Shared, UI, Context)
    local Config = Shared.Config
    local isSessionActive = Context.isSessionActive

    Config.ArcaneTreasureChartESP = Config.ArcaneTreasureChartESP == true

    local function markVisual(instance)
        pcall(function()
            if type(getgenv) == "function" then
                instance:SetAttribute(
                    "SolarHubSessionToken",
                    tostring(getgenv().SolarHubLoaderSession or "")
                )
            end
        end)
    end

    local function getPlayerRoot()
        local character = Shared.player and Shared.player.Character
        return character and character:FindFirstChild("HumanoidRootPart")
    end

    local function getChartTools()
        local tools = {}
        local player = Shared.player
        for _, container in ipairs({
            player and player:FindFirstChildOfClass("Backpack"),
            player and player.Character,
        }) do
            if container then
                for _, child in ipairs(container:GetChildren()) do
                    if isChartTool(child) then
                        tools[#tools + 1] = child
                    end
                end
            end
        end
        return tools
    end

    -------------------------------------------------
    -- FIND THE TREASURE SPOT IN A CHART
    -------------------------------------------------

    -- Returns {part = BasePart?, position = Vector3, source = string} or nil.
    local function findChartTarget(tool)
        local objects = {tool}
        for _, descendant in ipairs(tool:GetDescendants()) do
            objects[#objects + 1] = descendant
        end

        for _, object in ipairs(objects) do
            if object:IsA("ObjectValue") then
                local value = object.Value
                if value and value:IsA("BasePart") and value:IsDescendantOf(workspace) then
                    return {part = value, position = value.Position,
                        source = "ObjectValue " .. object.Name}
                end
                if value and value:IsA("Model") and value:IsDescendantOf(workspace) then
                    local ok, pivot = pcall(function()
                        return value:GetPivot()
                    end)
                    if ok then
                        return {position = pivot.Position, source = "ObjectValue " .. object.Name}
                    end
                end
            elseif object:IsA("Vector3Value") then
                return {position = object.Value, source = "Vector3Value " .. object.Name}
            elseif object:IsA("CFrameValue") then
                return {position = object.Value.Position, source = "CFrameValue " .. object.Name}
            end

            local ok, attributes = pcall(function()
                return object:GetAttributes()
            end)
            if ok and type(attributes) == "table" then
                for key, value in pairs(attributes) do
                    if typeof(value) == "Vector3" then
                        return {position = value, source = "Attribute " .. tostring(key)}
                    elseif typeof(value) == "CFrame" then
                        return {position = value.Position, source = "Attribute " .. tostring(key)}
                    end
                end
            end
        end

        return nil
    end

    -------------------------------------------------
    -- GREEN MARKER
    -------------------------------------------------

    local folder = Instance.new("Folder")
    folder.Name = "SolarTreasureChartESP"
    markVisual(folder)
    folder.Parent = workspace

    -- markers[tool] = {zone, highlight, billboard, label}
    local markers = {}

    local function destroyMarker(tool)
        local data = markers[tool]
        if not data then
            return
        end
        for _, key in ipairs({"billboard", "highlight", "zone"}) do
            if data[key] then
                pcall(function()
                    data[key]:Destroy()
                end)
            end
        end
        markers[tool] = nil
    end

    local function destroyAllMarkers()
        for tool in pairs(markers) do
            destroyMarker(tool)
        end
    end

    local function createMarker(tool, target)
        -- Cover the whole dig Part when we have it, otherwise a 12-stud pad.
        local size = Vector3.new(12, 1, 12)
        local cframe = CFrame.new(target.position)
        if target.part then
            size = target.part.Size + Vector3.new(0.4, 0.4, 0.4)
            cframe = target.part.CFrame
        end

        local zone = Instance.new("Part")
        zone.Name = "SolarTreasureEstimatedDigArea"
        markVisual(zone)
        zone.Anchored = true
        zone.CanCollide = false
        zone.CanTouch = false
        zone.CanQuery = false
        zone.CastShadow = false
        zone.Material = Enum.Material.Neon
        zone.Color = GREEN
        zone.Transparency = 0.55
        zone.Size = size
        zone.CFrame = cframe
        zone.Parent = folder

        local highlight = Instance.new("Highlight")
        highlight.Name = "SolarTreasureChartMarker"
        markVisual(highlight)
        highlight.Adornee = zone
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = GREEN
        highlight.OutlineColor = GREEN
        highlight.FillTransparency = 0.6
        highlight.OutlineTransparency = 0
        highlight.Parent = folder
        if Context.trackHighlight then
            Context.trackHighlight(highlight)
        end

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "SolarTreasureChartInfo"
        markVisual(billboard)
        billboard.Adornee = zone
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = 0
        billboard.Size = UDim2.fromOffset(260, 50)
        billboard.StudsOffset = Vector3.new(0, 5, 0)
        billboard.Parent = Shared.playerGui

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextColor3 = GREEN
        label.TextStrokeTransparency = 0.15
        label.TextSize = 14
        label.TextWrapped = true
        label.Text = "TREASURE"
        label.Parent = billboard

        markers[tool] = {zone = zone, highlight = highlight, billboard = billboard, label = label}
    end

    -------------------------------------------------
    -- UI
    -------------------------------------------------

    local miscTab = UI.tabs and UI.tabs["Misc"]
    local statusLabel

    if miscTab and UI.createSection and UI.createToggle then
        local section = UI.createSection(miscTab, "Treasure Chart", 380)
        UI.createToggle(
            section,
            "Treasure Chart ESP",
            "Marks your Treasure Chart's dig spot in green with its distance.",
            "ArcaneTreasureChartESP",
            32
        )

        statusLabel = Instance.new("TextLabel")
        statusLabel.Size = UDim2.new(1, -20, 0, 30)
        statusLabel.Position = UDim2.fromOffset(10, 80)
        statusLabel.BackgroundTransparency = 1
        statusLabel.Font = Enum.Font.Gotham
        statusLabel.TextSize = 9
        statusLabel.TextWrapped = true
        statusLabel.TextXAlignment = Enum.TextXAlignment.Left
        statusLabel.TextColor3 = Color3.fromRGB(150, 150, 160)
        statusLabel.Text = "Chart: turn the ESP on while carrying a Treasure Chart."
        statusLabel.Parent = section

        local scanButton = Instance.new("TextButton")
        scanButton.Size = UDim2.new(1, -186, 0, 24)
        scanButton.Position = UDim2.fromOffset(10, 114)
        scanButton.BackgroundColor3 = Color3.fromRGB(38, 38, 48)
        scanButton.BorderSizePixel = 0
        scanButton.Text = "SCAN CHART"
        scanButton.TextColor3 = Color3.fromRGB(235, 235, 240)
        scanButton.Font = Enum.Font.GothamBold
        scanButton.TextSize = 10
        scanButton.Parent = section
        Instance.new("UICorner", scanButton).CornerRadius = UDim.new(0, 8)

        local copyButton = Instance.new("TextButton")
        copyButton.Size = UDim2.fromOffset(70, 24)
        copyButton.Position = UDim2.new(1, -80, 0, 114)
        copyButton.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        copyButton.BorderSizePixel = 0
        copyButton.Text = "COPY"
        copyButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        copyButton.Font = Enum.Font.GothamBold
        copyButton.TextSize = 9
        copyButton.Parent = section
        Instance.new("UICorner", copyButton).CornerRadius = UDim.new(0, 6)

        local debugBox = Instance.new("TextBox")
        debugBox.Position = UDim2.fromOffset(8, 146)
        debugBox.Size = UDim2.new(1, -16, 0, 226)
        debugBox.BackgroundColor3 = Color3.fromRGB(8, 8, 11)
        debugBox.BorderSizePixel = 0
        debugBox.ClearTextOnFocus = false
        debugBox.MultiLine = true
        debugBox.TextEditable = false
        debugBox.TextWrapped = false
        debugBox.TextXAlignment = Enum.TextXAlignment.Left
        debugBox.TextYAlignment = Enum.TextYAlignment.Top
        debugBox.Font = Enum.Font.Code
        debugBox.TextSize = 9
        debugBox.TextColor3 = Color3.fromRGB(220, 220, 225)
        debugBox.Text = "1) Carry the Treasure Chart and press SCAN CHART.\n"
            .. "2) Press LISTEN 30s, then open/read/use the chart and walk/dig.\n"
            .. "3) Press COPY and send the text."

        local listenButton = Instance.new("TextButton")
        listenButton.Size = UDim2.fromOffset(82, 24)
        listenButton.Position = UDim2.new(1, -170, 0, 114)
        listenButton.BackgroundColor3 = Color3.fromRGB(38, 70, 48)
        listenButton.BorderSizePixel = 0
        listenButton.Text = "LISTEN 30s"
        listenButton.TextColor3 = Color3.fromRGB(235, 255, 240)
        listenButton.Font = Enum.Font.GothamBold
        listenButton.TextSize = 9
        listenButton.Parent = section
        Instance.new("UICorner", listenButton).CornerRadius = UDim.new(0, 8)
        debugBox.Parent = section
        Instance.new("UICorner", debugBox).CornerRadius = UDim.new(0, 7)

        local lastText = debugBox.Text
        local scanText, listenText = "", ""
        local running = false

        local KEYWORDS = {"chart", "treasure", "buried", "dig", "shovel", "elevation"}
        local function hasKeyword(value)
            local lowered = tostring(value or ""):lower()
            for _, keyword in ipairs(KEYWORDS) do
                if lowered:find(keyword, 1, true) then
                    return true
                end
            end
            return false
        end

        local function short(value)
            local text = tostring(value):gsub("\n", " | ")
            if #text > 300 then
                text = text:sub(1, 300) .. "..."
            end
            return text
        end

        local function describeValue(object)
            local ok, value = pcall(function()
                return object.Value
            end)
            if not ok then
                return "?"
            end
            if typeof(value) == "Instance" then
                local position = ""
                if value:IsA("BasePart") then
                    position = (" @ %.1f, %.1f, %.1f"):format(
                        value.Position.X, value.Position.Y, value.Position.Z)
                end
                return value:GetFullName() .. position
            end
            return short(value)
        end

        local function runScan()
            local out = {}
            local function line(text)
                out[#out + 1] = tostring(text)
            end

            local root = getPlayerRoot()
            line("TREASURE CHART DEBUG v1")
            line("PlaceId=" .. tostring(game.PlaceId))
            if root then
                line(("Player position: %.1f, %.1f, %.1f"):format(
                    root.Position.X, root.Position.Y, root.Position.Z))
            end

            local player = Shared.player
            line("")
            line("ALL TOOLS:")
            for _, container in ipairs({
                player and player:FindFirstChildOfClass("Backpack"),
                player and player.Character,
            }) do
                if container then
                    for _, child in ipairs(container:GetChildren()) do
                        if child:IsA("Tool") then
                            line(("  %s | ToolTip=%s | chart=%s"):format(
                                child.Name, short(child.ToolTip), tostring(isChartTool(child))))
                        end
                    end
                end
            end

            for _, tool in ipairs(getChartTools()) do
                line("")
                line("CHART TOOL: " .. tool:GetFullName())
                local target = findChartTarget(tool)
                line("  Exact target found: " .. (target
                    and (("%s @ %.1f, %.1f, %.1f"):format(target.source,
                        target.position.X, target.position.Y, target.position.Z))
                    or "NO"))
                local objects = {tool}
                for _, descendant in ipairs(tool:GetDescendants()) do
                    objects[#objects + 1] = descendant
                end
                for _, object in ipairs(objects) do
                    local relative = object == tool and "(tool)"
                        or object:GetFullName():sub(#tool:GetFullName() + 2)
                    local detail = object.ClassName
                    if object:IsA("ValueBase") then
                        detail ..= " = " .. describeValue(object)
                    elseif object:IsA("TextLabel") or object:IsA("TextButton")
                        or object:IsA("TextBox") then
                        detail ..= " text = " .. short(object.Text)
                    elseif object:IsA("BasePart") then
                        detail ..= (" @ %.1f, %.1f, %.1f"):format(
                            object.Position.X, object.Position.Y, object.Position.Z)
                    end
                    line("  " .. relative .. " : " .. detail)
                    local ok, attributes = pcall(function()
                        return object:GetAttributes()
                    end)
                    if ok and type(attributes) == "table" then
                        for key, value in pairs(attributes) do
                            line(("    Attr %s (%s) = %s"):format(
                                tostring(key), typeof(value), short(value)))
                        end
                    end
                end
            end
            if #getChartTools() == 0 then
                line("")
                line("NO TREASURE CHART FOUND in Backpack or Character.")
            end

            line("")
            line("PLAYER DATA WITH CHART KEYWORDS:")
            if player then
                local count = 0
                for _, object in ipairs(player:GetDescendants()) do
                    if count >= 120 then
                        break
                    end
                    if not object:IsDescendantOf(Shared.playerGui)
                        and (hasKeyword(object.Name)
                            or (object:IsA("StringValue") and hasKeyword(object.Value))) then
                        count += 1
                        line("  " .. object:GetFullName() .. " : " .. object.ClassName
                            .. (object:IsA("ValueBase") and (" = " .. describeValue(object)) or ""))
                    end
                end
                local ok, attributes = pcall(function()
                    return player:GetAttributes()
                end)
                if ok then
                    for key, value in pairs(attributes) do
                        if hasKeyword(key) then
                            line(("  Player Attr %s = %s"):format(tostring(key), short(value)))
                        end
                    end
                end
            end

            line("")
            line("PLAYERGUI TEXT WITH CHART KEYWORDS (open the chart first):")
            if Shared.playerGui then
                local count = 0
                for _, gui in ipairs(Shared.playerGui:GetDescendants()) do
                    if count >= 120 then
                        break
                    end
                    if (gui:IsA("TextLabel") or gui:IsA("TextButton"))
                        and gui.Text ~= ""
                        and not gui:GetFullName():find("SolarHub", 1, true)
                        and hasKeyword(gui.Text .. " " .. gui.Name) then
                        count += 1
                        line("  " .. gui:GetFullName() .. " = " .. short(gui.Text))
                    end
                end
            end

            line("")
            line("REPLICATEDSTORAGE NAMES WITH CHART KEYWORDS:")
            local count = 0
            for _, object in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
                if count >= 200 then
                    break
                end
                if hasKeyword(object.Name) then
                    count += 1
                    line("  " .. object.ClassName .. " " .. object:GetFullName())
                end
            end

            line("")
            line("WORKSPACE NAMES WITH CHART KEYWORDS:")
            count = 0
            for index, object in ipairs(workspace:GetDescendants()) do
                if index % 800 == 0 then
                    task.wait()
                end
                if count >= 200 then
                    break
                end
                if hasKeyword(object.Name)
                    and not object.Name:find("^Solar") then
                    count += 1
                    local where = ""
                    if object:IsA("BasePart") then
                        where = (" @ %.1f, %.1f, %.1f"):format(
                            object.Position.X, object.Position.Y, object.Position.Z)
                    end
                    line("  " .. object.ClassName .. " " .. object:GetFullName() .. where)
                end
            end

            line("")
            line("OTHER TOOLS (full contents, max 60 lines each):")
            for _, container in ipairs({
                player and player:FindFirstChildOfClass("Backpack"),
                player and player.Character,
            }) do
                if container then
                    for _, tool in ipairs(container:GetChildren()) do
                        if tool:IsA("Tool") and not isChartTool(tool) then
                            line("  TOOL " .. tool.Name)
                            local ok, attributes = pcall(function()
                                return tool:GetAttributes()
                            end)
                            if ok then
                                for key, value in pairs(attributes) do
                                    line(("    Attr %s (%s) = %s"):format(
                                        tostring(key), typeof(value), short(value)))
                                end
                            end
                            for index, object in ipairs(tool:GetDescendants()) do
                                if index > 60 then
                                    line("    ...")
                                    break
                                end
                                local detail = object.ClassName
                                if object:IsA("ValueBase") then
                                    detail ..= " = " .. describeValue(object)
                                elseif object:IsA("TextLabel") then
                                    detail ..= " text = " .. short(object.Text)
                                end
                                line("    " .. object:GetFullName():sub(#tool:GetFullName() + 2)
                                    .. " : " .. detail)
                            end
                        end
                    end
                end
            end

            line("")
            line("REMOTES (all RemoteEvent/RemoteFunction names):")
            local remoteNames = {}
            for _, object in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
                if object:IsA("RemoteEvent") or object:IsA("RemoteFunction")
                    or object:IsA("UnreliableRemoteEvent") then
                    remoteNames[#remoteNames + 1] = object:GetFullName()
                end
            end
            table.sort(remoteNames)
            for index, name in ipairs(remoteNames) do
                if index > 300 then
                    line("  ...")
                    break
                end
                line("  " .. name)
            end

            line("")
            line("CLIENT MODULES WITH CHART KEYWORDS (require + keys):")
            local moduleCount = 0
            local moduleObjects = {}
            for _, rootObject in ipairs({
                game:GetService("ReplicatedStorage"),
                game:GetService("ReplicatedFirst"),
                player and player:FindFirstChild("PlayerScripts"),
            }) do
                if rootObject then
                    for _, object in ipairs(rootObject:GetDescendants()) do
                        if object:IsA("ModuleScript") and hasKeyword(object.Name) then
                            moduleObjects[#moduleObjects + 1] = object
                        end
                    end
                end
            end
            for _, object in ipairs(moduleObjects) do
                if moduleCount >= 15 then
                    break
                end
                do
                    moduleCount += 1
                    line("  MODULE " .. object:GetFullName())
                    local ok, result = pcall(function()
                        return require(object)
                    end)
                    if not ok then
                        line("    require failed: " .. short(result))
                    elseif type(result) == "table" then
                        local keyCount = 0
                        for key, value in pairs(result) do
                            keyCount += 1
                            if keyCount > 40 then
                                line("    ...")
                                break
                            end
                            local preview = type(value) == "table" and "{table}" or short(value)
                            line(("    %s (%s) = %s"):format(
                                tostring(key), typeof(value), preview))
                        end
                    else
                        line("    returns " .. typeof(result) .. " " .. short(result))
                    end
                end
            end

            return table.concat(out, "\n")
        end

        -------------------------------------------------
        -- LISTEN: record what the server sends while
        -- the chart is opened, read and used
        -------------------------------------------------

        local function serialize(value, depth, seen)
            depth = depth or 0
            seen = seen or {}
            local kind = typeof(value)
            if kind == "Vector3" then
                return ("V3(%.1f, %.1f, %.1f)"):format(value.X, value.Y, value.Z), true
            elseif kind == "CFrame" then
                return ("CF(%.1f, %.1f, %.1f)"):format(
                    value.Position.X, value.Position.Y, value.Position.Z), true
            elseif kind == "Instance" then
                local text = value:GetFullName()
                local interesting = value:IsA("BasePart") or value:IsA("Model")
                if value:IsA("BasePart") then
                    text ..= (" @ %.1f, %.1f, %.1f"):format(
                        value.Position.X, value.Position.Y, value.Position.Z)
                end
                return "<" .. value.ClassName .. " " .. text .. ">", interesting
            elseif kind == "string" then
                return ("%q"):format(#value > 300 and (value:sub(1, 300) .. "...") or value),
                    hasKeyword(value)
            elseif kind == "table" then
                if seen[value] or depth >= 4 then
                    return "{...}", false
                end
                seen[value] = true
                local parts = {}
                local interesting = false
                local count = 0
                for key, item in pairs(value) do
                    count += 1
                    if count > 25 then
                        parts[#parts + 1] = "..."
                        break
                    end
                    local text, flag = serialize(item, depth + 1, seen)
                    interesting = interesting or flag or hasKeyword(key)
                    parts[#parts + 1] = tostring(key) .. "=" .. text
                end
                return "{" .. table.concat(parts, ", ") .. "}", interesting
            end
            return tostring(value), false
        end

        local listening = false

        local function runListen(seconds)
            local log = {}
            local counts = {}
            local connections = {}
            local startedAt = os.clock()
            local function add(text)
                if #log < 400 then
                    log[#log + 1] = ("[%5.1fs] %s"):format(os.clock() - startedAt, text)
                end
            end
            local function watch(signal, fn)
                local ok, connection = pcall(function()
                    return signal:Connect(fn)
                end)
                if ok and connection then
                    connections[#connections + 1] = connection
                end
            end

            for _, object in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
                if object:IsA("RemoteEvent") or object:IsA("UnreliableRemoteEvent") then
                    local name = object:GetFullName()
                    local unreliable = object:IsA("UnreliableRemoteEvent")
                    watch(object.OnClientEvent, function(...)
                        counts[name] = (counts[name] or 0) + 1
                        local args = table.pack(...)
                        local parts = {}
                        local interesting = hasKeyword(name)
                        for index = 1, args.n do
                            local text, flag = serialize(args[index])
                            parts[#parts + 1] = text
                            interesting = interesting or flag
                        end
                        -- Unreliable events are usually movement spam; only
                        -- keep them when they carry something chart-like.
                        if interesting or (not unreliable and counts[name] <= 3) then
                            add("REMOTE " .. name .. " (" .. table.concat(parts, ", ") .. ")")
                        end
                    end)
                end
            end

            local player = Shared.player
            if player then
                watch(player.DescendantAdded, function(object)
                    if not object:IsDescendantOf(Shared.playerGui) then
                        add("PLAYER+ " .. object:GetFullName() .. " : " .. object.ClassName
                            .. (object:IsA("ValueBase") and (" = " .. describeValue(object)) or ""))
                    end
                end)
                watch(player.AttributeChanged, function(key)
                    add("PLAYER ATTR " .. tostring(key) .. " = "
                        .. short(player:GetAttribute(key)))
                end)
            end

            for _, tool in ipairs(getChartTools()) do
                watch(tool.AttributeChanged, function(key)
                    add("CHART ATTR " .. tostring(key) .. " = " .. short(tool:GetAttribute(key)))
                end)
                watch(tool.DescendantAdded, function(object)
                    add("CHART+ " .. object:GetFullName() .. " : " .. object.ClassName)
                end)
                watch(tool.Activated, function()
                    add("CHART USED (Activated) " .. tool.Name)
                end)
            end

            if Shared.playerGui then
                local seenText = {}
                local function logText(gui)
                    if (gui:IsA("TextLabel") or gui:IsA("TextButton"))
                        and gui.Text ~= ""
                        and not seenText[gui.Text]
                        and not gui:GetFullName():find("SolarHub", 1, true) then
                        seenText[gui.Text] = true
                        add("GUI " .. gui:GetFullName() .. " = " .. short(gui.Text))
                    end
                end
                watch(Shared.playerGui.DescendantAdded, function(gui)
                    task.defer(logText, gui)
                end)
                for _, gui in ipairs(Shared.playerGui:GetDescendants()) do
                    if gui:IsA("TextLabel") or gui:IsA("TextButton") then
                        watch(gui:GetPropertyChangedSignal("Text"), function()
                            if gui.Visible then
                                logText(gui)
                            end
                        end)
                    end
                end
            end

            watch(workspace.DescendantAdded, function(object)
                if hasKeyword(object.Name) and not object.Name:find("^Solar") then
                    local where = ""
                    if object:IsA("BasePart") then
                        where = (" @ %.1f, %.1f, %.1f"):format(
                            object.Position.X, object.Position.Y, object.Position.Z)
                    end
                    add("WORKSPACE+ " .. object.ClassName .. " " .. object:GetFullName() .. where)
                end
            end)

            for remaining = seconds, 1, -1 do
                if not isSessionActive() then
                    break
                end
                if listenButton.Parent then
                    listenButton.Text = ("LISTEN %ds"):format(remaining)
                end
                task.wait(1)
            end

            for _, connection in ipairs(connections) do
                pcall(function()
                    connection:Disconnect()
                end)
            end

            local out = {"TREASURE CHART LISTEN v1 (" .. seconds .. "s)", ""}
            out[#out + 1] = "REMOTE EVENT COUNTS:"
            local names = {}
            for name in pairs(counts) do
                names[#names + 1] = name
            end
            table.sort(names, function(a, b)
                return counts[a] > counts[b]
            end)
            for _, name in ipairs(names) do
                out[#out + 1] = ("  %4d  %s"):format(counts[name], name)
            end
            out[#out + 1] = ""
            out[#out + 1] = "EVENTS:"
            for _, text in ipairs(log) do
                out[#out + 1] = "  " .. text
            end
            if #log == 0 then
                out[#out + 1] = "  (nothing recorded)"
            end
            return table.concat(out, "\n")
        end

        scanButton.Activated:Connect(function()
            if running then
                return
            end
            running = true
            scanButton.Text = "SCANNING..."
            task.spawn(function()
                local ok, result = xpcall(runScan, debug.traceback)
                scanText = ok and result or ("TREASURE DEBUG ERROR\n" .. tostring(result))
                lastText = listenText ~= "" and (scanText .. "\n\n" .. listenText) or scanText
                debugBox.Text = #lastText > 150000
                    and (lastText:sub(1, 150000) .. "\n\n[SHORTENED: press COPY for all]")
                    or lastText
                running = false
                if scanButton.Parent then
                    scanButton.Text = "SCAN CHART"
                end
            end)
        end)

        listenButton.Activated:Connect(function()
            if listening then
                return
            end
            listening = true
            debugBox.Text = "LISTENING 30s... open the chart, read it, use it, walk around."
            task.spawn(function()
                local ok, result = xpcall(runListen, debug.traceback, 30)
                listenText = ok and result or ("LISTEN ERROR\n" .. tostring(result))
                lastText = scanText ~= "" and (scanText .. "\n\n" .. listenText) or listenText
                debugBox.Text = #lastText > 150000
                    and (lastText:sub(1, 150000) .. "\n\n[SHORTENED: press COPY for all]")
                    or lastText
                listening = false
                if listenButton.Parent then
                    listenButton.Text = "LISTEN 30s"
                end
            end)
        end)

        copyButton.Activated:Connect(function()
            local success = false
            if type(setclipboard) == "function" then
                success = pcall(setclipboard, lastText)
            elseif type(toclipboard) == "function" then
                success = pcall(toclipboard, lastText)
            end
            copyButton.Text = success and "COPIED" or "COPY FAIL"
            task.delay(1.2, function()
                if copyButton.Parent then
                    copyButton.Text = "COPY"
                end
            end)
        end)
    end

    local function setStatus(text)
        if statusLabel then
            statusLabel.Text = text
        end
    end

    -------------------------------------------------
    -- UPDATE LOOP
    -------------------------------------------------

    task.spawn(function()
        while isSessionActive() do
            task.wait(0.5)

            if not Config.ArcaneTreasureChartESP then
                destroyAllMarkers()
            else
                local tools = getChartTools()
                local current = {}
                for _, tool in ipairs(tools) do
                    current[tool] = true
                end
                for tool in pairs(markers) do
                    if not current[tool] then
                        destroyMarker(tool)
                    end
                end

                if #tools == 0 then
                    setStatus("Chart: no Treasure Chart in your backpack.")
                else
                    local root = getPlayerRoot()
                    local found = 0
                    for _, tool in ipairs(tools) do
                        local ok, target = pcall(findChartTarget, tool)
                        target = ok and target or nil
                        if target then
                            found += 1
                            local data = markers[tool]
                            if data and target.part and data.zone.CFrame ~= target.part.CFrame then
                                destroyMarker(tool)
                                data = nil
                            end
                            if not data then
                                pcall(createMarker, tool, target)
                                data = markers[tool]
                            end
                            if data then
                                local distance = root
                                    and math.floor((root.Position - target.position).Magnitude)
                                data.label.Text = ("TREASURE\n%s studs"):format(
                                    distance and tostring(distance) or "?")
                            end
                        else
                            destroyMarker(tool)
                        end
                    end

                    if found > 0 then
                        setStatus(("Chart: %d treasure spot(s) marked in green."):format(found))
                    else
                        setStatus("Chart: this chart has no exact location data. "
                            .. "Press SCAN CHART and send the result.")
                    end
                end
            end
        end
        destroyAllMarkers()
    end)

    Context.registerCleanup(function()
        destroyAllMarkers()
        pcall(function()
            folder:Destroy()
        end)
    end)

    return true
end

return ArcaneTreasure
