#import "Panel.h"
#import <sqlite3.h>

static NSString *const agentIcon = @"󱚣";
static NSString *const defaultKey = @"OmarchyDefaultAgent";

// Keep session contents out of the panel. jq reads the stream locally and
// emits only the usage fields, including response IDs for deduplication.
static NSString *const messageCounters =
    @"[inputs | select(contains(\"\\\"usage\\\"\")) | fromjson? | objects | "
    "select(.type == \"message\" or .type == \"assistant\") | . as $e | .message | objects | "
    "select(.role == \"assistant\") | . as $m | .usage | objects | "
    "{at: ($m.timestamp // $e.timestamp), provider: $m.provider, "
    " key: (if $m.id then [$m.id,$e.requestId] else $m.responseId end), "
    " tokens: (.totalTokens // ((.input // .input_tokens // 0) + (.output // .output_tokens // 0) + "
    " (.cacheRead // .cache_read_input_tokens // 0) + (.cacheWrite // .cache_creation_input_tokens // 0)))}]";

// Codex can report both token_count and token_usage_record for each request.
// Prefer records when present. Its input already includes cached tokens.
static NSString *const codexCounters =
    @"[inputs | select(contains(\"\\\"token_count\\\"\") or contains(\"\\\"token_usage_record\\\"\") or "
    "contains(\"\\\"session_meta\\\"\")) | fromjson? | objects | . as $e | .payload | objects | "
    "if $e.type == \"session_meta\" then {provider:.model_provider} "
    "elif $e.type == \"token_usage_record\" or .type == \"token_count\" then "
    "($e.type == \"token_usage_record\") as $record | "
    "(if $record then .usage else .info.last_token_usage end) as $u | "
    "{at:$e.timestamp, record:$record, plan:.rate_limits.plan_type, "
    " key:(if $record then [.response_id,.thread_token_usage.total_tokens] else .info.total_token_usage.total_tokens end), "
    " tokens:($u.total_tokens // (($u.input_tokens // 0) + ($u.output_tokens // 0))), "
    " limits:([.rate_limits.primary,.rate_limits.secondary] | map(objects | {used_percent,window_minutes,resets_at}))} "
    "else empty end]";

static NSTask *command(NSArray *args) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/env"];
    task.arguments = args;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    return task;
}

static NSArray *counters(NSURL *file, BOOL codex) {
    NSFileHandle *input = [NSFileHandle fileHandleForReadingFromURL:file error:nil];
    if (!input) return nil;
    NSTask *filter = command(@[@"jq", @"-Rnc", codex ? codexCounters : messageCounters]);
    NSPipe *out = [NSPipe pipe];
    filter.standardOutput = out;
    NSTask *decoder = nil;
    if ([file.pathExtension isEqual:@"zst"]) {
        decoder = command(@[@"zstd", @"-qdc"]);
        decoder.standardInput = input;
        NSPipe *pipe = [NSPipe pipe];
        decoder.standardOutput = pipe;
        filter.standardInput = pipe;
        if (![decoder launchAndReturnError:nil]) return nil;
    } else filter.standardInput = input;
    if (![filter launchAndReturnError:nil]) {
        [decoder terminate];
        return nil;
    }
    NSData *data = [out.fileHandleForReading readDataToEndOfFile];
    [filter waitUntilExit];
    [decoder waitUntilExit];
    if (filter.terminationStatus || decoder.terminationStatus) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

@interface ProviderUsage : NSObject
@property long long today, week;
@property NSString *plan;
@property double planAt;
@property NSMutableDictionary<NSString *, NSDictionary *> *limits;
@end
@implementation ProviderUsage
@end

@interface AgentUsage : NSObject
@property NSMutableDictionary<NSString *, ProviderUsage *> *providers;
@property double start, today;
@property BOOL partial;
@end
@implementation AgentUsage
@end

// Resolve the route that billed the request, never the model it served or
// the executable that sent it. A gateway can serve several model families.
static ProviderUsage *provider(AgentUsage *usage, NSString *route) {
    if (!route.length || [route isEqual:@"omp"] || [route isEqual:@"pi"]) return nil;
    static NSDictionary *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{@"openai-codex":@"GPT", @"openai":@"GPT", @"anthropic":@"Claude",
                  @"opencode-go":@"OpenCode Go", @"opencode":@"OpenCode Zen",
                  @"google-antigravity":@"Gemini", @"google":@"Gemini",
                  @"github-copilot":@"Copilot", @"openrouter":@"OpenRouter"};
    });
    NSString *name = names[route] ?: route;
    ProviderUsage *row = usage.providers[name];
    if (!row) {
        usage.providers[name] = row = [ProviderUsage new];
        row.limits = [NSMutableDictionary dictionary];
    }
    return row;
}

static void countTokens(AgentUsage *usage, NSString *route, long long tokens, double at) {
    if (tokens <= 0 || at < usage.start) return;
    ProviderUsage *row = provider(usage, route);
    row.week += tokens;
    if (at >= usage.today) row.today += tokens;
}

static void quota(AgentUsage *usage, NSString *route, NSString *window, NSString *scope,
                  double used, double reset, double at) {
    if (reset <= NSDate.date.timeIntervalSince1970 || !window.length || used < 0) return;
    NSString *key = scope.length ? [NSString stringWithFormat:@"%@ %@", scope, window] : window;
    ProviderUsage *row = provider(usage, route);
    if (at <= [row.limits[key][@"at"] doubleValue]) return;
    row.limits[key] = @{@"at":@(at), @"used":@(used), @"reset":[NSDate dateWithTimeIntervalSince1970:reset],
                        @"window":window, @"scope":scope};
}

static NSString *column(sqlite3_stmt *rows, int index) {
    const unsigned char *text = sqlite3_column_text(rows, index);
    return text ? [NSString stringWithUTF8String:(const char *)text] : nil;
}

static void readDatabase(AgentUsage *usage, NSString *path, void (^readRows)(sqlite3 *db)) {
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) return;
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(path.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 500);
        readRows(db);
    } else usage.partial = YES;
    sqlite3_close(db);
}

// Keep only the latest snapshot of each allowance. A model-specific limit
// (e.g. Fable) shares the general weekly clock but not its percentage.
static void ompLimits(AgentUsage *usage, NSString *path) {
    readDatabase(usage, path, ^(sqlite3 *db) {
        const char *sql =
            "WITH latest AS (SELECT provider,window_label,used_fraction,resets_at,recorded_at,"
            " CASE WHEN lower(label) LIKE '%fable%' THEN 'Fable' WHEN lower(label) LIKE '%sonnet%' THEN 'Sonnet'"
            " WHEN lower(label) LIKE '%opus%' THEN 'Opus' ELSE '' END AS scope,"
            " row_number() OVER (PARTITION BY provider,limit_id ORDER BY recorded_at DESC) AS n"
            " FROM usage_history WHERE used_fraction IS NOT NULL AND window_label IS NOT NULL)"
            " SELECT provider,lower(window_label),used_fraction,resets_at,recorded_at,scope FROM latest WHERE n=1";
        sqlite3_stmt *rows = NULL;
        int status = sqlite3_prepare_v2(db, sql, -1, &rows, NULL);
        if (status == SQLITE_OK) {
            while ((status = sqlite3_step(rows)) == SQLITE_ROW) {
                NSString *window = column(rows, 1);
                if ([window hasPrefix:@"7 day"] || [window isEqual:@"weekly"]) window = @"Weekly";
                else if ([window hasPrefix:@"5 hour"] || [window isEqual:@"session"]) window = @"Session";
                else window = window.capitalizedString;
                quota(usage, column(rows, 0), window, column(rows, 5), 100 * sqlite3_column_double(rows, 2),
                      sqlite3_column_double(rows, 3) / 1000, sqlite3_column_double(rows, 4) / 1000);
            }
        }
        if (status != SQLITE_DONE) usage.partial = YES;
        sqlite3_finalize(rows);
    });
}

// A migration can leave the same response in either store or database.
// Prefer V2, ignore pre-fork copies, and project only billing metadata.
static void openCode(AgentUsage *usage, NSString *path, NSMutableSet *seen) {
    readDatabase(usage, path, ^(sqlite3 *db) {
        for (NSString *table in @[@"session_message", @"message"]) {
            if (sqlite3_table_column_metadata(db, NULL, table.UTF8String, "data", NULL, NULL, NULL, NULL, NULL) != SQLITE_OK) continue;
            BOOL v2 = [table isEqual:@"session_message"];
            NSString *filter = v2 ? @"m.type IN ('assistant','compaction')" : @"json_extract(m.data,'$.role')='assistant'";
            NSString *join = @"", *fork = @"";
            if (sqlite3_table_column_metadata(db, NULL, v2 ? "session_v2" : "session", v2 ? "fork_session_id" : "time_created",
                                              NULL, NULL, NULL, NULL, NULL) == SQLITE_OK) {
                join = v2 ? @"LEFT JOIN session_v2 s ON s.id=m.session_id" : @"LEFT JOIN session s ON s.id=m.session_id";
                fork = v2 ? @"AND (s.fork_session_id IS NULL OR m.time_created>=s.time_created)"
                          : @"AND (s.time_created IS NULL OR spent>=s.time_created)";
            }
            NSString *sql = [NSString stringWithFormat:
                @"SELECT m.id,coalesce(json_extract(m.data,'$.providerID'),json_extract(m.data,'$.model.providerID')),"
                 " coalesce(json_extract(m.data,'$.time.created'),m.time_created) AS spent,"
                 " coalesce(json_extract(m.data,'$.tokens.input'),0)+coalesce(json_extract(m.data,'$.tokens.output'),0)"
                 " +coalesce(json_extract(m.data,'$.tokens.reasoning'),0)+coalesce(json_extract(m.data,'$.tokens.cache.read'),0)"
                 " +coalesce(json_extract(m.data,'$.tokens.cache.write'),0) AS tokens"
                 " FROM %@ m %@ WHERE m.time_created>=?1 AND json_valid(m.data) AND %@ AND spent>=?1 AND tokens>0 %@",
                 table, join, filter, fork];
            sqlite3_stmt *rows = NULL;
            int status = sqlite3_prepare_v2(db, sql.UTF8String, -1, &rows, NULL);
            if (status == SQLITE_OK) {
                sqlite3_bind_int64(rows, 1, (sqlite3_int64)(usage.start * 1000));
                while ((status = sqlite3_step(rows)) == SQLITE_ROW) {
                    NSString *key = column(rows, 0), *route = column(rows, 1);
                    if (!route.length || !key || [seen containsObject:key]) continue;
                    [seen addObject:key];
                    countTokens(usage, route, sqlite3_column_int64(rows, 3), sqlite3_column_double(rows, 2) / 1000);
                }
            }
            if (status != SQLITE_DONE) usage.partial = YES;
            sqlite3_finalize(rows);
        }
    });
}

static double timestamp(id value, NSISO8601DateFormatter *iso, NSISO8601DateFormatter *fractional) {
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue] / 1000;
    if (![value isKindOfClass:NSString.class]) return 0;
    NSISO8601DateFormatter *formatter = [value containsString:@"."] ? fractional : iso;
    return [formatter dateFromString:value].timeIntervalSince1970;
}

static void collect(AgentUsage *usage, NSString *source, NSString *directory, NSMutableDictionary *seen) {
    BOOL codex = [source isEqual:@"codex"];
    BOOL claude = [source isEqual:@"claude"];
    if (![NSFileManager.defaultManager fileExistsAtPath:directory]) return;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    NSISO8601DateFormatter *fractional = [NSISO8601DateFormatter new];
    fractional.formatOptions = iso.formatOptions | NSISO8601DateFormatWithFractionalSeconds;
    NSURL *root = [NSURL fileURLWithPath:directory isDirectory:YES];
    NSUInteger depth = root.pathComponents.count;
    NSArray *keys = @[NSURLContentModificationDateKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
    NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:keys
        options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:^BOOL(NSURL *url, NSError *error) {
            usage.partial = YES;
            return YES;
        }];
    for (NSURL *file in files) @autoreleasepool {
        if (![file.pathExtension isEqual:@"jsonl"] && !(codex && [file.lastPathComponent hasSuffix:@".jsonl.zst"])) continue;
        if (codex && ![file.lastPathComponent hasPrefix:@"rollout-"]) continue;
        // Ignore saved tool artifacts under session trees.
        if (claude && file.pathComponents.count != depth + 2 && ![file.lastPathComponent hasPrefix:@"agent-"]) continue;
        if (!codex && !claude && file.pathComponents.count > depth + 3) continue;
        NSDictionary *attrs = [file resourceValuesForKeys:keys error:nil];
        if (![attrs[NSURLIsRegularFileKey] boolValue] || [attrs[NSURLIsSymbolicLinkKey] boolValue] ||
            [attrs[NSURLContentModificationDateKey] timeIntervalSince1970] < usage.start) continue;
        NSArray *events = counters(file, codex);
        if (!events) { usage.partial = YES; continue; }
        BOOL records = NO;
        if (codex) {
            for (NSDictionary *event in events) {
                if ([event[@"record"] boolValue]) { records = YES; break; }
            }
        }
        NSString *native = codex ? @"openai" : claude ? @"anthropic" : nil;
        NSNumber *prior = nil;
        for (NSDictionary *event in events) {
            NSString *route = [event[@"provider"] isKindOfClass:NSString.class] ? event[@"provider"] : native;
            if (codex) native = route;
            double at = timestamp(event[@"at"], iso, fractional);
            if (at < usage.start || !route.length) continue;
            if ([event[@"plan"] isKindOfClass:NSString.class] && [event[@"plan"] length]) {
                ProviderUsage *row = provider(usage, route);
                if (at > row.planAt) {
                    row.plan = event[@"plan"];
                    row.planAt = at;
                }
            }
            for (NSDictionary *limit in event[@"limits"]) {
                if (![limit[@"window_minutes"] isKindOfClass:NSNumber.class] || ![limit[@"used_percent"] isKindOfClass:NSNumber.class] ||
                    ![limit[@"resets_at"] isKindOfClass:NSNumber.class]) continue;
                int minutes = [limit[@"window_minutes"] intValue];
                if (minutes <= 0) continue;
                NSString *label = minutes == 300 ? @"Session" : minutes == 10080 ? @"Weekly" :
                                  minutes % 1440 == 0 ? [NSString stringWithFormat:@"%dd", minutes / 1440] :
                                  minutes % 60 == 0 ? [NSString stringWithFormat:@"%dh", minutes / 60] : [NSString stringWithFormat:@"%dm", minutes];
                quota(usage, route, label, @"", [limit[@"used_percent"] doubleValue], [limit[@"resets_at"] doubleValue], at);
            }
            if (codex && records != [event[@"record"] boolValue]) continue;
            if (![event[@"tokens"] isKindOfClass:NSNumber.class]) continue;
            long long tokens = [event[@"tokens"] longLongValue];
            if (tokens <= 0) continue;
            id key = event[@"key"];
            if (codex && !records) {
                if ([key isKindOfClass:NSNumber.class]) {
                    if ([key isEqual:prior]) continue;
                    prior = key;
                }
            } else if (key && key != NSNull.null && ![key isEqual:@""] && ![key isEqual:@[NSNull.null, NSNull.null]]) {
                // Claude can repeat a streaming response with a higher count.
                long long previous = [seen[key] longLongValue];
                if (previous >= tokens) continue;
                seen[key] = @(tokens);
                tokens -= previous;
            }
            countTokens(usage, route, tokens, at);
        }
    }
}

static NSArray<NSString *> *installedClients(void) {
    NSMutableArray *clients = [NSMutableArray array];
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSArray *search = [env[@"PATH"] componentsSeparatedByString:@":"];
    NSString *preferred = [NSUserDefaults.standardUserDefaults stringForKey:defaultKey];
    for (NSString *name in @[@"omp", @"pi", @"codex", @"claude", @"opencode"]) {
        for (NSString *dir in search) {
            if (!dir.isAbsolutePath) continue;
            NSString *path = [dir stringByAppendingPathComponent:name];
            if (![NSFileManager.defaultManager isExecutableFileAtPath:path]) continue;
            if ([preferred isEqual:name]) [clients insertObject:path atIndex:0];
            else [clients addObject:path];
            break;
        }
    }
    return clients;
}

static void launch(Panel *p, NSString *path) {
    NSString *home = NSHomeDirectory();
    if (Run(@[@"/usr/bin/open", @"-na", @"Ghostty", @"--args", [@"--working-directory=" stringByAppendingString:home], @"-e", path]) ||
        (Run(@[@"rex", @"run", @"-c", home, @"--", path]) && Run(@[@"/usr/bin/open", @"-a", @"Rex"]))) {
        [p close];
        return;
    }
    [p reset:@"Agents" subtitle:@"Couldn't open a terminal" icon:agentIcon];
    [p text:@"Install Ghostty or start a Rex session, then try again."];
    [p row:@"Try again" detail:path.lastPathComponent action:^{ launch(p, path); }];
    [p present];
}

static NSString *shortCount(long long n) {
    if (n < 1000) return [NSString stringWithFormat:@"%lld", n];
    if (n < 1000000) return [NSString stringWithFormat:@"%.1fK", n / 1e3];
    if (n < 1000000000) return [NSString stringWithFormat:@"%.1fM", n / 1e6];
    return [NSString stringWithFormat:@"%.1fB", n / 1e9];
}

static NSString *dateTime(NSDate *date) {
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
}

static void meterPart(NSView *parent, NSRect frame, NSColor *color) {
    NSView *part = [[NSView alloc] initWithFrame:frame];
    part.wantsLayer = YES;
    part.layer.backgroundColor = color.CGColor;
    [parent addSubview:part];
}

static void meter(Panel *p, NSString *title, NSDictionary *limit, NSArray *scoped) {
    NSDate *reset = limit[@"reset"];
    double used = [limit[@"used"] doubleValue];
    CGFloat width = p.width - 32;
    NSView *line = [NSView new];
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = Mono(11);
    label.textColor = p.muted;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.frame = NSMakeRect(6, 1, 84, 16);
    [line addSubview:label];
    CGFloat track = width - 210;
    meterPart(line, NSMakeRect(92, 7, track, 4), [p.ink colorWithAlphaComponent:.16]);
    meterPart(line, NSMakeRect(92, 7, track * MIN(1, used / 100), 4), p.accent);
    NSMutableString *tip = [NSMutableString stringWithFormat:@"%@ · %.1f%% used", title, used];
    for (NSDictionary *extra in scoped) {
        double tick = [extra[@"used"] doubleValue];
        meterPart(line, NSMakeRect(91 + track * MIN(1, tick / 100), 4, 2, 10), p.ink);
        [tip appendFormat:@"\n%@ · %.1f%% used", extra[@"scope"], tick];
    }
    [tip appendFormat:@"\nResets %@\nRecorded %@", dateTime(reset), dateTime([NSDate dateWithTimeIntervalSince1970:[limit[@"at"] doubleValue]])];
    line.toolTip = tip;
    NSTextField *detail = [NSTextField labelWithString:@""];
    detail.font = Mono(11);
    detail.textColor = p.ink;
    detail.alignment = NSTextAlignmentRight;
    detail.frame = NSMakeRect(width - 115, 1, 110, 16);
    [line addSubview:detail];
    [p add:line height:18];
    __weak NSTextField *reading = detail;
    void (^update)(NSTimer *) = ^(NSTimer *timer) {
        if (!reading) { [timer invalidate]; return; }
        int minutes = (int)ceil(reset.timeIntervalSinceNow / 60);
        if (minutes <= 0) {
            reading.stringValue = @"Reset";
            for (NSView *part in reading.superview.subviews) if (![part isKindOfClass:NSTextField.class]) part.hidden = YES;
            [timer invalidate];
            return;
        }
        NSString *left = minutes >= 1440 ? [NSString stringWithFormat:@"%dd %dh", minutes / 1440, minutes / 60 % 24] :
                         minutes >= 60 ? [NSString stringWithFormat:@"%dh %dm", minutes / 60, minutes % 60] :
                                         [NSString stringWithFormat:@"%dm", minutes];
        reading.stringValue = [NSString stringWithFormat:@"%.0f%% · in %@", used, left];
    };
    update([NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:update]);
}

static void dashboard(Panel *p, AgentUsage *usage, NSArray<NSString *> *clients);

static void chooseDefault(Panel *p, AgentUsage *usage, NSArray<NSString *> *clients) {
    [p reset:@"Default client" subtitle:@"Right-click to launch in a terminal" icon:agentIcon];
    for (NSString *path in clients) {
        [p row:path.lastPathComponent detail:path == clients.firstObject ? @"Selected" : nil action:^{
            [NSUserDefaults.standardUserDefaults setObject:path.lastPathComponent forKey:defaultKey];
            dashboard(p, usage, installedClients());
        }];
    }
    [p row:@"Back" detail:nil action:^{ dashboard(p, usage, clients); }];
    [p present];
}

static void dashboard(Panel *p, AgentUsage *usage, NSArray<NSString *> *clients) {
    long long today = 0, week = 0;
    for (ProviderUsage *row in usage.providers.allValues) {
        today += row.today;
        week += row.week;
    }
    NSString *summary = [NSString stringWithFormat:@"%@ tokens today · %@ in 7 days", shortCount(today), shortCount(week)];
    [p reset:@"Agents" subtitle:summary icon:agentIcon];
    for (NSString *name in [usage.providers.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        ProviderUsage *row = usage.providers[name];
        NSString *title = row.plan.length ? [NSString stringWithFormat:@"%@ · %@", name, row.plan.capitalizedString] : name;
        NSString *detail = row.week ? [NSString stringWithFormat:@"%@ today · %@ / 7d", shortCount(row.today), shortCount(row.week)] : nil;
        [p row:title detail:detail action:nil];
        NSArray *order = @[@"Session", @"Weekly", @"Monthly"];
        for (NSString *key in [row.limits.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            return [@([order indexOfObject:a]) compare:@([order indexOfObject:b])];
        }]) {
            NSDictionary *limit = row.limits[key];
            NSDictionary *base = row.limits[limit[@"window"]];
            if ([limit[@"scope"] length] && [base[@"reset"] isEqual:limit[@"reset"]]) continue;
            NSMutableArray *scoped = [NSMutableArray array];
            for (NSDictionary *other in row.limits.allValues) {
                if ([other[@"scope"] length] && [other[@"window"] isEqual:key] && [other[@"reset"] isEqual:limit[@"reset"]]) [scoped addObject:other];
            }
            meter(p, key, limit, scoped);
        }
    }
    if (!usage.providers.count) [p text:@"No recent provider usage or active limits found."];
    if (usage.partial) [p text:@"Some local usage couldn't be read."];
    Action refresh = ^{ ShowAgents(p); };
    Action start = ^{ launch(p, clients.firstObject); };
    if (clients.count > 1)
        [p buttons:@[@"Refresh", @">_ Launch", @"Default…"] actions:@[refresh, start, ^{ chooseDefault(p, usage, clients); }]];
    else if (clients.count)
        [p buttons:@[@"Refresh", @">_ Launch"] actions:@[refresh, start]];
    else [p row:@"Refresh" detail:@"Middle-click" action:refresh];
    [p present];
}

void ShowAgents(Panel *p) {
    NSArray *clients = installedClients();
    if ([p.button isEqual:@"right"] && clients.count) {
        launch(p, clients.firstObject);
        return;
    }
    [p reset:@"Agents" subtitle:@"Updating local usage…" icon:agentIcon];
    [p present];
    [p background:^id{
        AgentUsage *usage = [AgentUsage new];
        usage.providers = [NSMutableDictionary dictionary];
        NSCalendar *calendar = NSCalendar.currentCalendar;
        NSDate *today = [calendar startOfDayForDate:NSDate.date];
        usage.today = today.timeIntervalSince1970;
        usage.start = [calendar dateByAddingUnit:NSCalendarUnitDay value:-6 toDate:today options:0].timeIntervalSince1970;
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        NSString *omp = [env[@"OMP_AGENT_DIR"] ?: @"~/.omp/agent" stringByExpandingTildeInPath];
        NSString *pi = [env[@"PI_CODING_AGENT_DIR"] ?: @"~/.pi/agent" stringByExpandingTildeInPath];
        NSString *codex = [env[@"CODEX_HOME"] ?: @"~/.codex" stringByExpandingTildeInPath];
        NSString *claude = [env[@"CLAUDE_CONFIG_DIR"] ?: @"~/.claude" stringByExpandingTildeInPath];
        ompLimits(usage, [omp stringByAppendingPathComponent:@"agent.db"]);
        NSMutableDictionary *seen = [NSMutableDictionary dictionary];
        collect(usage, @"omp", [omp stringByAppendingPathComponent:@"sessions"], seen);
        collect(usage, @"pi", [env[@"PI_CODING_AGENT_SESSION_DIR"] ?: [pi stringByAppendingPathComponent:@"sessions"] stringByExpandingTildeInPath], seen);
        collect(usage, @"claude", [claude stringByAppendingPathComponent:@"projects"], seen);
        collect(usage, @"codex", [codex stringByAppendingPathComponent:@"sessions"], seen);
        collect(usage, @"codex", [codex stringByAppendingPathComponent:@"archived_sessions"], seen);
        NSString *data = [env[@"XDG_DATA_HOME"] ?: @"~/.local/share" stringByExpandingTildeInPath];
        NSString *root = [data stringByAppendingPathComponent:@"opencode"];
        NSString *custom = [env[@"OPENCODE_DB"] stringByExpandingTildeInPath];
        NSMutableSet *messages = [NSMutableSet set];
        for (NSString *file in custom.length ? @[custom] : @[@"opencode.db", @"opencode-stable.db"]) {
            openCode(usage, file.isAbsolutePath ? file : [root stringByAppendingPathComponent:file], messages);
        }
        return usage;
    } then:^(AgentUsage *usage) { dashboard(p, usage, clients); }];
}
