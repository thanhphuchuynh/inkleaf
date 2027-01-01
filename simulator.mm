#import <Cocoa/Cocoa.h>
extern "C" {
#include "package/inkleaf/shelf.h"
}

// Synthetic fixtures only: running or sharing the preview never reads the Kindle.
static NSArray *titles() {
    return @[@"The Wind in the Willows", @"Walden", @"The Sea-Wolf", @"The Time Machine",
             @"Under the Pines", @"A Book of Birds", @"The Lost World", @"The Garden",
             @"Night and Day", @"Across the Plains", @"An Inland Voyage"];
}
static void text(NSString *s, NSRect rect, int size, int flags) {
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];
    style.alignment=flags&INK_CENTER ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    style.lineBreakMode=NSLineBreakByTruncatingTail;
    NSFont *font=[NSFont systemFontOfSize:size*0.83 weight:flags&INK_BOLD?NSFontWeightSemibold:NSFontWeightRegular];
    NSDictionary *attrs=@{NSFontAttributeName:font,NSParagraphStyleAttributeName:style,
        NSForegroundColorAttributeName:flags&INK_INVERSE?NSColor.whiteColor:NSColor.blackColor};
    rect.origin.y+=(rect.size.height-[s sizeWithAttributes:attrs].height)*.5;
    [s drawInRect:rect withAttributes:attrs];
}
@interface Preview : NSView {
    InkState state;
    InkNode nodes[128];
    int count, selected, ids[12];
    bool options[5], reading;
}
- (void)selectTab:(int)tab;
@end
@implementation Preview
- (BOOL)isFlipped {return YES;}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self=[super initWithFrame:frame])) {
        state.has_last=state.recent=state.page=1;
        options[1]=YES;
    }
    return self;
}
- (void)selectTab:(int)tab { state.tab=MAX(0,MIN(3,tab)); }
- (NSString *)resolve:(const InkNode &)n {
    NSString *key=[NSString stringWithUTF8String:n.text];
    int i=ids[n.slot];
    if ([key isEqual:@"@title"]) return titles()[i];
    if ([key isEqual:@"@author"]) return (@[@"Kenneth Grahame",@"Henry David Thoreau",@"Jack London",@"H. G. Wells"])[i%4];
    if ([key isEqual:@"@status"]) return @"10:30   85%";
    if ([key isEqual:@"@pages"]) return [NSString stringWithFormat:@"%d / %d",state.page,state.pages];
    if ([key isEqual:@"@short"]) return state.tab ? (@[@"EPUB",@"PDF",@"TXT"])[i%3] : @"EPUB";
    if ([key isEqual:@"@percent"]) return @"68% read";
    if ([key isEqual:@"@value"]) {
        if (state.tab==2) return (@[@"11",@"4",@"12",@"8h 25m",@"0h 17m"])[n.slot];
        return n.slot==5?@"›":options[n.slot]?@"On":@"Off";
    }
    return key;
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.whiteColor setFill]; NSRectFill(self.bounds);
    state.rows=options[0]?9:7;
    state.compact=options[0];
    int total=0;
    for (int i=0;i<11;++i) {
        if (state.tab!=1 || !state.filter || i%3+1==state.filter) ids[total++]=i;
    }
    state.pages=(total+state.rows-1)/state.rows;
    if (state.page>state.pages) state.page=state.pages;
    int offset=state.tab==1?(state.page-1)*state.rows:0;
    state.count=MIN(total-offset,state.rows);
    for (int i=0;i<state.count;++i) ids[i]=ids[i+offset];
    state.progress[0]=68;
    count=ink_layout(&state,nodes,128);
    if (reading) {
        text(titles()[selected],NSMakeRect(20,240,496,80),26,INK_CENTER|INK_BOLD);
        text(@"Reader handoff • click to return",NSMakeRect(20,320,496,60),17,INK_CENTER);
        return;
    }
    for (int j=0;j<count;++j) {
        auto &n=nodes[j];
        NSRect r=NSMakeRect(n.x*.536,n.y*.724,n.w*.536,n.h*.724);
        [NSColor.blackColor setFill];
        if (n.style==INK_BOX) NSRectFill(r);
        if (n.style&INK_TEXT) text([self resolve:n],r,n.size,n.style);
        if (n.style==INK_COVER) {
            NSRectFill(r);
            NSRect inside=NSInsetRect(r,5,5);
            [NSColor.whiteColor setStroke];
            NSFrameRect(inside);
            if (options[1]) {
                [NSColor.whiteColor setFill];
                for (int k=0;k<5+n.slot;++k) {
                    NSRect shape=NSMakeRect(r.origin.x+17+k*5,r.origin.y+18+k*6,r.size.width-36-k*10,40);
                    [[NSBezierPath bezierPathWithOvalInRect:shape] stroke];
                }
                r.origin.y+=39;
            }
            text(options[1]?titles()[ids[n.slot]]:@"EPUB",NSInsetRect(r,10,0),14,INK_INVERSE|INK_CENTER|INK_BOLD);
        }
    }
}
- (void)mouseDown:(NSEvent *)event {
    NSPoint p=[self convertPoint:event.locationInWindow fromView:nil];
    int a=ink_hit(nodes,count,p.x/.536,p.y/.724);
    if (reading) reading=false;
    else if (a==INK_EXIT) [NSApp terminate:nil];
    else if (a==INK_FILES) { state.tab=1; state.filter=0; state.page=1; }
    else if (a>=10 && a<14) state.tab=a-10;
    else if (a>=20 && a<24) { state.filter=a-20; state.page=1; }
    else if (a>=30 && a<40) { selected=ids[a-30]; reading=true; }
    else if (a>=50 && a<55) options[a-50]=!options[a-50];
    else if (a==INK_NEXT && state.page<state.pages) ++state.page;
    else if (a==INK_PREV && state.page>1) --state.page;
    self.needsDisplay=YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect r=NSMakeRect(0,0,536,724);
        Preview *v=[[Preview alloc] initWithFrame:r];
        if (argc>=2) {  // InkLeaf out.png [tab 0-3]
            if (argc>2) [v selectTab:atoi(argv[2])];
            NSBitmapImageRep *bmp=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:536 pixelsHigh:724
                bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            NSGraphicsContext *bitmap=[NSGraphicsContext graphicsContextWithBitmapImageRep:bmp];
            CGContextTranslateCTM(bitmap.CGContext,0,724);
            CGContextScaleCTM(bitmap.CGContext,1,-1);
            NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:bitmap.CGContext flipped:YES];
            [v drawRect:r];
            return [[bmp representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES]?0:1;
        }
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable
            backing:NSBackingStoreBuffered defer:NO];
        window.title=@"InkLeaf   /   Basic 4 preview";
        window.contentView=v;
        window.releasedWhenClosed=NO;
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:window queue:nil
            usingBlock:^(NSNotification *){ [NSApp stop:nil]; }];
        [window center]; [window makeKeyAndOrderFront:nil]; [NSApp activateIgnoringOtherApps:YES];
        [NSApp run];
    }
}
