-- Run with KO_HOME=build. KOReader is mocked here; test_koreader.sh uses the real one.
local home=assert(os.getenv("KO_HOME"))
assert(home=="build")
local path="/mnt/us/documents/"
for _,n in ipairs{"practice","reading.tsv","study.tsv","goal","reviews.tsv"} do os.remove(home.."/"..n) end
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
    getSize=function() return {w=40,h=22} end,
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
    local c=ffi.new("InkState")
    for tab=0,3 do for filter=0,3 do for count=0,9 do for _,rows in ipairs{4,7,9} do for flag=0,1 do
        local st={tab=tab,sort=filter%2,page=1,pages=1+flag,count=count,rows=rows,has_last=flag,goal=({10,20,37,45})[filter+1],
            today=count%7,chips=count%5,chip=filter,shelved=flag,confirm=filter%2,practice=filter%3,result=filter%3,digits=flag,finished=filter*333+flag,phrase=flag,others=count%3}
        local progress,week={[0]=({0,1,68,100})[filter+1]},{}
        c.progress[0]=progress[0]
        for i=0,6 do week[i]=i*count; c.week[i]=i*count end
        -- Learning views share the other fields, so vary them together.
        for _,view in ipairs(tab==2 and {0,1,2,3,4,5,6,7,11} or tab==1 and {0,8,9,10} or {0}) do
        st.view,st.due,st.saved,st.list,st.learned=view,count*flag,count,filter,flag
        for k,v in pairs(st) do if type(v)=="number" then c[k]=v end end
        st.progress,st.week=progress,week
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
assert(library.title("Atomic Habits by James Clear (James Clear) (books-here.com)")=="Atomic Habits" and library.title("Educated [eBook]")=="Educated")
assert(library.shelf("/mnt/us/documents/tiengviet/a.epub")=="Tiếng Việt" and library.shelf("/mnt/us/documents/my_books/a.epub")=="My books")
assert(library.mark("Tiếng Việt","vie")=="Tiếng \3Việ\4t" and library.mark("Dune","x")=="Dune")
-- The built-in dictionary, and typing practice.
do
    local hints=dofile("package/inkleaf/hints.lua")
    learn.root=function(w) return hints.base(w,hints.load()) end; learn.class=hints.class
    assert(#learn.find("zzzz")==0 and #learn.find("aaaa")==0 and learn.find("Obvious")[1].vi:find("^rõ ràng") and #learn.find("a")>0)
    local last; for line in io.lines(home.."/words.tsv") do local w=line:match("^[^\t]+"); assert(not last or last<=w,w); last=w end
    assert(#learn.find(last)>0 and learn.known("Dogs") and not learn.known("Piter"))
    local lookup=learn.lookup; learn.lookup=function() return {} end
    local e=learn.describe({"tried","commitment","drills","whisper"},{"Paul \1tried\2 to","","two \1drills\2 x","to \1whisper\2"})
    learn.lookup=lookup
    assert(e.tried.form=="try" and e.tried.vi:find("^cố gắng") and e.tried.en:find("effort") and e.commitment.vi:find("^sự cam kết") and e.whisper.kind=="động từ" and e.whisper.level=="B1")
    local c={word="commitment",sentence="Learning takes \1commitments\2.",streak=2,vi="x",en=""}
    assert(learn.types(c,0) and not learn.types(c,1) and learn.mask("A commitment is a promise.",c)=="A ____ is a promise.")
    assert(learn.gap(c,"com",0)=="Learning takes \1com_\2." and learn.gap(c,"",2)==c.sentence and learn.right(c,"Commitments") and learn.right(c,"commitment") and not learn.right(c,"comit"))
    c.streak=1; assert(not learn.types(c,0) and learn.types(c,2)); c.sentence="\1well-known\2"; assert(not learn.types(c,2))
    local near=learn.sentence("one two","three","four five"); assert(near=="…\194\160one two \1three\2 four five\194\160…",near)
end
-- Phrases, meanings in context, and the words of a chapter.
do
    local hints=dofile("package/inkleaf/hints.lua")
    learn.verb=hints.isVerb
    local function phrase(text)
        local t,from,to=learn.tokens((text:gsub("%[","\1"):gsub("%]","\2")))
        local p=learn.phrase(t,from,to)
        return p and p.word..(p.split and "*" or "")
    end
    for text,want in pairs{["Linh [gave] up trying."]="give up",["Linh gave [up] trying."]="give up",["He [put] the lamp out, and left."]="put out*",["He put the lamp [out], and left."]="put out*",
        ["She made [up] her mind."]="make up your mind",["He was [in] charge of it."]="in charge of",["I [look] forward to it."]="look forward to",["He put the [lamp] out."]=false,
        ["He hid his [hand] in the sand."]=false,["He [gave], up there, a cry."]=false,["He [put] the lamp on the table."]=false,["It [used] to be cold."]="used to",["We [gave up] early."]="give up",
        ["It was [used] to cut wood."]=false,["He is [used] to it."]="be used to",["Take [off] your coat."]="take off",["[Dog]"]=false} do
        assert((phrase(text) or false)==want,text..": "..tostring(phrase(text)))
    end
    assert(learn.widen("Linh \1gave\2 up trying.","give up")=="Linh \1gave up\2 trying." and learn.widen("He’s put the \1lamp\2.","lamp")=="He’s put the \1lamp\2.")
    assert(learn.widen("He’d \1put\2 the lamp out.","put out")=="He’d \1put\2 the lamp \1out\2.",learn.widen("He’d \1put\2 the lamp out.","put out"))
    local lookup=learn.lookup; learn.lookup=function() return {} end
    local n=0
    for line in io.lines("test_senses.txt") do
        local want,s=line:match("^(.-)|(.*)$")
        s=s:gsub("%[","\1"):gsub("%]","\2"); local w=s:match("\1(.-)\2")
        local e=learn.describe({w},{s})[w]
        assert(e.vi:find(want,1,true),s..": "..e.vi); n=n+1
    end
    local e=learn.describe({"give up","right"},{"Linh \1gave up\2 trying.","her \1right\2 hand"})
    learn.lookup=lookup
    assert(e["give up"].vi:find("^bỏ cuộc") and e["give up"].kind=="cụm động từ" and e["give up"].level=="B1" and #e.right.senses==5 and e.right.kind=="tính từ")
    local c={word="give up",vi="bỏ cuộc",en="",streak=2,sentence="Linh \1gave up\2 trying."}
    assert(learn.types(c,0) and learn.right(c," Gave  up ") and learn.right(c,"give up") and not learn.right(c,"gaveup") and learn.mask("To give it",c)=="To ____ it")
    c.sentence="He \1put\2 it \1out\2."; assert(not learn.types(c,2))
    c={vi="b",senses={{vi="a",en="1",kind="x"},{vi="b",en="2",kind="y"},{vi="c",en="3",kind="z"}}}
    assert(learn.others(c,2)[1].vi=="c" and learn.others(c,2)[2].vi=="a" and #learn.others(c,1)==1 and learn.use(c,"c") and c.en=="3" and c.kind=="z" and not learn.use(c,"q"))
    package.loaded.inkleaf_learn,package.loaded.inkleaf_hintlib=learn,hints
    local chapter=dofile("package/inkleaf/chapter.lua")
    local text="The peak was high. “They climbed the peak slowly.” He gave up at the peak, and Peak laughed at Piter.\fNothing here.\f"..("A reluctant man met a reluctant dog near the old stone house. "):rep(3)
    local f=io.open(home.."/book.tsv","wb"); f:write(table.concat(chapter.count(text),"\n"),"\n"); f:close()
    local b=chapter.read(home.."/book.tsv")
    local function names(list) local o={}; for i,w in ipairs(list) do o[i]=w.word..w.n end; table.sort(o); return table.concat(o," ") end
    local first=names(chapter.pick(b.chapters[1].words,2,{},{},10))
    assert(#b.chapters==3 and first:find("peak3",1,true) and first:find("give up1",1,true) and #b.chapters[2].words==0,first)
    assert(names(chapter.pick(b.chapters[3].words,2,{},{},10)):find("reluctant6",1,true) and #chapter.pick(b.chapters[3].words,2,{reluctant=0},{},10)==0 and #chapter.pick(b.chapters[3].words,2,{},{reluctant=true},10)==0)
    for _,w in ipairs(b.chapters[1].words) do if w.word=="give up" then assert(w.sentence:find("\1gave up\2",1,true),w.sentence) end; assert(w.sentence:find("\1",1,true)) end
    assert(chapter.share({[0]=90,4,4,1,1,0},2)==94 and select(2,chapter.share({[0]=90,4,4,1,1,0},2))=="B2")
    print("Phrases, "..n.." meanings in context and chapter words passed")
end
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
assert(painted["Cobalt"] and painted["68%"] and painted["Sample Author"])
tap(.35,.95)
assert(screen.state.pages==2)
screen:onShelfSwipe(nil,{direction="west"})
tap(.5,.25)
assert(opened==path.."Little Islands.epub" and not screen)
fm:showFiles()
tap(.93,.04)                                 -- search
assert(screen.state.view==9 and screen.state.count==0)
for _,at in ipairs{{.45,.678},{.735,.678},{.26,.678}} do tap(at[1],at[2]) end
assert(screen.state.count==1 and painted["tie|"] and painted["Tiếng Việt"])
tap(.8,.85); assert(painted["ti|"]); tap(.45,.93); tap(.1,.93); assert(painted["5"]); tap(.45,.678); tap(.1,.93)
assert(painted["ti 5|"] and painted["No title contains “ti 5”."]); tap(.87,.13); assert(painted["Type part of a title"])
for _,at in ipairs{{.45,.678},{.735,.678},{.26,.678}} do tap(at[1],at[2]) end
tap(.4,.21)
assert(opened==path.."Tiếng Việt.pdf")
fm:showFiles(); tap(.93,.04); tap(.87,.12)   -- shelves
assert(screen.state.view==8 and screen.state.count==2 and painted["Other"] and painted["11 books"])
tap(.2,.25); assert(screen.state.view==0 and screen.state.shelved==1 and screen.state.chip==1 and painted["Other progress  ›"] and painted["New"] and painted["11 books"]==nil)
tap(.2,.2); assert(screen.state.sort==1 and painted["Sort:  Title"]); tap(.2,.2)
learn.cards[1]={word="x",due=1,streak=0,reviews=0,last=0,book="Cobalt Blue",ipa="",kind="",vi="",en="",origin="",sentence=""}
tap(.72,.2)                                  -- shelf progress
assert(screen.state.view==10 and painted["Other"] and painted["0 of 11 finished"] and painted["150 words per minute"] and painted["68%, 1 word saved"] and painted["Continue: Cobalt"])
learn.cards[1]=nil
tap(.5,.23); assert(opened==path.."Cobalt.epub" and not screen)
fm:showFiles(); tap(.93,.04); tap(.1,.11); assert(screen.state.shelved==0 and painted["Other"] and painted["11 books"])
tap(.2,.25)
fm:showFiles()
tap(.12,.96)
tap(.4,.2)
assert(not screen and opened:match("Cobalt") and not scheduled)
fm:showFiles()
learn.log(125,3)                             -- two minutes of reviews, three lookups
tap(.62,.96); tap(.62,.52)
assert(painted["2h 00m"] and painted["7 min"] and painted["3"] and painted["0 words"] and painted["Speed in Cobalt"] and painted["150 words a minute"])
tap(.93,.04); assert(painted["goal 20 min a day"] and painted["This week"] and painted["Cards and typing"])
tap(.5,.35); assert(painted["Cards only"]); tap(.5,.35); assert(painted["Typing only"]); tap(.5,.35); assert(learn.practice()==0); tap(.5,.86)
assert(screen.state.view==7 and painted["20"] and painted["7"] and (painted["1 of 1 day reached"] or screen.state.today>0)); tap(.15,.36); assert(screen.state.goal==10)
tap(.62,.36); assert(screen.state.goal==30); tap(.38,.36)
tap(.88,.96)
settings.vocabulary_builder.enabled=false; settings.dicts_order={}
assert(painted["A word to remember"] and painted["B2 and harder"] and painted["Vietnamese"])
for _,y in ipairs{.176,.252,.328,.404,.48,.684,.76} do tap(.7,y) end
assert(settings.inkleaf_covers==false and settings.inkleaf_hints==3 and settings.inkleaf_chapter_words==false and learn.practice()==1); learn.setPractice(0)
assert(settings.screensaver_type=="cover" and settings.inkleaf_sleep_word==false and settings.vocabulary_builder.enabled and settings.inkleaf_english_first)
tap(.7,.48); assert(next(settings.dicts_order) and not settings.inkleaf_english_first); tap(.7,.48)
tap(.7,.684); assert(settings.screensaver_type=="disable" and painted["Standard"]); tap(.7,.684); assert(settings.inkleaf_sleep_word==true)
tap(.7,.684); tap(.7,.556); assert(screen.state.view==7 and screen.state.tab==2)
tap(.35,.96)
assert(screen.state.rows==7)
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
tap(.5,.9); assert(painted["nghĩa 1"] and painted["again in 30 min"])
tap(.2,.9)                                   -- forgot: comes back at the end
for i=1,10 do tap(.5,.9); tap(.8,.9) end
paint(); assert(screen.state.view==3 and painted["10"] and painted["9"] and painted["now"] and screen.state.due==2)
tap(.3,.91); assert(screen.state.tab==0); tap(.6,.96); tap(.5,.43); tap(.9,.12)
assert(screen.state.view==4 and screen.state.count==1,"learned list")
tap(.5,.2); assert(screen.state.view==5 and screen.state.learned==1 and painted["Word origin"] and painted["from Latin"]); tap(.93,.04); tap(.35,.12)
assert(screen.state.count==7); tap(.9,.87); assert(screen.state.page==2 and screen.state.count==4)
tap(.5,.2); tap(.75,.92); assert(screen.state.view==4 and #learn.list(2,os.time())==2,"know this word")
tap(.5,.2); tap(.2,.92); assert(painted["Tap again to remove"] and #learn.cards==12); tap(.5,.5); assert(screen.state.view==5 and #learn.cards==12)
tap(.2,.92); tap(.2,.92); assert(screen.state.view==4 and #learn.cards==11,"remove")
tap(.93,.04); tap(.6,.52); assert(screen.state.view==6 and painted["Days with reading"]); tap(.93,.04)
-- Typing: a wrong word comes back, the right one moves on.
learn.setPractice(2)
learn.cards[1].due,learn.cards[1].streak=1,2
for i=2,#learn.cards do learn.cards[i].due=os.time()+9000 end
learn.cards[1].word,learn.cards[1].sentence,learn.cards[1].en="sea","The \1sea\2 is here.","The sea is salt water."
tap(.35,.96); tap(.6,.96); tap(.5,.26)
assert(screen.state.view==11 and painted["The ______ is here."] and painted["The ____ is salt water."] and painted["1 of 1"])
tap(.16,.76); assert(painted["The s_ is here."]==nil); tap(.9,.85); tap(.2,.76); tap(.26,.678); assert(painted["The se_ is here."],"typing")
tap(.5,.93); assert(painted["Not quite. Look at the spelling."] and painted["You typed: se"] and painted["The sea is here."])
tap(.5,.9); assert(screen.state.view==11 and learn.cards[1].streak==0)
tap(.8,.58); assert(painted["This is the word."]); tap(.5,.9); tap(.1,.58); assert(painted["The s_ is here."])
tap(.26,.678); tap(.1,.76); tap(.5,.93); assert(painted["Correct"] and painted["Again in 30 min"]); tap(.93,.04)
assert(screen.state.view==0 and learn.cards[1].streak==1,"checked answer counts when stopping")
local after=io.open(home.."/after.tsv","wb")
for _,c in ipairs(learn.cards) do after:write(c.word,"\t",c.due,"\t",c.streak,"\n") end
after:close()
tap(.1,.96); tap(.93,.04)
assert(quit)

-- State handoff to the native home screen.
dofile("package/inkleaf/patches/8-inkleaf-state.lua")
local state=assert(io.open(home.."/home.state")):read("*a")
assert(state:find("\nread\t"..path.."Cobalt.epub\t68\t1\t0\nday\t"..today.."\t5\n",1,true),state)
assert(state:find("history\t1\n",1,true)==1 and state:find("\nbook\t"..path.."Cobalt.epub\t68\t",1,true),state)
assert(state:find("\nstats\t1\t5\t2h 00m\t5 min\t"..os.date("%Y-%m-%d").."\n",1,true),state)
assert(state:find("\noptions\t0\t0\t1\t0\n",1,true),state)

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
