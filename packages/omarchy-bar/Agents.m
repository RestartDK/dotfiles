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
    "{at: ($m.timestamp // $e.timestamp), model: $m.model, "
    " key: (if $m.id then [$m.id,$e.requestId] else $m.responseId end), "
    " tokens: (.totalTokens // ((.input // .input_tokens // 0) + (.output // .output_tokens // 0) + "
    " (.cacheRead // .cache_read_input_tokens // 0) + (.cacheWrite // .cache_creation_input_tokens // 0)))}]";

// Codex can report both token_count and token_usage_record for each request.
// Prefer records when present. Its input already includes cached tokens.
static NSString *const codexCounters =
    @"[inputs | select(contains(\"\\\"token_count\\\"\") or contains(\"\\\"token_usage_record\\\"\") or "
    "contains(\"\\\"turn_context\\\"\") or contains(\"\\\"thread_settings_applied\\\"\")) | fromjson? | objects | "
    ". as $e | .payload | objects | "
    "if $e.type == \"turn_context\" then {model:(.model // .model_slug)} "
    "elif .type == \"thread_settings_applied\" then {model:(.thread_settings.model // .thread_settings.collaboration_mode.settings.model)} "
    "elif $e.type == \"token_usage_record\" or .type == \"token_count\" then "
    "($e.type == \"token_usage_record\") as $record | "
    "(if $record then .usage else .info.last_token_usage end) as $u | "
    "{at:$e.timestamp, record:$record, model:.model, "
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

@interface Totals : NSObject
@property long long today, week;
@end
@implementation Totals
@end

@interface AgentUsage : Totals
@property NSString *name, *path;
@property NSMutableDictionary<NSString *, Totals *> *models;
@property NSMutableDictionary<NSString *, NSDictionary *> *limits;
@property BOOL partial;
@end
@implementation AgentUsage
@end

static void quota(AgentUsage *agent, NSString *window, double used, double reset, double at) {
    if (reset <= NSDate.date.timeIntervalSince1970 || !window.length || used < 0 ||
        at <= [agent.limits[window][@"at"] doubleValue]) return;
    agent.limits[window] = @{@"at":@(at), @"used":@(used), @"reset":[NSDate dateWithTimeIntervalSince1970:reset]};
}

// OMP stores hourly quota snapshots separately from token counts. Never
// request live provider data or select account and credential fields.
static void ompLimits(AgentUsage *agent, NSString *directory, double since) {
    NSString *path = [directory.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"agent.db"];
    sqlite3 *db = NULL;
    sqlite3_stmt *rows = NULL;
    const char *sql = "SELECT provider,window_label,used_fraction,resets_at,recorded_at FROM usage_history "
                      "WHERE recorded_at>=? AND window_label IS NOT NULL AND used_fraction IS NOT NULL AND resets_at IS NOT NULL";
    if (sqlite3_open_v2(path.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK &&
        sqlite3_prepare_v2(db, sql, -1, &rows, NULL) == SQLITE_OK) {
        sqlite3_bind_int64(rows, 1, (sqlite3_int64)(since * 1000));
        while (sqlite3_step(rows) == SQLITE_ROW) {
            NSString *window = [NSString stringWithFormat:@"%s · %s", sqlite3_column_text(rows, 0), sqlite3_column_text(rows, 1)];
            quota(agent, window, 100 * sqlite3_column_double(rows, 2), sqlite3_column_double(rows, 3) / 1000,
                  sqlite3_column_double(rows, 4) / 1000);
        }
    }
    sqlite3_finalize(rows);
    sqlite3_close(db);
}

static double timestamp(id value, NSISO8601DateFormatter *iso, NSISO8601DateFormatter *fractional) {
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue] / 1000;
    if (![value isKindOfClass:NSString.class]) return 0;
    NSISO8601DateFormatter *formatter = [value containsString:@"."] ? fractional : iso;
    return [formatter dateFromString:value].timeIntervalSince1970;
}

static void collect(AgentUsage *agent, NSString *directory, double start, double today) {
    BOOL codex = [agent.name isEqual:@"codex"];
    BOOL claude = [agent.name isEqual:@"claude"];
    if ([agent.name isEqual:@"omp"]) ompLimits(agent, directory, start);
    if (![NSFileManager.defaultManager fileExistsAtPath:directory]) return;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    NSISO8601DateFormatter *fractional = [NSISO8601DateFormatter new];
    fractional.formatOptions = iso.formatOptions | NSISO8601DateFormatWithFractionalSeconds;
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    NSURL *root = [NSURL fileURLWithPath:directory isDirectory:YES];
    NSUInteger depth = root.pathComponents.count;
    NSArray *keys = @[NSURLContentModificationDateKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
    NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:keys
        options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:^BOOL(NSURL *url, NSError *error) {
            agent.partial = YES;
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
            [attrs[NSURLContentModificationDateKey] timeIntervalSince1970] < start) continue;
        NSArray *events = counters(file, codex);
        if (!events) { agent.partial = YES; continue; }
        BOOL records = NO;
        if (codex) {
            for (NSDictionary *event in events) {
                if ([event[@"record"] boolValue]) { records = YES; break; }
            }
        }
        NSString *model = @"Unknown model";
        NSNumber *prior = nil;
        for (NSDictionary *event in events) {
            if ([event[@"model"] isKindOfClass:NSString.class] && [event[@"model"] length]) model = event[@"model"];
            double at = timestamp(event[@"at"], iso, fractional);
            if (at < start) continue;
            for (NSDictionary *limit in event[@"limits"]) {
                if (![limit[@"window_minutes"] isKindOfClass:NSNumber.class] || ![limit[@"used_percent"] isKindOfClass:NSNumber.class] ||
                    ![limit[@"resets_at"] isKindOfClass:NSNumber.class]) continue;
                int minutes = [limit[@"window_minutes"] intValue];
                NSString *label = minutes % 1440 == 0 ? [NSString stringWithFormat:@"%dd", minutes / 1440] :
                                  minutes % 60 == 0 ? [NSString stringWithFormat:@"%dh", minutes / 60] : [NSString stringWithFormat:@"%dm", minutes];
                quota(agent, label, [limit[@"used_percent"] doubleValue], [limit[@"resets_at"] doubleValue], at);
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
            Totals *counts = agent.models[model];
            if (!counts) agent.models[model] = counts = [Totals new];
            counts.week += tokens;
            agent.week += tokens;
            if (at >= today) {
                counts.today += tokens;
                agent.today += tokens;
            }
        }
    }
}

static NSArray<AgentUsage *> *installedAgents(void) {
    NSMutableArray *agents = [NSMutableArray array];
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSArray *search = [env[@"PATH"] componentsSeparatedByString:@":"];
    NSString *preferred = [NSUserDefaults.standardUserDefaults stringForKey:defaultKey];
    for (NSString *name in @[@"omp", @"pi", @"codex", @"claude"]) {
        for (NSString *dir in search) {
            if (!dir.isAbsolutePath) continue;
            NSString *path = [dir stringByAppendingPathComponent:name];
            if (![NSFileManager.defaultManager isExecutableFileAtPath:path]) continue;
            AgentUsage *agent = [AgentUsage new];
            agent.name = name;
            agent.path = path;
            agent.models = [NSMutableDictionary dictionary];
            agent.limits = [NSMutableDictionary dictionary];
            if ([preferred isEqual:name]) [agents insertObject:agent atIndex:0];
            else [agents addObject:agent];
            break;
        }
    }
    return agents;
}

static void launch(Panel *p, AgentUsage *agent) {
    NSString *home = NSHomeDirectory();
    if (Run(@[@"/usr/bin/open", @"-na", @"Ghostty", @"--args", [@"--working-directory=" stringByAppendingString:home], @"-e", agent.path]) ||
        (Run(@[@"rex", @"run", @"-c", home, @"--", agent.path]) && Run(@[@"/usr/bin/open", @"-a", @"Rex"]))) {
        [p close];
        return;
    }
    [p reset:@"Agents" subtitle:@"Couldn't open a terminal" icon:agentIcon];
    [p text:@"Install Ghostty or start a Rex session, then try again."];
    [p row:@"Try again" detail:agent.name action:^{ launch(p, agent); }];
    [p present];
}

static NSString *shortCount(long long n) {
    if (n < 1000) return [NSString stringWithFormat:@"%lld", n];
    if (n < 1000000) return [NSString stringWithFormat:@"%.1fK", n / 1e3];
    if (n < 1000000000) return [NSString stringWithFormat:@"%.1fM", n / 1e6];
    return [NSString stringWithFormat:@"%.1fB", n / 1e9];
}

static NSString *pair(Totals *counts) {
    return [NSString stringWithFormat:@"%@ / %@", shortCount(counts.today), shortCount(counts.week)];
}

static void dashboard(Panel *p, NSArray<AgentUsage *> *agents);

static void chooseDefault(Panel *p, NSArray<AgentUsage *> *agents) {
    [p reset:@"Default agent" subtitle:@"Right-click launches this agent" icon:agentIcon];
    for (AgentUsage *agent in agents) {
        [p row:agent.name detail:agent == agents.firstObject ? @"Selected" : nil action:^{
            [NSUserDefaults.standardUserDefaults setObject:agent.name forKey:defaultKey];
            NSMutableArray *reordered = [agents mutableCopy];
            [reordered removeObject:agent];
            [reordered insertObject:agent atIndex:0];
            dashboard(p, reordered);
        }];
    }
    [p row:@"Back" detail:nil action:^{ dashboard(p, agents); }];
    [p present];
}

static void dashboard(Panel *p, NSArray<AgentUsage *> *agents) {
    Totals *all = [Totals new];
    NSMutableDictionary<NSString *, Totals *> *models = [NSMutableDictionary dictionary];
    for (AgentUsage *agent in agents) {
        all.today += agent.today;
        all.week += agent.week;
        for (NSString *name in agent.models) {
            Totals *total = models[name];
            if (!total) models[name] = total = [Totals new];
            total.today += agent.models[name].today;
            total.week += agent.models[name].week;
        }
    }
    NSString *summary = [NSString stringWithFormat:@"%@ today · %@ in 7 days", shortCount(all.today), shortCount(all.week)];
    [p reset:@"Agents" subtitle:summary icon:agentIcon];
    [p section:@"Launch · Tokens today / 7 days"];
    for (AgentUsage *agent in agents) {
        NSString *name = agent == agents.firstObject ? [@"★ " stringByAppendingString:agent.name] : agent.name;
        [p row:name detail:agent.week ? pair(agent) : @"No recent usage" action:^{ launch(p, agent); }];
        if (agent.partial) [p text:@"Some local usage couldn't be read."];
        for (NSString *window in [agent.limits.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            NSDictionary *limit = agent.limits[window];
            NSString *date = [NSDateFormatter localizedStringFromDate:limit[@"reset"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
            NSString *detail = [NSString stringWithFormat:@"%.0f%% used · %@", [limit[@"used"] doubleValue], date];
            NSButton *row = [p row:window detail:detail action:nil];
            NSDate *sample = [NSDate dateWithTimeIntervalSince1970:[limit[@"at"] doubleValue]];
            NSString *recorded = [NSDateFormatter localizedStringFromDate:sample dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
            row.toolTip = [NSString stringWithFormat:@"%@ · Recorded %@ · Resets %@", window, recorded, date];
        }
    }
    if (models.count) {
        [p section:@"By model · Today / 7 days"];
        for (NSString *name in [models keysSortedByValueUsingComparator:^NSComparisonResult(Totals *a, Totals *b) {
            return [@(b.week) compare:@(a.week)];
        }]) {
            [p row:name detail:pair(models[name]) action:^{
                [p reset:@"Model usage" subtitle:name icon:agentIcon];
                [p section:@"Tokens today / 7 days"];
                for (AgentUsage *agent in agents) {
                    if (agent.models[name]) [p row:agent.name detail:pair(agent.models[name]) action:^{ launch(p, agent); }];
                }
                [p row:@"Back" detail:nil action:^{ dashboard(p, agents); }];
                [p present];
            }];
        }
    }
    if (!agents.count) [p text:@"No omp, pi, codex or claude executable found on PATH."];
    else [p text:@"Local token counts include cache reads and writes."];
    [p row:@"Refresh" detail:@"Middle-click" action:^{ ShowAgents(p); }];
    if (agents.count > 1) [p row:@"Default agent" detail:agents.firstObject.name action:^{ chooseDefault(p, agents); }];
    [p present];
}

void ShowAgents(Panel *p) {
    NSArray<AgentUsage *> *agents = installedAgents();
    if ([p.button isEqual:@"right"] && agents.count) {
        launch(p, agents.firstObject);
        return;
    }
    [p reset:@"Agents" subtitle:@"Updating local usage…" icon:agentIcon];
    [p present];
    [p background:^id{
        NSCalendar *calendar = NSCalendar.currentCalendar;
        NSDate *today = [calendar startOfDayForDate:NSDate.date];
        NSDate *start = [calendar dateByAddingUnit:NSCalendarUnitDay value:-6 toDate:today options:0];
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        NSDictionary *roots = @{@"omp":env[@"OMP_AGENT_DIR"] ?: @"~/.omp/agent", @"pi":env[@"PI_CODING_AGENT_DIR"] ?: @"~/.pi/agent",
                                @"codex":env[@"CODEX_HOME"] ?: @"~/.codex", @"claude":env[@"CLAUDE_CONFIG_DIR"] ?: @"~/.claude"};
        for (AgentUsage *agent in agents) {
            NSString *leaf = [agent.name isEqual:@"claude"] ? @"projects" : @"sessions";
            NSString *root = [roots[agent.name] stringByExpandingTildeInPath];
            collect(agent, [root stringByAppendingPathComponent:leaf], start.timeIntervalSince1970, today.timeIntervalSince1970);
        }
        return agents;
    } then:^(NSArray *result) { dashboard(p, result); }];
}
