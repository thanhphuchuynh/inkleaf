/* Shared by home.cpp, shelf.cpp and the macOS preview. Units are thousandths
   of screen width / height. Each node is also its own touch target. */
typedef struct {
    int x, y, w, h;
    int size, style, action, slot;
    const char *text;
} InkNode;
typedef struct {
    int tab, sort, page, pages, count, rows, has_last;
    int view, due, saved, list, learned;  /* see INK_VIEW_* */
    int goal, today, chips, chip, shelved, confirm;  /* weekday 0-6; library chips; remove asked */
    int practice, result, digits, finished;  /* 0 mixed 1 cards 2 typing; 0 asking 1 right 2 wrong; number keys; of 1000 */
    int phrase, others;  /* typing a phrase: the space key; other meanings, at most 2 */
    int progress[10], week[7];  /* percent; minutes, Monday first */
} InkState;
enum {
    INK_TEXT=1, INK_BOLD=2, INK_CENTER=4, INK_INVERSE=8, INK_COVER=16,
    INK_BOX=32, INK_HIT=64, INK_WRAP=128, INK_FRAME=256,
    INK_RIGHT=512, INK_GREY=2048,
    INK_FLOW=1024,  /* y is the gap below the node before; empty text takes no room */
    INK_EXIT=1, INK_FILES=2, INK_PREV=3, INK_NEXT=4,
    INK_TAB=10, INK_SORT=20, INK_SHELVES=21, INK_SEARCH=22, INK_PROGRESS=23, INK_CONTINUE=24, INK_CHIP=25, INK_OPEN=30, INK_SHELF=40, INK_SETTING=50,
    INK_REVIEW=60, INK_SHOW=61, INK_FORGOT=62, INK_GOT=63, INK_BACK=64, INK_STATS=65,
    INK_KNOW=66, INK_READ=67, INK_GOAL=68, INK_REMOVE=69, INK_LIST=70, INK_WORD=80, INK_MINUTES=90,
    INK_KEY=100, INK_KEY_SPACE=136, INK_KEY_DELETE=137, INK_KEY_CLEAR=138, INK_KEY_LAYER=139,
    INK_CHECK=140, INK_LETTER=141, INK_UNKNOWN=142, INK_NEXTCARD=143, INK_PRACTICE=144, INK_USE=145,
    INK_VIEW_FRONT=1, INK_VIEW_BACK=2, INK_VIEW_DONE=3, INK_VIEW_WORDS=4, INK_VIEW_WORD=5, INK_VIEW_STATS=6, INK_VIEW_GOAL=7,
    INK_VIEW_SHELVES=8, INK_VIEW_SEARCH=9, INK_VIEW_PROGRESS=10, INK_VIEW_TYPE=11
};
int ink_layout(const InkState *state, InkNode *nodes, int capacity);
int ink_hit(const InkNode *nodes, int count, int x, int y);
