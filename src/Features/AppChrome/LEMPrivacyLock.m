// LEM convenience privacy screen. Authentication is performed by iOS;
// no biometric data, passwords or passcodes are collected by the tweak.
#import "FBPlus.h"
#import "FBPPrefs.h"
#import <LocalAuthentication/LocalAuthentication.h>

@interface FBPLEMLockWindow : UIWindow
@end
@implementation FBPLEMLockWindow
- (BOOL)canBecomeKeyWindow { return NO; }
@end

@interface FBPLEMPrivacyLock : NSObject
@property(nonatomic, strong) NSMutableDictionary<NSString *, FBPLEMLockWindow *> *covers;
@property(nonatomic, strong) LAContext *context;
@property(nonatomic) BOOL locked;
@property(nonatomic) BOOL authenticating;
- (void)activate;
- (void)resign;
- (void)background;
- (void)preferencesChanged;
- (void)unlock;
@end

@implementation FBPLEMPrivacyLock
- (instancetype)init {
    if ((self = [super init])) {
        _covers = [NSMutableDictionary dictionary];
        _locked = FBPEnabled(@"lemFaceIDLock");
    }
    return self;
}
- (BOOL)available {
    NSString *reason = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSFaceIDUsageDescription"];
    if (!reason.length) return NO;
    LAContext *test = [[LAContext alloc] init];
    return [test canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:NULL];
}
- (void)hideCovers {
    for (UIWindow *cover in self.covers.allValues) cover.hidden = YES;
    [self.covers removeAllObjects];
}
- (void)showCovers {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] ||
            (scene.activationState != UISceneActivationStateForegroundActive &&
             scene.activationState != UISceneActivationStateForegroundInactive)) continue;
        NSString *identifier = scene.session.persistentIdentifier;
        if (self.covers[identifier]) continue;
        FBPLEMLockWindow *cover = [[FBPLEMLockWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
        cover.windowLevel = UIWindowLevelAlert + 200;
        cover.backgroundColor = UIColor.blackColor;
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = UIColor.blackColor;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"LEM Facebook";
        title.textColor = UIColor.whiteColor;
        title.font = [UIFont systemFontOfSize:26 weight:UIFontWeightSemibold];
        title.textAlignment = NSTextAlignmentCenter;
        UILabel *message = [[UILabel alloc] init];
        message.text = @"Xác thực Face ID hoặc mật mã để tiếp tục";
        message.numberOfLines = 0;
        message.textAlignment = NSTextAlignmentCenter;
        message.textColor = UIColor.lightGrayColor;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:@"Mở khóa" forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
        [button addTarget:self action:@selector(unlock) forControlEvents:UIControlEventTouchUpInside];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, message, button]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 18.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [vc.view addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.centerYAnchor constraintEqualToAnchor:vc.view.centerYAnchor],
            [stack.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:32],
            [stack.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-32],
            [button.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        ]];
        cover.rootViewController = vc;
        self.covers[identifier] = cover;
        cover.hidden = NO;
    }
}
- (void)activate {
    if (!FBPEnabled(@"lemFaceIDLock")) {
        self.locked = NO;
        [self hideCovers];
        return;
    }
    if (!self.locked) {
        [self hideCovers];
        return;
    }
    [self showCovers];
    if (self.covers.count && !self.authenticating) [self unlock];
}
- (void)resign {
    if (FBPEnabled(@"lemFaceIDLock")) [self showCovers];
}
- (void)background {
    if (!FBPEnabled(@"lemFaceIDLock")) return;
    self.locked = YES;
    [self.context invalidate];
    self.context = nil;
    self.authenticating = NO;
}
- (void)preferencesChanged {
    if (!FBPEnabled(@"lemFaceIDLock")) {
        [self.context invalidate];
        self.context = nil;
        self.authenticating = NO;
        self.locked = NO;
        [self hideCovers];
    }
    // Enabling is already authenticated in Settings; relock next background.
}
- (void)unlock {
    if (!self.locked || self.authenticating ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (![self available]) {
        // Recovery if passcode is removed or the signing tool stripped usage
        // metadata. This is a convenience screen, not OS-enforced app locking.
        [FBPPrefs.shared setBool:NO forKey:@"lemFaceIDLock"];
        [FBPPrefs.shared commit];
        self.locked = NO;
        [self hideCovers];
        return;
    }
    LAContext *context = [[LAContext alloc] init];
    self.context = context;
    self.authenticating = YES;
    [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication
        localizedReason:@"Mở khóa LEM Facebook"
        reply:^(BOOL success, NSError *error) {
        (void)error;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.context != context) return;
            self.context = nil;
            self.authenticating = NO;
            if (success) {
                self.locked = NO;
                [self hideCovers];
            }
            // Cancel / failed authentication leaves the retry screen visible.
        });
    }];
}
@end

void LEMInstallPrivacyLock(void) {
    static FBPLEMPrivacyLock *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        manager = [[FBPLEMPrivacyLock alloc] init];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [manager resign]; }];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [manager background]; }];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [manager activate]; }];
        [nc addObserverForName:UISceneDidActivateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [manager activate]; }];
        [nc addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [manager preferencesChanged]; }];
        [manager activate];
    });
}
