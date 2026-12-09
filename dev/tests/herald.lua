---@param t TestHarness
return function(t)
    t.test("hearken and decree deliver arguments in registration order", function()
        local eventName = "test:order"
        Herald.clear(eventName)
        local seen = {}
        local u1 = Herald.hearken(eventName, function(a, b)
            table.insert(seen, "1:" .. a .. ":" .. b)
        end)
        local u2 = Herald.hearken(eventName, function(a, b)
            table.insert(seen, "2:" .. a .. ":" .. b)
        end)

        Herald.decree(eventName, "x", 7)
        t.eq(#seen, 2)
        t.eq(seen[1], "1:x:7")
        t.eq(seen[2], "2:x:7")

        u1()
        u2()
        Herald.clear(eventName)
    end)

    t.test("returning false halts propagation", function()
        local eventName = "test:halt"
        Herald.clear(eventName)
        local secondCalled = false
        Herald.hearken(eventName, function()
            return false
        end)
        Herald.hearken(eventName, function()
            secondCalled = true
        end)

        local halted = Herald.decree(eventName)
        t.eq(halted, true)
        t.eq(secondCalled, false)
        Herald.clear(eventName)
    end)

    t.test("muster groups subscriptions and unhearkenAll cleans them up", function()
        local evA = "test:muster_a"
        local evB = "test:muster_b"
        Herald.clear(evA)
        Herald.clear(evB)

        local count = 0
        local muster = Herald.muster()
        muster:hearken(evA, function()
            count = count + 1
        end)
        muster:hearken(evB, function()
            count = count + 10
        end)

        Herald.decree(evA)
        Herald.decree(evB)
        t.eq(count, 11)

        muster:unhearkenAll()
        Herald.decree(evA)
        Herald.decree(evB)
        t.eq(count, 11, "no handlers should run after unhearkenAll")

        Herald.clear(evA)
        Herald.clear(evB)
    end)

    t.test("mid-emission unsubscribe compacts safely without skipping siblings", function()
        local ev = "test:mid_unsub"
        Herald.clear(ev)
        local log = {}
        local unsub1
        unsub1 = Herald.hearken(ev, function()
            table.insert(log, "a")
            unsub1()
        end)
        Herald.hearken(ev, function()
            table.insert(log, "b")
        end)

        Herald.decree(ev)
        Herald.decree(ev)
        t.eq(#log, 3)
        t.eq(log[1], "a")
        t.eq(log[2], "b")
        t.eq(log[3], "b")
        Herald.clear(ev)
    end)
end
