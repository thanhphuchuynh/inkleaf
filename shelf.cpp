extern "C" {
#include "shelf.h"
}

namespace {
constexpr int center=INK_CENTER|INK_BOLD;
struct Scene {
    InkNode *items;
    int capacity, n;
    void add(int x,int y,int w,int h,int size,int style,int action=0,int slot=0,const char *text=nullptr) {
        if (n < capacity) items[n] = {x,y,w,h,size,style,action,slot,text};
        ++n;
    }
    void line(int x,int y,int w,int h=1) { add(x,y,w,h,0,INK_BOX); }
    void label(int x,int y,int w,int h,const char *s,int size,int flags=0,int action=0,int slot=0) {
        add(x,y,w,h,size,INK_TEXT|flags,action,slot,s);
    }
    void wrap(int gap,int h,const char *s,int size,int flags=0) { label(45,gap,910,h,s,size,flags|INK_WRAP|INK_FLOW); }
    void flow(int gap,int h,const char *s,int size,int flags=0) { label(45,gap,910,h,s,size,flags|INK_FLOW); }
    void button(int x,int y,int w,int h,const char *s,int action) {
        add(x,y,w,h,0,INK_BOX); label(x,y,w,h,s,20,center|INK_INVERSE,action);
    }
    void framed(int x,int y,int w,int h,const char *s,int action,int size=20) { label(x,y,w,h,s,size,center|INK_FRAME,action); }
    void target(int x,int y,int w,int h,int action) { add(x,y,w,h,0,INK_HIT,action); }
    void book(int x,int y,int w,int h,int i) { add(x,y,w,h,0,INK_COVER,INK_OPEN+i,i); }
    // Only rows that open something get the mark on the right.
    void row(int y,int h,const char *name,const char *value,int action=0,int slot=0) {
        label(45,y,490,h,name,18,INK_BOLD,0,slot); label(540,y,action?375:415,h,value,17,INK_RIGHT,0,slot);
        if (action) label(920,y,35,h,"›",19,INK_RIGHT);
        line(45,y+h-1,910); if (action) target(0,y,1000,h,action);
    }
    void bar(int y,int thousandths) {
        label(45,y,910,14,"",1,INK_FRAME);
        if (thousandths>0) line(45,y,thousandths<1000?910*thousandths/1000:910,14);
    }
    void pages(const InkState *s,bool rule=false) {
        if (s->pages<2) return;
        if (rule) line(45,833,910);
        label(0,836,300,78,"‹  Previous",17,center,INK_PREV);
        label(300,836,400,78,"@pages",16,INK_CENTER);
        label(700,836,300,78,"Next  ›",17,center,INK_NEXT);
    }
    // Minutes per day; dark columns reached the goal.
    void week(const InkState *s,int y) {
        int top=s->goal>1?s->goal:1;
        for (int i=0;i<7;++i) if (s->week[i]>top) top=s->week[i];
        for (int i=0;i<7;++i) {
            const int x=45+i*132, m=s->week[i], h=m>0?3+m*85/top:0;
            label(x,y,118,32,"@minutes",16,INK_CENTER,0,i);
            if (h) add(x+8,y+122-h,102,h,0,INK_BOX|(m>=s->goal?0:INK_GREY));
            line(x,y+122,118,2);
            label(x,y+128,118,36,"@day",16,INK_CENTER|(i==s->today?INK_BOLD:0),0,i);
        }
    }
    // Letters in three rows; the top row can show numbers. The last row depends on the screen.
    void keyboard(bool digits) {
        static const char *const keys[]={"q","w","e","r","t","y","u","i","o","p","a","s","d","f","g","h","j","k","l","z","x","c","v","b","n","m",
            "1","2","3","4","5","6","7","8","9","0"};
        static const int lengths[]={10,9,7}, left[]={28,75,75};
        line(0,629,1000,2);
        for (int r=0,k=0;r<3;++r)
            for (int i=0;i<lengths[r];++i,++k) {
                const char *key=keys[!r&&digits?26+i:k];
                framed(left[r]+i*95,640+r*84,88,77,key,INK_KEY+(key[0]>='a'?key[0]-'a':26+key[0]-'0'));
            }
        framed(740,808,232,77,"Delete",INK_KEY_DELETE,17);
    }
};
}

int ink_layout(const InkState *s,InkNode *out,int cap) {
    if (!s || !out || cap<1 || s->tab<0 || s->tab>3 || s->rows<1 || s->rows>10 || s->view<0 || s->view>11 || s->others>2) return -1;
    Scene d{out,cap,0};
    const char *tabs[]={"Home","Library","Learn","Settings"};
    const int view=s->tab==1||s->tab==2?s->view:0;
    const char *titles[]={"","@session","@session","Review done","My words","Word","Reading stats","Daily goal","Shelves","Search","@shelftitle","@session"};
    const bool corner=view||s->tab<2;
    d.label(45,6,470,72,view?titles[view]:s->tab?tabs[s->tab]:"InkLeaf",27,INK_BOLD);
    d.label(525,6,corner?270:430,72,"@status",16,corner?INK_CENTER:INK_RIGHT);
    if (view) d.label(795,0,205,80,view<3||view==INK_VIEW_TYPE?"Stop":"‹  Back",18,center,INK_BACK);
    else if (s->tab==1) d.label(795,0,205,80,"Search",18,center,INK_SEARCH);
    else if (s->tab==0) d.label(795,0,205,80,"Exit",18,center,INK_EXIT);
    d.line(0,80,1000,2);
    if (s->tab==0) {
        if (!s->count) {
            d.label(45,300,910,100,"No supported books found",22,center);
            d.label(45,410,910,90,"Browse files",20,center,INK_FILES);
        } else {
            d.book(45,101,246,251,0);
            d.label(328,98,627,66,"@title",29,INK_BOLD);
            d.label(328,164,627,46,"@author",18);
            d.label(328,277,430,46,s->has_last?"Continue reading":"Start reading",18,INK_BOLD);
            d.label(760,277,195,46,"@short",18,INK_RIGHT);
            const int p=s->progress[0];
            d.label(328,332,627,14,"",1,INK_FRAME);
            if (p>0) d.line(328,332,p<100?627*p/100:627,14);
            d.target(0,84,1000,284,INK_OPEN);
            const int up=s->due?0:112;
            if (s->due) {
                d.add(45,376,910,94,0,INK_BOX);
                d.label(75,376,560,94,"@review",20,INK_BOLD|INK_INVERSE);
                d.label(655,376,270,94,"Start  ›",20,INK_RIGHT|INK_BOLD|INK_INVERSE);
                d.target(45,376,910,94,INK_REVIEW);
            }
            d.label(45,490-up,500,42,"@goalline",18);
            d.label(560,490-up,395,42,"@streakline",18,INK_RIGHT);
            d.bar(537-up,s->goal>0&&s->today>=0&&s->today<7?s->week[s->today]*1000/s->goal:0);
            d.target(0,478-up,1000,84,INK_GOAL);
            for (int i=1; i<4 && i<s->count; ++i) {
                const int x=45+(i-1)*315;
                d.book(x,580-up,280,204+up,i);
                d.label(x,790,280,42,"@title",17,INK_BOLD,INK_OPEN+i,i);
                d.label(x,832,280,40,"@short",16,0,INK_OPEN+i,i);
            }
        }
    } else if (view==INK_VIEW_SHELVES) {
        for (int i=0;i<8 && i<s->count;++i) d.row(88+i*92,92,"@shelfname","@shelfinfo",INK_SHELF+i,i);
        d.pages(s);
    } else if (view==INK_VIEW_PROGRESS) {
        d.label(45,96,440,46,"@finishedof",18);
        d.label(490,96,465,46,"@speed",18,INK_RIGHT);
        d.bar(148,s->finished);
        d.button(45,182,910,94,"@continue",INK_CONTINUE);
        for (int i=0;i<6 && i<s->count;++i) {
            const int y=284+i*91;
            d.label(45,y+4,730,50,"@title",18,INK_BOLD,0,i);
            d.label(45,y+50,730,36,"@pstate",16,0,0,i);
            d.label(780,y,175,91,"@mark",17,INK_RIGHT,0,i);
            d.line(45,y+90,910);
            d.target(0,y,1000,91,INK_OPEN+i);
        }
        d.pages(s);
    } else if (view==INK_VIEW_SEARCH) {
        d.label(45,96,910,77,"",1,INK_FRAME);
        d.label(70,96,700,77,"@query",21,INK_BOLD);
        d.label(790,90,165,90,"@clear",17,center,INK_KEY_CLEAR);
        if (!s->count) d.label(45,290,910,80,"@empty",18,INK_CENTER);
        for (int i=0;i<5 && i<s->count;++i) {
            const int y=178+i*89;
            d.label(45,y,640,89,"@found",18,INK_BOLD,0,i);
            d.label(695,y,260,89,"@where",16,INK_RIGHT,0,i);
            d.line(45,y+88,910);
            d.target(0,y,1000,89,INK_OPEN+i);
        }
        d.keyboard(s->digits);
        d.framed(28,892,232,77,s->digits?"ABC":"123",INK_KEY_LAYER,17);
        d.framed(268,892,704,77,"Space",INK_KEY_SPACE,17);
    } else if (s->tab==1) {
        for (int i=0;i<4 && i<s->chips;++i) {
            d.label(45+i*182,84,178,77,"@chip",17,i==s->chip?center:INK_CENTER,INK_CHIP+i,i);
            if (i==s->chip) d.line(55+i*182,155,158,6);
        }
        d.label(773,84,227,77,"More  ›",17,INK_CENTER,INK_SHELVES);
        d.label(45,164,440,72,"@sorted",17,0,INK_SORT);
        d.label(490,164,465,72,s->shelved?"@progresslink":"@books",17,INK_RIGHT|(s->shelved?INK_BOLD:0),s->shelved?INK_PROGRESS:0);
        d.line(45,236,910);
        if (!s->count) {
            d.label(45,375,910,60,"No books here yet",20,center);
            d.label(45,435,910,60,"Copy books into this folder on the Kindle.",17,INK_CENTER);
        }
        for (int i=0;i<s->rows && i<s->count;++i) {
            const int y=237+(595*i)/s->rows, h=595/s->rows;
            if (i) d.line(45,y,910);
            d.label(45,y,s->shelved?730:555,h,"@title",18,INK_BOLD,0,i);
            if (!s->shelved) d.label(610,y,200,h,"@where",16,0,0,i);
            d.label(810,y,145,h,"@short",17,INK_RIGHT,0,i);
            d.target(0,y,1000,h,INK_OPEN+i);
        }
        d.pages(s,true);
    } else if (s->tab==3) {
        const char *names[]={"Words above difficult words","Words before a chapter","Save words I look up","Practice","Show first","Daily goal","Sleep screen","Book covers","Browse files"};
        const int ids[]={6,9,3,0,5,7,2,1,8};
        d.label(45,92,910,46,"Learning",17,INK_BOLD);
        d.label(45,598,910,46,"Kindle",17,INK_BOLD);
        for (int i=0;i<9;++i) {
            const int id=ids[i];
            d.row(i<6?138+i*76:644+(i-6)*76,76,names[i],"@value",id==7?INK_GOAL:id==8?INK_FILES:INK_SETTING+id,id);
        }
        d.label(45,874,910,40,"InkLeaf 0.11",16,INK_CENTER);
    } else if (!view) {
        if (s->due) {
            d.label(45,96,190,104,"@duenum",64,center);
            d.label(255,102,700,46,"@duewords",21);
            d.label(255,148,700,46,"review today",21);
            d.button(45,212,910,94,"Start review",INK_REVIEW);
        } else {
            d.label(45,110,910,90,"@due",34,INK_BOLD);
            d.label(45,206,910,70,"@next",18);
            d.line(45,305,910);
        }
        d.row(307,84,"Practice","@value",INK_PRACTICE,8);
        d.row(391,84,"My words","@saved",INK_LIST+1);
        d.row(475,84,"Reading stats","@total",INK_STATS);
        d.label(45,576,450,48,"This week",18,INK_BOLD);
        d.label(500,576,455,48,"@goaltext",17,INK_RIGHT);
        d.week(s,630);
        d.label(45,815,910,86,"Change daily goal  ›",18,center,INK_GOAL);
    } else if (view==INK_VIEW_FRONT) {
        d.label(45,255,910,110,"@word",48,center);
        d.label(85,30,830,305,"@sentence",23,INK_WRAP|INK_FLOW|INK_CENTER);
        d.label(45,10,910,44,"@book",16,INK_CENTER|INK_FLOW);
        d.button(45,850,910,119,"Show meaning",INK_SHOW);
    } else if (view==INK_VIEW_BACK) {
        d.label(45,92,910,76,"@word",35,INK_BOLD);
        d.label(45,168,910,44,"@sound",16);
        d.line(45,222,910,2);
        d.wrap(16,158,"@main",29,INK_BOLD);
        d.wrap(10,146,"@second",20);
        d.wrap(24,154,"@sentence",21);
        d.flow(8,42,"@book",16);
        d.label(45,850,440,119,"",1,INK_FRAME);
        d.label(45,860,440,62,"Forgot",20,center);
        d.label(45,914,440,42,"again in this review",16,INK_CENTER);
        d.target(45,850,440,119,INK_FORGOT);
        d.add(515,850,440,119,0,INK_BOX);
        d.label(515,860,440,62,"Got it",20,center|INK_INVERSE);
        d.label(515,914,440,42,"@again",16,INK_CENTER|INK_INVERSE);
        d.target(515,850,440,119,INK_GOT);
    } else if (view==INK_VIEW_TYPE) {
        d.wrap(16,106,"@main",29,INK_BOLD);
        d.wrap(8,103,"@second",19);
        d.wrap(22,174,"@sentence",24);
        if (s->result) {
            d.flow(34,54,"@verdict",22,INK_BOLD);
            d.flow(2,46,"@typed",18);
            d.flow(2,44,"@sound",16);
            d.button(45,850,910,119,"Next",INK_NEXTCARD);
        } else {
            d.flow(2,32,"@count",16);
            d.label(45,546,450,80,"@letter",18,0,INK_LETTER);
            d.label(600,546,355,80,"I don’t know",18,INK_RIGHT|INK_BOLD,INK_UNKNOWN);
            d.keyboard(false);
            if (s->phrase) { d.framed(28,892,466,77,"Space",INK_KEY_SPACE,17); d.button(506,892,466,77,"Check",INK_CHECK); }
            else d.button(28,892,944,77,"Check",INK_CHECK);
        }
    } else if (view==INK_VIEW_WORD) {
        d.label(45,88,910,72,"@word",34,INK_BOLD);
        d.label(45,160,910,42,"@sound",16);
        d.wrap(12,100,"@main",27,INK_BOLD);
        d.wrap(6,99,"@second",18);
        d.flow(20,40,"@metcap",17,INK_BOLD);
        d.wrap(0,99,"@sentence",18);
        if (s->others>0) {
            const int y=795-s->others*66;
            d.label(45,y-44,910,44,"Other meanings",17,INK_BOLD);
            for (int i=0;i<s->others;++i) {
                d.label(45,y+i*66,650,66,"@other",18,0,0,i);
                d.label(700,y+i*66,255,66,"Use this  ›",16,INK_RIGHT);
                d.line(45,y+i*66+65,910);
                d.target(0,y+i*66,1000,66,INK_USE+i);
            }
        } else {
            d.flow(2,40,"@book",16);
            d.flow(16,40,"@origincap",17,INK_BOLD);
            d.wrap(0,94,"@origin",17);
        }
        d.label(45,795,490,62,"Next review",18,INK_BOLD);
        d.label(540,795,415,62,"@when",17,INK_RIGHT);
        const int whole=s->learned?910:440;
        if (s->confirm) d.button(45,868,whole,90,"Tap again to remove",INK_REMOVE);
        else d.framed(45,868,whole,90,"Remove",INK_REMOVE);
        if (!s->learned) { if (s->confirm) d.framed(515,868,440,90,"I know this word",INK_KNOW); else d.button(515,868,440,90,"I know this word",INK_KNOW); }
    } else if (view==INK_VIEW_DONE) {
        d.label(45,150,910,110,"@donenum",64,center);
        d.label(45,262,910,55,"@donewords",21,INK_CENTER);
        d.line(45,370,910);
        d.row(371,88,"Right first time","@first");
        d.row(459,88,"To practise again","@missed");
        d.row(547,88,"Next review","@nextready");
        if (s->has_last) d.button(45,760,910,94,"@continueread",INK_READ);
        d.label(s->due?45:272,866,455,100,"Home",20,center,INK_TAB);
        if (s->due) d.label(500,866,455,100,"Review more  ›",20,center,INK_REVIEW);
    } else if (view==INK_VIEW_WORDS) {
        const int kinds[]={0,1,3,2};
        for (int i=0;i<4;++i) {
            const int kind=kinds[i];
            d.label(i*250,84,250,77,"@list",17,kind==s->list?center:INK_CENTER,INK_LIST+kind,kind);
            if (kind==s->list) d.line(i*250+30,155,190,6);
        }
        if (!s->count) d.label(45,375,910,80,"No words here yet",19,INK_CENTER);
        for (int i=0;i<7 && i<s->count;++i) {
            const int y=166+i*95;
            if (i) d.line(45,y,910);
            d.label(45,y+6,850,46,"@word",19,INK_BOLD,0,i);
            d.label(45,y+50,850,40,"@meaning",17,0,0,i);
            d.label(900,y,55,95,"›",19,INK_RIGHT,0,i);
            d.target(0,y,1000,95,INK_WORD+i);
        }
        d.pages(s,true);
    } else if (view==INK_VIEW_GOAL) {
        d.label(45,120,910,110,"@goalnum",64,center);
        d.label(45,232,910,50,"minutes a day",21,INK_CENTER);
        const char *minutes[]={"10","20","30","45"};
        const int values[]={10,20,30,45};
        for (int i=0;i<4;++i) {
            const int x=45+i*232;
            if (s->goal==values[i]) d.button(x,320,214,90,minutes[i],INK_MINUTES+i);
            else d.framed(x,320,214,90,minutes[i],INK_MINUTES+i);
        }
        d.label(45,470,450,48,"This week",18,INK_BOLD);
        d.label(500,470,455,48,"@reached",17,INK_RIGHT);
        d.week(s,524);
        d.wrap(24,140,"A dark bar means you reached your goal. Reading and reviewing both count.",18);
    } else {
        d.label(45,92,910,46,"Reading",17,INK_BOLD);
        d.row(138,84,"Today","@value",0,4);
        d.row(222,84,"Total","@value",0,3);
        d.row(306,84,"Days with reading","@value",0,2);
        d.row(390,84,"@speedname","@speedlast");
        d.label(45,492,910,50,"Words",17,INK_BOLD);
        d.row(542,84,"Looked up this week","@lookedup");
        d.row(626,84,"Saved","@saved",INK_LIST+1);
        d.row(710,84,"Known","@learned",INK_LIST+2);
    }
    if (view==0 || view==INK_VIEW_WORDS || (view>=INK_VIEW_STATS && view<=INK_VIEW_SHELVES) || view==INK_VIEW_PROGRESS) {
        d.line(0,916,1000,2);
        for (int i=0;i<4;++i) {
            if (i==s->tab) d.add(i*250,918,250,82,0,INK_BOX);
            d.label(i*250,918,250,82,tabs[i],17,center|(i==s->tab?INK_INVERSE:0),INK_TAB+i);
        }
    }
    return d.n>cap?-1:d.n;
}

int ink_hit(const InkNode *nodes,int count,int x,int y) {
    if (!nodes || count>128) return 0;
    for (int i=count-1;i>=0;--i) {
        const InkNode &v=nodes[i];
        if (v.action && x>=v.x && x<v.x+v.w && y>=v.y && y<v.y+v.h) return v.action;
    }
    return 0;
}
