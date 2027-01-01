-- Touchscreen handover with the Kindle build of KOReader and a FIFO as touchscreen.
-- Run by test_kindle.sh from KOReader's folder.
require("setupkoenv")
local ffi = require("ffi")
local C = ffi.C
require("ffi/posix_h"); require("ffi/linux_input_h"); require("ffi/fbink_input_h")
ffi.cdef[[void *calloc(size_t, size_t); ssize_t write(int, const void *, size_t);]]
local home = os.getenv("KO_HOME")
local function read(path) local f = io.open(path); if not f then return "" end; local s = f:read("*a"); f:close(); return s end

arg = {"/mnt/us/documents"}
dofile(home.."/patches/1-inkleaf-home.lua")
assert(package.loaded.inkleaf_bg, "background loading did not start")

G_defaults = require("luadefaults"):open()
G_reader_settings = require("luasettings"):open(home.."/settings.reader.lua")
local fast = 0
package.loaded["ffi/framebuffer_mxcfb"] = {new = function(_, o)
    o._MTK_ToggleFastMode = function(_, on) if on then fast = fast + 1 end end
    o.getRawSize = function() return {x = 0, y = 0, w = 1072, h = 1448} end
    return setmetatable(o, {__index = function() return function() return 0 end end})
end}
-- One fake touchscreen, found the way FBInk reports it.
os.execute("mkfifo /tmp/touch")
local fd = C.open("/tmp/touch", bit.bor(C.O_RDWR, C.O_NONBLOCK))
assert(fd >= 0)
local loadlib = ffi.loadlib
ffi.loadlib = function(name, ...)
    if name ~= "fbink_input" then return loadlib(name, ...) end
    return {fbink_input_scan = function(_, _, _, count)
        local d = ffi.cast("FBInkInputDevice *", C.calloc(1, ffi.sizeof("FBInkInputDevice")))
        d.fd, d.matched, d.path, d.name, count[0] = fd, true, "/dev/input/event1", "pt_mt", 1
        d.type = C.INPUT_TOUCHSCREEN
        return d
    end}
end
local function event(value)
    local ev = ffi.new("struct input_event")
    ev.type, ev.code, ev.value = C.EV_ABS, C.ABS_MT_POSITION_X, value
    assert(C.write(fd, ev, ffi.sizeof(ev)) == ffi.sizeof(ev))
end
local io_open = io.open
io.open = function(path, ...)
    if path == "/proc/usid" then return {read = function() return "G00"..(os.getenv("DEVCODE")).."000000" end, close = function() end} end
    return io_open(path, ...)
end
local dev = require("device/kindle/device")
dev:init()
print("model", dev.model)
assert(dev.model == "KindleBasic4")
assert(not next(dev.input.opened_devices), "input opened while home is showing")
event(111)  -- an impatient tap while nobody listens

package.loaded.device = dev
for _, m in ipairs{"apps/reader/readerui", "ffi/mupdf"} do package.loaded[m] = {} end
package.loaded.pluginloader = {loadPlugins = function() end}
package.loaded["document/credocument"] = {engineInit = function() end}
package.loaded["apps/filemanager/filemanager"] = {}
package.loaded["ui/uimanager"] = {}
if os.getenv("BREAK") == "1" then dev.input.input = {fdopen = function() error("broken") end} end
local native, before = dev.input.input.fdopen, nil
dev.input.input.fdopen = function(...) before = read("/tmp/log"); return native(...) end
dofile(home.."/patches/21-inkleaf-wait.lua")

assert(dev.input.opened_devices["/dev/input/event1"] == fd and dev.input.opened_devices.fake_events)
assert(fast == 2, "fast refresh mode restored")
assert(not io_open(home.."/home.loading"))
assert(before == "home closed\n", "touchscreen opened before home closed")
event(222)
local ok, got = dev.input.input.waitForEvent(1, 0)
got = got and got[1] or got
print("event", ok, type(got) == "table" and got.value or got)
assert(ok and got.value == 222, "stale tap delivered")
print("KINDLE HANDOVER PASSED")
dev.input:teardown()
os.exit(0, false)
