-- Seuchenwerke Range-Check (Festergut / Rotface / Putricide)
-- Bossposition = Position des Tanks (NPCs haben in 3.3.5 keine Kartenposition).

local env = aura_env
env.text = ""
env.active = false
env.lastUpdate = 0
env.lastMapFix = 0

-- key: "vile" = Vile Gas (Server: >= max(8, Hitboxen) yd, 3/8 Spieler noetig)
--      "goo"  = Malleable Goo (Server: ca. 15 yd + Hitboxen, 3/8 Spieler noetig)
env.BOSSES = {
    [36626] = { name = "Festergut", spell = "Vile Gas", key = "vile" },
    [36627] = { name = "Rotface", spell = "Vile Gas", key = "vile", heroicOnly = true },
    [36678] = { name = "Professor Putricide", spell = "Malleable Goo", key = "goo" },
}
env.TEST = { name = "Testmodus", spell = "Ziel = Tank", key = "vile" }

-- Fallback, falls DBM nicht geladen ist (Werte aus DBM-RangeCheck.lua)
env.FALLBACK_SIZES = {
    IcecrownCitadel = {
        [1] = { 1355.47009278, 903.647033691 },
        [2] = { 1067, 711.3336906438 },
        [3] = { 195.46997069999998, 130.315002441 },
        [4] = { 773.71008301000006, 515.81030273000033 },
        [5] = { 1148.7399902399998, 765.82006835999982 },
        [6] = { 373.7099609400002, 249.1298828099998 },
        [7] = { 293.2600097699999, 195.50701904200002 },
        [8] = { 247.92993164000018, 165.287994385 },
    },
}

local function GetCID(guid)
    return guid and tonumber(guid:sub(9, 12), 16) or 0
end

local function Color(ok, s)
    return (ok and "|cff00ff00" or "|cffff3030") .. s .. "|r"
end

function env.Units()
    local list = env.unitList or {}
    env.unitList = list
    for i = #list, 1, -1 do list[i] = nil end
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do list[i] = "raid" .. i end
    else
        list[1] = "player"
        for i = 1, GetNumPartyMembers() do list[#list + 1] = "party" .. i end
    end
    return list
end

function env.UnitByName(name)
    if not name then return end
    for _, u in ipairs(env.Units()) do
        if UnitName(u) == name then return u end
    end
end

function env.FindBoss()
    if env.bossUnit and env.bossGUID and UnitGUID(env.bossUnit) == env.bossGUID
        and not UnitIsDead(env.bossUnit) then
        return env.bossUnit, env.BOSSES[GetCID(env.bossGUID)]
    end
    env.bossUnit, env.bossGUID = nil, nil
    local function check(unit)
        local guid = UnitGUID(unit)
        if guid and not UnitIsDead(unit) then
            local info = env.BOSSES[GetCID(guid)]
            if info then
                env.bossUnit, env.bossGUID = unit, guid
                return info
            end
        end
    end
    local info
    for i = 1, 4 do
        info = check("boss" .. i)
        if info then return env.bossUnit, info end
    end
    info = check("target") or check("focus")
    if info then return env.bossUnit, info end
    for i = 1, GetNumRaidMembers() do
        info = check("raid" .. i .. "target")
        if info then return env.bossUnit, info end
    end
end

-- NPC spawn positions projected onto ICC DungeonMap floor 5 (build 12340).
local centers = {
    [36626] = {(3364.8 - 3137.26) / 1148.74, (4768.23 - 4267.92) / 765.82},
    [36627] = {(3364.8 - 3137.31) / 1148.74, (4768.23 - 4445.87) / 765.82},
}

function env.FindTank(bossUnit)
    local guid, now = UnitGUID(bossUnit), GetTime()
    if not UnitAffectingCombat(bossUnit) then
        env.tankGUID = nil
        return
    end
    local cached
    for _, u in ipairs(env.Units()) do
        if UnitIsConnected(u) and not UnitIsDeadOrGhost(u) then
            local playerGUID = UnitGUID(u)
            if UnitDetailedThreatSituation(u, bossUnit) then
                env.tankGUID, env.tankBoss, env.tankSeen = playerGUID, guid, now
                return u
            end
            if playerGUID == env.tankGUID and guid == env.tankBoss
                and now - env.tankSeen <= 2 then cached = u end
        end
    end
    return cached
end

local function referencePoint(tank, tx, ty, w, h, level)
    local center = centers[GetCID(env.bossGUID)]
    if not center or level ~= 5 or GetMapInfo() ~= "IcecrownCitadel" then
        return tx, ty, "Tank"
    end
    local function dist(x, y)
        return ((x-center[1])*w)^2 + ((y-center[2])*h)^2
    end
    local tankDistance = dist(tx, ty)
    -- A close tank suffices. At the edge require two melee-class players near center.
    if tankDistance <= 8^2 then return center[1], center[2], "Raummitte" end
    if tankDistance <= 12^2 then
        local nearby = 0
        for _, u in ipairs(env.Units()) do
            local _, class = UnitClass(u)
            if (class == "ROGUE" or class == "WARRIOR" or class == "DEATHKNIGHT")
                and not UnitIsUnit(u, tank) and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) then
                local x, y = GetPlayerMapPosition(u)
                if dist(x,y) <= 10^2 then nearby = nearby + 1 end
            end
        end
        if nearby >= 2 then return center[1], center[2], "Raummitte" end
    end
    return tx, ty, "Tank"
end

function env.FixMap()
    if WorldMapFrame and WorldMapFrame:IsShown() then return end
    local now = GetTime()
    if now - env.lastMapFix < 2 then return end
    env.lastMapFix = now
    SetMapToCurrentZone()
end

function env.GetMapDims()
    local mapName = GetMapInfo()
    if not mapName then return end
    local level = GetCurrentMapDungeonLevel()
    if DungeonUsesTerrainMap and DungeonUsesTerrainMap() then level = level - 1 end
    local sizes = (DBM and DBM.MapSizes and DBM.MapSizes[mapName]) or env.FALLBACK_SIZES[mapName]
    local dims = sizes and sizes[level]
    if dims then return dims[1], dims[2], level end
end

function env.GetRaidInfo()
    local _, instanceType, difficulty, _, maxPlayers, dynamicDifficulty, isDynamic = GetInstanceInfo()
    local size
    if instanceType == "raid" and maxPlayers and maxPlayers > 0 then
        size = maxPlayers
    else
        size = GetNumRaidMembers() > 10 and 25 or 10
    end
    local heroic = (difficulty == 3 or difficulty == 4) or (isDynamic and dynamicDifficulty == 1)
    return size, heroic
end

function env.Update()
    local cfg = env.config or {}
    local bossUnit, info = env.FindBoss()
    local tankUnit
    if bossUnit then
        tankUnit = env.FindTank(bossUnit)
    else
        env.tankGUID = nil
    end
    if not bossUnit and cfg.test and UnitIsPlayer("target") then
        info = env.TEST
        tankUnit = env.UnitByName(UnitName("target"))
    end
    if not info then
        env.active = false
        return
    end
    env.active = true

    local header = "|cffffd100" .. info.name .. "|r - " .. info.spell
    local size, heroic = env.GetRaidInfo()
    if info.heroicOnly and not heroic then
        header = header .. " |cff888888(nur HC)|r"
    end

    if WorldMapFrame and WorldMapFrame:IsShown() then
        -- Bei offener Weltkarte stimmen die Koordinaten nur, wenn die richtige Karte angezeigt wird.
        env.text = header .. "\n|cffff8800Weltkarte offen|r"
        return
    else
        env.FixMap()
    end

    local w, h, level = env.GetMapDims()
    local px, py = GetPlayerMapPosition("player")
    if not w or (px == 0 and py == 0) then
        env.lastMapFix = 0
        env.text = header .. "\n|cffff8800Kartengroesse unbekannt|r"
        return
    end
    if not tankUnit then
        env.text = header .. "\n|cffff8800Kein Tank gefunden|r"
        return
    end
    local tx, ty = GetPlayerMapPosition(tankUnit)
    if tx == 0 and ty == 0 then
        env.text = header .. "\n|cffff8800Tank-Position unbekannt|r"
        return
    end

    local range = (info.key == "goo") and (cfg.gooRange or 20) or (cfg.vileRange or 12)
    local need = (size >= 25) and 8 or 3

    local source
    tx, ty, source = referencePoint(tankUnit, tx, ty, w, h, level)
    local outside, unknown = 0, 0
    for _, u in ipairs(env.Units()) do
        if UnitExists(u) and UnitIsConnected(u) and not UnitIsDeadOrGhost(u)
            then
            local x, y = GetPlayerMapPosition(u)
            if not (x == 0 and y == 0) then
                local dx, dy = (x - tx) * w, (y - ty) * h
                if (dx * dx + dy * dy) >= range * range then
                    outside = outside + 1
                end
            else
                unknown = unknown + 1
            end
        end
    end

    local lines = { header, "Geschaetzt ab " .. source }
    lines[#lines + 1] = ("Draussen (>= %d yd): %s"):format(range,
        Color(outside >= need, outside .. " / " .. need))
    if unknown > 0 then lines[#lines+1] = "Position unbekannt: " .. unknown end
    if cfg.showSelf ~= false then
        if UnitIsUnit("player", tankUnit) then
            lines[#lines + 1] = "Du: |cff88ccffTank|r"
        else
            local dx, dy = (px - tx) * w, (py - ty) * h
            local d = math.sqrt(dx * dx + dy * dy)
            lines[#lines + 1] = ("Du: %s (%.0f yd)"):format(
                d >= range and Color(true, "draussen") or "|cffff8800drin|r", d)
        end
    end
    if cfg.showTank ~= false then
        lines[#lines + 1] = "|cff888888Tank: " .. (UnitName(tankUnit) or "?") .. "|r"
    end
    env.text = table.concat(lines, "\n")
end
