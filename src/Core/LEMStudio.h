#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "FBPPrefs.h"
#import "LEMCustomBadge.h"

static inline UIColor *LEMStudioColor(void) {
    NSString *hex = [FBPPrefs.shared stringForKey:@"lemStudioColor"] ?: @"#FF79B0";
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    unsigned int rgb = 0xFF79B0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    unsigned int parsed = 0;
    if (hex.length == 6 && [scanner scanHexInt:&parsed] && scanner.isAtEnd) rgb = parsed;
    return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static inline BOOL LEMStudioThemeEnabled(void) {
    return FBPEnabled(@"lemStudioEnabled") && FBPEnabled(@"lemStudioPink");
}
static inline BOOL LEMStudioMotionAllowed(void) {
    return FBPEnabled(@"lemStudioEnabled") && !UIAccessibilityIsReduceMotionEnabled() &&
        !(FBPEnabled(@"lemSmartPerformance") && NSProcessInfo.processInfo.lowPowerModeEnabled) &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}
static inline UIImage *LEMStudioRotatingEmoji(void) {
    if (!LEMStudioMotionAllowed() || !FBPEnabled(@"lemStudioRotate")) return nil;
    NSString *raw = [FBPPrefs.shared stringForKey:@"lemStudioSequence"] ?: @"🐰 🌸 🦋 💖";
    NSMutableArray<NSString *> *values = [NSMutableArray array];
    NSArray *allowed = LEMDecorativeEmojiChoices();
    for (NSString *item in [raw componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if ([allowed containsObject:item]) [values addObject:item];
        if (values.count >= 12) break;
    }
    if (!values.count) return nil;
    NSUInteger slot = (NSUInteger)(NSDate.date.timeIntervalSince1970 / 6.0) % values.count;
    static NSCache<NSString *,UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 24; });
    NSString *value = values[slot];
    UIImage *image = [cache objectForKey:value];
    if (!image) { image = LEMRenderEmoji(value); if (image) [cache setObject:image forKey:value]; }
    return image;
}
static inline void LEMStudioAnimate(UIImageView *view) {
    if (!view) return;
    CALayer *layer = view.layer;
    NSString *key = @"lem.studio.motion";
    NSInteger mode = (NSInteger)[FBPPrefs.shared doubleForKey:@"lemStudioMotion"];
    CGFloat speed = MAX(0.5, MIN(2.0,[FBPPrefs.shared doubleForKey:@"lemStudioSpeed"]));
    NSString *signature = [NSString stringWithFormat:@"%ld/%.2f",(long)mode,speed];
    if (!LEMStudioMotionAllowed() || mode<1 || mode>5 || view.hidden || !view.window) {
        [layer removeAnimationForKey:key]; return;
    }
    CAAnimation *existing = [layer animationForKey:key];
    if ([[existing valueForKey:@"lemSignature"] isEqual:signature]) return;
    [layer removeAnimationForKey:key];
    CABasicAnimation *a = nil;
    switch (mode) {
        case 1:
            layer.shadowColor = LEMStudioColor().CGColor;
            layer.shadowRadius = 5;
            a = [CABasicAnimation animationWithKeyPath:@"shadowOpacity"];
            a.fromValue=@0.15; a.toValue=@0.85; break;
        case 2:
            a=[CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
            a.fromValue=@0; a.toValue=@(-3); break;
        case 3:
            a=[CABasicAnimation animationWithKeyPath:@"transform.scale"];
            a.fromValue=@1; a.toValue=@1.13; break;
        case 4:
            a=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            a.fromValue=@(-0.12); a.toValue=@0.12; break;
        case 5:
            a=[CABasicAnimation animationWithKeyPath:@"opacity"];
            a.fromValue=@1; a.toValue=@0.55; break;
    }
    a.duration = 1.1/speed;
    a.autoreverses=YES; a.repeatCount=HUGE_VALF;
    a.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [a setValue:signature forKey:@"lemSignature"];
    [layer addAnimation:a forKey:key];
}
