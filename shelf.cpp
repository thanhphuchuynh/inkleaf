extern "C" {
#include "package/inkleaf/shelf.h"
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
    void target(int x,int y,int w,int h,int action) { add(x,y,w,h,0,INK_HIT,action); }
    void book(int x,int y,int w,int h,int i) { add(x,y,w,h,0,INK_COVER,INK_OPEN+i,i); }
};
constexpr int center=INK_CENTER|INK_BOLD;
}

int ink_layout(const InkState *s,InkNode *out,int cap) {
    if (!s || !out || cap<1 || s->tab<0 || s->tab>3 || s->rows<1 || s->rows>10) return -1;
    Scene d{out,cap,0};
    const char *tabs[]={"Home","Library","Stats","Settings"};
    d.label(45,6,470,72,s->tab?tabs[s->tab]:"InkLeaf",30,INK_BOLD);
    d.label(525,6,270,72,"@status",15,INK_CENTER);
    d.label(810,6,170,72,"Exit",18,center,INK_EXIT);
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
            d.line(45,466,910);
            d.label(45,477,655,70,s->recent?"RECENT BOOKS":"MORE BOOKS",15,INK_BOLD);
            d.label(720,477,255,70,"View all  ›",17,center,INK_TAB+1);
            for (int i=1; i<4 && i<s->count; ++i) {
                int x=45+(i-1)*320;
                d.book(x,562,265,241,i);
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
    } else {
        const char *stats[]={"Books in library","Books opened","Active days","Reading time","Today"};
        const char *settings[]={"Compact library","Book covers","Cover on sleep","Save vocabulary","English → Vietnamese","Browse files"};
        for (int i=0;i<(s->tab==2?5:6);++i) {
            int y=125+i*114;
            d.label(45,y,660,114,s->tab==2?stats[i]:settings[i],19,INK_BOLD);
            d.label(710,y,250,114,"@value",17,INK_CENTER,0,i);
            d.line(45,y+113,910);
            if (s->tab==3) d.target(0,y,1000,114,i==5?INK_FILES:INK_SETTING+i);
        }
        d.label(45,815,910,75,s->tab==2?"Reading time uses saved KOReader sessions.":"InkLeaf 0.4   /   KOReader",14,INK_CENTER);
    }
    d.line(0,916,1000,2);
    for (int i=0;i<4;++i) {
        if (i==s->tab) d.add(i*250,918,250,82,0,INK_BOX);
        d.label(i*250,918,250,82,tabs[i],17,center|(i==s->tab?INK_INVERSE:0),INK_TAB+i);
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
