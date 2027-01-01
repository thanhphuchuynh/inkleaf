-- Run with KO_HOME=build. KOReader is mocked here; test_koreader.sh uses the real one.
local home=assert(os.getenv("KO_HOME"))
assert(home=="build")
local path="/mnt/us/documents/"
for _,n in ipairs{"reading.tsv","study.tsv","goal","reviews.tsv"} do os.remove(home.."/"..n) end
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
local today=os.date("%Y-%m-%d")
p["ui/widget/booklist"]={getBookInfo=function() return {percent_finished=.68} end}
p["lua-ljsqlite3/init"]={open=function() return {rowexec=function() return 5,7200,300 end,exec=function() return {{today,os.date("%Y-%m-%d",os.time()-86400)},{300,1500}},2 end,close=function() end} end}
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
        local st={tab=tab,sort=filter%2,goal=({10,20,37,45})[filter+1],week={},today=count%7,chips=count%5,chip=filter,shelved=flag,confirm=filter%2,page=1,pages=2,count=count,rows=rows,has_last=flag,recent=flag,compact=flag,progress={[0]=pct}}
        local c=ffi.new("InkState",tab,filter%2,1,2,count,rows,flag,flag,flag)
        c.progress[0]=pct
        c.goal=st.goal
        for _,k in ipairs{"today","chips","chip","shelved","confirm"} do c[k]=st[k] end
        for i=0,6 do st.week[i]=i*count; c.week[i]=i*count end
        -- Learning views share the other fields, so vary them together.
        for _,view in ipairs(tab==2 and {0,1,2,3,4,5,6,7} or tab==1 and {0,8,9,10} or {0}) do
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
local library=dofile("package/inkleaf/library.lua")
-- Hints: dictionary forms, sense by context, names, repeats and saved words.
do
    local hints=dofile("package/inkleaf/hints.lua")
    os.remove(hints.cacheFile)
    local known=hints.load()
    for w,base in pairs{declined="decline",declines="decline",studying="study",swinging="swing",colleagues="colleague",found="find",
        species="species",horrified="horrify",threatened="threaten",felt="feel",bigger=false,crawler=false,denser="dense",occupied="occupy",draperies="drapery"} do
        local b=hints.base(w,known); if b and known[b].level==0 and not base then b=false end
        assert((b or false)==base,w..": "..tostring(b))
    end
    local function words(text)
        local out={}
        for line in text:gmatch("[^|]+") do
            local first=true
            for w in line:gmatch("%S+") do out[#out+1]={text=w:gsub("[,.]",""),start=first,apart=w:find(",") and nil}; first=w:find("%.$")~=nil end
        end
        return out
    end
    local function run(text,level,cards)
        local list,out=words(text),{}
        for _,h in ipairs(hints.select(list,level or 2,cards)) do out[#out+1]=list[h[1]].text.."="..h[2] end
        return table.concat(out," ")
    end
    assert(run("They decline to go")=="" and run("They decline to go",1)=="decline=suy giảm")
    assert(run("The decline of bees",1)=="decline=sự suy giảm")
    assert(run("My ally found an ally")=="ally=đồng minh")
    assert(run("He met Ally and Peak. Peak times")=="Peak=đỉnh",run("He met Ally and Peak. Peak times"))
    assert(run("The peak is high, they peak early")=="peak=đỉnh" and run("They peak early")=="peak=đạt đỉnh")
    assert(run("cats like dogs")=="" and run("cats like dogs",1,{dogs={meaning="con chó"}})=="dogs=con chó")
    assert(run("The peak is high",2,{peak={learned=true}})=="")
    assert(run("Anh ấy đã đến thành phố lớn peak")=="")
    assert(hints.short("sự tỉ mỉ, kỹ; khác")=="tỉ mỉ" and hints.short("(y học) bệnh lao")=="bệnh lao")
    local m=hints.parse("@x /x/\n*  danh từ\n- (y học) bệnh\n- con đường, lối\n*  nội động từ\n- đi\n@Chuyên ngành\n- sai")
    assert(m.n=="con đường" and m.v=="đi",m.n)
    local n=0
    for w,e in pairs(known) do for _,k in ipairs{"main","n","v","a"} do if e[k] then n=n+1; assert(hints.chars(e[k])<=22 and not e[k]:find("[:;=]"),w) end end end
    print("Hints passed, "..n.." built-in meanings")
end
assert(library.title("in-search-of-the-visual-learner")=="In search of the visual learner")
assert(library.title("Hacking- The Art (2nd ed. 2008) - Erickson.pdf-cdeKey_GMSOTPMZ")=="Hacking- The Art (2nd ed. 2008) - Erickson")
assert(library.title("[X - X] Harry Potter&_039_s Stone{J.K.}{11} libgen")=="Harry Potter's Stone")
assert(library.title("Bo Gia - Mario Puzo (11)")=="Bo Gia - Mario Puzo" and library.title("A (2009)")=="A (2009)")
assert(library.fold("Kiếm Lai ĐƯỜNG")=="kiem lai duong")
do local r=io.open(home.."/reading.tsv","wb"); r:write(path.."Cobalt.epub\tCobalt Blue\t300\t120\n"); r:close() end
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
tap(.5,.25)
assert(opened==path.."Little Islands.epub" and not screen)
fm:showFiles()
tap(.93,.04)                                 -- search
assert(screen.state.view==9 and screen.state.count==0)
for _,at in ipairs{{.455,.677},{.74,.677},{.265,.677}} do tap(at[1],at[2]) end
assert(screen.state.count==1 and painted["tie_"] and painted["Tiếng Việt"])
tap(.8,.85); assert(painted["ti_"]); tap(.45,.94); tap(.45,.59)
assert(painted["ti 5_"] and painted["No books found"]); tap(.8,.94); assert(painted["Type a title"])
for _,at in ipairs{{.455,.677},{.74,.677},{.265,.677}} do tap(at[1],at[2]) end
tap(.4,.21)
assert(opened==path.."Tiếng Việt.pdf")
fm:showFiles(); tap(.93,.04); tap(.72,.17)   -- shelves
assert(screen.state.view==8 and screen.state.count==2 and painted["Other"] and painted["11 books"])
tap(.2,.25); assert(screen.state.view==0 and screen.state.shelved==1 and screen.state.chip==1 and painted["Other progress  ›"] and painted["New"])
tap(.2,.17); assert(screen.state.sort==1 and painted["Sorted by title  ›"]); tap(.2,.17)
learn.cards[1]={word="x",due=1,streak=0,reviews=0,last=0,book="Cobalt Blue",ipa="",kind="",vi="",en="",origin="",sentence=""}
tap(.72,.17)                                 -- shelf progress
assert(screen.state.view==10 and painted["Other"] and painted["0 / 11"] and painted["150"] and painted["Reading now, 1 word saved"] and painted["Continue: Cobalt"])
learn.cards[1]=nil
tap(.5,.27); assert(opened==path.."Cobalt.epub" and not screen)
fm:showFiles(); tap(.93,.04); tap(.1,.11); assert(screen.state.shelved==0 and painted["Other"] and painted["All shelves  ›"])
tap(.2,.25)
fm:showFiles()
tap(.12,.96)
tap(.4,.2)
assert(not screen and opened:match("Cobalt") and not scheduled)
fm:showFiles()
learn.log(125,3)                             -- two minutes of reviews, three lookups
tap(.62,.96); tap(.62,.52)
assert(painted["2h 00m"] and painted["7 min"] and painted["3"] and painted["0 of 0"])
tap(.93,.04); assert(painted["7 OF 20 MIN TODAY"] and painted["Goal reached yesterday"] and painted["THIS WEEK"]); tap(.6,.79)
assert(screen.state.view==7 and painted["20"] and painted["7"]); tap(.15,.35); assert(screen.state.goal==10 and painted["3 min to go today"]==nil)
tap(.62,.35); assert(screen.state.goal==30 and painted["23 min to go today"]); tap(.38,.35)
tap(.88,.96)
settings.vocabulary_builder.enabled=false; settings.dicts_order={}
assert(painted["Word"])
for _,y in ipairs{.16,.235,.31,.457,.53,.65,.725} do tap(.7,y) end
assert(settings.inkleaf_compact and settings.inkleaf_covers==false and settings.inkleaf_hints==3)
assert(settings.screensaver_type=="cover" and settings.inkleaf_sleep_word==false and settings.vocabulary_builder.enabled and next(settings.dicts_order) and settings.inkleaf_english_first)
tap(.7,.53); assert(settings.screensaver_type=="disable" and painted["Standard"]); tap(.7,.53); assert(settings.inkleaf_sleep_word==true)
tap(.7,.53); tap(.7,.383); assert(screen.state.view==7 and screen.state.tab==2)
tap(.35,.96)
assert(screen.state.rows==9)
-- Review in the KOReader shelf, and the same file read back by the native one.
os.remove(home.."/reviews.tsv"); os.remove(home.."/cards.tsv")
local lines={}
for i=1,12 do
    learn.cards[i]={word="word"..i,due=1000+i,streak=i==12 and 7 or 0,reviews=0,last=1000,book="Book",ipa="/x/",kind="danh từ",vi="nghĩa "..i,en="",origin=i==12 and "from Latin" or "",sentence="A \1word"..i.."\2 here."}
    local c=learn.cards[i]
    lines[i]=table.concat({c.word,c.due,c.streak,c.reviews,c.last,c.book,c.ipa,c.kind,c.vi,c.en,c.sentence,c.origin},"\t")
end
local f=assert(io.open(home.."/cards.tsv","wb")); f:write(table.concat(lines,"\n"),"\n"); f:close()
tap(.6,.96); assert(screen.state.due==12 and screen.state.view==0)
tap(.5,.26); assert(screen.state.view==1 and painted["word1"] and painted["1 of 10"])
tap(.5,.9); paint(); assert(painted["nghĩa 1"] and painted["again in 30 min"])
tap(.2,.9)                                   -- forgot: comes back at the end
for i=1,10 do tap(.5,.9); tap(.8,.9) end
paint(); assert(screen.state.view==3 and painted["10"] and painted["9"] and painted["now"] and screen.state.due==2)
tap(.3,.9); assert(screen.state.tab==0); tap(.6,.96); tap(.5,.43)
assert(screen.state.view==4 and screen.state.count==1,"learned list")
tap(.5,.2); assert(screen.state.view==5 and screen.state.learned==1 and painted["WORD ORIGIN"] and painted["from Latin"]); tap(.93,.04); tap(.5,.12)
assert(screen.state.count==7); tap(.9,.87); assert(screen.state.page==2 and screen.state.count==4)
tap(.5,.2); tap(.75,.92); assert(screen.state.view==4 and #learn.list(2,os.time())==2,"know this word")
tap(.5,.2); tap(.2,.92); assert(painted["Tap again to remove"] and #learn.cards==12); tap(.5,.5); assert(screen.state.view==5 and #learn.cards==12)
tap(.2,.92); tap(.2,.92); assert(screen.state.view==4 and #learn.cards==11,"remove")
tap(.93,.04); tap(.6,.52); assert(screen.state.view==6 and painted["Active days"]); tap(.93,.04)
local after=io.open(home.."/after.tsv","wb")
for _,c in ipairs(learn.cards) do after:write(c.word,"\t",c.due,"\t",c.streak,"\n") end
after:close()
tap(.93,.04)
assert(quit)

-- State handoff to the native home screen.
dofile("package/inkleaf/patches/8-inkleaf-state.lua")
local state=assert(io.open(home.."/home.state")):read("*a")
assert(state:find("\nread\t"..path.."Cobalt.epub\t68\t1\t0\nday\t"..today.."\t5\n",1,true),state)
assert(state:find("history\t1\n",1,true)==1 and state:find("\nbook\t"..path.."Cobalt.epub\t68\t",1,true),state)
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
