-- Arcane Odyssey: Wanted Criminal ESP.
--
-- How the game marks a wanted criminal (confirmed from in-game target bars
-- such as "Durham, the Wanted Criminal" and the Arcane Odyssey wiki):
--   * The NPC's title is "Wanted Criminal" (Attributes.Title StringValue and
--     the Head.Overhead.Title label).
--   * Huntable NPCs sit on the bounty side of renown (Data.RenownType).
--   * A claimed Wanted Poster names its target ("Jorund's Wanted Poster").
--
-- Arcane moves enemies far from the player out of Workspace into
-- ReplicatedStorage.RS.UnloadEnemies and brings them back when the player
-- gets close, so criminals in that folder get a marker at their stored
-- position. Criminals in another sea are in another server and cannot be
-- seen at all.

local ArcaneWanted = {}

local function normalizeName(value)
    return (tostring(value or ""):lower():gsub("[^%w]+", ""))
end

local function getRoot(model)
    if not model:IsA("Model") then
        return nil
    end

    return model:FindFirstChild("HumanoidRootPart")
        or model.PrimaryPart
        or model:FindFirstChild("UpperTorso")
        or model:FindFirstChild("Torso")
        or model:FindFirstChild("Head")
end

local BOUNTY_RENOWN = {
    bounty = true,
    criminal = true,
    villain = true,
    lawbreaker = true,
    wanted = true,
    negative = true,
}

local ESP_COLOR = Color3.fromRGB(210, 45, 78)
local ESP_TEXT_COLOR = Color3.fromRGB(255, 105, 135)

function ArcaneWanted.Init(Shared, UI, Context)
    local Config = Shared.Config
    local isSessionActive = Context.isSessionActive
    local Players = game:GetService("Players")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")

    Config.ArcaneWantedCriminalESP = Config.ArcaneWantedCriminalESP == true
    if Config.ArcaneWantedCriminalNotify == nil then
        Config.ArcaneWantedCriminalNotify = true
    end

    local connections = {}
    local function track(connection)
        connections[#connections + 1] = connection
        return connection
    end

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

    -------------------------------------------------
    -- DETECTION
    -------------------------------------------------

    local function getTitle(model)
        local attributes = model:FindFirstChild("Attributes")
        local titleValue = attributes and attributes:FindFirstChild("Title")
        if titleValue and titleValue:IsA("StringValue") and titleValue.Value ~= "" then
            return titleValue.Value
        end

        local head = model:FindFirstChild("Head")
        local overhead = head and head:FindFirstChild("Overhead")
        local titleLabel = overhead and overhead:FindFirstChild("Title")
        if titleLabel and titleLabel:IsA("TextLabel") and titleLabel.Text ~= "" then
            return titleLabel.Text
        end

        local ok, attributeTitle = pcall(function()
            return model:GetAttribute("Title")
        end)
        if ok and attributeTitle ~= nil then
            return tostring(attributeTitle)
        end

        return nil
    end

    local function getRenownType(model)
        local dataFolder = model:FindFirstChild("Data")
        local renownValue = dataFolder and dataFolder:FindFirstChild("RenownType")
        if renownValue and renownValue:IsA("StringValue") then
            return renownValue.Value
        end
        return nil
    end

    local function getDisplayName(model)
        local attributes = model:FindFirstChild("Attributes")
        local displayValue = attributes and attributes:FindFirstChild("DisplayName")
        if displayValue and displayValue:IsA("StringValue") and displayValue.Value ~= "" then
            return displayValue.Value
        end

        local head = model:FindFirstChild("Head")
        local overhead = head and head:FindFirstChild("Overhead")
        local playerLabel = overhead and overhead:FindFirstChild("Player")
        if playerLabel and playerLabel:IsA("TextLabel") and playerLabel.Text ~= "" then
            return playerLabel.Text
        end

        return model.Name
    end

    -- Names from claimed Wanted Posters (tool ToolTip "<Name>'s Wanted Poster")
    -- and from open Bounty Book / bounty board posters.
    local posterNames = {}
    local posterList = {}
    local posterRefreshedAt = -math.huge

    local function addPosterName(rawName)
        local name = tostring(rawName or "")
        local cut = name:lower():find("wanted poster", 1, true)
        if cut then
            name = name:sub(1, cut - 1)
        end
        name = name:gsub("%s+$", "")
        if name:sub(-2) == "'s" then
            name = name:sub(1, -3)
        elseif name:sub(-4) == "\u{2019}s" then
            name = name:sub(1, -5)
        end
        name = name:gsub("^%s+", ""):gsub("%s+$", "")

        local key = normalizeName(name)
        if key ~= "" and key ~= "wantedposter" and not posterNames[key] then
            posterNames[key] = name
            posterList[#posterList + 1] = name
        end
    end

    local function refreshPosterNames(force)
        local now = os.clock()
        if not force and now - posterRefreshedAt < 2 then
            return
        end
        posterRefreshedAt = now
        posterNames = {}
        posterList = {}

        local function readTools(container)
            if not container then
                return
            end
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool")
                    and normalizeName(tool.Name):find("wantedposter", 1, true) then
                    local tip = tostring(tool.ToolTip or "")
                    if tip:lower():find("wanted poster", 1, true) then
                        addPosterName(tip)
                    end
                end
            end
        end

        local player = Shared.player
        if player then
            readTools(player:FindFirstChildOfClass("Backpack"))
            readTools(player.Character)
        end

        -- "CriminalPlr" is the player-poster variant and is skipped.
        if Shared.playerGui then
            for _, label in ipairs(Shared.playerGui:GetDescendants()) do
                if label:IsA("TextLabel")
                    and label.Name == "Criminal"
                    and label.Parent
                    and label.Parent.Name == "Poster"
                    and label.Visible then
                    addPosterName(label.Text)
                end
            end
        end
    end

    -- Returns the reason a model is a wanted criminal, or nil.
    local function getWantedReason(model)
        if not model or not model.Parent or not model:IsA("Model") then
            return nil
        end
        if Players:GetPlayerFromCharacter(model) then
            return nil
        end

        local title = getTitle(model)
        if title and normalizeName(title):find("wantedcriminal", 1, true) then
            return "title"
        end

        local renownType = getRenownType(model)
        if renownType and BOUNTY_RENOWN[normalizeName(renownType)] then
            return "renown"
        end

        refreshPosterNames(false)
        if next(posterNames) ~= nil then
            if posterNames[normalizeName(model.Name)]
                or posterNames[normalizeName(getDisplayName(model))] then
                return "poster"
            end
        end

        return nil
    end

    -------------------------------------------------
    -- MARKERS
    -------------------------------------------------

    local espFolder = Instance.new("Folder")
    espFolder.Name = "SolarWantedESP"
    markVisual(espFolder)
    espFolder.Parent = workspace

    -- targets[model] = { mode = "live" | "far", anchor, highlight, billboard, label }
    local targets = {}
    local notifiedNames = {}

    local function destroyTarget(model)
        local data = targets[model]
        if not data then
            return
        end
        for _, key in ipairs({"billboard", "highlight", "anchor"}) do
            if data[key] then
                pcall(function()
                    data[key]:Destroy()
                end)
            end
        end
        targets[model] = nil
    end

    local function destroyAllTargets()
        for model in pairs(targets) do
            destroyTarget(model)
        end
    end

    local function getStoredPosition(model)
        local root = getRoot(model)
        if root then
            return root.Position
        end

        local attributes = model:FindFirstChild("Attributes")
        local origin = attributes and attributes:FindFirstChild("Origin")
        if origin and origin:IsA("CFrameValue") then
            return origin.Value.Position
        end

        local ok, pivot = pcall(function()
            return model:GetPivot()
        end)
        if ok and pivot then
            return pivot.Position
        end
        return nil
    end

    local function createTarget(model, mode, position)
        local data = {mode = mode}

        local adornee
        if mode == "live" then
            adornee = getRoot(model)
        else
            local anchor = Instance.new("Part")
            anchor.Name = "SolarWantedCriminalAnchor"
            markVisual(anchor)
            anchor.Anchored = true
            anchor.CanCollide = false
            anchor.CanTouch = false
            anchor.CanQuery = false
            anchor.Transparency = 1
            anchor.Size = Vector3.new(4, 6, 4)
            anchor.CFrame = CFrame.new(position)
            anchor.Parent = espFolder
            data.anchor = anchor
            adornee = anchor
        end

        if not adornee then
            return
        end

        local highlight = Instance.new("Highlight")
        highlight.Name = "SolarWantedCriminalESP"
        markVisual(highlight)
        highlight.Adornee = mode == "live" and model or adornee
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = ESP_COLOR
        highlight.OutlineColor = ESP_TEXT_COLOR
        highlight.FillTransparency = 0.78
        highlight.OutlineTransparency = 0
        highlight.Parent = espFolder
        if Context.trackHighlight then
            Context.trackHighlight(highlight)
        end
        data.highlight = highlight

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "SolarWantedCriminalESPInfo"
        markVisual(billboard)
        billboard.Adornee = adornee
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = 0
        billboard.Size = UDim2.fromOffset(270, 76)
        billboard.StudsOffset = Vector3.new(0, 4.2, 0)
        billboard.Parent = Shared.playerGui
        data.billboard = billboard

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextColor3 = ESP_TEXT_COLOR
        label.TextStrokeTransparency = 0.2
        label.TextSize = 13
        label.TextWrapped = true
        label.Text = "WANTED CRIMINAL"
        label.Parent = billboard
        data.label = label

        targets[model] = data
    end

    -------------------------------------------------
    -- NOTIFICATIONS
    -------------------------------------------------

    local notifyGui = Instance.new("ScreenGui")
    notifyGui.Name = "SolarWantedNotifications"
    markVisual(notifyGui)
    notifyGui.ResetOnSpawn = false
    notifyGui.DisplayOrder = 999997
    notifyGui.IgnoreGuiInset = true
    notifyGui.Parent = Shared.playerGui

    local notifyHolder = Instance.new("Frame")
    notifyHolder.AnchorPoint = Vector2.new(1, 0)
    notifyHolder.Position = UDim2.new(1, -18, 0, 290)
    notifyHolder.Size = UDim2.fromOffset(330, 200)
    notifyHolder.BackgroundTransparency = 1
    notifyHolder.Parent = notifyGui

    local notifyLayout = Instance.new("UIListLayout")
    notifyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    notifyLayout.Padding = UDim.new(0, 8)
    notifyLayout.Parent = notifyHolder

    local function showCriminalNotification(name, distance)
        local frame = Instance.new("Frame")
        frame.Size = UDim2.fromOffset(320, 56)
        frame.BackgroundColor3 = Color3.fromRGB(20, 20, 27)
        frame.BackgroundTransparency = 0.05
        frame.BorderSizePixel = 0
        frame.Parent = notifyHolder
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

        local stroke = Instance.new("UIStroke")
        stroke.Color = ESP_COLOR
        stroke.Thickness = 1.5
        stroke.Parent = frame

        local title = Instance.new("TextLabel")
        title.BackgroundTransparency = 1
        title.Position = UDim2.fromOffset(12, 6)
        title.Size = UDim2.new(1, -24, 0, 22)
        title.Font = Enum.Font.GothamBold
        title.TextSize = 13
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextColor3 = ESP_TEXT_COLOR
        title.Text = "WANTED CRIMINAL: " .. tostring(name)
        title.Parent = frame

        local detail = Instance.new("TextLabel")
        detail.BackgroundTransparency = 1
        detail.Position = UDim2.fromOffset(12, 28)
        detail.Size = UDim2.new(1, -24, 0, 20)
        detail.Font = Enum.Font.Gotham
        detail.TextSize = 11
        detail.TextXAlignment = Enum.TextXAlignment.Left
        detail.TextColor3 = Color3.fromRGB(200, 200, 210)
        detail.Text = distance and ("Distance: %d studs"):format(distance) or "Distance: ?"
        detail.Parent = frame

        task.delay(8, function()
            if frame.Parent then
                frame:Destroy()
            end
        end)
    end

    -------------------------------------------------
    -- SCANNING
    -------------------------------------------------

    -- Models worth checking, from the folders Arcane actually uses:
    -- Workspace.Enemies.<Model>, Workspace.NPCs.<Folder>.<Model> and
    -- ReplicatedStorage.RS.UnloadEnemies.<Model>. Only two levels deep, so
    -- body parts are never walked.
    local function forEachCandidate(callback)
        local function visit(folder)
            if not folder then
                return
            end
            for _, child in ipairs(folder:GetChildren()) do
                if child:IsA("Model") then
                    callback(child)
                end
                -- Workspace.NPCs nests the character inside a record of the
                -- same name (NPCs.Warren.Warren), so look one level down too.
                if child:IsA("Model") or child:IsA("Folder") then
                    for _, grandchild in ipairs(child:GetChildren()) do
                        if grandchild:IsA("Model")
                            and grandchild:FindFirstChildOfClass("Humanoid") then
                            callback(grandchild)
                        end
                    end
                end
            end
        end

        visit(workspace:FindFirstChild("Enemies"))
        visit(workspace:FindFirstChild("NPCs"))
        local rs = ReplicatedStorage:FindFirstChild("RS")
        visit(rs and rs:FindFirstChild("UnloadEnemies"))
    end

    local found = {}

    local function refreshTargets()
        table.clear(found)
        forEachCandidate(function(model)
            if getWantedReason(model) then
                found[model] = true
            end
        end)

        for model in pairs(targets) do
            if not found[model] then
                destroyTarget(model)
            end
        end
        for model in pairs(found) do
            if not targets[model] then
                -- Created on the next update tick, which picks live/far mode.
                targets[model] = {mode = "pending"}
            end
        end
    end

    local function updateTargets()
        local playerRoot = getPlayerRoot()
        local count = 0

        -- Snapshot first: markers are destroyed and recreated below, and
        -- adding keys to a table while pairs() walks it is undefined.
        local snapshot = {}
        for model in pairs(targets) do
            snapshot[#snapshot + 1] = model
        end

        for _, model in ipairs(snapshot) do
            local data = targets[model]
            if not model.Parent then
                destroyTarget(model)
            else
                local liveRoot = model:IsDescendantOf(workspace) and getRoot(model)
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                local mode = liveRoot and "live" or "far"
                local position = liveRoot and liveRoot.Position or getStoredPosition(model)

                if mode == "live" and humanoid and humanoid.Health <= 0 then
                    destroyTarget(model)
                elseif not position then
                    destroyTarget(model)
                else
                    if data.mode ~= mode then
                        destroyTarget(model)
                        pcall(createTarget, model, mode, position)
                        data = targets[model]
                    end

                    if data and data.label then
                        count += 1
                        if data.anchor then
                            data.anchor.CFrame = CFrame.new(position)
                        end

                        local distance = playerRoot
                            and math.floor((playerRoot.Position - position).Magnitude)
                        local name = getDisplayName(model)
                        local lines = {"WANTED CRIMINAL", name}
                        if mode == "live" and humanoid then
                            lines[#lines + 1] = ("HP: %d/%d | STUDS: %s"):format(
                                math.floor(math.max(0, humanoid.Health)),
                                math.floor(math.max(0, humanoid.MaxHealth)),
                                distance and tostring(distance) or "?"
                            )
                        else
                            lines[#lines + 1] = ("STUDS: %s (far)"):format(
                                distance and tostring(distance) or "?"
                            )
                        end
                        data.label.Text = table.concat(lines, "\n")

                        local key = normalizeName(name)
                        if not notifiedNames[key] then
                            notifiedNames[key] = true
                            if Config.ArcaneWantedCriminalNotify then
                                pcall(showCriminalNotification, name, distance)
                            end
                        end
                    end
                end
            end
        end

        Shared.ArcaneWantedCount = count
    end

    -- React quickly when Arcane loads or unloads an enemy.
    local function watchFolder(folder)
        if not folder then
            return
        end
        track(folder.ChildAdded:Connect(function(child)
            if not Config.ArcaneWantedCriminalESP then
                return
            end
            task.delay(0.4, function()
                if child.Parent and child:IsA("Model")
                    and not targets[child]
                    and getWantedReason(child) then
                    targets[child] = {mode = "pending"}
                end
            end)
        end))
    end

    task.spawn(function()
        watchFolder(workspace:WaitForChild("Enemies", 30))
        local rs = ReplicatedStorage:WaitForChild("RS", 30)
        watchFolder(rs and rs:WaitForChild("UnloadEnemies", 30))
    end)

    task.spawn(function()
        local sinceRefresh = math.huge
        while isSessionActive() do
            task.wait(0.5)

            if Config.ArcaneWantedCriminalESP then
                sinceRefresh += 0.5
                if sinceRefresh >= 3 then
                    sinceRefresh = 0
                    local ok, err = pcall(refreshTargets)
                    if not ok then
                        warn("[SolarHub] Wanted Criminal scan failed: " .. tostring(err))
                    end
                end
                pcall(updateTargets)
            else
                sinceRefresh = math.huge
                if next(targets) ~= nil then
                    destroyAllTargets()
                end
                table.clear(notifiedNames)
                Shared.ArcaneWantedCount = 0
            end
        end
    end)

    -------------------------------------------------
    -- UI
    -------------------------------------------------

    local miscTab = UI.tabs and UI.tabs["Misc"]
    local section
    if miscTab and UI.createSection and UI.createToggle then
        section = UI.createSection(miscTab, "Wanted Criminal", 84)
        UI.createToggle(
            section,
            "Wanted Criminal Alerts",
            "Shows a popup when the Wanted Criminal ESP finds a new criminal.",
            "ArcaneWantedCriminalNotify",
            32
        )
    end

    -------------------------------------------------
    -- DEBUG (Developer Mode only)
    -------------------------------------------------

    local DEBUG_KEYWORDS = {
        "crim", "wanted", "bounty", "notor", "rival",
        "outlaw", "jail", "arrest", "prison", "villain",
    }

    local function findKeyword(value)
        local lowered = tostring(value or ""):lower()
        for _, keyword in ipairs(DEBUG_KEYWORDS) do
            if lowered:find(keyword, 1, true) then
                return keyword
            end
        end
        return nil
    end

    local function shortValue(value)
        local text = tostring(value)
        if #text > 80 then
            text = text:sub(1, 80) .. "..."
        end
        return (text:gsub("\n", " "))
    end

    local function describeModel(model, playerRoot)
        local lines = {}
        local function add(text)
            lines[#lines + 1] = "  " .. text
        end

        local humanoid = model:FindFirstChildOfClass("Humanoid")
        if humanoid then
            add(("HP = %d/%d"):format(math.floor(humanoid.Health), math.floor(humanoid.MaxHealth)))
        end
        add("Title = " .. tostring(getTitle(model) or "none"))
        add("RenownType = " .. tostring(getRenownType(model) or "none"))
        add("DisplayName = " .. tostring(getDisplayName(model)))

        local attributes = model:FindFirstChild("Attributes")
        if attributes then
            for _, child in ipairs(attributes:GetChildren()) do
                if child:IsA("ValueBase") then
                    local ok, value = pcall(function()
                        return child.Value
                    end)
                    add(("Attributes.%s = %s"):format(child.Name, ok and shortValue(value) or "?"))
                end
            end
        end

        local okAttrs, attrs = pcall(function()
            return model:GetAttributes()
        end)
        if okAttrs and type(attrs) == "table" then
            for key, value in pairs(attrs) do
                add(("Attr %s = %s"):format(tostring(key), shortValue(value)))
            end
        end

        local position = getStoredPosition(model)
        if position and playerRoot then
            add(("Distance = %d"):format(math.floor((playerRoot.Position - position).Magnitude)))
        end
        return lines
    end

    local function runDebug()
        local out = {}
        local function line(text)
            out[#out + 1] = tostring(text)
        end

        refreshPosterNames(true)
        local playerRoot = getPlayerRoot()
        local rs = ReplicatedStorage:FindFirstChild("RS")
        local unloadEnemies = rs and rs:FindFirstChild("UnloadEnemies")

        local inWorkspace, inUnload, all = 0, 0, {}
        local renownTally, titleTally = {}, {}
        forEachCandidate(function(model)
            local reason = getWantedReason(model)
            local unloaded = unloadEnemies and model:IsDescendantOf(unloadEnemies)
            if reason then
                if unloaded then
                    inUnload += 1
                else
                    inWorkspace += 1
                end
            end
            local renownType = tostring(getRenownType(model) or "none")
            renownTally[renownType] = (renownTally[renownType] or 0) + 1
            local title = getTitle(model)
            if title then
                titleTally[title] = (titleTally[title] or 0) + 1
            end
            all[#all + 1] = {model = model, reason = reason, unloaded = unloaded}
        end)

        local function tallyText(tally, limit)
            local parts = {}
            for key, count in pairs(tally) do
                parts[#parts + 1] = key .. "=" .. count
            end
            table.sort(parts)
            if limit and #parts > limit then
                local trimmed = {}
                for index = 1, limit do
                    trimmed[index] = parts[index]
                end
                trimmed[#trimmed + 1] = ("...(+%d more)"):format(#parts - limit)
                return table.concat(trimmed, ", ")
            end
            return table.concat(parts, ", ")
        end

        line("WANTED CRIMINAL DEBUG v5")
        line("PlaceId=" .. tostring(game.PlaceId) .. " | JobId=" .. tostring(game.JobId))
        line("ESP toggle=" .. tostring(Config.ArcaneWantedCriminalESP == true)
            .. " | markers=" .. tostring(Shared.ArcaneWantedCount or 0))
        line(("Wanted criminals found: in Workspace=%d | in RS.UnloadEnemies=%d"):format(
            inWorkspace, inUnload))
        line("Wanted poster names: " .. (#posterList > 0
            and table.concat(posterList, ", ") or "none"))
        line("Candidates checked: " .. #all
            .. " (UnloadEnemies " .. (unloadEnemies
                and tostring(#unloadEnemies:GetChildren()) or "missing") .. ")")
        line("RenownType counts: " .. tallyText(renownTally))
        line("Title counts: " .. tallyText(titleTally, 40))
        line("")

        if Shared.playerGui then
            local hits = 0
            for _, gui in ipairs(Shared.playerGui:GetDescendants()) do
                if hits >= 20 then
                    break
                end
                if (gui:IsA("TextLabel") or gui:IsA("TextButton"))
                    and gui.Text ~= ""
                    and not tostring(gui:GetFullName()):find("SolarHub", 1, true)
                    and findKeyword(gui.Text) then
                    if hits == 0 then
                        line("PLAYERGUI TEXT WITH CRIMINAL KEYWORDS:")
                    end
                    hits += 1
                    line("  " .. gui:GetFullName() .. " = " .. shortValue(gui.Text))
                end
            end
            if hits > 0 then
                line("")
            end
        end

        table.sort(all, function(a, b)
            return (a.reason and 0 or 1) < (b.reason and 0 or 1)
        end)

        local detailed = 0
        for _, entry in ipairs(all) do
            local model = entry.model
            local tag = entry.reason and ("[WANTED: " .. entry.reason .. "]")
                or (findKeyword(getTitle(model)) and "[SUSPECT]")
                or "[npc]"
            local where = entry.unloaded and "UNLOADED" or "LIVE"
            if entry.reason or tag == "[SUSPECT]" or detailed < 10 then
                if not entry.reason then
                    detailed += 1
                end
                line(("%s %s %s"):format(tag, where, model:GetFullName()))
                for _, detail in ipairs(describeModel(model, playerRoot)) do
                    line(detail)
                end
            end
        end

        return table.concat(out, "\n")
    end

    if miscTab and UI.createSection then
        local debugSection = UI.createSection(miscTab, "Wanted Criminal Debug", 230)

        local scanButton = Instance.new("TextButton")
        scanButton.Size = UDim2.new(1, -96, 0, 24)
        scanButton.Position = UDim2.fromOffset(10, 40)
        scanButton.BackgroundColor3 = Color3.fromRGB(38, 38, 48)
        scanButton.BorderSizePixel = 0
        scanButton.Text = "SCAN NPCs (WANTED DEBUG)"
        scanButton.TextColor3 = Color3.fromRGB(235, 235, 240)
        scanButton.Font = Enum.Font.GothamBold
        scanButton.TextSize = 10
        scanButton.Parent = debugSection
        Instance.new("UICorner", scanButton).CornerRadius = UDim.new(0, 8)

        local copyButton = Instance.new("TextButton")
        copyButton.Size = UDim2.fromOffset(70, 24)
        copyButton.Position = UDim2.new(1, -80, 0, 40)
        copyButton.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        copyButton.BorderSizePixel = 0
        copyButton.Text = "COPY"
        copyButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        copyButton.Font = Enum.Font.GothamBold
        copyButton.TextSize = 9
        copyButton.Parent = debugSection
        Instance.new("UICorner", copyButton).CornerRadius = UDim.new(0, 6)

        local debugBox = Instance.new("TextBox")
        debugBox.Position = UDim2.fromOffset(8, 72)
        debugBox.Size = UDim2.new(1, -16, 0, 150)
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
        debugBox.Text = "Press SCAN, then COPY."
        debugBox.Parent = debugSection
        Instance.new("UICorner", debugBox).CornerRadius = UDim.new(0, 7)

        local lastText = debugBox.Text
        local running = false

        scanButton.Activated:Connect(function()
            if running then
                return
            end
            running = true
            scanButton.Text = "SCANNING..."
            task.spawn(function()
                local ok, result = xpcall(runDebug, debug.traceback)
                lastText = ok and result or ("WANTED DEBUG ERROR\n" .. tostring(result))
                debugBox.Text = #lastText > 150000
                    and (lastText:sub(1, 150000) .. "\n\n[SHORTENED: press COPY for all]")
                    or lastText
                running = false
                if scanButton.Parent then
                    scanButton.Text = "SCAN NPCs (WANTED DEBUG)"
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

        -- Visible only in Developer Mode.
        local function applyDeveloperMode()
            debugSection.Visible = Config.SolarDeveloperMode == true
        end
        applyDeveloperMode()
        task.spawn(function()
            while isSessionActive() and debugSection.Parent do
                task.wait(0.5)
                applyDeveloperMode()
            end
        end)
    end

    -------------------------------------------------
    -- CLEANUP
    -------------------------------------------------

    Context.registerCleanup(function()
        for _, connection in ipairs(connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        table.clear(connections)
        destroyAllTargets()
        for _, instance in ipairs({espFolder, notifyGui}) do
            pcall(function()
                instance:Destroy()
            end)
        end
        Shared.ArcaneWantedCount = 0
    end)

    return true
end

return ArcaneWanted
