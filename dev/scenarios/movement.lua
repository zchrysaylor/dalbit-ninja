---Check player steering, landing poses, and the mid-air flip against real terrain.
---@param s scenario
return function(s)
    local realm, player = s.realm(), s.player()
    local anim = player.animations
    local function landed()
        return not player.isAirborne
    end
    local function frames(seconds)
        return math.ceil(seconds * s.hz())
    end

    -- Diagonal movement normalizes speed and coasts cleanly to idle.
    s.press(KEY_LEFT)
    s.press(KEY_UP)
    s.waitSeconds(0.5)
    local vx, vy = player:getLinearVelocity()
    s.expect(math.abs(math.sqrt(vx * vx + vy * vy) - player.speed) < 0.1, "diagonals keep walk speed")
    local releaseX, releaseY = player.x, player.y
    s.release(KEY_LEFT)
    s.release(KEY_UP)
    s.wait()
    s.expect(anim.pose == "stop" and anim.current == anim.back.stop, "stopping enters back-facing stop pose")
    s.screenshot("stop-back")
    s.expect(
        s.waitUntil(function()
            local sx, sy = player:getLinearVelocity()
            return anim.pose == "idle" and sx == 0 and sy == 0
        end, frames(0.5)),
        "coasts and settles to idle"
    )
    local coast = math.sqrt((player.x - releaseX) ^ 2 + (player.y - releaseY) ^ 2)
    s.expect(coast > 1 and coast < 5, string.format("coasts a short distance (%.2fpx)", coast))

    -- Mid-air flip while descending preserves phase across a turn, ignores a 3rd press, and adds two height steps.
    s.tap(KEY_JUMP)
    s.expect(anim.pose == "jump", "takeoff enters jump pose immediately")
    s.expect(
        s.waitUntil(function()
            return player.vz < 0 and anim.pose == "fall"
        end, frames(35 / 60)),
        "descending normal jump enters fall pose"
    )
    s.tap(KEY_JUMP)
    s.expect(player.vz > 0 and anim.pose == "flip", "second press flips while descending")
    s.waitSeconds(4 / 60)
    s.press(KEY_LEFT)
    s.tap(KEY_JUMP)
    s.expect(anim.current == anim.front.flip and anim.left, "turn during flip switches view and mirrors")
    s.screenshot("flip-mid")
    s.release(KEY_LEFT)
    s.expect(
        s.waitUntil(function()
            return anim.pose == "fall"
        end, frames(0.25)),
        "spin opens into fall pose"
    )
    local peak = player.z
    s.expect(
        s.waitUntil(function()
            peak = math.max(peak, player.z)
            return landed()
        end, frames(0.75)),
        "flip lands cleanly"
    )
    s.expect(math.abs(peak - (21.6 + 2 * TILE_Z)) < 0.5, string.format("flip adds two steps (peak=%.1f)", peak))
    s.expect(anim.pose == "stop", "touchdown enters landing pose")
    s.screenshot("flip-land")
    s.expect(
        s.waitUntil(function()
            return anim.pose == "idle"
        end, frames(0.5)),
        "landing settles into idle"
    )

    -- Normal jump cannot scale the 32px plateau; jumping + flipping can, and walking off a ledge only allows a brief coyote jump.
    realm:loadMap("test-plateau", 128, 144)
    s.press(KEY_UP)
    s.tap(KEY_JUMP)
    s.expect(s.waitUntil(landed, frames(40 / 60)) and player.elevation == 0, "normal jump stays below 32px rim")
    s.tap(KEY_JUMP)
    s.waitSeconds(8 / 60)
    s.tap(KEY_JUMP)
    s.expect(s.waitUntil(landed, frames(50 / 60)) and player.elevation == 32, "flip climbs onto 32px plateau")
    s.release(KEY_UP)
    s.waitSeconds(10 / 60)
    s.screenshot("on-plateau")

    local function walkOffRim()
        s.press(KEY_DOWN)
        s.expect(
            s.waitUntil(function()
                return player.isAirborne
            end, frames(50 / 60)),
            "walks off plateau rim"
        )
        s.release(KEY_DOWN)
    end

    walkOffRim()
    s.tap(KEY_JUMP)
    s.expect(player.vz > 0 and anim.pose == "jump", "coyote time allows a jump just after leaving a ledge")
    s.waitUntil(landed, frames(1.0))

    -- Flip window expires over a longer drop, and overhead ceilings still clamp a boosted jump.
    realm:loadMap("test-plateau", 128, 120, 4)
    s.press(KEY_DOWN)
    s.tap(KEY_JUMP)
    s.waitSeconds(0.6)
    s.release(KEY_DOWN)
    s.tap(KEY_JUMP)
    s.expect(player.isAirborne and player.vz < 0 and anim.pose == "fall", "flip window expires over a longer drop")
    s.waitUntil(landed, frames(0.5))

    realm:loadMap("test-plateau", 256, 80)
    s.expect(anim.pose == "idle", "entering a new map resets to idle")
    s.tap(KEY_JUMP)
    s.tap(KEY_JUMP)
    s.expect(anim.pose == "flip", "fresh jump after map load can flip")
    s.waitUntil(function()
        return player.vz <= 0
    end, frames(0.2))
    s.expect(player.z == 24 - player.zHeight and player.elevation == 0, "ceiling clamps boosted jump")
end
