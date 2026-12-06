// App chrome: settings entry points, tab-bar tracking, launch bootstrap.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPHeaders.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPSettingsController.h"
#import "FBPWelcomeController.h"
#import "FBPUpdateChecker.h"
#import "FBPCacheCleaner.h"
#import "FBPSheet.h"
#import "FBPToast.h"

#import <objc/runtime.h>

#pragma mark - Settings gesture

@interface FBPSettingsGesture : UILongPressGestureRecognizer
@end
@implementation FBPSettingsGesture
@end

@interface FBPSettingsTarget : NSObject
@end

@implementation FBPSettingsTarget

+ (instancetype)shared {
    static FBPSettingsTarget *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;

    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc]
        initWithStyle:UIImpactFeedbackStyleMedium];
    [feedback impactOccurred];

    [FBPSettingsController presentFromViewController:
        recognizer.view._viewControllerForAncestor];
}

@end

/// Long press on any tab opens settings — the tweak has no home screen icon, so
/// this is the only always-available entry point.
static void FBPAttachSettingsGesture(UIView *view) {
    if (!view) return;
    for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
        if ([recognizer isKindOfClass:FBPSettingsGesture.class]) return;
    }
    FBPSettingsGesture *gesture =
        [[FBPSettingsGesture alloc] initWithTarget:FBPSettingsTarget.shared
                                            action:@selector(handleLongPress:)];
    gesture.minimumPressDuration = 0.5;
    gesture.cancelsTouchesInView = NO;
    [view addGestureRecognizer:gesture];
}

#pragma mark - Tab bar

%group FBPTabBar

%hook FBTabBarContainerView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBTabBarContainerView.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
}

%end

%hook FBTabBarItemDefaultView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBTabBarItemDefaultView.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
}

%end

%end // FBPTabBar

// iOS 26+ liquid-glass tab bars. The classic FBTabBarContainerView /
// FBTabBarItemDefaultView hooks above still fire on older builds; these cover the
// new floating-pill and native-glass bars that replaced them, so long-press keeps
// working across iOS versions.
%group FBPLiquidTabBar

%hook FBFloatingTabBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBFloatingTabBar.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
}

%end

%hook FBNativeTabBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBNativeTabBar.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
}

%end

%end // FBPLiquidTabBar

// The tab bar slides away as the user scrolls; the toast stack follows it so a
// progress pill never sits over content or floats in empty space.
%group FBPTabBarOffset

%hook FBTabBarAndContentViewController

- (void)setTabBarViewOffsetFraction:(double)fraction animationKind:(NSUInteger)kind {
    FBPTraceFire("chrome.FBTabBarAndContentViewController.setTabBarViewOffsetFraction");
    %orig;
    [NSNotificationCenter.defaultCenter
        postNotificationName:FBPTabBarVisibilityDidChangeNotification
                      object:nil
                    userInfo:@{FBPTabBarFractionKey : @(fraction)}];
}

%end

%end // FBPTabBarOffset

#pragma mark - Facebook settings button

/// Facebook's own settings button also offers Facebook Plus settings, so the tweak is
/// reachable from where a user would look for settings anyway.
static void FBPInterceptSettingsButton(UIView *root) {
    UIView *button = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    while (queue.count && visited < 400) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        if ([candidate.accessibilityIdentifier isEqualToString:FBPAXNavSettingsButton]) {
            button = candidate;
            break;
        }
        [queue addObjectsFromArray:candidate.subviews];
    }
    if (button) FBPAttachSettingsGesture(button);
}

#pragma mark - Top "facebook" wordmark

/// Breadth-first search under @c root for the first view the block accepts,
/// bounded so a layout pass never walks an unbounded tree.
static UIView *FBPFirstViewWhere(UIView *root, NSInteger limit,
                                 BOOL (^test)(UIView *candidate)) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    while (queue.count && visited < limit) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        if (test(candidate)) return candidate;
        [queue addObjectsFromArray:candidate.subviews];
    }
    return nil;
}

/// Is this the top "facebook" wordmark? Two tests, because the bar differs by
/// OS: an accessibility identifier containing "wordmark" (the app ships both
/// "facebook-wordmark" and "fb-nav-header-wordmark", neither translated), or
/// else an image view labelled Facebook and shaped like the wordmark. Neither
/// test alone finds it on both the iOS 18 bar and the newer one.
static BOOL FBPIsWordmarkView(UIView *candidate) {
    NSString *identifier = candidate.accessibilityIdentifier;
    if (identifier.length &&
        [identifier.lowercaseString containsString:@"wordmark"]) {
        return YES;
    }
    if (![candidate isKindOfClass:UIImageView.class]) return NO;
    if (![candidate.accessibilityLabel isEqualToString:@"Facebook"]) return NO;
    CGSize size = candidate.bounds.size;
    return size.width > size.height && size.height > 0 && size.height <= 60;
}

/// What the top bar holds when the wordmark is not in it. Diagnostic builds
/// only, once per launch, for a phone that cannot be attached to.
static void FBPReportWordmarkMiss(UIView *bar) {
#if FBP_DIAG
    static BOOL reported = NO;
    if (reported) return;
    reported = YES;

    UIView *root = bar.window ?: bar;
    FBPDiag(@"wordmark", @"not found · bar %@ frame=%@ hidden=%d · window=%d",
            NSStringFromClass(bar.class), NSStringFromCGRect(bar.frame),
            bar.hidden, bar.window != nil);

    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    NSInteger printed = 0;
    while (queue.count && visited < 1200 && printed < 40) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        [queue addObjectsFromArray:candidate.subviews];

        // Only what could plausibly be the wordmark: something named, or any
        // image view sitting in the top bar's band of the screen.
        BOOL named = candidate.accessibilityIdentifier.length > 0 ||
                     candidate.accessibilityLabel.length > 0;
        BOOL image = [candidate isKindOfClass:UIImageView.class];
        if (!named && !image) continue;
        CGRect inWindow = [candidate convertRect:candidate.bounds toView:nil];
        if (CGRectGetMinY(inWindow) > 160) continue;

        printed += 1;
        FBPDiag(@"wordmark", @"  %@ id=%@ label=%@ frame=%@",
                NSStringFromClass(candidate.class),
                candidate.accessibilityIdentifier ?: @"(nil)",
                candidate.accessibilityLabel ?: @"(nil)",
                NSStringFromCGRect(inWindow));
    }
#endif
}

/// Long press on the top "facebook" wordmark opens Facebook Plus settings.
///
/// The wordmark is a decorative @c UIImageView: userInteractionEnabled = NO, no
/// tap action, inside a ComponentKit top bar under FBNavigationBar and wrapped
/// by a plain UIView that does carry interaction. So the gesture goes on that
/// wrapper. The "…view selector" accessibility label older versions matched on
/// does not exist on current builds at all.
///
/// A miss inside the bar widens the search to the whole window rather than
/// giving up: on iOS 26+ the bar still lays out but the wordmark is mounted
/// elsewhere, and this long press is the tweak's main entry point.
///
/// Its own result keeps it off the layout path: while the attached view is
/// still in a window nothing is walked. Only a ComponentKit re-mount costs
/// another walk, and a bar with no wordmark in it is re-examined once a second
/// rather than on every layout pass.
static __weak UIView *gFBPWordmarkTarget = nil;
static CFAbsoluteTime gFBPWordmarkSearchedAt = 0;

static void FBPAttachWordmarkGesture(UIView *bar) {
    UIView *attached = gFBPWordmarkTarget;
    if (attached && attached.window) return;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - gFBPWordmarkSearchedAt < 1.0) return;
    gFBPWordmarkSearchedAt = now;

    BOOL (^test)(UIView *) = ^BOOL(UIView *candidate) {
        return FBPIsWordmarkView(candidate);
    };

    BOOL inBar = YES;
    UIView *logo = FBPFirstViewWhere(bar, 600, test);
    if (!logo && bar.window) {
        inBar = NO;
        logo = FBPFirstViewWhere(bar.window, 1200, test);
    }
    if (!logo) {
        FBPReportWordmarkMiss(bar);
        return;
    }

    // The image view is non-interactive; its wrapper carries touches and is sized
    // to the wordmark. Fall back to the image view itself if it has no superview.
    UIView *target = logo.superview ?: logo;
    target.userInteractionEnabled = YES;
    FBPAttachSettingsGesture(target);
    gFBPWordmarkTarget = target;

    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        FBPTraceLine(@"wordmark attached · %@ · id=%@ · %@",
                     NSStringFromClass(target.class),
                     logo.accessibilityIdentifier ?: @"(nil)",
                     inBar ? @"in bar" : @"elsewhere in window");
    }
}

%group FBPNavLogo

%hook FBNavigationBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBNavigationBar.layoutSubviews");
    %orig;
    // FBNavigationBar is not declared as a UIView subclass in the tweak's
    // headers, so cast to reach the view-tree helpers. The hook also runs for the
    // KVO subclass (NSKVONotifying_FBNavigationBar), the live instance on device.
    FBPAttachWordmarkGesture((UIView *)self);
}

%end

%end // FBPNavLogo

// The app header on newer builds. FBNavigationBar still lays out there, but the
// header the user sees — and the one the wordmark is mounted under — is this
// view, so it drives the search too rather than relying on the other bar's
// layout happening to coincide.
%group FBPNavLogoMovable

%hook FBMovableNavigationBarView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBMovableNavigationBarView.layoutSubviews");
    %orig;
    FBPAttachWordmarkGesture(self);
}

%end

%end // FBPNavLogoMovable

#pragma mark - LEM personal profile decoration

// Cosmetic local marker only. Never modify account verification or the text
// model. Require the self-profile dashboard AND a nearby follower-count row.
@interface FBPLEMProfileMarker : UILabel
@end
@implementation FBPLEMProfileMarker
@end

static __weak FBPLEMProfileMarker *gLEMProfileMarker;
static void LEMClearProfileMarker(void) {
    [gLEMProfileMarker removeFromSuperview];
    gLEMProfileMarker = nil;
}

// Read only the visible rich-text view classes observed in the device log.
static NSAttributedString *LEMReadAttributedString(id object) {
    if (!object) return nil;
    SEL sel = NSSelectorFromString(@"attributedString");
    Method method = class_getInstanceMethod([object class], sel);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != '@') return nil;
    id value = ((id (*)(id, SEL))[object methodForSelector:sel])(object, sel);
    return [value isKindOfClass:NSAttributedString.class] ? value : nil;
}

static NSAttributedString *LEMVisibleRichText(id element) {
    if (![element isKindOfClass:UIView.class]) return nil;
    UIView *view = (UIView *)element;
    for (Class c = view.class; c; c = class_getSuperclass(c)) {
        NSString *name = NSStringFromClass(c);
        if ([name isEqualToString:@"FBRichTextView"] || [name isEqualToString:@"FBRichTextKitView"]) {
            NSAttributedString *value = LEMReadAttributedString(view);
            if (value.length) return value;
            break;
        }
    }
    // The device log exposes FBRichTextLayer separately from its view.
    // Inspect only layers belonging to visible views; never modify text.
    for (Class c = view.layer.class; c; c = class_getSuperclass(c)) {
        if ([NSStringFromClass(c) isEqualToString:@"FBRichTextLayer"])
            return LEMReadAttributedString(view.layer);
    }
    return nil;
}
static NSString *LEMNormalizedProfileText(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSMutableString *clean = [value mutableCopy];
    for (NSString *separator in @[@"\u200b",@"\u200c",@"\u200d",@"\u200e",@"\u200f",@"\ufeff",@"\u2060"]) {
        [clean replaceOccurrencesOfString:separator withString:@"" options:0 range:NSMakeRange(0,clean.length)];
    }
    NSArray *parts = [clean componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in parts) if (word.length) [words addObject:word];
    NSString *folded = [[[words componentsJoinedByString:@" "] stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"vi"]] lowercaseString];
    return [folded stringByReplacingOccurrencesOfString:@"đ" withString:@"d"];
}

static NSString *LEMProfileText(id element) {
    if ([element isKindOfClass:UILabel.class]) {
        NSString *t = [(UILabel *)element text];
        if (t.length) return t;
    }
    NSAttributedString *richText = LEMVisibleRichText(element);
    if (richText.length) return richText.string;
    if ([element respondsToSelector:@selector(accessibilityLabel)]) {
        id t = [element accessibilityLabel];
        if ([t isKindOfClass:NSString.class]) return t;
    }
    return @"";
}

static CGRect LEMProfileRect(id element, UIWindow *window) {
    if ([element isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)element;
        return [label convertRect:[label textRectForBounds:label.bounds limitedToNumberOfLines:1] toView:window];
    }
    if ([element isKindOfClass:UIView.class] && LEMVisibleRichText(element).length) {
        UIView *v = (UIView *)element;
        return [v convertRect:v.bounds toView:window];
    }
    if ([element respondsToSelector:@selector(accessibilityFrame)]) {
        CGRect f = [element accessibilityFrame];
        if (!CGRectIsEmpty(f) && !CGRectIsInfinite(f))
            return [window convertRect:f fromCoordinateSpace:window.screen.coordinateSpace];
    }
    if ([element isKindOfClass:UIView.class]) {
        UIView *v = (UIView *)element;
        return [v convertRect:v.bounds toView:window];
    }
    return CGRectNull;
}

// Keep only state changes; never record account names, IDs or text.
static void LEMProfileState(NSString *state) {
    static NSString *lastState;
    static CFAbsoluteTime lastAt;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if ([lastState isEqualToString:state] || (lastAt > 0 && now-lastAt < 2.0)) return;
    lastState = [state copy];
    lastAt = now;
    FBPLog(@"[LEM profile] %@", state);
}
static void LEMRefreshProfileMarker(void) {
    if ([[NSUserDefaults standardUserDefaults] objectForKey:@"LEMProfileDecorationEnabled"] && ![[NSUserDefaults standardUserDefaults] boolForKey:@"LEMProfileDecorationEnabled"]) {
        LEMClearProfileMarker(); return;
    }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        LEMClearProfileMarker(); return;
    }
    UIWindow *window = [FBPToastWindow appKeyWindow];
    if (!window || !window.rootViewController || [window isKindOfClass:FBPToastWindow.class]) {
        LEMProfileState(@"content window unavailable");
        LEMClearProfileMarker(); return;
    }
    UIViewController *visible = window.rootViewController;
    while (visible.presentedViewController && !visible.presentedViewController.isBeingDismissed)
        visible = visible.presentedViewController;
    UIViewController *leaf = visible;
    for (NSUInteger depth = 0; depth < 12; depth++) {
        UIViewController *next = nil;
        if ([leaf isKindOfClass:UINavigationController.class])
            next = [(UINavigationController *)leaf visibleViewController];
        else if ([leaf isKindOfClass:UITabBarController.class])
            next = [(UITabBarController *)leaf selectedViewController];
        if (!next || next == leaf) break;
        leaf = next;
    }
    NSString *screenClass = NSStringFromClass(leaf.class);
    if ([screenClass hasPrefix:@"FBP"] || [leaf isKindOfClass:UIAlertController.class]) {
        LEMClearProfileMarker(); return;
    }
    UIView *surface = visible.viewIfLoaded;
    if (!surface || surface.window != window) { LEMClearProfileMarker(); return; }
    NSMutableArray *queue = [NSMutableArray arrayWithObject:surface];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMapTable *owners = [NSMapTable strongToWeakObjectsMapTable];
    NSMutableArray<NSValue *> *followers = [NSMutableArray array];
    NSMutableArray<NSValue *> *dashboards = [NSMutableArray array];
    NSMutableArray<NSValue *> *following = [NSMutableArray array];
    NSMutableArray<NSValue *> *creator = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *headings = [NSMutableArray array];
    NSMutableArray<NSString *> *geometryCandidates = [NSMutableArray array];
    BOOL diagnostics = [NSUserDefaults.standardUserDefaults boolForKey:@"LEMProfileDiagnosticsEnabled"];
    NSUInteger richCount = 0;
    CGFloat midX = CGRectGetMidX(window.bounds);
    CGFloat height = CGRectGetHeight(window.bounds);
    for (NSUInteger i = 0; i < queue.count && i < 1400; i++) {
        id el = queue[i];
        if ([seen containsObject:el] || [el isKindOfClass:FBPLEMProfileMarker.class]) continue;
        [seen addObject:el];
        UIView *view = [el isKindOfClass:UIView.class] ? (UIView *)el : nil;
        if (view && (view.hidden || view.alpha < 0.05)) continue;
        if (view && [NSStringFromClass(view.class) hasPrefix:@"FBPSettings"]) continue;
        if (LEMVisibleRichText(el).length) richCount++;
        NSString *label = LEMProfileText(el);
        NSString *ax = [el respondsToSelector:@selector(accessibilityLabel)] ? [el accessibilityLabel] : nil;
        NSString *lower = LEMNormalizedProfileText(label);
        NSString *axNormalized = LEMNormalizedProfileText(ax);
        NSString *semantic = [NSString stringWithFormat:@"%@ %@", lower, axNormalized];
        CGRect f = LEMProfileRect(el, window);
        if (diagnostics && view && label.length && !CGRectIsNull(f) && CGRectIntersectsRect(window.bounds, f) && CGRectGetMidY(f)>100 && CGRectGetMidY(f)<height*0.65 && geometryCandidates.count<40) {
            [geometryCandidates addObject:[NSString stringWithFormat:@"%@ x=%.0f y=%.0f w=%.0f h=%.0f len=%lu",NSStringFromClass(view.class),CGRectGetMidX(f),CGRectGetMidY(f),f.size.width,f.size.height,(unsigned long)label.length]];
        }
        if ((label.length || axNormalized.length) && !CGRectIsNull(f) && CGRectIntersectsRect(window.bounds, f)) {
            BOOL follower = [semantic containsString:@"nguoi theo doi"] || [semantic containsString:@"follower"];
            BOOL follows = [semantic containsString:@"dang theo doi"] || [semantic containsString:@"following"];
            BOOL dashboard = [semantic containsString:@"bang dieu khien"] ||
                [semantic containsString:@"professional dashboard"];
            BOOL creatorLabel = [semantic containsString:@"nguoi sang tao noi dung so"] ||
                [semantic containsString:@"digital creator"];
            if (creatorLabel) [creator addObject:[NSValue valueWithCGRect:f]];
            if (follows) [following addObject:[NSValue valueWithCGRect:f]];
            if (follower) [followers addObject:[NSValue valueWithCGRect:f]];
            if (dashboard) [dashboards addObject:[NSValue valueWithCGRect:f]];
            if (!follower && !follows && !dashboard && !creatorLabel && label.length > 0 && label.length <= 64 && ![label containsString:@"\n"] &&
                f.size.height >= 17 && f.size.height <= 66 && f.size.width >= 36 &&
                CGRectGetMidY(f) > 100 && CGRectGetMidY(f) < height * 0.65 &&
                fabs(CGRectGetMidX(f) - midX) < 36) {
                UIView *owner = view ?: [owners objectForKey:el];
                if (owner && owner.window == window) {
                    NSAttributedString *rich = LEMVisibleRichText(el);
                    UIFont *font = nil;
                    if (rich.length) {
                        id candidate = [rich attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
                        if ([candidate isKindOfClass:UIFont.class]) font = candidate;
                    }
                    if ([view isKindOfClass:UILabel.class]) font = [(UILabel *)view font] ?: font;
                    [headings addObject:@{@"rect":[NSValue valueWithCGRect:f], @"owner":owner, @"text":label, @"font":font ?: NSNull.null}];
                }
            }
        }
        if (view) {
            [queue addObjectsFromArray:view.subviews];
            NSArray *elements = view.accessibilityElements;
            if ([elements isKindOfClass:NSArray.class]) {
                for (NSUInteger j = 0; j < MIN(elements.count, (NSUInteger)60); j++) {
                    id child = elements[j];
                    if (child == view) continue;
                    [owners setObject:view forKey:child];
                    [queue addObject:child];
                }
            } else if (view.isAccessibilityElement == NO) {
                NSInteger count = [view accessibilityElementCount];
                if (count > 0 && count < 500) {
                    for (NSInteger j=0; j<MIN(count,(NSInteger)60); j++) {
                        id child = [view accessibilityElementAtIndex:j];
                        if (!child || child == view) continue;
                        [owners setObject:view forKey:child];
                        [queue addObject:child];
                    }
                }
            }
        }
    }
    NSDictionary *best = nil;
    CGFloat bestScore = -CGFLOAT_MAX;
    for (NSDictionary *heading in headings) {
        CGRect f = [heading[@"rect"] CGRectValue];
        for (NSValue *fv in followers) {
            CGRect follow = fv.CGRectValue;
            CGFloat delta = CGRectGetMidY(follow) - CGRectGetMidY(f);
            if (delta < 12 || delta > 48 || fabs(CGRectGetMidX(follow)-midX) > 48) continue;
            BOOL own = NO;
            for (NSValue *dv in dashboards) {
                CGFloat d = CGRectGetMidY(dv.CGRectValue)-CGRectGetMidY(follow);
                if (d > 15 && d < 155) { own = YES; break; }
            }
            if (!own) continue;
            CGFloat score = f.size.height * 2 - fabs(CGRectGetMidX(f)-midX) - fabs(delta-25);
            if (score > bestScore) { best = heading; bestScore = score; }
        }
    }
    // Professional self-profile may expose its category but not its follower count.
    // Require the category AND dashboard plus a single large centered text heading.
    // The marker is branded LEM, not a verification symbol.
    if (!best && dashboards.count && creator.count) {
        NSMutableArray *eligible = [NSMutableArray array];
        for (NSDictionary *heading in headings) {
            CGRect f = [heading[@"rect"] CGRectValue];
            id font = heading[@"font"];
            if (![font isKindOfClass:UIFont.class] || [(UIFont *)font pointSize] < 20.0) continue;
            for (NSValue *cv in creator) {
                CGFloat delta = CGRectGetMidY(cv.CGRectValue) - CGRectGetMidY(f);
                if (delta < 25 || delta > 110) continue;
                for (NSValue *dv in dashboards) {
                    CGFloat d = CGRectGetMidY(dv.CGRectValue) - CGRectGetMidY(cv.CGRectValue);
                    if (d > 10 && d < 100) { [eligible addObject:heading]; break; }
                }
                if ([eligible containsObject:heading]) break;
            }
        }
        if (eligible.count > 0) {
            NSDictionary *first = eligible.firstObject;
            CGRect firstRect = [first[@"rect"] CGRectValue];
            BOOL same = YES;
            for (NSDictionary *candidate in eligible) {
                CGRect rect = [candidate[@"rect"] CGRectValue];
                if (fabs(CGRectGetMidY(rect)-CGRectGetMidY(firstRect)) > 3 ||
                    ![candidate[@"text"] isEqualToString:first[@"text"]]) { same = NO; break; }
            }
            if (same) best = first;
        }
    }
    // Use a distinct local LEM label only for a uniquely identified heading,
    // with a visible self-profile dashboard and a large actual text font.
    if (!best && dashboards.count) {
        NSMutableArray<NSDictionary *> *matches = [NSMutableArray array];
        for (NSDictionary *h in headings) {
            id font = h[@"font"];
            if (![font isKindOfClass:UIFont.class] || [(UIFont *)font pointSize] < 21) continue;
            CGRect f = [h[@"rect"] CGRectValue];
            for (NSValue *dv in dashboards) {
                CGFloat delta = CGRectGetMidY(dv.CGRectValue)-CGRectGetMidY(f);
                if (delta >= 70 && delta <= 145) { [matches addObject:h]; break; }
            }
        }
        NSDictionary *first = matches.firstObject;
        BOOL unique = first != nil;
        for (NSDictionary *h in matches) {
            if (![h[@"text"] isEqualToString:first[@"text"]] ||
                fabs(CGRectGetMidY([h[@"rect"] CGRectValue])-CGRectGetMidY([first[@"rect"] CGRectValue]))>3) {
                unique=NO; break;
            }
        }
        if (unique) best=first;
    }
    if (!best && diagnostics && (dashboards.count || creator.count || followers.count)) {
        NSMutableArray *geometry = [NSMutableArray array];
        for (NSDictionary *h in headings) {
            CGRect f = [h[@"rect"] CGRectValue];
            id font = h[@"font"];
            [geometry addObject:[NSString stringWithFormat:@"heading y=%.0f w=%.0f h=%.0f pt=%.0f", CGRectGetMidY(f), f.size.width, f.size.height,
                [font isKindOfClass:UIFont.class] ? [(UIFont *)font pointSize] : 0.0]];
        }
        for (NSValue *v in dashboards) [geometry addObject:[NSString stringWithFormat:@"dashboard y=%.0f",CGRectGetMidY(v.CGRectValue)]];
        for (NSValue *v in followers) [geometry addObject:[NSString stringWithFormat:@"followers y=%.0f",CGRectGetMidY(v.CGRectValue)]];
        [geometry addObjectsFromArray:geometryCandidates];
        static NSString *lastGeometry;
        NSString *snapshot = [geometry componentsJoinedByString:@"; "];
        if (![lastGeometry isEqualToString:snapshot]) {
            lastGeometry = [snapshot copy];
            FBPLog(@"[LEM profile] geometry %@",snapshot);
        }
    }
    if (!best) {
        LEMProfileState([NSString stringWithFormat:@"scan nodes=%lu rich=%lu headings=%lu followers=%lu following=%lu dashboard=%lu creator=%lu: no safe heading",
            (unsigned long)seen.count, (unsigned long)richCount, (unsigned long)headings.count, (unsigned long)followers.count,
            (unsigned long)following.count, (unsigned long)dashboards.count, (unsigned long)creator.count]);
        LEMClearProfileMarker(); return;
    }
    UIView *host = best[@"owner"];
    CGRect f = [best[@"rect"] CGRectValue];
    CGFloat right = CGRectGetMaxX(f);
    if (f.size.width > window.bounds.size.width * 0.70) {
        CGFloat fontSize = MIN(28.0, MAX(22.0, f.size.height * 0.72));
        CGFloat textWidth = [best[@"text"] sizeWithAttributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:fontSize]}].width;
        right = CGRectGetMidX(f)+textWidth/2.0;
    }
    CGRect frame = CGRectMake(right+4, CGRectGetMidY(f)-9, 44, 18);
    if (!CGRectContainsRect(window.bounds, frame)) { LEMProfileState(@"marker outside viewport"); LEMClearProfileMarker(); return; }
    while (host && host != window &&
           !CGRectContainsRect(host.bounds, [host convertRect:frame fromView:window])) {
        if ([host isKindOfClass:UIScrollView.class]) { host = nil; break; }
        host = host.superview;
    }
    if (!host || host == window || host.window != window) { LEMProfileState(@"no safe content parent"); LEMClearProfileMarker(); return; }
    FBPLEMProfileMarker *marker = gLEMProfileMarker;
    if (!marker || marker.superview != host) {
        LEMClearProfileMarker();
        marker = [[FBPLEMProfileMarker alloc] initWithFrame:CGRectZero];
        marker.text = @"LEM";
        marker.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
        marker.textAlignment = NSTextAlignmentCenter;
        marker.textColor = UIColor.whiteColor;
        marker.backgroundColor = [UIColor colorWithRed:0.36 green:0.22 blue:0.62 alpha:1.0];
        marker.layer.cornerRadius = 5;
        marker.clipsToBounds = YES;
        marker.userInteractionEnabled = NO;
        marker.accessibilityLabel = @"LEM, trang trí cục bộ, không phải xác minh Meta";
        [host addSubview:marker];
        gLEMProfileMarker = marker;
        FBPTraceFire("lem.profile.decoration.attached");
    }
    marker.frame = [host convertRect:frame fromView:window];
    LEMProfileState(@"local LEM decoration attached");
}

static void LEMStartProfileDecoration(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            FBPLog(@"[LEM profile] diagnostic 1.1.7 started");
            NSTimer *timer = [NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(__unused NSTimer *t) {
                LEMRefreshProfileMarker();
            }];
            [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSDefaultRunLoopMode];
        });
    });
}

#pragma mark - Launch bootstrap

%group FBPAppDelegate

%hook FBBaseAppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)options {
    FBPTraceFire("chrome.FBBaseAppDelegate.application");

    // Before %orig, not after: the sweep has to finish before Facebook opens
    // its feed and session stores, or it deletes what they are already reading
    // and the feed fails a page or two in. It stages rather than unlinks, so
    // the wait here is a handful of renames, and it decides for itself whether
    // the user's schedule has one owed.
    [FBPCacheCleaner clearCachesAtLaunchIfDue];

    BOOL result = %orig;

    [FBPWelcomeController presentIfNeeded];

    // Check GitHub for a newer release a few seconds in, once the UI has settled
    // (silent unless a newer version the user hasn't seen is available).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [FBPUpdateChecker checkOnLaunch];
    });

    // Facebook's chrome is not up yet at this point; give it a moment before
    // looking for the settings button.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIWindow *window = [FBPToastWindow appKeyWindow];
        if (window) FBPInterceptSettingsButton(window);
    });

    return result;
}

%end

%end // FBPAppDelegate

#pragma mark - Init

void FBPInitChromeHooks(void) {
    LEMStartProfileDecoration();
    if (objc_getClass("FBTabBarContainerView") ||
        objc_getClass("FBTabBarItemDefaultView")) {
        FBP_ONCE(gTabBar) { %init(FBPTabBar); }
    }

    // iOS 26+ liquid-glass tab bars (present alongside or instead of the classic
    // ones depending on the OS version).
    if (objc_getClass("FBFloatingTabBar") || objc_getClass("FBNativeTabBar")) {
        FBP_ONCE(gLiquidTabBar) { %init(FBPLiquidTabBar); }
    }


    // The offset selector lives on the container controller, not FBTabBar.
    if (objc_getClass("FBTabBarAndContentViewController")) {
        FBP_ONCE(gTabBarOffset) { %init(FBPTabBarOffset); }
    }

    if (objc_getClass("FBBaseAppDelegate")) {
        FBP_ONCE(gAppDelegate) { %init(FBPAppDelegate); }
    }

    // Long-press the top "facebook" wordmark to open Facebook Plus settings. The
    // wordmark is a ComponentKit image view inside FBNavigationBar, so re-scan on
    // that bar's layout (it also fires for the NSKVONotifying_ KVO subclass).
    if (objc_getClass("FBNavigationBar")) {
        FBP_ONCE(gNavLogo) { %init(FBPNavLogo); }
    }

    if (objc_getClass("FBMovableNavigationBarView")) {
        FBP_ONCE(gNavLogoMovable) { %init(FBPNavLogoMovable); }
    }
}
