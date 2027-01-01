local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
local FM = require("apps/filemanager/filemanager")
local UI = require("ui/uimanager")
local Screen = require("device").screen
local BB = require("ffi/blitbuffer")
local Font = require("ui/font")
local Text = require("ui/widget/textwidget")
local Geom = require("ui/geometry")
local Range = require("ui/gesturerange")
local Shelf = require("ui/widget/container/inputcontainer"):extend{ covers_fullscreen = true }
local normal = FM.showFiles
local active, books, page, filter = nil, {}, 1, 1
local tabs = {"All", "EPUB", "PDF", "Other"}
local function title(path)
    return (path:match("([^/]+)%.[^.]+$") or path):gsub("[_%c]", " ")
end
local file = io.open(home.."/catalog", "rb")
if file then
    for path in file:read("*a"):gmatch("([^%z]+)%z") do
        local ext = path:match("%.([%w]+)$")
        if ext and path:sub(1,18) == "/mnt/us/documents/" then
            books[#books+1] = {path=path, name=title(path), ext=ext:upper()}
        end
    end
    file:close()
end
table.sort(books, function(a,b) return a.name:lower() < b.name:lower() end)

function Shelf:init()
    local w,h = Screen:getWidth(),Screen:getHeight()
    self.dimen = Geom:new{x=0,y=0,w=w,h=h}
    self.ges_events = {
        ShelfTap = {Range:new{ges="tap",range=self.dimen}},
        ShelfSwipe = {Range:new{ges="swipe",range=self.dimen}},
    }
    self.last = G_reader_settings:readSetting("lastfile")
    self.rows = h > w and 7 or 4
    self:select(filter)
end

function Shelf:select(i)
    filter = i
    self.list = {}
    for _,b in ipairs(books) do
        if i == 1 or b.ext == tabs[i] or (i == 4 and b.ext ~= "EPUB" and b.ext ~= "PDF") then
            self.list[#self.list+1] = b
        end
    end
    self.pages = math.max(1,math.ceil(#self.list/self.rows))
    page = math.min(page,self.pages)
end

function Shelf:paintTo(bb,x,y)
    local w,h = self.dimen.w,self.dimen.h
    local pad = math.floor(w*.045)
    local function rect(a,b,c,d,color)
        bb:paintRect(x+math.floor(a),y+math.floor(b),math.floor(c),math.floor(d),color or BB.COLOR_BLACK)
    end
    local function label(str,a,cy,width,size,bold,center,inverse)
        local t = Text:new{text=str,face=Font:getFace(bold and "tfont" or "cfont",size),
            fgcolor=inverse and BB.COLOR_WHITE or BB.COLOR_BLACK,max_width=math.floor(width)}
        local dim = t:getSize()
        t:paintTo(bb,x+math.floor(a+(center and (width-dim.w)/2 or 0)),y+math.floor(cy-dim.h/2))
        t:free()
    end
    rect(0,0,w,h,BB.COLOR_WHITE)
    label("InkLeaf",pad,.045*h,w*.55,30,true)
    label("Files",w*.62,.045*h,w*.19,18,false,true)
    label("Exit",w*.81,.045*h,w*.19,18,true,true)
    rect(pad,.09*h,w-2*pad,.135*h)
    label(self.last and "CONTINUE READING" or "YOUR LIBRARY",pad*1.6,.132*h,w-4*pad,14,true,false,true)
    label(self.last and title(self.last) or (#books.." books"),pad*1.6,.18*h,w-4*pad,23,true,false,true)
    for i,name in ipairs(tabs) do
        local left = (i-1)*w/4
        label(name,left,.27*h,w/4,17,i==filter,true)
        if i==filter then rect(left+pad,.302*h,w/4-2*pad,5) end
    end
    local step = .61*h/self.rows
    if #self.list==0 then label("No books here. Try Files.",0,h*.5,w,20,false,true) end
    for i=1,self.rows do
        local b = self.list[(page-1)*self.rows+i]
        if not b then break end
        local top = .31*h+(i-1)*step
        rect(pad,top,w-2*pad,1)
        label(b.name,pad,top+step/2,w*.76,19,true)
        label(b.ext,w*.82,top+step/2,w*.15,14,false,true)
    end
    rect(pad,h*.92,w-2*pad,2)
    label("‹  Prev",0,.96*h,w*.3,18,true,true)
    label(page.." / "..self.pages.."   ·   "..#self.list,w*.3,.96*h,w*.4,16,false,true)
    label("Next  ›",w*.7,.96*h,w*.3,18,true,true)
end

function Shelf:onShowingReader()
    active = nil
    UI:close(self)
end
function Shelf:turn(delta)
    local next_page = math.max(1,math.min(self.pages,page+delta))
    if page ~= next_page then page=next_page; UI:setDirty(self,"ui") end
    return true
end
function Shelf:onShelfSwipe(_,g)
    return self:turn(g.direction=="west" and 1 or g.direction=="east" and -1 or 0)
end
function Shelf:onShelfTap(_,g)
    local x,y = g.pos.x/self.dimen.w,g.pos.y/self.dimen.h
    local path
    if y<.09 then
        if x>=.81 then
            self:onShowingReader()
            UI:quit()
        elseif x>=.62 then
            self:onShowingReader()
            normal(FM,"/mnt/us/documents")
        end
    elseif y<.225 then
        path=self.last
    elseif y<.31 then
        page=1
        self:select(math.min(4,math.floor(x*4)+1))
        UI:setDirty(self,"ui")
    elseif y<.92 then
        local b=self.list[(page-1)*self.rows+1+math.floor((y-.31)*self.rows/.61)]
        path=b and b.path
    else
        return self:turn(x<.3 and -1 or x>=.7 and 1 or 0)
    end
    if path then require("apps/reader/readerui"):showReader(path) end
    return true
end
function FM:showFiles(dir,focus,selected)
    if selected or self.instance then return normal(self,dir,focus,selected) end
    if not active then
        active=Shelf:new{}
        UI:show(active)
    end
end
