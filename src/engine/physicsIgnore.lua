--- Default tag-pair collision ignore rules and canonical Box2D collider tag vocabulary.
--- Rules are symmetric: listing `b` under `a` also stops `b` colliding with `a`.
---@class physicsIgnore
local physicsIgnore = {}

---@alias ColliderTag
---| "soul"
---| "passThrough"
---| "pushable"
---| "effect"
---| "object"
---| "solid"
---| "block"
---| "barrier"
---| "warp"
---| "projectile"
---| "interactable"
---| "phasing"
---| "ghost"
---| "ignore"

---Canonical set of valid Box2D collider tags.
---Metadata/catalog tags (`Tag`, `scantling.tags`, `Vessel.tags`) must stay disjoint from this set.
---@type table<ColliderTag, true>
physicsIgnore.COLLIDER_TAGS = {
    soul = true,
    passThrough = true,
    pushable = true,
    effect = true,
    object = true,
    solid = true,
    block = true,
    barrier = true,
    warp = true,
    projectile = true,
    interactable = true,
    phasing = true,
    ghost = true,
    ignore = true,
}

---@type table<ColliderTag, ColliderTag[]>
physicsIgnore.DEFAULT_RULES = {
    soul = { "effect" },
    -- Non-pushable Souls pass through each other; `"pushable"` Souls omit this tag and collide solidly.
    passThrough = { "passThrough" },
    effect = { "effect", "soul", "object" },
    object = { "effect" },
    solid = {},
    block = {},
    barrier = { "barrier", "block" },
    warp = { "soul", "solid", "object", "effect", "block", "barrier", "warp", "projectile", "passThrough", "phasing" },
    phasing = { "soul" },
    ghost = { "ghost", "soul", "effect", "object", "solid" },
    ignore = {
        "ignore",
        "soul",
        "effect",
        "object",
        "solid",
        "ghost",
        "block",
        "barrier",
        "warp",
        "projectile",
        "passThrough",
        "phasing",
    },
}

---Return true if `tag` is a registered Box2D collider tag.
---@param tag string
---@return boolean
function physicsIgnore.isColliderTag(tag)
    return physicsIgnore.COLLIDER_TAGS[tag] == true
end

---Assert that `tag` is a registered Box2D collider tag (see `physicsIgnore.COLLIDER_TAGS`).
---@param tag string
---@return nil
function physicsIgnore.assertColliderTag(tag)
    assert(
        physicsIgnore.COLLIDER_TAGS[tag] == true,
        string.format(
            "Unknown collider tag '%s'; add it to physicsIgnore.COLLIDER_TAGS or use metadata tags (Vessel.tags / Tag)",
            tostring(tag)
        )
    )
end

---Assert that `tag` is not a reserved Box2D collider tag (keeps metadata tags disjoint from physics tags).
---@param tag string
---@return nil
function physicsIgnore.assertMetadataTag(tag)
    assert(
        physicsIgnore.COLLIDER_TAGS[tag] == nil,
        string.format(
            "'%s' is a Box2D collider tag and cannot be used as a metadata tag; use colliderTags / hasColliderTag instead",
            tostring(tag)
        )
    )
end

---Register every default ignore rule on `physics`.
---@param physics physics
---@return nil
function physicsIgnore.apply(physics)
    for tagA, others in pairs(physicsIgnore.DEFAULT_RULES) do
        for _, tagB in ipairs(others) do
            physics:addIgnoreRule(tagA, tagB)
        end
    end
end

return physicsIgnore
