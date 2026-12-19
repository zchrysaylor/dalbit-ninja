---Array tag helpers for metadata `tags` (plain `string[]`) plus tag queries for flat scantling registries.
---Box2D collider tags are a separate set owned by `collider` (see `physics.lua`).
local physicsIgnore = require("src.engine.physicsIgnore")

local Tag = {}

---Merge tag lists in order, skipping `nil` lists and dropping duplicates (first occurrence wins).
---@param ... string[]? Tag lists to merge.
---@return string[] merged Fresh list (empty when no tags are given).
function Tag.merge(...)
    local merged, seen = {}, {}
    for i = 1, select("#", ...) do
        local tags = select(i, ...)
        if tags then
            for _, tag in ipairs(tags) do
                if not seen[tag] then
                    seen[tag] = true
                    merged[#merged + 1] = tag
                end
            end
        end
    end
    return merged
end

---Return whether `tags` contains `tag`.
---@param tags? string[]
---@param tag string
---@return boolean
function Tag.has(tags, tag)
    if not tags then
        return false
    end
    for i = 1, #tags do
        if tags[i] == tag then
            return true
        end
    end
    return false
end

---Return whether `tags` contains every tag in `required` (true for an empty `required`; false when either is nil).
---@param tags? string[]
---@param required? string[]
---@return boolean
function Tag.hasAll(tags, required)
    if not tags or not required then
        return false
    end
    for i = 1, #required do
        if not Tag.has(tags, required[i]) then
            return false
        end
    end
    return true
end

---Return whether `tags` contains at least one tag in `candidates`.
---@param tags? string[]
---@param candidates? string[]
---@return boolean
function Tag.hasAny(tags, candidates)
    if not tags or not candidates then
        return false
    end
    for i = 1, #candidates do
        if Tag.has(tags, candidates[i]) then
            return true
        end
    end
    return false
end

---Tag queries over a flat `id -> { tags?: string[] }` registry, provided through its metatable so
---`pairs(registry)` still yields only entries.
---@class TagRegistry
local RegistryMethods = {}
local REGISTRY_META = { __index = RegistryMethods }

---@param registry table<string, {tags?: string[]}>
---@param predicate fun(tags?: string[]): boolean
---@return string[] ids Matching IDs sorted ascending.
local function collectIds(registry, predicate)
    local ids = {}
    for id, entry in pairs(registry) do
        if predicate(entry.tags) then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return ids
end

---Return whether entry `id` carries metadata `tag`.
---@param id string
---@param tag string
---@return boolean
function RegistryMethods:hasTag(id, tag)
    physicsIgnore.assertMetadataTag(tag)
    local entry = rawget(self, id)
    return entry ~= nil and Tag.has(entry.tags, tag)
end

---Return sorted IDs of entries carrying metadata `tag`.
---@param tag string
---@return string[]
function RegistryMethods:getByTag(tag)
    physicsIgnore.assertMetadataTag(tag)
    return collectIds(self, function(tags)
        return Tag.has(tags, tag)
    end)
end

---Return sorted IDs of entries carrying every metadata tag in `tags`.
---@param tags string[]
---@return string[]
function RegistryMethods:getByTags(tags)
    for i = 1, #tags do
        physicsIgnore.assertMetadataTag(tags[i])
    end
    return collectIds(self, function(entryTags)
        return Tag.hasAll(entryTags, tags)
    end)
end

---Return sorted IDs of entries carrying any metadata tag in `tags`.
---@param tags string[]
---@return string[]
function RegistryMethods:getByAnyTag(tags)
    for i = 1, #tags do
        physicsIgnore.assertMetadataTag(tags[i])
    end
    return collectIds(self, function(entryTags)
        return Tag.hasAny(entryTags, tags)
    end)
end

---Return every distinct tag used across the registry, sorted ascending.
---@return string[]
function RegistryMethods:getAllTags()
    local all, seen = {}, {}
    for _, entry in pairs(self) do
        local tags = entry.tags
        if tags then
            for i = 1, #tags do
                local tag = tags[i]
                if not seen[tag] then
                    seen[tag] = true
                    all[#all + 1] = tag
                end
            end
        end
    end
    table.sort(all)
    return all
end

---Attach `TagRegistry` query methods to `registry` via its metatable (adds no keys to the table itself).
---@generic T : table
---@param registry T
---@return T
function Tag.attach(registry)
    assert(getmetatable(registry) == nil, "Tag.attach: registry already has a metatable")
    return setmetatable(registry, REGISTRY_META)
end

return Tag
