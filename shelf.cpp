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
    if (!s || !out || cap<1 || s->tab<0 || s->tab>3 || s->rows<1 || s->rows>10 || s->view<0 || s->view>6) return -1;
    Scene d{out,cap,0};
    const char *tabs[]={"Home","Library","Learn","Settings"};
    const int view=s->tab==2?s->view:0;
    const char *titles[]={"","@session","@session","Review done","My words","Word","Reading stats"};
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
    } else if (s->tab==1) {
        const char *filters[]={"All","EPUB","PDF","Other"};
        for (int i=0;i<4;++i) {
            d.label(i*250,85,250,72,filters[i],17,i==s->filter?center:INK_CENTER,INK_FILTER+i);
            if (i==s->filter) d.line(i*250+46,156,158,5);
        }
        if (!s->count) d.label(45,375,910,80,"No books in this filter",19,INK_CENTER);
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
        const char *settings[]={"Compact library","Book covers","Cover on sleep","Save words I look up","Vietnamese dictionary first","Flashcard answer","Browse files"};
        for (int i=0;i<7;++i) d.row(95+i*100,100,settings[i],"@value",i==6?INK_FILES:INK_SETTING+i,i);
        d.label(45,815,910,75,"InkLeaf 0.6.1   /   KOReader",14,INK_CENTER);
    } else if (!view) {
        d.label(45,95,910,50,"TO REVIEW",15,INK_BOLD);
        d.label(45,145,910,105,"@due",36,INK_BOLD);
        if (s->due) d.button(45,270,910,100,"Start review",INK_REVIEW);
        else d.label(45,270,910,100,"@next",18);
        d.line(45,410,910);
        d.row(411,96,"My words","@saved",INK_LIST+1);
        d.row(507,96,"Learned","@learned",INK_LIST+2);
        d.row(603,96,"Read today","@value",0,4);
        d.row(699,96,"Reading stats","›",INK_STATS);
        d.label(45,815,910,75,"Hold a word in a book to save it here.",14,INK_CENTER);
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
    } else {
        const char *stats[]={"Books in library","Books opened","Active days","Reading time","Today"};
        for (int i=0;i<5;++i) d.row(125+i*114,114,stats[i],"@value",0,i);
        d.label(45,815,910,75,"Reading time uses saved KOReader sessions.",14,INK_CENTER);
    }
    if (view==0 || view==INK_VIEW_WORDS || view==INK_VIEW_STATS) {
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
