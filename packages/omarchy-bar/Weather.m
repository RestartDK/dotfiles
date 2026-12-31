#import "Panel.h"
#import <CoreLocation/CoreLocation.h>

static NSString *Trim(NSString *s) {
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSArray *List(id value) { return [value isKindOfClass:NSArray.class] ? value : @[]; }
static NSDictionary *Object(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSString *Text(id value) {
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return [value isKindOfClass:NSString.class] ? Trim(value) : @"";
}
static NSString *Nested(NSDictionary *item, NSString *key) {
    return Text(Object(List(item[key]).firstObject)[@"value"]);
}

// Both the weather editor and Elsewhen search city names. The geocoder only
// resolves places; the forecast always comes from the bar's wttr.in cache.
@interface PlaceSearch : NSView <NSTextFieldDelegate>
@property(weak) Panel *panel;
@property(weak) NSTextField *field;
@property NSArray<NSDictionary *> *catalog, *matches;
@property NSInteger selected;
@property(copy) void (^pick)(NSDictionary *);
@property(copy) Action cancel;
@property NSURLSessionDataTask *request;
@end

@implementation PlaceSearch
- (BOOL)isFlipped { return YES; }
- (void)dealloc { [_request cancel]; }

- (void)highlight {
    for (NSButton *button in self.subviews) {
        BOOL selected = button.tag == _selected;
        button.contentTintColor = selected ? _panel.accent : _panel.ink;
        button.layer.backgroundColor = [_panel.accent colorWithAlphaComponent:selected ? 0.13 : 0].CGColor;
    }
}

- (void)populate:(NSArray *)places message:(NSString *)message {
    _matches = places;
    _selected = 0;
    for (NSView *view in self.subviews) [view removeFromSuperview];
    for (NSUInteger i = 0; i < MAX(places.count, 1); i++) {
        NSString *title = message;
        if (places.count) {
            NSDictionary *place = places[i];
            NSString *detail = place[@"region"] ?: place[@"zone"];
            if (_catalog) {
                NSInteger minutes = [NSTimeZone timeZoneWithName:place[@"zone"]].secondsFromGMT / 60;
                detail = [NSString stringWithFormat:@"%@  UTC%@%ld:%02ld", detail, minutes < 0 ? @"−" : @"+", labs(minutes / 60), labs(minutes % 60)];
            }
            title = [NSString stringWithFormat:@"%@   %@", place[@"name"], detail];
        }
        NSButton *button = [NSButton buttonWithTitle:title target:self action:@selector(choose:)];
        button.tag = i;
        button.toolTip = title;
        button.frame = NSMakeRect(0, i * 31, NSWidth(self.bounds), 30);
        button.bordered = NO;
        button.enabled = places.count > 0;
        button.alignment = NSTextAlignmentLeft;
        button.font = Mono(12);
        button.lineBreakMode = NSLineBreakByTruncatingTail;
        button.wantsLayer = YES;
        button.layer.cornerRadius = 5;
        [self addSubview:button];
    }
    [self highlight];
}

- (void)choose:(NSButton *)button { _pick(_matches[button.tag]); }

- (void)submit:(NSString *)value {
    NSString *input = Trim(value);
    if (_matches.count && input.length) _pick(_matches[_selected]);
    else if (!_catalog && input.length) _pick(@{@"name": input});
    else if (!_catalog) [_panel notice:@"Enter a city or choose a location method."];
    else if (_matches.count) _pick(_matches[_selected]);
    else [_panel notice:@"Select a city or enter a time zone."];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (command == @selector(cancelOperation:)) { _cancel(); return YES; }
    if (command == @selector(insertNewline:)) { [self submit:_field.stringValue]; return YES; }
    if (command != @selector(moveDown:) && command != @selector(moveUp:)) return NO;
    NSInteger count = _matches.count;
    if (count) {
        _selected = (_selected + count + (command == @selector(moveDown:) ? 1 : -1)) % count;
        [self highlight];
    }
    return YES;
}

- (void)lookup {
    NSString *query = Trim(_field.stringValue);
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://geocoding-api.open-meteo.com/v1/search"];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"name" value:query], [NSURLQueryItem queryItemWithName:@"count" value:@"6"]];
    NSURLRequest *request = [NSURLRequest requestWithURL:url.URL cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:5];
    __weak PlaceSearch *weak = self;
    _request = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error.code == NSURLErrorCancelled) return;
        NSDictionary *json = data ? Object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            PlaceSearch *picker = weak;
            if (!picker || ![Trim(picker.field.stringValue) isEqual:query]) return;
            NSMutableArray *places = [picker.matches mutableCopy];
            for (id result in List(json[@"results"])) {
                if (places.count >= 6) break;
                NSDictionary *r = Object(result);
                NSString *name = Text(r[@"name"]), *zone = Text(r[@"timezone"]);
                if (!name.length || ![NSTimeZone timeZoneWithName:zone] || ![r[@"latitude"] isKindOfClass:NSNumber.class] || ![r[@"longitude"] isKindOfClass:NSNumber.class]) continue;
                NSString *country = Text(r[@"country"]), *state = Text(r[@"admin1"]);
                NSString *region = state.length && ![state isEqual:name] ? [NSString stringWithFormat:@"%@, %@", state, country] : country;
                NSDictionary *place = @{@"name":name, @"zone":zone, @"lat":r[@"latitude"], @"lon":r[@"longitude"], @"region":region};
                NSUInteger twin = [places indexOfObjectPassingTest:^BOOL(NSDictionary *city, NSUInteger index, BOOL *stop) {
                    return [city[@"zone"] isEqual:zone] && [city[@"name"] isEqual:name] && (!city[@"region"] || [city[@"region"] isEqual:region]);
                }];
                if (twin == NSNotFound) [places addObject:place];
                else places[twin] = place;
            }
            [picker populate:places message:json ? @"No matching cities" : @"City lookup unavailable"];
        });
    }];
    [_request resume];
}

- (void)controlTextDidChange:(NSNotification *)note { [self search]; }

- (void)search {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_request cancel];
    NSString *q = Trim(_field.stringValue);
    NSMutableArray *prefix = [NSMutableArray array], *other = [NSMutableArray array];
    for (NSDictionary *city in _catalog) {
        NSString *name = city[@"name"];
        if (!q.length || [name rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSAnchoredSearch].location == 0) {
            [prefix addObject:city];
            if (prefix.count == 6) break;
        } else if (other.count < 6 && ([name localizedStandardContainsString:q] || [city[@"zone"] localizedStandardContainsString:q])) [other addObject:city];
    }
    for (NSDictionary *city in other) if (prefix.count < 6) [prefix addObject:city];
    BOOL online = q.length >= 2 && ![q containsString:@"/"] && [q rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location != NSNotFound;
    [self populate:prefix message:online ? @"Searching…" : @"Enter a city name"];
    if (online && prefix.count < 6) [self performSelector:@selector(lookup) withObject:nil afterDelay:0.3];
}
@end

void PickCity(Panel *p, NSString *title, NSString *initial, NSArray *catalog, void (^pick)(NSDictionary *), Action cancel) {
    [p reset:title subtitle:catalog ? @"City or IANA time zone" : @"City or latitude, longitude" icon:@""];
    PlaceSearch *search = [PlaceSearch new];
    search.panel = p;
    search.catalog = catalog;
    search.pick = pick;
    search.cancel = cancel;
    NSTextField *field = [p field:@"Search cities" secure:NO submit:^(NSString *value) { [search submit:value]; }];
    search.field = field;
    field.delegate = search;
    field.stringValue = initial;
    [p add:search height:186];
    [search search];
    if (catalog) [p buttons:@[@"Cancel"] actions:@[cancel]];
    else {
        [p row:@"Use device location" detail:@"Pin once" action:^{ pick(@{@"device":@YES}); }];
        [p row:@"Automatic" detail:@"Approximate IP" action:^{ pick(@{@"name":@""}); }];
        [p buttons:@[@"Cancel", @"Use location"] actions:@[cancel, ^{ [search submit:search.field.stringValue]; }]];
    }
    p.keyHandler = ^BOOL(NSEvent *event) {
        if (event.keyCode != 53) return NO;
        cancel();
        return YES;
    };
    [p present];
    [field selectText:nil];
}

NSString *WeatherIcon(NSInteger code) {
    switch (code) {
        case 113: return @"";
        case 116: return @"";
        case 143: case 248: case 260: return @"";
        case 176: case 263: case 353: return @"";
        case 179: case 227: case 230: case 323: case 326: case 368: return @"";
        case 182: case 185: case 281: case 284: case 311: case 314: case 317: case 320:
        case 350: case 362: case 365: case 374: case 377: return @"";
        case 200: case 386: case 389: case 392: case 395: return @"";
        case 266: case 293: case 296: case 299: case 302: case 305: case 308: case 356: case 359: return @"";
        case 329: case 332: case 335: case 338: case 371: return @"";
        default: return @"";
    }
}

static NSString *Measure(id value, NSString *suffix) {
    NSString *s = Text(value);
    return s.length ? [s stringByAppendingString:suffix] : @"—";
}

static NSDate *Modified(NSString *path) {
    return [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
}

@interface WeatherPage : NSObject <CLLocationManagerDelegate>
@property CLLocationManager *manager;
@property(weak) Panel *panel;
@property NSUserDefaults *settings;
@property NSString *cache, *location, *override;
@property NSDictionary *report;
@property NSDate *updated;
- (void)show:(NSString *)error;
@end

@implementation WeatherPage
- (BOOL)readCache {
    NSDate *stamp = Modified(_cache);
    NSDate *configured = Modified(_location);
    if (!stamp || (configured && [stamp compare:configured] == NSOrderedAscending)) return NO;
    NSData *data = [NSData dataWithContentsOfFile:_cache];
    NSDictionary *report = data ? Object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
    NSDictionary *current = Object(List(report[@"current_condition"]).firstObject);
    if (![report[@"selection"] isEqual:_override] || !Text(report[@"place"]).length ||
        !Text(current[@"temp_C"]).length || !Text(current[@"temp_F"]).length) return NO;
    _report = report;
    _updated = stamp;
    return YES;
}

- (NSString *)place {
    if (_report) return _report[@"place"];
    return _override.length ? [_override componentsSeparatedByString:@"\t"].lastObject : @"Automatic (approximate IP)";
}

- (void)refresh {
    Panel *p = _panel;
    NSDate *previous = Modified(_cache);
    [p reset:@"Updating weather…" subtitle:self.place icon:@""];
    [p present];
    [p background:^id{
        if (!Run(@[@"sketchybar", @"--trigger", @"weather_refresh"])) return @"Could not ask SketchyBar to update the forecast.";
        // SketchyBar returns before the script atomically replaces the report.
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:12];
        do {
            NSDate *stamp = Modified(self.cache);
            if (stamp && ![stamp isEqual:previous]) return [self readCache] ? nil : @"The weather report was incomplete.";
            [NSThread sleepForTimeInterval:0.25];
        } while (deadline.timeIntervalSinceNow > 0);
        return @"Weather did not update. Check your connection or try another location.";
    } then:^(NSString *error) { [self show:error]; }];
}

- (void)saveQuery:(NSString *)query label:(NSString *)label {
    NSCharacterSet *controls = NSCharacterSet.controlCharacterSet;
    if ([query rangeOfCharacterFromSet:controls].location != NSNotFound ||
        (label && [label rangeOfCharacterFromSet:controls].location != NSNotFound)) {
        [_panel notice:@"Enter a single line."];
        return;
    }
    // A selected city retains its label alongside the exact forecast coordinates.
    NSString *value = label ? [NSString stringWithFormat:@"%@\t%@", query, label] : query;
    if (![_override isEqual:value]) {
        NSError *error = nil;
        if (![NSFileManager.defaultManager createDirectoryAtPath:_location.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error] ||
            ![value writeToFile:_location atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
            [_panel notice:error.localizedDescription];
            return;
        }
        _report = nil;
        _updated = nil;
        _override = value;
    }
    [self refresh];
}

- (void)stopLocating {
    _panel.yielding = NO;
    _manager.delegate = nil;
    [_manager stopUpdatingLocation];
    _manager = nil;
}

- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    if (manager != _manager || manager.authorizationStatus == kCLAuthorizationStatusNotDetermined) return;
    _panel.yielding = NO;
    if (manager.authorizationStatus == kCLAuthorizationStatusAuthorized) {
        [manager requestLocation];
    } else {
        [self stopLocating];
        [self show:@"Allow location access in System Settings or select a city."];
    }
}

- (void)locationFailed {
    [self stopLocating];
    [self show:@"Could not locate this Mac. Try again or select a city."];
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    if (manager == _manager) [self locationFailed];
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    if (manager != _manager) return;
    CLLocation *fix = locations.lastObject;
    if (!fix || fix.horizontalAccuracy < 0 || fix.timestamp.timeIntervalSinceNow < -300) {
        [self locationFailed];
        return;
    }
    [self stopLocating];
    // Pin to roughly a kilometre, not the device's precise position.
    [self saveQuery:[NSString stringWithFormat:@"%.2f,%.2f", fix.coordinate.latitude, fix.coordinate.longitude] label:nil];
}

- (void)locate {
    Panel *p = _panel;
    [p reset:@"Locating this Mac…" subtitle:@"Pin once for weather on wttr.in" icon:@""];
    [p buttons:@[@"Cancel"] actions:@[^{ [self stopLocating]; [self show:nil]; }]];
    [p present];
    _manager = [CLLocationManager new];
    _manager.desiredAccuracy = kCLLocationAccuracyKilometer;
    _manager.delegate = self;
    if (_manager.authorizationStatus == kCLAuthorizationStatusNotDetermined) {
        p.yielding = YES;
        [NSApp activate];
        [_manager requestWhenInUseAuthorization];
    }
}

- (void)changeLocation {
    NSString *initial = [_override componentsSeparatedByString:@"\t"].firstObject;
    PickCity(_panel, @"Weather location", initial, nil, ^(NSDictionary *place) {
        if (place[@"device"]) [self locate];
        else if (place[@"lat"]) {
            NSString *query = [NSString stringWithFormat:@"%@,%@", place[@"lat"], place[@"lon"]];
            NSString *label = [NSString stringWithFormat:@"%@, %@", place[@"name"], place[@"region"]];
            [self saveQuery:query label:label];
        } else if ([place[@"name"] isEqual:initial]) [self refresh];
        else [self saveQuery:place[@"name"] label:nil];
    }, ^{ [self show:nil]; });
}

- (void)forecast:(BOOL)imperial {
    Panel *p = _panel;
    NSDateFormatter *iso = [NSDateFormatter new];
    iso.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    iso.dateFormat = @"yyyy-MM-dd";
    iso.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDateFormatter *dayName = [NSDateFormatter new];
    dayName.timeZone = iso.timeZone;
    [dayName setLocalizedDateFormatFromTemplate:@"EEEEMMMd"];
    BOOL first = YES;
    for (id item in List(_report[@"weather"])) {
        NSDictionary *day = Object(item);
        NSDate *date = [iso dateFromString:Text(day[@"date"])];
        if (!date) continue;
        if (first) { [p section:@"Forecast · high / low"]; first = NO; }
        NSDictionary *noon = nil;
        NSInteger distance = NSIntegerMax;
        for (id entry in List(day[@"hourly"])) {
            NSDictionary *hour = Object(entry);
            NSInteger diff = labs(Text(hour[@"time"]).integerValue - 1200);
            if (hour && diff < distance) { noon = hour; distance = diff; }
        }
        NSString *label = [NSString stringWithFormat:@"%@  %@", noon ? WeatherIcon(Text(noon[@"weatherCode"]).integerValue) : @"", [dayName stringFromDate:date]];
        NSString *hi = Measure(day[imperial ? @"maxtempF" : @"maxtempC"], @"°");
        NSString *lo = Measure(day[imperial ? @"mintempF" : @"mintempC"], @"°");
        NSButton *row = [p row:label detail:[NSString stringWithFormat:@"%@ / %@", hi, lo] action:nil];
        row.toolTip = Nested(noon, @"weatherDesc");
    }
    if (first) [p text:@"No daily forecast available."];
}

- (void)show:(NSString *)error {
    Panel *p = _panel;
    NSNumber *units = [_settings objectForKey:@"weather.imperial"] ?: _report[@"imperial"];
    BOOL imperial = units.boolValue;
    NSDictionary *current = Object(List(_report[@"current_condition"]).firstObject);
    NSString *suffix = imperial ? @"°F" : @"°C";
    NSString *title = current ? Measure(current[imperial ? @"temp_F" : @"temp_C"], suffix) : @"Weather unavailable";
    [p reset:title subtitle:Nested(current, @"weatherDesc") icon:WeatherIcon(Text(current[@"weatherCode"]).integerValue)];
    [p row:[@"  " stringByAppendingString:self.place] detail:_override.length || !current ? @"Change" : @"Auto · approx. IP" action:^{ [self changeLocation]; }];
    if (error) [p text:error];
    if (current) {
        [p row:@"Feels like" detail:Measure(current[imperial ? @"FeelsLikeF" : @"FeelsLikeC"], suffix) action:nil];
        [p row:@"Wind" detail:Measure(current[imperial ? @"windspeedMiles" : @"windspeedKmph"], imperial ? @" mph" : @" km/h") action:nil];
        [p row:@"Humidity" detail:Measure(current[@"humidity"], @"%") action:nil];
        [self forecast:imperial];
        NSString *timestamp = [NSDateFormatter localizedStringFromDate:_updated dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
        [p text:[@"Updated " stringByAppendingString:timestamp]];
    }
    [p buttons:@[imperial ? @"Use °C" : @"Use °F", @"Auto units", @"Refresh"] actions:@[
        ^{ [self.settings setBool:!imperial forKey:@"weather.imperial"]; [self show:error]; },
        ^{ [self.settings removeObjectForKey:@"weather.imperial"]; [self show:error]; },
        ^{ [self refresh]; }
    ]];
    p.keyHandler = ^BOOL(NSEvent *event) {
        if ([event.charactersIgnoringModifiers.lowercaseString isEqual:@"r"]) [self refresh];
        else if ([event.charactersIgnoringModifiers.lowercaseString isEqual:@"l"]) [self changeLocation];
        else return NO;
        return YES;
    };
    [p present];
}
@end

void ShowWeather(Panel *p) {
    WeatherPage *page = [WeatherPage new];
    page.panel = p;
    page.settings = [[NSUserDefaults alloc] initWithSuiteName:@"org.omarchy.bar"];
    page.cache = @"~/.cache/omarchy-bar/weather.json".stringByExpandingTildeInPath;
    page.location = @"~/.config/omarchy-bar/weather-location".stringByExpandingTildeInPath;
    page.override = Trim([NSString stringWithContentsOfFile:page.location encoding:NSUTF8StringEncoding error:nil]) ?: @"";
    if (![page readCache] || page.updated.timeIntervalSinceNow < -900) [page refresh];
    else [page show:nil];
}
