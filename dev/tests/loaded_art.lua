local loadedArt = require("dev.loadedArt")

---@param t TestHarness
return function(t)
    t.test("art/loaded.txt lists the art the game loads", function()
        t.ok(loadedArt.isCurrent(), "art/loaded.txt is out of date; run `love . --sync-loaded-art`")
    end)
end
