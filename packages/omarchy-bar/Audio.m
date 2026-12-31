#import "Panel.h"
#import <CoreAudio/CoreAudio.h>
#import <AudioToolbox/AudioHardwareService.h>

static const AudioObjectPropertyScope Output = kAudioObjectPropertyScopeOutput;
static const AudioObjectPropertyScope Input = kAudioObjectPropertyScopeInput;
static const AudioObjectPropertyScope Global = kAudioObjectPropertyScopeGlobal;

static BOOL Read(AudioObjectID object, AudioObjectPropertyAddress key, void *value, UInt32 size) {
    return object && AudioObjectGetPropertyData(object, &key, 0, NULL, &size, value) == noErr;
}

static BOOL Write(AudioObjectID object, AudioObjectPropertyAddress key, const void *value, UInt32 size) {
    return object && AudioObjectSetPropertyData(object, &key, 0, NULL, size, value) == noErr;
}

static BOOL Writable(AudioObjectID object, AudioObjectPropertyAddress key) {
    Boolean writable = false;
    return AudioObjectIsPropertySettable(object, &key, &writable) == noErr && writable;
}

static UInt32 Number(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    UInt32 value = 0;
    Read(object, (AudioObjectPropertyAddress){selector, scope, 0}, &value, sizeof(value));
    return value;
}

static NSString *String(AudioObjectID object, AudioObjectPropertySelector selector) {
    CFStringRef value = NULL;
    Read(object, (AudioObjectPropertyAddress){selector, Global, 0}, &value, sizeof(value));
    return CFBridgingRelease(value);
}

static NSArray<NSNumber *> *Objects(AudioObjectPropertySelector selector) {
    AudioObjectPropertyAddress key = {selector, Global, 0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &key, 0, NULL, &size) || !size) return @[];
    AudioObjectID ids[size / sizeof(AudioObjectID)];
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &key, 0, NULL, &size, ids)) return @[];
    NSMutableArray *objects = [NSMutableArray array];
    for (NSUInteger i = 0; i < size / sizeof(AudioObjectID); i++) [objects addObject:@(ids[i])];
    return objects;
}

static AudioObjectPropertySelector DefaultKey(AudioObjectPropertyScope scope) {
    return scope == Output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice;
}

static AudioObjectID DefaultDevice(AudioObjectPropertyScope scope) {
    return Number(kAudioObjectSystemObject, DefaultKey(scope), Global);
}

static NSString *Mood(double percent, BOOL muted) {
    if (muted) return @"Muted";
    if (percent < 0) return @"Fixed output";
    int level = (int)round(percent);
    if (level >= 100) return @"Concert hall";
    if (level >= 85) return @"Party mode";
    if (level >= 70) return @"Cranked up";
    if (level >= 50) return @"Steady groove";
    if (level >= 30) return @"Easy listening";
    if (level >= 15) return @"Murmur";
    return level ? @"Whisper" : @"Silenced";
}

static NSString *DeviceIcon(NSString *name, AudioObjectPropertyScope scope) {
    for (NSString *term in @[@"headphone", @"headset", @"airpod", @"earbud", @"earphone"])
        if ([name localizedCaseInsensitiveContainsString:term]) return @"󰋋";
    if (scope == Input) return @"󰍬";
    if ([name localizedCaseInsensitiveContainsString:@"display"] || [name localizedCaseInsensitiveContainsString:@"HDMI"]) return @"󰍹";
    return @"󰓃";
}

// Use a property specifier addressed to the live PID, never an application
// launch. QuickTime exposes volume on its front document, not the application.
static NSAppleEventDescriptor *Specifier(OSType type, OSType form, NSAppleEventDescriptor *key, NSAppleEventDescriptor *container) {
    NSAppleEventDescriptor *record = [NSAppleEventDescriptor recordDescriptor];
    [record setDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:type] forKeyword:'want'];
    [record setDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:form] forKeyword:'form'];
    [record setDescriptor:key forKeyword:'seld'];
    [record setDescriptor:container forKeyword:'from'];
    return [record coerceToDescriptorType:'obj '];
}

static NSNumber *AppProperty(NSRunningApplication *app, BOOL mute, NSNumber *value) {
    if (app.terminated) return nil;
    BOOL movie = [app.bundleIdentifier isEqual:@"com.apple.QuickTimePlayerX"];
    OSType code = movie ? (mute ? 'mute' : 'volu') : (mute ? 'pMut' : 'pVol');
    NSAppleEventDescriptor *target = [NSAppleEventDescriptor descriptorWithProcessIdentifier:app.processIdentifier];
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:'core' eventID:value ? 'setd' : 'getd'
        targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    NSAppleEventDescriptor *owner = [NSAppleEventDescriptor nullDescriptor];
    if (movie) owner = Specifier('docu', 'indx', [NSAppleEventDescriptor descriptorWithInt32:1], owner);
    [event setParamDescriptor:Specifier('prop', 'prop', [NSAppleEventDescriptor descriptorWithTypeCode:code], owner) forKeyword:keyDirectObject];
    if (value) {
        NSAppleEventDescriptor *v = mute ? [NSAppleEventDescriptor descriptorWithBoolean:value.boolValue] :
            movie ? [NSAppleEventDescriptor descriptorWithDouble:value.doubleValue / 100] : [NSAppleEventDescriptor descriptorWithInt32:value.intValue];
        [event setParamDescriptor:v forKeyword:'data'];
    }
    NSAppleEventDescriptor *reply = [event sendEventWithOptions:NSAppleEventSendDefaultOptions timeout:5 error:NULL];
    if (!reply || [reply paramDescriptorForKeyword:keyErrorNumber].int32Value) return nil;
    if (value) return value;
    NSAppleEventDescriptor *result = [reply paramDescriptorForKeyword:keyDirectObject];
    if (!result) return nil;
    return mute ? @(result.booleanValue) : @(result.doubleValue * (movie ? 100 : 1));
}

@interface AudioChannel : NSObject
@property(nonatomic) AudioObjectID device;
@property(nonatomic) NSString *name, *restoreKey;
@property(nonatomic, copy) NSNumber *(^level)(NSNumber *value);
@property(nonatomic, copy) NSNumber *(^mute)(NSNumber *value);
@property(nonatomic) double percent;
@property(nonatomic) BOOL muted;
@property(nonatomic, weak) NSSlider *slider;
@property(nonatomic, weak) NSButton *toggle;
@property(atomic) NSInteger requested;
@property(nonatomic) BOOL writing;
@end

@implementation AudioChannel
- (void)readValues {
    NSNumber *volume = self.level ? self.level(nil) : nil;
    self.percent = volume ? round(volume.doubleValue) : -1;
    if (!volume) self.level = nil;
    NSNumber *mute = self.mute ? self.mute(nil) : nil;
    if (!mute) self.mute = nil;
    self.muted = mute ? mute.boolValue : self.percent == 0;
}
- (BOOL)setSilenced:(BOOL)mute {
    if (self.muted == mute) return YES;
    if (self.mute) return self.mute(@(mute)) != nil;
    if (!self.level || !self.restoreKey) return NO;
    // Spotify and some gain-only devices have no mute bit. Never raise an
    // unknown zero level: restore only a level this control actually saved.
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSNumber *restore = [defaults objectForKey:self.restoreKey];
    if (!mute && !restore) return NO;
    if (!self.level(mute ? @0 : restore)) return NO;
    if (mute) [defaults setDouble:self.percent forKey:self.restoreKey];
    else [defaults removeObjectForKey:self.restoreKey];
    return YES;
}
- (BOOL)canToggle {
    return self.mute || (self.level && self.restoreKey && (!self.muted || [NSUserDefaults.standardUserDefaults objectForKey:self.restoreKey]));
}
@end

static BOOL ToggleChannels(NSArray<AudioChannel *> *channels) {
    BOOL mute = NO, attempted = NO, ok = YES;
    for (AudioChannel *channel in channels) if (channel.canToggle && !channel.muted) mute = YES;
    for (AudioChannel *channel in channels) {
        if (!channel.canToggle) continue;
        attempted = YES;
        if (![channel setSilenced:mute]) ok = NO;
    }
    if (attempted) Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
    return ok && attempted;
}

static NSDictionary<NSString *, NSString *> *DisplayOutputs(void) {
    UInt32 transport = Number(DefaultDevice(Output), kAudioDevicePropertyTransportType, Global);
    if (transport != kAudioDeviceTransportTypeHDMI && transport != kAudioDeviceTransportTypeDisplayPort) return nil;
    if (![NSRunningApplication runningApplicationsWithBundleIdentifier:@"pro.betterdisplay.BetterDisplay"].count) return nil;
    NSMutableDictionary *screens = [NSMutableDictionary dictionary];
    for (NSScreen *screen in NSScreen.screens)
        screens[screen.localizedName] = screens[screen.localizedName] ? @"" : [NSString stringWithFormat:@"-displayID=%@", screen.deviceDescription[@"NSScreenNumber"]];
    return screens;
}

static NSString *DisplayAudio(NSString *display, NSString *operation, NSString *argument) {
    return Run(@[@"/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay", operation, display, argument]);
}

static AudioChannel *Hardware(AudioObjectPropertyScope scope, NSDictionary<NSString *, NSString *> *screens) {
    AudioObjectID device = DefaultDevice(scope);
    AudioChannel *channel = [AudioChannel new];
    channel.device = device;
    channel.name = String(device, kAudioObjectPropertyName);
    NSString *uid = String(device, kAudioDevicePropertyDeviceUID);
    if (uid) channel.restoreKey = [NSString stringWithFormat:@"audio.restore.%u.%@", scope, uid];
    AudioObjectPropertyAddress volume = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope, 0};
    if (!Writable(device, volume)) volume.mSelector = kAudioDevicePropertyVolumeScalar;
    if (Writable(device, volume)) {
        channel.level = ^NSNumber *(NSNumber *value) {
            Float32 n = value.floatValue / 100;
            if (value) return Write(device, volume, &n, sizeof(n)) ? value : nil;
            return Read(device, volume, &n, sizeof(n)) ? @(n * 100) : nil;
        };
    }
    AudioObjectPropertyAddress mute = {kAudioDevicePropertyMute, scope, 0};
    if (Writable(device, mute)) {
        channel.mute = ^NSNumber *(NSNumber *value) {
            UInt32 n = value.boolValue;
            if (value) return Write(device, mute, &n, sizeof(n)) ? value : nil;
            return Read(device, mute, &n, sizeof(n)) ? @(n) : nil;
        };
    }
    // HDMI/DisplayPort devices often have no HAL volume. Only use DDC when a
    // single screen matches the selected output, never the focused display.
    NSString *display = channel.name ? screens[channel.name] : nil;
    if (scope == Output && !channel.level && display.length) {
        channel.level = ^NSNumber *(NSNumber *value) {
            if (value) return DisplayAudio(display, @"set", [NSString stringWithFormat:@"-volume=%@%%", value]) ? value : nil;
            NSString *s = DisplayAudio(display, @"get", @"-volume");
            return s.length ? @(s.doubleValue * 100) : nil;
        };
        if (!channel.mute) channel.mute = ^NSNumber *(NSNumber *value) {
            if (value) return DisplayAudio(display, @"set", value.boolValue ? @"-mute=on" : @"-mute=off") ? value : nil;
            NSString *s = DisplayAudio(display, @"get", @"-mute");
            return [s isEqual:@"off"] ? @NO : [s isEqual:@"on"] ? @YES : nil;
        };
    }
    [channel readValues];
    return channel;
}

static NSArray<NSRunningApplication *> *Players(void) {
    NSMutableArray *players = [NSMutableArray array];
    for (NSString *bundle in @[@"com.spotify.client", @"com.apple.Music", @"com.apple.TV", @"com.apple.QuickTimePlayerX"])
        [players addObjectsFromArray:[NSRunningApplication runningApplicationsWithBundleIdentifier:bundle]];
    return players;
}

static NSSet<NSString *> *Playback(void) {
    NSMutableSet *names = [NSMutableSet set];
    for (NSNumber *number in Objects(kAudioHardwarePropertyProcessObjectList)) {
        AudioObjectID process = number.unsignedIntValue;
        if (!Number(process, kAudioProcessPropertyIsRunningOutput, Global)) continue;
        pid_t pid = Number(process, kAudioProcessPropertyPID, Global);
        NSString *name = [NSRunningApplication runningApplicationWithProcessIdentifier:pid].localizedName;
        if (name.length) [names addObject:name];
    }
    return names;
}

@interface Mixer : NSObject
@property(nonatomic, weak) Panel *panel;
@property(nonatomic) NSArray<AudioChannel *> *channels;
@property(nonatomic) NSArray<NSNumber *> *devices;
@property(nonatomic) NSRunningApplication *player;
@property(nonatomic) NSSet<NSString *> *playback;
@property(nonatomic) NSArray<NSRunningApplication *> *players;
@property(nonatomic) NSString *mood;
@property(nonatomic) NSTimer *timer;
@property(nonatomic) BOOL reading;
@end

@implementation Mixer
- (void)adjust:(AudioChannel *)channel value:(double)value {
    channel.requested = lround(value);
    if (channel.writing) return;
    channel.writing = YES;
    [self.panel background:^id{
        NSInteger next;
        NSNumber *actual;
        do {
            next = channel.requested;
            actual = channel.level(@(next));
        } while (next != channel.requested);
        return actual;
    } then:^(NSNumber *actual) {
        channel.writing = NO;
        if (!actual) { [self.panel notice:@"Could not set the volume."]; return; }
        if (actual.integerValue != channel.requested) { [self adjust:channel value:channel.requested]; return; }
        channel.percent = actual.doubleValue;
        if (!channel.mute && channel.restoreKey) [NSUserDefaults.standardUserDefaults removeObjectForKey:channel.restoreKey];
    }];
}
- (void)toggle:(NSArray<AudioChannel *> *)channels {
    [self.panel background:^id{ return @(ToggleChannels(channels)); } then:^(NSNumber *success) {
        if (!success.boolValue) [self.panel notice:@"This device could not change mute state."];
        else [self load];
    }];
}
- (void)rightClick:(NSClickGestureRecognizer *)gesture {
    for (AudioChannel *channel in self.channels)
        if (channel.slider == gesture.view && channel.canToggle) { [self toggle:@[channel]]; break; }
}
- (void)addChannel:(AudioChannel *)channel label:(NSString *)label {
    Panel *p = self.panel;
    if (channel.level) {
        channel.slider = [p slider:label value:channel.percent change:^(double value) { [self adjust:channel value:value]; }];
        channel.slider.alphaValue = channel.muted ? 0.55 : 1;
        NSClickGestureRecognizer *right = [[NSClickGestureRecognizer alloc] initWithTarget:self action:@selector(rightClick:)];
        right.buttonMask = 2;
        [channel.slider addGestureRecognizer:right];
    } else [p row:label detail:@"Fixed level" action:nil];
    if (channel.canToggle) {
        NSString *action = channel.muted ? @"Unmute" : @"Mute";
        if (!channel.mute) action = channel.muted ? @"Restore level" : @"Set level to zero";
        channel.toggle = [p row:action detail:channel.name action:^{ [self toggle:@[channel]]; }];
    }
}
- (void)addDevices:(AudioObjectPropertyScope)scope channel:(AudioChannel *)channel {
    for (NSNumber *number in self.devices) {
        AudioObjectID device = number.unsignedIntValue;
        if (device != channel.device && (!Number(device, kAudioDevicePropertyDeviceIsAlive, Global) ||
            !Number(device, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope))) continue;
        NSString *name = String(device, kAudioObjectPropertyName);
        if (!name) continue;
        NSString *label = [NSString stringWithFormat:@"%@  %@", DeviceIcon(name, scope), name];
        NSString *uid = String(device, kAudioDevicePropertyDeviceUID);
        NSButton *row = [self.panel row:label detail:device == channel.device ? @"Selected" : @"" action:^{
            if (device == channel.device) return;
            [self.panel background:^id{
                AudioObjectPropertyAddress key = {DefaultKey(scope), Global, 0};
                if (![uid isEqual:String(device, kAudioDevicePropertyDeviceUID)] || !Write(kAudioObjectSystemObject, key, &device, sizeof(device))) return @NO;
                Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
                return @YES;
            } then:^(NSNumber *ok) {
                if (ok.boolValue) [self load];
                else [self.panel notice:@"That audio device is no longer available."];
            }];
        }];
        row.tag = scope;
    }
}
- (void)watch {
    __weak Mixer *weak = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        Mixer *mixer = weak;
        if (!mixer) { [timer invalidate]; return; }
        if (mixer.reading || NSEvent.pressedMouseButtons) return;
        for (AudioChannel *channel in mixer.channels) if (channel.writing) return;
        mixer.reading = YES;
        NSArray<AudioChannel *> *channels = mixer.channels;
        [mixer.panel background:^id{
            if (!mixer.player && (DefaultDevice(Output) != channels[0].device || DefaultDevice(Input) != channels[1].device ||
                ![mixer.devices isEqual:Objects(kAudioHardwarePropertyDevices)] ||
                ![mixer.playback isEqual:Playback()] || ![mixer.players isEqual:Players()])) return nil;
            NSMutableArray *values = [NSMutableArray array];
            for (AudioChannel *channel in channels) {
                NSNumber *volume = channel.level ? channel.level(nil) : @(-1);
                NSNumber *mute = channel.mute ? channel.mute(nil) : @(volume.doubleValue == 0);
                if (!volume || !mute) return nil;
                [values addObject:@[volume, mute]];
            }
            return values;
        } then:^(NSArray *values) {
            mixer.reading = NO;
            if (NSEvent.pressedMouseButtons) return;
            if (!values) { [mixer load]; return; }
            NSUInteger i = 0;
            for (AudioChannel *channel in channels) {
                NSArray *pair = values[i++];
                if (channel.writing) continue;
                if (channel.muted != [pair[1] boolValue]) { [mixer load]; return; }
                channel.percent = round([pair[0] doubleValue]);
                channel.slider.doubleValue = channel.percent;
            }
            AudioChannel *output = channels.firstObject;
            if (![mixer.mood isEqual:Mood(output.percent, output.muted)]) {
                [mixer.timer invalidate];
                [mixer render];
            }
        }];
    }];
}
- (void)render {
    Panel *p = self.panel;
    AudioChannel *output = self.channels.firstObject;
    NSString *icon = output.muted || output.percent == 0 ? @"" : output.percent >= 67 ? @"" : output.percent >= 34 ? @"" : @"";
    self.mood = Mood(output.percent, output.muted);
    [p reset:self.player ? self.player.localizedName : @"Audio" subtitle:self.mood icon:icon];
    if (self.player) {
        if (output.level) [self addChannel:output label:@"Volume"];
        else [p text:@"Could not read the player volume. Check Automation permissions and make sure media is open."];
        [p row:@"Back" detail:@"Audio" action:^{ self.player = nil; [self load]; }];
    } else {
        AudioChannel *input = self.channels.lastObject;
        BOOL any = (output.canToggle && !output.muted) || (input.canToggle && !input.muted);
        if (output.canToggle || input.canToggle)
            [p row:any ? @"Mute all" : @"Unmute all" detail:output.canToggle && input.canToggle ? @"Output + input" : output.canToggle ? @"Output" : @"Input"
                action:^{ [self toggle:self.channels]; }];
        for (AudioChannel *channel in self.channels) {
            BOOL out = channel == output;
            [p section:out ? @"Output" : @"Input"];
            if (channel.device) [self addChannel:channel label:out ? @"Volume" : @"Microphone gain"];
            else [p text:out ? @"No output device" : @"No input device"];
            [self addDevices:out ? Output : Input channel:channel];
        }
        NSMutableSet *playback = [self.playback mutableCopy];
        if (self.players.count || playback.count) [p section:@"Sources"];
        for (NSRunningApplication *app in self.players) {
            NSString *name = app.localizedName ?: app.bundleIdentifier;
            if (!name) continue;
            [playback removeObject:name];
            [p row:name detail:@"Allow volume control" action:^{ self.player = app; [self load]; }];
        }
        for (NSString *name in [playback.allObjects sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
            [p row:name detail:@"Playing" action:nil];
    }
    p.keyHandler = ^BOOL(NSEvent *event) {
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        BOOL m = [key isEqual:@"m"];
        if (!m && event.keyCode != 36 && event.keyCode != 76 && ![key isEqual:@" "]) return NO;
        NSResponder *focus = event.window.firstResponder;
        for (AudioChannel *channel in self.channels) {
            BOOL selected = focus == channel.slider || (m && focus == channel.toggle);
            if (m && [focus isKindOfClass:NSButton.class] && [(NSButton *)focus tag] == (channel == output ? Output : Input)) selected = YES;
            if (selected && channel.canToggle) { [self toggle:@[channel]]; return YES; }
        }
        return NO;
    };
    [p present];
    if (output.slider) [output.slider.window makeFirstResponder:output.slider];
    if (!self.player || output.level) [self watch];
}
- (void)load {
    [self.timer invalidate];
    self.reading = NO;
    Panel *p = self.panel;
    NSRunningApplication *player = self.player;
    [p reset:@"Audio" subtitle:player ? player.localizedName : @"Reading devices…" icon:@""];
    [p present];
    p.yielding = player != nil;
    NSDictionary *screens = player ? nil : DisplayOutputs();
    [p background:^id{
        if (player) {
            AudioChannel *app = [AudioChannel new];
            app.name = player.localizedName;
            app.restoreKey = [@"audio.restore." stringByAppendingString:player.bundleIdentifier];
            app.level = ^NSNumber *(NSNumber *value) { return AppProperty(player, NO, value); };
            if (![player.bundleIdentifier isEqual:@"com.spotify.client"])
                app.mute = ^NSNumber *(NSNumber *value) { return AppProperty(player, YES, value); };
            [app readValues];
            return @[app];
        }
        self.devices = Objects(kAudioHardwarePropertyDevices);
        self.playback = Playback();
        self.players = Players();
        return @[Hardware(Output, screens), Hardware(Input, nil)];
    } then:^(NSArray *channels) {
        p.yielding = NO;
        self.channels = channels;
        [self render];
    }];
}
@end

void ShowAudio(Panel *p) {
    BOOL right = [p.button isEqual:@"right"];
    if (!right && ![p.button isEqual:@"scroll"]) {
        Mixer *mixer = [Mixer new];
        mixer.panel = p;
        [mixer load];
        return;
    }
    NSDictionary *screens = DisplayOutputs();
    if (!screens.count) {
        AudioChannel *output = Hardware(Output, nil);
        if (right) {
            if (!ToggleChannels(@[output, Hardware(Input, nil)])) [p notice:@"This device could not change mute state."];
        } else {
            NSNumber *volume = output.level ? output.level(@(MAX(0, MIN(100, output.percent + p.delta * 5)))) : nil;
            if (volume) [p osd:@"Volume" percent:volume.doubleValue];
            else [p notice:@"The output device has no adjustable volume."];
        }
        return;
    }
    [p reset:@"Audio" subtitle:right ? @"Toggling mute…" : @"Adjusting volume…" icon:@""];
    [p present];
    NSInteger delta = p.delta;
    [p background:^id{
        AudioChannel *output = Hardware(Output, screens);
        if (right) return @(ToggleChannels(@[output, Hardware(Input, screens)]));
        if (!output.level) return nil;
        return output.level(@(MAX(0, MIN(100, output.percent + delta * 5))));
    } then:^(id result) {
        if (right) {
            if ([result boolValue]) [p close];
            else [p notice:@"This device could not change mute state."];
        } else if (result) [p osd:@"Volume" percent:[result doubleValue]];
        else [p notice:@"The output device has no adjustable volume."];
    }];
}
