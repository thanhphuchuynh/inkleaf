-- Sleep screen: a saved word to remember, in the sentence where you met it.
local M = {}
local home = os.getenv("KO_HOME")
local S = G_reader_settings

-- Words still being learned come first. Returns word, sentence.
function M.pick()
    local learning, all = {}, {}
    local f = io.open(home.."/cards.tsv", "rb")
    if not f then return end
    for line in f:lines() do
        local c = {}
        for v in (line.."\t"):gmatch("([^\t]*)\t") do c[#c + 1] = v end
        if #c >= 11 and c[1] ~= "" then
            all[#all + 1] = c
            if (tonumber(c[3]) or 0) < 6 and c[11] ~= "" then learning[#learning + 1] = c end
        end
    end
    f:close()
    local list = #learning > 0 and learning or all
    if #list == 0 then return end
    local c = list[math.floor(os.time() / 7) % #list + 1]
    if c[1] == M.last and #list > 1 then c = list[(math.floor(os.time() / 7) + 1) % #list + 1] end
    M.last = c[1]
    return c[1], c[11]
end
local function widget(word, sentence)
    local Screen, Font, BB = require("device").screen, require("ui/font"), require("ffi/blitbuffer")
    local Text, Box = require("ui/widget/textwidget"), require("ui/widget/textboxwidget")
    local w, h = Screen:getWidth(), Screen:getHeight()
    local function line(bb, text, y, size, bold)
        local t = Text:new{text = text, face = Font:getFace(bold and "tfont" or "cfont", size), max_width = math.floor(w * .9)}
        t:paintTo(bb, math.floor((w - t:getSize().w) / 2), y)
        t:free()
    end
    local W = require("ui/widget/widget"):extend{}
    function W:getSize() return {w = w, h = h} end
    function W:paintTo(bb)
        bb:paintRect(0, 0, w, h, BB.COLOR_WHITE)
        line(bb, "Do you remember this word?", math.floor(h * .09), 17)
        line(bb, word, math.floor(h * .27), 56, true)
        if sentence ~= "" then
            local text = Box.PTF_HEADER..sentence:gsub("\1", Box.PTF_BOLD_START):gsub("\2", Box.PTF_BOLD_END)
            local t = Box:new{text = text, face = Font:getFace("cfont", 24), width = math.floor(w * .8), height = math.floor(h * .36), alignment = "center",
                line_height = .4, height_adjust = true, height_overflow_show_ellipsis = true}
            t:paintTo(bb, math.floor(w * .1), math.floor(h * .42))
            t:free()
        end
        line(bb, "Sleeping. Press the power button to wake.", math.floor(h * .92), 14)
    end
    return W:new{dimen = require("ui/geometry"):new{x = 0, y = 0, w = w, h = h}}
end
function M.install()
    local Saver = require("ui/screensaver")
    local show = Saver.show
    function Saver:show()
        local word, sentence
        if self.ui and not self.event_message and S:readSetting("inkleaf_sleep_word") ~= false and S:readSetting("screensaver_delay") ~= "gesture" then
            word, sentence = M.pick()
        end
        if not word then return show(self) end
        local Device, UI = require("device"), require("ui/uimanager")
        Device.screen_saver_mode = true
        Device.orig_rotation_mode = nil
        local turned = Device.screen:getRotationMode()
        if turned % 2 == 1 then
            Device.orig_rotation_mode = turned
            Device.screen:setRotationMode(Device.screen.DEVICE_ROTATED_UPRIGHT)
        end
        UI:setIgnoreTouchInput(false)
        self.screensaver_widget = require("ui/widget/screensaverwidget"):new{widget = widget(word, sentence),
            background = require("ffi/blitbuffer").COLOR_WHITE, covers_fullscreen = true}
        self.screensaver_widget.modal = true
        UI:show(self.screensaver_widget, "full")
    end
end
return M
