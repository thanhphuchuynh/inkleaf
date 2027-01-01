-- Second half of 1-inkleaf-home.lua: load what a book needs, wait for the home
-- screen to close, then give KOReader the touchscreen and display.
local bg = package.loaded.inkleaf_bg
package.loaded.inkleaf_bg = nil
if bg then
    local function step(name, fn)
        if bg.done then return end
        local ok, err = pcall(fn)
        if not ok then print("InkLeaf preload failed:", name, err) end
    end
    step("reader", function() require("apps/reader/readerui") end)
    step("plugins", function() require("pluginloader"):loadPlugins() end)
    step("epub", function() require("document/credocument"):engineInit() end)
    step("pdf", function() require("ffi/mupdf") end)
    step("words", function()
        -- First start only: give the open home screen something to review.
        local learn = package.loaded.inkleaf_learn
        if learn and not learn.hasCards() then learn.refresh() end
    end)
    step("hints", function()
        local hints = dofile(os.getenv("KO_HOME").."/hints.lua")
        package.loaded.inkleaf_hints = hints
        if hints.level() > 0 then hints.load() end
    end)
    require = bg.require
    print(string.format("InkLeaf timing: KOReader loaded behind home %.0f ms%s",
        bg.now() - bg.started, bg.done and " (after the choice)" or ""))
    bg.finish()

    if bg.openInput then
        local ok, err = pcall(bg.openInput)
        if not ok then
            -- Never run without touch. The marker stays, so the next start is the plain one.
            print("InkLeaf could not open input devices:", err)
            io.stdout:flush()
            os.exit(1, false)
        end
    end
    local Device = require("device")
    -- Home switched the fast refresh mode off when it closed.
    if Device.isMTK and Device:isMTK() and Device.screen._MTK_ToggleFastMode then
        Device.screen:_MTK_ToggleFastMode(true)
    end
    os.remove(bg.marker)
    if bg.action == "open" and require("libs/libkoreader-lfs").attributes(bg.path, "mode") == "file" then
        local FM = require("apps/filemanager/filemanager")
        local show = FM.showFiles
        FM.showFiles = function()
            FM.showFiles = show
            require("apps/reader/readerui"):showReader(bg.path)
        end
    end
end

-- Log where the time goes when the native home opens a book.
local timer = package.loaded.inkleaf_timer
package.loaded.inkleaf_timer = nil
if timer then
    local UI = require("ui/uimanager")
    local function mark(name) print(string.format("InkLeaf timing: %s %.0f ms",name,timer.now()-timer.start)) end
    mark("KOReader ready")
    local RUI = require("apps/reader/readerui")
    local open = RUI.doShowReader
    RUI.doShowReader = function(...)
        RUI.doShowReader = open
        mark("book opening")
        open(...)
        mark("book loaded")
        UI:nextTick(function() mark("first page drawn") end)
    end
end
