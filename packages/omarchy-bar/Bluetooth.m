#import "Panel.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import <IOBluetooth/IOBluetooth.h>

@interface BluetoothPanel : NSObject <CBCentralManagerDelegate, IOBluetoothDeviceInquiryDelegate, IOBluetoothDevicePairDelegate>
@property(nonatomic, weak) Panel *panel;
@property(nonatomic) CBCentralManager *authorization;
@property(nonatomic) IOBluetoothDeviceInquiry *inquiry;
@property(nonatomic) IOBluetoothDevicePair *pair;
@property(nonatomic) NSArray<IOBluetoothDevice *> *paired;
@property(nonatomic) NSArray<IOBluetoothDevice *> *nearby;
@property(nonatomic) BOOL enabled;
@end

static NSArray *sortedDevices(NSArray *devices) {
    return [devices sortedArrayUsingComparator:^NSComparisonResult(IOBluetoothDevice *a, IOBluetoothDevice *b) {
        NSComparisonResult order = [a.nameOrAddress localizedStandardCompare:b.nameOrAddress];
        return order ?: [a.addressString compare:b.addressString];
    }];
}

static NSString *setBluetoothPower(NSString *state) {
    if (!Run(@[@"blueutil", @"--power", state])) return @"Could not change Bluetooth power. Check Bluetooth access.";
    Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
    return nil;
}

static NSString *connectDevice(IOBluetoothDevice *device) {
    NSString *address = device.addressString;
    if (![device isConnected] && !Run(@[@"blueutil", @"--connect", address]))
        return @"Could not connect. Make sure the device is on and in range.";
    if (!Run(@[@"blueutil", @"--wait-connect", address, @"5"]))
        return @"The device did not finish connecting.";
    // An audio endpoint can appear a moment after the baseband connection.
    if (device.deviceClassMajor == kBluetoothDeviceClassMajorAudio && device.name.length) {
        for (int attempt = 0; attempt < 8; ++attempt) {
            NSString *names = Run(@[@"SwitchAudioSource", @"-a", @"-t", @"output"]);
            if (!names) break;
            if ([[names componentsSeparatedByString:@"\n"] containsObject:device.name]) {
                if (!Run(@[@"SwitchAudioSource", @"-t", @"output", @"-s", device.name]))
                    return @"Connected, but could not switch audio output.";
                return nil;
            }
            [NSThread sleepForTimeInterval:0.4];
        }
        return @"Connected, but no matching audio output appeared.";
    }
    return nil;
}

@implementation BluetoothPanel

- (void)permission {
    Panel *p = self.panel;
    BOOL canAsk = CBManager.authorization == CBManagerAuthorizationNotDetermined;
    [p reset:@"Bluetooth" subtitle:@"Access required" icon:@"󰂲"];
    [p text:@"Allow Bluetooth access to see paired devices, discover accessories and control the radio."];
    if (canAsk) {
        [p row:@"Allow Bluetooth" detail:@"" action:^{
            p.yielding = YES;
            [NSApp activate];
            self.authorization = [[CBCentralManager alloc] initWithDelegate:self queue:nil
                options:@{ CBCentralManagerOptionShowPowerAlertKey: @NO }];
        }];
    } else {
        [p row:@"Bluetooth privacy settings" detail:@"Open" action:^{
            Open(@"x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth");
        }];
    }
    [p present];
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (CBManager.authorization == CBManagerAuthorizationNotDetermined) return;
    self.panel.yielding = NO;
    self.authorization.delegate = nil;
    self.authorization = nil;
    [self refresh];
}

- (void)stopInquiry {
    self.inquiry.delegate = nil;
    [self.inquiry stop];
    self.inquiry = nil;
}

- (void)busy:(NSString *)message {
    [self stopInquiry];
    [self.panel reset:@"Bluetooth" subtitle:message icon:@"󰂯"];
    [self.panel present];
}

- (void)failure:(NSString *)message {
    Panel *p = self.panel;
    [p reset:@"Bluetooth" subtitle:@"Could not complete the request" icon:@"󰂲"];
    [p text:message];
    [p row:@"Refresh devices" detail:@"" action:^{ [self refresh]; }];
    [p present];
}

- (void)toggle {
    NSString *state = self.enabled ? @"off" : @"on";
    [self busy:self.enabled ? @"Turning off…" : @"Turning on…"];
    [self.panel background:^id{ return setBluetoothPower(state); } then:^(NSString *error) {
        if (error) [self failure:error];
        else [self refresh];
    }];
}

- (void)refresh {
    if (CBManager.authorization != CBManagerAuthorizationAllowedAlways) {
        [self permission];
        return;
    }
    [self busy:@"Checking devices…"];
    [self.panel background:^id{
        NSString *power = Run(@[@"blueutil", @"--power"]);
        if ([power isEqual:@"0"]) return @NO;
        if (![power isEqual:@"1"]) return nil;
        // The API returns nil (not an empty array) before the first pairing.
        return sortedDevices([IOBluetoothDevice pairedDevices] ?: @[]);
    } then:^(id result) {
        if (!result) {
            [self failure:@"Could not read the Bluetooth adapter. Check Bluetooth access and try again."];
            return;
        }
        self.enabled = [result isKindOfClass:NSArray.class];
        self.paired = self.enabled ? result : @[];
        self.nearby = @[];
        if (self.enabled) {
            self.inquiry = [IOBluetoothDeviceInquiry inquiryWithDelegate:self];
            self.inquiry.searchType = kIOBluetoothDeviceSearchClassic | kIOBluetoothDeviceSearchLE;
            self.inquiry.inquiryLength = 6;
            if (!self.inquiry || [self.inquiry start] != kIOReturnSuccess) {
                self.inquiry = nil;
                [self render:@"Could not start discovery. Try scanning again."];
                return;
            }
        }
        [self render:nil];
    }];
}

- (void)deviceInquiryComplete:(IOBluetoothDeviceInquiry *)sender error:(IOReturn)error aborted:(BOOL)aborted {
    if (sender != self.inquiry || aborted) return;
    NSMutableDictionary *unique = [NSMutableDictionary dictionary];
    for (IOBluetoothDevice *device in sender.foundDevices) {
        if (!device.isPaired && device.addressString.length && device.name.length)
            unique[device.addressString] = device;
    }
    self.nearby = sortedDevices(unique.allValues);
    self.inquiry = nil;
    [self render:error ? @"Discovery failed. Check Bluetooth access and try again." : nil];
}

- (void)render:(NSString *)error {
    Panel *p = self.panel;
    NSMutableArray *connected = [NSMutableArray array], *known = [NSMutableArray array];
    for (IOBluetoothDevice *device in self.paired) [(device.isConnected ? connected : known) addObject:device];
    NSString *status = self.enabled ? [NSString stringWithFormat:@"%lu connected", connected.count] : @"Turned off";
    [p reset:@"Bluetooth" subtitle:status icon:!self.enabled ? @"󰂲" : connected.count ? @"󰂱" : @"󰂯"];
    [p row:self.enabled ? @"Turn Bluetooth off" : @"Turn Bluetooth on" detail:@"B" action:^{ [self toggle]; }];
    p.keyHandler = ^BOOL(NSEvent *event) {
        NSString *key = event.charactersIgnoringModifiers.lowercaseString;
        if ([key isEqual:@"b"]) [self toggle];
        else if ([key isEqual:@"r"]) [self refresh];
        else return NO;
        return YES;
    };
    if (self.enabled) {
        if (connected.count) [p section:@"Connected"];
        for (IOBluetoothDevice *device in connected)
            [p row:device.nameOrAddress detail:@"Disconnect" action:^{ [self act:device operation:@"Disconnect"]; }];
        if (known.count) [p section:@"Paired"];
        for (IOBluetoothDevice *device in known)
            [p row:device.nameOrAddress detail:@"Connect" action:^{ [self act:device operation:@"Connect"]; }];
        if (self.paired.count) [p row:@"Forget a device…" detail:@"" action:^{ [self chooseToForget]; }];
        [p section:@"Available"];
        if (error) [p text:error];
        if (self.inquiry) [p text:@"Searching for devices in pairing mode…"];
        else if (!error && !self.nearby.count) [p text:@"No nearby devices found. Put the accessory in pairing mode and scan again."];
        for (IOBluetoothDevice *device in self.nearby) {
            // Names aren't unique. Keep every address selectable.
            [p row:device.name detail:[@"Pair  " stringByAppendingString:device.addressString]
                action:^{ [self beginPairing:device]; }];
        }
        if (!self.inquiry) [p row:@"Scan again" detail:@"R" action:^{ [self refresh]; }];
    }
    [p present];
}

- (void)chooseToForget {
    [self stopInquiry];
    Panel *p = self.panel;
    [p reset:@"Forget a device" subtitle:@"Select a paired accessory" icon:@"󰂯"];
    [p row:@"Back" detail:@"" action:^{ [self refresh]; }];
    for (IOBluetoothDevice *device in self.paired) {
        [p row:device.nameOrAddress detail:device.addressString action:^{
            [p reset:device.nameOrAddress subtitle:device.addressString icon:@"󰂯"];
            [p text:@"This disconnects the device and removes its pairing. You will need to pair it again to reconnect."];
            [p buttons:@[@"Cancel", @"Forget"] actions:@[^{ [self refresh]; }, ^{ [self act:device operation:@"Forget"]; }]];
            [p present];
        }];
    }
    [p present];
}

- (void)act:(IOBluetoothDevice *)device operation:(NSString *)operation {
    [self busy:[NSString stringWithFormat:@"%@: %@…", operation, device.nameOrAddress]];
    [self.panel background:^id{
        NSString *address = device.addressString;
        NSString *error = nil;
        if ([operation isEqual:@"Connect"]) error = connectDevice(device);
        else {
            if (device.isConnected && (!Run(@[@"blueutil", @"--disconnect", address]) ||
                                       !Run(@[@"blueutil", @"--wait-disconnect", address, @"5"])))
                error = @"Could not disconnect the device.";
            if (!error && [operation isEqual:@"Forget"] && (!Run(@[@"blueutil", @"--unpair", address]) || device.isPaired))
                error = @"Could not remove this pairing.";
        }
        Run(@[@"sketchybar", @"--trigger", @"controls_changed"]);
        return error;
    } then:^(NSString *error) {
        if (error) [self failure:error];
        else [self refresh];
    }];
}

- (void)pairingPage:(NSString *)message {
    Panel *p = self.panel;
    [p reset:self.pair.device.nameOrAddress subtitle:self.pair.device.addressString icon:@"󰂯"];
    [p text:message];
    [p row:@"Cancel pairing" detail:@"" action:^{
        [self.pair stop];
        self.pair = nil;
        [self refresh];
    }];
}

- (void)beginPairing:(IOBluetoothDevice *)device {
    self.pair = [IOBluetoothDevicePair pairWithDevice:device];
    self.pair.delegate = self;
    [self pairingPage:@"Pairing… Keep the device nearby."];
    [self.panel present];
    if (!self.pair || [self.pair start] != kIOReturnSuccess) {
        self.pair = nil;
        [self failure:@"Could not start pairing. Make sure the device is in pairing mode."];
    }
}

- (void)devicePairingUserConfirmationRequest:(id)sender numericValue:(BluetoothNumericValue)value {
    [self pairingPage:[NSString stringWithFormat:@"Does %06u match the code on the other device?", (unsigned)value]];
    [self.panel buttons:@[@"No", @"Yes, pair"] actions:@[^{ [self confirm:NO]; }, ^{ [self confirm:YES]; }]];
    [self.panel present];
}

- (void)confirm:(BOOL)matches {
    [self pairingPage:matches ? @"Finishing pairing…" : @"Rejecting code…"];
    [self.panel present];
    [self.pair replyUserConfirmation:matches];
}

- (void)devicePairingUserPasskeyNotification:(id)sender passkey:(BluetoothPasskey)passkey {
    [self pairingPage:[NSString stringWithFormat:@"Enter %06u on the other device and press Return.", (unsigned)passkey]];
    [self.panel present];
}

- (void)devicePairingPINCodeRequest:(id)sender {
    Panel *p = self.panel;
    [self pairingPage:@"Enter the accessory's PIN and press Return."];
    NSTextField *field = [p field:@"PIN" secure:YES submit:^(NSString *value) {
        BluetoothPINCode pin = {0};
        NSData *bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
        if (!bytes.length || bytes.length > sizeof(pin.data)) {
            [p notice:@"Enter a PIN of 1 to 16 bytes."];
            return;
        }
        [bytes getBytes:pin.data length:bytes.length];
        [self pairingPage:@"Checking PIN…"];
        [p present];
        [self.pair replyPINCode:bytes.length PINCode:&pin];
    }];
    [p present];
    [field.window makeFirstResponder:field];
}

- (void)devicePairingFinished:(id)sender error:(IOReturn)error {
    if (sender != self.pair) return;
    IOBluetoothDevice *device = self.pair.device;
    self.pair.delegate = nil;
    self.pair = nil;
    if (error) [self failure:[NSString stringWithFormat:@"Pairing failed (%#x). Check the code and pairing mode.", error]];
    else [self act:device operation:@"Connect"];
}
@end

void ShowBluetooth(Panel *p) {
    // IOBluetooth's delegates are weak. The popup process owns one session.
    static BluetoothPanel *session;
    session = [BluetoothPanel new];
    session.panel = p;
    if ([p.button isEqual:@"right"] && CBManager.authorization == CBManagerAuthorizationAllowedAlways) {
        NSString *error = setBluetoothPower(@"toggle");
        if (error) [session failure:error];
    } else [session refresh];
}
