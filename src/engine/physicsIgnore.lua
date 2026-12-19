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

---@type table<ColliderTag, table<ColliderTag, true>>
local DEFAULT_IGNORE_SET = {}
for tagA, others in pairs(physicsIgnore.DEFAULT_RULES) do
    DEFAULT_IGNORE_SET[tagA] = DEFAULT_IGNORE_SET[tagA] or {}
    for _, tagB in ipairs(others) do
        DEFAULT_IGNORE_SET[tagB] = DEFAULT_IGNORE_SET[tagB] or {}
        DEFAULT_IGNORE_SET[tagA][tagB] = true
        DEFAULT_IGNORE_SET[tagB][tagA] = true
    end
end

---Return true when `DEFAULT_RULES` symmetrically ignores collisions between `tagA` and `tagB`.
---@param tagA ColliderTag
---@param tagB ColliderTag
---@return boolean
function physicsIgnore.defaultIgnores(tagA, tagB)
    local rules = DEFAULT_IGNORE_SET[tagA]
    return rules ~= nil and rules[tagB] == true
end

---Return true when any tag in `tagList` ignores `tag` under `DEFAULT_RULES`.
---@param tag ColliderTag
---@param tagList? ColliderTag[]
---@return boolean
function physicsIgnore.tagsIgnore(tag, tagList)
    local rules = DEFAULT_IGNORE_SET[tag]
    if not rules or not tagList then
        return false
    end
    for i = 1, #tagList do
        if rules[tagList[i]] then
            return true
        end
    end
    return false
end

---Return true when any tag on `col` ignores `tag` under `DEFAULT_RULES`.
---@param col collider
---@param tag ColliderTag
---@return boolean
function physicsIgnore.colliderIgnores(col, tag)
    local rules = DEFAULT_IGNORE_SET[tag]
    if not rules or not col or not col.tags then
        return false
    end
    for colTag in pairs(col.tags) do
        if rules[colTag] then
            return true
        end
    end
    return false
end

return physicsIgnore
