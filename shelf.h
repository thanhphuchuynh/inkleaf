/* Shared by home.cpp, shelf.cpp and the macOS preview. Units are thousandths
   of screen width / height. Each node is also its own touch target. */
typedef struct {
    int x, y, w, h;
    int size, style, action, slot;
    const char *text;
} InkNode;
typedef struct {
    int tab, filter, page, pages, count, rows, has_last, recent, compact;
    int progress[10];
    int view, due, saved, list, learned;  /* learning; see INK_VIEW_* */
} InkState;
enum {
    INK_TEXT=1, INK_BOLD=2, INK_CENTER=4, INK_INVERSE=8, INK_COVER=16,
    INK_BOX=32, INK_HIT=64, INK_WRAP=128,
    INK_EXIT=1, INK_FILES=2, INK_PREV=3, INK_NEXT=4,
    INK_TAB=10, INK_FILTER=20, INK_OPEN=30, INK_SETTING=50,
    INK_REVIEW=60, INK_SHOW=61, INK_FORGOT=62, INK_GOT=63, INK_BACK=64, INK_STATS=65,
    INK_KNOW=66, INK_READ=67, INK_LIST=70, INK_WORD=80,
    INK_VIEW_FRONT=1, INK_VIEW_BACK=2, INK_VIEW_DONE=3, INK_VIEW_WORDS=4, INK_VIEW_WORD=5, INK_VIEW_STATS=6
};
int ink_layout(const InkState *state, InkNode *nodes, int capacity);
int ink_hit(const InkNode *nodes, int count, int x, int y);
