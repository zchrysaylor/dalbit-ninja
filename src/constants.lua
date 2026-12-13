--- Global constants for virtual resolution, window size, input keys, and timing rates.
--- Loaded once via src/deps.lua and accessible from all modules as globals.

-- maintain 3:2 aspect ratio to match virtual window
WINDOW_WIDTH = 1080
WINDOW_HEIGHT = 720

-- keyboard constants for configurability
KEY_UP = "w"
KEY_DOWN = "s"
KEY_LEFT = "a"
KEY_RIGHT = "d"

-- TODO: move key constants to input.lua?
KEY_DEBUG_COLLIDERS = "."
KEY_DEBUG_MENU = ","
KEY_INTERACT = "e"
KEY_HANDBRAKE = "b"
KEY_DIRECTORY = "m"
KEY_JUMP = "space"
KEY_EDITOR = "tab"
KEY_MENU = "escape"
KEY_CONFIRM = "return"
KEY_CONFIRM_ALT = "kpenter"
-- arrow keys navigate menus alongside WASD
KEY_NAV_UP = "up"
KEY_NAV_DOWN = "down"
KEY_NAV_LEFT = "left"
KEY_NAV_RIGHT = "right"
-- "lgui"/"rgui" are the left/right Command keys on macOS (Windows key elsewhere)
KEY_SECONDARY_ATTACK = "lgui"
KEY_SECONDARY_ATTACK_ALT = "rgui"

-- mouse button constants (LOVE numbering: 1 = left, 2 = right, 3 = middle)
MOUSE_PRIMARY = 1
MOUSE_SECONDARY = 2
MOUSE_MIDDLE = 3

-- rate in seconds of the start screen fade duration
FADE_RATE = 0.6

-- true when running unpacked from the workspace; gates dev-only tools like the live map editor
DEV_MODE = not love.filesystem.isFused()

-- vertical pixel height of one elevation step (2 steps = one 16px wall tile)
TILE_Z = 8
-- maximum height in pixels a grounded Vessel automatically steps up without jumping
STEP_UP = TILE_Z

-- default for player/souls so their colliders pass through each other unless tagged "pushable"
COLLISION_GROUP_PASS_THROUGH = -1

-- Box2D fixture category bit flags. Body fixtures use the default category. Hitbox and hurtbox
-- sensors only overlap each other, so attacks never contact walls or bodies directly.
COLLISION_CATEGORY_DEFAULT = 1
COLLISION_CATEGORY_HITBOX = 2
COLLISION_CATEGORY_HURTBOX = 4
