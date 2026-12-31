#import "Panel.h"
#import <CoreImage/CoreImage.h>
#import <CoreLocation/CoreLocation.h>
#import <CoreWLAN/CoreWLAN.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <arpa/inet.h>
#import <net/if.h>
#import <net/if_mib.h>
#import <sys/sysctl.h>

static NSString *band(CWChannel *channel) {
    switch (channel.channelBand) {
        case kCWChannelBand2GHz: return @"2.4 GHz";
        case kCWChannelBand5GHz: return @"5 GHz";
        case kCWChannelBand6GHz: return @"6 GHz";
        default: return @"";
    }
}

static BOOL enterprise(CWNetwork *network) {
    return [network supportsSecurity:kCWSecurityEnterprise] || [network supportsSecurity:kCWSecurityWPA3Enterprise]
        || [network supportsSecurity:kCWSecurityDynamicWEP];
}

static BOOL passwordless(CWNetwork *network) {
    return [network supportsSecurity:kCWSecurityNone] || [network supportsSecurity:kCWSecurityOWE]
        || [network supportsSecurity:kCWSecurityOWETransition];
}

static NSDictionary *configuration(NSString *key) {
    return CFBridgingRelease(SCDynamicStoreCopyValue(NULL, (__bridge CFStringRef)key));
}

// Snapshot the current route independently of the Wi-Fi radio. Ethernet and
// VPN links can be primary while Wi-Fi is connected or switched off.
@interface NetworkSnapshot : NSObject
@property(nonatomic) CWInterface *wifi;
@property(nonatomic) NSString *interface, *service, *address, *router, *ssid, *link;
@property(nonatomic) NSData *ssidData;
@property(nonatomic) NSArray<NSString *> *dns;
@property(nonatomic) BOOL enabled, associated;
@property(nonatomic) CWSecurity security;
@property(nonatomic) NSDictionary<NSData *, CWNetworkProfile *> *known;
@end

@implementation NetworkSnapshot
- (instancetype)initWithAccess:(BOOL)access {
    if (!(self = [super init])) return nil;
    NSDictionary *route = configuration(@"State:/Network/Global/IPv4");
    NSString *family = @"IPv4";
    if (!route[@"PrimaryInterface"]) {
        route = configuration(@"State:/Network/Global/IPv6");
        family = @"IPv6";
    }
    _interface = route[@"PrimaryInterface"];
    _router = route[@"Router"];
    if (_interface) {
        NSString *key = [NSString stringWithFormat:@"State:/Network/Interface/%@/%@", _interface, family];
        _address = [configuration(key)[@"Addresses"] firstObject];
        NSString *serviceKey = [NSString stringWithFormat:@"Setup:/Network/Service/%@", route[@"PrimaryService"]];
        _service = configuration(serviceKey)[@"UserDefinedName"];
        _dns = configuration(@"State:/Network/Global/DNS")[@"ServerAddresses"];
    }
    _wifi = CWWiFiClient.sharedWiFiClient.interface;
    _enabled = _wifi.powerOn;
    if (!_enabled) return self;
    _associated = _wifi.interfaceMode == kCWInterfaceModeStation;
    if (_associated) {
        _link = [NSString stringWithFormat:@"%@  ·  %ld dBm  ·  %.0f Mbps", band(_wifi.wlanChannel), _wifi.rssiValue, _wifi.transmitRate];
        if (access) {
            _ssid = _wifi.ssid;
            _ssidData = _wifi.ssidData;
            _security = _wifi.security;
        }
    }
    if (access) {
        NSMutableDictionary *known = [NSMutableDictionary dictionary];
        for (CWNetworkProfile *profile in _wifi.configuration.networkProfiles)
            if (profile.ssidData.length) known[profile.ssidData] = profile;
        _known = known;
    }
    return self;
}
@end

static BOOL saved(NetworkSnapshot *state, CWNetwork *network) {
    CWNetworkProfile *profile = state.known[network.ssidData];
    return profile && [network supportsSecurity:profile.security];
}

static NSString *savedPassword(NSData *ssid) {
    NSString *password = nil;
    OSStatus status = CWKeychainFindWiFiPassword(kCWKeychainDomainUser, ssid, &password);
    if (status == errSecItemNotFound) status = CWKeychainFindWiFiPassword(kCWKeychainDomainSystem, ssid, &password);
    return status == errSecSuccess ? password : nil;
}

static NSString *bytes(double count) {
    return [NSByteCountFormatter stringFromByteCount:(long long)count countStyle:NSByteCountFormatterCountStyleBinary];
}

static void traffic(Panel *p, NSString *interface) {
    int index = (int)if_nametoindex(interface.UTF8String);
    if (!index) return;
    NSTextField *label = [NSTextField labelWithString:@""];
    label.font = Mono(11);
    label.textColor = p.muted;
    label.maximumNumberOfLines = 2;
    [p add:label height:34];
    __weak NSTextField *target = label;
    __block uint64_t previousRx = 0, previousTx = 0;
    __block double previousTime = 0;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
        if (!target) { [timer invalidate]; return; }
        int mib[] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, index, IFDATA_GENERAL };
        struct ifmibdata sample;
        size_t length = sizeof(sample);
        if (sysctl(mib, 6, &sample, &length, NULL, 0) != 0) {
            target.stringValue = @"Traffic counters unavailable";
            [timer invalidate];
            return;
        }
        uint64_t rx = sample.ifmd_data.ifi_ibytes, tx = sample.ifmd_data.ifi_obytes;
        double now = NSProcessInfo.processInfo.systemUptime, elapsed = now - previousTime;
        NSString *rates = @"";
        if (previousTime && elapsed > 0 && rx >= previousRx && tx >= previousTx)
            rates = [NSString stringWithFormat:@"\n↓ %@/s    ↑ %@/s", bytes((rx - previousRx) / elapsed), bytes((tx - previousTx) / elapsed)];
        target.stringValue = [NSString stringWithFormat:@"↓ %@    ↑ %@%@", bytes(rx), bytes(tx), rates];
        previousRx = rx;
        previousTx = tx;
        previousTime = now;
    }];
    [timer fire];
}

static void copyRow(Panel *p, NSString *label, NSString *value) {
    if (!value.length) return;
    [p row:label detail:value action:^{
        [NSPasteboard.generalPasteboard clearContents];
        [NSPasteboard.generalPasteboard setString:value forType:NSPasteboardTypeString];
        [p notice:@"Copied to clipboard"];
    }].toolTip = @"Copy to clipboard";
}

static NSString *qrEscape(NSString *text) {
    for (NSString *character in @[@"\\", @";", @",", @":", @"\""])
        text = [text stringByReplacingOccurrencesOfString:character withString:[@"\\" stringByAppendingString:character]];
    return text;
}

// Read only the active SSID's password, and only on an explicit share request.
static NSImage *wifiQR(NetworkSnapshot *state) {
    if (![state.wifi.ssidData isEqual:state.ssidData]) return nil;
    NSString *type = @"WPA", *password = @"";
    if (state.security == kCWSecurityNone) type = @"nopass";
    else {
        if (state.security == kCWSecurityWEP) type = @"WEP";
        else if (state.security == kCWSecurityWPA3Personal) type = @"SAE";
        password = savedPassword(state.ssidData);
        if (!password.length) return nil;
    }
    NSString *payload = [NSString stringWithFormat:@"WIFI:T:%@;S:%@;P:%@;;", type, qrEscape(state.ssid), qrEscape(password)];
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:[payload dataUsingEncoding:NSUTF8StringEncoding] forKey:@"inputMessage"];
    CIImage *code = filter.outputImage;
    if (!code) return nil;
    CGRect bounds = CGRectInset(code.extent, -4, -4);
    CIImage *padded = [code imageByCompositingOverImage:[[CIImage imageWithColor:CIColor.whiteColor] imageByCroppingToRect:bounds]];
    CGFloat scale = floor(232 / bounds.size.width);
    CIImage *scaled = [padded imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CGImageRef image = [[CIContext context] createCGImage:scaled fromRect:scaled.extent];
    if (!image) return nil;
    NSImage *result = [[NSImage alloc] initWithCGImage:image size:scaled.extent.size];
    CGImageRelease(image);
    return result;
}

@interface NetworkPanel : NSObject <CLLocationManagerDelegate>
@property(nonatomic, weak) Panel *panel;
@property(nonatomic) CLLocationManager *location;
@property(nonatomic) NetworkSnapshot *state;
@property(nonatomic) NSArray<CWNetwork *> *networks;
@end

@implementation NetworkPanel

- (void)loading:(NSString *)status {
    [self.panel reset:@"Network" subtitle:status icon:@"󰤨"];
    [self.panel present];
}

- (void)failure:(NSString *)message {
    Panel *p = self.panel;
    [p reset:@"Network" subtitle:@"Could not complete the request" icon:@"󰤮"];
    [p text:message];
    [p row:@"Back to network" detail:@"" action:^{ [self refresh]; }];
    [p present];
}

- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    if (manager.authorizationStatus == kCLAuthorizationStatusNotDetermined) return;
    self.panel.yielding = NO;
    manager.delegate = nil;
    [self refresh];
}

- (BOOL)authorized {
    return self.location.authorizationStatus == kCLAuthorizationStatusAuthorized;
}

- (void)permission {
    Panel *p = self.panel;
    [p text:@"macOS needs Location Services to show Wi-Fi names and scan for nearby networks."];
    if (self.location.authorizationStatus == kCLAuthorizationStatusNotDetermined) {
        [p row:@"Allow location access" detail:@"" action:^{
            p.yielding = YES;
            [NSApp activate];
            self.location.delegate = self;
            [self.location requestWhenInUseAuthorization];
        }];
    } else {
        [p row:@"Location Services settings" detail:@"Open" action:^{
            Open(@"x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices");
        }];
    }
}

- (void)refresh {
    [self loading:@"Checking connection…"];
    BOOL access = self.authorized;
    [self.panel background:^id{ return [[NetworkSnapshot alloc] initWithAccess:access]; } then:^(NetworkSnapshot *state) {
        self.state = state;
        self.networks = nil;
        BOOL scan = access && state.enabled;
        [self renderScanning:scan error:nil];
        if (!scan) return;
        [self.panel background:^id{
            NSError *error = nil;
            NSSet *results = [state.wifi scanForNetworksWithSSID:nil error:&error];
            if (!results) return error.localizedDescription ?: @"Wi-Fi scan failed.";
            NSMutableDictionary<NSData *, CWNetwork *> *strongest = [NSMutableDictionary dictionary];
            for (CWNetwork *network in results) {
                NSData *ssid = network.ssidData;
                if (!ssid.length || !network.ssid.length || [ssid isEqual:state.ssidData]) continue;
                CWNetwork *previous = strongest[ssid];
                if (!previous || (saved(state, network) != saved(state, previous)
                    ? saved(state, network) : network.rssiValue > previous.rssiValue)) strongest[ssid] = network;
            }
            return [strongest.allValues sortedArrayUsingComparator:^NSComparisonResult(CWNetwork *a, CWNetwork *b) {
                BOOL knownA = saved(state, a), knownB = saved(state, b);
                if (knownA != knownB) return knownA ? NSOrderedAscending : NSOrderedDescending;
                return [@(b.rssiValue) compare:@(a.rssiValue)];
            }];
        } then:^(id result) {
            if ([result isKindOfClass:NSString.class]) [self renderScanning:NO error:result];
            else {
                self.networks = result;
                [self renderScanning:NO error:nil];
            }
        }];
    }];
}

- (void)renderScanning:(BOOL)scanning error:(NSString *)error {
    Panel *p = self.panel;
    NetworkSnapshot *state = self.state;
    BOOL wifiRoute = [state.interface isEqual:state.wifi.interfaceName];
    NSString *title = wifiRoute ? state.ssid ?: @"Wi-Fi" : state.service ?: state.interface ?: @"Network";
    NSString *status = state.interface ? (wifiRoute ? state.link ?: state.interface : state.interface) : @"No default route";
    [p reset:title subtitle:status icon:!state.interface ? @"󰤮" : wifiRoute ? @"󰤨" : @"󰈀"];
    p.keyHandler = ^BOOL(NSEvent *event) {
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        if ([key isEqual:@"w"] && state.wifi) [self toggle];
        else if ([key isEqual:@"r"]) [self refresh];
        else return NO;
        return YES;
    };
    if (state.interface) {
        copyRow(p, @"IP address", state.address);
        copyRow(p, @"Gateway", state.router);
        traffic(p, state.interface);
        [p row:@"DNS" detail:[state.dns componentsJoinedByString:@", "] ?: @"Automatic" action:^{ [self dns]; }];
        [p buttons:@[@"Speed test", @"Ping", @"Sign in"] actions:@[^{ [self speed]; }, ^{ [self ping]; }, ^{
            Open(@"http://captive.apple.com/hotspot-detect.html");
        }]];
    }
    if (!state.wifi) [p text:@"No Wi-Fi adapter found."];
    else [p row:state.enabled ? @"Turn Wi-Fi off" : @"Turn Wi-Fi on" detail:@"W" action:^{ [self toggle]; }];
    if (state.associated) {
        if (!wifiRoute) [p section:state.link];
        [p row:state.ssid ?: @"Wi-Fi" detail:@"Disconnect" action:^{ [self disconnect]; }];
        switch (state.security) {
            case kCWSecurityNone: case kCWSecurityWEP: case kCWSecurityPersonal: case kCWSecurityWPAPersonal:
            case kCWSecurityWPAPersonalMixed: case kCWSecurityWPA2Personal: case kCWSecurityWPA3Personal:
            case kCWSecurityWPA3Transition:
                if (state.ssid.length && state.ssidData.length)
                    [p row:@"Share Wi-Fi" detail:@"Show QR code" action:^{ [self share]; }];
                break;
            default: break;
        }
    }
    if (state.enabled) {
        if (!self.authorized) [self permission];
        else if (scanning) [p text:@"Scanning for nearby networks…"];
        else {
            [p buttons:@[@"Scan again", @"Hidden network"] actions:@[^{ [self refresh]; }, ^{ [self hidden]; }]];
            if (error) [p text:error];
            else if (!self.networks.count) [p text:@"No other networks found."];
            BOOL knownSection = NO, otherSection = NO;
            for (CWNetwork *network in self.networks) {
                BOOL known = saved(state, network);
                if (known && !knownSection) { [p section:@"Known networks"]; knownSection = YES; }
                if (!known && !otherSection) { [p section:@"Other networks"]; otherSection = YES; }
                NSString *detail = [NSString stringWithFormat:@"%@  %ld dBm", passwordless(network) ? @"Open" : @"", network.rssiValue];
                [p row:network.ssid detail:detail action:^{ [self select:network]; }].toolTip = band(network.wlanChannel);
            }
            if (knownSection) [p row:@"Forget a network…" detail:@"" action:^{ [self forget]; }];
        }
    }
    [p present];
}

- (void)change:(NSString *)message work:(NSString *(^)(void))work {
    [self loading:message];
    [self.panel background:^id{
        NSString *error = work();
        Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
        return error;
    } then:^(NSString *error) {
        if (error) [self failure:error];
        else [self refresh];
    }];
}

- (void)toggle {
    NetworkSnapshot *state = self.state;
    [self change:state.enabled ? @"Turning Wi-Fi off…" : @"Turning Wi-Fi on…" work:^NSString *{
        NSError *error = nil;
        if (![state.wifi setPower:!state.enabled error:&error]) return error.localizedDescription ?: @"Could not change Wi-Fi power.";
        return nil;
    }];
}

- (void)disconnect {
    NetworkSnapshot *state = self.state;
    [self change:@"Disconnecting…" work:^NSString *{
        if (state.ssidData && ![state.wifi.ssidData isEqual:state.ssidData]) return @"The current network changed.";
        [state.wifi disassociate];
        if (state.wifi.interfaceMode == kCWInterfaceModeStation) return @"Wi-Fi is still connected. The network may have rejoined automatically.";
        return nil;
    }];
}

- (void)forget {
    Panel *p = self.panel;
    NetworkSnapshot *state = self.state;
    [p reset:@"Forget a network" subtitle:@"Choose a saved network" icon:@"󰤨"];
    [p row:@"Back" detail:@"" action:^{ [self refresh]; }];
    for (CWNetwork *network in self.networks) {
        if (!saved(state, network)) continue;
        [p row:network.ssid detail:@"Forget…" action:^{
            [p reset:network.ssid subtitle:@"Remove from saved Wi-Fi networks?" icon:@"󰤨"];
            [p buttons:@[@"Cancel", @"Forget"] actions:@[^{ [self forget]; }, ^{
                [self change:@"Removing network…" work:^NSString *{
                    if ([state.wifi.ssidData isEqual:network.ssidData]) return @"Disconnect this network first.";
                    NSString *result = Run(@[@"networksetup", @"-removepreferredwirelessnetwork", state.wifi.interfaceName, network.ssid]);
                    if (!result) return @"Could not remove the network. Administrator access may be required.";
                    for (CWNetworkProfile *profile in state.wifi.configuration.networkProfiles)
                        if ([profile.ssidData isEqual:network.ssidData]) return @"The network is still saved.";
                    return nil;
                }];
            }]];
            [p present];
        }];
    }
    [p present];
}

- (void)hidden {
    Panel *p = self.panel;
    CWInterface *wifi = self.state.wifi;
    [p reset:@"Hidden network" subtitle:@"Enter the exact network name" icon:@"󰤨"];
    NSTextField *name = [p field:@"Network name" secure:NO submit:^(NSString *ssid) {
        NSUInteger length = [ssid lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (!length || length > 32) { [p notice:@"Network names must be 1 to 32 bytes."]; return; }
        [self loading:@"Looking for the network…"];
        [p background:^id{
            NSError *error = nil;
            NSSet *networks = [wifi scanForNetworksWithName:ssid includeHidden:YES error:&error];
            for (CWNetwork *network in networks) if ([network.ssid isEqual:ssid]) return network;
            return error.localizedDescription ?: @"That network was not found.";
        } then:^(id result) {
            if ([result isKindOfClass:CWNetwork.class]) [self select:result];
            else [self failure:result];
        }];
    }];
    [p row:@"Cancel" detail:@"" action:^{ [self refresh]; }];
    [p present];
    [name.window makeFirstResponder:name];
}

- (void)select:(CWNetwork *)network {
    if (passwordless(network) || saved(self.state, network))
        [self join:network username:nil password:nil];
    else [self credentials:network error:nil];
}

- (void)credentials:(CWNetwork *)network error:(NSString *)error {
    Panel *p = self.panel;
    [p reset:network.ssid subtitle:enterprise(network) ? @"Enterprise Wi-Fi" : @"Secured Wi-Fi" icon:@"󰤨"];
    if (error) [p text:error];
    __block __weak NSTextField *identity, *secret;
    if (enterprise(network)) {
        identity = [p field:@"Username" secure:NO submit:^(NSString *username) { [secret.window makeFirstResponder:secret]; }];
    }
    void (^submit)(NSString *) = ^(NSString *password) {
        if (!password.length || (identity && !identity.stringValue.length)) { [p notice:@"Enter your Wi-Fi credentials."]; return; }
        [self join:network username:identity.stringValue password:password];
    };
    secret = [p field:@"Password" secure:YES submit:submit];
    [p buttons:@[@"Cancel", @"Join"] actions:@[^{ [self refresh]; }, ^{ submit(secret.stringValue); }]];
    [p present];
    NSTextField *first = identity ?: secret;
    [first.window makeFirstResponder:first];
}

- (void)join:(CWNetwork *)network username:(NSString *)username password:(NSString *)password {
    Panel *p = self.panel;
    CWInterface *wifi = self.state.wifi;
    [self loading:[NSString stringWithFormat:@"Joining %@…", network.ssid]];
    p.yielding = YES;
    [p background:^id{
        NSError *error = nil;
        NSString *key = password;
        if (!key && !enterprise(network) && !passwordless(network)) {
            key = savedPassword(network.ssidData);
            if (!key.length) return @"Enter the Wi-Fi password to reconnect.";
        }
        BOOL joined = enterprise(network)
            ? [wifi associateToEnterpriseNetwork:network identity:NULL username:username password:key error:&error]
            : [wifi associateToNetwork:network password:key error:&error];
        Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
        return joined ? nil : error.localizedDescription ?: @"Could not join this network.";
    } then:^(NSString *error) {
        p.yielding = NO;
        if (!error) [self refresh];
        else if (passwordless(network)) [self failure:error];
        else [self credentials:network error:error];
    }];
}

- (void)share {
    Panel *p = self.panel;
    NetworkSnapshot *state = self.state;
    [self loading:@"Preparing Wi-Fi QR code…"];
    p.yielding = YES;
    [p background:^id{ return wifiQR(state); } then:^(NSImage *image) {
        p.yielding = NO;
        if (!image) { [self failure:@"Could not create the code. Check the connection and allow access to the saved Wi-Fi password."]; return; }
        [p reset:state.ssid subtitle:@"Scan to join this network" icon:@"󰤨"];
        NSImageView *view = [NSImageView imageViewWithImage:image];
        view.imageScaling = NSImageScaleNone;
        [p add:view height:image.size.height];
        [p row:@"Back" detail:@"" action:^{ [self refresh]; }];
        [p present];
    }];
}

- (void)dns {
    Panel *p = self.panel;
    NetworkSnapshot *state = self.state;
    [p reset:@"DNS" subtitle:state.service ?: state.interface icon:@"󰈀"];
    for (NSString *server in state.dns) copyRow(p, @"Resolver", server);
    [p row:@"Back" detail:@"" action:^{ [self refresh]; }];
    if (state.service.length) {
        [p section:@"Set DNS for this service"];
        [p row:@"Automatic" detail:@"DHCP" action:^{ [self setDNS:@[@"empty"]]; }];
        [p row:@"Cloudflare" detail:@"1.1.1.1" action:^{ [self setDNS:@[@"1.1.1.1", @"1.0.0.1"]]; }];
        [p row:@"Google" detail:@"8.8.8.8" action:^{ [self setDNS:@[@"8.8.8.8", @"8.8.4.4"]]; }];
        [p field:@"Custom IP addresses, separated by spaces" secure:NO submit:^(NSString *value) {
            NSMutableArray *servers = [NSMutableArray array];
            for (NSString *ip in [value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
                if (!ip.length) continue;
                struct in6_addr addr;
                if (inet_pton(AF_INET, ip.UTF8String, &addr) != 1 && inet_pton(AF_INET6, ip.UTF8String, &addr) != 1) {
                    [p notice:@"Enter valid IPv4 or IPv6 addresses."]; return;
                }
                [servers addObject:ip];
            }
            if (!servers.count) { [p notice:@"Enter a DNS server address."]; return; }
            [self setDNS:servers];
        }];
    }
    [p present];
}

- (void)setDNS:(NSArray *)servers {
    NSString *service = self.state.service;
    [self change:@"Changing DNS…" work:^NSString *{
        NSString *result = Run([@[@"networksetup", @"-setdnsservers", service] arrayByAddingObjectsFromArray:servers]);
        if (!result || result.length) return result.length ? result : @"Could not set DNS. Administrator access may be required.";
        return nil;
    }];
}

- (void)speed {
    Panel *p = self.panel;
    NSString *interface = self.state.interface;
    [self loading:@"Measuring download and upload speed…"];
    [p background:^id{
        NSString *output = Run(@[@"networkQuality", @"-I", interface, @"-M", @"10", @"-c"]);
        return output ? [NSJSONSerialization JSONObjectWithData:[output dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    } then:^(NSDictionary *result) {
        if (!result[@"dl_throughput"] || !result[@"ul_throughput"]) { [self failure:@"Speed test failed. Check your internet connection."]; return; }
        [p reset:@"Speed test" subtitle:interface icon:@"󰈀"];
        [p row:@"Download" detail:[NSString stringWithFormat:@"%.1f Mbps", [result[@"dl_throughput"] doubleValue] / 1e6] action:nil];
        [p row:@"Upload" detail:[NSString stringWithFormat:@"%.1f Mbps", [result[@"ul_throughput"] doubleValue] / 1e6] action:nil];
        if (result[@"base_rtt"]) [p row:@"Idle latency" detail:[NSString stringWithFormat:@"%.1f ms", [result[@"base_rtt"] doubleValue]] action:nil];
        [p buttons:@[@"Back", @"Run again"] actions:@[^{ [self refresh]; }, ^{ [self speed]; }]];
        [p present];
    }];
}

- (void)ping {
    Panel *p = self.panel;
    [self loading:@"Measuring latency and packet loss…"];
    [p background:^id{ return Run(@[@"ping", @"-n", @"-q", @"-c", @"4", @"-W", @"1000", @"1.1.1.1"]); } then:^(NSString *result) {
        [p reset:@"Ping" subtitle:@"1.1.1.1" icon:@"󰈀"];
        if (!result) [p text:@"No reply. This network may block ICMP."];
        for (NSString *line in [result componentsSeparatedByString:@"\n"]) {
            if ([line containsString:@"packet loss"]) [p text:line];
            if ([line containsString:@"min/avg/max"]) [p text:line];
        }
        [p buttons:@[@"Back", @"Run again"] actions:@[^{ [self refresh]; }, ^{ [self ping]; }]];
        [p present];
    }];
}
@end

void ShowNetwork(Panel *p) {
    static NetworkPanel *session;
    session = [NetworkPanel new];
    session.panel = p;
    session.location = [CLLocationManager new];
    [session refresh];
}
