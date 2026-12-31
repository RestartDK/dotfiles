#import "Panel.h"
#import <CoreGraphics/CoreGraphics.h>

static CGDirectDisplayID ScreenID(NSScreen *screen) {
    return [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
}

static NSString *DisplayName(CGDirectDisplayID display) {
    for (NSScreen *screen in NSScreen.screens)
        if (ScreenID(screen) == display) return screen.localizedName;
    return CGDisplayIsBuiltin(display) ? @"Built-in Display" : [NSString stringWithFormat:@"Display %u", display];
}

static NSArray<NSNumber *> *Displays(void) {
    uint32_t count = 0;
    CGGetOnlineDisplayList(0, NULL, &count);
    if (!count) return @[];
    CGDirectDisplayID ids[count];
    NSMutableArray *displays = [NSMutableArray array];
    if (CGGetOnlineDisplayList(count, ids, &count) == kCGErrorSuccess) {
        for (uint32_t i = 0; i < count; i++)
            if (CGDisplayIsActive(ids[i]) || CGDisplayIsInMirrorSet(ids[i])) [displays addObject:@(ids[i])];
    }
    return displays;
}

static BOOL Configure(CGError (^apply)(CGDisplayConfigRef)) {
    CGDisplayConfigRef config;
    if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return NO;
    if (apply(config) != kCGErrorSuccess) {
        CGCancelDisplayConfiguration(config);
        return NO;
    }
    return CGCompleteDisplayConfiguration(config, kCGConfigurePermanently) == kCGErrorSuccess;
}

static NSString *BetterDisplay(CGDirectDisplayID display, NSString *operation, NSString *feature) {
    NSString *binary = @"/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay";
    if ([NSFileManager.defaultManager isExecutableFileAtPath:@"/opt/homebrew/bin/betterdisplaycli"])
        binary = @"/opt/homebrew/bin/betterdisplaycli";
    return Run(@[binary, operation, [NSString stringWithFormat:@"-displayID=%u", display], feature]);
}

static NSNumber *Brightness(CGDirectDisplayID display) {
    NSString *value = BetterDisplay(display, @"get", @"-brightness");
    double n;
    if (!value || ![[NSScanner scannerWithString:value] scanDouble:&n]) return nil;
    return @(round(MAX(0, MIN(1, n)) * 100));
}

static BOOL SetBrightness(CGDirectDisplayID display, double value) {
    return BetterDisplay(display, @"set", [NSString stringWithFormat:@"-brightness=%.0f%%", MAX(1, MIN(100, value))]) != nil;
}

static NSString *Resolution(CGDisplayModeRef mode) {
    return [NSString stringWithFormat:@"%zu×%zu", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode)];
}

static NSString *Scale(CGDisplayModeRef mode) {
    return CGDisplayModeGetPixelWidth(mode) > CGDisplayModeGetWidth(mode) ? @"2× HiDPI" : @"1×";
}

static NSString *Rate(CGDisplayModeRef mode) {
    double rate = CGDisplayModeGetRefreshRate(mode);
    return rate > 0 ? [NSString stringWithFormat:@"%g Hz", round(rate * 100) / 100] : @"Adaptive";
}

static NSString *Specs(CGDirectDisplayID display, CGDisplayModeRef mode, NSString *refresh) {
    NSMutableArray *specs = [NSMutableArray arrayWithObjects:Resolution(mode), refresh ?: Rate(mode), nil];
    CGSize mm = CGDisplayScreenSize(display);
    if (mm.width > 0 && mm.height > 0) {
        double x = 25.4 * CGDisplayModeGetPixelWidth(mode) / mm.width;
        double y = 25.4 * CGDisplayModeGetPixelHeight(mode) / mm.height;
        double ppi = round((x + y) / 2);
        if (fabs(x - y) < 0.1 * MAX(x, y) && ppi >= 50 && ppi <= 600)
            [specs addObject:[NSString stringWithFormat:@"%.0f ppi", ppi]];
    }
    return [specs componentsJoinedByString:@" · "];
}

// CoreGraphics uses top-left coordinates. Snap a drop to the closest free edge,
// aligning starts, centers and ends when the pointer is within eight view points.
static CGFloat Along(CGFloat position, CGFloat length, CGFloat start, CGFloat span, CGFloat snap) {
    CGFloat best = MAX(start - length + 1, MIN(start + span - 1, position));
    for (int i = 0; i <= 2; i++) {
        CGFloat target = start + (span - length) * i / 2;
        if (fabs(position - target) <= snap) {
            best = target;
            snap = fabs(position - target);
        }
    }
    return round(best);
}

@interface DisplayMap : NSView
@property(nonatomic, weak) Panel *panel;
@property(nonatomic) NSArray<NSNumber *> *displays;
@property(nonatomic) NSNumber *selected, *dragging;
@property(nonatomic) NSPoint start, delta;
@property(nonatomic, copy) void (^pick)(CGDirectDisplayID, BOOL);
@property(nonatomic, copy) void (^move)(CGDirectDisplayID, NSPoint);
@end

@implementation DisplayMap
- (BOOL)isFlipped { return YES; }
- (NSRect)extentExcept:(NSNumber *)skip {
    NSRect extent = NSZeroRect;
    for (NSNumber *display in self.displays)
        if (![display isEqual:skip]) extent = NSUnionRect(extent, CGDisplayBounds(display.unsignedIntValue));
    return extent;
}
- (CGFloat)ratio {
    NSRect extent = [self extentExcept:nil];
    return MIN(NSWidth(self.bounds) * 0.8 / NSWidth(extent), (NSHeight(self.bounds) - 16) / NSHeight(extent));
}
- (NSRect)box:(NSNumber *)display {
    NSRect extent = [self extentExcept:nil], frame = CGDisplayBounds(display.unsignedIntValue);
    CGFloat scale = self.ratio;
    return NSMakeRect(NSMidX(self.bounds) + (NSMinX(frame) - NSMidX(extent)) * scale,
                      NSMidY(self.bounds) + (NSMinY(frame) - NSMidY(extent)) * scale,
                      NSWidth(frame) * scale, NSHeight(frame) * scale);
}
- (void)drawRect:(NSRect)dirty {
    for (NSNumber *display in self.displays) {
        NSRect rect = NSInsetRect([self box:display], 2, 2);
        if ([display isEqual:self.dragging]) rect = NSOffsetRect(rect, self.delta.x, self.delta.y);
        NSColor *color = [display isEqual:self.selected] ? self.panel.accent : self.panel.muted;
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:4 yRadius:4];
        [[color colorWithAlphaComponent:0.16] setFill];
        [path fill];
        [color setStroke];
        [path stroke];
        NSString *name = DisplayName(display.unsignedIntValue);
        NSDictionary *attrs = @{NSFontAttributeName:Mono(11), NSForegroundColorAttributeName:self.panel.ink};
        NSSize size = [name sizeWithAttributes:attrs];
        if (size.width > rect.size.width - 6) {
            name = [NSString stringWithFormat:@"%lu", [self.displays indexOfObject:display] + 1];
            size = [name sizeWithAttributes:attrs];
        }
        [name drawAtPoint:NSMakePoint(NSMidX(rect) - size.width / 2, NSMidY(rect) - size.height / 2) withAttributes:attrs];
    }
}
- (void)drop:(NSNumber *)display at:(NSPoint)point {
    NSRect moving = CGDisplayBounds(display.unsignedIntValue);
    CGFloat distance = CGFLOAT_MAX, snap = 8 / self.ratio;
    NSPoint best = moving.origin;
    for (NSNumber *other in self.displays) {
        if ([display isEqual:other]) continue;
        NSRect r = CGDisplayBounds(other.unsignedIntValue);
        CGFloat x = Along(point.x, NSWidth(moving), NSMinX(r), NSWidth(r), snap);
        CGFloat y = Along(point.y, NSHeight(moving), NSMinY(r), NSHeight(r), snap);
        NSPoint options[] = {{NSMinX(r) - NSWidth(moving), y}, {NSMaxX(r), y},
                             {x, NSMinY(r) - NSHeight(moving)}, {x, NSMaxY(r)}};
        for (int i = 0; i < 4; i++) {
            NSRect candidate = {options[i], moving.size};
            CGFloat d = hypot(point.x - options[i].x, point.y - options[i].y);
            if (d >= distance) continue;
            BOOL free = YES;
            for (NSNumber *peer in self.displays)
                if (![display isEqual:peer] && NSIntersectsRect(candidate, CGDisplayBounds(peer.unsignedIntValue))) { free = NO; break; }
            if (free) { distance = d; best = options[i]; }
        }
    }
    if (!NSEqualPoints(best, moving.origin)) self.move(display.unsignedIntValue, best);
}
- (void)place:(NSInteger)dx vertical:(NSInteger)dy {
    NSRect extent = [self extentExcept:self.selected], rect = CGDisplayBounds(self.selected.unsignedIntValue);
    [self drop:self.selected at:NSMakePoint(NSMidX(extent) - NSWidth(rect) / 2 + dx * (NSWidth(extent) + NSWidth(rect)) / 2,
                                           NSMidY(extent) - NSHeight(rect) / 2 + dy * (NSHeight(extent) + NSHeight(rect)) / 2)];
}
- (void)mouseDown:(NSEvent *)event {
    self.start = [self convertPoint:event.locationInWindow fromView:nil];
    for (NSNumber *display in self.displays)
        if (NSPointInRect(self.start, [self box:display])) { self.dragging = display; break; }
}
- (void)rightMouseDown:(NSEvent *)event {
    [self mouseDown:event];
    if (self.dragging) self.pick(self.dragging.unsignedIntValue, YES);
    self.dragging = nil;
}
- (void)mouseDragged:(NSEvent *)event {
    if (!self.dragging) return;
    NSPoint now = [self convertPoint:event.locationInWindow fromView:nil];
    self.delta = NSMakePoint(now.x - self.start.x, now.y - self.start.y);
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    NSNumber *display = self.dragging;
    if (!display) return;
    NSPoint origin = CGDisplayBounds(display.unsignedIntValue).origin;
    if (hypot(self.delta.x, self.delta.y) > 3)
        [self drop:display at:NSMakePoint(origin.x + self.delta.x / self.ratio, origin.y + self.delta.y / self.ratio)];
    else self.pick(display.unsignedIntValue, NO);
    self.dragging = nil;
    self.delta = NSZeroPoint;
    self.needsDisplay = YES;
}
@end

@interface MonitorControls : NSObject
@property(nonatomic, weak) Panel *panel;
@property(nonatomic) CGDirectDisplayID display;
@property(nonatomic) BOOL pro;
@property(nonatomic) NSArray *modes;
@property(nonatomic) id current;
@property(nonatomic) NSString *refresh;
@property(nonatomic) NSArray<NSString *> *rates;
@property(nonatomic, weak) NSSlider *slider;
@property(nonatomic) NSNumber *pending;
@property(nonatomic) BOOL writing, polling;
@property(nonatomic) NSTimer *timer;
@end

@implementation MonitorControls
- (void)apply:(BOOL (^)(void))change {
    Panel *p = self.panel;
    [self.timer invalidate];
    [p reset:DisplayName(self.display) subtitle:@"Applying display settings…" icon:@"󰍹"];
    [p present];
    [p background:^id{ return @(change()); } then:^(NSNumber *success) {
        if (success.boolValue) [self load];
        else {
            [p reset:DisplayName(self.display) subtitle:@"The display did not accept that setting." icon:@"󰍹"];
            [self back];
        }
    }];
}
- (void)setFeature:(NSString *)argument {
    CGDirectDisplayID display = self.display;
    [self apply:^BOOL{ return BetterDisplay(display, @"set", argument) != nil; }];
}
- (void)changeBrightness:(double)value {
    self.pending = @(round(MAX(1, MIN(100, value))));
    self.slider.doubleValue = self.pending.doubleValue;
    if (self.writing) return;
    self.writing = YES;
    CGDirectDisplayID display = self.display;
    NSNumber *next = self.pending;
    [self.panel background:^id{ return @(SetBrightness(display, next.doubleValue)); } then:^(NSNumber *ok) {
        self.writing = NO;
        if (![next isEqual:self.pending]) [self changeBrightness:self.pending.doubleValue];
        else if (!ok.boolValue) [self.panel notice:@"BetterDisplay could not set brightness."];
    }];
}
- (void)back {
    [self.panel row:@"Back" detail:@"Display" action:^{ [self load]; }];
    [self.panel present];
}
- (void)rotation:(CGDirectDisplayID)display {
    if (!self.pro) { [self.panel notice:@"Rotation requires BetterDisplay Pro."]; return; }
    self.display = display;
    [self.timer invalidate];
    [self.panel reset:@"Rotation" subtitle:DisplayName(display) icon:@"󰍹"];
    for (int i = 0; i < 360; i += 90) {
        NSString *label = [NSString stringWithFormat:@"%d°", i];
        [self.panel row:label detail:CGDisplayRotation(display) == i ? @"Current" : @"" action:^{
            [self setFeature:[NSString stringWithFormat:@"-rotation=%d", i]];
        }];
    }
    [self back];
}
- (void)choose:(NSString *)title {
    Panel *p = self.panel;
    CGDirectDisplayID display = self.display;
    CGDisplayModeRef current = (__bridge CGDisplayModeRef)self.current;
    [self.timer invalidate];
    [p reset:title subtitle:DisplayName(display) icon:@"󰍹"];
    BOOL rates = [title isEqual:@"Refresh rate"], scales = [title isEqual:@"Scale"];
    if (rates && self.rates.count) {
        for (NSString *rate in self.rates)
            [p row:rate detail:[self.refresh isEqual:rate] ? @"Current" : @"" action:^{
                [self setFeature:[@"-refreshRate=" stringByAppendingString:rate]];
            }];
        [self back];
        return;
    }
    // Several timing variants can represent a single logical size. Prefer the
    // existing timing and pixel density; never silently drop HiDPI for a duplicate.
    NSMutableDictionary *choices = [NSMutableDictionary dictionary];
    NSMutableDictionary *scores = [NSMutableDictionary dictionary];
    for (id object in self.modes) {
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)object;
        if (!CGDisplayModeIsUsableForDesktopGUI(mode)) continue;
        BOOL sameSize = [Resolution(mode) isEqual:Resolution(current)];
        BOOL sameScale = [Scale(mode) isEqual:Scale(current)];
        BOOL sameRate = [Rate(mode) isEqual:Rate(current)];
        if (rates && !(sameSize && sameScale)) continue;
        if (scales && !sameSize && CGDisplayModeGetPixelWidth(mode) == CGDisplayModeGetWidth(mode)) continue;
        if (scales && !sameSize && fabs((double)CGDisplayModeGetWidth(mode) / CGDisplayModeGetHeight(mode) -
                                        (double)CGDisplayModeGetWidth(current) / CGDisplayModeGetHeight(current)) > 0.04) continue;
        NSString *key = rates ? Rate(mode) : scales ? [NSString stringWithFormat:@"%@ · %@", Scale(mode), Resolution(mode)] : Resolution(mode);
        NSInteger score = (CGDisplayModeGetIODisplayModeID(mode) == CGDisplayModeGetIODisplayModeID(current)) * 8 +
                          sameScale * 4 + sameRate * 2 + (CGDisplayModeGetRefreshRate(mode) >= 59.5);
        if (!choices[key] || score > [scores[key] integerValue]) { choices[key] = object; scores[key] = @(score); }
    }
    NSArray *keys = [choices.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSString *key in keys) {
        id object = choices[key];
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)object;
        BOOL selected = CGDisplayModeGetIODisplayModeID(mode) == CGDisplayModeGetIODisplayModeID(current);
        [p row:key detail:selected ? @"Current" : rates ? @"" : scales ? Rate(mode) : Scale(mode) action:^{
            [self apply:^BOOL{
                return Configure(^CGError(CGDisplayConfigRef c) {
                    return CGConfigureDisplayWithDisplayMode(c, display, (__bridge CGDisplayModeRef)object, NULL);
                });
            }];
        }];
    }
    [self back];
}
- (DisplayMap *)layout:(NSArray<NSNumber *> *)displays {
    Panel *p = self.panel;
    [p section:@"Layout"];
    BOOL mirrored = NO;
    CGDirectDisplayID master = CGMainDisplayID();
    for (NSNumber *number in displays) {
        CGDirectDisplayID display = number.unsignedIntValue;
        if (CGDisplayIsBuiltin(display)) master = display;
        if (CGDisplayIsInMirrorSet(display)) mirrored = YES;
    }
    [p row:mirrored ? @"Extend displays" : @"Mirror displays" detail:mirrored ? @"Mirroring" : DisplayName(master) action:^{
        [self apply:^BOOL{
            return Configure(^CGError(CGDisplayConfigRef c) {
                for (NSNumber *number in displays) {
                    CGDirectDisplayID display = number.unsignedIntValue;
                    if (mirrored ? !CGDisplayMirrorsDisplay(display) : display == master) continue;
                    CGError err = CGConfigureDisplayMirrorOfDisplay(c, display, mirrored ? kCGNullDirectDisplay : master);
                    if (err) return err;
                }
                return kCGErrorSuccess;
            });
        }];
    }];
    if (mirrored) return nil;
    DisplayMap *map = [DisplayMap new];
    map.panel = p;
    map.displays = displays;
    map.selected = @(self.display);
    map.pick = ^(CGDirectDisplayID display, BOOL rotate) {
        if (rotate) [self rotation:display];
        else { self.display = display; [self load]; }
    };
    map.move = ^(CGDirectDisplayID display, NSPoint origin) {
        [self apply:^BOOL{
            return Configure(^CGError(CGDisplayConfigRef c) {
                CGPoint offset = display == CGMainDisplayID() ? origin : CGPointZero;
                for (NSNumber *number in displays) {
                    CGDirectDisplayID peer = number.unsignedIntValue;
                    NSPoint pos = peer == display ? origin : CGDisplayBounds(peer).origin;
                    CGError err = CGConfigureDisplayOrigin(c, peer, pos.x - offset.x, pos.y - offset.y);
                    if (err) return err;
                }
                return kCGErrorSuccess;
            });
        }];
    };
    [p add:map height:112];
    [p text:self.pro ? @"Drag to arrange. Right-click to rotate." : @"Drag to arrange, or use Ctrl + arrow keys."];
    return map;
}
- (void)watch:(NSArray<NSNumber *> *)displays {
    __weak MonitorControls *weak = self;
    CGDirectDisplayID display = self.display;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(NSTimer *timer) {
        MonitorControls *controls = weak;
        if (!controls) { [timer invalidate]; return; }
        if (controls.polling || controls.writing || NSEvent.pressedMouseButtons) return;
        NSArray *connected = Displays();
        CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
        BOOL changed = !mode || ![displays isEqual:connected] ||
            CGDisplayModeGetIODisplayModeID(mode) != CGDisplayModeGetIODisplayModeID((__bridge CGDisplayModeRef)controls.current);
        if (mode) CGDisplayModeRelease(mode);
        if (changed) {
            if (![connected containsObject:@(display)]) controls.display = CGMainDisplayID();
            [controls load];
        } else if (controls.slider) {
            controls.polling = YES;
            NSNumber *pending = controls.pending;
            [controls.panel background:^id{ return Brightness(display); } then:^(NSNumber *value) {
                controls.polling = NO;
                if (value && !controls.writing && pending == controls.pending && !NSEvent.pressedMouseButtons)
                    controls.slider.doubleValue = value.doubleValue;
            }];
        }
    }];
}
- (void)render:(NSDictionary *)settings {
    Panel *p = self.panel;
    CGDirectDisplayID display = self.display;
    self.current = CFBridgingRelease(CGDisplayCopyDisplayMode(display));
    CGDisplayModeRef current = (__bridge CGDisplayModeRef)self.current;
    if (!current) { [p notice:@"This display is no longer available."]; return; }
    self.pro = [settings[@"proAvailable"] isEqual:@"on"];
    self.refresh = settings[@"refreshRate"];
    self.rates = [settings[@"refreshRateList"] componentsSeparatedByString:@"\n"];
    self.modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(display, (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes:@YES}));
    [p reset:DisplayName(display) subtitle:Specs(display, current, self.refresh) icon:CGDisplayIsBuiltin(display) ? @"󰌢" : @"󰍹"];
    NSArray<NSNumber *> *displays = Displays();
    if (displays.count > 1) {
        for (NSNumber *number in displays) {
            CGDirectDisplayID other = number.unsignedIntValue;
            [p row:DisplayName(other) detail:other == display ? @"Selected" : CGDisplayIsMain(other) ? @"Main" : @"" action:^{
                self.display = other; [self load];
            }];
        }
    }
    if (settings[@"brightness"]) {
        self.slider = [p slider:@"Brightness" value:[settings[@"brightness"] doubleValue] change:^(double value) { [self changeBrightness:value]; }];
    } else [p text:@"Brightness unavailable. Check BetterDisplay and its command-line integration."];
    if (settings[@"autoBrightness"])
        [p row:@"Automatic brightness" detail:settings[@"autoBrightness"] action:^{ [self setFeature:[settings[@"autoBrightness"] isEqual:@"on"] ? @"-autoBrightness=off" : @"-autoBrightness=on"]; }];
    [p section:@"Display"];
    [p row:@"Scale" detail:Scale(current) action:^{ [self choose:@"Scale"]; }];
    [p row:@"Resolution" detail:Resolution(current) action:^{ [self choose:@"Resolution"]; }];
    [p row:@"Refresh rate" detail:self.refresh ?: Rate(current) action:^{ [self choose:@"Refresh rate"]; }];
    if (self.pro) [p row:@"Rotation" detail:[NSString stringWithFormat:@"%.0f°", CGDisplayRotation(display)] action:^{ [self rotation:display]; }];
    if (settings[@"hdr"]) [p row:@"HDR" detail:settings[@"hdr"] action:^{ [self setFeature:[settings[@"hdr"] isEqual:@"on"] ? @"-hdr=off" : @"-hdr=on"]; }];
    if (settings[@"proAvailable"] && displays.count > 1 && !CGDisplayIsMain(display) && !CGDisplayIsInMirrorSet(display))
        [p row:@"Make main display" detail:@"" action:^{ [self setFeature:@"-main=on"]; }];
    __weak DisplayMap *map = displays.count > 1 ? [self layout:displays] : nil;
    p.keyHandler = ^BOOL(NSEvent *event) {
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        if ([key isEqual:@"r"]) { [self rotation:display]; return YES; }
        NSInteger dx = ([key isEqual:@"l"] || event.keyCode == 124) - ([key isEqual:@"h"] || event.keyCode == 123);
        NSInteger dy = ([key isEqual:@"j"] || event.keyCode == 125) - ([key isEqual:@"k"] || event.keyCode == 126);
        if ((event.modifierFlags & NSEventModifierFlagControl) && map && (dx || dy)) { [map place:dx vertical:dy]; return YES; }
        return NO;
    };
    [p present];
    if (self.slider) [self.slider.window makeFirstResponder:self.slider];
    [self watch:displays];
}
- (void)load {
    [self.timer invalidate];
    self.polling = NO;
    self.writing = NO;
    self.pending = nil;
    self.slider = nil;
    Panel *p = self.panel;
    CGDirectDisplayID display = self.display;
    [p reset:DisplayName(display) subtitle:@"Reading display settings…" icon:@"󰍹"];
    [p present];
    BOOL running = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"pro.betterdisplay.BetterDisplay"].count > 0;
    if (!running) { [self render:@{}]; return; }
    [p background:^id{
        NSMutableDictionary *values = [NSMutableDictionary dictionary];
        values[@"brightness"] = Brightness(display);
        for (NSString *name in @[@"refreshRate", @"refreshRateList", @"autoBrightness", @"proAvailable"])
            values[name] = BetterDisplay(display, @"get", [@"-" stringByAppendingString:name]);
        if ([values[@"proAvailable"] isEqual:@"on"] && !CGDisplayIsBuiltin(display))
            values[@"hdr"] = BetterDisplay(display, @"get", @"-hdr");
        return values;
    } then:^(NSDictionary *values) { [self render:values]; }];
}
@end

void ShowMonitor(Panel *p) {
    CGDirectDisplayID display = ScreenID(p.screen) ?: CGMainDisplayID();
    if ([p.button isEqual:@"scroll"]) {
        [p reset:@"Brightness" subtitle:DisplayName(display) icon:@"󰃠"];
        [p present];
        NSInteger delta = p.delta;
        [p background:^id{
            NSNumber *level = Brightness(display);
            if (!level) return nil;
            double next = MAX(1, MIN(100, level.doubleValue + delta * 5));
            return SetBrightness(display, next) ? @(next) : nil;
        } then:^(NSNumber *level) {
            if (level) [p osd:@"Brightness" percent:level.doubleValue];
            else [p notice:@"BetterDisplay could not adjust brightness."];
        }];
        return;
    }
    MonitorControls *controls = [MonitorControls new];
    controls.panel = p;
    controls.display = display;
    [controls load];
}
