local loadedArt = require("dev.loadedArt")

---@param t TestHarness
return function(t)
    t.test("art/loaded.txt lists the art the game loads", function()
        t.ok(loadedArt.sync(), "art/loaded.txt was out of date and has been rewritten; commit it and run again")
    end)
end
