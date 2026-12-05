// Local multicolor decorative emoji shared by settings and presentation hooks.
#pragma once
#import <UIKit/UIKit.h>
#import "FBPPrefs.h"

static inline NSArray<NSString *> *LEMDecorativeEmojiChoices(void) {
    return @[@"🐰",@"🐱",@"🐻",@"🐼",@"🦊",@"🦋",@"🌸",@"🌙",@"👑",@"💎",@"🪐",@"🍀",@"🔥",@"❤️",@"🪽",@"❄️",
             @"🐶",@"🐹",@"🐨",@"🐯",@"🦁",@"🐸",@"🐥",@"🐧",@"🦄",@"🐝",@"🌷",@"🌻",@"🌹",@"🌈",@"☀️",@"⭐",
             @"✨",@"💜",@"💙",@"🩷",@"🎀",@"🎧",@"🎮",@"🍓",@"🍒",@"🍑",@"🍉",@"☕",@"🍵",@"🎵",@"🎶",@"🫧",
             @"😂",@"🤣",@"😀",@"😃",@"😄",@"😁",@"😆",@"😅",@"😊",@"☺️",@"🙂",@"🙃",@"😉",@"😍",@"🥰",@"😘",@"😋",@"😛",@"😜",@"🤪",@"😝",@"🤭",@"🤫",@"🤔",@"🫡",@"😎",@"🤓",@"🥳",@"😇",@"😏",@"😌",@"🥺",@"🥹",@"😭",@"😢",@"😔",@"😴",@"😮",@"😱",@"😤",@"😡",@"🤯",@"🫠",@"🫣",@"🙈",@"🙉",@"🙊",@"💀",@"👻",@"👽",@"🤖",@"😺",@"😸",@"😹",@"😻",@"😼",@"😽",@"🙀",@"😿",@"😾",@"🐇",@"🐈",@"🐕",@"🐾",@"🐺",@"🐿️",@"🦔",@"🦝",@"🐬",@"🐳",@"🐋",@"🐙",@"🦀",@"🐠",@"🦜",@"🦉",@"🦢",@"🐢",@"🐣",@"🐤",@"🦩",@"🌺",@"🪷",@"💐",@"🌿",@"🍃",@"🍂",@"🍁",@"🌵",@"🌴",@"🌲",@"🌳",@"🌱",@"🌊",@"🌞",@"🌛",@"🌜",@"🌝",@"🌚",@"☁️",@"⛄",@"☃️",@"☔",@"💫",@"🌟",@"💖",@"💕",@"💞",@"💓",@"💗",@"💘",@"💝",@"🧡",@"💛",@"💚",@"🤍",@"🖤",@"🤎",@"🩵",@"🩶",@"💟",@"🧸",@"🎈",@"🎉",@"🎊",@"🎁",@"🎂",@"🍰",@"🧁",@"🍦",@"🍭",@"🍬",@"🍩",@"🍪",@"🍫",@"🍇",@"🍉",@"🍍",@"🥭",@"🍎",@"🍏",@"🍊",@"🍋",@"🍌",@"🥝",@"🫐",@"🥑",@"🍄",@"🧋",@"🥤",@"🎸",@"🎹",@"🎻",@"🎼",@"🎨",@"🖌️",@"📷",@"🎬",@"🎥",@"🛸",@"🚀",@"🌌",@"🪄"];
}
static inline NSString *LEMSelectedDecorativeEmoji(void) {
    NSString *value = [FBPPrefs.shared stringForKey:@"lemBadgeEmoji"];
    return value.length && [LEMDecorativeEmojiChoices() containsObject:value] ? value : @"";
}
static inline UIImage *LEMRenderEmoji(NSString *value) {
    if (!value.length) return nil;
    NSDictionary *attrs = @{NSFontAttributeName:[UIFont systemFontOfSize:48]};
    CGSize measured = [value sizeWithAttributes:attrs];
    if (measured.width <= 0 || measured.height <= 0) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64,64) format:format];
    UIImage *image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        CGFloat factor = MIN(1.0, MIN(60.0/measured.width, 60.0/measured.height));
        CGContextRef cg = context.CGContext;
        CGContextTranslateCTM(cg,(64-measured.width*factor)/2.0,(64-measured.height*factor)/2.0);
        CGContextScaleCTM(cg,factor,factor);
        [value drawAtPoint:CGPointZero withAttributes:attrs];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
static inline UIImage *LEMDecorativeEmojiImage(void) {
    NSString *value = LEMSelectedDecorativeEmoji();
    if (!value.length) return nil;
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 48; });
    UIImage *image = [cache objectForKey:value];
    if (!image) { image = LEMRenderEmoji(value); if (image) [cache setObject:image forKey:value]; }
    return image;
}
