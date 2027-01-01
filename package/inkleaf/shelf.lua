-- Shelf layout for KOReader. Must match shelf.cpp; `make test` compares both.
-- Units are thousandths of the screen. Each node is also its own touch target.
local M = {}
local TEXT,BOLD,CENTER,INVERSE,COVER,BOX,HIT,WRAP,FRAME,RIGHT,FLOW,GREY = 1,2,4,8,16,32,64,128,256,512,1024,2048
local EXIT,FILES,PREV,NEXT,TAB,OPEN,SHELF,SETTING = 1,2,3,4,10,30,40,50
local SORT,SHELVES,SEARCH,PROGRESS,CONTINUE,CHIP,GOAL,REMOVE,MINUTES,KEY = 20,21,22,23,24,25,68,69,90,100
local REVIEW,SHOW,FORGOT,GOT,BACK,STATS,KNOW,READ,LIST,WORD = 60,61,62,63,64,65,66,67,70,80
local SPACE,DELETE,CLEAR,LAYER,CHECK,LETTER,UNKNOWN,NEXTCARD,PRACTICE,USE = 136,137,138,139,140,141,142,143,144,145
local goals = {10,20,30,45}
local titles = {"@session","@session","Review done","My words","Word","Reading stats","Daily goal","Shelves","Search","@shelftitle","@session"}
local tabs = {"Home","Library","Learn","Settings"}
local settings = {{6,"Words above difficult words"},{9,"Words before a chapter"},{3,"Save words I look up"},{0,"Practice"},{5,"Show first"},{7,"Daily goal"},
    {2,"Sleep screen"},{1,"Book covers"},{8,"Browse files"}}
local floor,min,max = math.floor,math.min,math.max

-- Returns nodes indexed from 0, and their count.
function M.layout(s)
    local nodes,n = {},0
    local function add(x,y,w,h,size,style,action,slot,text)
        nodes[n] = {x=x,y=y,w=w,h=h,size=size,style=style,action=action or 0,slot=slot or 0,text=text}
        n = n+1
    end
    local middle = CENTER+BOLD
    local function line(x,y,w,h) add(x,y,w,h or 1,0,BOX) end
    local function label(x,y,w,h,text,size,flags,action,slot) add(x,y,w,h,size,TEXT+(flags or 0),action,slot,text) end
    local function wrap(gap,h,text,size,flags) label(45,gap,910,h,text,size,(flags or 0)+WRAP+FLOW) end
    local function flow(gap,h,text,size,flags) label(45,gap,910,h,text,size,(flags or 0)+FLOW) end
    local function button(x,y,w,h,text,action) add(x,y,w,h,0,BOX); label(x,y,w,h,text,20,middle+INVERSE,action) end
    local function framed(x,y,w,h,text,action,size) label(x,y,w,h,text,size or 20,middle+FRAME,action) end
    local function target(x,y,w,h,action) add(x,y,w,h,0,HIT,action) end
    local function book(x,y,w,h,i) add(x,y,w,h,0,COVER,OPEN+i,i) end
    -- Only rows that open something get the mark on the right.
    local function row(y,h,name,value,action,slot)
        label(45,y,490,h,name,18,BOLD,0,slot); label(540,y,action and 375 or 415,h,value,17,RIGHT,0,slot)
        if action then label(920,y,35,h,"›",19,RIGHT) end
        line(45,y+h-1,910); if action then target(0,y,1000,h,action) end
    end
    local function bar(y,thousandths)
        label(45,y,910,14,"",1,FRAME)
        if thousandths>0 then line(45,y,thousandths<1000 and floor(910*thousandths/1000) or 910,14) end
    end
    local function pages(rule)
        if s.pages<2 then return end
        if rule then line(45,833,910) end
        label(0,836,300,78,"‹  Previous",17,middle,PREV)
        label(300,836,400,78,"@pages",16,CENTER)
        label(700,836,300,78,"Next  ›",17,middle,NEXT)
    end
    -- Minutes per day; dark columns reached the goal.
    local function week(y)
        local top = max(s.goal,1)
        for i=0,6 do top = max(top,s.week[i]) end
        for i=0,6 do
            local x,m = 45+i*132,s.week[i]
            local h = m>0 and 3+floor(m*85/top) or 0
            label(x,y,118,32,"@minutes",16,CENTER,0,i)
            if h>0 then add(x+8,y+122-h,102,h,0,BOX+(m>=s.goal and 0 or GREY)) end
            line(x,y+122,118,2)
            label(x,y+128,118,36,"@day",16,CENTER+(i==s.today and BOLD or 0),0,i)
        end
    end
    -- Letters in three rows; the top row can show numbers. The last row depends on the screen.
    local function keyboard(digits)
        line(0,629,1000,2)
        for r,keys in ipairs{digits and "1234567890" or "qwertyuiop","asdfghjkl","zxcvbnm"} do
            for i=1,#keys do
                local c = keys:byte(i)
                framed((r==1 and 28 or 75)+(i-1)*95,640+(r-1)*84,88,77,keys:sub(i,i),KEY+(c>=97 and c-97 or c-22))
            end
        end
        framed(740,808,232,77,"Delete",DELETE,17)
    end
    local view = (s.tab==1 or s.tab==2) and s.view or 0
    local corner = view>0 or s.tab<2

    label(45,6,470,72,view>0 and titles[view] or s.tab==0 and "InkLeaf" or tabs[s.tab+1],27,BOLD)
    label(525,6,corner and 270 or 430,72,"@status",16,corner and CENTER or RIGHT)
    if view>0 then label(795,0,205,80,(view<3 or view==11) and "Stop" or "‹  Back",18,middle,BACK)
    elseif s.tab==1 then label(795,0,205,80,"Search",18,middle,SEARCH)
    elseif s.tab==0 then label(795,0,205,80,"Exit",18,middle,EXIT) end
    line(0,80,1000,2)
    if s.tab==0 then
        if s.count==0 then
            label(45,300,910,100,"No supported books found",22,middle)
            label(45,410,910,90,"Browse files",20,middle,FILES)
        else
            book(45,101,246,251,0)
            label(328,98,627,66,"@title",29,BOLD)
            label(328,164,627,46,"@author",18)
            label(328,277,430,46,s.has_last~=0 and "Continue reading" or "Start reading",18,BOLD)
            label(760,277,195,46,"@short",18,RIGHT)
            local p = s.progress[0] or 0
            label(328,332,627,14,"",1,FRAME)
            if p>0 then line(328,332,p<100 and floor(627*p/100) or 627,14) end
            target(0,84,1000,284,OPEN)
            local up = s.due>0 and 0 or 112
            if s.due>0 then
                add(45,376,910,94,0,BOX)
                label(75,376,560,94,"@review",20,BOLD+INVERSE)
                label(655,376,270,94,"Start  ›",20,RIGHT+BOLD+INVERSE)
                target(45,376,910,94,REVIEW)
            end
            label(45,490-up,500,42,"@goalline",18)
            label(560,490-up,395,42,"@streakline",18,RIGHT)
            bar(537-up,s.goal>0 and s.today>=0 and s.today<7 and floor(s.week[s.today]*1000/s.goal) or 0)
            target(0,478-up,1000,84,GOAL)
            for i=1,min(3,s.count-1) do
                local x = 45+(i-1)*315
                book(x,580-up,280,204+up,i)
                label(x,790,280,42,"@title",17,BOLD,OPEN+i,i)
                label(x,832,280,40,"@short",16,0,OPEN+i,i)
            end
        end
    elseif view==8 then
        for i=0,min(8,s.count)-1 do row(88+i*92,92,"@shelfname","@shelfinfo",SHELF+i,i) end
        pages()
    elseif view==10 then
        label(45,96,440,46,"@finishedof",18)
        label(490,96,465,46,"@speed",18,RIGHT)
        bar(148,s.finished)
        button(45,182,910,94,"@continue",CONTINUE)
        for i=0,min(6,s.count)-1 do
            local y = 284+i*91
            label(45,y+4,730,50,"@title",18,BOLD,0,i)
            label(45,y+50,730,36,"@pstate",16,0,0,i)
            label(780,y,175,91,"@mark",17,RIGHT,0,i)
            line(45,y+90,910)
            target(0,y,1000,91,OPEN+i)
        end
        pages()
    elseif view==9 then
        label(45,96,910,77,"",1,FRAME)
        label(70,96,700,77,"@query",21,BOLD)
        label(790,90,165,90,"@clear",17,middle,CLEAR)
        if s.count==0 then label(45,290,910,80,"@empty",18,CENTER) end
        for i=0,min(5,s.count)-1 do
            local y = 178+i*89
            label(45,y,640,89,"@found",18,BOLD,0,i)
            label(695,y,260,89,"@where",16,RIGHT,0,i)
            line(45,y+88,910)
            target(0,y,1000,89,OPEN+i)
        end
        keyboard(s.digits~=0)
        framed(28,892,232,77,s.digits~=0 and "ABC" or "123",LAYER,17)
        framed(268,892,704,77,"Space",SPACE,17)
    elseif s.tab==1 then
        for i=0,min(4,s.chips)-1 do
            label(45+i*182,84,178,77,"@chip",17,i==s.chip and middle or CENTER,CHIP+i,i)
            if i==s.chip then line(55+i*182,155,158,6) end
        end
        local one = s.shelved~=0
        label(773,84,227,77,"More  ›",17,CENTER,SHELVES)
        label(45,164,440,72,"@sorted",17,0,SORT)
        label(490,164,465,72,one and "@progresslink" or "@books",17,RIGHT+(one and BOLD or 0),one and PROGRESS or 0)
        line(45,236,910)
        if s.count==0 then
            label(45,375,910,60,"No books here yet",20,middle)
            label(45,435,910,60,"Copy books into this folder on the Kindle.",17,CENTER)
        end
        for i=0,min(s.rows,s.count)-1 do
            local y,h = 237+floor(595*i/s.rows),floor(595/s.rows)
            if i>0 then line(45,y,910) end
            label(45,y,one and 730 or 555,h,"@title",18,BOLD,0,i)
            if not one then label(610,y,200,h,"@where",16,0,0,i) end
            label(810,y,145,h,"@short",17,RIGHT,0,i)
            target(0,y,1000,h,OPEN+i)
        end
        pages(true)
    elseif s.tab==3 then
        label(45,92,910,46,"Learning",17,BOLD)
        label(45,598,910,46,"Kindle",17,BOLD)
        for i=0,8 do
            local id,name = settings[i+1][1],settings[i+1][2]
            row(i<6 and 138+i*76 or 644+(i-6)*76,76,name,"@value",id==7 and GOAL or id==8 and FILES or SETTING+id,id)
        end
        label(45,874,910,40,"InkLeaf 0.11",16,CENTER)
    elseif view==0 then
        if s.due>0 then
            label(45,96,190,104,"@duenum",64,middle)
            label(255,102,700,46,"@duewords",21)
            label(255,148,700,46,"review today",21)
            button(45,212,910,94,"Start review",REVIEW)
        else
            label(45,110,910,90,"@due",34,BOLD)
            label(45,206,910,70,"@next",18)
            line(45,305,910)
        end
        row(307,84,"Practice","@value",PRACTICE,8)
        row(391,84,"My words","@saved",LIST+1)
        row(475,84,"Reading stats","@total",STATS)
        label(45,576,450,48,"This week",18,BOLD)
        label(500,576,455,48,"@goaltext",17,RIGHT)
        week(630)
        label(45,815,910,86,"Change daily goal  ›",18,middle,GOAL)
    elseif view==1 then
        label(45,255,910,110,"@word",48,middle)
        label(85,30,830,305,"@sentence",23,WRAP+FLOW+CENTER)
        label(45,10,910,44,"@book",16,CENTER+FLOW)
        button(45,850,910,119,"Show meaning",SHOW)
    elseif view==2 then
        label(45,92,910,76,"@word",35,BOLD)
        label(45,168,910,44,"@sound",16)
        line(45,222,910,2)
        wrap(16,158,"@main",29,BOLD)
        wrap(10,146,"@second",20)
        wrap(24,154,"@sentence",21)
        flow(8,42,"@book",16)
        label(45,850,440,119,"",1,FRAME)
        label(45,860,440,62,"Forgot",20,middle)
        label(45,914,440,42,"again in this review",16,CENTER)
        target(45,850,440,119,FORGOT)
        add(515,850,440,119,0,BOX)
        label(515,860,440,62,"Got it",20,middle+INVERSE)
        label(515,914,440,42,"@again",16,CENTER+INVERSE)
        target(515,850,440,119,GOT)
    elseif view==11 then
        wrap(16,106,"@main",29,BOLD)
        wrap(8,103,"@second",19)
        wrap(22,174,"@sentence",24)
        if s.result~=0 then
            flow(34,54,"@verdict",22,BOLD)
            flow(2,46,"@typed",18)
            flow(2,44,"@sound",16)
            button(45,850,910,119,"Next",NEXTCARD)
        else
            flow(2,32,"@count",16)
            label(45,546,450,80,"@letter",18,0,LETTER)
            label(600,546,355,80,"I don’t know",18,RIGHT+BOLD,UNKNOWN)
            keyboard(false)
            if s.phrase~=0 then framed(28,892,466,77,"Space",SPACE,17); button(506,892,466,77,"Check",CHECK)
            else button(28,892,944,77,"Check",CHECK) end
        end
    elseif view==5 then
        label(45,88,910,72,"@word",34,BOLD)
        label(45,160,910,42,"@sound",16)
        wrap(12,100,"@main",27,BOLD)
        wrap(6,99,"@second",18)
        flow(20,40,"@metcap",17,BOLD)
        wrap(0,99,"@sentence",18)
        if s.others>0 then
            local y = 795-s.others*66
            label(45,y-44,910,44,"Other meanings",17,BOLD)
            for i=0,s.others-1 do
                label(45,y+i*66,650,66,"@other",18,0,0,i)
                label(700,y+i*66,255,66,"Use this  ›",16,RIGHT)
                line(45,y+i*66+65,910)
                target(0,y+i*66,1000,66,USE+i)
            end
        else
            flow(2,40,"@book",16)
            flow(16,40,"@origincap",17,BOLD)
            wrap(0,94,"@origin",17)
        end
        label(45,795,490,62,"Next review",18,BOLD)
        label(540,795,415,62,"@when",17,RIGHT)
        local sure,whole = s.confirm~=0,s.learned~=0 and 910 or 440
        if sure then button(45,868,whole,90,"Tap again to remove",REMOVE)
        else framed(45,868,whole,90,"Remove",REMOVE) end
        if s.learned==0 then (sure and framed or button)(515,868,440,90,"I know this word",KNOW) end
    elseif view==3 then
        label(45,150,910,110,"@donenum",64,middle)
        label(45,262,910,55,"@donewords",21,CENTER)
        line(45,370,910)
        row(371,88,"Right first time","@first")
        row(459,88,"To practise again","@missed")
        row(547,88,"Next review","@nextready")
        if s.has_last~=0 then button(45,760,910,94,"@continueread",READ) end
        label(s.due>0 and 45 or 272,866,455,100,"Home",20,middle,TAB)
        if s.due>0 then label(500,866,455,100,"Review more  ›",20,middle,REVIEW) end
    elseif view==4 then
        for i,kind in ipairs{0,1,3,2} do
            local x = (i-1)*250
            label(x,84,250,77,"@list",17,kind==s.list and middle or CENTER,LIST+kind,kind)
            if kind==s.list then line(x+30,155,190,6) end
        end
        if s.count==0 then label(45,375,910,80,"No words here yet",19,CENTER) end
        for i=0,min(7,s.count)-1 do
            local y = 166+i*95
            if i>0 then line(45,y,910) end
            label(45,y+6,850,46,"@word",19,BOLD,0,i)
            label(45,y+50,850,40,"@meaning",17,0,0,i)
            label(900,y,55,95,"›",19,RIGHT,0,i)
            target(0,y,1000,95,WORD+i)
        end
        pages(true)
    elseif view==7 then
        label(45,120,910,110,"@goalnum",64,middle)
        label(45,232,910,50,"minutes a day",21,CENTER)
        for i,v in ipairs(goals) do
            (s.goal==v and button or framed)(45+(i-1)*232,320,214,90,tostring(v),MINUTES+i-1)
        end
        label(45,470,450,48,"This week",18,BOLD)
        label(500,470,455,48,"@reached",17,RIGHT)
        week(524)
        wrap(24,140,"A dark bar means you reached your goal. Reading and reviewing both count.",18)
    else
        label(45,92,910,46,"Reading",17,BOLD)
        row(138,84,"Today","@value",nil,4)
        row(222,84,"Total","@value",nil,3)
        row(306,84,"Days with reading","@value",nil,2)
        row(390,84,"@speedname","@speedlast")
        label(45,492,910,50,"Words",17,BOLD)
        row(542,84,"Looked up this week","@lookedup")
        row(626,84,"Saved","@saved",LIST+1)
        row(710,84,"Known","@learned",LIST+2)
    end
    if view~=0 and view~=4 and view~=10 and (view<6 or view>8) then return nodes,n end
    line(0,916,1000,2)
    for i=0,3 do
        if i==s.tab then add(i*250,918,250,82,0,BOX) end
        label(i*250,918,250,82,tabs[i+1],17,middle+(i==s.tab and INVERSE or 0),TAB+i)
    end
    return nodes,n
end

function M.hit(nodes,count,x,y)
    for i=count-1,0,-1 do
        local v = nodes[i]
        if v.action~=0 and x>=v.x and x<v.x+v.w and y>=v.y and y<v.y+v.h then return v.action end
    end
    return 0
end
return M
