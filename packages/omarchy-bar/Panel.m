#import "Panel.h"
#import <sys/file.h>
#import <QuartzCore/QuartzCore.h>
#import <unistd.h>

NSString *Run(NSArray<NSString *> *argv) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/env"];
    task.arguments = argv;
    NSPipe *out = [NSPipe pipe];
    task.standardOutput = out;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:nil]) return nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
        if (task.running) [task terminate];
    });
    NSData *data = [out.fileHandleForReading readDataToEndOfFile];
    [task waitUntilExit];
    if (task.terminationStatus != 0) return nil;
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

void Open(NSString *url) {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}

NSFont *Mono(CGFloat size) {
    return [NSFont fontWithName:@"JetBrainsMonoNF-Regular" size:size] ?:
           [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
}

static NSColor *Color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0
                                blue:(rgb & 255) / 255.0 alpha:1];
}

@interface Popup : NSPanel
@end
@implementation Popup
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Page : NSView
@end
@implementation Page
- (BOOL)isFlipped { return YES; }
@end

@interface Row : NSButton
@property(copy) Action activate;
@property NSColor *tint;
@property(nonatomic) BOOL selected;
@property(copy) NSString *detail;
@property NSColor *secondary;
@end
@implementation Row
- (void)press { if (self.activate) self.activate(); }
- (void)setSelected:(BOOL)selected {
    _selected = selected;
    self.layer.backgroundColor = [self.tint colorWithAlphaComponent:selected ? 0.18 : 0].CGColor;
}
- (void)mouseEntered:(NSEvent *)event {
    if (![self.window.firstResponder isKindOfClass:NSText.class]) [self.window makeFirstResponder:self];
}
- (void)drawRect:(NSRect)dirty {
    if (!self.detail) { [super drawRect:dirty]; return; }
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *attrs = @{NSFontAttributeName:Mono(11), NSForegroundColorAttributeName:self.secondary,
                            NSParagraphStyleAttributeName:style};
    CGFloat right = MIN(NSWidth(self.bounds)*.56, ceil([self.detail sizeWithAttributes:attrs].width));
    CGFloat y = floor((NSHeight(self.bounds)-16)/2);
    [self.detail drawInRect:NSMakeRect(NSWidth(self.bounds)-right-6,y,right,16) withAttributes:attrs];
    [self.attributedTitle drawInRect:NSMakeRect(6,y,NSWidth(self.bounds)-right-16,17)];
}
- (BOOL)acceptsFirstResponder { return self.enabled; }
- (BOOL)becomeFirstResponder { self.selected = YES; return YES; }
- (BOOL)resignFirstResponder { self.selected = NO; return YES; }
@end

@interface Meter : NSSlider
@property(copy) void (^change)(double);
@property NSTextField *reading;
@end
@implementation Meter
- (void)setDoubleValue:(double)value {
    [super setDoubleValue:value];
    self.reading.stringValue = [NSString stringWithFormat:@"%.0f%%", self.doubleValue];
}
- (void)adjust {
    self.reading.stringValue = [NSString stringWithFormat:@"%.0f%%", self.doubleValue];
    self.change(self.doubleValue);
}
@end

@interface Panel () <NSWindowDelegate>
@property Popup *window;
@property NSScrollView *scroll;
@property Page *page;
@property CGFloat cursor;
@property NSMutableArray<NSControl *> *controls;
@property NSMutableArray<Action> *submits;
@property NSUInteger generation;
@property NSRect anchor;
@property NSEdgeInsets gaps;
@property BOOL shown;
@property BOOL transient;
@end

@implementation Panel
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    _name = env[@"NAME"];
    _button = env[@"BUTTON"] ?: @"left";
    _delta = [env[@"SCROLL_DELTA"] integerValue];
    _width = 380;
    _screen = NSScreen.mainScreen;
    NSPoint mouse = NSEvent.mouseLocation;
    for (NSScreen *s in NSScreen.screens) if (NSPointInRect(mouse, s.frame)) _screen = s;
    BOOL dark = [[NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"] isEqual:@"Dark"];
    _ink = Color(dark ? 0xc0caf5 : 0x233f81);
    _background = Color(dark ? 0x1a1b26 : 0xe1e2e7);
    _accent = Color(dark ? 0x7aa2f7 : 0x2168c9);
    _muted = Color(dark ? 0xa9b1d6 : 0x6172b0);
    return self;
}

- (NSRect)itemFrame {
    NSPoint mouse = NSEvent.mouseLocation;
    CGFloat top = NSMaxY(self.screen.frame);
    CGFloat h = MAX(NSStatusBar.systemStatusBar.thickness, top - NSMaxY(self.screen.visibleFrame));
    NSRect fallback = NSMakeRect(mouse.x - 14, top - h, 28, h);
    NSString *json = Run(@[@"sketchybar", @"--query", self.name]);
    if (!json.length) return fallback;
    NSDictionary *item = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    // SketchyBar uses global Quartz coordinates; AppKit's origin is bottom left.
    for (NSDictionary *r in [item[@"bounding_rects"] allValues]) {
        CGFloat y = NSMaxY(NSScreen.screens.firstObject.frame) - [r[@"origin"][1] doubleValue];
        NSRect rect = NSMakeRect([r[@"origin"][0] doubleValue], y - [r[@"size"][1] doubleValue],
                                 [r[@"size"][0] doubleValue], [r[@"size"][1] doubleValue]);
        if (NSIntersectsRect(rect, self.screen.frame)) return rect;
    }
    return fallback;
}

- (NSTextField *)label:(NSString *)value size:(CGFloat)size color:(NSColor *)color {
    NSTextField *label = [NSTextField labelWithString:value ?: @""];
    label.font = Mono(size);
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}

- (void)add:(NSView *)view height:(CGFloat)height {
    view.frame = NSMakeRect(0, self.cursor, self.width - 32, height);
    [self.page addSubview:view];
    self.cursor += height + 4;
}

- (void)reset:(NSString *)title subtitle:(NSString *)subtitle icon:(NSString *)icon {
    self.generation++;
    self.keyHandler = nil;
    self.scrollHandler = nil;
    self.page = [Page new];
    self.controls = [NSMutableArray array];
    self.submits = [NSMutableArray array];
    self.cursor = 0;
    NSView *header = [NSView new];
    CGFloat lead = icon.length ? 39 : 0;
    CGFloat height = subtitle.length ? 40 : 28;
    NSTextField *mark = [self label:icon size:24 color:self.accent];
    mark.frame = NSMakeRect(0, (height - 32)/2, 36, 32);
    [header addSubview:mark];
    NSTextField *heading = [self label:title size:15 color:self.ink];
    heading.frame = NSMakeRect(lead, height - 23, self.width - 32 - lead, 21);
    [header addSubview:heading];
    if (subtitle.length) {
        NSTextField *detail = [self label:subtitle.uppercaseString size:10 color:self.muted];
        detail.frame = NSMakeRect(lead, 0, self.width - 32 - lead, 16);
        [header addSubview:detail];
    }
    [self add:header height:height];
    self.cursor += 5;
}

- (void)section:(NSString *)title {
    self.cursor += 6;
    NSTextField *section = [self label:title.uppercaseString size:11 color:self.accent];
    [self add:section height:17];
}

- (void)text:(NSString *)text {
    NSTextField *label = [NSTextField wrappingLabelWithString:text ?: @""];
    label.font = Mono(12);
    label.textColor = self.muted;
    label.preferredMaxLayoutWidth = self.width - 32;
    [self add:label height:MAX(18, ceil(label.fittingSize.height))];
}

- (Row *)button:(NSString *)label action:(Action)action {
    Row *b = [Row new];
    b.title = label;
    b.target = b;
    b.action = @selector(press);
    b.activate = action;
    b.bordered = NO;
    b.font = Mono(12);
    b.contentTintColor = self.ink;
    b.focusRingType = NSFocusRingTypeNone;
    b.wantsLayer = YES;
    b.tint = self.accent;
    b.enabled = action != nil;
    if (action) {
        [self.controls addObject:b];
        [b addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
            options:NSTrackingActiveAlways|NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited owner:b userInfo:nil]];
    }
    return b;
}

- (NSButton *)row:(NSString *)label detail:(NSString *)detail action:(Action)action {
    Row *b = [self button:label action:action];
    b.detail = detail ?: @"";
    b.secondary = self.muted;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    b.alignment = NSTextAlignmentLeft;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:label ?: @""
        attributes:@{NSFontAttributeName:Mono(12), NSForegroundColorAttributeName:self.ink, NSParagraphStyleAttributeName:style}];
    [self add:b height:action ? 26 : 20];
    b.toolTip = detail.length ? [NSString stringWithFormat:@"%@  %@", label, detail] : label;
    return b;
}

- (void)buttons:(NSArray<NSString *> *)labels actions:(NSArray<Action> *)actions {
    NSView *strip = [NSView new];
    CGFloat width = floor((self.width - 32 - (labels.count - 1) * 4) / labels.count);
    for (NSUInteger i = 0; i < labels.count; i++) {
        Row *b = [self button:labels[i] action:actions[i]];
        b.frame = NSMakeRect(i * (width + 4), 0, width, 27);
        b.layer.borderColor = [self.ink colorWithAlphaComponent:.24].CGColor;
        b.layer.borderWidth = 1;
        [strip addSubview:b];
    }
    [self add:strip height:27];
}

- (NSSlider *)slider:(NSString *)label value:(double)percent change:(void (^)(double))change {
    CGFloat width = self.width - 32;
    NSView *box = [NSView new];
    NSTextField *title = [self label:label size:12 color:self.ink];
    title.frame = NSMakeRect(0, 24, width-50, 18);
    [box addSubview:title];
    Meter *slider = [Meter new];
    slider.minValue = 0;
    slider.maxValue = 100;
    slider.doubleValue = percent;
    slider.action = @selector(adjust);
    slider.target = slider;
    slider.change = change;
    slider.continuous = YES;
    slider.trackFillColor = self.accent;
    slider.frame = NSMakeRect(0, 0, width, 22);
    slider.reading = [self label:[NSString stringWithFormat:@"%.0f%%",percent] size:12 color:self.accent];
    slider.reading.frame = NSMakeRect(width-50, 24, 50, 18);
    slider.reading.alignment = NSTextAlignmentRight;
    [box addSubview:slider.reading];
    [box addSubview:slider];
    [self.controls addObject:slider];
    [self add:box height:44];
    return slider;
}

- (NSTextField *)field:(NSString *)placeholder secure:(BOOL)secure submit:(void (^)(NSString *))submit {
    NSTextField *field = secure ? [NSSecureTextField new] : [NSTextField new];
    field.placeholderString = placeholder;
    field.font = Mono(13);
    field.textColor = self.ink;
    field.backgroundColor = self.background;
    field.target = self;
    field.action = @selector(submit:);
    field.tag = self.submits.count;
    __weak NSTextField *weak = field;
    [self.submits addObject:^{ submit(weak.stringValue); }];
    [self.controls addObject:field];
    [self add:field height:26];
    return field;
}

- (void)submit:(NSTextField *)field { self.submits[field.tag](); }

- (void)background:(id (^)(void))work then:(void (^)(id))completion {
    NSUInteger page = self.generation;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        id value = work();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.generation == page) completion(value);
        });
    });
}

- (BOOL)handle:(NSEvent *)event {
    if (event.type == NSEventTypeScrollWheel) {
        if (!self.scrollHandler) return NO;
        if (event.scrollingDeltaY) self.scrollHandler(event.scrollingDeltaY);
        return YES;
    }
    NSResponder *focus = self.window.firstResponder;
    BOOL editing = [focus isKindOfClass:NSText.class];
    if ((!editing || event.keyCode == 53) && self.keyHandler && self.keyHandler(event)) return YES;
    if (event.keyCode == 53) { [self close]; return YES; }
    if (editing && event.keyCode != 48) return NO;
    id control = editing ? (id)[(NSText *)focus delegate] : focus;
    NSInteger index = [self.controls indexOfObjectIdenticalTo:control];
    NSString *key = event.charactersIgnoringModifiers;
    if (!editing && (event.keyCode == 36 || event.keyCode == 76 || [key isEqual:@" "]) && [focus isKindOfClass:Row.class]) {
        [(Row *)focus press];
        return YES;
    }
    NSInteger step = 0;
    if (event.keyCode == 48) step = (event.modifierFlags & NSEventModifierFlagShift) ? -1 : 1;
    else if (event.keyCode == 125 || [key isEqual:@"j"]) step = 1;
    else if (event.keyCode == 126 || [key isEqual:@"k"]) step = -1;
    else if (event.keyCode == 123 || event.keyCode == 124 || [key isEqual:@"h"] || [key isEqual:@"l"]) {
        step = event.keyCode == 123 || [key isEqual:@"h"] ? -1 : 1;
        if ([focus isKindOfClass:Meter.class]) {
            Meter *m = (Meter *)focus;
            m.doubleValue = MIN(100, MAX(0, m.doubleValue + 5 * step));
            [m adjust];
            return YES;
        }
    }
    NSInteger count = self.controls.count;
    if (!step || !count) return NO;
    if (index == NSNotFound) index = step > 0 ? -1 : 0;
    for (NSInteger i = 0; i < count; i++) {
        index = (index + step + count) % count;
        NSControl *next = self.controls[index];
        if (next.hiddenOrHasHiddenAncestor || !next.enabled) continue;
        [self.window makeFirstResponder:next];
        [next scrollRectToVisible:next.bounds];
        break;
    }
    return YES;
}

- (void)makeWindow {
    self.anchor = self.itemFrame;
    NSString *json = Run(@[@"spaceman", @"config", @"show", @"--json"]);
    if (json.length) {
        NSDictionary *config = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSDictionary *gaps = config[@"settings"][@"gaps"];
        self.gaps = NSEdgeInsetsMake([gaps[@"top"] doubleValue], [gaps[@"left"] doubleValue],
                                    [gaps[@"bottom"] doubleValue], [gaps[@"right"] doubleValue]);
    }
    self.window = [[Popup alloc] initWithContentRect:NSZeroRect
        styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    self.window.delegate = self;
    self.window.level = NSPopUpMenuWindowLevel;
    self.window.hidesOnDeactivate = NO;
    self.window.collectionBehavior = NSWindowCollectionBehaviorTransient|NSWindowCollectionBehaviorMoveToActiveSpace|NSWindowCollectionBehaviorFullScreenAuxiliary;
    self.window.backgroundColor = self.background;
    self.window.contentView.wantsLayer = YES;
    self.window.contentView.layer.borderColor = self.accent.CGColor;
    self.window.contentView.layer.borderWidth = 2;
    self.window.hasShadow = YES;
    self.scroll = [NSScrollView new];
    self.scroll.drawsBackground = NO;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.autohidesScrollers = YES;
    self.scroll.scrollerStyle = NSScrollerStyleOverlay;
    [self.window.contentView addSubview:self.scroll];
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown|NSEventMaskScrollWheel handler:^NSEvent *(NSEvent *e) {
        return [self handle:e] ? nil : e;
    }];
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskOtherMouseDown handler:^(NSEvent *e) {
        if (!self.yielding && !NSPointInRect(NSEvent.mouseLocation, self.anchor)) [self close];
    }];
}

- (void)present {
    if (!self.window) [self makeWindow];
    self.shown = YES;
    NSRect screen = self.screen.visibleFrame;
    CGFloat top = NSMinY(self.anchor) - self.gaps.top;
    CGFloat height = MIN(self.cursor + 28, top - NSMinY(screen) - self.gaps.bottom);
    CGFloat x = MIN(MAX(NSMidX(self.anchor)-self.width/2, NSMinX(screen)+self.gaps.left), NSMaxX(screen)-self.width-self.gaps.right);
    CGFloat y = top - height;
    [self.window setFrame:NSMakeRect(floor(x), y, self.width, height) display:NO];
    self.scroll.frame = NSInsetRect(self.window.contentView.bounds,16,16);
    self.page.frame = NSMakeRect(0,0,self.width-32,self.cursor-4);
    self.scroll.documentView = self.page;
    [self.page scrollPoint:NSZeroPoint];
    if (self.transient) [self.window orderFrontRegardless];
    else {
        [self.window makeKeyAndOrderFront:nil];
        [self.window makeFirstResponder:self.controls.firstObject];
    }
}

- (void)notice:(NSString *)message {
    if (!self.page) [self reset:@"Omarchy" subtitle:nil icon:@"󰋽"];
    [self text:message];
    [self present];
}

- (void)osd:(NSString *)name percent:(double)percent {
    self.transient = YES;
    self.width = 260;
    [self reset:name subtitle:nil icon:nil];
    NSProgressIndicator *meter = [NSProgressIndicator new];
    meter.indeterminate = NO;
    meter.doubleValue = percent;
    [self add:meter height:12];
    [self present];
    [self performSelector:@selector(close) withObject:nil afterDelay:.85];
}

- (void)close {
    self.generation++;
    self.shown = NO;
    [self.window orderOut:nil];
    dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}
@end

// A fresh process owns each popup. Only dismissal crosses processes, never
// commands or field contents. A second press on the same item toggles it off.
int main(void) {
    @autoreleasepool {
        alarm(0); // SketchyBar's script watchdog must not close an open panel.
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        Panel *p = [Panel new];
        NSString *item = [p.name componentsSeparatedByString:@"."].firstObject;
        NSDictionary<NSString *,void (^)(Panel *)> *handlers = @{
            @"apple": ^(Panel *v){ ShowMenu(v); }, @"tray": ^(Panel *v){ ShowTray(v); },
            @"clock": ^(Panel *v){ if ([v.button isEqual:@"middle"]) ShowTimeZone(v); else ShowClock(v); },
            @"world": ^(Panel *v){ ShowWorld(v); },
            @"weather": ^(Panel *v){ ShowWeather(v); }, @"agents": ^(Panel *v){ ShowAgents(v); },
            @"bluetooth": ^(Panel *v){ ShowBluetooth(v); }, @"network": ^(Panel *v){ ShowNetwork(v); },
            @"audio": ^(Panel *v){ ShowAudio(v); }, @"power": ^(Panel *v){ ShowPower(v); },
            @"monitor": ^(Panel *v){ ShowMonitor(v); }
        };
        if ([item isEqual:@"pinned"]) item = @"tray";
        if (!item || !handlers[item]) return 2;
        if ([p.button isEqual:@"sync"]) { ShowTray(p); return 0; }
        NSString *event = @"dk.restart.omarchy-bar.dismiss";
        NSDistributedNotificationCenter *bus = NSDistributedNotificationCenter.defaultCenter;
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"omarchy-bar-%@.lock", item]];
        int fd = open(path.fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        BOOL toggle = fd >= 0 && flock(fd, LOCK_EX|LOCK_NB) != 0;
        [bus postNotificationName:event object:nil userInfo:nil deliverImmediately:YES];
        if (toggle && [p.button isEqual:@"left"] && ![p.name hasPrefix:@"pinned."]) return 0;
        [bus addObserverForName:event object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [p close]; }];
        handlers[item](p);
        if (p.shown) [NSApp run];
    }
    return 0;
}
