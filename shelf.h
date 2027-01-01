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
} InkState;
enum {
    INK_TEXT=1, INK_BOLD=2, INK_CENTER=4, INK_INVERSE=8, INK_COVER=16,
    INK_BOX=32, INK_HIT=64,
    INK_EXIT=1, INK_FILES=2, INK_PREV=3, INK_NEXT=4,
    INK_TAB=10, INK_FILTER=20, INK_OPEN=30, INK_SETTING=50
};
int ink_layout(const InkState *state, InkNode *nodes, int capacity);
int ink_hit(const InkNode *nodes, int count, int x, int y);
