-- Shelf layout for KOReader. Must match shelf.cpp; `make test` compares both.
-- Units are thousandths of the screen. Each node is also its own touch target.
local M = {}
local TEXT,BOLD,CENTER,INVERSE,COVER,BOX,HIT = 1,2,4,8,16,32,64
local EXIT,FILES,PREV,NEXT,TAB,FILTER,OPEN,SETTING = 1,2,3,4,10,20,30,50
local floor = math.floor
local tabs = {"Home","Library","Stats","Settings"}
local filters = {"All","EPUB","PDF","Other"}
local stats = {"Books in library","Books opened","Active days","Reading time","Today"}
local settings = {"Compact library","Book covers","Cover on sleep","Save vocabulary","English → Vietnamese","Browse files"}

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

    label(45,6,470,72,s.tab==0 and "InkLeaf" or tabs[s.tab+1],30,BOLD)
    label(525,6,270,72,"@status",15,CENTER)
    label(810,6,170,72,"Exit",18,middle,EXIT)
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
            line(45,466,910)
            label(45,477,655,70,s.recent~=0 and "RECENT BOOKS" or "MORE BOOKS",15,BOLD)
            label(720,477,255,70,"View all  ›",17,middle,TAB+1)
            for i=1,math.min(3,s.count-1) do
                local x = 45+(i-1)*320
                book(x,562,265,241,i)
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
    else
        local names = s.tab==2 and stats or settings
        for i=0,#names-1 do
            local y = 125+i*114
            label(45,y,660,114,names[i+1],19,BOLD)
            label(710,y,250,114,"@value",17,CENTER,0,i)
            line(45,y+113,910)
            if s.tab==3 then target(0,y,1000,114,i==5 and FILES or SETTING+i) end
        end
        label(45,815,910,75,s.tab==2 and "Reading time uses saved KOReader sessions." or "InkLeaf 0.4.1   /   KOReader",14,CENTER)
    end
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
