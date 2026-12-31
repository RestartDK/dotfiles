#import "Panel.h"
#import <IOKit/IOKitLib.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/ps/IOPowerSources.h>

static NSString *const powerIcon = @"󰂄";
static NSString *const battery = @"Battery Power";
static NSString *const adapter = @"AC Power";

static NSString *duration(int minutes) {
    if (minutes < 60) return [NSString stringWithFormat:@"%d min", minutes];
    return [NSString stringWithFormat:@"%dh %02dm", minutes / 60, minutes % 60];
}

static id property(io_service_t service, NSString *name) {
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(service, (__bridge CFStringRef)name, NULL, 0));
}

static NSDictionary *batteryInfo(void) {
    id info = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
    if (!info) return nil;
    NSArray *sources = CFBridgingRelease(IOPSCopyPowerSourcesList((__bridge CFTypeRef)info));
    for (id source in sources) {
        NSDictionary *description = (__bridge NSDictionary *)IOPSGetPowerSourceDescription(
            (__bridge CFTypeRef)info, (__bridge CFTypeRef)source);
        if (![description[@kIOPSTypeKey] isEqual:@kIOPSInternalBatteryType] ||
            ![description[@kIOPSIsPresentKey] boolValue] || [description[@kIOPSMaxCapacityKey] intValue] <= 0) continue;
        NSMutableDictionary *d = [description mutableCopy];
        io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
        if (service) {
            NSDictionary *data = property(service, @"BatteryData");
            d[@"design"] = data[@"DesignCapacity"] ?: property(service, @"DesignCapacity") ?: d[@kIOPSDesignCapacityKey];
            d[@"nominal"] = data[@"NominalChargeCapacity"] ?: property(service, @"NominalChargeCapacity") ?: d[@kIOPSNominalCapacityKey];
            d[@"cycles"] = property(service, @"CycleCount");
            d[@"mA"] = property(service, @"Amperage") ?: d[@kIOPSCurrentKey];
            d[@"mV"] = property(service, @"Voltage") ?: d[@kIOPSVoltageKey];
            IOObjectRelease(service);
        }
        NSDictionary *charger = CFBridgingRelease(IOPSCopyExternalPowerAdapterDetails());
        d[@"watts"] = charger[@kIOPSPowerAdapterWattsKey];
        return d;
    }
    return nil;
}

// The status script samples once a minute. Don't count a sleep or shutdown
// gap as time on AC. Interpolate only the level, and dim unmeasured hours.
typedef struct {
    double level;
    int plugged;
    BOOL measured;
} Hour;

static void refreshPower(Panel *p);
@interface BatteryHistory : NSView <NSViewToolTipOwner> {
    Hour _hours[24];
    NSString *_labels[24];
    NSColor *_ink, *_accent;
    CFRunLoopSourceRef _source;
}
@property(weak) Panel *panel;
@property int used;
@property int plugged;
@end

static void powerChanged(void *context) {
    BatteryHistory *chart = (__bridge BatteryHistory *)context;
    if (chart.window && !chart.panel.yielding) refreshPower(chart.panel);
}
@implementation BatteryHistory
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (_source) {
        CFRunLoopSourceInvalidate(_source);
        CFRelease(_source);
        _source = NULL;
    }
    if (self.window) {
        _source = IOPSNotificationCreateRunLoopSource(powerChanged, (__bridge void *)self);
        if (_source) CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    }
}
- (instancetype)initWithPanel:(Panel *)p level:(int)level {
    self = [super initWithFrame:NSMakeRect(0, 0, p.width - 32, 68)];
    if (!self) return nil;
    _panel = p;
    _ink = p.ink;
    _accent = p.accent;
    NSDate *now = NSDate.date;
    NSDate *hour;
    [NSCalendar.currentCalendar rangeOfUnit:NSCalendarUnitHour startDate:&hour interval:NULL forDate:now];
    long start = (long)hour.timeIntervalSince1970 - 23 * 3600;
    long end = (long)now.timeIntervalSince1970;
    NSString *path = [@"~/Library/Caches/omarchy-bar/power.tsv" stringByExpandingTildeInPath];
    FILE *samples = fopen(path.fileSystemRepresentation, "r");
    long previous = 0;
    int last = -1, ac = 0;
    if (samples) {
        char line[128];
        while (fgets(line, sizeof(line), samples)) {
            long time;
            int charge, plugged;
            if (sscanf(line, "%ld %d %d", &time, &charge, &plugged) != 3 || charge < 0 || charge > 100 ||
                time < start || time > end || time < previous) continue;
            int i = (int)((time - start) / 3600);
            _hours[i].measured = YES;
            _hours[i].level = charge;
            _used += MAX(0, last - charge);
            if (ac && time - previous <= 150) {
                int seconds = (int)(time - previous);
                int here = MIN(seconds, (int)((time - start) % 3600));
                _hours[i].plugged += here;
                if (i > 0) _hours[i - 1].plugged += seconds - here;
                _plugged += seconds;
            }
            previous = time;
            last = charge;
            ac = plugged;
        }
        fclose(samples);
    }
    _hours[23].level = level;
    _hours[23].measured = YES;
    _used += MAX(0, last - level);
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.dateFormat = @"HH:mm";
    int prior = -1;
    CGFloat step = self.bounds.size.width / 24;
    for (int i = 0; i < 24; i++) {
        _labels[i] = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:start + i * 3600]];
        [self addToolTipRect:NSMakeRect(i * step, 17, step, 51) owner:self userData:(void *)(intptr_t)i];
        if (!_hours[i].measured) {
            _hours[i].level = -1;
            continue;
        }
        if (prior >= 0) {
            for (int j = prior + 1; j < i; j++) {
                _hours[j].level = _hours[prior].level + (_hours[i].level - _hours[prior].level) * (j - prior) / (i - prior);
            }
        }
        prior = i;
    }
    return self;
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    NSInteger i = (intptr_t)data;
    Hour h = _hours[i];
    if (h.level < 0) return [_labels[i] stringByAppendingString:@" · No samples"];
    if (!h.measured) return [NSString stringWithFormat:@"%@ · ~%.0f%% (estimated)", _labels[i], h.level];
    NSString *change = i && _hours[i - 1].level >= 0 ? [NSString stringWithFormat:@" (%+.0f%%)", h.level - _hours[i - 1].level] : @"";
    return [NSString stringWithFormat:@"%@ · %.0f%%%@ · %@ on AC", _labels[i], h.level, change, duration((h.plugged + 30) / 60)];
}

- (void)drawRect:(NSRect)dirtyRect {
    CGFloat step = self.bounds.size.width / 24;
    NSDictionary *attrs = @{NSFontAttributeName:Mono(10), NSForegroundColorAttributeName:_ink};
    for (int i = 0; i < 24; i++) {
        Hour h = _hours[i];
        CGFloat x = round(i * step), width = round((i + 1) * step) - x - 2;
        [[_ink colorWithAlphaComponent:0.14] setFill];
        NSRectFill(NSMakeRect(x, 17, width, 3));
        [_accent setFill];
        NSRectFill(NSMakeRect(x, 17, width * h.plugged / 3600, 3));
        if (h.level >= 0) {
            [[_ink colorWithAlphaComponent:h.measured ? 0.9 : 0.3] setFill];
            NSRectFill(NSMakeRect(x, 23, width, MAX(1, round(0.44 * h.level))));
        }
        if (i % 6 == 0) [_labels[i] drawAtPoint:NSMakePoint(x, 0) withAttributes:attrs];
        if (i == 23) [@"Now" drawAtPoint:NSMakePoint(self.bounds.size.width - 20, 0) withAttributes:attrs];
    }
}
@end

static NSDictionary *profiles(void) {
    NSString *output = Run(@[@"/usr/bin/pmset", @"-g", @"custom"]);
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSMutableDictionary *source = nil;
    for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
        if ([line hasSuffix:@":"]) {
            source = [NSMutableDictionary dictionary];
            result[[line substringToIndex:line.length - 1]] = source;
        } else {
            NSScanner *scanner = [NSScanner scannerWithString:line];
            NSString *key;
            int value;
            if ([scanner scanUpToCharactersFromSet:NSCharacterSet.whitespaceCharacterSet intoString:&key] &&
                [scanner scanInt:&value]) source[key] = @(value);
        }
    }
    return result;
}

static void configure(Panel *p, NSString *source, NSString *key, int value, NSString *change) {
    [p reset:@"Change power settings?" subtitle:source icon:powerIcon];
    [p text:change];
    [p text:@"This changes the system setting for all users. macOS will ask for administrator approval."];
    [p buttons:@[@"Cancel", @"Continue"] actions:@[^{ ShowPower(p); }, ^{
        [p reset:@"Power" subtitle:@"Waiting for approval…" icon:powerIcon];
        p.yielding = YES;
        [p present];
        [p background:^id{
            // Source, key and value come only from the fixed choices below.
            NSString *script = [NSString stringWithFormat:@"do shell script \"/usr/bin/pmset %@ %@ %d\" with administrator privileges",
                                [source isEqual:battery] ? @"-b" : @"-c", key, value];
            NSTask *task = [NSTask new];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
            task.arguments = @[@"-e", script];
            task.standardError = task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
            if (![task launchAndReturnError:nil]) return @NO;
            [task waitUntilExit];
            return @(task.terminationStatus == 0 && [profiles()[source][key] isEqual:@(value)]);
        } then:^(NSNumber *changed) {
            p.yielding = NO;
            if (changed.boolValue) ShowPower(p);
            else {
                [p reset:@"Power" subtitle:source icon:powerIcon];
                [p text:@"The change was cancelled or macOS couldn't apply it."];
                [p row:@"Back to power" detail:nil action:^{ ShowPower(p); }];
                [p present];
            }
        }];
    }]];
    [p present];
}

static void options(Panel *p, NSString *source, NSDictionary *settings) {
    [p reset:@"Power options" subtitle:source icon:powerIcon];
    [p row:@"Back to power" detail:nil action:^{ ShowPower(p); }];
    if (settings[@"displaysleep"]) {
        [p section:@"Turn display off when idle"];
        for (NSNumber *n in @[@2, @5, @10, @15, @30, @60, @0]) {
            NSString *label = n.intValue ? duration(n.intValue) : @"Never";
            BOOL active = [settings[@"displaysleep"] isEqual:n];
            [p row:label detail:active ? @"Selected" : nil action:active ? (Action)nil : ^{
                configure(p, source, @"displaysleep", n.intValue, [@"Display sleep: " stringByAppendingString:label]);
            }];
        }
    }
    for (NSArray *toggle in @[@[@"lessbright", @"Dim display on battery"], @[@"powernap", @"Power Nap"], @[@"womp", @"Wake for network access"]]) {
        NSString *key = toggle[0], *title = toggle[1];
        if (!settings[key]) continue;
        BOOL enabled = [settings[key] boolValue];
        [p row:title detail:enabled ? @"On" : @"Off" action:^{
            configure(p, source, key, !enabled, [title stringByAppendingString:enabled ? @": Off" : @": On"]);
        }];
    }
    [p present];
}

static void showProfile(Panel *p, NSString *source, NSDictionary *settings) {
    NSString *key = settings[@"powermode"] ? @"powermode" : @"lowpowermode";
    if (settings[key]) {
        [p section:[source isEqual:battery] ? @"Energy mode · Battery" : @"Energy mode · Power adapter"];
        NSMutableArray *names = [NSMutableArray array];
        NSMutableArray *actions = [NSMutableArray array];
        for (NSNumber *mode in settings[@"powermode"] ? @[@1, @0, @2] : @[@1, @0]) {
            NSString *name = @[@"Automatic", @"Low Power", @"High Power"][mode.intValue];
            BOOL active = [settings[key] isEqual:mode];
            [names addObject:active ? [@"✓ " stringByAppendingString:name] : name];
            [actions addObject:^{
                if (!active) configure(p, source, key, mode.intValue, [@"Energy mode: " stringByAppendingString:name]);
            }];
        }
        [p buttons:names actions:actions];
    }
    if (settings[@"displaysleep"] || settings[@"powernap"] || settings[@"lessbright"] || settings[@"womp"]) {
        [p row:[source isEqual:battery] ? @"Battery options" : @"Power adapter options" detail:@"›" action:^{ options(p, source, settings); }];
    }
}

static void powerPage(Panel *p, NSDictionary *d, NSDictionary *settings) {
    int percent = (int)round(100.0 * [d[@kIOPSCurrentCapacityKey] intValue] / [d[@kIOPSMaxCapacityKey] intValue]);
    BOOL ac = [d[@kIOPSPowerSourceStateKey] isEqual:adapter];
    BOOL charging = [d[@kIOPSIsChargingKey] boolValue];
    BOOL full = ac && (percent == 100 || (percent >= 99 && [d[@kIOPSIsChargedKey] boolValue]));
    NSString *state = !ac ? @"On battery" : full ? @"Fully charged" : charging ? @"Charging" : @"Connected · Not charging";
    [p reset:[NSString stringWithFormat:@"Battery · %d%%", percent] subtitle:state icon:powerIcon];
    NSProgressIndicator *meter = [NSProgressIndicator new];
    meter.indeterminate = NO;
    meter.doubleValue = percent;
    meter.controlSize = NSControlSizeSmall;
    [p add:meter height:12];
    if (!full && (!ac || charging)) {
        int minutes = [d[ac ? @kIOPSTimeToFullChargeKey : @kIOPSTimeToEmptyKey] intValue];
        [p row:ac ? @"Time to full" : @"Time remaining" detail:minutes > 0 && minutes < 65535 ? duration(minutes) : @"Estimating…" action:nil];
    }
    int current = [d[@"mA"] intValue];
    if (current && d[@"mV"]) {
        double watts = fabs((double)current) * [d[@"mV"] doubleValue] / 1e6;
        [p row:current > 0 ? @"Charging" : @"Discharging" detail:[NSString stringWithFormat:@"%.1f W", watts] action:nil];
    }
    if (ac && [d[@"watts"] intValue] > 0) [p row:@"Power adapter" detail:[NSString stringWithFormat:@"%@ W", d[@"watts"]] action:nil];
    int nominal = [d[@"nominal"] intValue], design = [d[@"design"] intValue];
    NSString *health = d[@kIOPSBatteryHealthKey];
    if (nominal > 0 && design > 0) {
        NSString *capacity = [NSString stringWithFormat:@"%.0f%%", MIN(100.0, nominal * 100.0 / design)];
        health = health ? [NSString stringWithFormat:@"%@ · %@", health, capacity] : capacity;
        [p row:@"Capacity" detail:[NSString stringWithFormat:@"%d / %d mAh", nominal, design] action:nil];
    }
    if (health) [p row:@"Battery health" detail:health action:nil];
    if (d[@"cycles"]) [p row:@"Charge cycles" detail:[d[@"cycles"] stringValue] action:nil];
    [p section:@"Battery level · Last 24 hours"];
    BatteryHistory *chart = [[BatteryHistory alloc] initWithPanel:p level:percent];
    [p add:chart height:68];
    [p text:[NSString stringWithFormat:@"%d%% used · %@ on AC", chart.used, duration((chart.plugged + 30) / 60)]];
    showProfile(p, ac ? adapter : battery, settings[ac ? adapter : battery]);
    showProfile(p, ac ? battery : adapter, settings[ac ? battery : adapter]);
    [p buttons:@[@"Refresh", @"Battery settings"] actions:@[^{ ShowPower(p); }, ^{
        Open(@"x-apple.systempreferences:com.apple.Battery-Settings.extension");
        [p close];
    }]];
    [p present];
}

void ShowPower(Panel *p) {
    [p reset:@"Power" subtitle:@"Reading battery…" icon:powerIcon];
    [p present];
    refreshPower(p);
}

static void refreshPower(Panel *p) {
    [p background:^id{
        NSDictionary *d = batteryInfo();
        return d ? @[d, profiles()] : nil;
    } then:^(NSArray *result) {
        if (result) powerPage(p, result[0], result[1]);
        else {
            [p reset:@"Power" subtitle:@"No internal battery detected" icon:powerIcon];
            [p row:@"Refresh" detail:nil action:^{ ShowPower(p); }];
            [p present];
        }
    }];
}
