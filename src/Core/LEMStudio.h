#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "FBPPrefs.h"
#import "LEMCustomBadge.h"

// One palette for the settings panel, OLED surface hooks and glass chrome.
static inline NSString *LEMThemeHex(NSString *value) {
    NSString *raw=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([raw hasPrefix:@"#"]) raw=[raw substringFromIndex:1];
    if (raw.length!=6 || [raw rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet]].location!=NSNotFound) return nil;
    return [@"#" stringByAppendingString:raw.uppercaseString];
}
static inline UIColor *LEMThemeColor(NSString *hex, unsigned int fallback) {
    NSString *valid=LEMThemeHex(hex);
    unsigned int rgb=fallback;
    if (valid) [[NSScanner scannerWithString:[valid substringFromIndex:1]] scanHexInt:&rgb];
    return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static inline BOOL LEMThemeDarkHex(NSString *hex) {
    if (!LEMThemeHex(hex)) return NO;
    CGFloat r=0,g=0,b=0,a=0;
    [LEMThemeColor(hex,0) getRed:&r green:&g blue:&b alpha:&a];
    return MAX(r,MAX(g,b))<=0.38;
}
static inline UIColor *LEMStudioColor(void) {
    return LEMThemeColor([FBPPrefs.shared stringForKey:@"lemStudioColor"],0xFF79B0);
}
static inline UIColor *LEMThemeSurface(NSInteger level) {
    NSString *base=[FBPPrefs.shared stringForKey:@"lemThemeBase"];
    NSString *card=[FBPPrefs.shared stringForKey:@"lemThemeCard"];
    UIColor *b=LEMThemeColor(LEMThemeDarkHex(base)?base:nil,0x160E18);
    UIColor *c=LEMThemeColor(LEMThemeDarkHex(card)?card:nil,0x251925);
    if (level<=0) return b;
    if (level==1) return c;
    CGFloat r=0,g=0,blue=0,a=0;
    [c getRed:&r green:&g blue:&blue alpha:&a];
    return [UIColor colorWithRed:MIN(0.42,r+0.055) green:MIN(0.42,g+0.032) blue:MIN(0.42,blue+0.039) alpha:1];
}
static inline BOOL LEMThemeEnabled(void) { return FBPEnabled(@"lemStudioSakura"); }
static inline BOOL LEMChristmasTheme(void) {
    return LEMThemeEnabled() && [[FBPPrefs.shared stringForKey:@"lemThemeName"] isEqualToString:@"Noel 🎄"];
}
static inline NSString *LEMThemeBrand(NSString *name) {
    if (!name.length || name.length>24) name=@"lembook";
    return LEMChristmasTheme() ? [name stringByAppendingString:@" 🎄"] : name;
}
static inline UIColor *LEMChristmasRed(void) { return LEMThemeColor(@"#D64D59",0xD64D59); }
static inline UIColor *LEMChristmasGold(void) { return LEMThemeColor(@"#F1D08A",0xF1D08A); }
static inline UIColor *LEMChristmasGreen(void) { return LEMThemeColor(@"#62C69A",0x62C69A); }
static inline BOOL LEMStudioThemeEnabled(void) {
    return FBPEnabled(@"lemStudioSakura") || FBPEnabled(@"lemStudioPink");
}
static inline BOOL LEMStudioMotionAllowed(void) {
    return !UIAccessibilityIsReduceMotionEnabled() &&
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
