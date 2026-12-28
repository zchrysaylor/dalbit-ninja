---Declarative surface movement profiles and lightweight per-vessel surface tracking.
---Maps terrain field kinds (`ground`, `air`, `water`, `deepWater`, `ice`) to movement response
---tuning, immersion depth/bobbing, and shadow opacity.

---@class SurfaceMovementProfile
---@field speedScale number Movement speed multiplier.
---@field walkResponse number Velocity blend time constant while steering (seconds).
---@field stopResponse number Velocity blend time constant while releasing input (seconds).
---@field immersionDepth? number Pixels the sprite sinks below the waterline.
---@field bobAmplitude? number Vertical bob amplitude in pixels.
---@field bobRate? number Bob cycles per second.
---@field shadowAlphaFactor? number Ground-shadow opacity multiplier while immersed.

---@class SurfaceTracker
---@field kind string Current surface kind (`"ground"`, `"air"`, `"water"`, `"deepWater"`, `"ice"`).
---@field profile SurfaceMovementProfile Active movement profile.
---@field takeoffSpeedScale number Ground surface speed scale carried across an airborne jump.
---@field immersionDepth number Current immersion depth in pixels.
---@field bobOffsetY number Current vertical bob offset in pixels.
---@field bobTime number Accumulated bob time in seconds.
---@field bobPhase number Bob phase offset in radians.
---@field immersed boolean True while the previous update used an immersed profile.
---@field hasFingerprint boolean True once the first query fingerprint has been cached.
---@field lastX number Cached query X position.
---@field lastY number Cached query Y position.
---@field lastElevation number Cached query elevation in pixels.
---@field lastIsAirborne boolean Cached airborne state.
---@field lastMapQuery? MapQuery Cached map query reference.
---@field lastFieldsRevision integer Cached terrain fields revision.
local SurfaceTracker = {}
local TRACKER_MT = { __index = SurfaceTracker }

---@class surfaceProfile
local surfaceProfile = {}

surfaceProfile.PROFILES = {
    ground = {
        speedScale = 1.0,
        walkResponse = 1 / 30,
        stopResponse = 0.06,
    },
    air = {
        speedScale = 1.0,
        walkResponse = 1 / 20,
        stopResponse = 0.14,
    },
    water = {
        speedScale = 0.72,
        walkResponse = 0.06,
        stopResponse = 0.09,
        immersionDepth = 3,
        bobAmplitude = 0.3,
        bobRate = 0.7,
    },
    deepWater = {
        speedScale = 0.48,
        walkResponse = 0.12,
        stopResponse = 0.14,
        immersionDepth = 6,
        bobAmplitude = 0.5,
        bobRate = 0.85,
        shadowAlphaFactor = 0.5,
    },
    ice = {
        speedScale = 1.0,
        walkResponse = 0.22,
        stopResponse = 0.42,
    },
}

---Return the movement profile for `kind`, falling back to `ground` for unknown kinds.
---@param kind string
---@return SurfaceMovementProfile
function surfaceProfile.get(kind)
    return surfaceProfile.PROFILES[kind] or surfaceProfile.PROFILES.ground
end

local BOB_PHASE = -math.pi / 2

---Construct a fresh `SurfaceTracker` for one vessel.
---@return SurfaceTracker
function SurfaceTracker.new()
    return setmetatable({
        kind = "ground",
        profile = surfaceProfile.PROFILES.ground,
        takeoffSpeedScale = 1.0,
        immersionDepth = 0,
        bobOffsetY = 0,
        bobTime = 0,
        bobPhase = BOB_PHASE,
        immersed = false,
        hasFingerprint = false,
        lastX = 0,
        lastY = 0,
        lastElevation = 0,
        lastIsAirborne = false,
        lastMapQuery = nil,
        lastFieldsRevision = 0,
    }, TRACKER_MT)
end

---Return the effective speed multiplier, preserving takeoff penalties (e.g. deep water) while airborne
---so hopping through water cannot bypass wading speed.
---@return number
function SurfaceTracker:getSpeedScale()
    if self.kind == "air" then
        return math.min(self.profile.speedScale, self.takeoffSpeedScale)
    end
    return self.profile.speedScale
end

---Query the current surface kind for `(x, y, elevation, isAirborne)` unless the cache fingerprint matches.
---@param x number
---@param y number
---@param elevation number
---@param isAirborne boolean
---@param mapQuery? MapQuery
---@return nil
function SurfaceTracker:_refreshKind(x, y, elevation, isAirborne, mapQuery)
    local revision = 0
    if mapQuery and mapQuery.getTerrainFieldsRevision then
        revision = mapQuery:getTerrainFieldsRevision() or 0
    end
    if
        self.hasFingerprint
        and self.lastX == x
        and self.lastY == y
        and self.lastElevation == elevation
        and self.lastIsAirborne == isAirborne
        and self.lastMapQuery == mapQuery
        and self.lastFieldsRevision == revision
    then
        return
    end

    self.hasFingerprint = true
    self.lastX = x
    self.lastY = y
    self.lastElevation = elevation
    self.lastIsAirborne = isAirborne
    self.lastMapQuery = mapQuery
    self.lastFieldsRevision = revision

    local kind = "ground"
    if isAirborne then
        kind = "air"
    elseif mapQuery and mapQuery.terrainFieldAt then
        local result = mapQuery:terrainFieldAt(x, y, elevation, {
            elevation = elevation,
            maxSupportHeight = elevation,
            isInAir = false,
        })
        if result and result.kind then
            kind = result.kind
        end
    end

    self.kind = kind
    self.profile = surfaceProfile.get(kind)
    if kind ~= "air" then
        self.takeoffSpeedScale = self.profile.speedScale
    end
    self.immersionDepth = self.profile.immersionDepth or 0
end

---Advance one vessel's surface profile, immersion depth/bob, shadow factor, and dynamic `zHeight`.
---Uses a `(x, y, elevation, isAirborne, fieldsRevision)` fingerprint cache to avoid repeated field queries.
---@param vessel Vessel
---@param mapQuery? MapQuery
---@param dt number Delta time in seconds.
---@return nil
function SurfaceTracker:update(vessel, mapQuery, dt)
    local x, y = vessel.x, vessel.y
    local elevation = vessel.elevation or 0
    local isAirborne = vessel.isAirborne == true
    self:_refreshKind(x, y, elevation, isAirborne, mapQuery)

    local profile = self.profile
    local depth = self.immersionDepth
    local amplitude = profile.bobAmplitude or 0
    local rate = profile.bobRate or 0
    local shouldBob = depth > 0 and amplitude > 0 and rate > 0
    if shouldBob then
        if not self.immersed then
            self.bobTime = 0
            self.bobOffsetY = -amplitude
        else
            self.bobTime = self.bobTime + (dt or 0)
            self.bobOffsetY = math.sin(self.bobTime * rate * math.pi * 2 + self.bobPhase) * amplitude
        end
    else
        self.bobTime = 0
        self.bobOffsetY = 0
    end
    self.immersed = depth > 0

    local baseZHeight = vessel.baseZHeight
    if not baseZHeight then
        baseZHeight = vessel.zHeight or vessel.height or 1
        vessel.baseZHeight = baseZHeight
    end
    vessel.surfaceKind = self.kind
    vessel.immersionDepth = depth
    vessel.immersionBobY = self.bobOffsetY
    vessel.shadowAlphaFactor = profile.shadowAlphaFactor or 1
    vessel.zHeight = math.max(1, baseZHeight - depth)
end

surfaceProfile.SurfaceTracker = SurfaceTracker

---Construct a fresh per-vessel `SurfaceTracker`.
---@return SurfaceTracker
function surfaceProfile.newTracker()
    return SurfaceTracker.new()
end

return surfaceProfile
