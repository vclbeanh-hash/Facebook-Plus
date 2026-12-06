// App chrome: settings entry points, tab-bar tracking, launch bootstrap.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "LEMCustomBadge.h"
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
static BOOL LEMGlassEnabled(void) {
    return FBPEnabled(@"lemGlassEnabled") &&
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
        return effect;
    }
#endif
    return [UIBlurEffect effectWithStyle:pure ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemThinMaterial];
}
static char kLEMEffectStyle;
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
static UIImage *LEMPremiumSnowTexture(CGFloat width, CGFloat height) {
    width=ceil(width); height=ceil(height);
    if (width<12 || height<3 || width>1100 || height>32) return nil;
    static NSCache<NSString *,UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{cache=[NSCache new]; cache.countLimit=48; cache.totalCostLimit=4*1024*1024;});
    NSString *key=[NSString stringWithFormat:@"%.0fx%.0f",width,height];
    UIImage *image=[cache objectForKey:key]; if(image) return image;
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.opaque=NO; format.scale=2;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width,height) format:format];
    image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        CGContextRef cg=ctx.CGContext;
        CGFloat edge=MIN(height*0.33,width*0.09);
        CGFloat left=0.5,right=width-0.5,top=height*0.19;
        NSUInteger n=MAX(2,(NSUInteger)round(width/MAX(8,height*1.5)));
        CGFloat step=(right-left)/n;
        UIBezierPath *p=[UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(left, height*0.57)];
        [p addQuadCurveToPoint:CGPointMake(left+edge,top) controlPoint:CGPointMake(left,top)];
        for(NSUInteger i=0;i<n;i++){
            CGFloat x=MIN(right-edge,left+edge+(right-left-2*edge)*(i+1)/n);
            CGFloat mid=left+edge+(right-left-2*edge)*(i+0.5)/n;
            [p addQuadCurveToPoint:CGPointMake(x,top+height*0.05*((i*7)%3)) controlPoint:CGPointMake(mid,height*(0.015+0.035*((i*5)%3)))];
        }
        [p addQuadCurveToPoint:CGPointMake(right,height*0.53) controlPoint:CGPointMake(right,top)];
        for(NSUInteger i=0;i<n;i++){
            CGFloat x=right-step*(i+1), mid=right-step*(i+0.5);
            CGFloat depth=height*(0.58+0.07*((i*13)%4));
            [p addQuadCurveToPoint:CGPointMake(x,height*(0.51+0.035*(i%3))) controlPoint:CGPointMake(mid,depth+height*0.16)];
        }
        [p closePath];
        CGContextSaveGState(cg);
        CGContextSetShadowWithColor(cg,CGSizeMake(0,MAX(0.5,height*0.09)),MAX(0.6,height*0.15),[UIColor colorWithRed:0.02 green:0.08 blue:0.16 alpha:0.7].CGColor);
        [[UIColor colorWithRed:0.81 green:0.87 blue:0.95 alpha:1] setFill]; [p fill];
        CGContextRestoreGState(cg);
        CGContextSaveGState(cg); [p addClip];
        CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
        CGFloat values[]={1,1,1,1, 0.98,0.99,1,1, 0.80,0.86,0.94,1, 0.55,0.64,0.77,1};
        CGFloat stops[]={0,0.37,0.72,1};
        CGGradientRef gr=CGGradientCreateWithColorComponents(cs,values,stops,4);
        CGContextDrawLinearGradient(cg,gr,CGPointZero,CGPointMake(0,height*0.97),kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gr); CGColorSpaceRelease(cs);
        if(height>=6) {
            [[UIColor colorWithWhite:1 alpha:0.45] setFill];
            for(NSUInteger i=0;i<(NSUInteger)(width/5);i++){
                CGFloat x=2+fmod(i*17.37,width-4), y=height*(0.22+0.045*(i%5));
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x,y,0.7,0.55)] fill];
            }
        }
        CGContextRestoreGState(cg);
    }];
    if(image) [cache setObject:image forKey:key cost:(NSUInteger)(width*height*16)];
    return image;
}
static void LEMPremiumSnowLayer(CALayer *layer, CGRect frame) {
    UIImage *image=LEMPremiumSnowTexture(frame.size.width,frame.size.height);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    layer.frame=frame; layer.contents=(__bridge id)image.CGImage;
    layer.contentsScale=image.scale; layer.contentsGravity=kCAGravityResize;
    [CATransaction commit];
}
static char kLEMChristmasSnowEdge;
static void LEMChristmasGlass(UIVisualEffectView *glass, BOOL nativeTab) {
    if (!glass) return;
    BOOL festive=LEMChristmasTheme();
    glass.layer.borderWidth=festive ? 0.85 : 0;
    glass.layer.borderColor=festive ? [LEMChristmasGold() colorWithAlphaComponent:0.65].CGColor : NULL;
    CALayer *snow=objc_getAssociatedObject(glass,&kLEMChristmasSnowEdge);
    if (!festive || !nativeTab || CGRectGetWidth(glass.bounds)<100 || CGRectGetHeight(glass.bounds)<20) {
        [snow removeFromSuperlayer];
        objc_setAssociatedObject(glass,&kLEMChristmasSnowEdge,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    glass.layer.cornerRadius=CGRectGetHeight(glass.bounds)/2;
    glass.layer.cornerCurve=kCACornerCurveContinuous;
    CGFloat radius=CGRectGetHeight(glass.bounds)/2;
    CGRect frame=CGRectMake(radius*0.55,0,CGRectGetWidth(glass.bounds)-radius*1.1,MIN(6,radius*0.27));
    if (snow && snow.superlayer==glass.layer && CGRectEqualToRect(snow.frame,frame)) return;
    [snow removeFromSuperlayer]; snow=[CALayer layer];
    LEMPremiumSnowLayer(snow,frame);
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
    if (!glass) {
        objc_setAssociatedObject(bar, &kLEMOriginalBackground, bar.backgroundColor ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL pure = FBPEnabled(@"lemPureGlass");
        glass = [[UIVisualEffectView alloc] initWithEffect:nativeTab ? LEMTabEffect(pure) :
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
    if (!CGRectEqualToRect(glass.frame, bar.bounds)) glass.frame = bar.bounds;
    glass.layer.cornerRadius = MIN(24.0, CGRectGetHeight(bar.bounds) / 2.0);
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    CGFloat transparency = MAX(0.0, MIN(1.0, [FBPPrefs.shared doubleForKey:@"lemGlassTransparency"]));
    BOOL dark = bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL pure = FBPEnabled(@"lemPureGlass");
    if (nativeTab && [objc_getAssociatedObject(glass, &kLEMEffectStyle) boolValue] != pure) {
        glass.effect = LEMTabEffect(pure);
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *baseColor = LEMStudioThemeEnabled() ? LEMStudioColor() : (dark ? UIColor.blackColor : UIColor.whiteColor);
    tint.backgroundColor = [baseColor colorWithAlphaComponent:(1.0 - transparency) *
        (LEMStudioThemeEnabled() ? 0.24 : (pure && nativeTab ? 0.15 : 0.45))];
    if (nativeTab && LEMChristmasTheme()) tint.backgroundColor=[LEMThemeColor(@"#35151C",0x35151C) colorWithAlphaComponent:0.80-0.18*transparency];
    LEMChristmasGlass(glass,nativeTab);
}
static void LEMApplyGlass(UIView *bar) {
    LEMApplyGlassOption(bar, LEMGlassEnabled(), YES);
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

    SEL pillOnGlass = NSSelectorFromString(@"setUsesLiquidGlassBackground:");
    if ([bar respondsToSelector:pillOnGlass]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, pillOnGlass, YES);
    }

    if (!glass) {
        BOOL pure = FBPEnabled(@"lemPureGlass");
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
    if (!CGRectEqualToRect(glass.frame, capsule.bounds)) glass.frame = capsule.bounds;
    capsule.backgroundColor = UIColor.clearColor;
    bar.backgroundColor = UIColor.clearColor;
    capsule.layer.borderWidth = 0.0;
    CGFloat transparency = MAX(0.0, MIN(1.0, [FBPPrefs.shared doubleForKey:@"lemGlassTransparency"]));
    BOOL dark = capsule.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL pure = FBPEnabled(@"lemPureGlass");
    if ([objc_getAssociatedObject(glass, &kLEMEffectStyle) boolValue] != pure) {
        glass.effect = LEMTabEffect(pure);
        objc_setAssociatedObject(glass, &kLEMEffectStyle, @(pure), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIColor *baseColor = LEMStudioThemeEnabled() ? LEMStudioColor() : (dark ? UIColor.blackColor : UIColor.whiteColor);
    glass.contentView.backgroundColor = [baseColor colorWithAlphaComponent:(1.0 - transparency) *
        (LEMStudioThemeEnabled() ? 0.24 : (pure ? 0.12 : 0.45))];
    if (LEMChristmasTheme()) glass.contentView.backgroundColor=[LEMThemeColor(@"#35151C",0x35151C) colorWithAlphaComponent:0.80-0.18*transparency];
    LEMChristmasGlass(glass,YES);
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

// Comment glass: apply only to a recognizable presented comment controller.
// Keep the content cells, editor, keyboard and touch routing intact.
// LEM local decoration. Plain unsealed checkmarks are decorative, not verification badges.
// Use the actual visible accessibility text (including ComponentKit elements),
// rather than assuming the page is backed by FBProfile* and UILabel.
static char kLEMProfileAccessory;
static char kLEMDecorativePool;
static char kLEMInlineOriginal;
static char kLEMInlineApplied;
static char kLEMInlineSignature;
static NSHashTable<UIView *> *gLEMInlineLabels;
static NSString *LEMNormalizedName(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSArray *parts = [value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) [words addObject:part];
    return [[words componentsJoinedByString:@" "] lowercaseString];
}
static CGRect LEMVisibleAXRect(id element, UIWindow *window) {
    if (![element respondsToSelector:@selector(accessibilityFrame)]) return CGRectNull;
    CGRect screenRect = [element accessibilityFrame];
    if (CGRectIsEmpty(screenRect) || CGRectIsInfinite(screenRect)) return CGRectNull;
    return [window convertRect:screenRect fromCoordinateSpace:window.screen.coordinateSpace];
}
static BOOL LEMProfileMarker(NSString *value) {
    NSString *text = LEMNormalizedName(value);
    return [text containsString:@"người theo dõi"] || [text containsString:@"đang theo dõi"] ||
        [text containsString:@"followers"] || [text containsString:@"following"] ||
        [text isEqualToString:@"thông tin cá nhân"] || [text isEqualToString:@"personal details"] ||
        [text isEqualToString:@"bảng điều khiển"] || [text isEqualToString:@"professional dashboard"];
}
static __weak UIWindow *gLEMConfirmedProfileWindow;
static CGRect gLEMConfirmedProfileNameRect;
// Session-only local display name, learned from the verified own-profile layout.
static NSString *gLEMAutoProfileTarget;
static BOOL LEMFeedHeaderVisible(UIWindow *window);
static void LEMDetachProfileAccessory(UIView *accessory) {
    if (!accessory) return;
    accessory.hidden=YES;
    [accessory removeFromSuperview];
}
static BOOL LEMProfileAnchorVisible(UIView *anchor, UIWindow *root, CGRect rect) {
    if (!anchor || anchor.window!=root || CGRectIsNull(rect) || CGRectIsEmpty(rect) ||
        !CGRectContainsRect(root.bounds,rect)) return NO;
    for (UIView *p=anchor;p && p!=root;p=p.superview) {
        if (p.hidden || p.alpha<0.05 || p.layer.opacity<0.05) return NO;
        if ((p.clipsToBounds || [p isKindOfClass:UIScrollView.class]) &&
            !CGRectContainsRect(CGRectInset([p convertRect:p.bounds toView:root],-2,-2),rect)) return NO;
    }
    return YES;
}
static void LEMApplyProfileDecoration(UIWindow *root) {
    gLEMConfirmedProfileWindow=nil;
    gLEMConfirmedProfileNameRect=CGRectNull;
    if (!root || !NSThread.isMainThread) return;
    UIView *accessory = objc_getAssociatedObject(root, &kLEMProfileAccessory);
    if (!FBPEnabled(@"lemProfileDecorationEnabled") ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        root.rootViewController.presentedViewController || LEMFeedHeaderVisible(root)) {
        LEMDetachProfileAccessory(accessory);
        return;
    }
    BOOL automatic=FBPEnabled(@"lemProfileAutoName");
    NSString *savedName=[FBPPrefs.shared stringForKey:@"lemProfileDecorationName"] ?: @"";
    NSString *originalName = automatic ? @"" : savedName;
    NSString *savedTarget=LEMNormalizedName(savedName);
    NSString *target = LEMNormalizedName(originalName);
    if (!automatic && !target.length) { LEMDetachProfileAccessory(accessory); return; }
    NSMutableArray<NSDictionary *> *autoCandidates=[NSMutableArray array];
    NSMutableArray<NSValue *> *ownMarkers=[NSMutableArray array], *followerMarkers=[NSMutableArray array], *avatarRects=[NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithArray:root.subviews];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    CGRect best = CGRectNull;
    UIView *bestAnchor = nil;
    NSMapTable *axOwners = [NSMapTable strongToWeakObjectsMapTable];
    CGFloat score = -CGFLOAT_MAX;
    NSMutableArray<NSValue *> *markers = [NSMutableArray array];
    NSUInteger cursor = 0;
    while (cursor < queue.count && cursor < 1800) {
        id element = queue[cursor++];
        if (element == accessory || [seen containsObject:element]) continue;
        [seen addObject:element];
        BOOL isView = [element isKindOfClass:UIView.class];
        UIView *v = isView ? (UIView *)element : nil;
        if (v && (v.hidden || v.alpha < 0.05)) continue;
        NSString *className = NSStringFromClass([element class]);
        if ([className hasPrefix:@"FBPLEM"] || [className hasPrefix:@"FBPSettings"]) continue;
        if (automatic && v && v.window==root) {
            CGRect a=[v convertRect:v.bounds toView:root]; CGFloat w=root.bounds.size.width,h=root.bounds.size.height;
            NSString *cn=className.lowercaseString;
            if (a.size.width>=w*0.27 && a.size.width<=w*0.53 && fabs(a.size.width-a.size.height)<12 &&
                fabs(CGRectGetMidX(a)-CGRectGetMidX(root.bounds))<w*0.13 &&
                CGRectGetMinY(a)>root.safeAreaInsets.top && CGRectGetMaxY(a)<h*0.54 &&
                ([v isKindOfClass:UIImageView.class] || [cn containsString:@"image"] || [cn containsString:@"avatar"] ||
                 [cn containsString:@"profilepicture"] || v.layer.cornerRadius>=a.size.width*0.38 || v.layer.mask))
                [avatarRects addObject:[NSValue valueWithCGRect:a]];
        }
        if ([element respondsToSelector:@selector(accessibilityLabel)]) {
            NSString *label = [element accessibilityLabel];
            CGRect rect = LEMVisibleAXRect(element, root);
            if (v && [v isKindOfClass:UILabel.class]) {
                UILabel *uiLabel = (UILabel *)v;
                if (uiLabel.text.length) label = uiLabel.text;
                rect = [v convertRect:[uiLabel textRectForBounds:v.bounds limitedToNumberOfLines:1] toView:root];
            }
            if (CGRectIsNull(rect) && v) rect = [v convertRect:v.bounds toView:root];
            if (!CGRectIsNull(rect) && CGRectIntersectsRect(root.bounds, rect)) {
                if (LEMProfileMarker(label)) [markers addObject:[NSValue valueWithCGRect:rect]];
                if (automatic) {
                    NSString *norm=LEMNormalizedName(label);
                    if ([norm containsString:@"bảng điều khiển"] || [norm containsString:@"professional dashboard"] ||
                        [norm isEqualToString:@"chỉnh sửa trang cá nhân"] || [norm isEqualToString:@"edit profile"])
                        [ownMarkers addObject:[NSValue valueWithCGRect:rect]];
                    if ([norm containsString:@"người theo dõi"] || [norm containsString:@"followers"] ||
                        [norm containsString:@"đang theo dõi"] || [norm containsString:@"following"])
                        [followerMarkers addObject:[NSValue valueWithCGRect:rect]];
                    BOOL button=[element respondsToSelector:@selector(accessibilityTraits)] && (([element accessibilityTraits]&UIAccessibilityTraitButton)!=0);
                    // Profile names can themselves be tappable, so only exclude controls with no saved-name match.
                    BOOL knownName=savedTarget.length && [norm isEqualToString:savedTarget];
                    BOOL plausible=(!button || knownName || (v && ![v isKindOfClass:UIControl.class])) && norm.length>=2 && norm.length<=80 && !LEMProfileMarker(label) &&
                        ![@[@"tạo",@"create",@"tất cả",@"all",@"reels",@"ảnh",@"photos",@"sự kiện",@"events",@"bạn bè",@"friends",@"xem tất cả",@"see all",@"bộ lọc",@"filter",@"tất cả bài viết",@"all posts"] containsObject:norm] &&
                        ![norm containsString:@"bảng điều khiển"] && ![norm containsString:@"professional dashboard"] &&
                        [norm rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location==NSNotFound &&
                        [norm rangeOfString:@"..."].location==NSNotFound && [norm rangeOfString:@"…"].location==NSNotFound &&
                        ![norm containsString:@"người sáng tạo"] && ![norm containsString:@"digital creator"] &&
                        ![norm containsString:@"chỉnh sửa"] && ![norm containsString:@"edit profile"] &&
                        rect.size.height>=20 && rect.size.height<=70 && rect.size.width>=50 &&
                        fabs(CGRectGetMidX(rect)-CGRectGetMidX(root.bounds))<root.bounds.size.width*0.19 &&
                        CGRectGetMidY(rect)>root.bounds.size.height*0.18 && CGRectGetMidY(rect)<root.bounds.size.height*0.55;
                    UIView *anchor=v ?: [axOwners objectForKey:element];
                    if (!anchor && [element respondsToSelector:@selector(accessibilityContainer)]) {
                        id owner=[element accessibilityContainer]; if ([owner isKindOfClass:UIView.class]) anchor=owner;
                    }
                    if (plausible && LEMProfileAnchorVisible(anchor,root,rect) && autoCandidates.count<100)
                        [autoCandidates addObject:@{@"name":label,@"rect":[NSValue valueWithCGRect:rect],@"anchor":anchor}];
                }
                if (!automatic && target.length && [LEMNormalizedName(label) isEqualToString:target] &&
                    rect.size.height >= 17 && rect.size.height <= 90 &&
                    rect.size.width >= 35 && CGRectGetMidY(rect) > 100 &&
                    CGRectGetMidY(rect) < CGRectGetHeight(root.bounds)*0.72) {
                    // Prefer the large centered name heading over small labels.
                    CGFloat candidate = MIN(rect.size.height, 48.0)*2 -
                        fabs(CGRectGetMidX(rect)-CGRectGetMidX(root.bounds))*0.4;
                    UIView *anchor = v ?: [axOwners objectForKey:element];
                    if (!anchor && [element respondsToSelector:@selector(accessibilityContainer)]) {
                        id container = [element accessibilityContainer];
                        if ([container isKindOfClass:UIView.class]) anchor = container;
                    }
                    if (LEMProfileAnchorVisible(anchor,root,rect) && candidate > score) {
                        score = candidate;
                        best = rect;
                        bestAnchor = anchor;
                    }
                }
            }
        }
        if (v) {
            [queue addObjectsFromArray:v.subviews];
            NSArray *elements = v.accessibilityElements;
            if ([elements isKindOfClass:NSArray.class]) {
                NSUInteger limit = MIN(elements.count, (NSUInteger)80);
                for (NSUInteger i=0;i<limit;i++) {
                    id ax = elements[i];
                    [axOwners setObject:v forKey:ax];
                    [queue addObject:ax];
                }
            }
        }
    }
    if (automatic) {
        // A name must be immediately below the centered profile avatar, and
        // above an own-profile action. Reject generic container and button rows.
        for (NSDictionary *item in autoCandidates) {
            CGRect r=[item[@"rect"] CGRectValue]; CGFloat avatarGap=CGFLOAT_MAX;
            for (NSValue *value in avatarRects) {
                CGRect av=value.CGRectValue;
                CGFloat gap=CGRectGetMinY(r)-CGRectGetMaxY(av);
                if (gap>=-3 && gap<=65 && fabs(CGRectGetMidX(r)-CGRectGetMidX(av))<root.bounds.size.width*0.19)
                    avatarGap=MIN(avatarGap,MAX(0,gap));
            }
            if (avatarGap==CGFLOAT_MAX) continue;
            CGFloat nearest=CGFLOAT_MAX;
            for (NSValue *value in followerMarkers) {
                CGRect m=value.CGRectValue; CGFloat delta=CGRectGetMidY(m)-CGRectGetMidY(r);
                if (delta>=12 && delta<=85 && m.size.height<=75 &&
                    fabs(CGRectGetMidX(m)-CGRectGetMidX(root.bounds))<root.bounds.size.width*0.22) nearest=MIN(nearest,delta);
            }
            BOOL own=NO;
            for (NSValue *value in ownMarkers) {
                CGRect m=value.CGRectValue; CGFloat delta=CGRectGetMidY(m)-CGRectGetMidY(r);
                if (delta>=45 && delta<260 && CGRectGetMinY(m)>CGRectGetMaxY(r)) {own=YES;break;}
            }
            if (!own) continue;
            BOOL savedMatch=savedTarget.length && [LEMNormalizedName(item[@"name"]) isEqualToString:savedTarget];
            // An earlier explicitly entered name is a useful local fallback,
            // but only when it matches the actual avatar/name geometry.
            if (nearest==CGFLOAT_MAX && !savedMatch) continue;
            CGFloat candidate=(savedMatch?150:0)+MIN(r.size.height,48.0)*2
                -fabs(CGRectGetMidX(r)-CGRectGetMidX(root.bounds))*0.5
                -avatarGap*0.8-(nearest==CGFLOAT_MAX?40:nearest*0.45);
            if (candidate>score) {score=candidate;best=r;bestAnchor=item[@"anchor"];originalName=item[@"name"];}
        }
        static CFAbsoluteTime lastAutoLog=0;
        CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
        if (now-lastAutoLog>12 && avatarRects.count && ownMarkers.count) {
            lastAutoLog=now;
            FBPTraceLine(@"[LEM AutoName] avatars=%lu candidates=%lu followers=%lu own=%lu selected=%d rect=%@",
                (unsigned long)avatarRects.count,(unsigned long)autoCandidates.count,(unsigned long)followerMarkers.count,
                (unsigned long)ownMarkers.count,bestAnchor!=nil,NSStringFromCGRect(best));
        }
    }
    BOOL hasProfileMarker = NO;
    if (!CGRectIsNull(best)) {
        for (NSValue *value in markers) {
            CGRect marker = value.CGRectValue;
            CGFloat delta = CGRectGetMidY(marker)-CGRectGetMidY(best);
            if (delta > 0 && delta < 250) { hasProfileMarker = YES; break; }
        }
    }
    if ((!hasProfileMarker && !automatic) || !LEMProfileAnchorVisible(bestAnchor,root,best)) { LEMDetachProfileAccessory(accessory); return; }
    gLEMConfirmedProfileWindow=root;
    gLEMConfirmedProfileNameRect=best;
    if (automatic && LEMNormalizedName(originalName).length) gLEMAutoProfileTarget=[LEMNormalizedName(originalName) copy];
    CGFloat size = MAX(12.0, MIN(30.0, [FBPPrefs.shared doubleForKey:@"lemBadgePreviewSize"]));
    NSInteger selected = MAX(0,MIN(12,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewIndex"]));
    UIImage *customEmoji = LEMStudioRotatingEmoji() ?: LEMDecorativeEmojiImage();
    BOOL labeled = selected == 5 && !customEmoji;
    CGFloat width = size + (labeled ? 39.0 : 0.0);
    if (LEMChristmasTheme()) {size=MIN(size,18.0); width=size+(labeled?39.0:0.0);}
    CGFloat gap = MAX(0.0, MIN(32.0, [FBPPrefs.shared doubleForKey:@"lemBadgeGap"]));
    if (LEMChristmasTheme()) gap=MIN(gap,8.0);
    CGFloat vertical = MAX(-12.0, MIN(12.0, [FBPPrefs.shared doubleForKey:@"lemBadgeVertical"]));
    // Some AX containers span the whole heading. Estimate text width only
    // for centered, broad containers; never draw beyond the screen.
    CGFloat right = CGRectGetMaxX(best);
    if (best.size.width > CGRectGetWidth(root.bounds)*0.72) {
        CGFloat fontSize = MIN(27.0,MAX(22.0,best.size.height*0.72));
        CGFloat measured = [originalName sizeWithAttributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:fontSize]}].width;
        right = CGRectGetMidX(best)+measured/2;
    }
    CGRect frame = CGRectMake(right+gap, CGRectGetMidY(best)-(size+4.0)/2.0+vertical, width, size+4.0);
    if (!CGRectContainsRect(root.bounds, frame)) {
        LEMDetachProfileAccessory(accessory);
        return;
    }
    // Keep the icon in the scrolling content tree. An overlay on UIWindow
    // cannot track a name while scrolling between accessibility scans.
    UIView *host = bestAnchor;
    UIScrollView *scroll = nil;
    for (UIView *ancestor = bestAnchor; ancestor && ancestor != root; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:UIScrollView.class]) { scroll = (UIScrollView *)ancestor; break; }
    }
    if (scroll) {
        CGRect viewport = [scroll convertRect:scroll.bounds toView:root];
        if (!CGRectContainsRect(viewport, frame) || !CGRectContainsRect(viewport, best)) {
            if (accessory) { accessory.hidden = YES; [accessory removeFromSuperview]; }
            return;
        }
    }
    // Prefer the nearest actual content ancestor with enough room. Do not
    // cross the scroll boundary, and never fall back to the window.
    while (host && host != root && host != scroll &&
           !CGRectContainsRect(host.bounds, [host convertRect:frame fromView:root])) {
        host = host.superview;
    }
    if (!host || host == root || host.window != root ||
        (automatic && host == scroll) ||
        (automatic && host.bounds.size.height>root.bounds.size.height*0.65) ||
        (scroll && host != scroll && ![host isDescendantOfView:scroll])) {
        if (accessory) { accessory.hidden = YES; [accessory removeFromSuperview]; }
        return;
    }
    CGRect localFrame = [host convertRect:frame fromView:root];
    if (!accessory) {
        accessory = [[UIView alloc] initWithFrame:localFrame];
        accessory.userInteractionEnabled = NO;
        accessory.isAccessibilityElement = NO;
        accessory.accessibilityElementsHidden = YES;
        accessory.accessibilityIdentifier = @"lem-profile-decoration";
        UIImageView *image = [[UIImageView alloc] init];
        image.tag = 1;
        image.contentMode = UIViewContentModeScaleAspectFit;
        [accessory addSubview:image];
        UILabel *caption = [[UILabel alloc] init];
        caption.tag = 2;
        caption.text = @"Demo";
        caption.font = [UIFont systemFontOfSize:9 weight:UIFontWeightBold];
        caption.textColor = UIColor.secondaryLabelColor;
        [accessory addSubview:caption];
        objc_setAssociatedObject(root, &kLEMProfileAccessory, accessory, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSArray<NSString *> *symbols = @[@"checkmark.circle.fill", @"checkmark.circle.fill", @"checkmark.circle.fill",
        @"crown.fill", @"diamond.fill", @"shield.lefthalf.filled", @"star.fill", @"flame.fill",
        @"heart.fill", @"sparkles", @"moon.stars.fill", @"bolt.fill", @"hare.fill"];
    NSArray<NSNumber *> *defaults = @[@0x168AFF,@0xE9B949,@0xA8B5C7,@0xEBC46C,@0x66D9FF,@0x36C98B,
        @0xF8CC53,@0xFF7043,@0xFF548B,@0xBF99FF,@0xC1CCFF,@0xF5DE60,@0xF7B6D2];
    NSArray<NSNumber *> *palette = @[@0,@0x168AFF,@0xE9B949,@0xFF548B,@0xBF99FF];
    NSInteger index = MAX(0, MIN((NSInteger)symbols.count-1, (NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewIndex"]));
    NSInteger p = MAX(0, MIN((NSInteger)palette.count-1, (NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewPalette"]));
    unsigned int rgb = p ? palette[p].unsignedIntValue : defaults[index].unsignedIntValue;
    UIColor *color = [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1.0];
    UIImageView *image = (UIImageView *)[accessory viewWithTag:1];
    UIImage *nextImage=customEmoji ?: [UIImage systemImageNamed:symbols[index]] ?: [UIImage systemImageNamed:@"star.fill"];
    NSString *selectionKey=[NSString stringWithFormat:@"%ld/%ld/%@/%d",(long)index,(long)p,LEMSelectedDecorativeEmoji(),FBPEnabled(@"lemStudioRotate")];
    static char kLEMCurrentBadgeSelection;
    if (![objc_getAssociatedObject(image,&kLEMCurrentBadgeSelection) isEqual:selectionKey]) {
        [image.layer removeAnimationForKey:@"lem.studio.motion"];
        image.transform=CGAffineTransformIdentity;
        image.alpha=1;
        objc_setAssociatedObject(image,&kLEMCurrentBadgeSelection,selectionKey,OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    if (image.image!=nextImage) image.image=nextImage;
    image.tintColor = color;
    image.frame = CGRectMake(0,2,size,size);
    image.layer.shadowColor = color.CGColor;
    image.layer.shadowOpacity = FBPEnabled(@"lemBadgePreviewGlow") ? 0.6 : 0.0;
    image.layer.shadowRadius = 5;
    image.layer.shadowOffset = CGSizeZero;
    UILabel *caption = (UILabel *)[accessory viewWithTag:2];
    caption.text = @"Demo";
    caption.frame = CGRectMake(size+3,0,36,size+4);
    caption.hidden = !labeled;
    accessory.isAccessibilityElement=NO;
    accessory.accessibilityElementsHidden=YES;
    accessory.accessibilityIdentifier=@"lem-profile-decoration";
    if (accessory.superview != host) { [accessory removeFromSuperview]; [host addSubview:accessory]; }
    if (!CGRectEqualToRect(accessory.frame, localFrame)) accessory.frame = localFrame;
    accessory.hidden = NO;
    [host bringSubviewToFront:accessory];
    if (selected >= 6 || selected == 3 || selected == 4 || customEmoji) LEMStudioAnimate(image);
    else [image.layer removeAnimationForKey:@"lem.studio.motion"];
}
// Feed/comment decorations are limited to non-verification symbols.
static NSString *LEMDecorativeSymbol(NSInteger index) {
    NSArray *symbols = @[@"", @"", @"", @"crown.fill", @"diamond.fill", @"", @"star.fill",
        @"flame.fill", @"heart.fill", @"sparkles", @"moon.stars.fill", @"bolt.fill", @"hare.fill"];
    return symbols[MAX(0, MIN(12,index))];
}
// Only known presentation views with a compatible object getter/setter.
// Facebook 589's FBRichTextComponentView inherits FBRichTextView.
// Its verified ObjC metadata exposes attributedString/setAttributedString:,
// not UIKit's attributedText/setAttributedText:.
static BOOL LEMIsNativeRichText(UIView *view) {
    Class cls = NSClassFromString(@"FBRichTextView");
    return view && cls && [view isKindOfClass:cls];
}
static SEL LEMTextGetter(UIView *view) {
    return LEMIsNativeRichText(view) ? NSSelectorFromString(@"attributedString") : @selector(attributedText);
}
static SEL LEMTextSetter(UIView *view) {
    return LEMIsNativeRichText(view) ? NSSelectorFromString(@"setAttributedString:") : @selector(setAttributedText:);
}
static BOOL LEMTextViewCompatible(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:UILabel.class]) return YES;
    if ([view isKindOfClass:UITextView.class]) return !((UITextView *)view).editable;
    NSString *cn = NSStringFromClass(view.class).lowercaseString;
    if (!([cn hasPrefix:@"ck"] || [cn hasPrefix:@"fb"] || [cn hasPrefix:@"fds"]) ||
        !([cn containsString:@"text"] || [cn containsString:@"label"])) return NO;
    SEL getter = LEMTextGetter(view), setter = LEMTextSetter(view);
    NSMethodSignature *g = [view methodSignatureForSelector:getter];
    NSMethodSignature *a = [view methodSignatureForSelector:setter];
    return g && a && g.numberOfArguments == 2 && g.methodReturnType[0] == '@' &&
        a.numberOfArguments == 3 && a.methodReturnType[0] == 'v' &&
        [a getArgumentTypeAtIndex:2][0] == '@';
}
static NSAttributedString *LEMReadAttributed(UIView *view) {
    if (!view) return nil;
    NSString *cn=NSStringFromClass(view.class).lowercaseString;
    if (![view isKindOfClass:UILabel.class] && ![cn containsString:@"richtext"] && !LEMTextViewCompatible(view)) return nil;
    for (NSString *name in @[@"attributedString",@"attributedText"]) {
        SEL sel=NSSelectorFromString(name);
        NSMethodSignature *sig=[view methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments!=2 || sig.methodReturnType[0]!='@') continue;
        @try {
            id value=((id (*)(id,SEL))objc_msgSend)(view,sel);
            if ([value isKindOfClass:NSAttributedString.class]) return value;
        } @catch (__unused NSException *exception) {}
    }
    return nil;
}
static void LEMWriteAttributed(UIView *view, NSAttributedString *text) {
    if (!LEMTextViewCompatible(view)) return;
    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(view,LEMTextSetter(view),text);
    } @catch (__unused NSException *exception) { }
}
static void LEMRestoreInline(UIView *label) {
    NSAttributedString *applied = objc_getAssociatedObject(label, &kLEMInlineApplied);
    NSAttributedString *original = objc_getAssociatedObject(label, &kLEMInlineOriginal);
    if (applied && original && [LEMReadAttributed(label) isEqualToAttributedString:applied]) {
        LEMWriteAttributed(label,original);
    }
    objc_setAssociatedObject(label, &kLEMInlineApplied, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kLEMInlineOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kLEMInlineSignature, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL LEMStatusPrefix(NSString *text, NSString *name) {
    if (text.length <= name.length) return NO;
    if (![[text substringToIndex:name.length] isEqualToString:name]) return NO;
    NSString *suffix = [text substringFromIndex:name.length];
    for (NSString *prefix in @[@" đã cập nhật", @" đã thay đổi", @" đã chia sẻ", @" đã đăng",
         @" updated", @" changed", @" shared", @" posted", @" · ", @" • "]) {
        if ([suffix hasPrefix:prefix]) return YES;
    }
    return NO;
}
// A mixed author line needs real text reflow, not an icon at the edge of
// its bounding box. Render a noninteractive sibling, retaining the original
// Facebook string, accessibility and hit-test view. Never call its text setter.
static char kLEMNameLineLabel, kLEMNameLineMask;
static NSHashTable<UIView *> *gLEMNameLineViews;
static void LEMRestoreNameLine(UIView *view) {
    UILabel *copy=objc_getAssociatedObject(view,&kLEMNameLineLabel);
    CALayer *mask=objc_getAssociatedObject(view,&kLEMNameLineMask);
    if (mask && view.layer.mask==mask) view.layer.mask=nil;
    [copy removeFromSuperview];
    objc_setAssociatedObject(view,&kLEMNameLineLabel,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view,&kLEMNameLineMask,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// The native text often has an intrinsic width (e.g. 197pt for a comment
// header). Find additional empty room in its own row, not the whole screen.
static CGFloat LEMNameLineFreeWidth(UIView *view, UIWindow *root, CGRect frame) {
    UIView *parent=view.superview;
    CGFloat right=MIN(CGRectGetMaxX(parent.bounds),
        CGRectGetMaxX([parent convertRect:CGRectInset(root.bounds,12,0) fromView:root]));
    CGRect band=CGRectMake(CGRectGetMaxX(frame),CGRectGetMinY(frame)+1,
        MAX(0,right-CGRectGetMaxX(frame)),MAX(1,frame.size.height-2));
    for (UIView *other in parent.subviews) {
        if (other==view || other.hidden || other.alpha<0.05 ||
            [other.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
        CGRect r=[other convertRect:other.bounds toView:parent];
        if (CGRectIntersectsRect(r,band)) right=MIN(right,CGRectGetMinX(r)-3);
    }
    return MAX(frame.size.width,MIN(frame.size.width+32,right-CGRectGetMinX(frame)));
}
static BOOL LEMNameLineReject(UIView *view, NSString *reason) {
    static char kLEMNameLineReject;
    NSString *last=objc_getAssociatedObject(view,&kLEMNameLineReject);
    if (![last isEqualToString:reason]) {
        objc_setAssociatedObject(view,&kLEMNameLineReject,reason,OBJC_ASSOCIATION_COPY_NONATOMIC);
        FBPTraceLine(@"[LEM NameLine] reject=%@ class=%@ size=%.0fx%.0f",reason,
            NSStringFromClass(view.class),view.bounds.size.width,view.bounds.size.height);
    }
    LEMRestoreNameLine(view);
    return NO;
}
static BOOL LEMRenderNameLine(UIView *view, UIWindow *root, NSString *target, UIImage *image, CGFloat size, CGFloat gap) {
    if (!view || !view.superview || view.window!=root || !image || !target.length) return NO;
    NSAttributedString *original=LEMReadAttributed(view);
    if (!original.length || original.length>240 || !LEMStatusPrefix(LEMNormalizedName(original.string),target)) return LEMNameLineReject(view,@"source");
    // Find the actual UTF-16 end of the name; normalized lengths may differ.
    NSUInteger end=NSNotFound;
    for (NSUInteger i=1;i<=MIN(original.length,(NSUInteger)100);i++) {
        if ([LEMNormalizedName([original.string substringToIndex:i]) isEqualToString:target]) {end=i;break;}
    }
    if (end==NSNotFound || end>=original.length) return LEMNameLineReject(view,@"prefix");
    NSDictionary *nameAttrs=[original attributesAtIndex:end-1 effectiveRange:NULL];
    UIFont *font=nameAttrs[NSFontAttributeName];
    if (![font isKindOfClass:UIFont.class]) return LEMNameLineReject(view,@"name-font");
    // Require usable native typography. Leave unsupported custom glyph runs alone.
    __block BOOL valid=YES;
    [original enumerateAttributesInRange:NSMakeRange(0,original.length) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop){
        (void)range;
        id f=attrs[NSFontAttributeName], c=attrs[NSForegroundColorAttributeName], a=attrs[NSAttachmentAttributeName];
        if (![f isKindOfClass:UIFont.class] || (c && ![c isKindOfClass:UIColor.class]) ||
            (a && ![a isKindOfClass:NSTextAttachment.class])) {valid=NO;*stop=YES;}
    }];
    if (!valid) return LEMNameLineReject(view,@"attributes");
    CGRect frame=[view convertRect:view.bounds toView:view.superview];
    if (frame.size.width<60 || frame.size.height<11 || frame.size.height>65 ||
        !LEMProfileAnchorVisible(view,root,[view convertRect:view.bounds toView:root])) return LEMNameLineReject(view,@"visibility");
    CALayer *mask=objc_getAssociatedObject(view,&kLEMNameLineMask);
    if (view.layer.mask && view.layer.mask!=mask) return LEMNameLineReject(view,@"native-mask");
    NSMutableAttributedString *modified=[original mutableCopy];
    CGFloat iconSize=MIN(size,MAX(9,font.pointSize*0.82));
    NSTextAttachment *attachment=[NSTextAttachment new];
    attachment.image=image;
    attachment.bounds=CGRectMake(0,(font.capHeight-iconSize)/2,iconSize,iconSize);
    NSMutableAttributedString *insert=[[NSMutableAttributedString alloc] initWithString:@"\u202F" attributes:nameAttrs];
    NSMutableAttributedString *glyph=[[NSAttributedString attributedStringWithAttachment:attachment] mutableCopy];
    [glyph addAttribute:NSFontAttributeName value:font range:NSMakeRange(0,glyph.length)];
    [insert appendAttributedString:glyph];
    [modified insertAttributedString:insert atIndex:end];
    NSAttributedString *prefix=[modified attributedSubstringFromRange:NSMakeRange(0,end+insert.length)];
    CGFloat originalWidth=frame.size.width;
    CGFloat freeWidth=LEMNameLineFreeWidth(view,root,frame);
    // Keep the original font size if it fits. If the host provides no spare
    // width, try small local typography adjustments (maximum 8%).
    BOOL fits=NO;
    for (NSUInteger attempt=0;attempt<4;attempt++) {
        CGFloat scale=1.0-attempt*0.025;
        NSMutableAttributedString *trial=[modified mutableCopy];
        if (attempt) {
            [modified enumerateAttribute:NSFontAttributeName inRange:NSMakeRange(0,modified.length)
                options:0 usingBlock:^(id value, NSRange range, BOOL *stop){
                    (void)stop;
                    if ([value isKindOfClass:UIFont.class]) {
                        UIFont *f=(UIFont *)value;
                        [trial addAttribute:NSFontAttributeName value:[f fontWithSize:f.pointSize*scale] range:range];
                    }
                }];
        }
        CGFloat desiredWidth=originalWidth;
        for (NSUInteger widthAttempt=0;widthAttempt<2;widthAttempt++) {
            desiredWidth=widthAttempt?freeWidth:originalWidth;
            if (ceil([trial attributedSubstringFromRange:NSMakeRange(0,prefix.length)].size.width)>desiredWidth) continue;
            UILabel *probe=[[UILabel alloc] initWithFrame:CGRectMake(0,0,desiredWidth,frame.size.height)];
            probe.numberOfLines=0; probe.lineBreakMode=NSLineBreakByWordWrapping;
            probe.attributedText=trial;
            CGSize fitting=[probe sizeThatFits:CGSizeMake(desiredWidth,CGFLOAT_MAX)];
            if (ceil(fitting.height)<=ceil(frame.size.height)+2) {
                modified=trial;frame.size.width=desiredWidth;fits=YES;break;
            }
        }
        if (fits) break;
    }
    if (!fits) return LEMNameLineReject(view,@"layout-no-room");
    if (!CGRectContainsRect(root.bounds,[view.superview convertRect:frame toView:root]))
        return LEMNameLineReject(view,@"outside-window");
    UILabel *copy=objc_getAssociatedObject(view,&kLEMNameLineLabel);
    if (!copy) {
        copy=[[UILabel alloc] initWithFrame:frame];
        copy.userInteractionEnabled=NO; copy.isAccessibilityElement=NO;
        copy.accessibilityElementsHidden=YES; copy.accessibilityIdentifier=@"lem-name-line";
        copy.backgroundColor=UIColor.clearColor; copy.textColor=UIColor.labelColor; copy.numberOfLines=0;
        copy.lineBreakMode=NSLineBreakByWordWrapping;
        objc_setAssociatedObject(view,&kLEMNameLineLabel,copy,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    (void)gap;
    copy.frame=frame;
    if (![copy.attributedText isEqualToAttributedString:modified]) copy.attributedText=modified;
    CGSize fitting=[copy sizeThatFits:CGSizeMake(frame.size.width,CGFLOAT_MAX)];
    if (ceil(fitting.height)>ceil(frame.size.height)+2) return LEMNameLineReject(view,@"final-fit");
    if (copy.superview!=view.superview) {
        [copy removeFromSuperview];
        [view.superview insertSubview:copy aboveSubview:view];
    }
    if (!mask) {
        mask=[CALayer layer]; mask.frame=view.bounds;
        mask.backgroundColor=UIColor.clearColor.CGColor;
        objc_setAssociatedObject(view,&kLEMNameLineMask,mask,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    mask.frame=view.bounds; view.layer.mask=mask;
    [CATransaction commit];
    if (!gLEMNameLineViews) gLEMNameLineViews=[NSHashTable weakObjectsHashTable];
    [gLEMNameLineViews addObject:view];
    return YES;
}
static void LEMClearEverywhere(UIWindow *root) {
    for (UIView *view in gLEMNameLineViews.allObjects) LEMRestoreNameLine(view);
    [gLEMNameLineViews removeAllObjects];
    NSArray<UIView *> *pool = objc_getAssociatedObject(root,&kLEMDecorativePool);
    for (UIView *v in pool) [v removeFromSuperview];
    objc_setAssociatedObject(root,&kLEMDecorativePool,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *label in gLEMInlineLabels.allObjects) LEMRestoreInline(label);
    [gLEMInlineLabels removeAllObjects];
}
static void LEMApplyEverywhere(UIWindow *root) {
    if (!root || !NSThread.isMainThread) return;
    NSInteger index = MAX(0,MIN(12,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewIndex"]));
    UIImage *customEmoji = LEMStudioRotatingEmoji() ?: LEMDecorativeEmojiImage();
    NSString *symbol = LEMDecorativeSymbol(index);
    BOOL automatic=FBPEnabled(@"lemProfileAutoName");
    if (!automatic) gLEMAutoProfileTarget=nil;
    NSString *target = automatic ? (gLEMAutoProfileTarget ?: @"") : LEMNormalizedName([FBPPrefs.shared stringForKey:@"lemProfileDecorationName"]);
    BOOL everywhere=FBPEnabled(@"lemBadgeEverywhere");
    BOOL enabled=FBPEnabled(@"lemProfileDecorationEnabled");
    BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    // Report early exits too; older logs only reported completed scans.
    static NSString *lastGate=nil;
    NSString *gate=[NSString stringWithFormat:@"enabled=%d everywhere=%d auto=%d learned=%d targetLength=%lu index=%ld emoji=%d symbol=%d active=%d",
        enabled,everywhere,automatic,gLEMAutoProfileTarget.length>0,(unsigned long)target.length,(long)index,customEmoji!=nil,symbol.length>0,active];
    if (![lastGate isEqualToString:gate]) { lastGate=[gate copy]; FBPTraceLine(@"[LEM BadgeGate] %@",gate); }
    if (!enabled || !target.length || !active) {
        LEMClearEverywhere(root); return;
    }
    // Verification-like presets remain profile-only, never substitute a checkmark on posts.
    if (!symbol.length && !customEmoji) { LEMClearEverywhere(root); return; }
    if (!gLEMInlineLabels) gLEMInlineLabels = [NSHashTable weakObjectsHashTable];
    NSArray<NSNumber *> *defaults = @[@0x168AFF,@0xE9B949,@0xA8B5C7,@0xEBC46C,@0x66D9FF,@0x36C98B,
        @0xF8CC53,@0xFF7043,@0xFF548B,@0xBF99FF,@0xC1CCFF,@0xF5DE60,@0xF7B6D2];
    NSArray<NSNumber *> *palette = @[@0,@0x168AFF,@0xE9B949,@0xFF548B,@0xBF99FF];
    NSInteger p = MAX(0,MIN(4,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewPalette"]));
    unsigned rgb = p ? palette[p].unsignedIntValue : defaults[index].unsignedIntValue;
    UIColor *color = [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    UIImage *image = customEmoji ?: [UIImage systemImageNamed:symbol] ?: [UIImage systemImageNamed:@"star.fill"];
    CGFloat size = MIN(16, MAX(10,[FBPPrefs.shared doubleForKey:@"lemBadgePreviewSize"]));
    CGFloat gap = MIN(5.0, MAX(2.0, [FBPPrefs.shared doubleForKey:@"lemBadgeGap"] / 3.0));
    CGFloat vertical = MAX(-8,MIN(8,[FBPPrefs.shared doubleForKey:@"lemBadgeVertical"]));
    // Keep post and comment text read-only. Facebook rich text layout caches cannot be updated safely through setters.
    NSMutableArray<UIView *> *pool = objc_getAssociatedObject(root,&kLEMDecorativePool);
    if (!pool) {
        pool = [NSMutableArray array];
        objc_setAssociatedObject(root,&kLEMDecorativePool,pool,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *v in pool) v.hidden = YES;
    NSMutableArray *queue = [NSMutableArray arrayWithArray:root.subviews];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableArray<NSValue *> *rects = [NSMutableArray array];
    NSMapTable *axOwners = [NSMapTable strongToWeakObjectsMapTable];
    NSMutableSet<NSString *> *details = [NSMutableSet set];
    NSUInteger noAnchor = 0, noSpace = 0, mixedText = 0, boundsFallback = 0, mixedPlaced=0;
    NSHashTable<UIView *> *activeNameLines=[NSHashTable weakObjectsHashTable];
    NSUInteger cursor=0, used=0, inlineCount=0, nativeInline=0;
    NSMutableSet<NSString *> *matchedClasses = [NSMutableSet set];
    // Restore legacy inline modifications before using overlay-only rendering.
    for (UIView *old in gLEMInlineLabels.allObjects) LEMRestoreInline(old);
    [gLEMInlineLabels removeAllObjects];
    while (cursor<queue.count && cursor<2300 && used<20) {
        id element = queue[cursor++];
        if ([seen containsObject:element] || [pool containsObject:element] ||
            element == objc_getAssociatedObject(root,&kLEMProfileAccessory)) continue;
        [seen addObject:element];
        UIView *v = [element isKindOfClass:UIView.class] ? (UIView *)element : nil;
        if (v && (v.hidden || v.alpha<0.05 || [v.accessibilityIdentifier hasPrefix:@"lem-"])) continue;
        NSString *cn = NSStringFromClass([element class]);
        if ([cn hasPrefix:@"FBPLEM"] || [cn hasPrefix:@"FBPSettings"]) continue;
        NSString *label = [element respondsToSelector:@selector(accessibilityLabel)] ? [element accessibilityLabel] : nil;
        CGRect rect = LEMVisibleAXRect(element,root);
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *uiLabel = (UILabel *)v;
            if (uiLabel.text.length) label = uiLabel.text;
            rect = [v convertRect:[uiLabel textRectForBounds:v.bounds limitedToNumberOfLines:1] toView:root];
        }
        // The native view is a real UIView even when its accessibility
        // frame is empty. This is a visibility test, not guessed text bounds.
        if (v && LEMTextViewCompatible(v) && v.window == root &&
            (CGRectIsNull(rect) || CGRectIsEmpty(rect)) && !CGRectIsEmpty(v.bounds)) {
            rect = [v convertRect:v.bounds toView:root];
        }
        // Some title and author views expose the actual name only through their text getter.
        if (v && (LEMTextViewCompatible(v) || [cn containsString:@"RichText"])) {
            NSAttributedString *rendered=LEMReadAttributed(v);
            NSString *readName=LEMNormalizedName(rendered.string);
            if ([readName isEqualToString:target] || LEMStatusPrefix(readName,target)) {
                label=rendered.string;
            }
        }
        UIView *navOwner=v ?: [axOwners objectForKey:element];
        BOOL inNav=NO;
        for (UIView *p=navOwner;p && p!=root;p=p.superview) {
            NSString *name=NSStringFromClass(p.class).lowercaseString;
            if ([name containsString:@"navigationbar"] || [name containsString:@"navheader"]) {inNav=YES;break;}
        }
        BOOL compactHeader=inNav && !LEMFeedHeaderVisible(root) && !CGRectIsNull(rect) &&
            CGRectGetMinY(rect)>=root.safeAreaInsets.top-3 &&
            CGRectGetMaxY(rect)<=root.safeAreaInsets.top+85;
        NSString *normalizedLabel = LEMNormalizedName(label);
        BOOL exactName = [normalizedLabel isEqualToString:target];
        BOOL nameMatch = exactName || LEMStatusPrefix(normalizedLabel,target);
        // FB RichText may expose an empty accessibilityFrame even though the
        // underlying view has a valid layout. Only recover exact, compact
        // name-only views; never estimate a position inside a mixed sentence.
        if (exactName && (CGRectIsNull(rect) || CGRectIsEmpty(rect))) {
            UIView *ownerView = v ?: [axOwners objectForKey:element];
            if (!v && [element isKindOfClass:UIAccessibilityElement.class]) {
                UIAccessibilityElement *ax = (UIAccessibilityElement *)element;
                id container = ax.accessibilityContainer;
                CGRect local = ax.accessibilityFrameInContainerSpace;
                if ([container isKindOfClass:UIView.class] && !CGRectIsEmpty(local) &&
                    !CGRectIsNull(local) && !CGRectIsInfinite(local)) {
                    UIView *containerView = (UIView *)container;
                    if (containerView.window == root &&
                        [LEMNormalizedName(containerView.accessibilityLabel) isEqualToString:target]) {
                        rect = [containerView convertRect:local toView:root];
                        boundsFallback++;
                    }
                }
            }
            if ((CGRectIsNull(rect) || CGRectIsEmpty(rect)) && ownerView.window == root &&
                [NSStringFromClass(ownerView.class) containsString:@"RichText"] &&
                [LEMNormalizedName(ownerView.accessibilityLabel) isEqualToString:target]) {
                CGRect local = ownerView.bounds;
                if (local.size.height >= 11 && local.size.height <= 30 &&
                    local.size.width >= 30 && local.size.width <= CGRectGetWidth(root.bounds)*0.65) {
                    rect = [ownerView convertRect:local toView:root];
                    boundsFallback++;
                }
            }
        }
        if (nameMatch) {
            [matchedClasses addObject:cn];
            if ([cn containsString:@"RichText"] || [cn containsString:@"AccessibilityElementProxy"]) {
                [details addObject:[NSString stringWithFormat:@"%@:%@/%.0fx%.0f/get=%d/set=%d",
                    cn, [normalizedLabel isEqualToString:target] ? @"exact" : @"mixed",
                    CGRectIsNull(rect) ? 0.0 : rect.size.width, CGRectIsNull(rect) ? 0.0 : rect.size.height,
                    [element respondsToSelector:(v ? LEMTextGetter(v) : @selector(attributedText))],
                    [element respondsToSelector:(v ? LEMTextSetter(v) : @selector(setAttributedText:))]]];
            }
        }
        if (nameMatch && ![normalizedLabel isEqualToString:target]) mixedText++;
        BOOL mixedCandidate=everywhere && !exactName && nameMatch && v &&
            [cn containsString:@"RichText"] && rect.size.height<=64;
        if (mixedCandidate && LEMIsNativeRichText(v) && !CGRectIsNull(rect) && LEMRenderNameLine(v,root,target,
            customEmoji ?: [image imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal],size,gap)) {
            [activeNameLines addObject:v]; [rects addObject:[NSValue valueWithCGRect:rect]];
            mixedPlaced++;
        }
        if ((everywhere || compactHeader) && !CGRectIsNull(rect) && exactName &&
            rect.size.height>=11 && rect.size.height<=(compactHeader?38:30) && rect.size.width>=30 &&
            (compactHeader || CGRectGetMinY(rect)>root.safeAreaInsets.top+15) &&
            CGRectGetMaxY(rect)<CGRectGetHeight(root.bounds)-root.safeAreaInsets.bottom-45) {
            BOOL duplicate=NO;
            for (NSValue *r in rects) if (CGRectIntersectsRect(r.CGRectValue,rect)) {duplicate=YES;break;}
            CGRect frame=CGRectMake(CGRectGetMaxX(rect)+gap,CGRectGetMidY(rect)-size/2+vertical,size,size);
            if (!duplicate && CGRectContainsRect(root.bounds,frame)) {
                // Anchor to the actual label/container so a scroll moves it
                // immediately with the name. For virtual AX-only elements use
                // their view container, if available.
                // RichText AX elements may point to another virtual element,
                // not directly to a UIView. Remember the emitting view.
                UIView *anchor = v ?: [axOwners objectForKey:element];
                id owner = element;
                for (NSUInteger depth=0; !anchor && owner && depth<8; depth++) {
                    if (![owner respondsToSelector:@selector(accessibilityContainer)]) break;
                    id next = [owner accessibilityContainer];
                    if (!next || next == owner) break;
                    if ([next isKindOfClass:UIView.class]) { anchor=next; break; }
                    anchor=[axOwners objectForKey:next];
                    owner=next;
                }
                if (!anchor || anchor.window!=root) noAnchor++;
                // Avoid painting over a mixed author/status line. Such a line
                // requires an actual inline text attachment, not an overlay.
                NSString *ownerText=LEMNormalizedName(anchor.accessibilityLabel);
                NSAttributedString *ownerAttributed=LEMReadAttributed(anchor);
                NSString *ownerRendered=LEMNormalizedName(ownerAttributed.string);
                BOOL mixedOwner=LEMStatusPrefix(ownerText,target) || LEMStatusPrefix(ownerRendered,target);
                UIView *host = mixedOwner ? nil : anchor;
                if (mixedOwner) mixedText++;
                // Find the closest ancestor with room for the badge, without
                // escaping its scroll cell or attaching to the whole screen.
                for (NSUInteger depth=0; host && depth<8; depth++) {
                    CGRect local = [host convertRect:frame fromView:root];
                    if (CGRectContainsRect(host.bounds,local)) break;
                    if ([host isKindOfClass:UIScrollView.class] || host==root ||
                        [host isKindOfClass:UICollectionViewCell.class] || [host isKindOfClass:UITableViewCell.class]) { host=nil;break; }
                    host=host.superview;
                }
                UIView *profile=objc_getAssociatedObject(root,&kLEMProfileAccessory);
                BOOL overlapsProfile=profile && !profile.hidden && profile.superview &&
                    CGRectIntersectsRect([profile convertRect:profile.bounds toView:root],frame);
                BOOL profileHeading=gLEMConfirmedProfileWindow==root && !CGRectIsNull(gLEMConfirmedProfileNameRect) && CGRectIntersectsRect(gLEMConfirmedProfileNameRect,rect);
                BOOL overlapsText=NO;
                if (host) {
                    NSMutableArray<UIView *> *nearby=[NSMutableArray arrayWithArray:host.subviews];
                    for (NSUInteger k=0;k<nearby.count && k<90;k++) {
                        UIView *other=nearby[k];
                        if (other.hidden || other.alpha<0.05 || [other.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
                        CGRect otherRect=[other convertRect:other.bounds toView:root];
                        if (!CGRectIntersectsRect(otherRect,CGRectInset(frame,-1,-1))) continue;
                        if (other!=anchor && ![anchor isDescendantOfView:other] && ([other isKindOfClass:UILabel.class] || LEMTextViewCompatible(other))) {
                            if ([other isKindOfClass:UILabel.class]) {UILabel *l=(UILabel *)other;otherRect=[l convertRect:[l textRectForBounds:l.bounds limitedToNumberOfLines:1] toView:root];}
                            if (CGRectIntersectsRect(otherRect,CGRectInset(frame,-1,-1))) {overlapsText=YES;break;}
                        }
                        [nearby addObjectsFromArray:other.subviews];
                    }
                }
                if (host && host!=root && ![host isKindOfClass:UIScrollView.class] && host.bounds.size.height<root.bounds.size.height*0.65 && LEMProfileAnchorVisible(anchor,root,rect) && !overlapsProfile && !profileHeading && !overlapsText &&
                    CGRectContainsRect(host.bounds,[host convertRect:frame fromView:root])) {
                    UIImageView *badge;
                    if (used<pool.count) badge=(UIImageView *)pool[used];
                    else {
                        badge=[[UIImageView alloc] init];
                        badge.userInteractionEnabled=NO;
                        badge.contentMode=UIViewContentModeScaleAspectFit;
                        badge.accessibilityElementsHidden=YES;
                        badge.accessibilityIdentifier=@"lem-inline-decoration";
                        [pool addObject:badge];
                    }
                    if (badge.superview!=host) { [badge removeFromSuperview]; [host addSubview:badge]; }
                    badge.frame=[host convertRect:frame fromView:root];
                    badge.image=image;badge.tintColor=color;
                    badge.layer.shadowColor=color.CGColor;
                    badge.layer.shadowOpacity=FBPEnabled(@"lemBadgePreviewGlow")?0.5:0;
                    badge.layer.shadowRadius=4;badge.layer.shadowOffset=CGSizeZero;
                    badge.hidden=NO;
                    [host bringSubviewToFront:badge];
                    LEMStudioAnimate(badge);
                    [rects addObject:[NSValue valueWithCGRect:rect]];
                    used++;
                } else {
                    noSpace++;
                    if (details.count<24) [details addObject:[NSString stringWithFormat:@"blocked/%@/host=%@/mixed=%d/collision=%d/header=%d",cn,host?NSStringFromClass(host.class):@"none",mixedOwner,overlapsText,compactHeader]];
                }
            }
        }
        if (v) {
            [queue addObjectsFromArray:v.subviews];
            NSArray *elements=v.accessibilityElements;
            if ([elements isKindOfClass:NSArray.class]) {
                for (NSUInteger i=0;i<MIN(elements.count,(NSUInteger)80);i++) {
                    id ax=elements[i];
                    [axOwners setObject:v forKey:ax];
                    [queue addObject:ax];
                }
            }
        }
    }
    for (NSUInteger i=used;i<pool.count;i++) [pool[i] removeFromSuperview];
    for (UIView *old in gLEMNameLineViews.allObjects) if (![activeNameLines containsObject:old]) { LEMRestoreNameLine(old); [gLEMNameLineViews removeObject:old]; }

    // Diagnostic logs contain class names and counts only, never account names. Overlay-only: no inline mutations.
    static CFAbsoluteTime lastReport=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (now-lastReport>8.0) {
        lastReport=now;
        FBPTraceEmit([NSString stringWithFormat:@"[LEM badges] nodes=%lu inline=%lu overlay=%lu classes=%@",
            (unsigned long)cursor,(unsigned long)inlineCount,(unsigned long)used,
            [[matchedClasses allObjects] componentsJoinedByString:@","]]);
        FBPTraceEmit([NSString stringWithFormat:@"[LEM richtext] noAnchor=%lu noSpace=%lu mixed=%lu boundsFallback=%lu nativeInline=%lu nameLine=%lu details=%@",
            (unsigned long)noAnchor,(unsigned long)noSpace,(unsigned long)mixedText,(unsigned long)boundsFallback,(unsigned long)nativeInline,(unsigned long)mixedPlaced,
            [[details allObjects] componentsJoinedByString:@";"]]);
    }
}

static void LEMRefreshWordmark(UIWindow *window);
static void LEMRefreshSakuraEffects(UIWindow *window);
static void LEMStartProfileDecoration(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NSTimer *timer = [NSTimer timerWithTimeInterval:0.35 repeats:YES block:^(__unused NSTimer *tick) {
                static __weak UIWindow *lastWindow = nil;
                UIWindow *activeWindow=[FBPToastWindow appKeyWindow];
                LEMRefreshWordmark(activeWindow);
                if (!FBPEnabled(@"lemProfileDecorationEnabled")) {
                    gLEMAutoProfileTarget=nil;
                    gLEMConfirmedProfileWindow=nil; gLEMConfirmedProfileNameRect=CGRectNull;
                    UIView *previous = objc_getAssociatedObject(lastWindow, &kLEMProfileAccessory);
                    LEMDetachProfileAccessory(previous);
                    LEMClearEverywhere(lastWindow);
                    LEMRefreshSakuraEffects(activeWindow);
                    return;
                }
                UIWindow *window = [FBPToastWindow appKeyWindow];
                if (lastWindow && window != lastWindow) {
                    UIView *previous = objc_getAssociatedObject(lastWindow, &kLEMProfileAccessory);
                    LEMDetachProfileAccessory(previous);
                    LEMClearEverywhere(lastWindow);
                }
                lastWindow = window;
                LEMApplyProfileDecoration(window);
                LEMRefreshSakuraEffects(activeWindow);
                LEMApplyEverywhere(window);
            }];
            [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        });
    });
}

// Restore the original presentation immediately when Facebook reuses a rich
// text view. The native setter receives its original argument unchanged.
%group LEMNameLineLifecycle
%hook FBRichTextView
- (void)setAttributedString:(NSAttributedString *)value {
    if (objc_getAssociatedObject(self,&kLEMNameLineLabel)) LEMRestoreNameLine((UIView *)self);
    %orig(value);
}
- (void)didMoveToSuperview {
    if (objc_getAssociatedObject(self,&kLEMNameLineLabel)) LEMRestoreNameLine((UIView *)self);
    %orig;
}
- (void)didMoveToWindow {
    if (objc_getAssociatedObject(self,&kLEMNameLineLabel)) LEMRestoreNameLine((UIView *)self);
    %orig;
}
%end
%end

%group LEMCommentGlass
%hook UIViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (!self.isViewLoaded || !self.view.window) return;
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
// A reused navigation bar can still contain the old feed wordmark while the
// new tab title is being laid out. Never decorate a visible non-feed title.
static BOOL LEMNonFeedTitle(NSString *value) {
    NSString *label=LEMNormalizedName(value);
    return [@[@"nhóm",@"groups",@"reels",@"thước phim",@"video",@"videos",@"thông báo",@"notifications",
        @"menu",@"bạn bè",@"friends",@"marketplace",@"chợ",@"trang cá nhân",@"profile",
        @"tìm kiếm",@"search",@"tin nhắn",@"messenger",@"saved",@"đã lưu"] containsObject:label];
}
static BOOL LEMHeaderHasOtherTitle(UIView *root, UIWindow *window) {
    if (!root || !window) return NO;
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:root];
    CGFloat top=window.safeAreaInsets.top, width=window.bounds.size.width;
    for (NSUInteger i=0;i<queue.count && i<550;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.05 || v.layer.opacity<0.05 || [v.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
        CGRect r=[v convertRect:v.bounds toView:window];
        if (CGRectGetMaxY(r)<top-5 || CGRectGetMinY(r)>top+85 ||
            CGRectGetMaxX(r)<width*0.08 || CGRectGetMinX(r)>width*0.63) continue;
        [queue addObjectsFromArray:v.subviews];
        if (CGRectGetMinY(r)<top-8 || CGRectGetMaxY(r)>top+85 || CGRectGetMinX(r)<width*0.08 ||
            CGRectGetMinX(r)>width*0.40 || r.size.height<12 || r.size.height>65 || r.size.width<35 || r.size.width>width*0.70) continue;
        if ([v isKindOfClass:UILabel.class] && LEMNonFeedTitle(((UILabel *)v).text)) return YES;
        if (LEMTextViewCompatible(v) && LEMNonFeedTitle(LEMReadAttributed(v).string)) return YES;
        if ((v.accessibilityTraits & UIAccessibilityTraitHeader) && LEMNonFeedTitle(v.accessibilityLabel)) return YES;
    }
    return NO;
}
// Only trust an explicitly selected, identifiable tab. Unknown tab items
// do not veto the genuine feed wordmark.
static BOOL LEMKnownOtherTabSelected(UIWindow *window) {
    if (!window) return NO;
    CGFloat bottom=CGRectGetHeight(window.bounds);
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:window.subviews];
    for (NSUInteger i=0;i<queue.count && i<650;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.05 || v.layer.opacity<0.05) continue;
        CGRect r=[v convertRect:v.bounds toView:window];
        if (CGRectGetMaxY(r)<bottom-150 || CGRectGetMinY(r)>bottom) continue;
        [queue addObjectsFromArray:v.subviews];
        NSString *cn=NSStringFromClass(v.class).lowercaseString;
        if (![cn containsString:@"tabbaritem"] && ![cn containsString:@"tabitem"] && ![cn containsString:@"tabbarbutton"]) continue;
        BOOL selected=(v.accessibilityTraits & UIAccessibilityTraitSelected)!=0 ||
            ([v isKindOfClass:UIControl.class] && ((UIControl *)v).selected);
        if (!selected) continue;
        NSString *ident=v.accessibilityIdentifier.lowercaseString ?: @"";
        if (LEMNonFeedTitle(v.accessibilityLabel) ||
            ([ident containsString:@"tab"] &&
            ([ident containsString:@"group"] || [ident containsString:@"profile"] ||
             [ident containsString:@"reel"] || [ident containsString:@"notification"] ||
             [ident containsString:@"marketplace"] || [ident containsString:@"friend"]))) return YES;
    }
    return NO;
}
static BOOL gLEMBrandBlockedByTitle;
static BOOL LEMBrandGeometry(UIView *logo, UIWindow *window) {
    if (gLEMBrandBlockedByTitle || !logo || !window || logo.window != window || !logo.superview || logo.hidden) return NO;
    if (!FBPIsWordmarkView(logo) && !LEMBrandFallback(logo,window)) return NO;
    for (UIView *p=logo.superview;p && p!=window;p=p.superview) if (p.hidden || p.alpha<0.05) return NO;
    CGRect r=[logo convertRect:logo.bounds toView:window];
    return !CGRectIsEmpty(r) && r.size.width>=55 && r.size.width<=CGRectGetWidth(window.bounds)*0.76 &&
        r.size.height>=10 && r.size.height<=64 && r.size.width>r.size.height*1.65 &&
        CGRectGetMinY(r)>=window.safeAreaInsets.top-8 &&
        CGRectGetMaxY(r)<=window.safeAreaInsets.top+100 && CGRectGetMinX(r)>=0 &&
        CGRectGetMinX(r)<CGRectGetWidth(window.bounds)*0.40;
}
static BOOL LEMFeedHeaderVisible(UIWindow *window) {
    return window && LEMBrandGeometry(gLEMBrandView,window);
}
static UIView *gLEMChristmasMoon;
static void LEMLayoutChristmasSleigh(UIView *logo);
static void LEMRestoreWordmark(void) {
    [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil;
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
static char kLEMPremiumLogoSnow;
static void LEMUpdateChristmasGarland(UILabel *label) {
    CALayer *garland=objc_getAssociatedObject(label,&kLEMChristmasGarland);
    CALayer *hat=objc_getAssociatedObject(label,&kLEMChristmasHatLayer);
    CALayer *snow=objc_getAssociatedObject(label,&kLEMPremiumLogoSnow);
    if (!LEMChristmasTheme() || label.bounds.size.width<45 || label.bounds.size.height<24) {
        [garland removeFromSuperlayer]; [hat removeFromSuperlayer]; [snow removeFromSuperlayer];
        objc_setAssociatedObject(label,&kLEMPremiumLogoSnow,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label,&kLEMChristmasGarland,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label,&kLEMChristmasHatLayer,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!hat) {
        hat=[CALayer layer]; hat.contents=(__bridge id)LEMChristmasHat().CGImage;
        hat.contentsGravity=kCAGravityResizeAspect; [label.layer addSublayer:hat];
        objc_setAssociatedObject(label,&kLEMChristmasHatLayer,hat,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect snowFrame=CGRectMake(23,-6,MAX(12,label.bounds.size.width-24),7);
    if (!snow) {snow=[CALayer layer]; [label.layer insertSublayer:snow atIndex:0]; objc_setAssociatedObject(label,&kLEMPremiumLogoSnow,snow,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    if (!CGRectEqualToRect(snow.frame,snowFrame)) LEMPremiumSnowLayer(snow,snowFrame);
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
    LEMLayoutChristmasSleigh(logo);
}
static void LEMRefreshWordmark(UIWindow *window) {
    if (!NSThread.isMainThread) return;
    if (!window || !FBPEnabled(@"lemStudioBranding") ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        LEMRestoreWordmark(); return;
    }
    gLEMBrandBlockedByTitle=LEMKnownOtherTabSelected(window) || LEMHeaderHasOtherTitle(window,window);
    if (gLEMBrandBlockedByTitle) { LEMRestoreWordmark(); return; }
    UIView *current=gLEMBrandView;
    if (LEMBrandGeometry(current,window)) { LEMStudioBrand(current); return; }
    // No geometry-only retention on a reused bar. Restore the original when
    // the wordmark is no longer visibly valid, even during a tab transition.
    LEMRestoreWordmark();
    static CFAbsoluteTime lastSearch=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (now-lastSearch<0.35) return;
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
        b>=0.48 && b-r>=0.20 && b-g>=0.06 && g>=r-0.025;
}
static UIColor *LEMAccentRead(UIView *v, NSString *key) {
    if ([key isEqualToString:@"tint"]) return v.tintColor;
    if ([key isEqualToString:@"bg"]) return v.backgroundColor;
    if ([key isEqualToString:@"layerbg"] && v.layer.backgroundColor) return [UIColor colorWithCGColor:v.layer.backgroundColor];
    if ([key isEqualToString:@"text"] && [v isKindOfClass:UILabel.class]) return ((UILabel *)v).textColor;
    if ([key isEqualToString:@"title"] && [v isKindOfClass:UIButton.class]) return [(UIButton *)v titleColorForState:UIControlStateNormal];
    if ([key isEqualToString:@"border"] && v.layer.borderColor) return [UIColor colorWithCGColor:v.layer.borderColor];
    return nil;
}
static void LEMAccentWrite(UIView *v, NSString *key, UIColor *c) {
    if ([key isEqualToString:@"tint"]) v.tintColor=c;
    else if ([key isEqualToString:@"bg"]) v.backgroundColor=c;
    else if ([key isEqualToString:@"layerbg"]) v.layer.backgroundColor=c.CGColor;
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
    UIColor *paint=accent;
    if (LEMChristmasTheme() && ([key isEqualToString:@"bg"] || [key isEqualToString:@"layerbg"]) && CGColorGetAlpha(source.CGColor)>=0.65)
        paint=LEMThemeColor(@"#803042",0x803042);
    UIColor *desired=[paint colorWithAlphaComponent:CGColorGetAlpha(source.CGColor)];
    if (!record) {record=[NSMutableDictionary dictionary]; [gLEMSakuraPaint setObject:record forKey:v];}
    record[key]=@[source,desired];
    if (![current isEqual:desired]) LEMAccentWrite(v,key,desired);
}
static NSString *LEMActionText(UIView *v) {
    NSString *label=LEMNormalizedName(v.accessibilityLabel);
    if (!label.length && [v isKindOfClass:UIButton.class]) label=LEMNormalizedName(((UIButton *)v).currentTitle);
    if (!label.length && [v isKindOfClass:UILabel.class]) label=LEMNormalizedName(((UILabel *)v).text);
    if (!label.length && LEMTextViewCompatible(v)) label=LEMNormalizedName(LEMReadAttributed(v).string);
    return label;
}
static BOOL LEMChristmasProfileAction(NSString *label) {
    return [@[@"bảng điều khiển",@"professional dashboard",@"tất cả",@"all",@"xem tất cả",@"see all",@"bộ lọc",@"filters",@"filter",@"tạo",@"create",@"chỉnh sửa trang cá nhân",@"edit profile",@"thêm bạn bè",@"add friend",@"tạo tin",@"create story",@"tham gia",@"join",@"khám phá",@"discover",@"explore"] containsObject:label];
}
static BOOL LEMChristmasAXAction(UIView *v) {
    if (!LEMChristmasTheme() || v.bounds.size.height>80 || v.bounds.size.height<12 ||
        v.bounds.size.width<25 || v.bounds.size.width>260) return NO;
    NSArray *elements=v.accessibilityElements;
    if (![elements isKindOfClass:NSArray.class] || elements.count>8) return NO;
    for (id e in elements) if ([e respondsToSelector:@selector(accessibilityLabel)]) {
        NSString *label=LEMNormalizedName([e accessibilityLabel]);
        if (LEMChristmasProfileAction(label) || [@[@"tham gia",@"join"] containsObject:label]) return YES;
    }
    return NO;
}
static BOOL LEMAccentAction(UIView *v) {
    NSString *label=LEMNormalizedName(v.accessibilityLabel);
    if ([v isKindOfClass:UIButton.class] && !label.length) label=LEMNormalizedName(((UIButton *)v).currentTitle);
    if ([v isKindOfClass:UILabel.class] && !label.length) label=LEMNormalizedName(((UILabel *)v).text);
    if ([@[@"thích",@"bỏ thích",@"like",@"unlike",@"thêm bạn bè",@"thêm bạn",@"add friend",@"add friends",
        @"tạo tin",@"create story",@"create a story"] containsObject:label]) return YES;
    if (LEMChristmasTheme() && LEMChristmasProfileAction(LEMActionText(v))) return YES;
    NSString *ident=v.accessibilityIdentifier.lowercaseString ?: @"";
    if (LEMChristmasTheme() && ([ident containsString:@"professional_dashboard"] || [ident containsString:@"profile_filter"])) return YES;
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
static NSMapTable<UIView *, NSArray<NSAttributedString *> *> *gLEMChristmasTextPaint;
static void LEMChristmasRestoreText(UIView *v) {
    NSArray *pair=[gLEMChristmasTextPaint objectForKey:v];
    if (pair.count==2 && [LEMReadAttributed(v) isEqualToAttributedString:pair[1]]) LEMWriteAttributed(v,pair[0]);
    [gLEMChristmasTextPaint removeObjectForKey:v];
}
static void LEMChristmasPaintText(UIView *v, UIColor *accent) {
    if (!LEMTextViewCompatible(v) || !LEMChristmasProfileAction(LEMActionText(v))) return;
    if (!gLEMChristmasTextPaint) gLEMChristmasTextPaint=[NSMapTable weakToStrongObjectsMapTable];
    NSAttributedString *current=LEMReadAttributed(v);
    if (!current.length) return;
    NSArray *previous=[gLEMChristmasTextPaint objectForKey:v];
    NSAttributedString *source=previous.count==2 && [current isEqualToAttributedString:previous[1]]?previous[0]:current;
    NSMutableAttributedString *paint=[source mutableCopy];
    [source enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0,source.length) options:0
        usingBlock:^(id value, NSRange range, BOOL *stop) {
            (void)stop;
            if ([value isKindOfClass:UIColor.class] && LEMAccentBlue(value,v))
                [paint addAttribute:NSForegroundColorAttributeName value:accent range:range];
        }];
    if ([paint isEqualToAttributedString:source]) return;
    if (![current isEqualToAttributedString:paint]) LEMWriteAttributed(v,paint);
    NSAttributedString *actual=LEMReadAttributed(v);
    if ([actual isEqualToAttributedString:paint]) [gLEMChristmasTextPaint setObject:@[[source copy],[actual copy]] forKey:v];
}
// Some FDS/Bloks controls render their blue background as a shape layer,
// not a UIView background. Keep original paint and restore on reuse.
static NSMapTable<CALayer *, NSDictionary *> *gLEMNoelLayerPaint;
static CGColorRef LEMNoelLayerColor(CALayer *layer, NSString *key) {
    if ([key isEqualToString:@"fill"] && [layer isKindOfClass:CAShapeLayer.class]) return ((CAShapeLayer *)layer).fillColor;
    if ([key isEqualToString:@"stroke"] && [layer isKindOfClass:CAShapeLayer.class]) return ((CAShapeLayer *)layer).strokeColor;
    return layer.backgroundColor;
}
static void LEMNoelWriteLayer(CALayer *layer, NSString *key, CGColorRef color) {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if ([key isEqualToString:@"fill"] && [layer isKindOfClass:CAShapeLayer.class]) ((CAShapeLayer *)layer).fillColor=color;
    else if ([key isEqualToString:@"stroke"] && [layer isKindOfClass:CAShapeLayer.class]) ((CAShapeLayer *)layer).strokeColor=color;
    else layer.backgroundColor=color;
    [CATransaction commit];
}
static void LEMNoelRestoreLayers(NSHashTable<CALayer *> *seen) {
    for (CALayer *layer in gLEMNoelLayerPaint.keyEnumerator.allObjects) {
        if ([seen containsObject:layer]) continue;
        NSDictionary *records=[gLEMNoelLayerPaint objectForKey:layer];
        for (NSString *key in records) {
            NSArray *pair=records[key]; CGColorRef current=LEMNoelLayerColor(layer,key);
            if (current && CGColorEqualToColor(current,((UIColor *)pair[1]).CGColor))
                LEMNoelWriteLayer(layer,key,((UIColor *)pair[0]).CGColor);
        }
        [gLEMNoelLayerPaint removeObjectForKey:layer];
    }
}
static void LEMNoelPaintActionLayers(UIView *v, UIColor *accent, NSHashTable<CALayer *> *seen) {
    if (!LEMChristmasTheme() || v.bounds.size.height>80 || v.bounds.size.width>300) return;
    if (!gLEMNoelLayerPaint) gLEMNoelLayerPaint=[NSMapTable weakToStrongObjectsMapTable];
    NSMutableArray<CALayer *> *queue=[NSMutableArray arrayWithArray:v.layer.sublayers ?: @[]];
    for (NSUInteger i=0;i<queue.count && i<30;i++) {
        CALayer *layer=queue[i];
        if ([layer.delegate isKindOfClass:UIView.class] || layer.contents || layer.hidden) continue;
        if (layer.bounds.size.width>v.bounds.size.width+2 || layer.bounds.size.height>v.bounds.size.height+2) continue;
        [queue addObjectsFromArray:layer.sublayers ?: @[]];
        NSMutableDictionary *records=[[gLEMNoelLayerPaint objectForKey:layer] mutableCopy] ?: [NSMutableDictionary dictionary];
        NSArray *keys=[layer isKindOfClass:CAShapeLayer.class]?@[@"bg",@"fill",@"stroke"]:@[@"bg"];
        for (NSString *key in keys) {
            CGColorRef raw=LEMNoelLayerColor(layer,key); if (!raw) { [records removeObjectForKey:key]; continue; }
            UIColor *current=[UIColor colorWithCGColor:raw];
            NSArray *pair=records[key];
            UIColor *source=pair.count==2 && CGColorEqualToColor(raw,((UIColor *)pair[1]).CGColor)?pair[0]:current;
            if (!LEMAccentBlue(source,v)) { [records removeObjectForKey:key]; continue; }
            UIColor *paint=accent;
            if (([key isEqualToString:@"bg"] || [key isEqualToString:@"fill"]) && CGColorGetAlpha(source.CGColor)>=0.65 && layer.bounds.size.width>=50 && layer.bounds.size.height>=22)
                paint=LEMThemeColor(@"#803042",0x803042);
            UIColor *target=[paint colorWithAlphaComponent:CGColorGetAlpha(source.CGColor)];
            if (!CGColorEqualToColor(raw,target.CGColor)) LEMNoelWriteLayer(layer,key,target.CGColor);
            records[key]=@[source,target];
        }
        if (records.count) { [seen addObject:layer]; [gLEMNoelLayerPaint setObject:records forKey:layer]; }
        else [gLEMNoelLayerPaint removeObjectForKey:layer];
    }
}
static void LEMAccentScan(UIWindow *window, UIColor *accent) {
    if (!gLEMSakuraPaint) gLEMSakuraPaint=[NSMapTable weakToStrongObjectsMapTable];
    NSHashTable<UIView *> *seen=[NSHashTable weakObjectsHashTable];
    NSHashTable<CALayer *> *seenLayers=[NSHashTable weakObjectsHashTable];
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
        BOOL control=[v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] || LEMTextViewCompatible(v);
        BOOL axAction=LEMChristmasAXAction(v);
        BOOL profileAction=LEMChristmasTheme() && (LEMChristmasProfileAction(LEMActionText(v)) || axAction);
        if ((action || axAction) && (control || profileAction || [cn containsString:@"TouchState"] || [cn containsString:@"Button"]) &&
            rect.size.height<=96 && rect.size.width<=CGRectGetWidth(window.bounds)*0.95) {
            [seen addObject:v];
            UIColor *actionColor=LEMChristmasActionColor(v,accent);
            // A rich-text action often lives inside an unlabelled button wrapper.
            // Only walk compact, same-position ancestors; never recolor the post.
            if (profileAction) {
                for (UIView *p=v.superview;p && p!=window;p=p.superview) {
                    CGRect pr=[p convertRect:p.bounds toView:window];
                    if (pr.size.height>72 || pr.size.width>window.bounds.size.width*0.72 ||
                        pr.size.width>MAX(85,rect.size.width+72) || pr.size.height>rect.size.height+38 ||
                        [p isKindOfClass:UIScrollView.class]) break;
                    UIColor *bg=LEMAccentRead(p,@"bg");
                    UIColor *layerBG=LEMAccentRead(p,@"layerbg");
                    if (LEMAccentBlue(bg,p) || LEMAccentBlue(layerBG,p) || [gLEMSakuraPaint objectForKey:p]) {
                        [seen addObject:p];
                        // UIView.backgroundColor and layer.backgroundColor may share storage.
                        // Touch the view first; only use layer fallback if no view color.
                        LEMAccentApply(p,bg?@"bg":@"layerbg",actionColor);
                        break;
                    }
                }
            }
            LEMAccentApply(v,@"tint",actionColor);
            LEMAccentApply(v,v.backgroundColor?@"bg":@"layerbg",actionColor);
            if (profileAction) LEMNoelPaintActionLayers(v,actionColor,seenLayers);
            if (profileAction) LEMChristmasPaintText(v,LEMChristmasGold());
            if ([v isKindOfClass:UILabel.class]) LEMAccentApply(v,@"text",actionColor);
            if ([v isKindOfClass:UIButton.class]) LEMAccentApply(v,@"title",actionColor);
            // Follow only a known action's compact wrappers, never arbitrary content images.
            NSMutableArray<UIView *> *children=[NSMutableArray arrayWithArray:v.subviews];
            for (NSUInteger j=0;j<children.count && j<28;j++) {
                UIView *child=children[j];
                if (child.hidden || child.bounds.size.height>96 || [child isKindOfClass:UIScrollView.class]) continue;
                if (profileAction && ![child isKindOfClass:UIImageView.class]) {
                    [seen addObject:child]; LEMAccentApply(child,child.backgroundColor?@"bg":@"layerbg",actionColor);
                    LEMChristmasPaintText(child,LEMChristmasGold());
                    LEMNoelPaintActionLayers(child,actionColor,seenLayers);
                    [children addObjectsFromArray:child.subviews];
                }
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
    for (UIView *v in gLEMChristmasTextPaint.keyEnumerator.allObjects)
        if (!LEMChristmasTheme() || ![seen containsObject:v]) LEMChristmasRestoreText(v);
    LEMNoelRestoreLayers(seenLayers);
    static CFAbsoluteTime lastAccentLog=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (LEMChristmasTheme() && now-lastAccentLog>12) {
        lastAccentLog=now;
        NSMutableArray *classes=[NSMutableArray array];
        for (UIView *v in gLEMSakuraPaint.keyEnumerator.allObjects) {
            if (classes.count>=12) break;
            [classes addObject:NSStringFromClass(v.class)];
        }
        FBPTraceLine(@"[LEM Noel] accents=%lu rich=%lu layers=%lu classes=%@",(unsigned long)gLEMSakuraPaint.count,(unsigned long)gLEMChristmasTextPaint.count,(unsigned long)gLEMNoelLayerPaint.count,[classes componentsJoinedByString:@"; "]);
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
    BOOL clean=LEMChristmasTheme();
    NSUInteger count=clean?(density==0?8:density==1?12:16):(density==0?12:density==1?20:30);
    if (clean) style=4;
    NSString *signature=[NSString stringWithFormat:@"%ld/%lu/%d",(long)style,(unsigned long)count,clean];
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
        NSInteger particleStyle=style==7?(i%12<9?3:i%12==9?5:i%12==10?7:8):(style==3?(i%3==0?1:0):(style>=4?style-1:style));
        CGFloat size=clean?(3.5+(i%5)*1.25):((style==7 && particleStyle==3)?(5+(i%5)*2.1):(11+(i%5)*2.5));
        UIImageView *petal=[[UIImageView alloc] initWithImage:LEMSakuraParticle(particleStyle)];
        petal.frame=CGRectMake(0,-40,size,size);
        petal.alpha=clean?(0.38+(i%4)*0.10):(0.66+(i%4)*0.07);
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
        group.duration=(clean?15:10)+(i%7)*1.35; fall.duration=group.duration; spin.duration=group.duration;
        group.animations=@[fall,spin]; group.repeatCount=HUGE_VALF;
        group.beginTime=[petal.layer convertTime:CACurrentMediaTime() fromLayer:nil]-(group.duration*((CGFloat)((i*7)%count)/count));
        [petal.layer addAnimation:group forKey:@"lem.sakura.fall"];
    }
}
// Christmas Deluxe: bounded, reversible decorations on recognized UI surfaces.
// Artwork is local and non-interactive; the original avatar / story pixels remain intact.
static NSMapTable<UIView *, CALayer *> *gLEMChristmasFrames;
static __weak UIView *gLEMChristmasEmptyCover;
static CALayer *gLEMChristmasCoverArt;
static __weak CALayer *gLEMCleanCoverGradient;
static char kLEMChristmasAvatarFlag;
static BOOL gLEMChristmasProfileVisible;
static __weak UIView *gLEMChristmasLastAvatar;
static CFAbsoluteTime gLEMChristmasProfileSeenAt;
static UIImage *LEMChristmasSleighArt(void) {
    static UIImage *art; static dispatch_once_t once;
    dispatch_once(&once,^{
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(150,66)];
        art=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
            CGContextRef cg=ctx.CGContext;
            UIColor *gold=LEMChristmasGold(), *red=[UIColor colorWithRed:0.85 green:0.09 blue:0.15 alpha:1];
            UIColor *white=[UIColor colorWithWhite:0.98 alpha:1], *brown=[UIColor colorWithRed:0.65 green:0.35 blue:0.17 alpha:1];
            [gold setStroke];
            UIBezierPath *reins=[UIBezierPath bezierPath]; reins.lineWidth=1.3;
            [reins moveToPoint:CGPointMake(42,27)]; [reins addQuadCurveToPoint:CGPointMake(136,20) controlPoint:CGPointMake(90,36)]; [reins stroke];
            for (NSUInteger i=0;i<2;i++) {
                CGContextSaveGState(cg); CGContextTranslateCTM(cg,72+i*38,26-i*7); CGContextRotateCTM(cg,-0.12);
                [brown setFill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-12,-5,23,13)] fill];
                UIBezierPath *neck=[UIBezierPath bezierPath]; [neck moveToPoint:CGPointMake(5,2)]; [neck addLineToPoint:CGPointMake(11,-12)]; [neck addLineToPoint:CGPointMake(17,-10)]; [neck addLineToPoint:CGPointMake(12,7)]; [neck closePath]; [neck fill];
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10,-15,15,9)] fill];
                [brown setStroke]; UIBezierPath *legs=[UIBezierPath bezierPath]; legs.lineWidth=2.6; legs.lineCapStyle=kCGLineCapRound;
                [legs moveToPoint:CGPointMake(-8,4)]; [legs addLineToPoint:CGPointMake(-15,12)]; [legs addLineToPoint:CGPointMake(-20,12)];
                [legs moveToPoint:CGPointMake(-3,5)]; [legs addLineToPoint:CGPointMake(-7,15)]; [legs addLineToPoint:CGPointMake(-1,17)];
                [legs moveToPoint:CGPointMake(8,5)]; [legs addLineToPoint:CGPointMake(15,11)]; [legs addLineToPoint:CGPointMake(19,8)];
                [legs moveToPoint:CGPointMake(10,3)]; [legs addLineToPoint:CGPointMake(21,5)]; [legs stroke];
                [gold setStroke]; UIBezierPath *horn=[UIBezierPath bezierPath]; horn.lineWidth=1.6; horn.lineCapStyle=kCGLineCapRound;
                for (NSUInteger j=0;j<2;j++) {CGFloat x=12+j*5; [horn moveToPoint:CGPointMake(x,-13)]; [horn addLineToPoint:CGPointMake(x-4,-22)]; [horn addLineToPoint:CGPointMake(x-1,-26)]; [horn moveToPoint:CGPointMake(x-3,-20)]; [horn addLineToPoint:CGPointMake(x+3,-22)];} [horn stroke];
                [red setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(23,-12,4,4)] fill];
                CGContextRestoreGState(cg);
            }
            [red setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(8,30,39,20) cornerRadius:8] fill];
            [gold setStroke]; UIBezierPath *runner=[UIBezierPath bezierPath]; runner.lineWidth=2.8; runner.lineCapStyle=kCGLineCapRound;
            [runner moveToPoint:CGPointMake(3,54)]; [runner addQuadCurveToPoint:CGPointMake(53,49) controlPoint:CGPointMake(45,60)]; [runner addQuadCurveToPoint:CGPointMake(52,44) controlPoint:CGPointMake(58,46)]; [runner stroke];
            [gold setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(10,20,15,15) cornerRadius:3] fill];
            [red setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(26,14,16,25)] fill];
            [[UIColor colorWithRed:1 green:0.76 blue:0.59 alpha:1] setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(29,9,12,12)] fill];
            [white setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(31,16,12,10)] fill];
            [LEMChristmasHat() drawInRect:CGRectMake(24,0,22,16.5)];
            [red setStroke]; UIBezierPath *arm=[UIBezierPath bezierPath]; arm.lineWidth=5; arm.lineCapStyle=kCGLineCapRound;
            [arm moveToPoint:CGPointMake(36,23)]; [arm addLineToPoint:CGPointMake(45,27)]; [arm stroke];
            CGContextSaveGState(cg);
            CGContextSetShadowWithColor(cg,CGSizeZero,3,[UIColor colorWithRed:1 green:0.72 blue:0.18 alpha:1].CGColor);
            [gold setFill];
            for (NSUInteger i=0;i<19;i++) {
                CGFloat x=4+i*6.7,y=59-i*1.65+((i*7)%4)*1.8;
                CGFloat r=i%4==0?1.8:0.75;
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-r,y-r,r*2,r*2)] fill];
            }
            CGContextRestoreGState(cg);
        }];
    }); return art;
}
// The actual separators are only a few points high. Render the garland into
// their existing space instead of altering layout or overlaying post text.
static NSMapTable<UIView *, CALayer *> *gLEMChristmasDividers;
static UIImage *LEMChristmasDividerArt(CGFloat width, CGFloat height) {
    static NSCache<NSString *,UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{cache=[[NSCache alloc] init];cache.countLimit=12;});
    NSString *key=[NSString stringWithFormat:@"%.1f/%.1f",width,height];
    UIImage *image=[cache objectForKey:key]; if (image) return image;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width,height)];
    image=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        CGContextRef cg=ctx.CGContext;
        [[UIColor colorWithRed:0.04 green:0.14 blue:0.09 alpha:1] setFill];
        UIRectFill(CGRectMake(0,0,width,height));
        // Frost along the upper edge, confined to the existing separator.
        UIBezierPath *frost=[UIBezierPath bezierPath]; [frost moveToPoint:CGPointZero];
        [frost addLineToPoint:CGPointMake(width,0)];
        NSUInteger waves=MAX(3,(NSUInteger)(width/10));
        for (NSUInteger i=0;i<waves;i++) {
            CGFloat x=width-width*(i+1)/waves;
            [frost addQuadCurveToPoint:CGPointMake(x,height*0.14) controlPoint:CGPointMake(x+width/waves/2,height*(0.29+(i%3)*0.08))];
        }
        [frost closePath]; [[UIColor colorWithRed:0.99 green:0.98 blue:0.96 alpha:1] setFill]; [frost fill];
        CGFloat center=height*0.65;
        UIBezierPath *wire=[UIBezierPath bezierPath]; wire.lineWidth=0.55;
        [wire moveToPoint:CGPointMake(0,center)];
        NSUInteger count=MAX(6,(NSUInteger)(width/16));
        CGFloat step=width/count;
        for (NSUInteger i=0;i<count;i++) {
            [wire addQuadCurveToPoint:CGPointMake((i+1)*step,center) controlPoint:CGPointMake((i+0.5)*step,height*0.88)];
        }
        [[UIColor colorWithRed:0.74 green:0.56 blue:0.26 alpha:1] setStroke]; [wire stroke];
        for (NSUInteger i=0;i<count;i++) {
            CGFloat x=(i+0.5)*step, y=height*0.70, radius=MIN(1.8,height*0.28);
            CGContextSaveGState(cg);
            CGContextSetShadowWithColor(cg,CGSizeZero,MIN(3,height),[UIColor colorWithRed:1 green:0.68 blue:0.20 alpha:0.95].CGColor);
            [[UIColor colorWithRed:1 green:0.82 blue:0.39 alpha:1] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-radius,y-radius,radius*2,radius*2)] fill];
            CGContextRestoreGState(cg);
            [[UIColor colorWithRed:1 green:0.97 blue:0.80 alpha:1] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x-radius*0.45,y-radius*0.45,radius*0.9,radius*0.9)] fill];
        }
        // A small red bow in the center, entirely within the divider.
        CGFloat mid=width/2, span=MIN(7,height*1.2);
        UIBezierPath *bow=[UIBezierPath bezierPath];
        [bow moveToPoint:CGPointMake(mid,center)]; [bow addLineToPoint:CGPointMake(mid-span,0.4)];
        [bow addLineToPoint:CGPointMake(mid-span,height-0.4)]; [bow closePath];
        [bow moveToPoint:CGPointMake(mid,center)]; [bow addLineToPoint:CGPointMake(mid+span,0.4)];
        [bow addLineToPoint:CGPointMake(mid+span,height-0.4)]; [bow closePath];
        [LEMChristmasRed() setFill]; [bow fill];
        [[UIColor colorWithRed:0.97 green:0.60 blue:0.33 alpha:1] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(mid-height*0.16,center-height*0.16,height*0.32,height*0.32)] fill];
    }];
    if (image) [cache setObject:image forKey:key];
    return image;
}
static BOOL LEMChristmasDividerCandidate(UIView *v, UIWindow *window, CGRect r, BOOL confirmedPage) {
    if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIImageView.class] ||
        [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIScrollView.class] || LEMIsNativeRichText(v)) return NO;
    if (r.size.width<window.bounds.size.width*0.88 || r.size.height<0.5 || r.size.height>12 ||
        CGRectGetMinY(r)<window.safeAreaInsets.top+38 || CGRectGetMaxY(r)>window.bounds.size.height-window.safeAreaInsets.bottom) return NO;
    NSString *cn=NSStringFromClass(v.class).lowercaseString;
    NSString *ident=v.accessibilityIdentifier.lowercaseString ?: @"";
    BOOL named=[cn containsString:@"linecomponent"] || [cn containsString:@"separator"] ||
        [cn containsString:@"divider"] || [ident containsString:@"separator"] || [ident containsString:@"divider"];
    BOOL exactLine=[cn isEqualToString:@"fblinecomponentinternalview"] && r.size.width>=window.bounds.size.width*0.97 && r.size.height>=1.5 && r.size.height<=3.0;
    BOOL context=confirmedPage;
    for (UIView *p=v.superview;p && p!=window;p=p.superview) {
        NSString *name=NSStringFromClass(p.class).lowercaseString;
        if ([name containsString:@"comment"] || [name containsString:@"progress"] || (!exactLine && [name containsString:@"player"]) ||
            [name containsString:@"navigationbar"] || [name containsString:@"tabbar"]) return NO;
        if ([name containsString:@"newsfeed"] || [name containsString:@"feedstory"] || [name containsString:@"feedunit"] ||
            [name containsString:@"profile"] || [name containsString:@"timeline"]) context=YES;
    }
    // Runtime log confirms the full-width 2pt FBLineComponentInternalView.
    if (exactLine) return YES;
    if (!context) return NO;
    if (named) return YES;
    if (r.size.height<2 || v.subviews.count || v.layer.contents) return NO;
    UIColor *color=[v.backgroundColor resolvedColorWithTraitCollection:v.traitCollection];
    if (!color && v.layer.backgroundColor) color=[UIColor colorWithCGColor:v.layer.backgroundColor];
    CGFloat red=0,g=0,b=0,a=0;
    if (![color getRed:&red green:&g blue:&b alpha:&a] || a<0.12) return NO;
    // Old Noel green bands and the current dark theme's muted horizontal bands.
    return (g>red+0.035 && g>b+0.025 && g<0.45) ||
        (MAX(red,MAX(g,b))<0.36 && fabs(red-g)<0.21 && fabs(g-b)<0.16);
}
static void LEMChristmasClearDividers(void) {
    for (UIView *v in gLEMChristmasDividers.keyEnumerator.allObjects)
        [[gLEMChristmasDividers objectForKey:v] removeFromSuperlayer];
    [gLEMChristmasDividers removeAllObjects];
}
static void LEMChristmasApplyDividers(NSArray<UIView *> *nodes, UIWindow *window, BOOL confirmedPage) {
    if (!FBPEnabled(FBPKeyOLEDDividers) || !FBPEnabled(@"lemChristmasLights")) {LEMChristmasClearDividers(); return;}
    if (!gLEMChristmasDividers) gLEMChristmasDividers=[NSMapTable weakToStrongObjectsMapTable];
    NSHashTable<UIView *> *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<NSValue *> *rects=[NSMutableArray array];
    NSMutableArray<UIView *> *ordered=[NSMutableArray array];
    for (UIView *v in nodes) if ([NSStringFromClass(v.class) isEqualToString:@"FBLineComponentInternalView"]) [ordered addObject:v];
    for (UIView *v in nodes) if (![NSStringFromClass(v.class) isEqualToString:@"FBLineComponentInternalView"]) [ordered addObject:v];
    for (UIView *v in ordered) {
        if (v.window!=window || v.hidden || v.alpha<0.05) continue;
        CGRect r=[v convertRect:v.bounds toView:window];
        if (!LEMChristmasDividerCandidate(v,window,r,confirmedPage)) continue;
        BOOL duplicate=NO;
        for (NSValue *value in rects) if (fabs(CGRectGetMidY(value.CGRectValue)-CGRectGetMidY(r))<3) {duplicate=YES;break;}
        if (duplicate) continue;
        [seen addObject:v]; [rects addObject:[NSValue valueWithCGRect:r]];
        CALayer *decor=[gLEMChristmasDividers objectForKey:v];
        if (!decor || decor.superlayer!=v.layer || !CGRectEqualToRect(decor.frame,v.bounds)) {
            [decor removeFromSuperlayer]; decor=[CALayer layer]; decor.frame=v.bounds;
            UIImage *image=LEMChristmasDividerArt(v.bounds.size.width,v.bounds.size.height);
            decor.contents=(__bridge id)image.CGImage; decor.contentsScale=image.scale;
            decor.contentsGravity=kCAGravityResize; decor.zPosition=20;
            [v.layer addSublayer:decor]; [gLEMChristmasDividers setObject:decor forKey:v];
        }
        if (rects.count>=12) break;
    }
    static CFAbsoluteTime lastLog=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (now-lastLog>12) {
        lastLog=now;
        NSMutableArray *candidates=[NSMutableArray array];
        for (UIView *v in nodes) {
            CGRect r=[v convertRect:v.bounds toView:window];
            if (r.size.width<window.bounds.size.width*0.88 || r.size.height<0.5 || r.size.height>12 || candidates.count>=12) continue;
            [candidates addObject:[NSString stringWithFormat:@"%@ %.1fx%.1f",NSStringFromClass(v.class),r.size.width,r.size.height]];
        }
        FBPTraceLine(@"[LEM Noel] divider hits=%lu candidates=%@",(unsigned long)rects.count,[candidates componentsJoinedByString:@"; "]);
    }
    for (UIView *v in gLEMChristmasDividers.keyEnumerator.allObjects) if (![seen containsObject:v]) {
        [[gLEMChristmasDividers objectForKey:v] removeFromSuperlayer];
        [gLEMChristmasDividers removeObjectForKey:v];
    }
}
// Anchor the sleigh to the actual moving navigation bar, not the UIWindow.
static void LEMLayoutChristmasSleigh(UIView *logo) {
    UIWindow *window=logo.window;
    if (!LEMChristmasTheme() || !LEMBrandGeometry(logo,window) || window.rootViewController.presentedViewController) {
        [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil; return;
    }
    UIView *host=nil;
    CGFloat width=window.bounds.size.width;
    for (UIView *p=logo.superview;p && p!=window;p=p.superview) {
        CGRect r=[p convertRect:p.bounds toView:window];
        if (r.size.width>=width*0.85 && r.size.height>=28 && r.size.height<=150) {
            NSString *name=NSStringFromClass(p.class).lowercaseString;
            if ([name containsString:@"navigationbar"] || [name containsString:@"navheader"]) {host=p;break;}
            if (!host) host=p;
        }
    }
    if (!host || LEMHeaderHasOtherTitle(host,window)) { [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil; return; }
    CGRect logoRect=[logo convertRect:logo.bounds toView:host];
    CGFloat left=CGRectGetMaxX(logoRect)+5;
    CGFloat right=CGRectGetMinX(host.bounds)+host.bounds.size.width*0.77;
    CGFloat available=right-left;
    if (available<40) { [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil; return; }
    CGFloat w=MIN(105,available),h=w*0.44;
    CGRect frame=CGRectMake(left+(available-w)/2,CGRectGetMidY(logoRect)-h/2,w,h);
    if (!gLEMChristmasMoon || gLEMChristmasMoon.superview!=host) {
        [gLEMChristmasMoon removeFromSuperview];
        UIImageView *sleigh=[[UIImageView alloc] initWithImage:LEMChristmasSleighArt()];
        sleigh.userInteractionEnabled=NO; sleigh.accessibilityElementsHidden=YES;
        sleigh.accessibilityIdentifier=@"lem-christmas-sleigh"; sleigh.contentMode=UIViewContentModeScaleAspectFit;
        sleigh.layer.shadowColor=LEMChristmasGold().CGColor; sleigh.layer.shadowRadius=3;
        sleigh.layer.shadowOpacity=0.65; sleigh.layer.shadowOffset=CGSizeMake(0,1);
        [host addSubview:sleigh]; gLEMChristmasMoon=sleigh;
        FBPTraceLine(@"[LEM Noel] sleigh anchor=%@",NSStringFromClass(host.class));
    }
    if (!CGRectEqualToRect(gLEMChristmasMoon.frame,frame)) gLEMChristmasMoon.frame=frame;
}
static NSMapTable<UIView *, CALayer *> *gLEMPremiumCaps;
static void LEMPremiumClearCaps(NSHashTable<UIView *> *seen) {
    for (UIView *v in gLEMPremiumCaps.keyEnumerator.allObjects) {
        if ([seen containsObject:v]) continue;
        [[gLEMPremiumCaps objectForKey:v] removeFromSuperlayer];
        [gLEMPremiumCaps removeObjectForKey:v];
    }
}
static void LEMPremiumDecorateCaps(NSArray<UIView *> *nodes, UIWindow *window, BOOL feed, BOOL profile) {
    if (!feed && !profile) { LEMPremiumClearCaps(nil); return; }
    if (!gLEMPremiumCaps) gLEMPremiumCaps=[NSMapTable weakToStrongObjectsMapTable];
    NSHashTable<UIView *> *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<NSValue *> *rects=[NSMutableArray array];
    CGFloat top=window.safeAreaInsets.top, width=window.bounds.size.width;
    for (UIView *v in nodes) {
        if (v.window!=window || v.hidden || v.alpha<0.05 || [v.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
        CGRect r=[v convertRect:v.bounds toView:window];
        NSString *cn=NSStringFromClass(v.class).lowercaseString;
        BOOL small=r.size.width>=24 && r.size.width<=58 && r.size.height>=24 && r.size.height<=64;
        if (!small || CGRectGetMinY(r)<top-4 || CGRectGetMaxY(r)>top+78) continue;
        if (CGRectGetMidX(r)>width*0.18 && CGRectGetMidX(r)<width*0.72) continue;
        NSString *label=LEMNormalizedName(v.accessibilityLabel);
        BOOL known=[@[@"menu",@"trình đơn",@"messenger",@"tin nhắn",@"tạo",@"create",@"chỉnh sửa",@"edit",@"tùy chọn",@"options",@"more",@"thêm"] containsObject:label];
        BOOL control=[v isKindOfClass:UIControl.class] || [cn containsString:@"touchstate"] || [cn containsString:@"button"];
        if (!control && !known) continue;
        BOOL inNav=NO;
        for (UIView *p=v.superview;p && p!=window;p=p.superview) {
            NSString *name=NSStringFromClass(p.class).lowercaseString;
            if ([name containsString:@"navigationbar"] || [name containsString:@"navheader"]) {inNav=YES; break;}
        }
        if (!inNav && !known) continue;
        BOOL duplicate=NO;
        for (NSValue *value in rects) if (fabs(CGRectGetMidX(value.CGRectValue)-CGRectGetMidX(r))<15) {duplicate=YES;break;}
        if (duplicate) continue;
        [seen addObject:v]; [rects addObject:[NSValue valueWithCGRect:r]];
        CGRect capFrame=CGRectMake(v.bounds.origin.x+v.bounds.size.width*0.20,v.bounds.origin.y+MAX(2,v.bounds.size.height*0.14),v.bounds.size.width*0.60,MIN(7,v.bounds.size.height*0.18));
        CALayer *cap=[gLEMPremiumCaps objectForKey:v];
        if (!cap || cap.superlayer!=v.layer) {
            [cap removeFromSuperlayer]; cap=[CALayer layer]; cap.zPosition=15;
            [v.layer addSublayer:cap]; [gLEMPremiumCaps setObject:cap forKey:v];
        }
        if (!CGRectEqualToRect(cap.frame,capFrame)) LEMPremiumSnowLayer(cap,capFrame);
        if (rects.count>=4) break;
    }
    LEMPremiumClearCaps(seen);
}
static void LEMChristmasClearFrames(void) {
    LEMPremiumClearCaps(nil);
    LEMChristmasClearDividers();
    for (UIView *v in gLEMChristmasFrames.keyEnumerator.allObjects)
        [[gLEMChristmasFrames objectForKey:v] removeFromSuperlayer];
    [gLEMChristmasFrames removeAllObjects];
    [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil;
    [gLEMChristmasCoverArt removeFromSuperlayer]; gLEMChristmasCoverArt=nil; gLEMChristmasEmptyCover=nil; gLEMCleanCoverGradient=nil;
    gLEMChristmasProfileVisible=NO; gLEMChristmasLastAvatar=nil; gLEMChristmasProfileSeenAt=0;
}
static void LEMChristmasFrame(UIView *v, BOOL avatar) {
    CALayer *old=[gLEMChristmasFrames objectForKey:v];
    CGRect bounds=v.bounds;
    if (old && old.superlayer==v.layer && CGRectEqualToRect(old.frame,bounds) && [objc_getAssociatedObject(old,&kLEMChristmasAvatarFlag) boolValue]==avatar) return;
    [old removeFromSuperlayer];
    CALayer *dec=[CALayer layer]; dec.frame=bounds; dec.zPosition=10;
    objc_setAssociatedObject(dec,&kLEMChristmasAvatarFlag,@(avatar),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat w=CGRectGetWidth(bounds),h=CGRectGetHeight(bounds);
    CAShapeLayer *ring=[CAShapeLayer layer]; ring.frame=dec.bounds;
    CGFloat radius=avatar?MIN(w,h)/2:MAX(8,MIN(15,v.layer.cornerRadius));
    UIBezierPath *outline=avatar?[UIBezierPath bezierPathWithOvalInRect:CGRectInset(dec.bounds,1.5,1.5)]:
        [UIBezierPath bezierPathWithRoundedRect:CGRectInset(dec.bounds,1.2,1.2) cornerRadius:radius];
    ring.path=outline.CGPath; ring.fillColor=UIColor.clearColor.CGColor;
    ring.strokeColor=LEMChristmasGold().CGColor; ring.lineWidth=avatar?2.4:1.6;
    ring.shadowColor=LEMChristmasGold().CGColor; ring.shadowOpacity=0.85; ring.shadowRadius=5; ring.shadowOffset=CGSizeZero;
    [dec addSublayer:ring];
    if (avatar) {
        CALayer *hat=[CALayer layer]; hat.contents=(__bridge id)LEMChristmasHat().CGImage;
        CGFloat size=MIN(47,w*0.39); hat.frame=CGRectMake(w*0.035,h*0.17,size,size*0.75);
        hat.contentsGravity=kCAGravityResizeAspect; [dec addSublayer:hat];
    } else {
        CALayer *snow=[CALayer layer];
        LEMPremiumSnowLayer(snow,CGRectMake(1,0,w-2,MIN(14,MAX(7,w*0.11))));
        [dec addSublayer:snow];
    }
    [v.layer addSublayer:dec];
    [gLEMChristmasFrames setObject:dec forKey:v];
}
static BOOL LEMChristmasStoryAncestor(UIView *v) {
    for (UIView *p=v;p && p!=v.window;p=p.superview) {
        NSString *name=NSStringFromClass(p.class).lowercaseString;
        NSString *ident=p.accessibilityIdentifier.lowercaseString ?: @"";
        if ([name containsString:@"story"] || [name containsString:@"snacks"] ||
            [ident containsString:@"story"] || [ident containsString:@"snacks"]) return YES;
    }
    return NO;
}
static void LEMChristmasDeluxeScan(UIWindow *window) {
    if (!window || !LEMChristmasTheme() || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        window.rootViewController.presentedViewController) { LEMChristmasClearFrames(); return; }
    if (!gLEMChristmasFrames) gLEMChristmasFrames=[NSMapTable weakToStrongObjectsMapTable];
    CGFloat width=CGRectGetWidth(window.bounds),height=CGRectGetHeight(window.bounds);
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithArray:window.subviews];
    NSMutableArray<UIView *> *stories=[NSMutableArray array];
    NSMutableArray<UIView *> *avatars=[NSMutableArray array];
    NSMutableArray<UIView *> *visibleNodes=[NSMutableArray array];
    BOOL profileMarker=NO,profileOwnMarker=NO;
    UIView *emptyCover=nil;
    CALayer *coverGradient=nil;
    for (NSUInteger i=0;i<queue.count && i<1800;i++) {
        UIView *v=queue[i];
        if (v.hidden || v.alpha<0.05 || v==gLEMPetalOverlay || v==gLEMChristmasMoon ||
            [v.accessibilityIdentifier hasPrefix:@"lem-"]) continue;
        NSString *cn=NSStringFromClass(v.class);
        if ([cn hasPrefix:@"FBPLEM"] || [cn hasPrefix:@"FBPSettings"]) continue;
        CGRect r=[v convertRect:v.bounds toView:window];
        if (CGRectIsEmpty(r) || !CGRectIntersectsRect(window.bounds,r)) continue;
        [queue addObjectsFromArray:v.subviews];
        [visibleNodes addObject:v];
        NSMutableArray *labels=[NSMutableArray array];
        if (v.accessibilityLabel.length) [labels addObject:v.accessibilityLabel];
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:((UILabel *)v).text];
        NSArray *elements=v.accessibilityElements;
        if ([elements isKindOfClass:NSArray.class]) for (NSUInteger j=0;j<MIN(elements.count,(NSUInteger)40);j++) {
            id e=elements[j]; if ([e respondsToSelector:@selector(accessibilityLabel)] && [e accessibilityLabel]) [labels addObject:[e accessibilityLabel]];
        }
        for (id value in labels) {
            NSString *label=LEMNormalizedName(value);
            if ([label containsString:@"người theo dõi"] || [label containsString:@"followers"] ||
                [label isEqualToString:@"thông tin cá nhân"] || [label isEqualToString:@"personal details"]) profileMarker=YES;
            if ([label isEqualToString:@"bảng điều khiển"] || [label isEqualToString:@"professional dashboard"] ||
                [label isEqualToString:@"đang nghĩ về..."] || [label isEqualToString:@"thinking about..."]) profileOwnMarker=YES;
        }
        if ([v isKindOfClass:UIImageView.class] && !((UIImageView *)v).image &&
            r.size.width>=width*0.88 && r.size.height>=height*0.15 && r.size.height<=height*0.38 &&
            CGRectGetMinY(r)<window.safeAreaInsets.top+35) {
            for (UIView *p=v;p && p!=window;p=p.superview) {
                NSString *n=NSStringFromClass(p.class).lowercaseString;
                NSString *ident=p.accessibilityIdentifier.lowercaseString ?: @"";
                if ([n containsString:@"coverphoto"] || [n containsString:@"profilecover"] ||
                    [ident containsString:@"cover_photo"] || [ident containsString:@"coverphoto"]) {emptyCover=v;break;}
            }
        }
        if (r.size.width>=width*0.20 && r.size.width<=width*0.42 &&
            r.size.height>=r.size.width*1.4 && r.size.height<=height*0.43 &&
            v.layer.cornerRadius>=5 && LEMChristmasStoryAncestor(v)) {
            [stories addObject:v];
        }
        if (r.size.width>=width*0.27 && r.size.width<=width*0.53 &&
            fabs(r.size.width-r.size.height)<12 &&
            fabs(CGRectGetMidX(r)-width/2)<width*0.13 && CGRectGetMinY(r)>window.safeAreaInsets.top &&
            CGRectGetMaxY(r)<height*0.54 &&
            ([v isKindOfClass:UIImageView.class] || [cn.lowercaseString containsString:@"image"] ||
             [cn.lowercaseString containsString:@"avatar"] || [cn.lowercaseString containsString:@"profilepicture"] ||
             v.layer.cornerRadius>=r.size.width*0.38 || v.layer.mask)) [avatars addObject:v];
    }
    BOOL confirmed=gLEMConfirmedProfileWindow==window && !CGRectIsNull(gLEMConfirmedProfileNameRect) &&
        !LEMBrandGeometry(gLEMBrandView,window);
    BOOL feedVisible=LEMBrandGeometry(gLEMBrandView,window);
    BOOL profileDetected=confirmed || (profileMarker && profileOwnMarker && avatars.count>0);
    CFAbsoluteTime scanNow=CFAbsoluteTimeGetCurrent();
    if (profileDetected && !feedVisible) gLEMChristmasProfileSeenAt=scanNow;
    BOOL avatarStillHere=gLEMChristmasLastAvatar.window==window && [avatars containsObject:gLEMChristmasLastAvatar];
    gLEMChristmasProfileVisible=!feedVisible && (profileDetected || (avatarStillHere && scanNow-gLEMChristmasProfileSeenAt<2.0));
    LEMChristmasApplyDividers(visibleNodes,window,gLEMChristmasProfileVisible || feedVisible);
    LEMPremiumDecorateCaps(visibleNodes,window,feedVisible,gLEMChristmasProfileVisible);
    // Facebook 589 sometimes uses a gradient layer rather than an empty image
    // for its default cover. Decorate only a named cover placeholder without media.
    if (gLEMChristmasProfileVisible && !emptyCover) {
        for (UIView *candidate in queue) {
            if (!candidate.window || candidate.window!=window || candidate.hidden) continue;
            NSString *name=NSStringFromClass(candidate.class).lowercaseString;
            NSString *ident=candidate.accessibilityIdentifier.lowercaseString ?: @"";
            BOOL bloks=[name isEqualToString:@"bkbloksflexboxview"];
            if (!bloks && ![name containsString:@"coverphoto"] && ![name containsString:@"profilecover"] &&
                ![ident containsString:@"cover_photo"] && ![ident containsString:@"coverphoto"]) continue;
            CGRect r=[candidate convertRect:candidate.bounds toView:window];
            if (r.size.width<width*0.88 || r.size.height<height*0.15 || r.size.height>height*0.38 ||
                CGRectGetMinY(r)>window.safeAreaInsets.top+35) continue;
            if (bloks && (!confirmed || r.size.width<width*0.97 || fabs(r.size.height/width-287.0/430.0)>0.035)) continue;
            NSMutableArray<CALayer *> *layers=[NSMutableArray arrayWithObject:candidate.layer];
            CALayer *placeholder=nil; BOOL media=NO;
            for (NSUInteger j=0;j<layers.count && j<180;j++) {
                CALayer *layer=layers[j];
                if (layer==gLEMChristmasCoverArt) continue;
                if (layer.contents && layer.bounds.size.width>=r.size.width*0.70 && layer.bounds.size.height>=r.size.height*0.70) {media=YES;break;}
                if ([layer isKindOfClass:CAGradientLayer.class] && layer.bounds.size.width>=r.size.width*0.85 && layer.bounds.size.height>=r.size.height*0.85) {
                    BOOL neutral=YES; NSArray *colors=((CAGradientLayer *)layer).colors;
                    if (colors.count<2) neutral=NO;
                    for (id c in colors) {
                        CGFloat rr=0,gg=0,bb=0,aa=0;
                        if (![[UIColor colorWithCGColor:(__bridge CGColorRef)c] getRed:&rr green:&gg blue:&bb alpha:&aa] || MAX(rr,MAX(gg,bb))-MIN(rr,MIN(gg,bb))>0.09) {neutral=NO;break;}
                    }
                    if (neutral) placeholder=layer;
                }
                [layers addObjectsFromArray:layer.sublayers ?: @[]];
            }
            // Prefer a directly hosted gradient so decorations stay below controls.
            if (!media && placeholder && placeholder.superlayer) {emptyCover=candidate;coverGradient=placeholder;break;}
        }
    }
    if (!gLEMChristmasProfileVisible) emptyCover=nil;
    static CFAbsoluteTime lastProfileLog=0;
    CFAbsoluteTime profileNow=CFAbsoluteTimeGetCurrent();
    if (gLEMChristmasProfileVisible && profileNow-lastProfileLog>12) {
        lastProfileLog=profileNow;
        NSMutableArray *candidates=[NSMutableArray array];
        for (UIView *v in visibleNodes) {
            CGRect r=[v convertRect:v.bounds toView:window];
            if (r.size.width<width*0.85 || r.size.height<height*0.15 || r.size.height>height*0.4 || CGRectGetMinY(r)>window.safeAreaInsets.top+35 || candidates.count>=10) continue;
            [candidates addObject:[NSString stringWithFormat:@"%@ %.0fx%.0f",NSStringFromClass(v.class),r.size.width,r.size.height]];
        }
        FBPTraceLine(@"[LEM Noel] profile cover=%@ avatars=%lu candidates=%@",emptyCover?NSStringFromClass(emptyCover.class):@"none",(unsigned long)avatars.count,[candidates componentsJoinedByString:@"; "]);
    }
    CGRect coverFrame=coverGradient?coverGradient.frame:emptyCover.bounds;
    CALayer *coverHost=coverGradient?coverGradient.superlayer:emptyCover.layer;
    if (gLEMChristmasEmptyCover!=emptyCover || gLEMCleanCoverGradient!=coverGradient ||
        (emptyCover && (gLEMChristmasCoverArt.superlayer!=coverHost || !CGRectEqualToRect(gLEMChristmasCoverArt.frame,coverFrame)))) {
        [gLEMChristmasCoverArt removeFromSuperlayer]; gLEMChristmasCoverArt=nil;
        gLEMChristmasEmptyCover=emptyCover; gLEMCleanCoverGradient=coverGradient;
        if (emptyCover && coverHost) {
            CAGradientLayer *sky=[CAGradientLayer layer]; sky.frame=coverFrame;
            sky.colors=@[(__bridge id)LEMThemeColor(@"#210C0F",0x210C0F).CGColor,
                (__bridge id)LEMThemeColor(@"#48212F",0x48212F).CGColor,
                (__bridge id)LEMThemeColor(@"#38161B",0x38161B).CGColor];
            sky.locations=@[@0,@0.60,@1];
            if (coverGradient) [coverHost insertSublayer:sky above:coverGradient];
            else [coverHost insertSublayer:sky atIndex:0];
            gLEMChristmasCoverArt=sky;
        }
    }
    NSHashTable<UIView *> *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<NSValue *> *rects=[NSMutableArray array];
    if (!gLEMChristmasProfileVisible && LEMBrandGeometry(gLEMBrandView,window)) {
        for (UIView *v in stories) {
            CGRect r=[v convertRect:v.bounds toView:window]; BOOL overlap=NO;
            for (NSValue *value in rects) {
                CGRect inter=CGRectIntersection(value.CGRectValue,r);
                if (!CGRectIsNull(inter) && inter.size.width*inter.size.height>r.size.width*r.size.height*0.65) { overlap=YES; break; }
            }
            if (overlap) continue;
            LEMChristmasFrame(v,NO); [seen addObject:v]; [rects addObject:[NSValue valueWithCGRect:r]];
            if (rects.count>=5) break;
        }
    }
    if (gLEMChristmasProfileVisible) {
        UIView *best=nil; CGFloat largest=0;
        for (UIView *v in avatars) {
            CGRect r=[v convertRect:v.bounds toView:window];
            if (confirmed && (CGRectGetMaxY(r)>CGRectGetMinY(gLEMConfirmedProfileNameRect)+12 || CGRectGetMinY(gLEMConfirmedProfileNameRect)-CGRectGetMaxY(r)>100)) continue;
            CGFloat area=v.bounds.size.width*v.bounds.size.height;
            if (area>largest) {largest=area;best=v;}
        }
        if (!best && avatarStillHere) best=gLEMChristmasLastAvatar;
        if (best) {LEMChristmasFrame(best,YES); [seen addObject:best]; gLEMChristmasLastAvatar=best;}
    }
    for (UIView *v in gLEMChristmasFrames.keyEnumerator.allObjects) if (![seen containsObject:v]) {
        [[gLEMChristmasFrames objectForKey:v] removeFromSuperlayer]; [gLEMChristmasFrames removeObjectForKey:v];
    }
    if (!gLEMChristmasProfileVisible && feedVisible) LEMLayoutChristmasSleigh(gLEMBrandView);
    else { [gLEMChristmasMoon removeFromSuperview]; gLEMChristmasMoon=nil; }
}

static void LEMRefreshSakuraEffects(UIWindow *window) {
    BOOL enabled=window && FBPEnabled(@"lemStudioSakura") &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (!enabled || !FBPEnabled(@"lemSakuraAccent") || window!=gLEMSakuraWindow) {
        LEMNoelRestoreLayers(nil);
        for (UIView *v in gLEMChristmasTextPaint.keyEnumerator.allObjects) LEMChristmasRestoreText(v);
        for (UIView *v in gLEMSakuraPaint.keyEnumerator.allObjects)
            LEMAccentRestore(v,[gLEMSakuraPaint objectForKey:v]);
    }
    gLEMSakuraWindow=window;
    static CFAbsoluteTime lastScan=0, lastDeluxe=0;
    CFAbsoluteTime now=CFAbsoluteTimeGetCurrent();
    if (!enabled || !LEMChristmasTheme()) LEMChristmasClearFrames();
    else if (now-lastDeluxe>=0.7) {lastDeluxe=now; LEMChristmasDeluxeScan(window);}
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
            petals=LEMBrandGeometry(logo,window) || (LEMChristmasTheme() && gLEMChristmasProfileVisible);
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
    UIView *bar=(UIView *)self;
    if (gLEMBrandView && [gLEMBrandView isDescendantOfView:bar] && LEMHeaderHasOtherTitle(bar,bar.window)) {
        gLEMBrandBlockedByTitle=YES;
        LEMRestoreWordmark();
    }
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
    UIView *logo=gLEMBrandView;
    if (logo && [logo isDescendantOfView:self]) {
        if (LEMHeaderHasOtherTitle(self,self.window)) {gLEMBrandBlockedByTitle=YES; LEMRestoreWordmark();}
        else LEMLayoutChristmasSleigh(logo);
    }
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
    Class richText=NSClassFromString(@"FBRichTextView");
    if (richText && class_getInstanceMethod(richText,NSSelectorFromString(@"setAttributedString:"))) {
        FBP_ONCE(gLEMNameLineLifecycle) { %init(LEMNameLineLifecycle); }
    }
    LEMStartProfileDecoration();
    FBP_ONCE(gLEMCommentGlass) { %init(LEMCommentGlass); }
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
