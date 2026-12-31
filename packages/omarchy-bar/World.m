#import "Panel.h"

// The shared place picker returns name, zone and (when known) lat, lon, region.
extern void PickCity(Panel *, NSString *, NSString *, NSArray *, void (^)(NSDictionary *), Action);
extern NSString *WeatherIcon(NSInteger);

typedef NS_ENUM(NSInteger, SearchMode) { AddCity, SetHome, Jump };
static const CGFloat Pitch = 76;
static const double Rad = M_PI / 180;

static NSArray *GlobeData(NSString *file) {
#ifdef ELSEWHEN_ASSETS
    NSString *base = @ELSEWHEN_ASSETS;
#else
    NSString *base = [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"../share/omarchy-bar"];
#endif
    NSData *data = [NSData dataWithContentsOfFile:[base stringByAppendingPathComponent:file]];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : @[];
}

static NSString *CityName(NSString *zone) {
    return [zone.lastPathComponent stringByReplacingOccurrencesOfString:@"_" withString:@" "];
}

static NSTimeZone *Zone(NSDictionary *city) { return [NSTimeZone timeZoneWithName:city[@"zone"]]; }

void ShowTimeZone(Panel *p) {
    NSMutableArray *places = [NSMutableArray array];
    for (NSString *zone in NSTimeZone.knownTimeZoneNames)
        [places addObject:@{@"name":CityName(zone), @"zone":zone}];
    PickCity(p, @"System time zone", @"", places, ^(NSDictionary *place) {
        NSString *zone = Zone(place).name;
        if (!zone) { [p notice:@"Choose a valid time zone."]; return; }
        [p reset:@"Set system time zone?" subtitle:zone icon:@"󰇧"];
        [p text:@"This changes the clock for all users. macOS will ask for administrator approval. Automatic time zone detection can override the change."];
        [p row:@"Date & Time settings" detail:@"Automatic detection" action:^{
            Open(@"x-apple.systempreferences:com.apple.Date-Time-Settings.extension");
            [p close];
        }];
        [p buttons:@[@"Cancel",@"Set time zone"] actions:@[^{ [p close]; }, ^{
            p.yielding = YES;
            [p reset:@"Time zone" subtitle:@"Waiting for approval…" icon:@"󰇧"];
            [p present];
            [p background:^id{
                return Run(@[@"osascript",@"-e",@"on run argv",@"-e",
                    @"do shell script \"/usr/sbin/systemsetup -settimezone \" & quoted form of (item 1 of argv) with administrator privileges",
                    @"-e",@"end run",zone]);
            } then:^(NSString *result) {
                p.yielding = NO;
                [NSTimeZone resetSystemTimeZone];
                if (result && [NSTimeZone.systemTimeZone.name isEqual:zone]) [p close];
                else [p notice:@"Couldn't set the system time zone. Check Date & Time settings."];
            }];
        }]];
        [p present];
    }, ^{ [p close]; });
}

static BOOL SameCity(NSDictionary *a, NSDictionary *b) {
    return [a[@"zone"] isEqual:b[@"zone"]] && [a[@"name"] isEqual:b[@"name"]];
}

static NSInteger Index(NSArray *cities, NSDictionary *city) {
    NSUInteger i = [cities indexOfObjectPassingTest:^BOOL(NSDictionary *entry, NSUInteger idx, BOOL *stop) { return SameCity(entry, city); }];
    return i == NSNotFound ? -1 : (NSInteger)i;
}

// zone.tab uses signed ISO 6709 degrees, minutes and optional seconds.
static double Degrees(NSString *s) {
    long n = labs(s.integerValue);
    double seconds = s.length > 6 ? n % 100 : 0;
    if (s.length > 6) n /= 100;
    return ([s hasPrefix:@"-"] ? -1 : 1) * (n / 100 + n % 100 / 60.0 + seconds / 3600);
}

static NSDictionary *PlaceCatalog(void) {
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
    for (NSString *zone in [NSTimeZone.knownTimeZoneNames arrayByAddingObject:@"UTC"])
        catalog[zone] = @{@"name":CityName(zone), @"zone":zone};
    NSString *tab = [NSString stringWithContentsOfFile:@"/usr/share/zoneinfo/zone.tab" encoding:NSUTF8StringEncoding error:nil];
    [tab enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        if ([line hasPrefix:@"#"]) return;
        NSArray<NSString *> *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count < 3 || !catalog[parts[2]]) return;
        NSString *pair = parts[1];
        NSUInteger split = [pair rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"+-"] options:NSBackwardsSearch].location;
        if (split != 5 && split != 7) return;
        catalog[parts[2]] = @{@"name":CityName(parts[2]), @"zone":parts[2], @"lat":@(Degrees([pair substringToIndex:split])), @"lon":@(Degrees([pair substringFromIndex:split]))};
    }];
    for (NSArray *city in GlobeData(@"cities.json")) {
        if (![NSTimeZone timeZoneWithName:city[1]]) continue;
        NSString *key = [city[0] isEqual:CityName(city[1])] ? city[1] : city[0];
        catalog[key] = @{@"name":city[0], @"zone":city[1], @"lat":city[2], @"lon":city[3], @"rank":city[4]};
    }
    return catalog;
}

static NSInteger East(NSDictionary *city, NSDictionary *home) {
    return (Zone(city).secondsFromGMT - Zone(home).secondsFromGMT + 86400) % 86400;
}

static NSMutableArray *Seed(NSDictionary *home, NSDictionary *catalog) {
    NSArray *candidates = @[@"America/New_York", @"Europe/London", @"Europe/Paris", @"Asia/Tokyo", @"America/Los_Angeles",
        @"America/Sao_Paulo", @"Asia/Dubai", @"Asia/Kolkata", @"Asia/Singapore", @"Asia/Hong_Kong", @"Australia/Sydney", @"Pacific/Honolulu", @"Pacific/Auckland"];
    NSMutableArray *cities = [NSMutableArray arrayWithObject:home];
    for (NSInteger gap = 3; gap && cities.count < 5; gap--) {
        for (NSString *key in candidates) {
            NSDictionary *candidate = catalog[key];
            if (!candidate) continue;
            BOOL fits = YES;
            for (NSDictionary *city in cities) {
                NSInteger distance = East(candidate, city);
                if (MIN(distance, 86400 - distance) < gap * 3600) { fits = NO; break; }
            }
            if (fits) [cities addObject:candidate];
            if (cities.count == 5) break;
        }
    }
    [cities sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [@(East(a, home)) compare:@(East(b, home))];
    }];
    return cities;
}

static void Draw(NSString *text, NSRect box, CGFloat size, NSColor *color, NSTextAlignment align) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = align;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawInRect:box withAttributes:@{NSFontAttributeName:Mono(size), NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:style}];
}

// Solar declination and equation of time at an instant, shared by the globe
// terminator and the daylight bands. Longitude is positive east of Greenwich.
static NSPoint Sun(double epoch) {
    double days = epoch / 86400 - 10957.5;
    double mean = 280.46 + .9856474 * days, anomaly = (357.528 + .9856003 * days) * Rad;
    double lambda = (mean + 1.915 * sin(anomaly) + .020 * sin(2 * anomaly)) * Rad;
    double tilt = (23.44 - .0000004 * days) * Rad;
    double eot = remainder(mean - atan2(cos(tilt) * sin(lambda), cos(lambda)) / Rad, 360);
    return NSMakePoint(remainder(180 - epoch / 240 - eot, 360), asin(sin(tilt) * sin(lambda)) / Rad);
}

static NSPoint Daylight(NSDictionary *city, NSDate *date, NSInteger offset) {
    if (!city[@"lat"]) return NSMakePoint(360, 1080);
    double lat = [city[@"lat"] doubleValue] * Rad, lon = [city[@"lon"] doubleValue];
    double midnight = floor((date.timeIntervalSince1970 + offset) / 86400) * 86400 - offset;
    double noon = midnight + 43200;
    for (int i = 0; i < 2; i++) noon += remainder(Sun(noon).x - lon, 360) * 240;
    double decl = Sun(noon).y * Rad;
    double cosH = (sin(-.833 * Rad) - sin(lat) * sin(decl)) / (cos(lat) * cos(decl));
    double half = acos(MAX(-1, MIN(1, cosH))) * 4 / Rad;
    return NSMakePoint((noon - midnight) / 60 - half, (noon - midnight) / 60 + half);
}

static void Moon(NSPoint center, double phase, NSColor *color) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    CGFloat radius = phase > .5 ? -5 : 5;
    for (int i = 0; i <= 32; i++) {
        double t = M_PI * (i > 16 ? 32 - i : i) / 16;
        NSPoint point = NSMakePoint(center.x + radius * sin(t) * (i > 16 ? cos(phase * M_PI * 2) : 1), center.y - 5 * cos(t));
        if (i) [path lineToPoint:point]; else [path moveToPoint:point];
    }
    [color set];
    [path fill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x - 5, center.y - 5, 10, 10)] stroke];
}

@class ClockList, Earth;
@interface Elsewhen : NSObject
@property(weak) Panel *panel;
@property NSUserDefaults *settings;
@property NSDictionary *catalog, *home, *jump;
@property NSMutableArray<NSDictionary *> *cities;
@property NSMutableDictionary *conditions;
@property NSInteger focus;
@property BOOL globe, hour24, utc, fahrenheit;
@property NSDate *instant;
@property NSDateFormatter *time, *date;
@property(weak) ClockList *list;
@property(weak) Earth *earth;
@property(weak) NSButton *caption, *addButton;
@property(weak) NSTextField *weatherStatus;
@property NSUInteger waiting, failures;
@property NSTimer *hold;
- (NSDate *)now;
- (NSDictionary *)selected;
- (void)show;
- (void)save;
- (void)update;
- (void)people;
- (void)remove;
- (void)toggleHour;
- (void)toggleUnits;
- (void)toggleOffset;
- (void)search:(SearchMode)mode;
- (NSString *)offset:(NSTimeZone *)zone at:(NSDate *)date;
- (void)scrub:(CGFloat)fraction city:(NSDictionary *)city;
@end

@interface ClockList : NSView
@property(weak) Elsewhen *model;
@property NSInteger hover, pressed, target;
@property BOOL scrubbing;
@property CGFloat startY;
@property NSTimer *demo;
@property double phase;
@end

@implementation ClockList
- (BOOL)isFlipped { return YES; }
- (void)mouseExited:(NSEvent *)event { _hover = -1; self.needsDisplay = YES; }
- (void)mouseMoved:(NSEvent *)event {
    NSPoint pos = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger index = pos.y / Pitch;
    if (index != _hover) { _hover = index; self.needsDisplay = YES; }
}

- (void)drawRect:(NSRect)dirty {
    Elsewhen *m = _model;
    Panel *p = m.panel;
    NSDate *now = m.now;
    CGFloat w = NSWidth(self.bounds);
    for (NSInteger i = 0; i < (NSInteger)m.cities.count; i++) {
        CGFloat y = i * Pitch;
        NSRect card = NSMakeRect(0, y, w, Pitch - 5);
        if (!NSIntersectsRect(card, dirty)) continue;
        NSDictionary *city = m.cities[i];
        NSTimeZone *zone = Zone(city);
        m.time.timeZone = zone;
        m.date.timeZone = zone;
        NSInteger offset = [zone secondsFromGMTForDate:now];
        NSInteger minute = ((NSInteger)floor((now.timeIntervalSince1970 + offset) / 60) % 1440 + 1440) % 1440;
        NSPoint daylight = Daylight(city, now, offset);
        CGFloat track = w - 24, barY = y + 59;
        BOOL lit = NO;
        for (int shift = -1440; shift <= 1440; shift += 1440) {
            CGFloat a = MAX(0, daylight.x + shift), b = MIN(1440, daylight.y + shift);
            if (b <= a) continue;
            if (minute >= a && minute < b) lit = YES;
            [[p.ink colorWithAlphaComponent:.25] setFill];
            NSRectFillUsingOperation(NSMakeRect(12 + a * track / 1440, barY, (b - a) * track / 1440, 3), NSCompositingOperationSourceOver);
        }
        BOOL active = m.focus == i || _hover == i;
        [[p.ink colorWithAlphaComponent:active ? .14 : lit ? .085 : .045] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:card xRadius:7 yRadius:7] fill];
        [[p.ink colorWithAlphaComponent:.12] setFill];
        NSRectFillUsingOperation(NSMakeRect(12, barY, track, 3), NSCompositingOperationSourceOver);
        NSPoint dot = NSMakePoint(12 + track * minute / 1440, barY + 1.5);
        if (lit) {
            [[NSColor colorWithSRGBRed:.9 green:.78 blue:.21 alpha:1] setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(dot.x - 5, dot.y - 5, 10, 10)] fill];
        } else {
            double cycles = (now.timeIntervalSince1970 / 86400 - 10962.6) / 29.530588853;
            Moon(dot, _demo ? _phase : cycles - floor(cycles), p.ink);
        }
        NSDictionary *reading = m.conditions[city[@"name"]][city[@"zone"]];
        Draw(city[@"name"], NSMakeRect(10,y+5,w-(reading ? 214 : 151),22), 14, m.focus == i ? p.accent : p.ink, NSTextAlignmentLeft);
        if (reading) {
            NSString *temp = [NSString stringWithFormat:@"%@ %@°%@", WeatherIcon([reading[@"weatherCode"] integerValue]), reading[m.fahrenheit ? @"temp_F" : @"temp_C"], m.fahrenheit ? @"F" : @"C"];
            Draw(temp, NSMakeRect(w-204,y+7,68,18), 11, p.muted, NSTextAlignmentRight);
        }
        Draw([m.time stringFromDate:now], NSMakeRect(w-135,y+4,87,23), 15, p.ink, NSTextAlignmentRight);
        NSString *people = city[@"people"];
        NSString *date = [m.date stringFromDate:now];
        if (_hover == i && city[@"lat"]) {
            if (daylight.y - daylight.x >= 1439.99) date = @"Midnight sun";
            else if (daylight.y <= daylight.x) date = @"Polar night";
            else {
                double midnight = floor((now.timeIntervalSince1970 + offset) / 86400) * 86400 - offset;
                date = [NSString stringWithFormat:@"↑ %@  ↓ %@", [m.time stringFromDate:[NSDate dateWithTimeIntervalSince1970:midnight + round(daylight.x)*60]], [m.time stringFromDate:[NSDate dateWithTimeIntervalSince1970:midnight + round(daylight.y)*60]]];
            }
        } else if (people.length) date = [date stringByAppendingFormat:@" · %@", people];
        Draw(date, NSMakeRect(10,y+29,w-146,18), 11, p.muted, NSTextAlignmentLeft);
        Draw([m offset:zone at:now], NSMakeRect(w-135,y+29,87,18), 11, p.muted, NSTextAlignmentRight);
        if (active) {
            Draw(@"󰀔", NSMakeRect(w-46,y+6,25,24), 15, p.accent, NSTextAlignmentCenter);
            if (m.cities.count > 1) Draw(@"×", NSMakeRect(w-23,y+5,22,25), 16, p.ink, NSTextAlignmentCenter);
        }
        if (_target == i && _target != _pressed) {
            [p.accent setStroke];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(card,1,1) xRadius:7 yRadius:7] stroke];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger index = point.y / Pitch;
    Elsewhen *m = _model;
    if (index < 0 || index >= (NSInteger)m.cities.count) return;
    _pressed = _target = -1;
    m.focus = index;
    [m update];
    CGFloat x = NSWidth(self.bounds) - point.x;
    if (fmod(point.y, Pitch) >= 48) {
        if (event.modifierFlags & NSEventModifierFlagShift) {
            [_demo invalidate];
            _phase = 0;
            _demo = [NSTimer scheduledTimerWithTimeInterval:.62 repeats:YES block:^(NSTimer *timer) {
                self.phase += .125;
                if (self.phase > 1) { [timer invalidate]; self.demo = nil; }
                self.needsDisplay = YES;
            }];
            return;
        }
        _scrubbing = YES;
        _pressed = index;
        [m scrub:(point.x - 12) / (NSWidth(self.bounds) - 24) city:m.cities[index]];
    } else if (x < 23 && m.cities.count > 1) [m remove];
    else if (x < 46) [m people];
    else if (x <= 135) {
        if (fmod(point.y, Pitch) < 27) [m toggleHour]; else [m toggleOffset];
    } else if (x <= 204 && fmod(point.y, Pitch) < 27 && m.conditions[m.cities[index][@"name"]]) [m toggleUnits];
    else if (event.clickCount == 2) { m.globe = YES; [m show]; }
    else { _pressed = _target = index; _startY = point.y; }
}

- (void)mouseDragged:(NSEvent *)event {
    if (_pressed < 0) return;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (_scrubbing) [_model scrub:(point.x - 12) / (NSWidth(self.bounds) - 24) city:_model.cities[_pressed]];
    else {
        [self autoscroll:event];
        _target = MAX(0, MIN((NSInteger)_model.cities.count - 1, _pressed + lround((point.y - _startY) / Pitch)));
        self.needsDisplay = YES;
    }
}

- (void)mouseUp:(NSEvent *)event {
    Elsewhen *m = _model;
    if (_scrubbing) {
        _scrubbing = NO;
        m.hold = [NSTimer scheduledTimerWithTimeInterval:2.5 repeats:NO block:^(NSTimer *timer) {
            m.instant = nil;
            [m update];
        }];
    } else if (_pressed >= 0 && _target != _pressed) {
        NSDictionary *city = m.cities[_pressed];
        [m.cities removeObjectAtIndex:_pressed];
        [m.cities insertObject:city atIndex:_target];
        m.focus = _target;
        [m save];
    }
    _pressed = _target = -1;
    [m update];
}
@end

@interface Earth : NSView
@property(weak) Elsewhen *model;
@property NSArray *coasts, *cities;
@property CGFloat lat, lon;
@property NSPoint start;
@property BOOL dragging;
- (void)center:(NSDictionary *)city;
@end

@implementation Earth
- (BOOL)isFlipped { return YES; }
- (void)center:(NSDictionary *)city {
    if (!city[@"lat"]) return;
    _lat = [city[@"lat"] doubleValue];
    _lon = [city[@"lon"] doubleValue];
    self.needsDisplay = YES;
}

// Orthographic projection. Negative depth is on the far hemisphere.
- (CGFloat)project:(double)lat longitude:(double)lon point:(NSPoint *)point {
    double phi = lat * Rad, lambda = (lon - _lon) * Rad, tilt = _lat * Rad;
    double r = NSHeight(self.bounds) / 2 - 5;
    point->x = NSMidX(self.bounds) + r * cos(phi) * sin(lambda);
    point->y = NSMidY(self.bounds) - r * (cos(tilt) * sin(phi) - sin(tilt) * cos(phi) * cos(lambda));
    return sin(tilt) * sin(phi) + cos(tilt) * cos(phi) * cos(lambda);
}

- (void)drawRect:(NSRect)dirty {
    Panel *p = _model.panel;
    CGFloat r = NSHeight(self.bounds) / 2 - 5;
    NSPoint c = NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds));
    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x-r,c.y-r,2*r,2*r)];
    [[p.accent colorWithAlphaComponent:.1] setFill];
    [disc fill];
    [p.muted setStroke];
    [disc stroke];
    [NSGraphicsContext saveGraphicsState];
    [disc addClip];
    NSBezierPath *path = [NSBezierPath bezierPath];
    for (NSArray *ring in _coasts) {
        BOOL connected = NO;
        for (NSUInteger i = 0; i + 1 < ring.count; i += 2) {
            NSPoint point;
            if ([self project:[ring[i+1] doubleValue] longitude:[ring[i] doubleValue] point:&point] <= 0) { connected = NO; continue; }
            if (connected) [path lineToPoint:point]; else [path moveToPoint:point];
            connected = YES;
        }
    }
    [p.ink setStroke];
    [path stroke];
    NSPoint sun = Sun(_model.now.timeIntervalSince1970), projected;
    double depth = [self project:sun.y longitude:sun.x point:&projected];
    double angle = atan2(projected.y - c.y, projected.x - c.x);
    NSBezierPath *night = [NSBezierPath bezierPath];
    for (int i = 0; i <= 180; i++) {
        double t = i * M_PI / 90;
        double x = -sin(t) * r * (i <= 90 ? 1 : -depth), y = cos(t) * r;
        NSPoint pt = NSMakePoint(c.x + x*cos(angle) - y*sin(angle), c.y + x*sin(angle) + y*cos(angle));
        if (!i) [night moveToPoint:pt]; else [night lineToPoint:pt];
    }
    [[NSColor.blackColor colorWithAlphaComponent:.24] setFill];
    [night fill];
    [NSGraphicsContext restoreGraphicsState];
    NSMutableArray<NSValue *> *labels = [NSMutableArray array];
    for (NSDictionary *city in _cities) {
        NSPoint point;
        if ([self project:[city[@"lat"] doubleValue] longitude:[city[@"lon"] doubleValue] point:&point] <= 0) continue;
        BOOL selected = SameCity(city, _model.selected);
        BOOL pinned = selected || Index(_model.cities, city) >= 0 || SameCity(city, _model.home);
        CGFloat size = selected ? 8 : pinned ? 6 : 3;
        NSColor *color = pinned ? p.accent : p.muted;
        [color setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(point.x-size/2,point.y-size/2,size,size)] fill];
        if (_dragging || (!pinned && [city[@"rank"] integerValue] != 1)) continue;
        CGFloat width = MIN(125, [city[@"name"] length] * 6.7 + 7);
        NSRect label = NSMakeRect(MAX(0, MIN(NSWidth(self.bounds)-width,point.x-width/2)),point.y-21,width,16);
        BOOL overlap = NO;
        for (NSValue *used in labels) if (NSIntersectsRect(used.rectValue,label)) { overlap = YES; break; }
        if (overlap) continue;
        [labels addObject:[NSValue valueWithRect:label]];
        [[p.background colorWithAlphaComponent:.9] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:label xRadius:4 yRadius:4] fill];
        Draw(city[@"name"], label, 10, pinned ? p.accent : p.ink, NSTextAlignmentCenter);
    }
}

- (void)mouseDown:(NSEvent *)event { _start = event.locationInWindow; _dragging = NO; }
- (void)mouseDragged:(NSEvent *)event {
    NSPoint pos = event.locationInWindow;
    _lon -= (pos.x - _start.x) * .5;
    _lat = MAX(-85, MIN(85, _lat - (pos.y - _start.y) * .4));
    _start = pos;
    _dragging = YES;
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    if (_dragging) { _dragging = NO; self.needsDisplay = YES; return; }
    NSPoint pos = [self convertPoint:event.locationInWindow fromView:nil];
    double closest = 12;
    NSDictionary *hit = nil;
    for (NSDictionary *city in _cities) {
        NSPoint point;
        if ([self project:[city[@"lat"] doubleValue] longitude:[city[@"lon"] doubleValue] point:&point] <= 0) continue;
        double distance = hypot(point.x - pos.x, point.y - pos.y);
        if (distance < closest) { hit = city; closest = distance; }
    }
    if (!hit) return;
    _model.focus = Index(_model.cities,hit);
    _model.jump = hit;
    [self center:hit];
    [_model update];
}
@end

@implementation Elsewhen
- (NSDate *)now { return _instant ?: NSDate.date; }
- (NSDictionary *)selected {
    if (_globe && _jump) return _jump;
    return _focus >= 0 && _focus < (NSInteger)_cities.count ? _cities[_focus] : _home;
}

- (NSString *)offset:(NSTimeZone *)zone at:(NSDate *)date {
    NSInteger minutes = [zone secondsFromGMTForDate:date] / 60;
    if (!_utc) minutes -= [Zone(_home) secondsFromGMTForDate:date] / 60;
    if (!minutes) return _utc ? @"UTC" : @"Same time";
    NSString *tail = minutes % 60 ? [NSString stringWithFormat:@":%02ld", labs(minutes % 60)] : _utc ? @"" : @"h";
    return [NSString stringWithFormat:@"%@%@%ld%@",_utc ? @"UTC" : @"", minutes < 0 ? @"−" : @"+",labs(minutes / 60),tail];
}

- (void)save { [_settings setObject:_cities forKey:@"world.cities"]; }
- (void)toggleHour {
    _hour24 = !_hour24;
    [_settings setBool:_hour24 forKey:@"world.hour24"];
    _time.dateFormat = _hour24 ? @"HH:mm" : @"h:mm a";
    [self update];
}
- (void)toggleOffset { _utc = !_utc; [_settings setBool:_utc forKey:@"world.utc"]; [self update]; }
- (void)toggleUnits { _fahrenheit = !_fahrenheit; [_settings setBool:_fahrenheit forKey:@"world.fahrenheit"]; [self update]; }

- (void)update {
    NSButton *button = _caption;
    NSDictionary *city = _globe ? self.selected : _home;
    _time.timeZone = _date.timeZone = Zone(city);
    NSDate *now = self.now;
    NSString *prefix = _instant ? @"Preview · " : @"";
    NSString *caption = [NSString stringWithFormat:@"%@%@   %@ · %@", prefix, city[@"name"], [_date stringFromDate:now], [_time stringFromDate:now]];
    if (_globe) caption = [caption stringByAppendingFormat:@"   %@", [self offset:Zone(city) at:now]];
    button.attributedTitle = [[NSAttributedString alloc] initWithString:caption attributes:@{NSFontAttributeName:Mono(_globe ? 11 : 12), NSForegroundColorAttributeName:_instant ? _panel.accent : _panel.ink}];
    button.toolTip = _globe ? @"Switch between UTC and home offsets" : @"Set a reference city without changing the Mac's time zone";
    _addButton.layer.backgroundColor = [_panel.accent colorWithAlphaComponent:_focus == (NSInteger)_cities.count ? .18 : 0].CGColor;
    _weatherStatus.stringValue = _waiting ? @"Loading city weather…" : _failures ? @"Some city readings unavailable. R to retry." : _conditions.count ? @"Click a temperature to switch units" : @"Click a clock to change its format";
    _list.needsDisplay = YES;
    _earth.needsDisplay = YES;
}

- (void)scrub:(CGFloat)fraction city:(NSDictionary *)city {
    [_hold invalidate];
    NSDate *now = NSDate.date;
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = Zone(city);
    NSInteger current = [cal component:NSCalendarUnitHour fromDate:now] * 60 + [cal component:NSCalendarUnitMinute fromDate:now];
    NSInteger delta = lround(MAX(0, MIN(1,fraction)) * 1440) - current;
    if (delta > 720) delta -= 1440;
    if (delta <= -720) delta += 1440;
    _instant = [now dateByAddingTimeInterval:delta * 60];
    [self update];
}

- (void)remove {
    if (_focus < 0 || _focus >= (NSInteger)_cities.count || _cities.count == 1) return;
    [_cities removeObjectAtIndex:_focus];
    _focus = MIN(_focus, (NSInteger)_cities.count - 1);
    [self save];
    [self show];
}

- (void)people {
    if (_focus < 0 || _focus >= (NSInteger)_cities.count) return;
    Panel *p = _panel;
    NSDictionary *city = _cities[_focus];
    [p reset:city[@"name"] subtitle:@"People · comma-separated names or @handles" icon:@"󰀔"];
    void (^save)(NSString *) = ^(NSString *input) {
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *part in [input componentsSeparatedByString:@","]) {
            NSString *name = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (name.length && ![names containsObject:name]) [names addObject:name];
            if (names.count == 12) break;
        }
        NSMutableDictionary *updated = [city mutableCopy];
        updated[@"people"] = [names componentsJoinedByString:@", "];
        self.cities[self.focus] = updated;
        [self save];
        [self show];
    };
    NSTextField *field = [p field:@"Names" secure:NO submit:save];
    field.stringValue = city[@"people"] ?: @"";
    [p buttons:@[@"Cancel", @"Save"] actions:@[^{ [self show]; }, ^{ save(field.stringValue); }]];
    p.keyHandler = ^BOOL(NSEvent *e) { if (e.keyCode != 53) return NO; [self show]; return YES; };
    [p present];
}

- (void)convert {
    Panel *p = _panel;
    NSDictionary *city = self.selected;
    [p reset:city[@"name"] subtitle:@"Convert time · YYYY-MM-DD HH:mm" icon:@"󰥔"];
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.timeZone = Zone(city);
    format.dateFormat = @"yyyy-MM-dd HH:mm";
    void (^submit)(NSString *) = ^(NSString *input) {
        NSDate *instant = [format dateFromString:input];
        if (!instant || ![[format stringFromDate:instant] isEqual:input]) {
            [self.panel notice:@"Enter a valid local date and time, including the year."];
            return;
        }
        [self.hold invalidate];
        self.instant = instant;
        self.globe = NO;
        [self show];
    };
    NSTextField *field = [p field:@"YYYY-MM-DD HH:mm" secure:NO submit:submit];
    field.stringValue = [format stringFromDate:self.now];
    [p buttons:@[@"Cancel", @"Convert"] actions:@[^{ [self show]; }, ^{ submit(field.stringValue); }]];
    p.keyHandler = ^BOOL(NSEvent *e) { if (e.keyCode != 53) return NO; [self show]; return YES; };
    [p present];
}

- (void)select:(NSDictionary *)place mode:(SearchMode)mode {
    NSInteger at = Index(_cities,place);
    if (at >= 0 && place[@"lat"] && _cities[at][@"lat"] && [place[@"region"] length] &&
        (fabs([place[@"lat"] doubleValue] - [_cities[at][@"lat"] doubleValue]) > .01 ||
         fabs([place[@"lon"] doubleValue] - [_cities[at][@"lon"] doubleValue]) > .01)) {
        NSMutableDictionary *distinct = [place mutableCopy];
        distinct[@"name"] = [NSString stringWithFormat:@"%@ (%@)", place[@"name"], [place[@"region"] componentsSeparatedByString:@","].firstObject];
        place = distinct;
        at = Index(_cities,place);
    }
    if (mode == SetHome) {
        NSInteger previous = Index(_cities,_home);
        if (previous >= 0 && at < 0 && [place[@"zone"] isEqual:_home[@"zone"]]) {
            NSMutableDictionary *row = [place mutableCopy];
            row[@"people"] = _cities[previous][@"people"];
            _cities[previous] = row;
            [self save];
        }
        _home = place;
        if ([place[@"zone"] isEqual:NSTimeZone.systemTimeZone.name] && [place[@"name"] isEqual:CityName(place[@"zone"])])
            [_settings removeObjectForKey:@"world.home"];
        else [_settings setObject:place forKey:@"world.home"];
        _focus = -1;
    } else if (mode == Jump) {
        _jump = place;
        _focus = at;
    } else {
        if (at < 0) {
            [_cities addObject:place];
            at = _cities.count - 1;
            [self save];
        }
        _focus = at;
        _globe = NO;
    }
    [self show];
}

- (void)search:(SearchMode)mode {
    NSString *title = mode == Jump ? @"Jump to city" : mode == SetHome ? @"World clock home" : @"Add a city";
    NSMutableArray *places = [NSMutableArray array];
    for (NSDictionary *city in _catalog.allValues) {
        if (mode == AddCity && Index(_cities,city) >= 0) continue;
        if (mode == Jump && !city[@"lat"]) continue;
        [places addObject:city];
    }
    [places sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    PickCity(_panel, title, @"", places, ^(NSDictionary *place) { [self select:place mode:mode]; }, ^{ [self show]; });
}

- (void)refresh:(NSNotification *)note {
    if (!note) [NSTimeZone resetSystemTimeZone];
    if (![_settings objectForKey:@"world.home"]) {
        NSString *zone = NSTimeZone.systemTimeZone.name;
        _home = _catalog[zone] ?: @{@"name":CityName(zone), @"zone":zone};
    }
    [self update];
}

- (void)fetchWeather {
    if (_waiting) return;
    _failures = 0;
    for (NSDictionary *city in _cities) {
        if (!city[@"lat"]) { _failures++; continue; }
        _waiting++;
        NSString *url = [NSString stringWithFormat:@"https://wttr.in/%@,%@?format=j1", city[@"lat"], city[@"lon"]];
        NSURLRequest *request = [NSURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:10];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            id report = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            id current = [report isKindOfClass:NSDictionary.class] ? report[@"current_condition"] : nil;
            NSDictionary *reading = [current isKindOfClass:NSArray.class] ? [current firstObject] : nil;
            BOOL valid = [reading isKindOfClass:NSDictionary.class] && [reading[@"temp_C"] isKindOfClass:NSString.class] &&
                [reading[@"temp_F"] isKindOfClass:NSString.class] && [reading[@"weatherCode"] respondsToSelector:@selector(integerValue)];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.waiting--;
                if (valid) {
                    NSString *name = city[@"name"];
                    if (!self.conditions[name]) self.conditions[name] = [NSMutableDictionary dictionary];
                    self.conditions[name][city[@"zone"]] = reading;
                } else self.failures++;
                [self update];
            });
        }] resume];
    }
    [self update];
}

- (void)toggleGlobe {
    _globe = !_globe;
    _jump = nil;
    [self show];
}

- (BOOL)key:(NSEvent *)e {
    NSString *key = e.charactersIgnoringModifiers.lowercaseString;
    if (e.keyCode == 53) {
        if (_instant) { [_hold invalidate]; _instant = nil; [self update]; }
        else if (_globe) [self toggleGlobe];
        else return NO;
    } else if (e.keyCode == 123 || e.keyCode == 124) {
        [_hold invalidate];
        _instant = [self.now dateByAddingTimeInterval:e.keyCode == 123 ? -3600 : 3600];
        [self update];
    } else if (e.keyCode == 125 || e.keyCode == 126) {
        NSInteger count = _cities.count + (_globe ? 1 : 2);
        _focus = (_focus + 1 + count + (e.keyCode == 125 ? 1 : -1)) % count - 1;
        _jump = nil;
        [_earth center:self.selected];
        if (_focus == (NSInteger)_cities.count) [_addButton scrollRectToVisible:_addButton.bounds];
        else if (_focus == -1) [_caption scrollRectToVisible:_caption.bounds];
        else [_list scrollRectToVisible:NSMakeRect(0,_focus*Pitch,10,Pitch)];
        [self update];
    } else if ([key isEqual:@"t"]) {
        if (e.modifierFlags & NSEventModifierFlagOption) [self toggleUnits]; else [self toggleHour];
    } else if ([key isEqual:@"+"] || [key isEqual:_globe ? @"j" : @"a"]) [self search:_globe ? Jump : AddCity];
    else if ([key isEqual:@" "] || e.keyCode == 36 || e.keyCode == 76) {
        if (!_globe && _focus == (NSInteger)_cities.count) [self search:AddCity];
        else if ([key isEqual:@" "]) [self toggleGlobe];
        else [self convert];
    } else if ([key isEqual:@"w"]) [self search:SetHome];
    else if ([key isEqual:@"p"] && !_globe) [self people];
    else if ((e.keyCode == 51 || e.keyCode == 117) && !_globe) [self remove];
    else if ([key isEqual:@"r"]) { [self refresh:nil]; [self fetchWeather]; }
    else return NO;
    return YES;
}

- (void)show {
    Panel *p = _panel;
    BOOL (^handler)(NSEvent *) = ^BOOL(NSEvent *event) { return [self key:event]; };
    [p reset:@"Elsewhen" subtitle:_globe ? @"Drag to spin · select a city" : @"Drag the daylight strip to compare times" icon:@"󰇧"];
    p.keyHandler = handler;
    _caption = [p row:@"" detail:@"" action:^{
        if (self.globe) [self toggleOffset]; else [self search:SetHome];
    }];
    if (_globe) {
        Earth *earth = [Earth new];
        earth.coasts = GlobeData(@"world.json");
        earth.model = self;
        NSMutableArray *markers = [NSMutableArray array];
        NSArray *all = [@[[self selected],_home] arrayByAddingObjectsFromArray:_cities];
        for (NSDictionary *c in [all arrayByAddingObjectsFromArray:_catalog.allValues])
            if (c[@"lat"] && (c[@"rank"] || [all containsObject:c]) && Index(markers,c) < 0) [markers addObject:c];
        earth.cities = markers;
        _earth = earth;
        [earth center:self.selected];
        [p add:earth height:313];
        [p buttons:@[@"Clocks", @"Jump", @"Add city"] actions:@[^{ [self toggleGlobe]; }, ^{ [self search:Jump]; }, ^{ [self select:self.selected mode:AddCity]; }]];
    } else {
        ClockList *list = [ClockList new];
        _list = list;
        list.model = self;
        list.hover = list.pressed = list.target = -1;
        [p add:list height:_cities.count * Pitch];
        [list addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingActiveAlways | NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect owner:list userInfo:nil]];
        _addButton = [p row:@"+  Add a city" detail:@"A" action:^{ [self search:AddCity]; }];
        [p buttons:@[@"Globe", @"Convert", @"Now", @"Weather"] actions:@[^{ [self toggleGlobe]; }, ^{ [self convert]; }, ^{
            [self.hold invalidate]; self.instant = nil; [self update];
        }, ^{ [self fetchWeather]; }]];
        NSTextField *status = [NSTextField labelWithString:@""];
        status.font = Mono(11);
        status.textColor = p.muted;
        status.alignment = NSTextAlignmentCenter;
        _weatherStatus = status;
        [p add:status height:19];
    }
    [self update];
    [p present];
    if (!_globe && _focus >= 0) [_list scrollRectToVisible:NSMakeRect(0,_focus*Pitch,10,Pitch)];
}
@end

void ShowWorld(Panel *p) {
    BOOL refresh = [p.button isEqual:@"right"] || [p.button isEqual:@"middle"];
    if (refresh) [NSTimeZone resetSystemTimeZone];
    Elsewhen *world = [Elsewhen new];
    world.panel = p;
    world.focus = -1;
    NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:@"org.omarchy.bar"];
    world.settings = settings;
    world.catalog = PlaceCatalog();
    world.home = [settings dictionaryForKey:@"world.home"];
    if (!world.home) {
        NSString *zone = NSTimeZone.systemTimeZone.name;
        world.home = world.catalog[zone] ?: @{@"name":CityName(zone), @"zone":zone};
    }
    world.cities = [[settings arrayForKey:@"world.cities"] mutableCopy] ?: Seed(world.home,world.catalog);
    world.conditions = [NSMutableDictionary dictionary];
    world.utc = [settings boolForKey:@"world.utc"];
    world.fahrenheit = [settings objectForKey:@"world.fahrenheit"] ? [settings boolForKey:@"world.fahrenheit"] : !NSLocale.currentLocale.usesMetricSystem;
    NSString *pattern = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:NSLocale.currentLocale];
    world.hour24 = [settings objectForKey:@"world.hour24"] ? [settings boolForKey:@"world.hour24"] : ![pattern containsString:@"a"];
    world.time = [NSDateFormatter new];
    world.time.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    world.time.dateFormat = world.hour24 ? @"HH:mm" : @"h:mm a";
    world.date = [NSDateFormatter new];
    [world.date setLocalizedDateFormatFromTemplate:@"EEEMMMd"];
    [NSNotificationCenter.defaultCenter addObserver:world selector:@selector(refresh:) name:NSSystemTimeZoneDidChangeNotification object:nil];
    [world show];
    if (refresh) [world fetchWeather];
    NSTimer *tick = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *timer) {
        if (!world.instant) [world update];
    }];
    tick.fireDate = [NSDate dateWithTimeIntervalSinceNow:60 - fmod(NSDate.date.timeIntervalSince1970,60)];
}
