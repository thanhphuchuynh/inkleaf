-- Shelf layout for KOReader. Must match shelf.cpp; `make test` compares both.
-- Units are thousandths of the screen. Each node is also its own touch target.
local M = {}
local TEXT,BOLD,CENTER,INVERSE,COVER,BOX,HIT,WRAP = 1,2,4,8,16,32,64,128
local EXIT,FILES,PREV,NEXT,TAB,FILTER,OPEN,SETTING = 1,2,3,4,10,20,30,50
local REVIEW,SHOW,FORGOT,GOT,BACK,STATS,KNOW,READ,LIST,WORD = 60,61,62,63,64,65,66,67,70,80
local titles = {"@session","@session","Review done","My words","Word","Reading stats"}
local lists = {"To review","Learning","Learned"}
local floor = math.floor
local tabs = {"Home","Library","Learn","Settings"}
local filters = {"All","EPUB","PDF","Other"}
local stats = {"Books in library","Books opened","Active days","Reading time","Today"}
local settings = {"Compact library","Book covers","Cover on sleep","Save words I look up","Vietnamese dictionary first","Flashcard answer","Browse files"}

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
    local view = s.tab==2 and s.view or 0

    label(45,6,470,72,view>0 and titles[view] or s.tab==0 and "InkLeaf" or tabs[s.tab+1],30,BOLD)
    label(525,6,270,72,"@status",15,CENTER)
    if view>0 then label(790,6,200,72,view<3 and "Stop" or "‹  Back",18,middle,BACK)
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
            local shift = s.due>0 and 62 or 0
            if s.due>0 then
                add(45,466,910,70,0,BOX)
                label(75,466,560,70,"@review",18,BOLD+INVERSE)
                label(700,466,240,70,"Start  ›",18,middle+INVERSE)
                target(45,466,910,70,REVIEW)
            else line(45,466,910) end
            label(45,477+shift,655,70-floor(shift/6),s.recent~=0 and "RECENT BOOKS" or "MORE BOOKS",15,BOLD)
            label(720,477+shift,255,70-floor(shift/6),"View all  ›",17,middle,TAB+1)
            for i=1,math.min(3,s.count-1) do
                local x = 45+(i-1)*320
                book(x,562+floor(shift*3/4),265,241-floor(shift*3/4),i)
                label(x,806,273,55,"@title",15,BOLD,OPEN+i,i)
                label(x,857,273,36,"@short",13,0,OPEN+i,i)
            end
        end
    elseif s.tab==1 then
        for i=0,3 do
            label(i*250,85,250,72,filters[i+1],17,i==s.filter and middle or CENTER,FILTER+i)
            if i==s.filter then line(i*250+46,156,158,5) end
        end
        if s.count==0 then label(45,375,910,80,"No books in this filter",19,CENTER) end
        for i=0,math.min(s.rows,s.count)-1 do
            local y,h = 172+floor(660*i/s.rows),floor(660/s.rows)
            line(45,y,910)
            label(45,y,720,h,"@title",s.compact~=0 and 16 or 19,BOLD,0,i)
            label(765,y,205,h,"@short",14,CENTER,0,i)
            target(0,y,1000,h,OPEN+i)
        end
        line(45,833,910)
        label(0,837,300,70,"‹  Prev",17,middle,PREV)
        label(300,837,400,70,"@pages",15,CENTER)
        label(700,837,300,70,"Next  ›",17,middle,NEXT)
    elseif s.tab==3 then
        for i=0,6 do row(95+i*100,100,settings[i+1],"@value",i==6 and FILES or SETTING+i,i) end
        label(45,815,910,75,"InkLeaf 0.6.1   /   KOReader",14,CENTER)
    elseif view==0 then
        label(45,95,910,50,"TO REVIEW",15,BOLD)
        label(45,145,910,105,"@due",36,BOLD)
        if s.due>0 then button(45,270,910,100,"Start review",REVIEW)
        else label(45,270,910,100,"@next",18) end
        line(45,410,910)
        row(411,96,"My words","@saved",LIST+1)
        row(507,96,"Learned","@learned",LIST+2)
        row(603,96,"Read today","@value",nil,4)
        row(699,96,"Reading stats","›",STATS)
        label(45,815,910,75,"Hold a word in a book to save it here.",14,CENTER)
    elseif view==1 then
        label(45,230,910,110,"@word",44,middle)
        wrap(85,390,830,340,"@sentence",22)
        label(45,750,910,50,"@book",14,CENTER)
        button(45,850,910,115,"Show meaning",SHOW)
    elseif view==2 or view==5 then
        label(45,92,910,85,"@word",34,BOLD)
        label(45,175,910,48,"@sound",15)
        line(45,232,910,2)
        wrap(45,248,910,200,"@main",25,BOLD)
        wrap(45,455,910,125,"@second",18)
        line(45,590,910)
        wrap(45,605,910,165,"@sentence",18)
        label(45,775,910,45,"@book",14)
        if view==2 then
            line(45,850,440,3); line(45,962,440,3); line(45,850,4,115); line(481,850,4,115)
            label(45,858,440,62,"Forgot",20,middle)
            label(45,910,440,42,"again in this review",13,CENTER)
            target(45,850,440,115,FORGOT)
            add(515,850,440,115,0,BOX)
            label(515,858,440,62,"Got it",20,middle+INVERSE)
            label(515,910,440,42,"@again",13,CENTER+INVERSE)
            target(515,850,440,115,GOT)
        else
            label(45,825,910,45,"@when",15,BOLD)
            if s.learned==0 then button(45,880,910,90,"I know this word",KNOW) end
        end
    elseif view==3 then
        label(45,170,910,120,"@reviewed",44,middle)
        line(45,340,910)
        row(341,100,"Remembered first time","@first")
        row(441,100,"Forgot at least once","@missed")
        row(541,100,"Still to review","@left")
        if s.due>0 then button(45,720,910,100,"Review more",REVIEW)
        elseif s.has_last~=0 then button(45,720,910,100,"Continue reading",READ) end
        label(45,850,910,100,"Home",20,middle,TAB)
    elseif view==4 then
        for i=0,2 do
            label(i*333,85,333,72,lists[i+1],17,i==s.list and middle or CENTER,LIST+i)
            if i==s.list then line(i*333+70,156,193,5) end
        end
        if s.count==0 then label(45,375,910,80,"No words here yet",19,CENTER) end
        for i=0,math.min(7,s.count)-1 do
            local y = 172+i*94
            line(45,y,910)
            label(45,y,310,94,"@word",19,BOLD,0,i)
            label(370,y,585,94,"@meaning",15,0,0,i)
            target(0,y,1000,94,WORD+i)
        end
        line(45,833,910)
        label(0,837,300,70,"‹  Prev",17,middle,PREV)
        label(300,837,400,70,"@pages",15,CENTER)
        label(700,837,300,70,"Next  ›",17,middle,NEXT)
    else
        for i=0,4 do row(125+i*114,114,stats[i+1],"@value",nil,i) end
        label(45,815,910,75,"Reading time uses saved KOReader sessions.",14,CENTER)
    end
    if view~=0 and view~=4 and view~=6 then return nodes,n end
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
