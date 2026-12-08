// App chrome: settings entry points, tab-bar tracking, launch bootstrap.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "LEMStudio.h"
#import "FBPHeaders.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPSettingsController.h"
#import "FBPWelcomeController.h"
#import "FBPUpdateChecker.h"
#import "FBPCacheCleaner.h"
#import "FBPSheet.h"
#import "FBPToast.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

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


// LEM: local tab appearance overlay. Preserve native controls and gestures.
static char kLEMGlassView;
static char kLEMGlassTint;
static char kLEMOriginalBackground;
static char kLEMFullGlassLayer;
static void LEMFullRemove(UIView *v);
// Primary chrome always wins over the optional Full Glass decoration.
static void LEMClearFullAround(UIView *surface) {
    if (!surface) return;
    for (UIView *v=surface;v;v=v.superview)
        if (objc_getAssociatedObject(v,&kLEMFullGlassLayer)) LEMFullRemove(v);
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithArray:surface.subviews];
    for (NSUInteger i=0;i<q.count && i<300;i++) {
        UIView *v=q[i];
        if (objc_getAssociatedObject(v,&kLEMFullGlassLayer)) LEMFullRemove(v);
        if (![v isKindOfClass:UIVisualEffectView.class]) [q addObjectsFromArray:v.subviews];
    }
}

static BOOL LEMGlassEnabled(void) {
    return FBPEnabled(@"lemGlassEnabled") && !FBPEnabled(@"lemGraphicsSafeMode") &&
        !(FBPEnabled(@"lemThermalGuard") && NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateSerious) &&
        !UIAccessibilityIsReduceTransparencyEnabled() &&
        !(FBPEnabled(@"lemSmartPerformance") && NSProcessInfo.processInfo.lowPowerModeEnabled);
}
static void LEMMarkSurface(UIView *view, BOOL enabled) {
    objc_setAssociatedObject(view, @selector(lemGlassSurfaceMarker),
        enabled ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static UIVisualEffect *LEMTabEffect(BOOL pure) {
#if defined(__IPHONE_OS_VERSION_MAX_ALLOWED) && __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:
            pure ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        // Interactive native material; the host still owns tab hit targets.
        SEL interactive = NSSelectorFromString(@"setInteractive:");
        if (!UIAccessibilityIsReduceMotionEnabled() && [effect respondsToSelector:interactive]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, interactive, YES);
        }
        return effect;
    }
#endif
    return [UIBlurEffect effectWithStyle:pure ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}
// Optical Edition: a thin specular rim on our own material, no display link,
// no image snapshots, and no extra hit-testing views. Inspired by Liquid Glass
// UI's short-lived highlights; native UIKit supplies the actual glass material.
static char kLEMOpticalRim;
static char kLEMOpticalGeometry;
static void LEMOpticalRimUpdate(UIVisualEffectView *glass) {
    CAGradientLayer *rim = objc_getAssociatedObject(glass, &kLEMOpticalRim);
    if (!FBPEnabled(@"lemOpticalHighlights") || !LEMGlassEnabled()) {
        [rim removeFromSuperlayer];
        objc_setAssociatedObject(glass, &kLEMOpticalRim, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(glass, &kLEMOpticalGeometry, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (CGRectIsEmpty(glass.bounds)) return;
    if (!rim) {
        rim = [CAGradientLayer layer];
        rim.startPoint = CGPointMake(0.12, 0);
        rim.endPoint = CGPointMake(0.88, 1);
        rim.colors = @[(id)[UIColor.whiteColor colorWithAlphaComponent:0.86].CGColor,
                       (id)[UIColor.whiteColor colorWithAlphaComponent:0.12].CGColor,
                       (id)[UIColor.whiteColor colorWithAlphaComponent:0.46].CGColor];
        rim.locations = @[@0, @0.52, @1];
        rim.opacity = 0.34;
        [glass.layer addSublayer:rim];
        objc_setAssociatedObject(glass, &kLEMOpticalRim, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat radius = MIN(24.0, CGRectGetHeight(glass.bounds) / 2.0);
    NSArray *geometry = @[[NSValue valueWithCGRect:glass.bounds], @(radius)];
    if ([geometry isEqual:objc_getAssociatedObject(glass, &kLEMOpticalGeometry)]) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    rim.frame = glass.bounds;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = rim.bounds;
    CGRect inset = CGRectInset(rim.bounds, 0.6, 0.6);
    mask.path = [UIBezierPath bezierPathWithRoundedRect:inset cornerRadius:MAX(0, radius-0.6)].CGPath;
    mask.fillColor = UIColor.clearColor.CGColor;
    mask.strokeColor = UIColor.whiteColor.CGColor;
    mask.lineWidth = 1.0;
    rim.mask = mask;
    [CATransaction commit];
    objc_setAssociatedObject(glass, &kLEMOpticalGeometry, geometry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LEMOpticalPulse(UIVisualEffectView *glass) {
    if (!LEMGlassEnabled() || !FBPEnabled(@"lemOpticalHighlights") || UIAccessibilityIsReduceMotionEnabled()) return;
    CAGradientLayer *rim = objc_getAssociatedObject(glass, &kLEMOpticalRim);
    if (!rim) return;
    CAKeyframeAnimation *flash = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    flash.values = @[@0.34, @0.72, @0.34];
    flash.keyTimes = @[@0, @0.11, @1];
    flash.duration = 0.70;
    flash.timingFunctions = @[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],
                              [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
    [rim addAnimation:flash forKey:@"lem.optical.highlight"];
}
static char kLEMEffectStyle;
static char kLEMGlassCompact;
static NSHashTable<UIVisualEffectView *> *LEMTrackedTabGlass(void) {
    static NSHashTable<UIVisualEffectView *> *views;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ views = [NSHashTable weakObjectsHashTable]; });
    return views;
}
static void LEMRegisterTabGlass(UIVisualEffectView *glass) {
    if (glass && NSThread.isMainThread) [LEMTrackedTabGlass() addObject:glass];
}
// Follow the host controller's own scroll transition; never change the native
// content offset, selected tab, visibility, hit testing or navigation state.
static void LEMUpdateTabGlassCompact(UIViewController *owner, double fraction) {
    if (!NSThread.isMainThread || !isfinite(fraction)) return;
    UIView *root = owner.viewIfLoaded;
    if (!root) return;
    for (UIVisualEffectView *glass in LEMTrackedTabGlass().allObjects) {
        if (!glass.superview || ![glass isDescendantOfView:root]) continue;
        BOOL wasCompact = [objc_getAssociatedObject(glass, &kLEMGlassCompact) boolValue];
        BOOL compact = LEMGlassEnabled() && FBPEnabled(@"lemGlassAutoCompact") &&
            !UIAccessibilityIsReduceMotionEnabled() && fraction >= (wasCompact ? 0.20 : 0.45);
        if (wasCompact == compact) continue;
        LEMOpticalPulse(glass);
        objc_setAssociatedObject(glass, &kLEMGlassCompact, @(compact), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGAffineTransform target = compact ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        // The effect view's layout remains owned by Facebook; animate its layer
        // only, so assigning frame during the host's layout does not accumulate.
        [glass.layer removeAnimationForKey:@"lem.glass.spring"];
        CATransform3D from = glass.layer.presentationLayer ? ((CALayer *)glass.layer.presentationLayer).transform : glass.layer.transform;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        glass.layer.transform = CATransform3DMakeAffineTransform(target);
        [CATransaction commit];
        if (FBPEnabled(@"lemGlassElastic") && !UIAccessibilityIsReduceMotionEnabled()) {
            CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform"];
            spring.fromValue = [NSValue valueWithCATransform3D:from];
            spring.toValue = [NSValue valueWithCATransform3D:glass.layer.transform];
            spring.mass = 0.8; spring.stiffness = 240; spring.damping = 21;
            spring.duration = spring.settlingDuration;
            [glass.layer addAnimation:spring forKey:@"lem.glass.spring"];
        }
    }
}

// Own glass layers only: this never changes Facebook's tap targets.
// Small vector decorations; no external resources or changes to feed images.
static UIImage *LEMChristmasHat(void) {
    static UIImage *hat; static dispatch_once_t once;
    dispatch_once(&once,^{
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40,30)];
        hat=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx){
            UIBezierPath *p=[UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(7,23)];
            [p addCurveToPoint:CGPointMake(25,3) controlPoint1:CGPointMake(9,6) controlPoint2:CGPointMake(16,1)];
            [p addQuadCurveToPoint:CGPointMake(36,13) controlPoint:CGPointMake(34,4)];
            [p addLineToPoint:CGPointMake(26,12)];
            [p addLineToPoint:CGPointMake(29,23)]; [p closePath];
            [[UIColor colorWithRed:0.82 green:0.08 blue:0.14 alpha:1] setFill]; [p fill];
            [[UIColor colorWithRed:0.99 green:0.97 blue:0.94 alpha:1] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(4,20,28,7) cornerRadius:3.5] fill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(31,9,8,8)] fill];
        }];
    }); return hat;
}
static char kLEMChristmasSnowEdge;
static void LEMChristmasGlass(UIVisualEffectView *glass, BOOL nativeTab) {
    if (!glass) return;
    BOOL festive=LEMChristmasTheme();
    glass.layer.borderWidth=festive ? 0.8 : 0;
    glass.layer.borderColor=festive ? [LEMChristmasGold() colorWithAlphaComponent:0.58].CGColor : NULL;
    CAShapeLayer *snow=objc_getAssociatedObject(glass,&kLEMChristmasSnowEdge);
    if (!festive || !nativeTab || CGRectGetWidth(glass.bounds)<100 || CGRectGetHeight(glass.bounds)<20) {
        [snow removeFromSuperlayer];
        objc_setAssociatedObject(glass,&kLEMChristmasSnowEdge,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    glass.layer.cornerRadius=CGRectGetHeight(glass.bounds)/2;
    glass.layer.cornerCurve=kCACornerCurveContinuous;
    if (snow && CGRectEqualToRect(snow.frame,glass.bounds)) return;
    [snow removeFromSuperlayer];
    snow=[CAShapeLayer layer]; snow.frame=glass.bounds;
    snow.fillColor=[UIColor colorWithRed:1 green:0.98 blue:0.95 alpha:0.95].CGColor;
    CGFloat w=CGRectGetWidth(glass.bounds), radius=CGRectGetHeight(glass.bounds)/2;
    CGFloat left=radius*0.7, right=w-left;
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(left,4)];
    [p addQuadCurveToPoint:CGPointMake(radius,0.6) controlPoint:CGPointMake(left+4,0.6)];
    [p addLineToPoint:CGPointMake(w-radius,0.6)];
    [p addQuadCurveToPoint:CGPointMake(right,4) controlPoint:CGPointMake(right-4,0.6)];
    NSUInteger segments=MAX(4,(NSUInteger)((right-left)/20));
    for (NSUInteger i=0;i<segments;i++) {
        CGFloat x=right-(right-left)*(i+1)/segments;
        CGFloat mid=right-(right-left)*(i+0.5)/segments;
        [p addQuadCurveToPoint:CGPointMake(x,4+(i%3)) controlPoint:CGPointMake(mid,8+(i%4)*1.2)];
    }
    [p closePath]; snow.path=p.CGPath;
    [glass.layer addSublayer:snow];
    objc_setAssociatedObject(glass,&kLEMChristmasSnowEdge,snow,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LEMApplyGlassOption(UIView *bar, BOOL enabled, BOOL nativeTab) {
    if (!bar || !NSThread.isMainThread) return;
    UIVisualEffectView *glass = objc_getAssociatedObject(bar, &kLEMGlassView);
    UIView *tint = objc_getAssociatedObject(bar, &kLEMGlassTint);
    LEMMarkSurface(bar, enabled);
    if (!enabled) {
        if (glass) {
            id old = objc_getAssociatedObject(bar, &kLEMOriginalBackground);
            bar.backgroundColor = old == NSNull.null ? nil : old;
            [glass removeFromSuperview];
            objc_setAssociatedObject(bar, &kLEMGlassView, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(bar, &kLEMGlassTint, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(bar, &kLEMOriginalBackground, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (CGRectIsEmpty(bar.bounds)) return;
    LEMClearFullAround(bar);
    // Small navigation surfaces use native glass; full comment sheets retain readable blur.
    BOOL optical = nativeTab || (CGRectGetHeight(bar.bounds) >= 20 && CGRectGetHeight(bar.bounds) <= 160);
    BOOL pure = FBPEnabled(@"lemPureGlass") && !optical;
    if (!glass) {
        objc_setAssociatedObject(bar, &kLEMOriginalBackground, bar.backgroundColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass = [[UIVisualEffectView alloc] initWithEffect:optical ? LEMTabEffect(pure) :
                 [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass.userInteractionEnabled = NO;
        glass.accessibilityElementsHidden = YES;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        glass.clipsToBounds = YES;
        tint = [[UIView alloc] initWithFrame:glass.bounds];
        tint.userInteractionEnabled = NO;
        tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [glass.contentView addSubview:tint];
        [bar insertSubview:glass atIndex:0];
        objc_setAssociatedObject(bar, &kLEMGlassView, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kLEMGlassTint, tint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (bar.backgroundColor != UIColor.clearColor) bar.backgroundColor = UIColor.clearColor;
    if (!CGSizeEqualToSize(glass.bounds.size, bar.bounds.size)) glass.bounds = (CGRect){CGPointZero, bar.bounds.size};
    glass.center = CGPointMake(CGRectGetMidX(bar.bounds), CGRectGetMidY(bar.bounds));
    glass.layer.cornerRadius = MIN(24.0, CGRectGetHeight(bar.bounds) / 2.0);
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    CGFloat transparency = MAX(0.0, MIN(1.0, [FBPPrefs.shared doubleForKey:@"lemGlassTransparency"]));
    BOOL dark = bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (optical && [objc_getAssociatedObject(glass, &kLEMEffectStyle) boolValue] != pure) {
        glass.effect = LEMTabEffect(pure);
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *baseColor = LEMStudioThemeEnabled() ? LEMStudioColor() : (dark ? UIColor.blackColor : UIColor.whiteColor);
    tint.backgroundColor = [baseColor colorWithAlphaComponent:(1.0 - transparency) *
        (LEMStudioThemeEnabled() ? 0.24 : 0.40) + (nativeTab ? 0.16 : 0.06)];
    LEMChristmasGlass(glass,nativeTab);
    if (optical) LEMOpticalRimUpdate(glass);
    if (nativeTab) LEMRegisterTabGlass(glass);
}
// One material per tab hierarchy: floating capsule wins over a native or
// classic wrapper. Do not remove Facebook's own selection indicator.
static BOOL LEMContainsTabClass(UIView *root, NSString *name) {
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithArray:root.subviews];
    for (NSUInteger i=0;i<q.count && i<100;i++) {
        UIView *v=q[i];
        if ([NSStringFromClass(v.class) containsString:name]) return YES;
        if (![v isKindOfClass:UIVisualEffectView.class]) [q addObjectsFromArray:v.subviews];
    }
    return NO;
}
static BOOL LEMTabAncestor(UIView *bar, NSString *name) {
    for (UIView *v=bar.superview;v;v=v.superview)
        if ([NSStringFromClass(v.class) containsString:name]) return YES;
    return NO;
}
static void LEMApplyGlass(UIView *bar) {
    BOOL floating=LEMTabAncestor(bar,@"FBFloatingTabBar") || LEMContainsTabClass(bar,@"FBFloatingTabBar");
    BOOL native=[NSStringFromClass(bar.class) containsString:@"FBNativeTabBar"];
    BOOL covered=!native && (LEMTabAncestor(bar,@"FBNativeTabBar") || LEMContainsTabClass(bar,@"FBNativeTabBar"));
    LEMApplyGlassOption(bar, LEMGlassEnabled() && !floating && !covered, YES);
}


// Hide only identifiable optional tab controls, not arbitrary children or
// primary navigation. Keep selection visible and restore our own changes.
static char kLEMTabHidden;
static NSString *LEMTabPreference(UIView *item) {
    NSString *name = item.accessibilityIdentifier.lowercaseString ?: @"";
    NSString *label = [item.accessibilityLabel.lowercaseString
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    BOOL tabIdentifier = [name containsString:@"tab"];
    if ((tabIdentifier && [name containsString:@"reels"]) ||
        [@[@"reels", @"thước phim"] containsObject:label]) return @"lemHideReelsTab";
    if ((tabIdentifier && [name containsString:@"group"]) ||
        [@[@"groups", @"nhóm"] containsObject:label]) return @"lemHideGroupsTab";
    if ((tabIdentifier && [name containsString:@"marketplace"]) ||
        [label isEqualToString:@"marketplace"]) return @"lemHideMarketplaceTab";
    if ((tabIdentifier && [name containsString:@"friend"]) ||
        [@[@"friends", @"bạn bè"] containsObject:label]) return @"lemHideFriendsTab";
    return nil;
}
static void LEMApplyCustomTabs(UIView *bar) {
    if (!bar || !NSThread.isMainThread) return;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithArray:bar.subviews];
    NSUInteger visited = 0;
    while (queue.count && visited++ < 100) {
        UIView *item = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([item isKindOfClass:UIVisualEffectView.class]) continue;
        NSString *className = NSStringFromClass(item.class);
        BOOL tabClass = [className containsString:@"TabBarItem"] ||
                        [className containsString:@"TabItem"] ||
                        [className containsString:@"TabBarButton"];
        BOOL stackItem = [item.superview isKindOfClass:UIStackView.class] &&
            [((UIStackView *)item.superview).arrangedSubviews containsObject:item];
        BOOL candidate = tabClass || (stackItem && [item isKindOfClass:UIControl.class]);
        NSString *key = candidate ? LEMTabPreference(item) : nil;
        BOOL selected = (item.accessibilityTraits & UIAccessibilityTraitSelected) != 0 ||
            ([item isKindOfClass:UIControl.class] && ((UIControl *)item).selected);
        NSNumber *previous = objc_getAssociatedObject(item, &kLEMTabHidden);
        BOOL hide = key.length && FBPEnabled(key) && !selected;
        if (hide) {
            if (!previous) objc_setAssociatedObject(item, &kLEMTabHidden, @(item.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!item.hidden) item.hidden = YES;
        } else if (previous) {
            item.hidden = previous.boolValue;
            objc_setAssociatedObject(item, &kLEMTabHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!candidate || !key) [queue addObjectsFromArray:item.subviews];
    }
}


#pragma mark - Tab bar

%group FBPTabBar

%hook FBTabBarContainerView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBTabBarContainerView.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
    LEMApplyGlass((UIView *)self);
    LEMApplyCustomTabs((UIView *)self);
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

#pragma mark - Liquid glass tab bar

// Facebook paints the floating bar's capsule on the view it wraps the bar in:
// that view carries the fill, the hairline border and the corner radius that
// clips whatever sits inside it, so the glass goes there and the capsule shape
// costs nothing. The selection pill behind it is Facebook's own, built when a
// flag of theirs is set, so it is asked for rather than drawn here.
static const NSInteger kFBPTabBarGlassTag = 0x46424C47;
static const void *kFBPSavedBarFill   = &kFBPSavedBarFill;
static const void *kFBPSavedBarBorder = &kFBPSavedBarBorder;
static char kLEMSavedInnerFill;

static void FBPApplyTabBarGlass(UIView *bar) {
    UIView *capsule = bar.superview;
    if (!capsule) return;
    // Clear only our generic glass before painting the floating capsule.
    LEMApplyGlassOption(capsule,NO,YES);
    LEMApplyGlassOption(bar,NO,YES);
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (!glassClass) {
        LEMApplyGlass(capsule);
        return;
    }
    UIVisualEffectView *glass =
        (UIVisualEffectView *)[capsule viewWithTag:kFBPTabBarGlassTag];

    BOOL enabled = LEMGlassEnabled();
    LEMMarkSurface(capsule, enabled);
    if (!enabled) {
        if (!glass) return;
        [glass removeFromSuperview];
        id fill = objc_getAssociatedObject(capsule, kFBPSavedBarFill);
        NSNumber *border = objc_getAssociatedObject(capsule, kFBPSavedBarBorder);
        capsule.backgroundColor = (fill == NSNull.null) ? nil : fill;
        capsule.layer.borderWidth = border.doubleValue;
        id inner = objc_getAssociatedObject(bar, &kLEMSavedInnerFill);
        if (inner) bar.backgroundColor = inner == NSNull.null ? nil : inner;
        objc_setAssociatedObject(bar, &kLEMSavedInnerFill, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kFBPSavedBarFill, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kFBPSavedBarBorder, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    LEMClearFullAround(capsule);
    SEL pillOnGlass = NSSelectorFromString(@"setUsesLiquidGlassBackground:");
    if ([bar respondsToSelector:pillOnGlass]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, pillOnGlass, YES);
    }

    if (!glass) {
        BOOL pure = NO; // regular native material improves icon contrast
        UIVisualEffect *effect = LEMTabEffect(pure);
        if (![effect isKindOfClass:UIVisualEffect.class]) return;
        objc_setAssociatedObject(capsule, kFBPSavedBarFill,
                                 capsule.backgroundColor ?: (id)NSNull.null,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kFBPSavedBarBorder,
                                 @(capsule.layer.borderWidth),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(bar, &kLEMSavedInnerFill,
            bar.backgroundColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.tag = kFBPTabBarGlassTag;
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass.userInteractionEnabled = NO;
        glass.autoresizingMask =
            UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [capsule insertSubview:glass atIndex:0];
    }
    if (!CGSizeEqualToSize(glass.bounds.size, capsule.bounds.size)) glass.bounds = (CGRect){CGPointZero, capsule.bounds.size};
    glass.center = CGPointMake(CGRectGetMidX(capsule.bounds), CGRectGetMidY(capsule.bounds));
    capsule.backgroundColor = UIColor.clearColor;
    bar.backgroundColor = UIColor.clearColor;
    capsule.layer.borderWidth = 0.0;
    CGFloat transparency = MAX(0.0, MIN(1.0, [FBPPrefs.shared doubleForKey:@"lemGlassTransparency"]));
    BOOL dark = capsule.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL pure = NO;
    if ([objc_getAssociatedObject(glass, &kLEMEffectStyle) boolValue] != pure) {
        glass.effect = LEMTabEffect(pure);
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *baseColor = LEMStudioThemeEnabled() ? LEMStudioColor() : (dark ? UIColor.blackColor : UIColor.whiteColor);
    glass.contentView.backgroundColor = [baseColor colorWithAlphaComponent:(1.0 - transparency) *
        (LEMStudioThemeEnabled() ? 0.24 : 0.40) + 0.16];
    glass.clipsToBounds=YES;
    glass.layer.cornerRadius=MIN(CGRectGetHeight(glass.bounds)/2,MAX(0,capsule.layer.cornerRadius));
    glass.layer.cornerCurve=kCACornerCurveContinuous;
    LEMChristmasGlass(glass,YES);
    // UIGlassEffect already draws a native edge. Avoid a second rim.
    CAGradientLayer *rim=objc_getAssociatedObject(glass,&kLEMOpticalRim);
    [rim removeFromSuperlayer];
    objc_setAssociatedObject(glass,&kLEMOpticalRim,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(glass,&kLEMOpticalGeometry,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    LEMRegisterTabGlass(glass);
}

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
    FBPApplyTabBarGlass((UIView *)self);
    LEMApplyCustomTabs((UIView *)self);
}

%end

%hook FBNativeTabBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBNativeTabBar.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
    LEMApplyGlass((UIView *)self);
    LEMApplyCustomTabs((UIView *)self);
}

%end

%end // FBPLiquidTabBar

static NSString *LEMNormalizedName(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSArray *parts = [value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) [words addObject:part];
    return [[words componentsJoinedByString:@" "] lowercaseString];
}

// Legacy seasonal helpers remain referenced, but Pure Edition disables them.
// All local badge scans, text rewrites and decoration overlays are removed.
static void LEMRefreshWordmark(UIWindow *window);
static void LEMRefreshSakuraEffects(UIWindow *window);
static void LEMStartThemeMaintenance(void) {
    if (!FBPEnabled(@"lemStudioBranding") && !FBPEnabled(@"lemStudioSakura")) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimer *timer=[NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *tick) {
                UIWindow *window=[FBPToastWindow appKeyWindow];
                if (FBPEnabled(@"lemStudioBranding")) LEMRefreshWordmark(window);
                if (FBPEnabled(@"lemStudioSakura")) LEMRefreshSakuraEffects(window);
            }];
            [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        });
    });
}

static char kLEMScreenHeader;
static char kLEMScreenHeaderScan;
static BOOL LEMKnownHeader(UIView *v) {
    NSString *cn=NSStringFromClass(v.class);
    return [cn containsString:@"FBNavigationBar"] || [cn containsString:@"FBMovableNavigationBarView"];
}
static BOOL LEMTargetHeaderTitle(UIView *v) {
    NSString *title=[v isKindOfClass:UILabel.class] ? ((UILabel *)v).text : v.accessibilityLabel;
    NSString *t=LEMNormalizedName(title);
    return [t isEqualToString:@"reels"] || [t isEqualToString:@"thông báo"] || [t isEqualToString:@"notifications"] || (FBPEnabled(@"lemFullGlass") && [@[@"bạn bè",@"friends",@"tìm kiếm",@"search",@"menu",@"trang cá nhân",@"profile",@"cài đặt",@"settings",@"video",@"nhóm",@"groups"] containsObject:t]);
}
static BOOL LEMCompactTopRow(UIView *v, UIView *root) {
    if (!v || v==root || [v isKindOfClass:UIScrollView.class] || v.hidden || v.alpha<0.1) return NO;
    CGRect f=[v convertRect:v.bounds toView:root];
    CGFloat top=root.safeAreaInsets.top;
    return f.size.width>=root.bounds.size.width*0.70 && f.size.height>=36 && f.size.height<=100 &&
        CGRectGetMinY(f)>=MAX(-2,top-20) && CGRectGetMinY(f)<=top+85 &&
        CGRectGetMaxY(f)<=top+150;
}
// Conservative fallback for Reels/Notifications: only a compact top row
// containing the actual title, never the video, list, or entire screen.
static void LEMApplyScreenHeader(UIViewController *vc) {
    UIView *root=vc.viewIfLoaded;
    if (!root || !root.window || !NSThread.isMainThread) return;
    UIView *old=objc_getAssociatedObject(vc,&kLEMScreenHeader);
    BOOL enabled=LEMGlassEnabled() && FBPEnabled(@"lemGlassHeader") && FBPEnabled(@"lemGlassSecondaryHeaders");
    if (!enabled) {
        if (old) LEMApplyGlassOption(old,NO,NO);
        objc_setAssociatedObject(vc,&kLEMScreenHeader,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSString *cn=NSStringFromClass(vc.class).lowercaseString;
    if (![cn hasPrefix:@"fb"] && ![cn hasPrefix:@"bk"]) return;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    NSNumber *last=objc_getAssociatedObject(vc,&kLEMScreenHeaderScan);
    if (last && now-last.doubleValue<0.25) return;
    objc_setAssociatedObject(vc,&kLEMScreenHeaderScan,@(now),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:root.subviews];
    UIView *candidate=nil;
    for (NSUInteger i=0;i<queue.count && i<240;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.1 || [v isKindOfClass:UIVisualEffectView.class]) continue;
        CGRect f=[v convertRect:v.bounds toView:root];
        if (CGRectGetMinY(f)>root.safeAreaInsets.top+150) continue;
        if ([v isKindOfClass:UIScrollView.class]) continue;
        if (LEMTargetHeaderTitle(v)) {
            for (UIView *p=v;p && p!=root;p=p.superview) {
                if (LEMKnownHeader(p)) break;
                if (LEMCompactTopRow(p,root) && p.subviews.count>=2) {
                    candidate=p; break;
                }
            }
        }
        if (candidate) break;
        [queue addObjectsFromArray:v.subviews];
    }
    if (candidate) {
        // Avoid layering on a native navigation bar or another owned surface.
        NSMutableArray<UIView *> *children=[NSMutableArray arrayWithArray:candidate.subviews];
        for (NSUInteger i=0;i<children.count && i<100;i++) {
            UIView *v=children[i];
            if (LEMKnownHeader(v) || objc_getAssociatedObject(v,&kLEMGlassView)) { candidate=nil; break; }
            if (![v isKindOfClass:UIVisualEffectView.class]) [children addObjectsFromArray:v.subviews];
        }
    }
    if (old && old!=candidate) LEMApplyGlassOption(old,NO,NO);
    if (candidate) {
        LEMApplyGlassOption(candidate,YES,NO);
        if (old!=candidate) FBPTraceLine(@"[LEM Glass] secondary header · %@",NSStringFromClass(candidate.class));
    }
    objc_setAssociatedObject(vc,&kLEMScreenHeader,candidate,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Reels controls: decorate only existing controls in the real player.
// No new playback targets, no synthetic seek, no change to native visibility.
static char kLEMReelsGlass;
static char kLEMReelsOldBackground;
static char kLEMReelsStyle;
static char kLEMReelsTracked;
static char kLEMReelsLogged;
static NSInteger LEMReelsControlKind(UIView *v) {
    if ([v isKindOfClass:UISlider.class]) return 2;
    if (![v isKindOfClass:UIControl.class] &&
        !(v.accessibilityTraits & UIAccessibilityTraitButton)) return 0;
    NSString *label=LEMNormalizedName(v.accessibilityLabel);
    NSString *ident=LEMNormalizedName(v.accessibilityIdentifier);
    NSString *cn=NSStringFromClass(v.class).lowercaseString;
    if ([v isKindOfClass:UIButton.class] && !label.length)
        label=LEMNormalizedName(((UIButton *)v).currentTitle);
    NSArray<NSString *> *exact=@[@"play",@"pause",@"play video",@"pause video",@"phát",@"tạm dừng",
        @"phát video",@"tạm dừng video",@"phát/tạm dừng",@"play/pause",
        @"rewind 5 seconds",@"forward 5 seconds",@"skip forward 5 seconds",@"skip back 5 seconds",
        @"tua lùi 5 giây",@"tua tới 5 giây",@"tua tiến 5 giây",@"lùi 5 giây",@"tiến 5 giây"];
    if ([exact containsObject:label]) return 1;
    for (NSString *token in @[@"playpause",@"play_pause",@"playbutton",@"pausebutton",
                               @"seekforward",@"seekbackward",@"skipforward",@"skipbackward",
                               @"rewindbutton",@"fastforwardbutton"]) {
        if ([ident containsString:token] || [cn containsString:token]) return 1;
    }
    return 0;
}
@interface LEMReelsGlassTouch : NSObject
+ (instancetype)shared;
- (void)pressed:(UIControl *)sender;
@end
@implementation LEMReelsGlassTouch
+ (instancetype)shared {
    static LEMReelsGlassTouch *target;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ target=[LEMReelsGlassTouch new]; });
    return target;
}
- (void)pressed:(UIControl *)sender {
    if (!LEMGlassEnabled() || !FBPEnabled(@"lemGlassReelsControls") ||
        !FBPEnabled(@"lemGlassElastic") || UIAccessibilityIsReduceMotionEnabled()) return;
    UIVisualEffectView *glass=objc_getAssociatedObject(sender,&kLEMReelsGlass);
    if (!glass || !glass.superview) return;
    LEMOpticalPulse(glass);
    CAKeyframeAnimation *bounce=[CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    bounce.values=@[@1,@0.92,@1.035,@1];
    bounce.keyTimes=@[@0,@0.23,@0.64,@1];
    bounce.duration=0.32;
    bounce.timingFunctions=@[
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    [glass.layer addAnimation:bounce forKey:@"lem.reels.touch"];
}
@end
static void LEMRemoveReelsGlass(UIView *control) {
    UIVisualEffectView *glass=objc_getAssociatedObject(control,&kLEMReelsGlass);
    if (!glass) return;
    [glass removeFromSuperview];
    id old=objc_getAssociatedObject(control,&kLEMReelsOldBackground);
    if (old && control.backgroundColor==UIColor.clearColor)
        control.backgroundColor=old==NSNull.null ? nil : old;
    if ([control isKindOfClass:UIControl.class])
        [(UIControl *)control removeTarget:[LEMReelsGlassTouch shared] action:@selector(pressed:) forControlEvents:UIControlEventTouchDown];
    objc_setAssociatedObject(control,&kLEMReelsGlass,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(control,&kLEMReelsOldBackground,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(control,&kLEMReelsStyle,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LEMStyleReelsControl(UIView *control, NSInteger kind) {
    UIVisualEffectView *glass=objc_getAssociatedObject(control,&kLEMReelsGlass);
    BOOL pure=FBPEnabled(@"lemPureGlass");
    if (!glass) {
        glass=[[UIVisualEffectView alloc] initWithEffect:LEMTabEffect(pure)];
        glass.userInteractionEnabled=NO;
        glass.accessibilityElementsHidden=YES;
        glass.clipsToBounds=YES;
        glass.layer.cornerCurve=kCACornerCurveContinuous;
        [control insertSubview:glass atIndex:0];
        objc_setAssociatedObject(control,&kLEMReelsGlass,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control,&kLEMReelsStyle,@(pure),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (kind==1) {
            objc_setAssociatedObject(control,&kLEMReelsOldBackground,control.backgroundColor ?: (id)NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            control.backgroundColor=UIColor.clearColor;
        }
        if ([control isKindOfClass:UIControl.class])
            [(UIControl *)control addTarget:[LEMReelsGlassTouch shared] action:@selector(pressed:) forControlEvents:UIControlEventTouchDown];
    }
    if ([objc_getAssociatedObject(control,&kLEMReelsStyle) boolValue]!=pure) {
        glass.effect=LEMTabEffect(pure);
        objc_setAssociatedObject(control,&kLEMReelsStyle,@(pure),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect frame=control.bounds;
    if (kind==2) {
        // Use the native seek slider's real track geometry, never its value.
        UISlider *slider=(UISlider *)control;
        CGRect track=[slider trackRectForBounds:slider.bounds];
        if (CGRectIsEmpty(track)) track=CGRectInset(control.bounds,2,0);
        frame=CGRectMake(CGRectGetMinX(track),CGRectGetMidY(track)-5,CGRectGetWidth(track),10);
        glass.autoresizingMask=UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    } else {
        // Native hit target stays intact; only the owned background becomes round.
        CGFloat diameter=MIN(CGRectGetWidth(frame),CGRectGetHeight(frame));
        frame=CGRectMake(CGRectGetMidX(frame)-diameter/2,CGRectGetMidY(frame)-diameter/2,diameter,diameter);
        glass.autoresizingMask=UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    if (!CGRectEqualToRect(glass.frame,frame)) glass.frame=frame;
    glass.layer.cornerRadius=CGRectGetHeight(frame)/2;
    glass.contentView.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:pure ? 0.10 : 0.20];
    LEMOpticalRimUpdate(glass);
}
static void LEMScanReelsControls(UIViewController *vc) {
    if (!NSThread.isMainThread) return;
    Class player=NSClassFromString(@"FBVideoHomeUnifiedPlayerViewController");
    if (!player || ![vc isKindOfClass:player]) return;
    NSHashTable<UIView *> *previous=objc_getAssociatedObject(vc,&kLEMReelsTracked);
    UIView *root=vc.viewIfLoaded;
    if (!root || !root.window || !LEMGlassEnabled() || !FBPEnabled(@"lemGlassReelsControls")) {
        for (UIView *v in previous.allObjects) LEMRemoveReelsGlass(v);
        objc_setAssociatedObject(vc,&kLEMReelsTracked,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSHashTable<UIView *> *current=[NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:root.subviews];
    NSUInteger buttons=0,sliders=0;
    for (NSUInteger i=0;i<queue.count && i<700 && buttons+sliders<8;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.05 || [v isKindOfClass:UIVisualEffectView.class]) continue;
        CGRect f=[v convertRect:v.bounds toView:root];
        if (!CGRectIntersectsRect(root.bounds,f)) continue;
        NSInteger kind=LEMReelsControlKind(v);
        if (kind==1) {
            CGFloat x=CGRectGetMidX(f)/MAX(1,CGRectGetWidth(root.bounds));
            CGFloat y=CGRectGetMidY(f)/MAX(1,CGRectGetHeight(root.bounds));
            if (f.size.width>=28 && f.size.width<=110 && f.size.height>=28 && f.size.height<=110 &&
                x>=0.13 && x<=0.82 && y>=0.22 && y<=0.76) {
                LEMStyleReelsControl(v,kind); [current addObject:v]; buttons++; continue;
            }
        } else if (kind==2 && f.size.width>=CGRectGetWidth(root.bounds)*0.45 && f.size.height<=65 &&
                   CGRectGetMidY(f)>=CGRectGetHeight(root.bounds)*0.60) {
            LEMStyleReelsControl(v,kind); [current addObject:v]; sliders++; continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    for (UIView *v in previous.allObjects) if (![current containsObject:v]) LEMRemoveReelsGlass(v);
    objc_setAssociatedObject(vc,&kLEMReelsTracked,current,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Log only counts (not titles, video identifiers or account data).
    NSString *signature=[NSString stringWithFormat:@"%lu/%lu",(unsigned long)buttons,(unsigned long)sliders];
    if (![signature isEqualToString:objc_getAssociatedObject(vc,&kLEMReelsLogged)]) {
        objc_setAssociatedObject(vc,&kLEMReelsLogged,signature,OBJC_ASSOCIATION_COPY_NONATOMIC);
        FBPTraceLine(@"[LEM Glass] Reels controls=%lu sliders=%lu",(unsigned long)buttons,(unsigned long)sliders);
    }
}
%group LEMReelsGlassControls
%hook FBVideoHomeUnifiedPlayerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    LEMScanReelsControls((UIViewController *)self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    LEMScanReelsControls((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    NSHashTable<UIView *> *previous=objc_getAssociatedObject(self,&kLEMReelsTracked);
    for (UIView *v in previous.allObjects) LEMRemoveReelsGlass(v);
    objc_setAssociatedObject(self,&kLEMReelsTracked,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end
%end

// Full Glass beta: scope decoration to small, identifiable controls.
// Never change a list model, content cell, text, hit testing or video surface.
static char kLEMFullGlassViews;
static char kLEMFullGlassTime;
static char kLEMFullGlassColor;
static BOOL LEMFullScope(UIViewController *vc) {
    NSString *n=NSStringFromClass(vc.class).lowercaseString;
    if (![n hasPrefix:@"fb"] && ![n hasPrefix:@"bk"]) return NO;
    for (NSString *key in @[@"bookmark",@"notification",@"profile",@"friend",@"search",@"comment",@"composer",@"setting",@"menu",@"sheet"])
        if ([n containsString:key]) return YES;
    return NO;
}
static BOOL LEMFullCandidate(UIView *v, UIView *root) {
    if (![v isKindOfClass:UIControl.class] || !v.userInteractionEnabled || [v isKindOfClass:UIScrollView.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class] ||
        [v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class] ||
        [v isKindOfClass:UIVisualEffectView.class]) return NO;
    NSString *cn=NSStringFromClass(v.class).lowercaseString;
    if ([cn containsString:@"cell"] || [cn containsString:@"player"] || [cn containsString:@"tabbar"]) return NO;
    if (![v isKindOfClass:UIButton.class] &&
        !(v.isAccessibilityElement && (v.accessibilityTraits & UIAccessibilityTraitButton))) return NO;
    CGRect f=[v convertRect:v.bounds toView:root];
    if (!CGRectIntersectsRect(root.bounds,f) || f.size.height<32 || f.size.height>80 ||
        f.size.width<42 || f.size.width>root.bounds.size.width-8) return NO;
    // Only existing rounded neutral fills; preserve blue and destructive actions.
    UIColor *c=[v.backgroundColor resolvedColorWithTraitCollection:v.traitCollection];
    CGFloat red=0,green=0,blue=0,alpha=0;
    if (![c getRed:&red green:&green blue:&blue alpha:&alpha] || alpha<0.3 ||
        MAX(red,MAX(green,blue))-MIN(red,MIN(green,blue))>0.12 ||
        v.layer.cornerRadius<6) return NO;
    return YES;
}
static void LEMFullRemove(UIView *v) {
    UIVisualEffectView *g=objc_getAssociatedObject(v,&kLEMFullGlassLayer);
    if (!g) return;
    [g removeFromSuperview];
    id old=objc_getAssociatedObject(v,&kLEMFullGlassColor);
    if ([v.backgroundColor isEqual:UIColor.clearColor])
        v.backgroundColor=old==NSNull.null ? nil : old;
    objc_setAssociatedObject(v,&kLEMFullGlassLayer,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(v,&kLEMFullGlassColor,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Reject a control if it is inside another glass host, or already draws
// a native visual effect. Only ignore its own optional background.
static BOOL LEMFullConflict(UIView *v, UIView *root) {
    UIView *own=objc_getAssociatedObject(v,&kLEMFullGlassLayer);
    for (UIView *p=v;p;p=p.superview) {
        if (objc_getAssociatedObject(p,&kLEMGlassView) ||
            objc_getAssociatedObject(p,&kLEMReelsGlass) ||
            [objc_getAssociatedObject(p,@selector(lemGlassSurfaceMarker)) boolValue] ||
            (p!=v && objc_getAssociatedObject(p,&kLEMFullGlassLayer)) ||
            [p isKindOfClass:UIVisualEffectView.class] ||
            LEMKnownHeader(p)) return YES;
        NSString *cn=NSStringFromClass(p.class).lowercaseString;
        if ([cn containsString:@"tabbar"] || [cn containsString:@"player"] ||
            [cn containsString:@"navigationbar"]) return YES;
        for (UIView *child in p.subviews) {
            if (child==own || child.hidden || child.alpha<0.05) continue;
            if ([child isKindOfClass:UIVisualEffectView.class]) {
                CGRect f=[v convertRect:v.bounds toView:p];
                CGRect g=[child convertRect:child.bounds toView:p];
                CGRect overlap=CGRectIntersection(f,g);
                if (!CGRectIsNull(overlap) && CGRectGetWidth(overlap)*CGRectGetHeight(overlap)>0.2*CGRectGetWidth(f)*CGRectGetHeight(f))
                    return YES;
            }
        }
        if (p==root) break;
    }
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithArray:v.subviews];
    for (NSUInteger i=0;i<q.count && i<100;i++) {
        UIView *child=q[i];
        if (child==own || child.hidden || child.alpha<0.05) continue;
        if ([child isKindOfClass:UIVisualEffectView.class] ||
            objc_getAssociatedObject(child,&kLEMGlassView) ||
            objc_getAssociatedObject(child,&kLEMReelsGlass) ||
            objc_getAssociatedObject(child,&kLEMFullGlassLayer)) return YES;
        [q addObjectsFromArray:child.subviews];
    }
    return NO;
}
static void LEMFullStyle(UIView *v) {
    UIVisualEffectView *g=objc_getAssociatedObject(v,&kLEMFullGlassLayer);
    if (!g) {
        objc_setAssociatedObject(v,&kLEMFullGlassColor,v.backgroundColor ?: (id)NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        g=[[UIVisualEffectView alloc] initWithEffect:LEMTabEffect(NO)];
        g.userInteractionEnabled=NO;
        g.accessibilityElementsHidden=YES;
        g.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        g.clipsToBounds=YES;
        g.layer.cornerCurve=kCACornerCurveContinuous;
        [v insertSubview:g atIndex:0];
        objc_setAssociatedObject(v,&kLEMFullGlassLayer,g,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        v.backgroundColor=UIColor.clearColor;
    }
    if (!CGRectEqualToRect(g.frame,v.bounds)) g.frame=v.bounds;
    g.layer.cornerRadius=MIN(v.layer.cornerRadius,v.bounds.size.height/2);
    UIColor *base=v.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark ? UIColor.blackColor : UIColor.whiteColor;
    g.contentView.backgroundColor=[base colorWithAlphaComponent:0.20];
}
static void LEMFullScan(UIViewController *vc) {
    if (!NSThread.isMainThread) return;
    NSHashTable<UIView *> *old=objc_getAssociatedObject(vc,&kLEMFullGlassViews);
    if (!LEMFullScope(vc)) return;
    UIView *root=vc.viewIfLoaded;
    if (!root.window || !LEMGlassEnabled() || !FBPEnabled(@"lemFullGlass")) {
        for (UIView *v in old.allObjects) LEMFullRemove(v);
        objc_setAssociatedObject(vc,&kLEMFullGlassViews,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    NSNumber *last=objc_getAssociatedObject(vc,&kLEMFullGlassTime);
    if (last && now-last.doubleValue<0.6) return;
    objc_setAssociatedObject(vc,&kLEMFullGlassTime,@(now),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSHashTable<UIView *> *next=[NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithArray:root.subviews];
    for (NSUInteger i=0;i<q.count && i<360 && next.count<12;i++) {
        UIView *v=q[i];
        if (v.hidden || v.alpha<0.1 || [v isKindOfClass:UIVisualEffectView.class]) continue;
        if (objc_getAssociatedObject(v,&kLEMGlassView) || objc_getAssociatedObject(v,&kLEMReelsGlass)) continue;
        CGRect f=[v convertRect:v.bounds toView:root];
        if (!CGRectIntersectsRect(root.bounds,f)) continue;
        if ((objc_getAssociatedObject(v,&kLEMFullGlassLayer) || LEMFullCandidate(v,root)) && !LEMFullConflict(v,root)) {
            LEMFullStyle(v); [next addObject:v]; continue;
        }
        [q addObjectsFromArray:v.subviews];
    }
    for (UIView *v in old.allObjects) if (![next containsObject:v]) LEMFullRemove(v);
    if (next.count!=old.count) FBPTraceLine(@"[LEM Full Glass] %@ controls=%lu",NSStringFromClass(vc.class),(unsigned long)next.count);
    objc_setAssociatedObject(vc,&kLEMFullGlassViews,next,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Optional local name ornament. It is intentionally an unsealed blue check,
// not the Meta verification seal. No native text, account state or model is edited.
static char kLEMLocalCheckView;
static BOOL LEMLocalNameContext(UIView *v) {
    for (UIView *p=v;p;p=p.superview) {
        NSString *cn=NSStringFromClass(p.class).lowercaseString;
        if ([cn hasPrefix:@"fbp"] || [cn containsString:@"setting"] ||
            [cn containsString:@"composer"] || [cn containsString:@"search"]) return NO;
        if ([cn containsString:@"feed"] || [cn containsString:@"comment"] ||
            [cn containsString:@"profile"] || [cn containsString:@"storyheader"]) return YES;
    }
    return NO;
}
static void LEMRemoveLocalCheck(UIView *v) {
    UIImageView *mark=objc_getAssociatedObject(v,&kLEMLocalCheckView);
    if (mark) [mark removeFromSuperview];
    objc_setAssociatedObject(v,&kLEMLocalCheckView,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LEMLayoutLocalCheck(UIView *v, NSString *text, CGRect glyphRect, CGFloat fontSize) {
    if (!NSThread.isMainThread) return;
    NSString *target=[FBPPrefs.shared stringForKey:@"lemLocalCheckName"];
    if (!FBPEnabled(@"lemLocalCheck") || FBPEnabled(@"lemGraphicsSafeMode") ||
        !v.window || v.hidden || v.alpha<0.1 || !target.length ||
        ![target isEqualToString:text] || !LEMLocalNameContext(v) ||
        CGRectIsEmpty(glyphRect) || CGRectGetHeight(glyphRect)>fontSize*1.6) {
        LEMRemoveLocalCheck(v); return;
    }
    UIView *host=v.superview;
    if (!host) { LEMRemoveLocalCheck(v); return; }
    CGRect f=[v convertRect:glyphRect toView:host];
    CGFloat size=MAX(10,MIN(15,fontSize*0.90));
    CGRect markFrame=CGRectMake(CGRectGetMaxX(f)+3,CGRectGetMidY(f)-size/2,size,size);
    UIImageView *mark=objc_getAssociatedObject(v,&kLEMLocalCheckView);
    if (!CGRectContainsRect(host.bounds,markFrame)) { LEMRemoveLocalCheck(v); return; }
    for (UIView *sibling in host.subviews) {
        if (sibling==v || sibling==mark || sibling.hidden || sibling.alpha<0.1) continue;
        if (CGRectIntersectsRect(CGRectInset(sibling.frame,0.5,0.5),markFrame)) {
            LEMRemoveLocalCheck(v); return;
        }
    }
    if (!mark) {
        UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
        UIImage *image=[UIImage systemImageNamed:@"checkmark" withConfiguration:config];
        if (!image) return;
        mark=[[UIImageView alloc] initWithImage:image];
        mark.tintColor=[UIColor colorWithRed:0.10 green:0.52 blue:0.98 alpha:1];
        mark.contentMode=UIViewContentModeScaleAspectFit;
        mark.userInteractionEnabled=NO;
        mark.isAccessibilityElement=NO;
        objc_setAssociatedObject(v,&kLEMLocalCheckView,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (mark.superview!=host) { [mark removeFromSuperview]; [host addSubview:mark]; }
    if (!CGRectEqualToRect(mark.frame,markFrame)) mark.frame=markFrame;
}
%group LEMLocalCheckHooks
%hook UILabel
- (void)layoutSubviews {
    %orig;
    if (!FBPEnabled(@"lemLocalCheck") && !objc_getAssociatedObject(self,&kLEMLocalCheckView)) return;
    if (self.numberOfLines!=1) { LEMRemoveLocalCheck(self); return; }
    CGRect textRect=[self textRectForBounds:self.bounds limitedToNumberOfLines:1];
    LEMLayoutLocalCheck(self,self.text ?: self.attributedText.string,textRect,self.font.pointSize);
}
- (void)didMoveToWindow {
    %orig;
    if (!self.window) LEMRemoveLocalCheck(self);
}
%end
%hook UITextView
- (void)layoutSubviews {
    %orig;
    if (!FBPEnabled(@"lemLocalCheck") && !objc_getAssociatedObject(self,&kLEMLocalCheckView)) return;
    if (self.editable || self.selectable || !self.text.length ||
        ![[FBPPrefs.shared stringForKey:@"lemLocalCheckName"] isEqualToString:self.text]) {
        LEMRemoveLocalCheck(self); return;
    }
    // TextKit geometry for non-editable name views only.
    NSLayoutManager *lm=self.layoutManager;
    NSRange range=[lm glyphRangeForTextContainer:self.textContainer];
    CGRect f=[lm boundingRectForGlyphRange:range inTextContainer:self.textContainer];
    f.origin.x+=self.textContainerInset.left;
    f.origin.y+=self.textContainerInset.top;
    LEMLayoutLocalCheck(self,self.text,f,self.font ? self.font.pointSize : 14);
}
- (void)didMoveToWindow {
    %orig;
    if (!self.window) LEMRemoveLocalCheck(self);
}
%end
%end

%group LEMCommentGlass
%hook UIViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (!self.isViewLoaded || !self.view.window) return;
    LEMApplyScreenHeader(self);
    LEMFullScan(self);
    NSString *name = NSStringFromClass(self.class).lowercaseString;
    if (![name hasPrefix:@"fb"] || ![name containsString:@"comment"]) return;
    UIViewController *host = self.navigationController ?: self;
    if (!host.presentingViewController) return;
    UIView *surface = self.view;
    if (!surface || [surface isKindOfClass:UIScrollView.class]) return;
    BOOL enabled = LEMGlassEnabled() && FBPEnabled(@"lemGlassComments");
    // Only the controller surface, not individual cells.
    LEMApplyGlassOption(surface, enabled, NO);
}
%end
%end

// The tab bar slides away as the user scrolls; the toast stack follows it so a
// progress pill never sits over content or floats in empty space.
%group FBPTabBarOffset

%hook FBTabBarAndContentViewController

- (void)setTabBarViewOffsetFraction:(double)fraction animationKind:(NSUInteger)kind {
    FBPTraceFire("chrome.FBTabBarAndContentViewController.setTabBarViewOffsetFraction");
    %orig;
    LEMUpdateTabGlassCompact((UIViewController *)self, fraction);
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
    NSString *className=NSStringFromClass(candidate.class).lowercaseString;
    NSString *label=candidate.accessibilityLabel.lowercaseString;
    BOOL logoClass=[className containsString:@"wordmark"] ||
        [className containsString:@"facebooklogo"];
    BOOL exactLabel=[label isEqualToString:@"facebook"];
    BOOL labelText=[candidate isKindOfClass:UILabel.class] &&
        [((UILabel *)candidate).text.lowercaseString isEqualToString:@"facebook"];
    if ([candidate isKindOfClass:UIControl.class]) return NO;
    if (!(logoClass || labelText || (exactLabel && ([candidate isKindOfClass:UIImageView.class] ||
        [className containsString:@"image"] || [className containsString:@"text"] ||
        [className containsString:@"logo"])))) return NO;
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
static __weak UIView *gLEMBrandView = nil;
static __weak UILabel *gLEMBrandLabel = nil;
static float gLEMBrandOriginalOpacity = 1;
// Narrow fallback for the unlabelled 128x32 image observed in Facebook 589
// on iPhone 14 Pro Max. Require a matching navigation wrapper and position.
static BOOL LEMBrandFallback(UIView *logo, UIWindow *window) {
    if (![logo isKindOfClass:UIImageView.class] || !window || logo.window!=window) return NO;
    UIImageView *image=(UIImageView *)logo;
    if (!image.image || image.image.size.height<=0 ||
        image.image.size.width/image.image.size.height<3.0) return NO;
    CGRect r=[logo convertRect:logo.bounds toView:window];
    if (fabs(r.size.width-128)>3 || fabs(r.size.height-32)>3 ||
        CGRectGetMinX(r)<28 || CGRectGetMinX(r)>65 ||
        CGRectGetMidY(r)<window.safeAreaInsets.top+12 ||
        CGRectGetMidY(r)>window.safeAreaInsets.top+55) return NO;
    BOOL wrapper=NO, navigation=NO;
    for (UIView *p=logo.superview;p && p!=window;p=p.superview) {
        if (p.hidden || p.alpha<0.05) return NO;
        NSString *cn=NSStringFromClass(p.class);
        if ([cn containsString:@"FDSTouchStatePassThroughWrapperView"]) wrapper=YES;
        if ([cn containsString:@"NavigationBar"] || [cn containsString:@"NavHeader"]) navigation=YES;
    }
    return wrapper && navigation;
}
static BOOL LEMBrandGeometry(UIView *logo, UIWindow *window) {
    if (!logo || !window || logo.window != window || !logo.superview || logo.hidden) return NO;
    if (!FBPIsWordmarkView(logo) && !LEMBrandFallback(logo,window)) return NO;
    for (UIView *p=logo.superview;p && p!=window;p=p.superview) if (p.hidden || p.alpha<0.05) return NO;
    CGRect r=[logo convertRect:logo.bounds toView:window];
    return !CGRectIsEmpty(r) && r.size.width>=55 && r.size.width<=CGRectGetWidth(window.bounds)*0.76 &&
        r.size.height>=10 && r.size.height<=64 && r.size.width>r.size.height*1.65 &&
        CGRectGetMinY(r)>=window.safeAreaInsets.top-8 &&
        CGRectGetMaxY(r)<=window.safeAreaInsets.top+100 && CGRectGetMinX(r)>=0 &&
        CGRectGetMinX(r)<CGRectGetWidth(window.bounds)*0.40;
}
static void LEMRestoreWordmark(void) {
    UIView *old=gLEMBrandView;
    if (old && old.layer.opacity==0) old.layer.opacity=gLEMBrandOriginalOpacity;
    [gLEMBrandLabel removeFromSuperview];
    gLEMBrandLabel=nil; gLEMBrandView=nil;
}
// Static multicolour fairy lights, clipped to the local wordmark's lower edge.
// No flashing, no hit testing, no change to the user's stored logo string.
static char kLEMChristmasGarland;
static char kLEMChristmasHatLayer;
static char kLEMChristmasLightState;
static void LEMUpdateChristmasGarland(UILabel *label) {
    CALayer *garland=objc_getAssociatedObject(label,&kLEMChristmasGarland);
    CALayer *hat=objc_getAssociatedObject(label,&kLEMChristmasHatLayer);
    if (!LEMChristmasTheme() || label.bounds.size.width<45 || label.bounds.size.height<24) {
        [garland removeFromSuperlayer]; [hat removeFromSuperlayer];
        objc_setAssociatedObject(label,&kLEMChristmasGarland,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label,&kLEMChristmasHatLayer,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!hat) {
        hat=[CALayer layer]; hat.contents=(__bridge id)LEMChristmasHat().CGImage;
        hat.contentsGravity=kCAGravityResizeAspect; [label.layer addSublayer:hat];
        objc_setAssociatedObject(label,&kLEMChristmasHatLayer,hat,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    hat.frame=CGRectMake(0,-5,22,16.5);
    BOOL glow=LEMStudioMotionAllowed() && !NSProcessInfo.processInfo.lowPowerModeEnabled;
    CGRect frame=CGRectMake(2,label.bounds.size.height-5,MAX(0,label.bounds.size.width-4),5);
    if (garland && CGRectEqualToRect(garland.frame,frame) &&
        [objc_getAssociatedObject(label,&kLEMChristmasLightState) boolValue]==glow) return;
    objc_setAssociatedObject(label,&kLEMChristmasLightState,@(glow),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [garland removeFromSuperlayer];
    garland=[CALayer layer]; garland.frame=frame; garland.masksToBounds=NO;
    [label.layer addSublayer:garland];
    objc_setAssociatedObject(label,&kLEMChristmasGarland,garland,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray<UIColor *> *colors=@[LEMChristmasRed(),LEMChristmasGold(),LEMChristmasGreen()];
    CGFloat width=frame.size.width;
    NSUInteger count=MAX(4,MIN(10,(NSUInteger)(width/12)));
    for (NSUInteger i=0;i<count;i++) {
        CALayer *bulb=[CALayer layer];
        bulb.frame=CGRectMake(width*(i+0.5)/count-1.5,0.5,3,3);
        bulb.cornerRadius=1.5; bulb.backgroundColor=colors[i%colors.count].CGColor;
        bulb.shadowColor=bulb.backgroundColor; bulb.shadowOpacity=0.7; bulb.shadowRadius=2; bulb.shadowOffset=CGSizeZero;
        [garland addSublayer:bulb];
        if (glow) {
            CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
            pulse.fromValue=@0.25; pulse.toValue=@0.85; pulse.duration=1.8+(i%3)*0.35;
            pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
            pulse.beginTime=[bulb convertTime:CACurrentMediaTime() fromLayer:nil]-i*0.3;
            [bulb addAnimation:pulse forKey:@"lem.christmas.glow"];
        }
    }
}
static void LEMStudioBrand(UIView *logo) {
    if (!FBPEnabled(@"lemStudioBranding") ||
        !LEMBrandGeometry(logo,logo.window)) {
        if (logo==gLEMBrandView) LEMRestoreWordmark();
        return;
    }
    UIView *host=logo.superview;
    UILabel *label=gLEMBrandLabel;
    if (gLEMBrandView!=logo || label.superview!=host || !label) {
        LEMRestoreWordmark();
        label=[[UILabel alloc] initWithFrame:CGRectZero];
        label.accessibilityIdentifier=@"lem-local-brand-label";
        label.isAccessibilityElement=NO;
        label.userInteractionEnabled=YES;
        label.adjustsFontSizeToFitWidth=YES;
        label.minimumScaleFactor=0.45;
        label.numberOfLines=1;
        label.textAlignment=NSTextAlignmentLeft;
        [host insertSubview:label aboveSubview:logo];
        FBPAttachSettingsGesture(label);
        gLEMBrandView=logo; gLEMBrandLabel=label;
        gLEMBrandOriginalOpacity=logo.layer.opacity;
        FBPTraceLine(@"[LEM Studio] wordmark attached class=%@ size=%.0fx%.0f",NSStringFromClass(logo.class),logo.bounds.size.width,logo.bounds.size.height);
    }
    NSString *name=[[FBPPrefs.shared stringForKey:@"lemStudioBrand"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length || name.length>24) name=@"lembook";
    CGRect frame=[logo convertRect:logo.bounds toView:host];
    if (!CGRectEqualToRect(label.frame,frame)) label.frame=frame;
    label.font=[UIFont systemFontOfSize:MIN(36,frame.size.height*0.82) weight:UIFontWeightHeavy];
    NSString *displayName=LEMThemeBrand(name);
    if (![label.text isEqualToString:displayName]) label.text=displayName;
    label.textColor=LEMStudioThemeEnabled()?LEMStudioColor():UIColor.labelColor;
    LEMUpdateChristmasGarland(label);
    if (logo.layer.opacity!=0) logo.layer.opacity=0;
}
static void LEMRefreshWordmark(UIWindow *window) {
    if (!NSThread.isMainThread) return;
    if (!window || !FBPEnabled(@"lemStudioBranding") ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        LEMRestoreWordmark(); return;
    }
    UIView *current=gLEMBrandView;
    if (LEMBrandGeometry(current,window)) { LEMStudioBrand(current); return; }
    LEMRestoreWordmark();
    static CFAbsoluteTime lastSearch=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (now-lastSearch<1.0) return;
    lastSearch=now;
    UIView *logo=FBPFirstViewWhere(window,1200,^BOOL(UIView *candidate){
        return FBPIsWordmarkView(candidate) && LEMBrandGeometry(candidate,window);
    });
    if (!logo) {
        NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:window.subviews];
        UIView *unique=nil;
        NSUInteger matches=0;
        for (NSUInteger i=0;i<queue.count && i<1200;i++) {
            UIView *v=queue[i];
            if (v.hidden || v.alpha<0.05) continue;
            [queue addObjectsFromArray:v.subviews];
            if (LEMBrandFallback(v,window) && LEMBrandGeometry(v,window)) {
                matches++; unique=v;
            }
        }
        if (matches==1) {
            logo=unique;
            FBPTraceLine(@"[LEM Studio] unique 128x32 header image fallback");
        }
    }
    if (logo) LEMStudioBrand(logo);
    else {
        static CFAbsoluteTime lastLog=0;
        if (now-lastLog>15) {
            lastLog=now;
            NSMutableArray<NSString *> *candidates=[NSMutableArray array];
            NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:window.subviews];
            for (NSUInteger i=0;i<queue.count && i<1200 && candidates.count<12;i++) {
                UIView *v=queue[i];
                if (v.hidden) continue;
                [queue addObjectsFromArray:v.subviews];
                CGRect r=[v convertRect:v.bounds toView:window];
                if (CGRectGetMinY(r)<window.safeAreaInsets.top-12 ||
                    CGRectGetMaxY(r)>window.safeAreaInsets.top+100 ||
                    r.size.width<55 || r.size.width>CGRectGetWidth(window.bounds)*0.76 ||
                    r.size.height<10 || r.size.height>64 || r.size.width<r.size.height*1.65) continue;
                NSMutableArray<NSString *> *parents=[NSMutableArray array];
                for (UIView *p=v.superview;p && p!=window && parents.count<6;p=p.superview)
                    [parents addObject:NSStringFromClass(p.class)];
                [candidates addObject:[NSString stringWithFormat:@"%@ x=%.0f y=%.0f %.0fx%.0f match=%d parents=%@",
                    NSStringFromClass(v.class),r.origin.x,r.origin.y,r.size.width,r.size.height,
                    FBPIsWordmarkView(v),[parents componentsJoinedByString:@"/"]]];
            }
            FBPTraceLine(@"[LEM Studio] wordmark not found; header candidates=%@",[candidates componentsJoinedByString:@"; "]);
        }
    }
}
// Sakura accents: only the existing blue paint on identifiable interactive
// controls and story-ring borders. Never replace source image pixels.
static NSMapTable<UIView *, NSMutableDictionary *> *gLEMSakuraPaint;
static __weak UIWindow *gLEMSakuraWindow;
static UIView *gLEMPetalOverlay;
static BOOL LEMAccentBlue(UIColor *color, UIView *view) {
    if (!color) return NO;
    UIColor *c=[color resolvedColorWithTraitCollection:view.traitCollection];
    CGFloat r=0,g=0,b=0,a=0;
    return [c getRed:&r green:&g blue:&b alpha:&a] && a>=0.15 &&
        b>=0.55 && b-r>=0.25 && b-g>=0.06 && g-r>=0.07;
}
static UIColor *LEMAccentRead(UIView *v, NSString *key) {
    if ([key isEqualToString:@"tint"]) return v.tintColor;
    if ([key isEqualToString:@"bg"]) return v.backgroundColor;
    if ([key isEqualToString:@"text"] && [v isKindOfClass:UILabel.class]) return ((UILabel *)v).textColor;
    if ([key isEqualToString:@"title"] && [v isKindOfClass:UIButton.class]) return [(UIButton *)v titleColorForState:UIControlStateNormal];
    if ([key isEqualToString:@"border"] && v.layer.borderColor) return [UIColor colorWithCGColor:v.layer.borderColor];
    return nil;
}
static void LEMAccentWrite(UIView *v, NSString *key, UIColor *c) {
    if ([key isEqualToString:@"tint"]) v.tintColor=c;
    else if ([key isEqualToString:@"bg"]) v.backgroundColor=c;
    else if ([key isEqualToString:@"text"] && [v isKindOfClass:UILabel.class]) ((UILabel *)v).textColor=c;
    else if ([key isEqualToString:@"title"] && [v isKindOfClass:UIButton.class]) [(UIButton *)v setTitleColor:c forState:UIControlStateNormal];
    else if ([key isEqualToString:@"border"]) v.layer.borderColor=c.CGColor;
}
static void LEMAccentRestore(UIView *v, NSMutableDictionary *record) {
    for (NSString *key in record.allKeys) {
        NSArray *pair=record[key];
        UIColor *current=LEMAccentRead(v,key);
        if ([current isEqual:pair[1]]) LEMAccentWrite(v,key,pair[0]);
    }
    [gLEMSakuraPaint removeObjectForKey:v];
}
static void LEMAccentApply(UIView *v, NSString *key, UIColor *accent) {
    UIColor *current=LEMAccentRead(v,key);
    NSMutableDictionary *record=[gLEMSakuraPaint objectForKey:v];
    NSArray *previous=record[key];
    BOOL ours=previous && [current isEqual:previous[1]];
    UIColor *source=ours ? previous[0] : current;
    if (!LEMAccentBlue(source,v)) {
        if (previous) {
            [record removeObjectForKey:key];
            if (!record.count) [gLEMSakuraPaint removeObjectForKey:v];
        }
        return;
    }
    UIColor *desired=[accent colorWithAlphaComponent:CGColorGetAlpha(source.CGColor)];
    if (!record) {record=[NSMutableDictionary dictionary]; [gLEMSakuraPaint setObject:record forKey:v];}
    record[key]=@[source,desired];
    if (![current isEqual:desired]) LEMAccentWrite(v,key,desired);
}
static BOOL LEMAccentAction(UIView *v) {
    NSString *label=LEMNormalizedName(v.accessibilityLabel);
    if ([v isKindOfClass:UIButton.class] && !label.length) label=LEMNormalizedName(((UIButton *)v).currentTitle);
    if ([v isKindOfClass:UILabel.class] && !label.length) label=LEMNormalizedName(((UILabel *)v).text);
    if ([@[@"thích",@"bỏ thích",@"like",@"unlike",@"thêm bạn bè",@"thêm bạn",@"add friend",@"add friends",
        @"tạo tin",@"create story",@"create a story"] containsObject:label]) return YES;
    NSString *ident=v.accessibilityIdentifier.lowercaseString ?: @"";
    return [ident containsString:@"like_button"] || [ident containsString:@"like-button"] ||
        [ident containsString:@"add_friend"] || [ident containsString:@"add-friend"] ||
        [ident containsString:@"create_story"] || [ident containsString:@"create-story"];
}
static BOOL LEMAccentStoryRing(UIView *v) {
    if (v.layer.borderWidth<=0 || !v.layer.borderColor) return NO;
    CGFloat w=v.bounds.size.width,h=v.bounds.size.height;
    if (w<20 || w>120 || fabs(w-h)>3 || v.layer.cornerRadius<MIN(w,h)*0.40) return NO;
    for (UIView *p=v;p && p!=v.window;p=p.superview) {
        NSString *cn=NSStringFromClass(p.class).lowercaseString;
        NSString *ident=p.accessibilityIdentifier.lowercaseString ?: @"";
        if ([cn containsString:@"story"] || [cn containsString:@"snacks"] ||
            [ident containsString:@"story"] || [ident containsString:@"snacks"]) return YES;
    }
    return NO;
}
static UIColor *LEMChristmasActionColor(UIView *v, UIColor *fallback) {
    if (!LEMChristmasTheme()) return fallback;
    NSString *label=LEMNormalizedName(v.accessibilityLabel);
    if (!label.length && [v isKindOfClass:UIButton.class]) label=LEMNormalizedName(((UIButton *)v).currentTitle);
    if (!label.length && [v isKindOfClass:UILabel.class]) label=LEMNormalizedName(((UILabel *)v).text);
    NSString *ident=v.accessibilityIdentifier.lowercaseString ?: @"";
    if ([@[@"thích",@"bỏ thích",@"like",@"unlike"] containsObject:label] ||
        [ident containsString:@"like_button"] || [ident containsString:@"like-button"]) return LEMChristmasRed();
    if ([@[@"thêm bạn bè",@"thêm bạn",@"add friend",@"add friends",@"tạo tin",@"create story",@"create a story"] containsObject:label] ||
        [ident containsString:@"add_friend"] || [ident containsString:@"add-friend"] ||
        [ident containsString:@"create_story"] || [ident containsString:@"create-story"]) return LEMChristmasGreen();
    return fallback;
}
static void LEMAccentScan(UIWindow *window, UIColor *accent) {
    if (!gLEMSakuraPaint) gLEMSakuraPaint=[NSMapTable weakToStrongObjectsMapTable];
    NSHashTable<UIView *> *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:window.subviews];
    for (NSUInteger i=0;i<queue.count && i<1800;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.05 || v==gLEMPetalOverlay ||
            [v.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
        CGRect rect=[v convertRect:v.bounds toView:window];
        if (!CGRectIntersectsRect(window.bounds,rect) || CGRectIsEmpty(rect)) continue;
        [queue addObjectsFromArray:v.subviews];
        NSString *cn=NSStringFromClass(v.class);
        if ([cn hasPrefix:@"FBPLEM"] || [cn hasPrefix:@"FBPSettings"]) continue;
        BOOL action=LEMAccentAction(v);
        BOOL ring=LEMAccentStoryRing(v);
        BOOL control=[v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class];
        if (action && (control || [cn containsString:@"TouchState"] || [cn containsString:@"Button"]) &&
            rect.size.height<=96 && rect.size.width<=CGRectGetWidth(window.bounds)*0.95) {
            [seen addObject:v];
            UIColor *actionColor=LEMChristmasActionColor(v,accent);
            LEMAccentApply(v,@"tint",actionColor);
            LEMAccentApply(v,@"bg",actionColor);
            if ([v isKindOfClass:UILabel.class]) LEMAccentApply(v,@"text",actionColor);
            if ([v isKindOfClass:UIButton.class]) LEMAccentApply(v,@"title",actionColor);
            // Only template icons / text immediately inside a known button.
            for (UIView *child in v.subviews) {
                if ([child isKindOfClass:UILabel.class]) {
                    [seen addObject:child]; LEMAccentApply(child,@"text",actionColor);
                } else if ([child isKindOfClass:UIImageView.class] &&
                    ((UIImageView *)child).image.renderingMode==UIImageRenderingModeAlwaysTemplate) {
                    [seen addObject:child]; LEMAccentApply(child,@"tint",actionColor);
                }
            }
        }
        if (ring) { [seen addObject:v]; LEMAccentApply(v,@"border",LEMChristmasTheme()?LEMChristmasGold():accent); }
    }
    for (UIView *v in gLEMSakuraPaint.keyEnumerator.allObjects) {
        if (![seen containsObject:v]) LEMAccentRestore(v,[gLEMSakuraPaint objectForKey:v]);
    }
}
// Five notched petals, a pale center and subtle stamens; not a heart silhouette.
static UIImage *LEMSakuraParticle(NSInteger style) {
    static NSArray<UIImage *> *images;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32,32)];
        UIImage *flower=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
            CGContextRef cg=ctx.CGContext;
            CGContextTranslateCTM(cg,16,16);
            for (NSUInteger i=0;i<5;i++) {
                CGContextSaveGState(cg);
                CGContextRotateCTM(cg,(CGFloat)i*6.283185307/5);
                UIBezierPath *p=[UIBezierPath bezierPath];
                [p moveToPoint:CGPointMake(0,0)];
                [p addCurveToPoint:CGPointMake(-6.4,-10.2) controlPoint1:CGPointMake(-4.7,-1.8) controlPoint2:CGPointMake(-8,-6.8)];
                [p addCurveToPoint:CGPointMake(-1.6,-14) controlPoint1:CGPointMake(-5.8,-13.5) controlPoint2:CGPointMake(-3.4,-15)];
                [p addLineToPoint:CGPointMake(0,-12.2)];
                [p addLineToPoint:CGPointMake(1.6,-14)];
                [p addCurveToPoint:CGPointMake(6.4,-10.2) controlPoint1:CGPointMake(3.4,-15) controlPoint2:CGPointMake(5.8,-13.5)];
                [p addCurveToPoint:CGPointZero controlPoint1:CGPointMake(8,-6.8) controlPoint2:CGPointMake(4.7,-1.8)];
                [p closePath];
                [[UIColor colorWithRed:1 green:0.76+(i%2)*0.08 blue:0.86+(i%2)*0.05 alpha:1] setFill]; [p fill];
                [[UIColor colorWithRed:0.92 green:0.40 blue:0.60 alpha:0.72] setStroke]; p.lineWidth=0.45; [p stroke];
                CGContextRestoreGState(cg);
            }
            [[UIColor colorWithRed:0.92 green:0.47 blue:0.65 alpha:1] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.1,-2.1,4.2,4.2)] fill];
            for (NSUInteger i=0;i<7;i++) {
                CGFloat theta=i*6.283185307/7;
                CGFloat x=cos(theta)*3.1,y=sin(theta)*3.1;
                [[UIColor colorWithRed:1 green:0.92 blue:0.68 alpha:1] setFill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-0.55,y-0.55,1.1,1.1)] fill];
            }
        }];
        UIImage *petal=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx){
            UIBezierPath *p=[UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(8,28)];
            [p addCurveToPoint:CGPointMake(10,4) controlPoint1:CGPointMake(0,17) controlPoint2:CGPointMake(2,7)];
            [p addQuadCurveToPoint:CGPointMake(25,8) controlPoint:CGPointMake(21,0)];
            [p addCurveToPoint:CGPointMake(8,28) controlPoint1:CGPointMake(31,19) controlPoint2:CGPointMake(17,27)];
            [p closePath]; [[UIColor colorWithRed:1 green:0.75 blue:0.86 alpha:1] setFill]; [p fill];
        }];
        UIImage *heart=LEMRenderEmoji(@"🩷");
        UIImage *snow=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
            CGContextRef cg=ctx.CGContext;
            CGContextTranslateCTM(cg,16,16);
            [[UIColor colorWithWhite:0.98 alpha:0.95] setStroke];
            for (NSUInteger i=0;i<6;i++) {
                CGContextSaveGState(cg); CGContextRotateCTM(cg,(CGFloat)i*6.283185307/6);
                UIBezierPath *arm=[UIBezierPath bezierPath]; arm.lineWidth=1.5; arm.lineCapStyle=kCGLineCapRound;
                [arm moveToPoint:CGPointZero]; [arm addLineToPoint:CGPointMake(0,-13)];
                [arm moveToPoint:CGPointMake(-4,-8)]; [arm addLineToPoint:CGPointMake(0,-10)]; [arm addLineToPoint:CGPointMake(4,-8)];
                [arm stroke]; CGContextRestoreGState(cg);
            }
        }];
        images=@[flower,petal,heart ?: flower,snow,LEMRenderEmoji(@"🍁") ?: flower,LEMRenderEmoji(@"⭐") ?: flower,LEMRenderEmoji(@"🎄") ?: flower,LEMRenderEmoji(@"🎁") ?: flower,LEMRenderEmoji(@"🎀") ?: flower];
    });
    return images[MAX(0,MIN(8,style))];
}
static NSString *gLEMPetalSignature;
static void LEMRemovePetals(void) {
    [gLEMPetalOverlay removeFromSuperview]; gLEMPetalOverlay=nil; gLEMPetalSignature=nil;
}
static void LEMShowPetals(UIWindow *window) {
    NSInteger style=MAX(0,MIN(7,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemSakuraFlowerStyle"]));
    NSInteger density=MAX(0,MIN(2,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemSakuraDensity"]));
    NSUInteger count=density==0?12:density==1?20:30;
    NSString *signature=[NSString stringWithFormat:@"%ld/%lu",(long)style,(unsigned long)count];
    if (gLEMPetalOverlay.superview==window && CGRectEqualToRect(gLEMPetalOverlay.frame,window.bounds) &&
        [gLEMPetalSignature isEqualToString:signature]) return;
    LEMRemovePetals();
    UIView *overlay=[[UIView alloc] initWithFrame:window.bounds];
    overlay.accessibilityIdentifier=@"lem-sakura-petals";
    overlay.userInteractionEnabled=NO; overlay.accessibilityElementsHidden=YES; overlay.clipsToBounds=YES;
    [window addSubview:overlay]; gLEMPetalOverlay=overlay; gLEMPetalSignature=signature;
    CGFloat w=CGRectGetWidth(overlay.bounds), h=CGRectGetHeight(overlay.bounds);
    if (w<100 || h<100) {LEMRemovePetals(); return;}
    for (NSUInteger i=0;i<count;i++) {
        NSInteger particleStyle=style==7?(i%10<6?3:i%10==6?6:i%10==7?5:i%10==8?7:8):(style==3?(i%3==0?1:0):(style>=4?style-1:style));
        CGFloat size=(style==7 && particleStyle==3)?(7+(i%5)*2):(11+(i%5)*2.5);
        UIImageView *petal=[[UIImageView alloc] initWithImage:LEMSakuraParticle(particleStyle)];
        petal.frame=CGRectMake(0,-40,size,size);
        petal.alpha=0.66+(i%4)*0.07;
        [overlay addSubview:petal];
        CGFloat x=14+(w-28)*(i+0.5)/count;
        CGFloat drift=(i%2==0?1:-1)*(22+(i%7)*6);
        CAKeyframeAnimation *fall=[CAKeyframeAnimation animationWithKeyPath:@"position"];
        fall.values=@[[NSValue valueWithCGPoint:CGPointMake(x,-26)],
            [NSValue valueWithCGPoint:CGPointMake(x+drift,h*0.32)],
            [NSValue valueWithCGPoint:CGPointMake(x-drift*0.5,h*0.67)],
            [NSValue valueWithCGPoint:CGPointMake(x+drift,h+26)]];
        fall.keyTimes=@[@0,@0.32,@0.67,@1]; fall.calculationMode=kCAAnimationCubic;
        CABasicAnimation *spin=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue=@0; spin.toValue=@((i%2==0?1:-1)*6.2831853);
        CAAnimationGroup *group=[CAAnimationGroup animation];
        group.duration=10+(i%7)*1.35; fall.duration=group.duration; spin.duration=group.duration;
        group.animations=@[fall,spin]; group.repeatCount=HUGE_VALF;
        group.beginTime=[petal.layer convertTime:CACurrentMediaTime() fromLayer:nil]-(group.duration*((CGFloat)((i*7)%count)/count));
        [petal.layer addAnimation:group forKey:@"lem.sakura.fall"];
    }
}
static void LEMRefreshSakuraEffects(UIWindow *window) {
    BOOL enabled=window && FBPEnabled(@"lemStudioSakura") &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (!enabled || !FBPEnabled(@"lemSakuraAccent") || window!=gLEMSakuraWindow) {
        for (UIView *v in gLEMSakuraPaint.keyEnumerator.allObjects)
            LEMAccentRestore(v,[gLEMSakuraPaint objectForKey:v]);
    }
    gLEMSakuraWindow=window;
    static CFAbsoluteTime lastScan=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (enabled && FBPEnabled(@"lemSakuraAccent") && now-lastScan>=0.9) {
        lastScan=now;
        LEMAccentScan(window,LEMStudioColor());
    }
    BOOL petals=enabled && FBPEnabled(@"lemSakuraPetals") && LEMStudioMotionAllowed() &&
        !NSProcessInfo.processInfo.lowPowerModeEnabled;
    // Only on the confirmed feed header; no overlay in settings or other modal screens.
    if (petals) {
        UIViewController *root=window.rootViewController;
        if (root.presentedViewController) petals=NO;
        else {
            static __weak UIView *feedLogo=nil;
            static CFAbsoluteTime lastLogoScan=0;
            UIView *logo=gLEMBrandView ?: feedLogo;
            if (!LEMBrandGeometry(logo,window) && now-lastLogoScan>=1.0) {
                lastLogoScan=now;
                logo=FBPFirstViewWhere(window,1200,^BOOL(UIView *candidate){
                    return FBPIsWordmarkView(candidate) && LEMBrandGeometry(candidate,window);
                });
                if (!logo) {
                    NSMutableArray<UIView *> *nodes=[NSMutableArray arrayWithArray:window.subviews];
                    UIView *unique=nil; NSUInteger hits=0;
                    for (NSUInteger i=0;i<nodes.count && i<1200;i++) {
                        UIView *v=nodes[i];
                        if (v.hidden || v.alpha<0.05) continue;
                        [nodes addObjectsFromArray:v.subviews];
                        if (LEMBrandFallback(v,window) && LEMBrandGeometry(v,window)) { unique=v; hits++; }
                    }
                    if (hits==1) logo=unique;
                }
                feedLogo=logo;
            }
            petals=LEMBrandGeometry(logo,window);
        }
    }
    if (petals) LEMShowPetals(window); else LEMRemovePetals();
}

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
    if (LEMBrandGeometry(logo,logo.window)) LEMStudioBrand(logo);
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
    UIView *surface = (UIView *)self;
    if (surface.bounds.size.height >= 20 && surface.bounds.size.height <= 160)
        LEMApplyGlassOption(surface, LEMGlassEnabled() && FBPEnabled(@"lemGlassHeader"), NO);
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
    // Avoid double glass if this view wraps FBNavigationBar.
    UIView *surface = (UIView *)self;
    UIView *nested = FBPFirstViewWhere(surface, 80, ^BOOL(UIView *v) {
        return v != surface && [NSStringFromClass(v.class) containsString:@"FBNavigationBar"];
    });
    BOOL enabled = LEMGlassEnabled() && FBPEnabled(@"lemGlassHeader") && !nested &&
                   surface.bounds.size.height >= 20 && surface.bounds.size.height <= 160;
    LEMApplyGlassOption(surface, enabled, NO);
}

%end

%end // FBPNavLogoMovable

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

    // LEM: no welcome popup.

    // Check GitHub for a newer release a few seconds in, once the UI has settled
    // (silent unless a newer version the user hasn't seen is available).
    // LEM: no automatic upstream update prompt.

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
    LEMStartThemeMaintenance();
    FBP_ONCE(gLEMCommentGlass) { %init(LEMCommentGlass); }
    FBP_ONCE(gLEMLocalCheckHooks) { %init(LEMLocalCheckHooks); }
    if (objc_getClass("FBVideoHomeUnifiedPlayerViewController")) {
        FBP_ONCE(gLEMReelsGlassControls) { %init(LEMReelsGlassControls); }
    }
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
