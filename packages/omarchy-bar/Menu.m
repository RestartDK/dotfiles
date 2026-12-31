#import "Panel.h"
#import <ApplicationServices/ApplicationServices.h>
#import <dlfcn.h>

@interface PowerMenu : NSMenu
@end

@implementation PowerMenu
- (void)add:(NSString *)title symbol:(NSString *)symbol event:(AEEventID)event {
    NSMenuItem *item = [self addItemWithTitle:title action:@selector(choose:) keyEquivalent:@""];
    item.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    item.target = self;
    item.tag = event;
}

- (void)choose:(NSMenuItem *)item {
    if (!item.tag) {
        void *login = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY);
        int (*lock)(void) = login ? dlsym(login, "SACLockScreenImmediate") : NULL;
        if (lock) { lock(); return; }
        if (Run(@[@"osascript",@"-e",@"tell application \"System Events\" to keystroke \"q\" using {control down,command down}"])) return;
        NSBeep();
        return;
    }

    // Ask loginwindow for its normal confirmation dialogs. Never send the
    // immediate shutdown, restart or force-logout events.
    ProcessSerialNumber system = {0, kSystemProcess};
    NSAppleEventDescriptor *target = [NSAppleEventDescriptor descriptorWithDescriptorType:typeProcessSerialNumber
        bytes:&system length:sizeof(system)];
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
        eventID:(AEEventID)item.tag targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    NSError *error = nil;
    [event sendEventWithOptions:NSAppleEventSendNoReply timeout:kAEDefaultTimeout error:&error];
    if (error) [[NSAlert alertWithError:error] runModal];
}
@end

void ShowMenu(Panel *p) {
    [NSApp finishLaunching];
    PowerMenu *menu = [[PowerMenu alloc] initWithTitle:@"Apple"];
    [menu add:@"Sleep" symbol:@"moon" event:kAESleep];
    [menu add:@"Restart…" symbol:@"arrow.clockwise" event:kAEShowRestartDialog];
    [menu add:@"Shut Down…" symbol:@"power" event:kAEShowShutdownDialog];
    [menu addItem:NSMenuItem.separatorItem];
    [menu add:@"Lock Screen" symbol:@"lock" event:0];
    [menu add:@"Log Out…" symbol:@"rectangle.portrait.and.arrow.right" event:kAELogOut];
    NSRect item = p.itemFrame;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMinX(item), NSMinY(item)) inView:nil];
}
