---Shared factory for data-driven Husk scantlings.
---Every scantling defined here treats `(obj.x, obj.y)` as the ground-contact anchor: all offsets
---in `HuskScantlingSpec` (`sortOffsetY`, `shadow.offsetY`, `overhang.sortOffsetY`, `extraColliders`)
---are measured relative to `(obj.x, obj.y)`, and `getSortY() == obj.y` unless `sortOffsetY` overrides it.

---@alias HuskMapObject {id: string, x: number, y: number, apex?: integer, elevation?: number, uid?: string, props?: table<string, any>}

---@class HuskSpawnContext
---@field physics? physics Physics instance used to create Husk colliders (omitted when `inert = true`).
---@field inert? boolean When true, spawns a physics-free preview Husk.
---@field behaviorCtx? HuskBehaviorContext Runtime callbacks forwarded to attached behaviors.

---@class HuskBehaviorsSpec
---@field container? HuskContainerConfig
---@field damageable? HuskDamageableConfig
---@field collectible? HuskCollectibleConfig
---@field switch? HuskSwitchConfig
---@field hazard? HuskHazardConfig
---@field checkpoint? HuskCheckpointConfig
---@field cuttable? HuskCuttableConfig

---Preset pattern for a Husk spawned from a map object (Early Modern English "scantling": a pattern or sample).
---Coordinate convention: Husk scantlings treat `(obj.x, obj.y)` as the ground-contact anchor
---(`y = obj.y - colliderHeight / 2`, or `obj.y` without a collider, so `getSortY() == obj.y` by default;
---presets like `props.tent` may override `colliderOffsetY` or `sortOffsetY`).
---@class HuskScantling
---@field tags string[] Effective metadata tags (queryable via `HuskRegistry:getByTag` without spawning).
---@field spawn fun(ctx: HuskSpawnContext, obj: HuskMapObject): Husk
---@field hiddenInEditor? boolean When true, omitted from the flat map editor Husk picker.
---@field props? table<string, any> Default instance props; matching map values are omitted on save.

---@class HuskShadowSpec
---@field spriteKey string Key in `GArt` for the shadow image.
---@field offsetX? number Horizontal shadow offset from `obj.x`. Defaults to 0.
---@field offsetY? number Vertical shadow offset from `obj.y`. Defaults to 0.
---@field alpha? number Shadow opacity override.
---@field scale? number Shadow draw scale override.

---@class HuskOverhangSpec
---@field spriteKey string Key in `GArt` for the static foreground overhang image.
---@field sortOffsetY? number Y-sort offset relative to `obj.y`. Defaults to 0.

---@class HuskExtraColliderSpec
---@field offsetX? number Box center X relative to `obj.x`. Defaults to 0.
---@field offsetY? number Box center Y relative to `obj.y`. Defaults to 0.
---@field width number Box width in pixels.
---@field height number Box height in pixels.
---@field sensor? boolean Optional sensor override (defaults to `HuskScantlingSpec.sensor`).

---@class HuskScantlingSpec
---@field props? table<string, any> Default instance props, overridden per key by map `props`.
---@field spriteKey string Key in `GArt` for the prop sprite or sprite sheet.
---@field width? integer Frame width in pixels. Defaults to the image width.
---@field height? integer Frame height in pixels. Defaults to the image height.
---@field collider? boolean Set `false` for a pass-through prop with no Box2D body. Omitting either collider size
---  also skips the body; `extraColliders`, `platform`, `onInteract` and behaviors require one.
---@field colliderWidth? number Primary base collider width in pixels.
---@field colliderHeight? number Primary base collider height in pixels.
---@field baseY? number Exclusive bottom Y in frame space (one row past the last opaque pixel). Defaults to `height - 1`
---  for extracted object sprites (which keep a 1px transparent bottom margin); set `baseY = height` when art fills the
---  last row (e.g. `pottedPlant`, `mossyLog`).
---@field colliderOffsetY? number Vertical shift of primary body center from `obj.y - colliderHeight / 2`
---  (from `obj.y` without a collider).
---@field shape? "rectangle"|"octagon" Primary collider shape. Defaults to `"rectangle"`.
---@field sensor? boolean Whether colliders overlap without pushing other bodies (e.g. walkable grass/rugs).
---@field extraColliders? HuskExtraColliderSpec[] Additional solid box fixtures relative to `(obj.x, obj.y)`.
---@field sortOffsetY? number Base Y-sort offset relative to `obj.y`. Defaults to 0 (`getSortY() == obj.y`).
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean} Optional animation config.
---@field defaultTags? string[] Group-level metadata tags merged ahead of `tags` (e.g. from a scenery sheet).
---@field tags? string[] Metadata tags; `"interactive"` is merged in with `onInteract` or interactive behaviors
---  and `"decal"` with `groundEffect`.
---@field colliderTags? ColliderTag[] Box2D collider tags (defaults to `{"solid"}`; `"interactable"` is merged in
---  for interactive scantlings).
---@field behaviors? HuskBehaviorsSpec Fixed named prop behaviors attached by `huskFactory` (skipped when inert).
---@field interactPrompt? string Prompt shown for interactable Husks (e.g. `"Open"`).
---@field hurtbox? HurtBoxConfig Optional damage receiver (`offsetY` relative to `obj.y`).
---@field onInteract? fun(husk: Husk, interactor?: Vessel): nil Optional interaction callback attached as `husk.onInteract`.
---@field shadow? HuskShadowSpec Optional ground shadow specification.
---@field overhang? HuskOverhangSpec Optional foreground overhang specification.
---@field platform? HuskPlatformDef Optional surface-only platform deck descriptor (forces `sensor = true`).
---@field zHeight? number Physical vertical height in pixels. Defaults to `height / 2`.
---@field groundEffect? boolean Flat floor prop drawn above the ground under every actor.
---@field walkableTop? boolean Solid prop whose top is a jump-onto walkable surface (no auto-climb).
---@field bounceable? boolean Whether actors bounce off this prop. Defaults to true for solid non-platform props.
---@field occlusionInsets? OcclusionInsets Transparent padding excluded from depth comparisons.
---@field bodyType? love.BodyType Physics body type. Defaults to `"static"`.
---@field linearDamping? number Body drag amount. Defaults to 8 for `"dynamic"` bodies.
---@field density? number Primary fixture density.
---@field hiddenInEditor? boolean When true, omitted from the flat map editor Husk picker.

local huskFactory = {}

---Return whether the behavior spec includes an interactive prop behavior.
---@param behaviors? HuskBehaviorsSpec
---@return boolean
local function hasInteractiveBehavior(behaviors)
    if not behaviors then
        return false
    end
    if behaviors.container or behaviors.switch then
        return true
    end
    return behaviors.checkpoint ~= nil and behaviors.checkpoint.interact == true
end

---Return whether any behavior is declared.
---@param behaviors? HuskBehaviorsSpec
---@return boolean
local function hasAnyBehavior(behaviors)
    if not behaviors then
        return false
    end
    for i = 1, #Husk.BEHAVIOR_NAMES do
        if behaviors[Husk.BEHAVIOR_NAMES[i]] then
            return true
        end
    end
    return false
end

---Merge a behavior's scantling config with per-instance props (flat and nested under the behavior name).
---@param name string Behavior slot name.
---@param specBehaviors HuskBehaviorsSpec
---@param instanceProps? table<string, any>
---@return table
local function mergeBehaviorConfig(name, specBehaviors, instanceProps)
    local config = specBehaviors[name]
    if instanceProps then
        config = Util.merge(config, instanceProps)
        local nested = instanceProps[name]
        if type(nested) == "table" then
            config = Util.merge(config, nested)
        end
    end
    config = Util.deepCopy(config)
    if name == "switch" then
        if instanceProps and instanceProps.trigger ~= nil and instanceProps.triggerId == nil then
            config.triggerId = instanceProps.trigger
        elseif config.triggerId == nil and config.trigger ~= nil then
            config.triggerId = config.trigger
        end
    end
    return config
end

---Build a `HuskScantling` from a declarative prop specification.
---@param spec HuskScantlingSpec
---@return HuskScantling
function huskFactory.define(spec)
    local behaviors = spec.behaviors
    assert(
        not (behaviors and behaviors.damageable and behaviors.cuttable),
        "Husk scantling '" .. spec.spriteKey .. "' cannot combine 'damageable' and 'cuttable' behaviors"
    )
    local interactiveBehavior = hasInteractiveBehavior(behaviors)
    local anyBehavior = hasAnyBehavior(behaviors)
    assert(
        spec.groundEffect or not (Tag.has(spec.tags, "decal") or Tag.has(spec.defaultTags, "decal")),
        "Husk scantling '" .. spec.spriteKey .. "' cannot set metadata tag 'decal' without groundEffect = true"
    )
    assert(
        not (spec.groundEffect and spec.sortOffsetY ~= nil),
        "Husk scantling '" .. spec.spriteKey .. "' cannot combine groundEffect with sortOffsetY"
    )
    local metaTags = Tag.merge(
        spec.defaultTags,
        spec.tags,
        (spec.onInteract or interactiveBehavior) and { "interactive" } or nil,
        spec.groundEffect and { "decal" } or nil
    )
    for i = 1, #metaTags do
        Physics.assertMetadataTag(metaTags[i])
    end
    local noCollider = spec.collider == false or not (spec.colliderWidth and spec.colliderHeight)
    assert(
        not (
                noCollider
                and (spec.extraColliders or spec.platform or spec.onInteract or spec.colliderTags or anyBehavior)
            ),
        "Husk scantling '"
            .. spec.spriteKey
            .. "' needs a collider for extraColliders, platform, onInteract, colliderTags or behaviors"
    )
    local colliderTags = nil
    if not noCollider then
        colliderTags =
            Tag.merge(spec.colliderTags or { "solid" }, Tag.has(metaTags, "interactive") and { "interactable" } or nil)
        for i = 1, #colliderTags do
            Physics.assertColliderTag(colliderTags[i])
        end
    end
    local linearDamping = spec.linearDamping
    if spec.bodyType == "dynamic" then
        linearDamping = linearDamping or 8
    end

    return {
        tags = metaTags,
        props = spec.props,
        hiddenInEditor = spec.hiddenInEditor,
        ---Spawn a Husk anchored at ground-contact `(obj.x, obj.y)`.
        ---@param ctx HuskSpawnContext
        ---@param obj HuskMapObject
        ---@return Husk
        spawn = function(ctx, obj)
            local sprite = assert(GArt[spec.spriteKey], "Missing Husk sprite in GArt: " .. spec.spriteKey)
            local imgW, imgH = sprite:getDimensions()
            local width = spec.width or imgW
            local height = spec.height or imgH
            local colliderHeight = not noCollider and spec.colliderHeight or 0
            local bodyOffsetY = -(colliderHeight / 2) + (spec.colliderOffsetY or 0)
            local baseY = spec.baseY or (height - 1)
            local originX = math.floor(width / 2)
            local originY = baseY + bodyOffsetY

            local shadow = nil
            if spec.shadow then
                shadow = {
                    sprite = assert(
                        GArt[spec.shadow.spriteKey],
                        "Missing shadow sprite in GArt: " .. spec.shadow.spriteKey
                    ),
                    offsetX = spec.shadow.offsetX or 0,
                    offsetY = (spec.shadow.offsetY or 0) - bodyOffsetY,
                    alpha = spec.shadow.alpha,
                    scale = spec.shadow.scale,
                }
            end

            local overhang = nil
            if spec.overhang then
                overhang = {
                    sprite = assert(
                        GArt[spec.overhang.spriteKey],
                        "Missing overhang sprite in GArt: " .. spec.overhang.spriteKey
                    ),
                    sortOffsetY = (spec.overhang.sortOffsetY or 0) - bodyOffsetY,
                }
            end

            local extraColliders = nil
            if spec.extraColliders then
                extraColliders = {}
                for i = 1, #spec.extraColliders do
                    local box = spec.extraColliders[i]
                    extraColliders[i] = {
                        offsetX = box.offsetX or 0,
                        offsetY = (box.offsetY or 0) - bodyOffsetY,
                        width = box.width,
                        height = box.height,
                        sensor = box.sensor,
                    }
                end
            end

            local hurtbox = nil
            if spec.hurtbox then
                hurtbox = Util.shallowCopy(spec.hurtbox)
                hurtbox.offsetY = (spec.hurtbox.offsetY or 0) - bodyOffsetY
            end

            local instanceProps = nil
            if spec.props or obj.props then
                instanceProps = Util.deepCopy(Util.merge(spec.props, obj.props))
            end

            local husk = Husk.new({
                uid = obj.uid,
                instanceProps = instanceProps,
                x = obj.x,
                y = obj.y + bodyOffsetY,
                width = width,
                height = height,
                colliderWidth = not noCollider and spec.colliderWidth or nil,
                colliderHeight = not noCollider and spec.colliderHeight or nil,
                noCollider = noCollider,
                shape = spec.shape,
                sensor = spec.sensor or (spec.platform ~= nil),
                extraColliders = extraColliders,
                originX = originX,
                originY = originY,
                occlusionInsets = spec.occlusionInsets,
                sortOffsetY = (spec.sortOffsetY or 0) - bodyOffsetY,
                elevation = obj.elevation or Height.toPixels(obj.apex),
                zHeight = spec.zHeight,
                groundEffect = spec.groundEffect,
                walkableTop = spec.walkableTop,
                bounceable = spec.bounceable,
                bodyType = spec.bodyType,
                linearDamping = linearDamping,
                density = spec.density,
                spriteSheet = sprite,
                animOpts = spec.animOpts,
                platform = spec.platform,
                tags = metaTags,
                colliderTags = colliderTags,
                shadow = shadow,
                overhang = overhang,
                hurtbox = hurtbox,
                interactPrompt = (instanceProps and instanceProps.interactPrompt) or spec.interactPrompt,
                behaviorCtx = ctx.behaviorCtx,
                onInteract = not ctx.inert and spec.onInteract or nil,
                physics = ctx.physics,
                inert = ctx.inert,
            })

            if not ctx.inert and behaviors then
                for i = 1, #Husk.BEHAVIOR_NAMES do
                    local name = Husk.BEHAVIOR_NAMES[i]
                    if behaviors[name] then
                        local config = mergeBehaviorConfig(name, behaviors, instanceProps)
                        husk:attachBehavior(name, config, ctx.behaviorCtx)
                    end
                end
            end

            return husk
        end,
    }
end

return huskFactory
