local Vessel = require("src.vessel.Vessel")

---@class HuskCargoEntry
---@field id string HuskRegistry ID spawned for this cargo entry.
---@field count? integer Number of husks to spawn. Defaults to 1.
---@field offsetX? number Horizontal spawn offset relative to the source Husk.
---@field offsetY? number Vertical spawn offset relative to the source Husk.
---@field props? table<string, any> Optional per-instance props for the spawned cargo.

---Runtime callbacks supplied by the Realm so prop behaviors stay decoupled from world ownership.
---@class HuskBehaviorContext
---@field physics? physics Physics instance used by runtime spawns.
---@field getPlayer? fun(): Player? Returns the active player, or nil when unavailable.
---@field getTrigger? fun(id: string): boolean Returns whether trigger `id` is set.
---@field setTrigger? fun(id: string, val: boolean): boolean Sets trigger `id` and returns whether it changed.
---@field spawnHusk? fun(spec: table, opts?: table): Husk? Spawns a runtime Husk from a `HuskMapObject`-like spec.
---@field collectItem? fun(husk: Husk, itemId: string, count: integer, unlock?: string|boolean) Records a collected item.
---@field reachCheckpoint? fun(husk: Husk) Saves a checkpoint at `husk`.
---@field openDialogue? fun(opts: { pages: any, speaker?: string, source?: Vessel }) Opens the dialogue runtime for an interactive prop.

---@class HuskPlatformDef
---@field width number Walkable deck width in ground-plane pixels.
---@field height number Walkable deck height in ground-plane pixels.
---@field thickness? number Deck underside thickness in pixels (defaults to 4).
---@field surfaceOnly? boolean When true (default), actors walking underneath do not snap up onto the deck.

---@class HuskDef : VesselDef
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean} Optional animation config.
---@field platform? HuskPlatformDef Optional surface-only platform deck descriptor (e.g. bridges).
---@field groundEffect? boolean Flat floor prop drawn above the ground under every actor, excluded from body occlusion.
---@field walkableTop? boolean Solid prop whose top (`elevation + zHeight`) can be jumped onto (no auto-climb).
---@field bounceable? boolean Whether actors bounce off this prop. Defaults to true for solid non-platform props.
---@field hurtbox? HurtBoxConfig Optional damage receiver attached to the Husk body.
---@field interactPrompt? string Prompt shown for interactable Husks (e.g. "Open").
---@field behaviorCtx? HuskBehaviorContext Runtime callbacks for Husk behaviors.
---@field onInteract? fun(self: Husk, interactor?: Vessel) Optional interaction callback.

---Static or lightly animated world object (Challacade's "Prop").
---Concrete (`Husk.new`) and subclassable (`Projectile`).
---`zHeight` defaults to `math.max(1, math.floor(height / 2))` when omitted.
---`platform` holds the normalized `{ width, height, thickness, surfaceOnly }` deck descriptor when provided.
---Fixed named behavior slots (`container`, `damageable`, `collectible`, `switch`, `hazard`, `checkpoint`,
---`cuttable`) run in deterministic lifecycle order instead of a generic priority hook list.
---@class Husk : Vessel
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean}
---@field grid? any Only set when animOpts is provided
---@field overlayQuad? love.Quad Optional layered quad drawn in the same sort slot.
---@field inert boolean True for physics-free preview Husks.
---@field flashTimer number Seconds left drawing the sprite solid white after a hit.
---@field hitCooldownTimer number Seconds left before continuous contact hitboxes can hurt this Husk again.
---@field opened? boolean Whether a container behavior has opened this prop.
---@field behaviorCtx HuskBehaviorContext Runtime callbacks supplied by the Realm.
---@field onInteract? fun(self: Husk, interactor?: Vessel) Optional interaction callback.
---@field container? HuskContainerBehavior Container / loot-chest behavior.
---@field damageable? HuskDamageableBehavior HP / destructible prop behavior.
---@field collectible? HuskCollectibleBehavior Drop magnet / pickup behavior.
---@field switch? HuskSwitchBehavior Lever / switch behavior.
---@field hazard? HuskHazardBehavior Timed trap hitbox behavior.
---@field checkpoint? HuskCheckpointBehavior Proximity / manual checkpoint behavior.
---@field cuttable? HuskCuttableBehavior Melee-only foliage / destructible behavior.
local Husk = {}
Husk.__index = Husk
setmetatable(Husk, { __index = Vessel })

Husk.INITIAL_STATE = HuskIdleState.STATE_NAME

local HIT_FLASH_DURATION = 0.175
local HIT_COOLDOWN_DURATION = 0.2

---Fixed named behavior slots in attachment order.
---@type string[]
Husk.BEHAVIOR_NAMES = {
    "container",
    "damageable",
    "collectible",
    "switch",
    "hazard",
    "checkpoint",
    "cuttable",
}

local UPDATE_ORDER = { "collectible", "hazard", "checkpoint" }
local INTERACT_ORDER = { "switch", "container", "checkpoint" }

local BEHAVIOR_MODULES = {
    container = require("src.vessel.husk.behaviors.container"),
    damageable = require("src.vessel.husk.behaviors.damageable"),
    collectible = require("src.vessel.husk.behaviors.collectible"),
    switch = require("src.vessel.husk.behaviors.switch"),
    hazard = require("src.vessel.husk.behaviors.hazard"),
    checkpoint = require("src.vessel.husk.behaviors.checkpoint"),
    cuttable = require("src.vessel.husk.behaviors.cuttable"),
}

---Build the Anim8 grid and animation from self.animOpts.
---No-op if animOpts is nil (static sprite mode).
---@return nil
function Husk:createAnimations()
    if not self.animOpts then
        return
    end

    self.grid = Anim8.newGrid(self.width, self.height, self.spriteSheet:getWidth(), self.spriteSheet:getHeight())
    local animation = Anim8.newAnimation(self.grid(self.animOpts.frames, self.animOpts.row), self.animOpts.interval)
    self.animations = { current = animation }
end

---Build the state machine with an "idle" state.
---Overrides Vessel:createStateMachine(); subclasses may override to register additional states.
---@return nil
function Husk:createStateMachine()
    self.stateMachine = StateMachine.new({
        [HuskIdleState.STATE_NAME] = function()
            return HuskIdleState.new(self)
        end,
    })
end

---Attach a named behavior module to this Husk (no-op for inert previews).
---@param name string One of `Husk.BEHAVIOR_NAMES`.
---@param config? table Behavior configuration.
---@param behaviorCtx? HuskBehaviorContext Optional context overriding the Husk's default context.
---@return table? behavior
function Husk:attachBehavior(name, config, behaviorCtx)
    local module = BEHAVIOR_MODULES[name]
    assert(module, "Unknown Husk behavior: " .. tostring(name))
    assert(
        not ((name == "damageable" and self.cuttable) or (name == "cuttable" and self.damageable)),
        "Husk cannot combine 'damageable' and 'cuttable' behaviors"
    )
    if self.inert then
        return nil
    end
    local behavior = module.new(self, config or {}, behaviorCtx or self.behaviorCtx)
    self[name] = behavior
    return behavior
end

---Ensure a `HurtBox` exists on this Husk from behavior config, reusing any pre-attached hurtbox.
---@param config? table Behavior config providing optional `hurtbox`, `radius`, `offsetX`, `offsetY`, `damageTypes`, `knockbackScale`.
---@param forcedDamageTypes? string[] Optional damage-type filter applied even to an existing hurtbox.
---@return HurtBox?
function Husk:ensureHurtbox(config, forcedDamageTypes)
    if self.hurtbox then
        if forcedDamageTypes then
            local allowed = {}
            for i = 1, #forcedDamageTypes do
                allowed[forcedDamageTypes[i]] = true
            end
            self.hurtbox.damageTypes = allowed
        end
        return self.hurtbox
    end
    if not self.collider or self.collider:isDestroyed() then
        return nil
    end
    local cfg = config or {}
    local opts = cfg.hurtbox and Util.shallowCopy(cfg.hurtbox) or {}
    if opts.radius == nil then
        opts.radius = cfg.radius or math.max(4, math.min(self.colliderWidth, self.colliderHeight) * 0.5)
    end
    if opts.offsetX == nil then
        opts.offsetX = cfg.offsetX
    end
    if opts.offsetY == nil then
        opts.offsetY = cfg.offsetY
    end
    if forcedDamageTypes then
        opts.damageTypes = forcedDamageTypes
    elseif opts.damageTypes == nil then
        opts.damageTypes = cfg.damageTypes
    end
    if opts.knockbackScale == nil then
        opts.knockbackScale = cfg.knockbackScale
    end
    local hurtbox = HurtBox.new(self, opts)
    self.hurtbox = hurtbox
    return hurtbox
end

---Destroy a behavior-owned `HurtBox` fixture and detach it from `self.hurtbox`.
---@param hurtbox? HurtBox
---@return nil
function Husk:destroyHurtbox(hurtbox)
    if
        hurtbox
        and hurtbox.fixture
        and not hurtbox.fixture:isDestroyed()
        and self.collider
        and not self.collider:isDestroyed()
    then
        hurtbox.fixture:destroy()
    end
    if hurtbox and self.hurtbox == hurtbox then
        self.hurtbox = nil
    end
end

---Emit cargo entries through `behaviorCtx.spawnHusk`, scattering counted drops around this Husk.
---Returns the list of spawned Husks. Defaults to non-transient spawns so loot is not evicted by debris caps;
---pass `{ transient = true }` explicitly for chips and break debris.
---@param cargo? string|HuskCargoEntry|HuskCargoEntry[]
---@param opts? { transient?: boolean, extraProps?: table<string, any> } Spawn options forwarded to `spawnHusk`.
---@param ctx? HuskBehaviorContext Optional context overriding `self.behaviorCtx`.
---@return Husk[] spawned
function Husk:emitCargo(cargo, opts, ctx)
    local spawned = {}
    if not cargo then
        return spawned
    end
    local spawn = (ctx or self.behaviorCtx).spawnHusk
    if not spawn then
        return spawned
    end
    local entries
    if type(cargo) == "string" then
        entries = { { id = cargo } }
    elseif cargo.id then
        entries = { cargo }
    else
        entries = cargo
    end

    local baseX, bodyY = self:getPosition()
    local baseY = bodyY + self.sortOffsetY
    local spawnOpts = opts or { transient = false }
    local extraProps = spawnOpts.extraProps
    for i = 1, #entries do
        local entry = entries[i]
        local count = entry.count or 1
        for n = 1, count do
            local scatterX, scatterY = 0, 0
            if count > 1 then
                local angle = ((n - 1) / count) * math.pi * 2
                scatterX = math.cos(angle) * 4
                scatterY = math.sin(angle) * 4
            end
            local spec = {
                id = entry.id,
                x = baseX + (entry.offsetX or 0) + scatterX,
                y = baseY + (entry.offsetY or 0) + scatterY,
                elevation = self.elevation,
            }
            if entry.props or extraProps then
                spec.props = Util.deepCopy(Util.merge(entry.props, extraProps))
            end
            local husk = spawn(spec, spawnOpts)
            if husk then
                spawned[#spawned + 1] = husk
            end
        end
    end
    return spawned
end

---Return whether this Husk is allowed to deal damage through its active hitboxes.
---Behaviors (e.g. hazard) can gate damage during idle or disarmed phases.
---@return boolean
function Husk:canDealDamage()
    if self:isRemoved() then
        return false
    end
    if self.hazard and self.hazard.canDealDamage then
        return self.hazard:canDealDamage()
    end
    return true
end

---Return whether this Husk can currently receive damage.
---@return boolean
function Husk:canTakeDamage()
    if self:isRemoved() or self.hitCooldownTimer > 0 then
        return false
    end
    if self.damageable then
        return self.damageable:canTakeDamage()
    end
    if self.cuttable then
        return self.cuttable:canTakeDamage()
    end
    if self.switch then
        return self.switch:canTakeDamage()
    end
    return self.hurtbox ~= nil
end

---Draw this Husk solid white for a duration (hit feedback).
---@param duration number Seconds to flash.
---@return nil
function Husk:flash(duration)
    self.flashTimer = math.max(self.flashTimer, duration)
end

---Apply a landed damaging hit to this Husk's active damageable behaviors.
---@param hit DamageHit
---@return nil
function Husk:hurt(hit)
    if self:isRemoved() or self.hitCooldownTimer > 0 then
        return
    end
    -- Continuous contact hitboxes (non-hitOnce) are throttled so overlapping enemies do not hit every frame.
    if not (hit.hitbox and hit.hitbox.hitOnce) then
        self.hitCooldownTimer = HIT_COOLDOWN_DURATION
    end
    if self.damageable then
        self.damageable:hurt(hit)
    end
    if self.cuttable then
        self.cuttable:hurt(hit)
    end
    if self.switch and self.switch.hurt then
        self.switch:hurt(hit)
    end
    if not self.damageable and not self.cuttable and not self.switch then
        self:flash(HIT_FLASH_DURATION)
    end
end

---Absorb a non-damaging nudge; static props ignore knockback.
---@param _hit DamageHit
---@return nil
function Husk:nudge(_hit) end

---Return whether this Husk currently accepts interaction from `interactor`.
---@param interactor? Vessel
---@return boolean
function Husk:canInteract(interactor)
    if self:isRemoved() then
        return false
    end
    for i = 1, #INTERACT_ORDER do
        local behavior = self[INTERACT_ORDER[i]]
        if behavior and (not behavior.canInteract or behavior:canInteract(interactor)) then
            return true
        end
    end
    return self.onInteract ~= nil
end

---Return the prompt shown for this Husk's active interaction, or nil when not interactable.
---@return string?
function Husk:getInteractPrompt()
    if not self:canInteract() then
        return nil
    end
    for i = 1, #INTERACT_ORDER do
        local behavior = self[INTERACT_ORDER[i]]
        if behavior and (not behavior.canInteract or behavior:canInteract()) and behavior.getInteractPrompt then
            local prompt = behavior:getInteractPrompt()
            if prompt then
                return prompt
            end
        end
    end
    return self.interactPrompt
end

---React to a linked trigger flag changing (e.g. a switch syncing its sprite or a hazard arming/disarming).
---Accepts either `(triggerId, on)` (matching `Events.REALM_TRIGGER_CHANGED`) or `(on)`.
---@param triggerIdOrOn string|boolean Trigger ID, or new trigger boolean value.
---@param on? boolean New trigger value when `triggerIdOrOn` is a trigger ID.
---@return nil
function Husk:onTriggerChanged(triggerIdOrOn, on)
    if self.hazard and self.hazard.onTriggerChanged then
        self.hazard:onTriggerChanged(triggerIdOrOn, on)
    end
    if self.switch and self.switch.onTriggerChanged then
        self.switch:onTriggerChanged(triggerIdOrOn, on)
    end
end

---Dispatch interaction to the first ready behavior in fixed order, then `onInteract`.
---@param interactor? Vessel Vessel that triggered the interaction.
---@return nil
function Husk:interact(interactor)
    if self:isRemoved() then
        return
    end
    for i = 1, #INTERACT_ORDER do
        local behavior = self[INTERACT_ORDER[i]]
        if behavior and (not behavior.canInteract or behavior:canInteract(interactor)) then
            behavior:interact(interactor)
            return
        end
    end
    if self.onInteract then
        self.onInteract(self, interactor)
    end
end

---Return whether this Husk currently has a live collider that Souls collide with.
---False once removed, deactivated (`body:setActive(false)`) or retagged to something Souls ignore.
---@return boolean
function Husk:blocksSouls()
    local collider = self.collider
    return not self:isRemoved()
        and collider ~= nil
        and not collider:isDestroyed()
        and collider.body:isActive()
        and not Physics.colliderIgnores(collider, "soul")
end

---Advance the hit flash, Vessel state, then active behaviors in fixed deterministic order.
---@param dt number Delta time in seconds
---@return nil
function Husk:update(dt)
    self.flashTimer = math.max(0, self.flashTimer - dt)
    self.hitCooldownTimer = math.max(0, self.hitCooldownTimer - dt)
    Vessel.update(self, dt)
    if self:isRemoved() then
        return
    end
    for i = 1, #UPDATE_ORDER do
        local behavior = self[UPDATE_ORDER[i]]
        if behavior and behavior.update then
            behavior:update(dt)
        end
    end
end

---Draw this Husk (delegating hit-flash whiteout to `Vessel:drawSprite`) and optional `overlayQuad`.
---@return nil
function Husk:draw()
    self:drawSprite(self.flashTimer > 0)
    if self.overlayQuad and not self:isRemoved() then
        local drawX, drawY = self:getDrawPosition()
        love.graphics.draw(
            self.spriteSheet,
            self.overlayQuad,
            drawX,
            drawY,
            self.rotation,
            self.scale,
            self.scale,
            self.originX or (self.width / 2),
            self.originY or (self.height / 2)
        )
    end
end

---Destroy active behavior resources, then the underlying physics body.
---@return nil
function Husk:destroy()
    if self.destroyed then
        return
    end
    for i = 1, #Husk.BEHAVIOR_NAMES do
        local behavior = self[Husk.BEHAVIOR_NAMES[i]]
        if behavior and behavior.destroy then
            behavior:destroy()
        end
    end
    Vessel.destroy(self)
end

---Assign Husk fields on top of `Vessel:init`. Fields only.
---Explicit `colliderTags` replaces the `"solid"` default (e.g. projectiles, effects).
---@param def HuskDef
---@return nil
function Husk:init(def)
    local vesselDef = Util.shallowCopy(def)
    vesselDef.shape = def.shape or "rectangle"
    vesselDef.bodyType = def.bodyType or "static"
    if def.noCollider then
        assert(not (def.colliderTags and #def.colliderTags > 0), "noCollider Husk cannot specify colliderTags")
        vesselDef.colliderTags = nil
    else
        vesselDef.colliderTags = def.colliderTags and Tag.merge(def.colliderTags) or { "solid" }
    end
    vesselDef.zHeight = def.zHeight or math.max(1, math.floor(def.height / 2))

    local soulIgnored = not def.noCollider and Physics.tagsIgnore("soul", vesselDef.colliderTags)
    local hasBlockingExtra = false
    if not def.noCollider and not soulIgnored and def.extraColliders then
        for i = 1, #def.extraColliders do
            local box = def.extraColliders[i]
            local boxSensor = def.sensor
            if box.sensor ~= nil then
                boxSensor = box.sensor
            end
            if not boxSensor then
                hasBlockingExtra = true
                break
            end
        end
    end

    local groundEffect = def.groundEffect == true
    local walkableTop = def.walkableTop == true
    assert(
        not (groundEffect and ((not def.noCollider and not def.sensor and not soulIgnored) or hasBlockingExtra)),
        "groundEffect Husk cannot have a solid collider that blocks Souls"
    )
    assert(
        not (groundEffect and (walkableTop or def.platform or def.overhang)),
        "groundEffect Husk cannot combine with walkableTop, platform or overhang"
    )
    assert(
        not (walkableTop and (def.noCollider or def.sensor or soulIgnored)),
        "walkableTop Husk needs a solid collider that blocks Souls"
    )
    assert(not (walkableTop and def.platform), "walkableTop Husk cannot also be a platform")
    assert(not (walkableTop and def.bounceable == true), "walkableTop Husk cannot be bounceable")
    assert(
        not (def.bounceable == true and (def.noCollider or def.sensor or def.platform or soulIgnored)),
        "bounceable Husk needs a solid collider that blocks Souls"
    )

    Vessel.init(self, vesselDef)

    self.animOpts = def.animOpts
    self.groundEffect = groundEffect
    self.walkableTop = walkableTop
    self.bounceable = def.bounceable ~= false
        and not self.walkableTop
        and not def.sensor
        and def.platform == nil
        and not def.noCollider
        and not soulIgnored
    self.inert = def.inert == true
    self.flashTimer = 0
    self.hitCooldownTimer = 0
    self.interactPrompt = def.interactPrompt
    self.behaviorCtx = def.behaviorCtx or {}
    self.onInteract = def.onInteract
    if def.platform then
        self.platform = {
            width = def.platform.width,
            height = def.platform.height,
            thickness = def.platform.thickness or 4,
            surfaceOnly = def.platform.surfaceOnly ~= false,
        }
    end
    if not self.inert and def.hurtbox and self.collider then
        self.hurtbox = HurtBox.new(self, def.hurtbox)
    end
end

---Create a new Husk.
---@param def HuskDef
---@return Husk
function Husk.new(def)
    return Vessel.new(def, Husk)
end

return Husk
