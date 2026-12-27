dofile(ROOT .. "/tests/fakes.lua")

local ALIOTH = { 17465536, 22665536, -34464 }

--- A scanner with fake game objects, shown (assisted pattern started) at ALIOTH.
---@param setup? function changes the Lua parameters before the scanner is created
local function shownScanner(setup)
    loadWidgets()
    if setup then setup() end
    local system, player = FakeSystem(), FakePlayer(ALIOTH)
    local scanner = Scanner:new(system, player, Translator:new("en"))
    scanner:onActionStart("speeddown")
    scanner:onUpdate()
    return scanner, system, player
end

local ORE = vec3(ALIOTH) + vec3(40, 30, -120)

--- Walks to each assisted waypoint and takes a reading of ORE there; returns the number of readings taken.
local function walkAssistedPattern(scanner, player)
    local targets = scanner.targets
    for i = 1, 4 do
        local target = WaypointPosition(targets[i])
        player.position = { target.x, target.y, target.z }
        scanner:onUpdate()
        scanner.distance = math.floor((ORE - target):len() + 0.5)
        scanner:onActionStart("speedup")
    end
    return #scanner.points
end

test("the assisted pattern takes four readings", function()
    local scanner, _, player = shownScanner()
    assertEqual(walkAssistedPattern(scanner, player), 4)
    assertTrue(scanner.waypoint ~= nil, "no result")
    assertTrue((scanner.waypoint - ORE):len() < 10, "result " .. (scanner.waypoint - ORE):len() .. " m from the ore")
end)

test("assisted readings stay far enough apart for any distance setting", function()
    for _, setting in ipairs({ 0, 15, 19, 20, 22, 25, 40, 50, 80 }) do
        local scanner, _, player = shownScanner(function() assistedTriangulationDistance = setting end)
        assertEqual(walkAssistedPattern(scanner, player), 4, "readings taken with a setting of " .. setting)
    end
end)

--- The assisted waypoints of a scanner shown with the camera set by `setCamera(system)`.
local function assistedTargets(setCamera)
    loadWidgets()
    local system, player = FakeSystem(), FakePlayer(ALIOTH)
    setCamera(system)
    local scanner = Scanner:new(system, player, Translator:new("en"))
    scanner:onActionStart("speeddown")
    local targets = {}
    for i = 1, 4 do targets[i] = WaypointPosition(scanner.targets[i]) end
    return targets
end

test("assisted waypoints stay level when looking down", function()
    local s = math.sqrt(0.5)
    local targets = assistedTargets(function(system)
        system.cameraForward, system.cameraUp = { 0, s, -s }, { 0, s, s } -- 45° down
    end)
    assertNear(targets[2].z, targets[1].z, 0.01, "height of the 2nd waypoint")
    assertNear(targets[3].z, targets[1].z, 0.01, "height of the 3rd waypoint")
    assertNear(targets[4].z - targets[3].z, 25, 0.01, "climb to the 4th waypoint")
    assertNear((targets[2] - targets[1]):len(), 25, 0.01, "1st leg")
    assertTrue(targets[2].y > targets[1].y, "the 1st leg goes the way the camera looks")
end)

test("assisted waypoints use the player's heading when looking straight down", function()
    local targets = assistedTargets(function(system)
        system.cameraForward, system.cameraUp = { 0, 0, -1 }, { 0, 1, 0 }
    end)
    assertNear((targets[2] - targets[1]):len(), 25, 0.01, "1st leg")
    assertNear(targets[2].z, targets[1].z, 0.01, "height of the 2nd waypoint")
end)

test("keys other than show/hide do nothing while hidden", function()
    loadWidgets()
    local system = FakeSystem()
    local scanner = Scanner:new(system, FakePlayer(ALIOTH), Translator:new("en"))
    for _ = 1, 4 do
        scanner:onActionStart("speedup")
    end
    scanner:onActionStart("booster")
    assertEqual(#scanner.points, 0, "readings taken while hidden")
    assertEqual(#system.waypoints, 0, "waypoints set while hidden")
    assertEqual(scanner.follow, false, "follow toggled while hidden")

    -- Modifier keys are still tracked.
    scanner:onActionStart("lshift")
    scanner:onActionStart("speeddown")
    assertEqual(scanner.shiftDown, true, "Shift state")
end)

test("the help key doesn't start the calibration; its own key does", function()
    local scanner, system = shownScanner()
    local helper = Helper:new(system, Translator:new("en"))
    local left, top = scanner.offsetLeft, scanner.offsetTop

    scanner:onActionStart("option9")
    helper:onActionStart("option9")
    scanner:onActionStart("strafeleft")
    scanner:onActionStart("up")
    assertEqual(helper.open, true, "help open")
    assertEqual(scanner.calibrating, false, "calibrating")
    assertEqual(scanner.offsetLeft, left, "left offset")
    assertEqual(scanner.offsetTop, top, "top offset")

    scanner:onActionStart("option8")
    helper:onActionStart("option8")
    scanner:onActionStart("strafeleft")
    scanner:onActionStart("up")
    assertEqual(helper.open, true, "help still open")
    assertEqual(scanner.offsetLeft, left - 1, "left offset while calibrating")
    assertEqual(scanner.offsetTop, top - 1, "top offset while calibrating")
end)

test("ending the calibration prints the Lua parameters to keep it", function()
    local scanner, system = shownScanner()
    scanner:onActionStart("option8")
    scanner:onActionStart("straferight")
    scanner:onActionStart("option8")
    local printed = table.concat(system.printed, "\n")
    assertTrue(printed:find("triangulationLeft = " .. scanner.offsetLeft, 1, true) ~= nil, printed)
    assertTrue(printed:find("triangulationTop = " .. scanner.offsetTop, 1, true) ~= nil, printed)
    assertTrue(printed:find("triangulationAngle = ", 1, true) ~= nil, printed)
end)

test("by default, the overlay offsets follow the screen resolution", function()
    loadWidgets()
    local system = FakeSystem()
    system.width, system.height = 2560, 1440
    local scanner = Scanner:new(system, FakePlayer(ALIOTH), Translator:new("en"))
    assertEqual(scanner.offsetLeft, 377, "left offset")
    assertEqual(scanner.offsetTop, 34, "top offset")
    assertEqual(scanner.fontSize, 18, "font size")
end)

test("hiding resets follow to false", function()
    local scanner = shownScanner()
    scanner:onActionStart("booster")
    scanner:onActionStart("speeddown")
    assertEqual(scanner.follow, false)
end)

test("after a failed triangulation, the assisted pattern starts again", function()
    local scanner, system, player = shownScanner()
    local targets = scanner.targets
    -- Readings that don't agree.
    for i, distance in ipairs({ 10, 10, 10, 300 }) do
        local target = WaypointPosition(targets[i])
        player.position = { target.x, target.y, target.z }
        scanner:onUpdate()
        scanner.distance = distance
        scanner:onActionStart("speedup")
    end
    assertEqual(scanner.lastError, "Triangulation failed")
    assertEqual(#scanner.points, 0, "readings kept")
    assertEqual(scanner.targets, targets, "assisted waypoints")
    assertEqual(system.waypoints[#system.waypoints], targets[1], "waypoint after the failure")

    assertEqual(walkAssistedPattern(scanner, player), 4)
    assertTrue(scanner.waypoint ~= nil, "no result on the second try")
    assertEqual(scanner.targets, nil, "assisted waypoints after a result")
end)

test("the calibration angle stays a clean hundredth", function()
    local scanner, system = shownScanner()
    scanner:onActionStart("option8")
    scanner:onActionStart("lalt")
    scanner.angle = 15.85 -- without rounding, 500 steps of 0.01 from here end at 20.850000000001
    for _ = 1, 500 do
        scanner:onActionStart("down")
    end
    assertEqual(tostring(scanner.angle), "20.85")
    assertEqual(system.printed[#system.printed], "Angle: 20.85°")
end)

test("the slider shows a ring and the distance", function()
    local scanner = shownScanner()
    scanner.distance = 203
    local html = scanner:render().html
    assertTrue(html:find('<div class="ring"></div>', 1, true) ~= nil, "no ring")
    assertTrue(html:find('<div class="distance">203</div>', 1, true) ~= nil, "no distance")
end)

test("triangulationSize scales the ring within its limits", function()
    loadWidgets()
    for size, scale in pairs({ [100] = "1.0", [150] = "1.5", [10] = "0.75", [900] = "2.0" }) do
        triangulationSize = size
        local scanner = Scanner:new(FakeSystem(), FakePlayer({ 0, 0, 0 }), Translator:new("en"))
        assertTrue(scanner.style:find("translate(-50%, -50%) scale(" .. scale .. ")", 1, true) ~= nil, "size " .. size)
    end
    triangulationSize = 100
end)
