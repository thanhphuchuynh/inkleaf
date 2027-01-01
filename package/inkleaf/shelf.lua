-- Shelf layout for KOReader. Must match shelf.cpp; `make test` compares both.
-- Units are thousandths of the screen. Each node is also its own touch target.
local M = {}
local TEXT,BOLD,CENTER,INVERSE,COVER,BOX,HIT,WRAP,FRAME = 1,2,4,8,16,32,64,128,256
local EXIT,FILES,PREV,NEXT,TAB,OPEN,SHELF,SETTING = 1,2,3,4,10,30,40,50
local SORT,SHELVES,SEARCH,PROGRESS,CONTINUE,CHIP,GOAL,REMOVE,MINUTES,KEY = 20,21,22,23,24,25,68,69,90,100
local keys = {"1234567890","qwertyuiop","asdfghjkl","zxcvbnm"}
local goals = {10,20,30,45}
local REVIEW,SHOW,FORGOT,GOT,BACK,STATS,KNOW,READ,LIST,WORD = 60,61,62,63,64,65,66,67,70,80
local titles = {"@session","@session","Review done","My words","Word","Reading stats","Daily goal","Shelves","Search","@shelftitle"}
local lists = {"Due","Learning","Known"}
local floor = math.floor
local tabs = {"Home","Library","Learn","Settings"}
local stats = {"Today","Total reading time","Active days","Books opened"}
local settings = {{4,"Vietnamese dictionary first"},{3,"Save words I look up"},{5,"Flashcard answer"},{7,"Daily goal"},{6,"Word hints in books"},
    {2,"Sleep screen"},{0,"Compact list"},{1,"Book covers"},{8,"Browse files"}}

-- Returns nodes indexed from 0, and their count.
function M.layout(s)
    local nodes,n = {},0
    local function add(x,y,w,h,size,style,action,slot,text)
        nodes[n] = {x=x,y=y,w=w,h=h,size=size,style=style,action=action or 0,slot=slot or 0,text=text}
        n = n+1
    end
    local function line(x,y,w,h) add(x,y,w,h or 1,0,BOX) end
    local function label(x,y,w,h,text,size,flags,action,slot) add(x,y,w,h,size,TEXT+(flags or 0),action,slot,text) end
    local function target(x,y,w,h,action) add(x,y,w,h,0,HIT,action) end
    local function book(x,y,w,h,i) add(x,y,w,h,0,COVER,OPEN+i,i) end
    local middle = CENTER+BOLD
    local function wrap(x,y,w,h,text,size,flags) label(x,y,w,h,text,size,(flags or 0)+WRAP) end
    local function button(x,y,w,h,text,action) add(x,y,w,h,0,BOX); label(x,y,w,h,text,20,middle+INVERSE,action) end
    local function row(y,h,name,value,action,slot)
        label(45,y,600,h,name,19,BOLD); label(650,y,305,h,value,17,CENTER,0,slot)
        line(45,y+h-1,910); if action then target(0,y,1000,h,action) end
    end
    local function framed(x,y,w,h,text,action) label(x,y,w,h,text,20,middle+FRAME,action) end
    local function pages()
        label(0,837,300,70,"‹  Prev",17,middle,PREV)
        label(300,837,400,70,"@pages",15,CENTER)
        label(700,837,300,70,"Next  ›",17,middle,NEXT)
    end
    local function week(y)
        label(45,y,450,45,"THIS WEEK",15,BOLD)
        for i=0,6 do
            local x,met = 45+i*132,s.goal>0 and s.week[i]>=s.goal
            if met then add(x,y+50,118,80,0,BOX) end
            label(x,y+50,118,80,"@minutes",18,middle+(met and INVERSE or FRAME),0,i)
            label(x,y+132,118,36,"@day",14,CENTER+(i==s.today and BOLD or 0),0,i)
        end
    end
    local view = (s.tab==1 or s.tab==2) and s.view or 0

    label(45,6,470,72,view>0 and titles[view] or s.tab==0 and "InkLeaf" or tabs[s.tab+1],30,BOLD)
    label(525,6,270,72,"@status",15,CENTER)
    if view>0 then label(790,6,200,72,view<3 and "Stop" or "‹  Back",18,middle,BACK)
    elseif s.tab==1 then label(790,6,200,72,"Search",18,middle,SEARCH)
    else label(810,6,170,72,"Exit",18,middle,EXIT) end
    line(45,79,910,3)
    if s.tab==0 then
        if s.count==0 then
            label(45,300,910,100,"No supported books found",22,middle)
            label(45,410,910,90,"Browse files",20,middle,FILES)
        else
            label(45,94,900,59,s.has_last~=0 and "CONTINUE READING" or "FROM YOUR LIBRARY",15,BOLD)
            book(45,167,267,266,0)
            label(355,167,590,86,"@title",25,BOLD)
            label(355,250,590,55,"@author",17)
            label(355,318,590,46,"@percent",15,BOLD)
            line(355,376,570,2)
            local p = s.progress[0] or 0
            if p>0 and p<=100 then line(355,371,floor(570*p/100),11) end
            target(30,145,940,310,OPEN)
            local shift = s.due>0 and 75 or 0
            if s.due>0 then
                add(45,466,910,70,0,BOX)
                label(75,466,560,70,"@review",18,BOLD+INVERSE)
                label(700,466,240,70,"Start  ›",18,middle+INVERSE)
                target(45,466,910,70,REVIEW)
            else line(45,466,910) end
            label(45,473+shift,500,45,"@goalline",14,BOLD)
            label(600,473+shift,355,45,"@streakline",14,middle)
            line(45,527+shift,910,2)
            local done = s.goal>0 and s.today>=0 and s.today<7 and floor(s.week[s.today]*910/s.goal) or 0
            if done>0 then line(45,522+shift,math.min(done,910),11) end
            target(0,470+shift,1000,74,GOAL)
            for i=1,math.min(3,s.count-1) do
                local x = 45+(i-1)*320
                book(x,557+shift,265,246-shift,i)
                label(x,806,273,55,"@title",15,BOLD,OPEN+i,i)
                label(x,857,273,36,"@short",13,0,OPEN+i,i)
            end
        end
    elseif view==8 then
        for i=0,math.min(7,s.count)-1 do
            local y = 100+i*102
            label(45,y,560,102,"@shelfname",19,BOLD,0,i)
            label(620,y,335,102,"@shelfinfo",15,CENTER,0,i)
            line(45,y+101,910)
            target(0,y,1000,102,SHELF+i)
        end
        pages()
    elseif view==10 then
        label(45,92,440,85,"@finishedof",36,BOLD)
        label(45,172,440,42,"finished",15)
        label(515,92,440,85,"@speed",36,BOLD)
        label(515,172,440,42,"words per minute, last read",15)
        button(45,232,910,82,"@continue",CONTINUE)
        for i=0,math.min(5,s.count)-1 do
            local y = 328+i*101
            label(45,y+10,720,50,"@title",18,BOLD,0,i)
            label(45,y+56,720,36,"@pstate",13,0,0,i)
            label(795,y,175,101,"@short",14,CENTER,0,i)
            line(45,y+100,910)
            target(0,y,1000,101,OPEN+i)
        end
        pages()
    elseif view==9 then
        label(45,95,910,70,"@query",20,middle+FRAME)
        if s.count==0 then label(45,290,910,80,"@empty",18,CENTER) end
        for i=0,math.min(4,s.count)-1 do
            local y = 176+i*90
            label(45,y,720,90,"@title",17,BOLD,0,i)
            label(765,y,205,90,"@short",14,CENTER,0,i)
            line(45,y+89,910)
            target(0,y,1000,90,OPEN+i)
        end
        for r,row in ipairs(keys) do
            for i=1,#row do
                local c = row:byte(i)
                label(25+(r==3 and 48 or 0)+(i-1)*96,552+(r-1)*86,88,78,row:sub(i,i),20,middle+FRAME,KEY+(c>=97 and c-97 or c-22))
            end
        end
        label(697,810,280,78,"Delete",17,middle+FRAME,KEY+37)
        label(25,896,664,78,"Space",17,middle+FRAME,KEY+36)
        label(697,896,280,78,"Clear",17,middle+FRAME,KEY+38)
    elseif s.tab==1 then
        for i=0,math.min(4,s.chips)-1 do
            label(45+i*228,84,226,60,"@chip",16,i==s.chip and middle or CENTER,CHIP+i,i)
            if i==s.chip then line(75+i*228,142,166,5) end
        end
        local one = s.shelved~=0
        label(45,150,450,52,"@sorted",14,0,SORT)
        label(500,150,455,52,one and "@progresslink" or "All shelves  ›",14,middle,one and PROGRESS or SHELVES)
        if s.count==0 then label(45,375,910,80,"No books here yet",19,CENTER) end
        for i=0,math.min(s.rows,s.count)-1 do
            local y,h = 205+floor(628*i/s.rows),floor(628/s.rows)
            line(45,y,910)
            label(45,y,one and 735 or 560,h,"@title",s.compact~=0 and 16 or 18,BOLD,0,i)
            if not one then label(615,y,180,h,"@where",13,CENTER,0,i) end
            label(795,y,175,h,"@short",14,CENTER,0,i)
            target(0,y,1000,h,OPEN+i)
        end
        line(45,833,910)
        pages()
    elseif s.tab==3 then
        label(45,86,910,38,"LEARNING",14,BOLD)
        label(45,576,910,38,"LIBRARY",14,BOLD)
        for i=0,8 do
            local id,name = settings[i+1][1],settings[i+1][2]
            row(i<6 and 124+i*74 or 614+(i-6)*74,74,name,"@value",id==7 and GOAL or id==8 and FILES or SETTING+id,id)
        end
        label(45,848,910,50,"InkLeaf 0.9   /   KOReader",13,CENTER)
    elseif view==0 then
        if s.due>0 then
            label(45,92,180,112,"@duenum",54,BOLD)
            label(235,102,600,46,"@duewords",19)
            label(235,148,600,46,"review today",19)
            button(45,215,910,90,"Start review",REVIEW)
        else
            label(45,92,910,112,"@due",36,BOLD)
            label(45,215,910,90,"@next",18)
        end
        line(45,320,910)
        row(321,78,"My words","@saved",LIST+1)
        row(399,78,"Words learned","@learned",LIST+2)
        row(477,78,"Reading stats","@total",STATS)
        week(572)
        label(500,572,455,45,"@todayline",14,middle)
        label(45,757,910,66,"Change daily goal  ›",17,middle,GOAL)
        label(45,835,910,60,"@hint",14,CENTER)
    elseif view==1 then
        label(45,230,910,110,"@word",44,middle)
        wrap(85,390,830,340,"@sentence",22)
        label(45,750,910,50,"@book",14,CENTER)
        button(45,850,910,115,"Show meaning",SHOW)
    elseif view==2 then
        label(45,92,910,85,"@word",34,BOLD)
        label(45,175,910,48,"@sound",15)
        line(45,232,910,2)
        wrap(45,248,910,200,"@main",25,BOLD)
        wrap(45,455,910,125,"@second",18)
        line(45,590,910)
        wrap(45,605,910,165,"@sentence",18)
        label(45,775,910,45,"@book",14)
        line(45,850,440,3); line(45,962,440,3); line(45,850,4,115); line(481,850,4,115)
        label(45,858,440,62,"Forgot",20,middle)
        label(45,910,440,42,"again in this review",13,CENTER)
        target(45,850,440,115,FORGOT)
        add(515,850,440,115,0,BOX)
        label(515,858,440,62,"Got it",20,middle+INVERSE)
        label(515,910,440,42,"@again",13,CENTER+INVERSE)
        target(515,850,440,115,GOT)
    elseif view==5 then
        label(45,88,910,76,"@word",32,BOLD)
        label(45,160,910,42,"@sound",15)
        wrap(45,208,910,125,"@main",21,BOLD)
        wrap(45,336,910,88,"@second",16)
        label(45,430,910,38,"WHERE YOU MET IT",14,BOLD)
        wrap(45,470,910,125,"@sentence",17)
        label(45,597,910,36,"@book",13)
        label(45,645,910,38,"@origincap",14,BOLD)
        wrap(45,685,910,125,"@origin",15)
        label(45,818,910,42,"@when",15,BOLD)
        if s.confirm~=0 then button(45,875,440,90,"Tap again to remove",REMOVE)
        else framed(45,875,440,90,"Remove",REMOVE) end
        if s.learned==0 then button(515,875,440,90,"I know this word",KNOW) end
    elseif view==3 then
        label(45,130,910,120,"@donenum",54,middle)
        label(45,245,910,55,"@donewords",19,CENTER)
        line(45,350,910)
        row(351,100,"Remembered first time","@first")
        row(451,100,"Forgot at least once","@missed")
        row(551,100,"Next words ready","@nextready")
        if s.has_last~=0 then button(45,735,910,95,"@continueread",READ) end
        label(s.due>0 and 45 or 272,855,455,100,"Home",20,middle,TAB)
        if s.due>0 then label(500,855,455,100,"Review more  ›",20,middle,REVIEW) end
    elseif view==4 then
        for i=0,2 do
            label(i*333,85,333,72,lists[i+1],17,i==s.list and middle or CENTER,LIST+i)
            if i==s.list then line(i*333+70,156,193,5) end
        end
        if s.count==0 then label(45,375,910,80,"No words here yet",19,CENTER) end
        for i=0,math.min(7,s.count)-1 do
            local y = 172+i*94
            line(45,y,910)
            label(45,y+8,840,48,"@word",18,BOLD,0,i)
            label(45,y+52,840,36,"@meaning",13,0,0,i)
            label(890,y,65,94,"›",19,CENTER,0,i)
            target(0,y,1000,94,WORD+i)
        end
        line(45,833,910)
        pages()
    elseif view==7 then
        label(45,110,910,120,"@goalnum",54,middle)
        label(45,225,910,55,"minutes of reading a day",18,CENTER)
        for i,v in ipairs(goals) do
            local x,on = 45+(i-1)*232,s.goal==v
            if on then add(x,310,214,90,0,BOX) end
            label(x,310,214,90,tostring(v),20,middle+(on and INVERSE or FRAME),MINUTES+i-1)
        end
        week(460)
        label(45,720,910,80,"@streak",20,middle)
        label(45,810,910,60,"Reviewing words counts as reading time.",15,CENTER)
    else
        for i=0,3 do row(100+i*110,110,stats[i+1],"@value",nil,4-i) end
        row(540,110,"Words looked up this week","@lookedup")
        row(650,110,"Words learned","@knownof")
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
