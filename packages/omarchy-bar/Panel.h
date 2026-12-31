#import <Cocoa/Cocoa.h>

typedef void (^Action)(void);

// Run directly, never through a shell. Returns trimmed stdout, or nil on failure.
NSString *Run(NSArray<NSString *> *argv);
void Open(NSString *url);
NSFont *Mono(CGFloat size);

@interface Panel : NSObject
@property(readonly) NSString *name;   // Full SketchyBar item name, e.g. clock.1
@property(readonly) NSString *button; // left, middle, right, scroll, sync
@property(readonly) NSInteger delta;  // Positive for scroll up, zero on clicks
@property(readonly) NSScreen *screen;
@property(readonly) NSColor *ink, *background, *accent, *muted;
@property CGFloat width; // Default 380 including 16pt content insets per side
@property BOOL yielding; // Keep open while a system permission dialog has focus
@property(copy) BOOL (^keyHandler)(NSEvent *event);
@property(copy) void (^scrollHandler)(CGFloat delta);

// Start a page, populate, then present. Reset cancels stale async completions.
- (void)reset:(NSString *)title subtitle:(NSString *)subtitle icon:(NSString *)icon;
- (void)section:(NSString *)title;
- (void)text:(NSString *)text;
- (NSButton *)row:(NSString *)label detail:(NSString *)detail action:(Action)action;
- (void)buttons:(NSArray<NSString *> *)labels actions:(NSArray<Action> *)actions;
- (NSSlider *)slider:(NSString *)label value:(double)percent change:(void (^)(double percent))change;
- (NSTextField *)field:(NSString *)placeholder secure:(BOOL)secure submit:(void (^)(NSString *value))submit;
- (void)add:(NSView *)view height:(CGFloat)height;
- (NSRect)itemFrame;
- (void)present;
- (void)close;
- (void)notice:(NSString *)message;
- (void)osd:(NSString *)name percent:(double)percent;
// Work runs off the main thread. Completion executes on the current page only.
- (void)background:(id (^)(void))work then:(void (^)(id result))completion;
@end

void ShowAudio(Panel *p);
void ShowMonitor(Panel *p);
void ShowNetwork(Panel *p);
void ShowBluetooth(Panel *p);
void ShowClock(Panel *p);
void ShowTimeZone(Panel *p);
void ShowWorld(Panel *p);
void ShowWeather(Panel *p);
void ShowAgents(Panel *p);
void ShowPower(Panel *p);
void ShowMenu(Panel *p);
void ShowTray(Panel *p);
