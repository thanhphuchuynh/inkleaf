-- The line under a page: home, page number and the word hints switch. It takes the
-- place of KOReader's status bar. Also measures reading speed for the shelf screen.
local M = {}
local home = os.getenv("KO_HOME")
local UI, Screen, Event = require("ui/uimanager"), require("device").screen, require("ui/event")
local Text, Font, BB = require("ui/widget/textwidget"), require("ui/font"), require("ffi/blitbuffer")
M.HEIGHT = 42

local function patchFooter()
    local F = require("apps/reader/modules/readerfooter")
    local init, tap, height, mode, paint, update = F.init, F.TapFooter, F.getHeight, F.applyFooterMode, F.paintTo, F._updateFooterText
    function F:init()
        local s = G_reader_settings:readSetting("footer")
        self.inkleaf = not (s and s.disabled)
        init(self)
        if self.inkleaf then
            self.settings.reclaim_height, self.reclaim_height = false, false
            self.view.footer_visible = true
        end
    end
    function F:getHeight() return self.inkleaf and Screen:scaleBySize(M.HEIGHT) or height(self) end
    function F:applyFooterMode(...)
        mode(self, ...)
        if self.inkleaf then self.view.footer_visible, self.visibility_change = true, nil end
    end
    function F:paintTo(bb, x, y)
        if not self.inkleaf then return paint(self, bb, x, y) end
        local w, h = Screen:getWidth(), self:getHeight()
        local top, side = y + Screen:getHeight() - h, math.floor(w * .045)
        bb:paintRect(x, top, w, h, BB.COLOR_WHITE)
        local function label(text, place, bold)
            local t = Text:new{text = text, face = Font:getFace(bold and "tfont" or "cfont", 16), padding = 0}
            local s = t:getSize()
            local at = place == 1 and side or place == 2 and math.floor((w - s.w) / 2) or w - side - s.w
            t:paintTo(bb, x + at, top + math.floor((h - s.h) / 2))
            t:free()
        end
        label("‹  Home", 1)
        local chapters = self.ui.inkleaf_chapters
        local offer = chapters and tonumber(self.pageno) and chapters:offer(self.pageno)
        if offer then label(offer, 2, true)
        elseif tonumber(self.pageno) and tonumber(self.pages) then label("Page "..self.pageno.." of "..self.pages.."   ·   "..os.date("%H:%M"), 2) end
        local hints = self.ui.inkleaf_hints
        if hints and hints:english() then label("Hints: "..(hints:visible() and "on" or "off"), 3) end
    end
    function F:_updateFooterText(force, full)
        if not self.inkleaf then return update(self, force, full) end
        if force or full then
            local h = self:getHeight()
            local area = require("ui/geometry"):new{x = 0, y = Screen:getHeight() - h, w = Screen:getWidth(), h = h}
            UI:setDirty(self.view.dialog, function() return "ui", area end)
        end
    end
    function F:TapFooter(ges)
        if not self.inkleaf or not ges or self.view.flipping_visible then return tap(self, ges) end
        local at, hints = ges.pos.x / Screen:getWidth(), self.ui.inkleaf_hints
        if at < .3 then
            UI:nextTick(function() self.ui:handleEvent(Event:new("Home")) end)
            return true
        elseif at > .66 and hints and hints:english() then
            hints:toggle()
            return true
        end
        local chapters = self.ui.inkleaf_chapters
        local text, open = nil, nil
        if chapters and tonumber(self.pageno) then text, open = chapters:offer(self.pageno) end
        if text then open(); return true end
        -- The middle keeps KOReader's own action: the page settings.
    end
end

-- Words per minute, from pages that were read one after the other.
local Speed = {}
Speed.__index = Speed
function Speed:handleEvent(event)
    local handler = self[event.handler]
    if handler then return handler(self, unpack(event.args, 1, event.args.n)) end
end
function Speed:resetLayout() end
function Speed:count()
    local now, page = os.time(), self.page
    local seconds = self.since and now - self.since or 0
    if not page or seconds < 5 or seconds > 400 then return end
    local doc = self.ui.document
    if page >= doc:getPageCount() then return end
    local text = doc:getTextFromXPointers(doc:getPageXPointer(page), doc:getPageXPointer(page + 1)) or ""
    local words = select(2, text:gsub("%S+", ""))
    local speed = words * 60 / seconds
    if words > 30 and speed > 30 and speed < 700 then self.words, self.seconds = self.words + words, self.seconds + seconds end
end
function Speed:onPageUpdate(page)
    if page == self.page then return end
    if self.page and page == self.page + 1 then pcall(self.count, self) end
    self.page, self.since = page, os.time()
end
function Speed:onResume() self.since = nil end
function Speed:onCloseDocument()
    local ok, err = pcall(function()
        local path = self.ui.document.file
        local title = tostring(self.ui.doc_props and self.ui.doc_props.display_title or ""):gsub("%c", " ")
        local lines, file = {}, home.."/reading.tsv"
        local f = io.open(file, "rb")
        if f then
            for line in f:lines() do
                local p, words, seconds = line:match("^([^\t]+)\t[^\t]*\t(%d+)\t(%d+)$")
                if p and p ~= path then lines[#lines + 1] = line
                -- A short visit adds to the last one; a longer one replaces it.
                elseif p and self.seconds < 120 then self.words, self.seconds = self.words + tonumber(words), self.seconds + tonumber(seconds) end
            end
            f:close()
        end
        lines[#lines + 1] = table.concat({path, title, self.words, self.seconds}, "\t")
        f = assert(io.open(file..".new", "wb"))
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
        assert(os.rename(file..".new", file))
    end)
    if not ok then print("InkLeaf reading speed not saved:", err) end
end

function M.install()
    patchFooter()
    local RUI = require("apps/reader/readerui")
    local register = RUI.registerModule
    RUI.registerModule = function(ui, name, module, ...)
        local result = register(ui, name, module, ...)
        if name == "typeset" then register(ui, "inkleaf_speed", setmetatable({ui = ui, words = 0, seconds = 0}, Speed)) end
        return result
    end
end
return M
