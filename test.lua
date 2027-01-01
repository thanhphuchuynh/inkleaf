-- Run with KO_HOME=build. KOReader is mocked here; test_koreader.sh uses the real one.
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
local cdata=require("ffi").new("uint8_t[?]",400*300,90)
p["ffi/blitbuffer"]={paintRect=function() end,blitFrom=function() end,
    new=function(w,h) return {data=cdata,stride=w,blitFrom=function() end,free=function() end} end}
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
-- Saved words without a database: refresh and import are covered by test_koreader.sh.
local realDofile=dofile
local learn=realDofile("package/inkleaf/learn.lua")
learn.refresh=function() end
learn.import=function() return 0 end
dofile=function(path) if path:find("learn.lua",1,true) then return learn end; return realDofile(path) end
p.pluginloader={loadPlugins=function() return {} end}
p["ui/widget/textboxwidget"]=obj:extend{PTF_HEADER="",PTF_BOLD_START="",PTF_BOLD_END="",
    paintTo=function(t) painted[t.text]=true end,free=function() end}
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
-- The Lua layout must match the C++ layout used by the native home screen.
do
    local ffi=require("ffi")
    ffi.cdef(assert(io.open("shelf.h")):read("*a"))
    local lib,lua=ffi.load("build/shelf.so"),dofile("package/inkleaf/shelf.lua")
    local nodes,cases=ffi.new("InkNode[128]"),0
    for tab=0,3 do for filter=0,3 do for count=0,9 do for _,rows in ipairs{4,7,9} do for flag=0,1 do
        local pct=({0,1,68,100})[filter+1]
        local st={tab=tab,filter=filter,page=1,pages=2,count=count,rows=rows,has_last=flag,recent=flag,compact=flag,progress={[0]=pct}}
        local c=ffi.new("InkState",tab,filter,1,2,count,rows,flag,flag,flag)
        c.progress[0]=pct
        -- Learning views share the other fields, so vary them together.
        for view=0,(tab==2 and 6 or 0) do
        st.view,st.due,st.saved,st.list,st.learned=view,count*flag,count,filter%3,flag
        c.view,c.due,c.saved,c.list,c.learned=view,count*flag,count,filter%3,flag
        local list,n=lua.layout(st)
        assert(n==lib.ink_layout(c,nodes,128))
        for i=0,n-1 do
            for _,k in ipairs{"x","y","w","h","size","style","action","slot"} do assert(list[i][k]==nodes[i][k],k) end
            assert(list[i].text==(nodes[i].text~=nil and ffi.string(nodes[i].text) or nil))
        end
        for x=5,995,90 do for y=5,995,45 do assert(lua.hit(list,n,x,y)==lib.ink_hit(nodes,n,x,y)) end end
        cases=cases+1
        end
    end end end end end
    print(cases.." layouts match C++")
end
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
tap(.62,.96); tap(.62,.74)
assert(painted["2h 00m"] and painted["0h 05m"])
tap(.88,.96)
settings.vocabulary_builder.enabled=false; settings.dicts_order={}
for i=0,5 do tap(.7,.14+.1*i) end
assert(settings.inkleaf_compact and settings.inkleaf_covers==false)
assert(settings.screensaver_type=="cover" and settings.vocabulary_builder.enabled and next(settings.dicts_order) and settings.inkleaf_english_first)
tap(.35,.96)
assert(screen.state.rows==9)
-- Review in the KOReader shelf, and the same file read back by the native one.
os.remove(home.."/reviews.tsv"); os.remove(home.."/cards.tsv")
local lines={}
for i=1,12 do
    learn.cards[i]={word="word"..i,due=1000+i,streak=i==12 and 7 or 0,reviews=0,last=1000,book="Book",ipa="/x/",kind="danh từ",vi="nghĩa "..i,en="",sentence="A \1word"..i.."\2 here."}
    local c=learn.cards[i]
    lines[i]=table.concat({c.word,c.due,c.streak,c.reviews,c.last,c.book,c.ipa,c.kind,c.vi,c.en,c.sentence},"\t")
end
local f=assert(io.open(home.."/cards.tsv","wb")); f:write(table.concat(lines,"\n"),"\n"); f:close()
tap(.6,.96); assert(screen.state.due==12 and screen.state.view==0)
tap(.5,.32); paint(); assert(screen.state.view==1 and painted["word1"] and painted["1 of 10"])
tap(.5,.9); paint(); assert(painted["nghĩa 1"] and painted["again in 30 min"])
tap(.2,.9)                                   -- forgot: comes back at the end
for i=1,10 do tap(.5,.9); tap(.8,.9) end
paint(); assert(screen.state.view==3 and painted["10 words reviewed"] and painted["9"] and screen.state.due==2)
tap(.5,.9); tap(.6,.96); tap(.5,.65 - .1)
assert(screen.state.view==4 and screen.state.count==1,"learned list")
tap(.5,.2); assert(screen.state.view==5 and screen.state.learned==1); tap(.93,.04); tap(.5,.12)
assert(screen.state.count==7); tap(.9,.87); assert(screen.state.page==2 and screen.state.count==4)
tap(.5,.2); paint(); tap(.5,.92); assert(screen.state.view==4 and #learn.list(2,os.time())==2,"know this word")
tap(.93,.04); tap(.6,.74); paint(); assert(screen.state.view==6 and painted["Active days"]); tap(.93,.04)
local after=io.open(home.."/after.tsv","wb")
for _,c in ipairs(learn.cards) do after:write(c.word,"\t",c.due,"\t",c.streak,"\n") end
after:close()
tap(.93,.04)
assert(quit)

-- State handoff to the native home screen.
dofile("package/inkleaf/patches/8-inkleaf-state.lua")
local state=assert(io.open(home.."/home.state")):read("*a")
assert(state:find("history\t2\nbook\t"..path.."Tiếng Việt.pdf\t68\t",1,true),state)
assert(state:find("\nstats\t1\t5\t2h 00m\t0h 05m\t"..os.date("%Y-%m-%d").."\n",1,true),state)
assert(state:find("\noptions\t1\t0\t1\n",1,true),state)

-- Early patch: every native result, including failure.
p["ffi/util"]={gettime=function() return 5,0 end}
local realPopen,realExit,realRequire=io.popen,os.exit,require
local function early(lines,result,first,marker)
    arg={first or "/mnt/us/documents"}
    p.inkleaf_start,p.inkleaf_bg,p.inkleaf_timer=nil,nil,nil
    os.remove(home.."/home.action"); os.remove(home.."/home.loading")
    if marker then io.open(home.."/home.loading","wb"):close() end
    local exited
    io.popen=function(cmd)
        assert(cmd:sub(1,5)=="exec ")
        local i=0
        return {read=function()
            i=i+1
            if i==2 and result then local f=io.open(home.."/home.action","wb"); f:write(result); f:close() end
            return lines[i]
        end,close=function() end}
    end
    os.exit=function(code) exited=code; error("exit") end
    pcall(dofile,"package/inkleaf/patches/1-inkleaf-home.lua")
    local bg=p.inkleaf_bg
    if bg then pcall(bg.finish) end
    io.popen,os.exit,require=realPopen,realExit,realRequire
    package.preload["device/kindle/device"]=nil
    assert(not io.open(home.."/home.action"))
    return bg and bg.path~="" and bg.path or arg[1],p.inkleaf_start,exited,bg
end
assert(early({"shown","ok 5000"},"open\n"..path.."Tiếng Việt.pdf\n")==path.."Tiếng Việt.pdf")
assert(p.inkleaf_timer and p.inkleaf_timer.now()==5000)
-- Timing hook: runs once, passes arguments through, then restores the original.
do
    local seen,ui=0,p["ui/uimanager"]
    local original=function(_,f) seen=seen+1; assert(f=="book") end
    p["apps/reader/readerui"].doShowReader=original
    ui.nextTick=function(_,fn) fn() end
    local show=fm.showFiles
    dofile("package/inkleaf/patches/21-inkleaf-wait.lua")
    fm.showFiles=show
    local rui=p["apps/reader/readerui"]
    assert(rui.doShowReader~=original)
    rui:doShowReader("book")
    assert(seen==1 and rui.doShowReader==original and not p.inkleaf_timer)
end
assert(select(3,early({"shown","ok 5000"},"exit\n\n"))==0)
assert(select(2,early({"shown","ok 5000"},"settings\n\n"))=="settings")
local a,b,c,d=early({},nil)  -- home could not start
assert(not d)
a,b,c,d=early({"shown"},nil)  -- home died later
assert(d and not d.action)
-- After a crash while loading, use the plain sequential start.
a,b,c,d=early({"shown","ok 5000"},"open\n/b.epub\n",nil,true)
assert(a=="/b.epub" and not d)
a,b,c=early({},nil)
assert(a=="/mnt/us/documents" and not b and not c)
assert(early({"shown","ok 5000"},"open\n/x.epub\n","/some/book.epub")=="/some/book.epub")
early({"shown","ok 5000"},"settings\n\n"); quit=false
fm:showFiles()
assert(screen.state.tab==3)
print("Home, covers, navigation, progress, stats, settings, resume and exit passed")
