extern "C" {
#include "shelf.h"
}

namespace {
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
    void wrap(int x,int y,int w,int h,const char *s,int size,int flags=0) { label(x,y,w,h,s,size,flags|INK_WRAP); }
    void button(int x,int y,int w,int h,const char *s,int action) {
        add(x,y,w,h,0,INK_BOX); label(x,y,w,h,s,20,INK_BOLD|INK_CENTER|INK_INVERSE,action);
    }
    void row(int y,int h,const char *name,const char *value,int action=0,int slot=0) {
        label(45,y,600,h,name,19,INK_BOLD); label(650,y,305,h,value,17,INK_CENTER,0,slot);
        line(45,y+h-1,910); if (action) target(0,y,1000,h,action);
    }
    void target(int x,int y,int w,int h,int action) { add(x,y,w,h,0,INK_HIT,action); }
    void book(int x,int y,int w,int h,int i) { add(x,y,w,h,0,INK_COVER,INK_OPEN+i,i); }
};
constexpr int center=INK_CENTER|INK_BOLD;
}

int ink_layout(const InkState *s,InkNode *out,int cap) {
    if (!s || !out || cap<1 || s->tab<0 || s->tab>3 || s->rows<1 || s->rows>10 || s->view<0 || s->view>9) return -1;
    Scene d{out,cap,0};
    const char *tabs[]={"Home","Library","Learn","Settings"};
    const int view=s->tab==1||s->tab==2?s->view:0;
    const char *titles[]={"","@session","@session","Review done","My words","Word","Reading stats","Daily goal","Shelves","Search"};
    d.label(45,6,470,72,view?titles[view]:s->tab?tabs[s->tab]:"InkLeaf",30,INK_BOLD);
    d.label(525,6,270,72,"@status",15,INK_CENTER);
    if (view) d.label(790,6,200,72,view<3?"Stop":"‹  Back",18,center,INK_BACK);
    else d.label(810,6,170,72,"Exit",18,center,INK_EXIT);
    d.line(45,79,910,3);
    if (s->tab==0) {
        if (!s->count) {
            d.label(45,300,910,100,"No supported books found",22,center);
            d.label(45,410,910,90,"Browse files",20,center,INK_FILES);
        } else {
            d.label(45,94,900,59,s->has_last?"CONTINUE READING":"FROM YOUR LIBRARY",15,INK_BOLD);
            d.book(45,167,267,266,0);
            d.label(355,167,590,86,"@title",25,INK_BOLD);
            d.label(355,250,590,55,"@author",17);
            d.label(355,318,590,46,"@percent",15,INK_BOLD);
            d.line(355,376,570,2);
            int p=s->progress[0];
            if (p>0 && p<=100) d.line(355,371,570*p/100,11);
            d.target(30,145,940,310,INK_OPEN);
            const int shift=s->due?62:0;
            if (s->due) {
                d.add(45,466,910,70,0,INK_BOX);
                d.label(75,466,560,70,"@review",18,INK_BOLD|INK_INVERSE);
                d.label(700,466,240,70,"Start  ›",18,center|INK_INVERSE);
                d.target(45,466,910,70,INK_REVIEW);
            } else d.line(45,466,910);
            d.label(45,477+shift,655,70-shift/6,s->recent?"RECENT BOOKS":"MORE BOOKS",15,INK_BOLD);
            d.label(720,477+shift,255,70-shift/6,"View all  ›",17,center,INK_TAB+1);
            for (int i=1; i<4 && i<s->count; ++i) {
                int x=45+(i-1)*320;
                d.book(x,562+shift*3/4,265,241-shift*3/4,i);
                d.label(x,806,273,55,"@title",15,INK_BOLD,INK_OPEN+i,i);
                d.label(x,857,273,36,"@short",13,0,INK_OPEN+i,i);
            }
        }
    } else if (view==INK_VIEW_SHELVES) {
        for (int i=0;i<7 && i<s->count;++i) {
            const int y=100+i*102;
            d.label(45,y,560,102,"@shelfname",19,INK_BOLD,0,i);
            d.label(620,y,335,102,"@shelfinfo",15,INK_CENTER,0,i);
            d.line(45,y+101,910);
            d.target(0,y,1000,102,INK_SHELF+i);
        }
        d.label(0,837,300,70,"‹  Prev",17,center,INK_PREV);
        d.label(300,837,400,70,"@pages",15,INK_CENTER);
        d.label(700,837,300,70,"Next  ›",17,center,INK_NEXT);
    } else if (view==INK_VIEW_SEARCH) {
        d.label(45,95,910,70,"@query",20,INK_BOLD|INK_CENTER|INK_FRAME);
        if (!s->count) d.label(45,290,910,80,"@empty",18,INK_CENTER);
        for (int i=0;i<4 && i<s->count;++i) {
            const int y=176+i*90;
            d.label(45,y,720,90,"@title",17,INK_BOLD,0,i);
            d.label(765,y,205,90,"@short",14,INK_CENTER,0,i);
            d.line(45,y+89,910);
            d.target(0,y,1000,90,INK_OPEN+i);
        }
        static const char *const keys[]={"1","2","3","4","5","6","7","8","9","0","q","w","e","r","t","y","u","i","o","p",
            "a","s","d","f","g","h","j","k","l","z","x","c","v","b","n","m"};
        const int lengths[]={10,10,9,7};
        for (int r=0,k=0;r<4;++r)
            for (int i=0;i<lengths[r];++i,++k) {
                const int id=keys[k][0]>='a'?keys[k][0]-'a':26+keys[k][0]-'0';
                d.label(25+(r==2?48:0)+i*96,552+r*86,88,78,keys[k],20,center|INK_FRAME,INK_KEY+id);
            }
        d.label(697,810,280,78,"Delete",17,center|INK_FRAME,INK_KEY_DELETE);
        d.label(25,896,664,78,"Space",17,center|INK_FRAME,INK_KEY_SPACE);
        d.label(697,896,280,78,"Clear",17,center|INK_FRAME,INK_KEY_CLEAR);
    } else if (s->tab==1) {
        d.label(45,85,440,72,"@shelf",17,INK_BOLD,INK_SHELVES);
        d.label(490,85,260,72,s->sort?"By title":"By recent",17,INK_CENTER,INK_SORT);
        d.label(760,85,220,72,"Search",17,center,INK_SEARCH);
        if (!s->count) d.label(45,375,910,80,"No books here yet",19,INK_CENTER);
        for (int i=0;i<s->rows && i<s->count;++i) {
            int y=172+(660*i)/s->rows, h=660/s->rows;
            d.line(45,y,910);
            d.label(45,y,720,h,"@title",s->compact?16:19,INK_BOLD,0,i);
            d.label(765,y,205,h,"@short",14,INK_CENTER,0,i);
            d.target(0,y,1000,h,INK_OPEN+i);
        }
        d.line(45,833,910);
        d.label(0,837,300,70,"‹  Prev",17,center,INK_PREV);
        d.label(300,837,400,70,"@pages",15,INK_CENTER);
        d.label(700,837,300,70,"Next  ›",17,center,INK_NEXT);
    } else if (s->tab==3) {
        const char *settings[]={"Compact library","Book covers","Cover on sleep","Save words I look up","Vietnamese dictionary first","Flashcard answer","Vietnamese hints in books","Browse files"};
        for (int i=0;i<8;++i) d.row(95+i*88,88,settings[i],"@value",i==7?INK_FILES:INK_SETTING+i,i);
        d.label(45,815,910,75,"InkLeaf 0.8   /   KOReader",14,INK_CENTER);
    } else if (!view) {
        d.label(45,95,910,50,"TO REVIEW",15,INK_BOLD);
        d.label(45,145,910,105,"@due",36,INK_BOLD);
        if (s->due) d.button(45,270,910,100,"Start review",INK_REVIEW);
        else d.label(45,270,910,100,"@next",18);
        d.line(45,410,910);
        d.row(411,96,"My words","@saved",INK_LIST+1);
        d.row(507,96,"Learned","@learned",INK_LIST+2);
        d.row(603,96,"Read today","@today",INK_GOAL);
        d.row(699,96,"Reading stats","›",INK_STATS);
        d.label(45,815,910,75,"@hint",14,INK_CENTER);
    } else if (view==INK_VIEW_FRONT) {
        d.label(45,230,910,110,"@word",44,center);
        d.wrap(85,390,830,340,"@sentence",22);
        d.label(45,750,910,50,"@book",14,INK_CENTER);
        d.button(45,850,910,115,"Show meaning",INK_SHOW);
    } else if (view==INK_VIEW_BACK || view==INK_VIEW_WORD) {
        d.label(45,92,910,85,"@word",34,INK_BOLD);
        d.label(45,175,910,48,"@sound",15);
        d.line(45,232,910,2);
        d.wrap(45,248,910,200,"@main",25,INK_BOLD);
        d.wrap(45,455,910,125,"@second",18);
        d.line(45,590,910);
        d.wrap(45,605,910,165,"@sentence",18);
        d.label(45,775,910,45,"@book",14);
        if (view==INK_VIEW_BACK) {
            d.line(45,850,440,3); d.line(45,962,440,3); d.line(45,850,4,115); d.line(481,850,4,115);
            d.label(45,858,440,62,"Forgot",20,center);
            d.label(45,910,440,42,"again in this review",13,INK_CENTER);
            d.target(45,850,440,115,INK_FORGOT);
            d.add(515,850,440,115,0,INK_BOX);
            d.label(515,858,440,62,"Got it",20,center|INK_INVERSE);
            d.label(515,910,440,42,"@again",13,INK_CENTER|INK_INVERSE);
            d.target(515,850,440,115,INK_GOT);
        } else {
            d.label(45,825,910,45,"@when",15,INK_BOLD);
            if (!s->learned) d.button(45,880,910,90,"I know this word",INK_KNOW);
        }
    } else if (view==INK_VIEW_DONE) {
        d.label(45,170,910,120,"@reviewed",44,center);
        d.line(45,340,910);
        d.row(341,100,"Remembered first time","@first");
        d.row(441,100,"Forgot at least once","@missed");
        d.row(541,100,"Still to review","@left");
        if (s->due) d.button(45,720,910,100,"Review more",INK_REVIEW);
        else if (s->has_last) d.button(45,720,910,100,"Continue reading",INK_READ);
        d.label(45,850,910,100,"Home",20,center,INK_TAB);
    } else if (view==INK_VIEW_WORDS) {
        const char *lists[]={"To review","Learning","Learned"};
        for (int i=0;i<3;++i) {
            d.label(i*333,85,333,72,lists[i],17,i==s->list?center:INK_CENTER,INK_LIST+i);
            if (i==s->list) d.line(i*333+70,156,193,5);
        }
        if (!s->count) d.label(45,375,910,80,"No words here yet",19,INK_CENTER);
        for (int i=0;i<7 && i<s->count;++i) {
            const int y=172+i*94;
            d.line(45,y,910);
            d.label(45,y,310,94,"@word",19,INK_BOLD,0,i);
            d.label(370,y,585,94,"@meaning",15,0,0,i);
            d.target(0,y,1000,94,INK_WORD+i);
        }
        d.line(45,833,910);
        d.label(0,837,300,70,"‹  Prev",17,center,INK_PREV);
        d.label(300,837,400,70,"@pages",15,INK_CENTER);
        d.label(700,837,300,70,"Next  ›",17,center,INK_NEXT);
    } else if (view==INK_VIEW_GOAL) {
        d.label(45,110,910,110,"@goal",40,center);
        d.label(45,215,910,55,"of reading a day",17,INK_CENTER);
        const char *minutes[]={"10","20","30","45"};
        const int values[]={10,20,30,45};
        for (int i=0;i<4;++i) {
            const int x=45+i*232;
            if (s->goal==values[i]) d.add(x,310,214,90,0,INK_BOX);
            d.label(x,310,214,90,minutes[i],20,center|(s->goal==values[i]?INK_INVERSE:INK_FRAME),INK_MINUTES+i);
        }
        d.label(45,460,910,50,"LAST 7 DAYS, IN MINUTES",15,INK_BOLD);
        for (int i=0;i<7;++i) {
            const int x=45+i*132;
            const bool met=s->goal>0&&s->week[i]>=s->goal;
            if (met) d.add(x,525,118,90,0,INK_BOX);
            d.label(x,525,118,90,"@minutes",18,center|(met?INK_INVERSE:INK_FRAME),0,i);
            d.label(x,620,118,45,"@day",14,INK_CENTER,0,i);
        }
        d.label(45,720,910,80,"@streak",22,center);
    } else {
        const char *stats[]={"Books in library","Books opened","Active days","Reading time","Today"};
        for (int i=0;i<5;++i) d.row(125+i*114,114,stats[i],"@value",0,i);
        d.label(45,815,910,75,"Reading time uses saved KOReader sessions.",14,INK_CENTER);
    }
    if (view==0 || view==INK_VIEW_WORDS || (view>=INK_VIEW_STATS && view<=INK_VIEW_SHELVES)) {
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
