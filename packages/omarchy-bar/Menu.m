#import "Panel.h"

static NSArray<NSURL *> *Applications(void) {
    static NSMutableArray *apps;
    if (apps) return apps;
    apps = [NSMutableArray array];
    for (NSString *dir in @[@"/Applications", @"/System/Applications", @"/System/Applications/Utilities", @"~/Applications"]) {
        NSURL *url = [NSURL fileURLWithPath:dir.stringByExpandingTildeInPath];
        for (NSURL *app in [NSFileManager.defaultManager contentsOfDirectoryAtURL:url includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil]) {
            if ([app.pathExtension isEqual:@"app"]) [apps addObject:app];
        }
    }
    [apps sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
    }];
    return apps;
}

static void Launch(Panel *p, NSArray *command) {
    if (Run(command)) [p close];
    else [p notice:@"Couldn't run that action. Check macOS permissions."];
}

static void Menu(Panel *p, NSString *page, NSString *query) {
    p.width = 380;
    __weak Panel *weakPanel = p;
    [p reset:query.length ? [@"Search: " stringByAppendingString:query] : page
       subtitle:@"Type to filter   ↑ ↓ select   ↵ open" icon:@""];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    NSMutableArray<Action> *actions = [NSMutableArray array];
    void (^add)(NSString *,NSString *,Action) = ^(NSString *group, NSString *name, Action action) {
        if (query.length && ![name localizedCaseInsensitiveContainsString:query]) return;
        if (![group isEqual:page] && !([page isEqual:@"Go"] && query.length)) return;
        [titles addObject:name];
        [actions addObject:action];
    };
    NSArray *categories = @[@"Apps", @"Appearance", @"Trigger", @"Setup", @"Install", @"Remove", @"Update", @"Learn", @"System"];
    NSArray *icons = @[@"󰀻", @"󰏘", @"󱓞", @"", @"󰉉", @"󰭌", @"", @"󰧑", @""];
    [categories enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, BOOL *stop) {
        add(@"Go",[NSString stringWithFormat:@"%@  %@",icons[i],title],^{ Menu(p,title,@""); });
    }];
    if ([page isEqual:@"Apps"] || query.length) {
        for (NSURL *url in Applications()) {
            add(@"Apps",url.lastPathComponent.stringByDeletingPathExtension,^{
                [NSWorkspace.sharedWorkspace openURL:url];
                [p close];
            });
        }
    }
    add(@"Appearance", @"Toggle light / dark", ^{ Launch(p,@[@"osascript",@"-e",@"tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"]); });
    add(@"Appearance", @"Wallpaper", ^{ Open(@"x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"); [p close]; });
    add(@"Appearance", @"Cycle clock format", ^{ Launch(p,@[@"sketchybar",@"--trigger",@"cycle_clock"]); });
    add(@"Appearance", @"Toggle battery percentage", ^{ Launch(p,@[@"sketchybar",@"--trigger",@"toggle_percent"]); });
    add(@"Appearance", @"Reload menu bar", ^{ Launch(p,@[@"sketchybar",@"--reload"]); });
    add(@"Trigger", @"Screenshot and recording", ^{ Launch(p,@[@"open",@"-a",@"Screenshot"]); });
    add(@"Trigger", @"Terminal", ^{ Launch(p,@[@"open",@"-a",@"Ghostty"]); });
    add(@"Trigger", @"Search with Raycast", ^{ Launch(p,@[@"open",@"-a",@"Raycast"]); });
    add(@"Trigger", @"Toggle tiling axis", ^{ Launch(p,@[@"spaceman",@"ctl",@"layout"]); });
    add(@"Trigger", @"Retile windows", ^{ Launch(p,@[@"spaceman",@"ctl",@"retile"]); });
    add(@"Setup", @"Audio", ^{ ShowAudio(p); });
    add(@"Setup", @"Displays", ^{ ShowMonitor(p); });
    add(@"Setup", @"Network", ^{ ShowNetwork(p); });
    add(@"Setup", @"Bluetooth", ^{ ShowBluetooth(p); });
    add(@"Setup", @"Spaceman", ^{ Launch(p,@[@"spaceman",@"ctl",@"open-settings"]); });
    add(@"Setup", @"System Settings", ^{ Launch(p,@[@"open",@"-a",@"System Settings"]); });
    add(@"Install", @"App Store", ^{ Launch(p,@[@"open",@"-a",@"App Store"]); });
    add(@"Install", @"Search Nix packages", ^{ Open(@"https://search.nixos.org/packages"); [p close]; });
    add(@"Remove", @"Manage applications", ^{ Launch(p,@[@"open",@"/Applications"]); });
    add(@"Remove", @"Manage storage", ^{ Open(@"x-apple.systempreferences:com.apple.settings.Storage"); [p close]; });
    add(@"Update", @"Software Update", ^{ Open(@"x-apple.systempreferences:com.apple.Software-Update-Settings.extension"); [p close]; });
    add(@"Update", @"Check for Spaceman updates", ^{ Launch(p,@[@"spaceman",@"ctl",@"check-for-updates"]); });
    add(@"Learn", @"Omarchy manual", ^{ Open(@"https://omarchy.org/manual/"); [p close]; });
    add(@"Learn", @"Keyboard shortcuts", ^{ Menu(p,@"Shortcuts",@""); });
    add(@"System", @"About This Mac", ^{ Open(@"x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension"); [p close]; });
    add(@"System", @"Lock screen", ^{ Launch(p,@[@"osascript",@"-e",@"tell application \"System Events\" to keystroke \"q\" using {control down,command down}"]); });
    add(@"System", @"Sleep", ^{ Launch(p,@[@"pmset",@"sleepnow"]); });
    for (NSString *command in @[@"Log out", @"Restart", @"Shut down"]) {
        add(@"System",command,^{
            [p reset:[command stringByAppendingString:@"?"] subtitle:@"Save your work first" icon:@""];
            [p buttons:@[@"Cancel",command] actions:@[^{ Menu(p,@"System",@""); },^{
                Launch(p,@[@"osascript",@"-e",[@"tell application \"System Events\" to " stringByAppendingString:command.lowercaseString]]);
            }]];
            [p present];
        });
    }
    if ([page isEqual:@"Shortcuts"]) {
        [p row:@"Workspace" detail:@"Hyper + B E S T / 1…0" action:nil];
        [p row:@"Move window" detail:@"⌃⌥⌘ + workspace" action:nil];
        [p row:@"Focus" detail:@"Hyper + H J K L" action:nil];
        [p row:@"Float" detail:@"Hyper + Space" action:nil];
        [p row:@"Fullscreen" detail:@"Hyper + F" action:nil];
    } else if (!titles.count) [p text:@"No matches. Delete to clear the filter."];
    [titles enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
        [p row:name detail:([page isEqual:@"Go"] && !query.length) ? @"›" : nil action:actions[i]];
    }];
    if (![page isEqual:@"Go"]) [p row:@"‹  Back" detail:@"←" action:^{ Menu(p,@"Go",@""); }];
    p.keyHandler = ^BOOL(NSEvent *e) {
        Panel *panel = weakPanel;
        if (e.keyCode == 51 && query.length) Menu(panel,page,[query substringToIndex:query.length-1]);
        else if (e.keyCode == 53 && query.length) Menu(panel,page,@"");
        else if ((e.keyCode == 123 || e.keyCode == 51) && ![page isEqual:@"Go"]) Menu(panel,@"Go",@"");
        else if (e.characters.length && !(e.modifierFlags & (NSEventModifierFlagCommand|NSEventModifierFlagControl|NSEventModifierFlagFunction)) &&
                 [e.characters rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound)
            Menu(panel,page,[query stringByAppendingString:e.characters]);
        else return NO;
        return YES;
    };
    [p present];
}

void ShowMenu(Panel *p) {
    if ([p.button isEqual:@"right"]) Launch(p,@[@"open",@"-a",@"Ghostty"]);
    else Menu(p,@"Go",@"");
}
