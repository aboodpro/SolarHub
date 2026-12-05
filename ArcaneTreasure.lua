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
    -- TREASURE CHART SOLVER
    --
    -- A Treasure Chart only stores text: per spot a StringValue
    -- TextN with children ISN (island) and DIR (compass direction),
    -- and the sentence carries distance from the island center,
    -- ground type and height. The buried treasure sits on a map
    -- Part, so we read the island's Parts and keep the ones that
    -- match every clue, then mark that area in green.
    -------------------------------------------------

    local solver = {}

    solver.DIRECTIONS = {
        n = 0, nne = 22.5, ne = 45, ene = 67.5,
        e = 90, ese = 112.5, se = 135, sse = 157.5,
        s = 180, ssw = 202.5, sw = 225, wsw = 247.5,
        w = 270, wnw = 292.5, nw = 315, nnw = 337.5,
    }
    solver.DIRECTION_WORDS = {
        north = "n", south = "s", east = "e", west = "w",
        northeast = "ne", northwest = "nw", southeast = "se", southwest = "sw",
    }
    -- Sector half-width: 16-point compass (11.25) plus a small margin.
    solver.ANGLE_TOLERANCE = 17

    -- Distance from the center as a fraction of the island's extent in
    -- that direction. Bands overlap on purpose.
    solver.DISTANCE_BANDS = {
        near = {0, 0.38},
        mid = {0.22, 0.78},
        far = {0.6, 1.2},
    }
    -- Height between the island's lowest (0) and highest (1) ground.
    solver.HEIGHT_BANDS = {
        sea = {0, 0.14},
        low = {0, 0.4},
        mid = {0.25, 0.7},
        high = {0.5, 1.01},
    }
    solver.GROUND_MATERIALS = {
        sand = {Sand = true, Sandstone = true},
        snow = {Snow = true, Glacier = true, Ice = true},
        ground = {Grass = true, LeafyGrass = true, Ground = true, Mud = true},
    }
    -- Group names the map uses for ground pieces (e.g. "Fragmentable.Grass").
    solver.GROUND_NAMES = {
        sand = {"sand", "beach"},
        snow = {"snow", "ice", "glacier"},
        ground = {"grass", "ground", "dirt", "soil"},
    }
    -- Never something you dig in.
    solver.EXCLUDED_MATERIALS = {
        Wood = true, WoodPlanks = true, Metal = true, DiamondPlate = true,
        CorrodedMetal = true, Glass = true, Neon = true, ForceField = true,
        Fabric = true, Brick = true, Foil = true, Water = true, Plaster = true,
        Cardboard = true, Carpet = true, Leather = true, Rubber = true,
        RoofShingles = true, ClayRoofTiles = true, CeramicTiles = true,
    }

    function solver.parseDirection(text)
        local letters = {}
        for word in tostring(text or ""):lower():gmatch("%a+") do
            local short = solver.DIRECTION_WORDS[word]
            if short then
                letters[#letters + 1] = short
            end
        end
        local key = table.concat(letters)
        return solver.DIRECTIONS[key] and key or nil
    end

    function solver.parseClue(text)
        local lowered = tostring(text or ""):lower()
        local clue = {distance = {}, height = {}, ground = {}}

        if lowered:find("few paces", 1, true) or lowered:find("slightly", 1, true)
            or lowered:find("not too far", 1, true) or lowered:find("%f[%a]short%f[%A]")
            or lowered:find("close to the center", 1, true)
            or lowered:find("near the center", 1, true) then
            clue.distance.near = true
        end
        if lowered:find("midway", 1, true) or lowered:find("halfway", 1, true)
            or lowered:find("half way", 1, true) or lowered:find("middle", 1, true) then
            clue.distance.mid = true
        end
        if lowered:find("%f[%a]edge%f[%A]") or lowered:find("far ", 1, true)
            or lowered:find("outskirt", 1, true) or lowered:find("furthest", 1, true)
            or lowered:find("farthest", 1, true) or lowered:find("border", 1, true)
            or lowered:find("boundary", 1, true) or lowered:find("coast", 1, true) then
            clue.distance.far = true
        end

        if lowered:find("sea level", 1, true) or lowered:find("water level", 1, true) then
            clue.height.sea = true
        end
        if lowered:find("%f[%a]low%f[%A]") or lowered:find("%f[%a]lower%f[%A]") then
            clue.height.low = true
        end
        if lowered:find("moderate", 1, true) or lowered:find("medium", 1, true)
            or lowered:find("mid%-height") or lowered:find("average height", 1, true) then
            clue.height.mid = true
        end
        if lowered:find("high", 1, true) or lowered:find("perched", 1, true)
            or lowered:find("cliff", 1, true) or lowered:find("peak", 1, true)
            or lowered:find("summit", 1, true) or lowered:find("above the terrain", 1, true) then
            clue.height.high = true
        end

        if lowered:find("sand", 1, true) then
            clue.ground.sand = true
        end
        if lowered:find("snow", 1, true) or lowered:find("%f[%a]ice%f[%A]") then
            clue.ground.snow = true
        end
        if lowered:find("in the ground", 1, true) or lowered:find("grass", 1, true)
            or lowered:find("dirt", 1, true) or lowered:find("soil", 1, true) then
            clue.ground.ground = true
        end
        return clue
    end

    -- Every spot of a chart: {index, text, island, direction}.
    function solver.readChartSpots(tool)
        local spots = {}
        for index = 1, 10 do
            local value = tool:FindFirstChild("Text" .. index)
            if value and value:IsA("StringValue") and value.Value ~= "" then
                local isn = value:FindFirstChild("ISN")
                local dir = value:FindFirstChild("DIR")
                spots[#spots + 1] = {
                    index = index,
                    value = value,
                    text = value.Value,
                    island = isn and isn.Value or "",
                    direction = dir and dir.Value or "",
                }
            end
        end
        return spots
    end

    local function splitOptions(text)
        local options = {}
        local rest = tostring(text or "")
        while true do
            local first, last = rest:lower():find("%s+or%s+")
            if not first then
                break
            end
            options[#options + 1] = rest:sub(1, first - 1)
            rest = rest:sub(last + 1)
        end
        options[#options + 1] = rest
        return options
    end

    -- The chart tool holds every spot from the start (Text1..TextN), but
    -- they must be dug in order. The game's chart window
    -- (PlayerGui.TreasureChartGui) only shows the spots reached so far,
    -- so the current spot is the last one that window shows. A manual
    -- override (NEXT SPOT button) wins over that.
    solver.progress = setmetatable({}, {__mode = "k"})

    function solver.guiRevealed(tool, spots)
        local gui = Shared.playerGui and Shared.playerGui:FindFirstChild("TreasureChartGui")
        local frame = gui and gui:FindFirstChild("Frame")
        local texts = frame and frame:FindFirstChild("Frame")
        texts = texts and texts:FindFirstChild("Back")
        texts = texts and texts:FindFirstChild("Texts")
        if not texts then
            return nil
        end
        local title = frame:FindFirstChild("TitleText")
        if title and title:IsA("TextLabel") and title.Text ~= "" and title.Text ~= tool.Name then
            return nil -- the window belongs to another chart
        end
        local highest, matchedFirst = 0, false
        for _, spot in ipairs(spots) do
            local label = texts:FindFirstChild("Text" .. spot.index)
            local probe = spot.text:sub(1, 40)
            if label and label:IsA("GuiObject") and label.Visible
                and (label:IsA("TextLabel") or label:IsA("TextButton"))
                and label.Text:find(probe, 1, true) then
                highest = math.max(highest, spot.index)
                if spot.index == spots[1].index then
                    matchedFirst = true
                end
            end
        end
        -- Only trust the window when it really shows this chart.
        return matchedFirst and highest or nil
    end

    function solver.currentSpot(tool, spots)
        if #spots == 0 then
            return nil, "none"
        end
        local manual = solver.progress[tool]
        if manual and spots[manual] then
            return spots[manual], "manual"
        end
        local revealed = solver.guiRevealed(tool, spots)
        if revealed then
            for _, spot in ipairs(spots) do
                if spot.index == revealed then
                    return spot, "chart window"
                end
            end
        end
        return spots[1], "first spot"
    end

    -- Mythical charts can say "[island] or [island]" (and the same for
    -- direction), so each option becomes its own area.
    function solver.activeSpots(tool)
        local spots = solver.readChartSpots(tool)
        local current, source = solver.currentSpot(tool, spots)
        if not current then
            return {}, 0
        end
        local islands = splitOptions(current.island)
        local directions = splitOptions(current.direction)
        local list = {}
        for _, island in ipairs(islands) do
            for _, direction in ipairs(directions) do
                local multiple = #islands > 1 or #directions > 1
                list[#list + 1] = {
                    index = current.index,
                    value = current.value,
                    text = current.text,
                    island = island,
                    direction = direction,
                    option = multiple and (" (or: " .. direction .. ")") or nil,
                    key = table.concat({current.index, island, direction, current.text}, "|"),
                }
            end
        end
        return list, #spots, source
    end

    function solver.islandRoots()
        local roots = {}
        local map = workspace:FindFirstChild("Map")
        if map then
            roots[#roots + 1] = map
            local seaContent = map:FindFirstChild("SeaContent")
            if seaContent then
                roots[#roots + 1] = seaContent
            end
        end
        local rs = game:GetService("ReplicatedStorage"):FindFirstChild("RS")
        local unload = rs and rs:FindFirstChild("UnloadIslands")
        if unload then
            roots[#roots + 1] = unload
        end
        local unload2 = game:GetService("ReplicatedStorage"):FindFirstChild("UnloadIslands")
        if unload2 then
            roots[#roots + 1] = unload2
        end
        return roots
    end

    -- The island model plus its "<Island>_Surrounding" model, wherever
    -- the game keeps them right now (loaded in Map or unloaded in RS).
    function solver.findIsland(name)
        local wanted = normalizeName(name)
        if wanted == "" then
            return {}
        end
        local exact, surrounding, partial = {}, {}, {}
        for _, root in ipairs(solver.islandRoots()) do
            for _, child in ipairs(root:GetChildren()) do
                local key = normalizeName(child.Name)
                if key == wanted then
                    exact[#exact + 1] = child
                elseif key == wanted .. "surrounding" or key == wanted .. "surroundings" then
                    surrounding[#surrounding + 1] = child
                elseif key:find(wanted, 1, true) == 1 and #key <= #wanted + 12 then
                    partial[#partial + 1] = child
                end
            end
        end
        local models = #exact > 0 and exact or partial
        for _, model in ipairs(surrounding) do
            models[#models + 1] = model
        end
        return models
    end

    -- Which world direction is north. Checked from the Northern and
    -- Southern Jaws when both exist, otherwise Roblox's usual -Z.
    function solver.northVector()
        if solver.cachedNorth then
            return solver.cachedNorth, solver.cachedNorthSource
        end
        local function center(models)
            for _, model in ipairs(models) do
                local ok, cframe = pcall(function()
                    return model:GetBoundingBox()
                end)
                if ok then
                    return cframe.Position
                end
            end
            return nil
        end
        local north = center(solver.findIsland("The Northern Jaws"))
            or center(solver.findIsland("Northern Jaws"))
        local south = center(solver.findIsland("The Southern Jaws"))
            or center(solver.findIsland("Southern Jaws"))
        if north and south and math.abs(north.Z - south.Z) > 100 then
            solver.cachedNorth = Vector3.new(0, 0, north.Z < south.Z and -1 or 1)
            solver.cachedNorthSource = "Jaws"
        else
            solver.cachedNorth = Vector3.new(0, 0, -1)
            solver.cachedNorthSource = "default -Z"
        end
        return solver.cachedNorth, solver.cachedNorthSource
    end

    function solver.bearing(offset)
        local north = solver.northVector()
        local east = Vector3.new(-north.Z, 0, 0)
        local degrees = math.deg(math.atan2(offset:Dot(east), offset:Dot(north)))
        return degrees % 360
    end

    local function angleGap(a, b)
        local gap = math.abs(a - b) % 360
        return gap > 180 and 360 - gap or gap
    end

    local function percentile(list, fraction)
        if #list == 0 then
            return 0
        end
        table.sort(list)
        local index = math.clamp(math.floor(#list * fraction + 0.5), 1, #list)
        return list[index]
    end

    -- Collects the island's ground Parts once and works out its center,
    -- lowest and highest ground. Cached per island name.
    solver.islandCache = {}

    function solver.analyzeIsland(name)
        local cached = solver.islandCache[name]
        if cached and os.clock() - cached.at < 60 then
            return cached
        end
        local models = solver.findIsland(name)
        if #models == 0 then
            return nil
        end

        local parts = {}
        local xs, zs, tops = {}, {}, {}
        local scanned = 0
        for _, model in ipairs(models) do
            for _, object in ipairs(model:GetDescendants()) do
                scanned += 1
                if scanned % 1500 == 0 then
                    task.wait()
                end
                if object:IsA("BasePart") and object.Transparency < 0.95
                    and object.CanCollide
                    and not solver.EXCLUDED_MATERIALS[object.Material.Name]
                    and object.Size.X >= 3 and object.Size.Z >= 3
                    and object.Size.Magnitude < 3000
                    and not object.Parent:FindFirstChildOfClass("Humanoid") then
                    local top = object.Position.Y + math.abs(object.CFrame.UpVector.Y) * object.Size.Y / 2
                    -- Ground type from the material, or from the folder
                    -- names above the part ("...Grass.Part").
                    local kinds = {}
                    local material = object.Material.Name
                    for ground, materials in pairs(solver.GROUND_MATERIALS) do
                        if materials[material] then
                            kinds[ground] = true
                        end
                    end
                    local path = (object.Name .. " " .. object.Parent.Name .. " "
                        .. (object.Parent.Parent and object.Parent.Parent.Name or "")):lower()
                    for ground, names in pairs(solver.GROUND_NAMES) do
                        for _, word in ipairs(names) do
                            if path:find(word, 1, true) then
                                kinds[ground] = true
                            end
                        end
                    end
                    parts[#parts + 1] = {
                        part = object,
                        top = top,
                        material = material,
                        kinds = kinds,
                        blocked = object:FindFirstChild("NoTreasureSpot") ~= nil,
                    }
                    xs[#xs + 1] = object.Position.X
                    zs[#zs + 1] = object.Position.Z
                    tops[#tops + 1] = top
                end
            end
        end
        if #parts == 0 then
            return nil
        end

        local minX, maxX = percentile(xs, 0.02), percentile(xs, 0.98)
        local minZ, maxZ = percentile(zs, 0.02), percentile(zs, 0.98)
        local info = {
            at = os.clock(),
            name = name,
            models = models,
            parts = parts,
            center = Vector3.new((minX + maxX) / 2, 0, (minZ + maxZ) / 2),
            lowTop = percentile(tops, 0.03),
            highTop = percentile(tops, 0.98),
        }

        -- How far the island reaches in each 16-point direction.
        info.reach = {}
        for _, entry in ipairs(parts) do
            local offset = Vector3.new(entry.part.Position.X - info.center.X, 0,
                entry.part.Position.Z - info.center.Z)
            entry.distance = offset.Magnitude + math.max(entry.part.Size.X, entry.part.Size.Z) / 2
            entry.bearing = solver.bearing(offset)
            entry.height = (entry.top - info.lowTop) / math.max(info.highTop - info.lowTop, 1)
            local sector = math.floor(((entry.bearing + 11.25) % 360) / 22.5)
            info.reach[sector] = math.max(info.reach[sector] or 0, entry.distance)
        end
        solver.islandCache[name] = info
        return info
    end

    function solver.reachAt(info, bearing)
        local sector = math.floor(((bearing + 11.25) % 360) / 22.5)
        local reach = info.reach[sector] or 0
        -- Neighbouring sectors smooth out a ragged coastline.
        local left = info.reach[(sector + 15) % 16] or reach
        local right = info.reach[(sector + 1) % 16] or reach
        return math.max(reach, (reach * 2 + left + right) / 4, 1)
    end

    local function inBands(value, wanted, bands)
        local any = false
        for key in pairs(wanted) do
            any = true
            local band = bands[key]
            if band and value >= band[1] and value <= band[2] then
                return true
            end
        end
        return not any
    end

    -- Returns {info, candidates, relaxed, reason}
    function solver.solveSpot(spot)
        local info = solver.analyzeIsland(spot.island)
        if not info then
            return {reason = "island '" .. tostring(spot.island) .. "' not found in this sea"}
        end
        local dirKey = solver.parseDirection(spot.direction)
            or solver.parseDirection(spot.text)
        local wantedBearing = dirKey and solver.DIRECTIONS[dirKey]
        local clue = solver.parseClue(spot.text)

        local function collect(useHeight, useDistance, useGround)
            local list = {}
            for _, entry in ipairs(info.parts) do
                local ok = not entry.blocked
                if ok and useGround and next(clue.ground) then
                    ok = false
                    for ground in pairs(clue.ground) do
                        if entry.kinds[ground] then
                            ok = true
                        end
                    end
                end
                if ok and wantedBearing then
                    ok = angleGap(entry.bearing, wantedBearing) <= solver.ANGLE_TOLERANCE
                end
                if ok and useDistance then
                    local fraction = entry.distance / solver.reachAt(info, entry.bearing)
                    entry.fraction = fraction
                    ok = inBands(fraction, clue.distance, solver.DISTANCE_BANDS)
                end
                if ok and useHeight then
                    ok = inBands(entry.height, clue.height, solver.HEIGHT_BANDS)
                end
                if ok then
                    list[#list + 1] = entry
                end
            end
            return list
        end

        local candidates = collect(true, true, true)
        local relaxed = nil
        for _, step in ipairs({
            {false, true, true, "height"},
            {true, true, false, "ground"},
            {false, true, false, "height+ground"},
            {false, false, false, "height+distance+ground"},
        }) do
            if #candidates > 0 then
                break
            end
            candidates = collect(step[1], step[2], step[3])
            relaxed = step[4]
        end
        return {
            info = info,
            candidates = candidates,
            relaxed = relaxed,
            direction = dirKey,
            clue = clue,
            reason = #candidates == 0 and "no part matches the clues" or nil,
        }
    end

    -------------------------------------------------
    -- SOLVED SPOT MARKERS (green area + studs)
    -------------------------------------------------

    -- spotMarkers[StringValue] = {text, model, highlight, billboard, label, focus, parts}
    local spotMarkers = {}
    local MAX_BOXES = 60

    local function destroySpot(key)
        local data = spotMarkers[key]
        if not data then
            return
        end
        for _, field in ipairs({"billboard", "highlight", "model"}) do
            if data[field] then
                pcall(function()
                    data[field]:Destroy()
                end)
            end
        end
        spotMarkers[key] = nil
    end

    local function destroyAllSpots()
        for key in pairs(spotMarkers) do
            destroySpot(key)
        end
    end

    local function createSpot(spot, result)
        local model = Instance.new("Model")
        model.Name = "SolarTreasureEstimatedDigArea"
        markVisual(model)

        -- Draw the best-matching Parts first (closest to the clue's
        -- direction), capped so huge matches stay cheap.
        local wanted = result.direction and solver.DIRECTIONS[result.direction]
        table.sort(result.candidates, function(a, b)
            local ga = wanted and angleGap(a.bearing, wanted) or 0
            local gb = wanted and angleGap(b.bearing, wanted) or 0
            return ga < gb
        end)

        local sum, weight = Vector3.zero, 0
        local drawn = {}
        local targets = {}
        for index, entry in ipairs(result.candidates) do
            if index > MAX_BOXES then
                break
            end
            local part = entry.part
            local box = Instance.new("Part")
            box.Name = "SolarTreasureArea"
            box.Anchored = true
            box.CanCollide = false
            box.CanTouch = false
            box.CanQuery = false
            box.CastShadow = false
            box.Material = Enum.Material.Neon
            box.Color = GREEN
            box.Transparency = 0.5
            box.Size = part.Size + Vector3.new(0.3, 0.3, 0.3)
            box.CFrame = part.CFrame
            box.Parent = model
            local area = part.Size.X * part.Size.Z
            sum += part.Position * area
            weight += area
            drawn[#drawn + 1] = part.Position
            targets[#targets + 1] = {part = part, top = entry.top}
        end
        model.Parent = folder

        local focus = weight > 0 and sum / weight or result.info.center
        local anchor = Instance.new("Part")
        anchor.Name = "SolarTreasureAnchor"
        anchor.Anchored = true
        anchor.CanCollide = false
        anchor.CanTouch = false
        anchor.CanQuery = false
        anchor.Transparency = 1
        anchor.Size = Vector3.new(1, 1, 1)
        anchor.Position = focus + Vector3.new(0, 6, 0)
        anchor.Parent = model

        local highlight = Instance.new("Highlight")
        highlight.Name = "SolarTreasureChartMarker"
        markVisual(highlight)
        highlight.Adornee = model
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = GREEN
        highlight.OutlineColor = GREEN
        highlight.FillTransparency = 0.55
        highlight.OutlineTransparency = 0
        highlight.Parent = folder
        if Context.trackHighlight then
            Context.trackHighlight(highlight)
        end

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "SolarTreasureChartInfo"
        markVisual(billboard)
        billboard.Adornee = anchor
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = 0
        billboard.Size = UDim2.fromOffset(280, 58)
        billboard.Parent = Shared.playerGui

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextColor3 = GREEN
        label.TextStrokeTransparency = 0.15
        label.TextSize = 14
        label.TextWrapped = true
        label.Parent = billboard

        spotMarkers[spot.key] = {
            text = spot.text,
            model = model,
            highlight = highlight,
            billboard = billboard,
            label = label,
            focus = focus,
            points = drawn,
            targets = targets,
            index = spot.index,
            title = ("TREASURE SPOT %d · %s%s"):format(spot.index, spot.island, spot.option or ""),
            relaxed = result.relaxed,
            count = #result.candidates,
        }
    end

    -- Measures where the player stands against a chart clue's island,
    -- so a found treasure spot can be checked against the bands.
    function solver.describeHere(spot)
        local root = getPlayerRoot()
        local info = solver.analyzeIsland(spot.island)
        if not root or not info then
            return "  " .. spot.island .. ": island not found or no character"
        end
        local offset = Vector3.new(root.Position.X - info.center.X, 0, root.Position.Z - info.center.Z)
        local bearing = solver.bearing(offset)
        local fraction = offset.Magnitude / solver.reachAt(info, bearing)
        local height = (root.Position.Y - 3 - info.lowTop) / math.max(info.highTop - info.lowTop, 1)
        local material = "?"
        local params = RaycastParams.new()
        params.FilterDescendantsInstances = {Shared.player.Character, folder}
        params.FilterType = Enum.RaycastFilterType.Exclude
        local hit = workspace:Raycast(root.Position, Vector3.new(0, -20, 0), params)
        if hit then
            material = hit.Material.Name .. " (" .. hit.Instance:GetFullName() .. ")"
        end
        return ("  Spot %d %s: bearing %.0f° (clue %s), distance %.2f of reach, height %.2f, ground %s")
            :format(spot.index, spot.island, bearing, tostring(spot.direction), fraction, height, material)
    end

    -------------------------------------------------
    -- UI
    -------------------------------------------------

    local miscTab = UI.tabs and UI.tabs["Misc"]
    local statusLabel
    local tpButton
    local nextSpotButton

    if miscTab and UI.createSection and UI.createToggle then
        local section = UI.createSection(miscTab, "Treasure Chart", 412)
        UI.createToggle(
            section,
            "Treasure Chart ESP",
            "Hold a chart to mark its treasure area in green with the distance.",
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

        tpButton = Instance.new("TextButton")
        tpButton.Size = UDim2.new(1, -120, 0, 26)
        tpButton.Position = UDim2.fromOffset(10, 114)
        tpButton.BackgroundColor3 = Color3.fromRGB(34, 110, 62)
        tpButton.BorderSizePixel = 0
        tpButton.Text = "TP TO TREASURE (held chart)"
        tpButton.TextColor3 = Color3.fromRGB(240, 255, 245)
        tpButton.Font = Enum.Font.GothamBold
        tpButton.TextSize = 11
        tpButton.Parent = section
        Instance.new("UICorner", tpButton).CornerRadius = UDim.new(0, 8)

        nextSpotButton = Instance.new("TextButton")
        nextSpotButton.Size = UDim2.fromOffset(96, 26)
        nextSpotButton.Position = UDim2.new(1, -106, 0, 114)
        nextSpotButton.BackgroundColor3 = Color3.fromRGB(70, 60, 38)
        nextSpotButton.BorderSizePixel = 0
        nextSpotButton.Text = "NEXT SPOT"
        nextSpotButton.TextColor3 = Color3.fromRGB(255, 245, 225)
        nextSpotButton.Font = Enum.Font.GothamBold
        nextSpotButton.TextSize = 10
        nextSpotButton.Parent = section
        Instance.new("UICorner", nextSpotButton).CornerRadius = UDim.new(0, 8)

        local scanButton = Instance.new("TextButton")
        scanButton.Size = UDim2.new(1, -262, 0, 24)
        scanButton.Position = UDim2.fromOffset(10, 146)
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
        copyButton.Position = UDim2.new(1, -80, 0, 146)
        copyButton.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        copyButton.BorderSizePixel = 0
        copyButton.Text = "COPY"
        copyButton.TextColor3 = Color3.fromRGB(255, 255, 255)
        copyButton.Font = Enum.Font.GothamBold
        copyButton.TextSize = 9
        copyButton.Parent = section
        Instance.new("UICorner", copyButton).CornerRadius = UDim.new(0, 6)

        local debugBox = Instance.new("TextBox")
        debugBox.Position = UDim2.fromOffset(8, 178)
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
        debugBox.Text = "SCAN CHART: what the solver sees for each spot.\n"
            .. "HERE: press it standing where a treasure really was (after digging it).\n"
            .. "Then COPY and send the text."

        local listenButton = Instance.new("TextButton")
        listenButton.Size = UDim2.fromOffset(82, 24)
        listenButton.Position = UDim2.new(1, -170, 0, 146)
        listenButton.BackgroundColor3 = Color3.fromRGB(38, 70, 48)
        listenButton.BorderSizePixel = 0
        listenButton.Text = "LISTEN 30s"
        listenButton.TextColor3 = Color3.fromRGB(235, 255, 240)
        listenButton.Font = Enum.Font.GothamBold
        listenButton.TextSize = 9
        listenButton.Parent = section
        Instance.new("UICorner", listenButton).CornerRadius = UDim.new(0, 8)

        local hereButton = Instance.new("TextButton")
        hereButton.Size = UDim2.fromOffset(66, 24)
        hereButton.Position = UDim2.new(1, -244, 0, 146)
        hereButton.BackgroundColor3 = Color3.fromRGB(70, 60, 38)
        hereButton.BorderSizePixel = 0
        hereButton.Text = "HERE"
        hereButton.TextColor3 = Color3.fromRGB(255, 245, 225)
        hereButton.Font = Enum.Font.GothamBold
        hereButton.TextSize = 9
        hereButton.Parent = section
        Instance.new("UICorner", hereButton).CornerRadius = UDim.new(0, 8)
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
            local northVector, northSource = solver.northVector()
            line(("SOLVER (north = %s from %s):"):format(tostring(northVector), northSource))
            local chartGui = Shared.playerGui and Shared.playerGui:FindFirstChild("TreasureChartGui")
            if chartGui then
                line("  CHART WINDOW (" .. chartGui.ClassName .. ", Enabled="
                    .. tostring(chartGui:IsA("ScreenGui") and chartGui.Enabled) .. "):")
                for _, object in ipairs(chartGui:GetDescendants()) do
                    if object:IsA("TextLabel") or object:IsA("TextButton") then
                        line(("    %s Visible=%s Transp=%.2f = %s"):format(
                            object:GetFullName():sub(#chartGui:GetFullName() + 2),
                            tostring(object.Visible), object.TextTransparency, short(object.Text)))
                    end
                end
            end
            for _, tool in ipairs(getChartTools()) do
                local allSpots = solver.readChartSpots(tool)
                local current, source = solver.currentSpot(tool, allSpots)
                line(("  current spot = %s (from %s), chart window says %s"):format(
                    current and tostring(current.index) or "?", tostring(source),
                    tostring(solver.guiRevealed(tool, allSpots))))
                for _, spot in ipairs(allSpots) do
                    line(("  SPOT %d (%s) island=%s dir=%s"):format(spot.index,
                        spot == current and "CURRENT"
                            or (current and spot.index < current.index and "done" or "later"),
                        spot.island, spot.direction))
                end
                for _, spot in ipairs((solver.activeSpots(tool))) do
                    line(("  SOLVING SPOT %d island=%s dir=%s"):format(spot.index, spot.island, spot.direction))
                    line("    text: " .. spot.text)
                    local clue = solver.parseClue(spot.text)
                    local function keys(set)
                        local list = {}
                        for key in pairs(set) do
                            list[#list + 1] = key
                        end
                        return #list > 0 and table.concat(list, "/") or "-"
                    end
                    line(("    parsed: distance=%s height=%s ground=%s compass=%s"):format(
                        keys(clue.distance), keys(clue.height), keys(clue.ground),
                        tostring(solver.parseDirection(spot.direction))))
                    local models = solver.findIsland(spot.island)
                    for _, model in ipairs(models) do
                        line("    island model: " .. model:GetFullName())
                    end
                    local ok, result = pcall(solver.solveSpot, spot)
                    if not ok then
                        line("    SOLVER ERROR: " .. tostring(result))
                    elseif result.info then
                        local info = result.info
                        line(("    center %.0f, %.0f | ground parts %d | lowest %.0f highest %.0f")
                            :format(info.center.X, info.center.Z, #info.parts, info.lowTop, info.highTop))
                        local materials = {}
                        for _, entry in ipairs(info.parts) do
                            materials[entry.material] = (materials[entry.material] or 0) + 1
                        end
                        local list = {}
                        for name, count in pairs(materials) do
                            list[#list + 1] = name .. "=" .. count
                        end
                        line("    materials: " .. table.concat(list, ", "))
                        line(("    candidates %d%s"):format(#result.candidates,
                            result.relaxed and (" (relaxed " .. result.relaxed .. ")") or ""))
                        for index, entry in ipairs(result.candidates) do
                            if index > 12 then
                                line("    ...")
                                break
                            end
                            line(("      %s %s @ %.0f, %.0f, %.0f bearing %.0f frac %.2f h %.2f"):format(
                                entry.part.Name, entry.material, entry.part.Position.X,
                                entry.part.Position.Y, entry.part.Position.Z, entry.bearing,
                                entry.fraction or -1, entry.height))
                        end
                    else
                        line("    " .. tostring(result.reason))
                    end
                end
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
                watch(tool.DescendantRemoving, function(object)
                    add("CHART- " .. object:GetFullName() .. " : " .. object.ClassName)
                end)
                for _, object in ipairs(tool:GetDescendants()) do
                    if object:IsA("ValueBase") then
                        watch(object.Changed, function()
                            add("CHART VALUE " .. object:GetFullName() .. " = " .. describeValue(object))
                        end)
                    end
                end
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

        local hereLines = {}
        hereButton.Activated:Connect(function()
            task.spawn(function()
                local root = getPlayerRoot()
                hereLines[#hereLines + 1] = ("HERE #%d at %.1f, %.1f, %.1f"):format(#hereLines + 1,
                    root and root.Position.X or 0, root and root.Position.Y or 0,
                    root and root.Position.Z or 0)
                for _, tool in ipairs(getChartTools()) do
                    for _, spot in ipairs((solver.activeSpots(tool))) do
                        local ok, text = pcall(solver.describeHere, spot)
                        hereLines[#hereLines + 1] = ok and text or ("  error " .. tostring(text))
                    end
                end
                local hereText = table.concat(hereLines, "\n")
                lastText = (scanText ~= "" and (scanText .. "\n\n") or "") .. hereText
                debugBox.Text = #lastText > 150000 and lastText:sub(-150000) or lastText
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

    local statusHoldUntil = 0
    local function setStatus(text)
        if statusLabel and os.clock() >= statusHoldUntil then
            statusLabel.Text = text
        end
    end

    -------------------------------------------------
    -- UPDATE LOOP
    -------------------------------------------------

    local function updateSpotLabels(root)
        for _, data in pairs(spotMarkers) do
            local nearest
            if root then
                for _, point in ipairs(data.points) do
                    local distance = (root.Position - point).Magnitude
                    if not nearest or distance < nearest then
                        nearest = distance
                    end
                end
                nearest = nearest or (root.Position - data.focus).Magnitude
            end
            data.label.Text = ("%s\n%s studs%s"):format(
                data.title,
                nearest and tostring(math.floor(nearest)) or "?",
                data.relaxed and ("\n(wide area: " .. data.relaxed .. " relaxed)") or "")
        end
    end

    -- Spots that could not be solved are retried every 10 seconds.
    local failedSpots = {}

    -- Only the chart the player holds is solved. It stays selected after
    -- switching to the shovel, until another chart is held or it is gone.
    local selectedChart = nil

    local function getSelectedChart()
        local player = Shared.player
        local character = player and player.Character
        if character then
            for _, child in ipairs(character:GetChildren()) do
                if isChartTool(child) then
                    selectedChart = child
                    break
                end
            end
        end
        if selectedChart and not (player and selectedChart:IsDescendantOf(player)
            or character and selectedChart:IsDescendantOf(character)) then
            selectedChart = nil
        end
        return selectedChart
    end

    -- TP: each press lands on the next green part of the held chart,
    -- spot by spot, so the whole area can be dug in order.
    local tpState = {chart = nil, step = 0}

    local function landingPosition(target)
        local part = target.part
        local base = Vector3.new(part.Position.X, target.top, part.Position.Z)
        if part:IsDescendantOf(workspace) then
            local params = RaycastParams.new()
            params.FilterDescendantsInstances = {Shared.player.Character, folder}
            params.FilterType = Enum.RaycastFilterType.Exclude
            local hit = workspace:Raycast(base + Vector3.new(0, 60, 0),
                Vector3.new(0, -140, 0), params)
            if hit then
                return hit.Position + Vector3.new(0, 4, 0)
            end
        end
        return base + Vector3.new(0, 6, 0)
    end

    local function teleportToTreasure()
        local chart = getSelectedChart()
        if not chart then
            return false, "Hold a Treasure Chart first."
        end
        if tpState.chart ~= chart then
            tpState.chart = chart
            tpState.step = 0
        end

        -- Sea Chart: one exact spot.
        local exact = markers[chart]
        local list = {}
        if exact then
            list[1] = {position = exact.zone.Position + Vector3.new(0, 5, 0),
                label = chart.Name}
        else
            local spots = {}
            for _, data in pairs(spotMarkers) do
                spots[#spots + 1] = data
            end
            table.sort(spots, function(a, b)
                return a.index < b.index
            end)
            for _, data in ipairs(spots) do
                for number, target in ipairs(data.targets) do
                    list[#list + 1] = {target = target,
                        label = ("%s (%d/%d)"):format(data.title, number, #data.targets)}
                end
            end
        end
        if #list == 0 then
            return false, "No green area yet. Turn on Treasure Chart ESP and wait a second."
        end

        -- A new spot (the previous one was dug) starts from its first part.
        local signature = (list[1].label or "") .. "#" .. #list
        if tpState.signature ~= signature then
            tpState.signature = signature
            tpState.step = 0
        end
        tpState.step = tpState.step % #list + 1
        local entry = list[tpState.step]
        local character = Shared.player and Shared.player.Character
        local ok, err = pcall(function()
            if not character or not character.Parent then
                error("Character is not ready")
            end
            local position = entry.position or landingPosition(entry.target)
            character:PivotTo(CFrame.new(position))
        end)
        if not ok then
            return false, "TP failed: " .. tostring(err)
        end
        return true, "TP: " .. entry.label .. ". Dig here, press TP again for the next part."
    end

    if nextSpotButton then
        nextSpotButton.Activated:Connect(function()
            local chart = getSelectedChart()
            if not chart then
                if statusLabel then
                    statusLabel.Text = "Hold a Treasure Chart first."
                    statusHoldUntil = os.clock() + 4
                end
                return
            end
            local spots = solver.readChartSpots(chart)
            if #spots == 0 then
                return
            end
            local current = solver.currentSpot(chart, spots)
            local position = 1
            for index, spot in ipairs(spots) do
                if spot == current then
                    position = index
                end
            end
            solver.progress[chart] = position % #spots + 1
            local nextSpot = spots[solver.progress[chart]]
            if statusLabel then
                statusLabel.Text = ("Now showing spot %d of %d: %s"):format(
                    nextSpot.index, #spots, nextSpot.island)
                statusHoldUntil = os.clock() + 4
            end
        end)
    end

    if tpButton then
        local busy = false
        tpButton.Activated:Connect(function()
            if busy then
                return
            end
            busy = true
            local ok, message = teleportToTreasure()
            if statusLabel then
                statusLabel.Text = message
                statusHoldUntil = os.clock() + 5
            end
            tpButton.Text = ok and "TP NEXT PART" or "TP TO TREASURE (held chart)"
            busy = false
        end)
    end

    task.spawn(function()
        while isSessionActive() do
            task.wait(0.5)

            if not Config.ArcaneTreasureChartESP then
                destroyAllMarkers()
                destroyAllSpots()
            else
                local held = getSelectedChart()
                local tools = held and {held} or {}
                local currentTools, currentSpots = {}, {}
                local root = getPlayerRoot()
                local exactCount, spotCount, problems = 0, 0, {}
                local spotTotal, currentSpotIndex, spotSource = 0, nil, nil

                for _, tool in ipairs(tools) do
                    currentTools[tool] = true
                    local ok, target = pcall(findChartTarget, tool)
                    target = ok and target or nil
                    if target then
                        -- Sea Charts point straight at their structure.
                        exactCount += 1
                        local data = markers[tool]
                        if not data then
                            pcall(createMarker, tool, target)
                            data = markers[tool]
                        end
                        if data then
                            local distance = root
                                and math.floor((root.Position - target.position).Magnitude)
                            data.label.Text = ("%s\n%s studs"):format(
                                tool.Name, distance and tostring(distance) or "?")
                        end
                    else
                        destroyMarker(tool)
                        local active
                        active, spotTotal, spotSource = solver.activeSpots(tool)
                        for _, spot in ipairs(active) do
                            currentSpots[spot.key] = true
                            local data = spotMarkers[spot.key]
                            local failed = failedSpots[spot.key]
                            if failed and os.clock() - failed.at > 10 then
                                failedSpots[spot.key] = nil
                                failed = nil
                            end
                            if not data and failed then
                                problems[#problems + 1] = failed.message
                            elseif not data then
                                local solved, result = pcall(solver.solveSpot, spot)
                                if solved and result and result.candidates
                                    and #result.candidates > 0 then
                                    pcall(createSpot, spot, result)
                                else
                                    local message = ("%d %s: %s"):format(spot.index,
                                        spot.island, solved and result and result.reason
                                            or tostring(result))
                                    failedSpots[spot.key] = {
                                        at = os.clock(), message = message,
                                    }
                                    problems[#problems + 1] = message
                                end
                            end
                            if spotMarkers[spot.key] then
                                spotCount += 1
                                currentSpotIndex = spot.index
                            end
                        end
                    end
                end

                for tool in pairs(markers) do
                    if not currentTools[tool] then
                        destroyMarker(tool)
                    end
                end
                for key in pairs(spotMarkers) do
                    if not currentSpots[key] then
                        destroySpot(key)
                    end
                end
                updateSpotLabels(root)

                if #tools == 0 then
                    setStatus(#getChartTools() > 0
                        and "Chart: hold the Treasure Chart you want in your hand."
                        or "Chart: no Treasure Chart in your backpack.")
                else
                    local text = currentSpotIndex
                        and ("Chart: %s - spot %d of %d in green (%s). NEXT SPOT if it's done."):format(
                            held.Name, currentSpotIndex, spotTotal, tostring(spotSource))
                        or ("Chart: %s"):format(held.Name)
                    if exactCount > 0 then
                        text ..= (", %d sea chart spot(s)"):format(exactCount)
                    end
                    if #problems > 0 then
                        text ..= ". Not found: " .. table.concat(problems, "; ")
                    end
                    setStatus(text)
                end
            end
        end
        destroyAllMarkers()
        destroyAllSpots()
    end)

    Context.registerCleanup(function()
        destroyAllMarkers()
        destroyAllSpots()
        pcall(function()
            folder:Destroy()
        end)
    end)

    return true
end

return ArcaneTreasure
