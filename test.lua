-- Run with KO_HOME=build. The real native module handles layout and hit testing.
local home=assert(os.getenv("KO_HOME"))
assert(home=="build")
local path="/mnt/us/documents/"
local titles={"After the Rain","Autumn Letters","City Atlas","Cobalt","East by Sea",
    "Field Notes","Last Light","Little Islands","North Wind","On Paper","Tiếng Việt"}
local f=assert(io.open(home.."/catalog","wb"))
for i,name in ipairs(titles) do f:write(path..name..(i==11 and ".pdf" or ".epub").."\0") end
f:close()
local p=package.loaded
local fm,screen,opened,quit,scheduled,settings={},nil,nil,false,nil,{}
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
local painted={}
p["ui/widget/textwidget"]=obj:extend{getSize=function() return {w=40,h=22} end,
    paintTo=function(t) painted[t.text]=true end,free=function() end}
p["ffi/blitbuffer"]={paintRect=function() end,blitFrom=function() end}
p["libs/libkoreader-lfs"]={attributes=function(file,attr)
    if file:match("ifo$") then return "file" end
    return {size=10,modification=100}
end,mkdir=function() end}
p["readhistory"]={hist={{file=path.."Cobalt.epub"}}}
p["ui/widget/booklist"]={getBookInfo=function() return {percent_finished=.68} end}
p["lua-ljsqlite3/init"]={open=function() return {rowexec=function() return 5,7200,300 end,close=function() end} end}
p["ffi/sha2"]={md5=function() return "test" end}
p.json={encode=function() return "{}" end}
local img={getWidth=function() return 200 end,getHeight=function() return 300 end,free=function() end}
p["ui/renderimage"]={scaleBlitBuffer=function() return img end}
p["document/documentregistry"]={openDocument=function()
    return {getProps=function() return {authors="Sample Author"} end,
        getCoverPageImage=function() return img end,close=function() end}
end}
G_reader_settings={readSetting=function(_,k,d) if settings[k]==nil then return d end; return settings[k] end,
    saveSetting=function(_,k,v) settings[k]=v end}
p["ui/uimanager"]={show=function(_,s) screen=s end,close=function() screen=nil end,
    quit=function() quit=true end,setDirty=function() end,
    scheduleIn=function(_,t,fn) scheduled=fn end,unschedule=function() scheduled=nil end}
p["apps/reader/readerui"]={showReader=function(_,file)
    opened=file; settings.lastfile=file; screen:onShowingReader()
end}
dofile("package/inkleaf/patches/2-inkleaf.lua")
local function paint()
    painted={}
    screen:paintTo(p["ffi/blitbuffer"],0,0)
end
local function tap(x,y)
    screen:onShelfTap(nil,{pos={x=x*1072,y=y*1448}})
    if screen then paint() end
end
fm:showFiles()
assert(#screen.visible==4)
for i=1,4 do assert(scheduled)() end
paint()
assert(painted["Cobalt"] and painted["68% read"] and painted["Sample Author"])
tap(.35,.95)
assert(screen.state.pages==2)
screen:onShelfSwipe(nil,{direction="west"})
tap(.5,.2)
assert(opened==path.."Little Islands.epub" and not screen)
fm:showFiles()
tap(.64,.12)
assert(#screen.visible==1)
tap(.4,.21)
assert(opened==path.."Tiếng Việt.pdf")
fm:showFiles()
tap(.12,.96)
tap(.4,.2)
assert(not screen and opened:match("pdf$") and not scheduled)
fm:showFiles()
tap(.62,.96)
assert(painted["2h 00m"] and painted["0h 05m"])
tap(.88,.96)
for i=0,4 do tap(.7,.17+.114*i) end
assert(settings.inkleaf_compact and settings.inkleaf_covers==false)
assert(settings.screensaver_type=="cover" and settings.vocabulary_builder.enabled and next(settings.dicts_order))
tap(.35,.96)
assert(screen.state.rows==9)
tap(.93,.04)
assert(quit)
print("Home, covers, navigation, progress, stats, settings, resume and exit passed")
