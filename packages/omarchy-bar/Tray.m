#import "Panel.h"
#import <ApplicationServices/ApplicationServices.h>

// Uncover the real menu bar. macOS owns the status icons and their menus;
// no Accessibility permission is needed for ordinary clicks.
static void RevealStatusMenus(Panel *p) {
    NSRect strip = p.itemFrame;
    strip.origin.x = NSMinX(p.screen.frame);
    strip.size.width = NSWidth(p.screen.frame);
    if (!Run(@[@"sketchybar",@"--bar",@"hidden=on"])) return;
    @try {
        // Keep the strip available while the pointer traverses it. A native
        // dropdown continues tracking independently after the pointer leaves.
        while (NSPointInRect(NSEvent.mouseLocation, strip)) {
            @autoreleasepool { [NSThread sleepForTimeInterval:0.1]; }
        }
    } @finally {
        Run(@[@"sketchybar",@"--bar",@"hidden=off"]);
    }
}

static id Attribute(AXUIElementRef element, CFStringRef attribute) {
    CFTypeRef value = NULL;
    if (element) AXUIElementCopyAttributeValue(element, attribute, &value);
    return CFBridgingRelease(value);
}

// A status item belongs to the application, not the foreground app's menu.
static NSArray *StatusItems(void) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (!app.bundleIdentifier || app.terminated || app.activationPolicy == NSApplicationActivationPolicyProhibited) continue;
        AXUIElementRef target = AXUIElementCreateApplication(app.processIdentifier);
        AXUIElementSetMessagingTimeout(target, .15);
        id extras = Attribute(target, kAXExtrasMenuBarAttribute);
        CFRelease(target);
        NSArray *children = Attribute((__bridge AXUIElementRef)extras,kAXChildrenAttribute);
        NSUInteger index = 0;
        for (id child in children) {
            NSString *key = [NSString stringWithFormat:@"%@:%lu",app.bundleIdentifier,(unsigned long)index++];
            NSString *description = Attribute((__bridge AXUIElementRef)child,kAXDescriptionAttribute);
            [result addObject:@{ @"key":key, @"name":app.localizedName ?: app.bundleIdentifier,
                                 @"title":description ?: @"", @"element":child }];
        }
    }
    return result;
}

static void Press(Panel *p, NSDictionary *item) {
    AXUIElementRef element = (__bridge AXUIElementRef)item[@"element"];
    if (AXUIElementPerformAction(element,kAXPressAction) == kAXErrorSuccess ||
        AXUIElementPerformAction(element,kAXShowMenuAction) == kAXErrorSuccess) [p close];
    else [p notice:@"The application didn't open its status menu."];
}

// Render saved pins without asking apps for Accessibility data at login.
static NSArray *Pins(NSDictionary *visibility) {
    return [[visibility allKeysForObject:@"Pinned"] sortedArrayUsingSelector:@selector(compare:)];
}

static void SyncPins(NSDictionary *visibility) {
    NSMutableArray *args = [@[@"sketchybar", @"--remove", @"/^pinned\\..*/"] mutableCopy];
    NSUInteger index = 0;
    for (NSString *key in Pins(visibility)) {
        NSString *item = [NSString stringWithFormat:@"pinned.%lu",(unsigned long)index++];
        NSString *bundle = [key componentsSeparatedByString:@":"].firstObject;
        [args addObjectsFromArray:@[@"--add",@"item",item,@"right",@"--move",item,@"after",@"tray",
            @"--set",item,@"width=24",@"background.drawing=on",@"background.color=0x00000000",
            [@"background.image=app." stringByAppendingString:bundle],@"background.image.scale=0.5",
            @"click_script=bash \"$CONFIG_DIR/action.sh\""]];
    }
    Run(args);
}

static void List(Panel *p, NSArray *items, BOOL manage) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *visibility = [defaults dictionaryForKey:@"TrayVisibility"] ?: @{};
    [p reset:@"System tray" subtitle:manage ? @"Select to pin, hide or restore" : @"Menu bar items" icon:@""];
    for (NSString *group in @[@"Pinned", @"Drawer", @"Hidden"]) {
        if ([group isEqual:@"Hidden"] && !manage) continue;
        BOOL first = YES;
        for (NSDictionary *item in items) {
            NSString *key = item[@"key"];
            if (![(visibility[key] ?: @"Drawer") isEqual:group]) continue;
            if (first) { [p section:group]; first = NO; }
            [p row:item[@"name"] detail:item[@"title"] action:^{
                if (!manage) { Press(p,item); return; }
                [p reset:item[@"name"] subtitle:item[@"title"] icon:@"󰍜"];
                for (NSString *mode in @[@"Pinned",@"Drawer",@"Hidden"]) {
                    [p row:mode detail:[mode isEqual:group] ? @"✓" : @"" action:^{
                        NSMutableDictionary *next = visibility.mutableCopy;
                        next[key] = mode;
                        [defaults setObject:next forKey:@"TrayVisibility"];
                        SyncPins(next);
                        List(p,items,YES);
                    }];
                }
                [p row:@"‹  Back" detail:nil action:^{ List(p,items,YES); }];
                [p present];
            }];
        }
    }
    if (!items.count) [p text:@"No menu bar items available."];
    [p row:manage ? @"‹  Show menus" : @"Manage items" detail:nil action:^{ List(p,items,!manage); }];
    [p present];
}

void ShowTray(Panel *p) {
    NSDictionary *visibility = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"TrayVisibility"] ?: @{};
    if ([p.button isEqual:@"sync"]) {
        if (visibility.count) SyncPins(visibility);
        return;
    }
    if ([p.name isEqual:@"tray"] && [p.button isEqual:@"left"]) {
        RevealStatusMenus(p);
        return;
    }
    p.width = 300;
    [p reset:@"System tray" subtitle:@"Menu bar items" icon:@""];
    if (!AXIsProcessTrusted()) {
        [p text:@"Allow Accessibility to open other apps’ menu bar items from this drawer."];
        [p row:@"Allow Accessibility" detail:@"System Settings" action:^{
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
            Open(@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility");
            [p close];
        }];
        [p present];
        return;
    }
    [p text:@"Reading menu bar items…"];
    [p present];
    [p background:^id{ return StatusItems(); } then:^(id items) {
        if ([p.name hasPrefix:@"pinned."] && [p.button isEqual:@"left"]) {
            NSUInteger index = [p.name componentsSeparatedByString:@"."].lastObject.integerValue;
            NSArray *keys = Pins(visibility);
            for (NSDictionary *item in items) {
                if (index < keys.count && [item[@"key"] isEqual:keys[index]]) {
                    Press(p,item);
                    return;
                }
            }
            [p notice:@"This status item isn't running."];
            return;
        }
        List(p,items,[p.button isEqual:@"right"]);
    }];
}
