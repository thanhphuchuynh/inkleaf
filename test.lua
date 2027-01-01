-- Run from InkLeaf with KO_HOME pointing to a disposable test directory.
local home = assert(os.getenv("KO_HOME"))
local f = assert(io.open(home.."/catalog","wb"))
for i=1,10 do f:write("/mnt/us/documents/"..i..".EPUB\0") end
f:write("/mnt/us/documents/Tiếng Việt.pdf\0")
f:close()
local p = package.loaded
local fm, screen, opened, quit = {}, nil, nil, false
p.datastorage={getDataDir=function() return home end}
p["apps/filemanager/filemanager"]=fm
p.device={screen={getWidth=function() return 1072 end,getHeight=function() return 1448 end}}
local obj={}
function obj:extend(v) return setmetatable(v,{__index=self}) end
function obj:new(v) v=self:extend(v); if v.init then v:init() end; return v end
p["ui/widget/container/inputcontainer"]=obj
p["ui/geometry"]=obj
p["ui/gesturerange"]=obj
p["ui/font"]={getFace=function() return {} end}
p["ui/widget/textwidget"]=obj:extend{getSize=function() return {w=40,h=22} end,paintTo=function() end,free=function() end}
p["ffi/blitbuffer"]={paintRect=function() end}
G_reader_settings={readSetting=function() return opened end}
p["ui/uimanager"]={show=function(_,s) screen=s end,close=function() screen=nil end,
    quit=function() quit=true end,setDirty=function() end}
p["apps/reader/readerui"]={showReader=function(_,path) opened=path;screen:onShowingReader() end}
dofile("package/inkleaf/patches/2-inkleaf.lua")
fm:showFiles()
assert(#screen.list==11 and screen.pages==2)
screen:paintTo(p["ffi/blitbuffer"],0,0)
screen:onShelfSwipe(nil,{direction="west"})
local function tap(x,y) screen:onShelfTap(nil,{pos={x=x*1072,y=y*1448}}) end
tap(.5,.36)
assert(opened=="/mnt/us/documents/7.EPUB" and not screen)
fm:showFiles()
tap(.64,.27)
assert(#screen.list==1)
tap(.4,.35)
assert(opened=="/mnt/us/documents/Tiếng Việt.pdf")
fm:showFiles()
tap(.4,.15)
assert(not screen and opened:match("pdf$"))
fm:showFiles()
tap(.94,.04)
assert(quit)
print("Shelf tests passed")
