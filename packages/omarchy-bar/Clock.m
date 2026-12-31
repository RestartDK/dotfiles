#import "Panel.h"

@interface YearRail : NSView
@property(copy) NSString *label;
@property CGFloat progress;
@property(weak) Panel *panel;
@end

@implementation YearRail
- (void)drawRect:(NSRect)dirty {
    NSDictionary *style = @{ NSFontAttributeName: Mono(12), NSForegroundColorAttributeName: _panel.muted };
    [_label drawAtPoint:NSMakePoint(0, 3) withAttributes:style];
    NSString *percent = [NSString stringWithFormat:@"%.0f%%", _progress * 100];
    [percent drawAtPoint:NSMakePoint(NSWidth(self.bounds) - [percent sizeWithAttributes:style].width, 3) withAttributes:style];
    NSRect track = NSInsetRect(self.bounds, 43, 8);
    [[_panel.ink colorWithAlphaComponent:0.12] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:3 yRadius:3] fill];
    track.size.width *= _progress;
    [_panel.accent setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:3 yRadius:3] fill];
}
@end

@interface CalendarPage : NSObject
@property(weak) Panel *panel;
@property NSUserDefaults *settings;
@property NSCalendar *calendar;
@property NSDate *today, *selection;
@property BOOL week, editing;
@property CGFloat wheel;
@property(weak) NSTextField *birth, *expectancy;
- (void)show;
@end

@implementation CalendarPage
// Walk civil dates in UTC. Only the wall clock's date components are local.
- (NSDate *)localDay {
    NSCalendar *local = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    return [_calendar dateFromComponents:[local components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:NSDate.date]];
}

- (void)dayChanged:(NSNotification *)note {
    BOOL follow = [_selection isEqual:_today];
    _today = self.localDay;
    if (follow) _selection = _today;
    if (!_editing) [self show];
}

- (NSString *)format:(NSString *)pattern date:(NSDate *)day {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.calendar = _calendar;
    formatter.timeZone = _calendar.timeZone;
    [formatter setLocalizedDateFormatFromTemplate:pattern];
    return [formatter stringFromDate:day];
}

- (void)step:(NSInteger)amount {
    _selection = [_calendar dateByAddingUnit:_week ? NSCalendarUnitWeekOfYear : NSCalendarUnitMonth value:amount toDate:_selection options:0];
    [self show];
}

- (void)goToday {
    _selection = _today;
    [self show];
}

- (void)toggleStart {
    _calendar.firstWeekday = _calendar.firstWeekday == 2 ? 1 : 2;
    [_settings setInteger:_calendar.firstWeekday forKey:@"calendar.weekStart"];
    [self show];
}

- (void)editLife {
    _editing = YES;
    NSInteger year = [_settings integerForKey:@"calendar.born"];
    Panel *p = _panel;
    Action save = ^{ [self saveLife]; };
    [p reset:@"Life progress" subtitle:@"Clear the birth year to hide this meter" icon:@"󰃭"];
    [p section:@"Birth year"];
    _birth = [p field:@"YYYY" secure:NO submit:^(NSString *value) { [self saveLife]; }];
    if (year) _birth.integerValue = year;
    [p section:@"Life expectancy"];
    _expectancy = [p field:@"Years" secure:NO submit:^(NSString *value) { [self saveLife]; }];
    _expectancy.integerValue = [_settings integerForKey:@"calendar.expectancy"] ?: 90;
    [p buttons:@[@"Cancel", @"Save"] actions:@[^{ [self show]; }, save]];
    p.keyHandler = ^BOOL(NSEvent *event) {
        if (event.keyCode != 53) return NO;
        [self show];
        return YES;
    };
    [p present];
    [_birth selectText:nil];
}

- (void)saveLife {
    NSInteger year = [_calendar component:NSCalendarUnitYear fromDate:_today];
    NSInteger born = _birth.integerValue, years = _expectancy.integerValue;
    NSCharacterSet *invalid = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    if (_birth.stringValue.length && (_birth.stringValue.length != 4 || born > year || born < year - 120 ||
                                      [_birth.stringValue rangeOfCharacterFromSet:invalid].location != NSNotFound)) {
        [_panel notice:@"Enter a birth year within the last 120 years."];
        return;
    }
    if (years < 1 || years > 150 || [_expectancy.stringValue rangeOfCharacterFromSet:invalid].location != NSNotFound) {
        [_panel notice:@"Enter a life expectancy from 1 to 150 years."];
        return;
    }
    [_settings setInteger:born forKey:@"calendar.born"];
    [_settings setInteger:years forKey:@"calendar.expectancy"];
    [self show];
}

- (void)clearLife {
    [_settings removeObjectForKey:@"calendar.born"];
    [self show];
}

- (void)rail:(NSString *)label fraction:(CGFloat)fraction life:(BOOL)life {
    YearRail *rail = [YearRail new];
    rail.label = label;
    rail.panel = _panel;
    rail.progress = MIN(1, fraction);
    rail.toolTip = life ? @"Memento mori. Double-click to hide." : @"Double-click to set life progress.";
    NSClickGestureRecognizer *click = [[NSClickGestureRecognizer alloc] initWithTarget:self action:life ? @selector(clearLife) : @selector(editLife)];
    click.numberOfClicksRequired = 2;
    [rail addGestureRecognizer:click];
    [_panel add:rail height:22];
}

- (void)choose:(NSButton *)cell {
    NSDate *day = [NSDate dateWithTimeIntervalSinceReferenceDate:cell.tag * 86400.0];
    if ([cell.identifier isEqualToString:@"week"]) _week = !_week;
    _selection = day;
    [self show];
}

- (NSButton *)cell:(NSString *)title grid:(NSView *)grid row:(NSInteger)row column:(NSInteger)column color:(NSColor *)color action:(SEL)action {
    NSButton *cell = [NSButton buttonWithTitle:title target:self action:action];
    CGFloat width = (_panel.width - 64) / 7;
    cell.frame = NSMakeRect(column ? 32 + (column - 1) * width : 0, (_week ? 1 : 6) * 32 - row * 32,
                            column ? width - 2 : 27, 30);
    cell.bordered = NO;
    cell.focusRingType = NSFocusRingTypeNone;
    cell.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: Mono(row && column ? 14 : 11), NSForegroundColorAttributeName: color }];
    [grid addSubview:cell];
    return cell;
}

- (void)addGrid {
    Panel *p = _panel;
    NSCalendar *cal = _calendar;
    NSUInteger start = cal.firstWeekday;
    NSInteger rows = _week ? 1 : 6;
    NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    iso.timeZone = cal.timeZone;
    NSView *grid = [NSView new];
    [p add:grid height:(rows + 1) * 32];
    NSButton *heading = [self cell:@"W" grid:grid row:0 column:0 color:p.accent action:@selector(toggleStart)];
    heading.toolTip = [@"Start weeks on " stringByAppendingString:cal.weekdaySymbols[start == 2 ? 0 : 1]];
    NSArray *names = cal.shortStandaloneWeekdaySymbols;
    for (NSInteger i = 0; i < 7; i++) {
        NSString *name = [names[(start - 1 + i) % 7] uppercaseString];
        [self cell:name grid:grid row:0 column:i + 1 color:p.muted action:@selector(toggleStart)];
    }
    NSDate *first = nil;
    [cal rangeOfUnit:_week ? NSCalendarUnitWeekOfYear : NSCalendarUnitMonth startDate:&first interval:NULL forDate:_selection];
    NSInteger leading = ([cal component:NSCalendarUnitWeekday fromDate:first] + 7 - start) % 7;
    NSDate *day = [cal dateByAddingUnit:NSCalendarUnitDay value:-leading toDate:first options:0];
    for (NSInteger row = 1; row <= rows; row++) {
        // ISO week numbers belong to the Thursday of each displayed row.
        NSDate *thursday = [day dateByAddingTimeInterval:((5 + 7 - start) % 7) * 86400];
        NSInteger week = [iso component:NSCalendarUnitWeekOfYear fromDate:thursday];
        NSButton *number = [self cell:@(week).stringValue grid:grid row:row column:0 color:p.muted action:@selector(choose:)];
        number.identifier = @"week";
        number.tag = thursday.timeIntervalSinceReferenceDate / 86400;
        number.toolTip = _week ? @"Show month" : @"Show week";
        for (NSInteger column = 1; column <= 7; column++, day = [day dateByAddingTimeInterval:86400]) {
            BOOL today = [day isEqual:_today], selected = [day isEqual:_selection];
            BOOL current = _week || [cal isDate:day equalToDate:_selection toUnitGranularity:NSCalendarUnitMonth];
            NSColor *color = !current ? [p.muted colorWithAlphaComponent:0.56] : [cal isDateInWeekend:day] ? p.muted : p.ink;
            NSString *title = @([cal component:NSCalendarUnitDay fromDate:day]).stringValue;
            NSButton *button = [self cell:title grid:grid row:row column:column color:today || selected ? p.accent : color action:@selector(choose:)];
            button.tag = day.timeIntervalSinceReferenceDate / 86400;
            if (today || selected) {
                button.wantsLayer = YES;
                button.layer.cornerRadius = 6;
                if (today) {
                    button.layer.borderWidth = 1;
                    button.layer.borderColor = p.accent.CGColor;
                } else button.layer.backgroundColor = [p.accent colorWithAlphaComponent:0.15].CGColor;
            }
        }
    }
}

- (BOOL)key:(NSEvent *)event {
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (event.keyCode == 123 || [key isEqual:@"["]) [self step:-1];
    else if (event.keyCode == 124 || [key isEqual:@"]"]) [self step:1];
    else if (event.keyCode == 125 || event.keyCode == 126 || [key isEqual:@"{"] || [key isEqual:@"}"]) {
        BOOL previous = event.keyCode == 126 || [key isEqual:@"{"];
        _selection = [_calendar dateByAddingUnit:NSCalendarUnitYear value:previous ? -1 : 1 toDate:_selection options:0];
        [self show];
    } else if ([key isEqual:@"w"]) [self toggleStart];
    else if ([key isEqual:@"m"]) { _week = !_week; [self show]; }
    else if ([key isEqual:@"t"] || [key isEqual:@" "] || event.keyCode == 36 || event.keyCode == 76) [self goToday];
    else return NO;
    return YES;
}

- (void)show {
    _editing = NO;
    Panel *p = _panel;
    BOOL (^handler)(NSEvent *) = ^BOOL(NSEvent *event) { return [self key:event]; };
    [p reset:[self format:@"MMMMd" date:_today] subtitle:[self format:@"EEEE" date:_today] icon:@"󰃭"];
    NSInteger year = [_calendar component:NSCalendarUnitYear fromDate:_today];
    NSUInteger day = [_calendar ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:_today];
    NSUInteger days = [_calendar rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:_today].length;
    [self rail:@(year).stringValue fraction:(day - 1.0) / days life:NO];
    NSInteger born = [_settings integerForKey:@"calendar.born"];
    if (born && born <= year) [self rail:@"Life" fraction:(double)(year - born) / ([_settings integerForKey:@"calendar.expectancy"] ?: 90) life:YES];
    [p section:[self format:@"LLLLyyyy" date:_selection]];
    [self addGrid];
    [p buttons:@[@"‹", @"Today", _week ? @"Month" : @"Week", @"›"] actions:@[
        ^{ [self step:-1]; }, ^{ [self goToday]; }, ^{ self.week = !self.week; [self show]; }, ^{ [self step:1]; }
    ]];
    if (![_selection isEqual:_today]) [p text:[self format:@"EEEEMMMMdyyyy" date:_selection]];
    p.keyHandler = handler;
    p.scrollHandler = ^(CGFloat delta) {
        NSEvent *event = NSApp.currentEvent;
        if (event.momentumPhase != NSEventPhaseNone) return;
        self.wheel += event.hasPreciseScrollingDeltas ? delta / 45 : delta;
        NSInteger steps = self.wheel;
        self.wheel -= steps;
        if (steps) [self step:-steps];
    };
    [p present];
}
@end

void ShowClock(Panel *p) {
    CalendarPage *page = [CalendarPage new];
    page.panel = p;
    page.settings = [[NSUserDefaults alloc] initWithSuiteName:@"org.omarchy.bar"];
    page.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    page.calendar.locale = NSLocale.currentLocale;
    page.calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    page.calendar.firstWeekday = [page.settings integerForKey:@"calendar.weekStart"] ?: NSCalendar.currentCalendar.firstWeekday;
    page.calendar.minimumDaysInFirstWeek = 4;
    page.today = page.localDay;
    page.selection = page.today;
    [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(dayChanged:) name:NSCalendarDayChangedNotification object:nil];
    [page show];
}
