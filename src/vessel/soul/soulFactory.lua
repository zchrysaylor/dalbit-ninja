---Shared factory for data-driven Soul scantlings.
---Every scantling defined here treats `(obj.x, obj.y)` as the ground-contact anchor: all offsets
---in `SoulScantlingSpec` (`sortOffsetY`, `shadow.offsetY`, `hurtbox.offsetY`, `hitbox.offsetY`)
---are measured relative to `(obj.x, obj.y)`, and `getSortY() == obj.y` unless `sortOffsetY` overrides it.

---@alias SoulMapObject {id: string, x: number, y: number, apex?: integer, elevation?: number, uid?: string, props?: table<string, any>}

---@class SoulSpawnContext
---@field physics? physics Physics instance used to create Soul colliders (omitted when `inert = true`).
---@field player? Player Player target available to hostile Soul scantlings.
---@field navGraph? NavGraph Height-aware navigation graph for NPC pathfinding.
---@field openDialogue? fun(opts: { pages: any, speaker?: string, portrait?: string }): nil Optional dialogue opener used by prop-dialogue NPCs.
---@field inert? boolean When true, spawns a physics-free preview Soul with no AI or sensors.

---Preset pattern for a Soul spawned from a map object (Early Modern English "scantling": a pattern or sample).
---Coordinate convention: Soul scantlings treat `(obj.x, obj.y)` as the ground-contact anchor
---(`y = obj.y - colliderHeight / 2`, so `getSortY() == obj.y` by default).
---@class SoulScantling
---@field tags string[] Effective metadata tags (queryable via `SoulRegistry:getByTag` without spawning).
---@field spawn fun(ctx: SoulSpawnContext, obj: SoulMapObject): Soul
---@field props? table<string, any> Default instance props; matching map values are omitted on save.

---@class SoulShadowSpec
---@field spriteKey string Key in `GArt` for the shadow image.
---@field offsetX? number Horizontal shadow offset from `obj.x`. Defaults to 0.
---@field offsetY? number Vertical shadow offset from `obj.y`. Defaults to 0.
---@field alpha? number Shadow opacity override.
---@field scale? number Shadow draw scale override.

---AI behavior template for a declarative NPC scantling.
---`homeX`, `homeY`, and `chaseTarget` are filled automatically at spawn time.
---@class SoulAISpec
---@field type string AI behavior type (e.g. `"wander"`, `"chase"`).
---@field homeX? number Populated automatically at spawn time.
---@field homeY? number Populated automatically at spawn time.
---@field wanderRadius number Maximum wander distance from home.
---@field idleDurationMin number Minimum idle seconds.
---@field idleDurationMax? number Maximum idle seconds.
---@field wanderDurationMin? number Optional minimum seconds per wander stroll before idling.
---@field wanderDurationMax? number Optional maximum seconds per wander stroll before idling.
---@field wanderBufferDuration? number Pause before checking wander radius.
---@field detectionRadius? number Chase detection range (used when `type == "chase"`).
---@field chaseForce? number Chase movement force (used when `type == "chase"`).

---@class SoulScantlingSpec
---@field props? table<string, any> Default instance props, overridden per key by map `props`.
---@field spriteKey string Key in `GArt` for the 4-directional sprite sheet (rows: down, left, right, up).
---@field width? integer Frame width in pixels. Defaults to `imageWidth / 4`.
---@field height? integer Frame height in pixels. Defaults to `imageHeight / 4`.
---@field colliderWidth number Foot collider width in pixels.
---@field colliderHeight number Foot collider height in pixels.
---@field baseY? number Exclusive bottom Y in frame space (one row past the last opaque pixel). Defaults to `height`.
---@field colliderOffsetY? number Vertical shift of body center from `obj.y - colliderHeight / 2`.
---@field shape? "rectangle"|"octagon" Collider shape. Defaults to `"octagon"`.
---@field density? number Fixture density. Defaults to 1.
---@field group? number Optional Box2D collision filter group.
---@field sortOffsetY? number Base Y-sort offset relative to `obj.y`. Defaults to 0 (`getSortY() == obj.y`).
---@field speed number Movement speed in pixels/sec.
---@field direction? string Initial facing direction.
---@field linearDamping? number Body drag amount.
---@field health? number Initial health points.
---@field team? string Allegiance (`Damage.TEAMS`); omit for non-combatants.
---@field ai? SoulAISpec Optional AI behavior template.
---@field hurtbox? HurtBoxConfig Optional damage receiver (`offsetY` relative to `obj.y`).
---@field hitbox? HitboxConfig Optional contact hitbox (`offsetY` relative to `obj.y`).
---@field tags? string[] Metadata tags; `"npc"` is always merged in, plus `"interactive"` with `onInteract`.
---@field colliderTags? ColliderTag[] Extra Box2D collider tags (e.g. `{"pushable"}`). `"soul"` is always merged in,
---  `"interactable"` for interactive scantlings, and `"passThrough"` unless `"pushable"` is present.
---@field onInteract? fun(npc: Npc, interactor?: Vessel): nil Optional interaction callback attached as `npc.interact`.
---@field interactPrompt? string Optional interaction prompt label (defaults to `"Talk"` when interactive).
---@field shadow? SoulShadowSpec Optional ground shadow specification.

local soulFactory = {}

---Build a `SoulScantling` from a declarative NPC specification.
---@param spec SoulScantlingSpec
---@return SoulScantling
function soulFactory.define(spec)
    local hasDefaultDialogue = spec.props ~= nil and spec.props.dialogue ~= nil
    local interactive = spec.onInteract ~= nil or hasDefaultDialogue
    local metaTags = Tag.merge({ "npc" }, spec.tags, interactive and { "interactive" } or nil)
    for i = 1, #metaTags do
        Physics.assertMetadataTag(metaTags[i])
    end
    local colliderTags = Tag.merge(spec.colliderTags, Tag.has(metaTags, "interactive") and { "interactable" } or nil)
    for i = 1, #colliderTags do
        Physics.assertColliderTag(colliderTags[i])
    end

    return {
        tags = metaTags,
        props = spec.props,
        ---Spawn an Npc anchored at ground-contact `(obj.x, obj.y)`.
        ---@param ctx SoulSpawnContext
        ---@param obj SoulMapObject
        ---@return Npc
        spawn = function(ctx, obj)
            local sprite = assert(GArt[spec.spriteKey], "Missing Soul sprite in GArt: " .. spec.spriteKey)
            local imgW, imgH = sprite:getDimensions()
            local width = spec.width or math.floor(imgW / 4)
            local height = spec.height or math.floor(imgH / 4)
            local bodyOffsetY = -(spec.colliderHeight / 2) + (spec.colliderOffsetY or 0)
            local baseY = spec.baseY or height
            local originX = math.floor(width / 2)
            local originY = baseY + bodyOffsetY
            local spawnY = obj.y + bodyOffsetY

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

            local hurtbox = nil
            if spec.hurtbox then
                hurtbox = Util.shallowCopy(spec.hurtbox)
                hurtbox.offsetY = (spec.hurtbox.offsetY or 0) - bodyOffsetY
            end

            local hitbox = nil
            if spec.hitbox then
                hitbox = Util.shallowCopy(spec.hitbox)
                hitbox.offsetY = (spec.hitbox.offsetY or 0) - bodyOffsetY
            end

            local ai = nil
            if spec.ai and not ctx.inert then
                ai = Util.shallowCopy(spec.ai)
                ai.homeX = obj.x
                ai.homeY = spawnY
            end

            local mergedProps = (spec.props or obj.props) and Util.deepCopy(Util.merge(spec.props, obj.props)) or nil
            local hasInstanceDialogue = not ctx.inert
                and mergedProps ~= nil
                and mergedProps.dialogue ~= nil
                and mergedProps.dialogue ~= false
            local spawnTags = metaTags
            local spawnColliderTags = colliderTags
            if hasInstanceDialogue and not Tag.has(metaTags, "interactive") then
                spawnTags = Tag.merge(metaTags, { "interactive" })
                spawnColliderTags = Tag.merge(colliderTags, { "interactable" })
            end

            local npc = Npc.new({
                uid = obj.uid,
                instanceProps = mergedProps,
                x = obj.x,
                y = spawnY,
                width = width,
                height = height,
                colliderWidth = spec.colliderWidth,
                colliderHeight = spec.colliderHeight,
                shape = spec.shape,
                density = spec.density,
                group = spec.group,
                originX = originX,
                originY = originY,
                sortOffsetY = (spec.sortOffsetY or 0) - bodyOffsetY,
                elevation = obj.elevation or Height.toPixels(obj.apex),
                speed = spec.speed,
                direction = spec.direction,
                spriteSheet = sprite,
                physics = ctx.physics,
                inert = ctx.inert,
                navGraph = ctx.navGraph,
                ai = ai,
                linearDamping = spec.linearDamping,
                health = spec.health,
                team = spec.team,
                hurtbox = hurtbox,
                hitbox = hitbox,
                shadow = shadow,
                tags = spawnTags,
                colliderTags = spawnColliderTags,
            })

            if ai and ai.type == "chase" and ctx.player then
                npc:setChaseTarget(ctx.player)
            end

            if not ctx.inert and Tag.has(spawnTags, "interactive") then
                local instanceProps = npc.instanceProps or {}
                npc.interactPrompt = instanceProps.interactPrompt or spec.interactPrompt or "Talk"
            end

            if hasInstanceDialogue then
                npc.interact = function(_, interactor)
                    if spec.onInteract then
                        spec.onInteract(npc, interactor)
                    elseif interactor and interactor.getPosition then
                        npc:facePosition(interactor:getPosition())
                    end
                    if ctx.openDialogue then
                        local props = npc.instanceProps or {}
                        ctx.openDialogue({ pages = props.dialogue, speaker = props.speaker, portrait = props.portrait })
                    end
                end
            elseif spec.onInteract and not ctx.inert then
                npc.interact = spec.onInteract
            end

            return npc
        end,
    }
end

return soulFactory
