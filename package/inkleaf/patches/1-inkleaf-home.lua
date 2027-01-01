-- Show the native home screen, and load KOReader behind it while the user picks
-- a book. KOReader must not read or grab the touchscreen until home has exited:
-- opening input devices is recorded here and done by 21-inkleaf-wait.lua.
-- On any failure, continue normally and let 2-inkleaf.lua draw the shelf.
local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
if not arg or arg[1] ~= "/mnt/us/documents" then return end
local function now()
    local s, us = require("ffi/util").gettime()
    return tonumber(s) * 1000 + tonumber(us) / 1000
end
local result, marker = home.."/home.action", home.."/home.loading"
local function exists(path)
    local f = io.open(path, "rb")
    if f then f:close() end
    return f ~= nil
end
local started = now()
os.remove(result)
io.stdout:flush()
local pipe = io.popen("exec '"..home.."/home' '"..home.."' fonts/noto", "r")
-- "shown" means home has drawn its first frame and owns the touchscreen.
if not pipe or pipe:read("*l") ~= "shown" then
    if pipe then pipe:close() end
    print("InkLeaf native home unavailable")
    return
end
print(string.format("InkLeaf timing: home shown %.0f ms", now() - started))

local bg = {home = home, marker = marker, now = now, started = started}
-- Wait for home to close, then act on its result. Safe to call more than once.
function bg.finish()
    if bg.done then return end
    bg.done = true
    local time = (pipe:read("*l") or ""):match("^ok (%d+)")
    pipe:close()
    local f = time and io.open(result, "rb")
    if not f then
        print("InkLeaf native home stopped early")
        return
    end
    local action, path = f:read("*l"), f:read("*l")
    f:close()
    os.remove(result)
    if action == "exit" then
        os.remove(marker)
        io.stdout:flush()
        os.exit(0, false)
    end
    bg.action, bg.path = action, path
    package.loaded.inkleaf_timer = {start = tonumber(time), now = now}
    if action == "settings" or action == "files" then package.loaded.inkleaf_start = action end
end

-- Load in the background only when that cannot disturb the home screen: not if it
-- crashed last time, and not if KOReader would rotate or invert the display.
local ok, saved = pcall(dofile, home.."/settings.reader.lua")
saved = ok and type(saved) == "table" and saved or {}
if exists(marker) or saved.night_mode or (saved.closed_rotation_mode or 0) ~= 0 then
    print("InkLeaf: background loading is off")
    bg.finish()
    if bg.action == "open" and bg.path ~= "" then arg[1] = bg.path end
    return
end
local f = io.open(marker, "wb")
if f then f:close() end
package.loaded.inkleaf_bg = bg

-- Notice an early choice between modules, so Exit never waits for KOReader.
local plain = require
bg.require = plain
function require(name)
    if not bg.done and not package.loaded[name] and exists(result) then bg.finish() end
    return plain(name)
end

package.preload["device/kindle/device"] = function(name)
    local dev = assert(loadfile("frontend/device/kindle/device.lua"))(name)
    local open = assert(dev.openInputDevices)
    dev.openInputDevices = function(self)
        local input, queue = self.input, {}
        local was_open, was_fdopen = rawget(input, "open"), rawget(input, "fdopen")
        input.open = function(_, ...) queue[#queue + 1] = {"open", ...} end
        input.fdopen = function(_, ...) queue[#queue + 1] = {"fdopen", ...} end
        local good, err = pcall(open, self)
        input.open, input.fdopen = was_open, was_fdopen
        assert(good, err)
        bg.openInput = function()
            local ffi = require("ffi")
            require("ffi/posix_h")
            local buf = ffi.new("uint8_t[4096]")
            for _, q in ipairs(queue) do
                if q[1] == "fdopen" then
                    -- Forget taps made while nobody was listening.
                    local flags = ffi.C.fcntl(q[2], 3)  -- F_GETFL
                    if flags >= 0 and require("bit").band(flags, ffi.C.O_NONBLOCK) ~= 0 then
                        for _ = 1, 64 do if ffi.C.read(q[2], buf, 4096) <= 0 then break end end
                    end
                end
                input[q[1]](input, q[2], q[3], q[4])
            end
        end
    end
    return dev
end
