// LEM Liquid Glass standalone B6 — local cosmetic changes only.
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char kGlass,kOldBG,kOldEffect,kNewEffect,kRim,kGestures,kStamp;
static BOOL enabled=YES, nativeOK=NO, busy=NO, menuOpen=NO, pureGlass=YES;
static NSUInteger mask=255,serial=0,visited=0;
static NSInteger budget;
static NSHashTable<UIView *> *tracked;
static NSMutableArray<NSString *> *records,*unmatched;
static NSUInteger hits[9],paint[9],skips[9];
static NSString *lastReport;
static __weak UIView *wordmark;
static CGRect logoRect;
static __weak UIWindow *activeWindow;
static NSString *const masterKey=@"LEMGlassStandaloneB4Enabled";
static NSString *const maskKey=@"LEMGlassStandaloneB4Mask";
static NSString *const pureKey=@"LEMGlassStandalonePure";
static NSString *cat(NSInteger k){
 switch(k){case 1:return @"Tab Bar";case 2:return @"Header & tìm kiếm";case 3:return @"Bình luận";case 4:return @"Video & Reels";case 5:return @"Tin / Story";case 6:return @"Feed & đăng bài";case 7:return @"Menu & thông báo";case 8:return @"Trang cá nhân";default:return @"Không rõ";}
}
static BOOL has(NSString*s,NSString*t){return [s containsString:t];}
static BOOL any(NSString*s,NSArray<NSString*>*ts){for(NSString*t in ts)if(has(s,t))return YES;return NO;}
static NSString *cn(UIView*v){return NSStringFromClass(v.class).lowercaseString;}
static NSString *sig(UIView*v){return [NSString stringWithFormat:@"%@ %@",cn(v),v.accessibilityIdentifier.lowercaseString?:@""];}
static BOOL own(UIView*v){return v.superview && objc_getAssociatedObject(v.superview,&kGlass)==v;}
static BOOL visual(UIView*v){return [v isKindOfClass:UIVisualEffectView.class]&&!own(v);}
static BOOL on(NSInteger k){return enabled && k>0 && (mask & (1UL<<(k-1)));}
static BOOL context(UIView*v,NSArray<NSString*>*terms){for(UIView*p=v;p;p=p.superview){if(any(sig(p),terms))return YES;}return NO;}
static BOOL media(UIView*v){return [v isKindOfClass:UIImageView.class]||any(cn(v),@[@"videoimage",@"avplayer",@"imageview",@"textureview",@"mapview",@"webview"]);}
static BOOL eligible(UIView*v){return v.window&&!v.hidden&&v.alpha>0.03&&!own(v)&&!visual(v)&&![v isKindOfClass:UILabel.class]&&![v isKindOfClass:UITextView.class]&&![v isKindOfClass:UITextField.class]&&!media(v);}

// Only fixed UI action labels are examined; never log arbitrary labels, account names,
// message bodies, accessibility IDs or text content from the feed.
static NSInteger actionLabel(NSString *raw){
 if(!raw.length||raw.length>48)return 0;
 NSString*t=[[raw lowercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if([@[@"thích",@"bỏ thích",@"like",@"unlike",@"bình luận",@"comment",@"chia sẻ",@"share",@"gửi",@"send",@"viết bình luận",@"write a comment"] containsObject:t])return 6;
 if([@[@"tạo tin",@"create story",@"add to story",@"thêm vào tin",@"tin của bạn",@"your story"] containsObject:t])return 5;
 if([@[@"bảng điều khiển",@"bảng điều khiển chuyên nghiệp",@"professional dashboard",@"dashboard",@"tham gia",@"join",@"khám phá",@"discover",@"tạo",@"create",@"chỉnh sửa trang cá nhân",@"edit profile",@"tất cả",@"all",@"ảnh",@"photos",@"sự kiện",@"events",@"reels"] containsObject:t])return 8;
 if([@[@"xem trang cá nhân",@"view profile",@"lúc khác",@"not now",@"đánh dấu đã đọc",@"mark as read",@"xem tất cả",@"see all"] containsObject:t])return 7;
 if([@[@"phát",@"play",@"tạm dừng",@"pause",@"tắt tiếng",@"mute",@"bật tiếng",@"unmute"] containsObject:t])return 4;
 if([@[@"tìm kiếm",@"search",@"menu",@"messenger",@"quay lại",@"back"] containsObject:t])return 2;
 return 0;
}
static NSInteger controlLabel(UIView*v,int depth){
 NSInteger k=actionLabel(v.accessibilityLabel);if(k)return k;
 if([v isKindOfClass:UIButton.class]){k=actionLabel(((UIButton*)v).currentTitle);if(k)return k;}
 if([v isKindOfClass:UILabel.class])return actionLabel(((UILabel*)v).text);
 if(depth<=0)return 0;
 NSUInteger count=0;for(UIView*c in v.subviews){if(++count>12)break;if(c.hidden||own(c)||visual(c)||media(c))continue;k=controlLabel(c,depth-1);if(k)return k;}
 return 0;
}
static BOOL actionable(UIView*v){
 NSString*n=cn(v);
 return [v isKindOfClass:UIControl.class]||any(n,@[@"announcingcontrol",@"touchstatecomponentview",@"pressstatebackingview",@"actionview",@"button",@"touchstatepass"]);
}
static NSInteger pageContext(UIView*v){
 for(UIResponder*r=v;r;r=r.nextResponder){if(![r isKindOfClass:UIViewController.class])continue;
  NSString*n=NSStringFromClass(r.class).lowercaseString;
  if(any(n,@[@"comment",@"feedbackthread"]))return 3;
  if(any(n,@[@"story",@"stories",@"snacks"]))return 5;
  if(any(n,@[@"notification",@"bookmark",@"menu",@"settings"]))return 7;
  if(any(n,@[@"profile",@"timeline",@"group",@"friend",@"marketplace"]))return 8;
  if(any(n,@[@"reels",@"videohome",@"videoplayer"]))return 4;
 }
 return 0;
}
static void recordMiss(UIView*v){
 if(unmatched.count>=110)return;
 NSString*n=cn(v);CGSize z=v.bounds.size;
 if(z.width<30||z.height<24||z.height>220||z.width>900)return;
 if(!actionable(v)&&!any(n,@[@"collectionviewcell",@"componentview",@"richtext",@"input",@"composer",@"header",@"card",@"row",@"cell",@"toolbar"]))return;
 NSString*p=NSStringFromClass(v.superview.class)?:@"-";
 NSString*gp=NSStringFromClass(v.superview.superview.class)?:@"-";
 NSString*line=[NSString stringWithFormat:@"%@ | %.0fx%.0f | cha %@ | ông %@",NSStringFromClass(v.class),z.width,z.height,p,gp];
 if(![unmatched containsObject:line])[unmatched addObject:line];
}

static NSInteger classify(UIView*v){
 NSString*n=sig(v);CGSize z=v.bounds.size;
 CGFloat w=z.width,h=z.height;
 if(w<24||h<22||w>1100||h>1200)return 0;
 BOOL fb=any(n,@[@"fb",@"fds",@"componentkit",@"ck",@"ig"]);
 BOOL control=actionable(v);
 if(control&&w<=440&&h<=88){NSInteger k=controlLabel(v,2);if(k)return k;}
 NSInteger page=pageContext(v);
 if(w>140&&h<140&&([v isKindOfClass:UITabBar.class]||any(n,@[@"fbfloatingtabbar",@"fbnativetabbar",@"fbtabbarcontainerview"])))return 1;
 if(w>100&&h<100&&([v isKindOfClass:UISearchBar.class]||any(n,@[@"searchbar",@"searchfield",@"searchpill"])))return 2;
 // Do not coat the full navigation bar; preserve individual controls.
 if(control&&w<115&&h<85&&context(v,@[@"navigationbar",@"navheader"])&&fb)return 2;
 if(control&&w<=440&&h<=85&&page>0&&any(n,@[@"announcingcontrol",@"touchstatecomponentview",@"actionview",@"button"]))return page;
 if(control&&w<=440&&h<=85&&context(v,@[@"commentcomposer",@"feedbackcomposer",@"commentthread"]))return 3;
 if(control&&w<=440&&h<=85&&context(v,@[@"storycreation",@"storycomposer",@"storiesviewer",@"storyviewer"]))return 5;
 if(any(n,@[@"comment",@"feedbackcomposer"])&&any(n,@[@"composer",@"inputbar",@"inputcontainer",@"sheet",@"bubble",@"commentcell",@"commentrow",@"commentsview"]))return 3;
 if(context(v,@[@"reels",@"videoplayer",@"video_home",@"videohome",@"playercontrols"])&&((control&&w<100&&h<100)||any(n,@[@"seekbar",@"scrubber",@"playpause",@"playbackcontrols",@"playercontrolbar"])||[v isKindOfClass:UISlider.class]))return 4;
 if(any(n,@[@"story",@"snacks",@"storytray"])&&any(n,@[@"card",@"tile",@"cell",@"tray",@"header",@"footer",@"composer",@"button",@"controls",@"overlay",@"creation",@"pill"]))return 5;
 if(any(n,@[@"feed",@"composer",@"status",@"post",@"feedback"])&&any(n,@[@"composer",@"actionbar",@"feedbackbar",@"reactionbar",@"postcard",@"postcell",@"feedunit",@"like_button",@"comment_button",@"share_button",@"statusinput"]))return 6;
 if(any(n,@[@"menu",@"notification",@"settings",@"shortcut"])&&any(n,@[@"cell",@"card",@"header",@"row",@"button",@"section",@"pill"]))return 7;
 if(any(n,@[@"profile",@"timeline",@"friend",@"group",@"marketplace"])&&any(n,@[@"header",@"actionbar",@"card",@"button",@"pill",@"section"]))return 8;
 return 0;
}
static UIVisualEffect *glass(void){
 if(!nativeOK)return nil;
 if(@available(iOS 26.0,*)){UIGlassEffect*e=[UIGlassEffect effectWithStyle:(pureGlass?UIGlassEffectStyleClear:UIGlassEffectStyleRegular)];e.interactive=YES;return e;}
 return nil;
}
static BOOL hasGlass(UIView*v,int depth){
 if(depth<0)return NO;
 for(UIView*c in v.subviews){if(own(c))continue;if(visual(c)||objc_getAssociatedObject(c,&kGlass)||hasGlass(c,depth-1))return YES;}return NO;
}
static BOOL covered(UIView*v){
 for(UIView*p=v.superview;p;p=p.superview)if(visual(p)||objc_getAssociatedObject(p,&kGlass))return YES;
 return NO;
}
static UIVisualEffectView *findBG(UIView*v,int d){
 if(d<0)return nil;
 for(UIView*c in v.subviews){
  if(own(c)||c.hidden||c.alpha<0.03)continue;
  if(c.bounds.size.width<v.bounds.size.width*0.82||c.bounds.size.height<v.bounds.size.height*0.75)continue;
  if(visual(c))return (UIVisualEffectView*)c;
  UIVisualEffectView*r=findBG(c,d-1);if(r)return r;
 }return nil;
}
static void restore(UIView*v){
 UIView*g=objc_getAssociatedObject(v,&kGlass);if(g){[g removeFromSuperview];objc_setAssociatedObject(v,&kGlass,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 CALayer*r=objc_getAssociatedObject(v,&kRim);if(r){[r removeFromSuperlayer];objc_setAssociatedObject(v,&kRim,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 id old=objc_getAssociatedObject(v,&kOldBG);
 if(old){if([v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=old==NSNull.null?nil:old;objc_setAssociatedObject(v,&kOldBG,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 id oe=objc_getAssociatedObject(v,&kOldEffect);
 if(oe){UIVisualEffectView*ev=(UIVisualEffectView*)v;
 if(ev.effect==objc_getAssociatedObject(v,&kNewEffect)||[ev.effect isEqual:objc_getAssociatedObject(v,&kNewEffect)])ev.effect=oe==NSNull.null?nil:oe;
 objc_setAssociatedObject(v,&kOldEffect,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);objc_setAssociatedObject(v,&kNewEffect,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
static void mark(UIView*v){objc_setAssociatedObject(v,&kStamp,@(serial),OBJC_ASSOCIATION_RETAIN_NONATOMIC);[tracked addObject:v];}
static void clearBG(UIView*v){
 if(!objc_getAssociatedObject(v,&kOldBG))objc_setAssociatedObject(v,&kOldBG,v.backgroundColor?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 if(![v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=UIColor.clearColor;
 mark(v);
}
// Only clear neutral decorative fills inside known chrome. Never clear media,
 // button content, selected accent colors or arbitrary feed backgrounds.
static void clearChromeBacking(UIView*v,UIView*root,int depth){
 if(!pureGlass||depth<=0)return;
 for(UIView*c in v.subviews){
  if(c.hidden||own(c)||visual(c)||media(c)||[c isKindOfClass:UIControl.class]||[c isKindOfClass:UILabel.class]||[c isKindOfClass:UITextField.class]||[c isKindOfClass:UITextView.class])continue;
  NSString*n=cn(c);
  BOOL decor=any(n,@[@"background",@"backdrop",@"material",@"backingview",@"itemstackview"]);
  if(!decor||c.bounds.size.width<root.bounds.size.width*0.78||c.bounds.size.height<root.bounds.size.height*0.60)continue;
  UIColor*bg=c.backgroundColor;
  CGFloat r=0,g=0,b=0,a=0,white=0;
  UIColor*resolved=[bg resolvedColorWithTraitCollection:c.traitCollection];
  BOOL neutral=([resolved getRed:&r green:&g blue:&b alpha:&a]&&MAX(r,MAX(g,b))-MIN(r,MIN(g,b))<0.07&&a>0.03)||([resolved getWhite:&white alpha:&a]&&a>0.03);
  if(neutral||objc_getAssociatedObject(c,&kOldBG))clearBG(c);
  clearChromeBacking(c,root,depth-1);
 }
}
static void cleanChrome(UIView*v,NSInteger k){if(k==1||k==2)clearChromeBacking(v,v,3);}
static void rim(UIView*v){
 CALayer*r=objc_getAssociatedObject(v,&kRim);
 if(!r){r=[CALayer layer];r.borderWidth=pureGlass?0.45:0.65;r.borderColor=[UIColor colorWithWhite:1 alpha:pureGlass?0.24:0.30].CGColor;[v.layer addSublayer:r];objc_setAssociatedObject(v,&kRim,r,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 [CATransaction begin];[CATransaction setDisableActions:YES];r.frame=CGRectInset(v.bounds,0.75,0.75);r.cornerRadius=MAX(10,MIN(25,v.layer.cornerRadius>0?v.layer.cornerRadius:v.bounds.size.height/2));[CATransaction commit];
 mark(v);
}
static void record(UIView*v,NSInteger k,NSString*result){
 if(records.count>=100)return;
 NSString*line=[NSString stringWithFormat:@"%@ | %@ | %.0fx%.0f | %@",cat(k),NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height,result];
 if(![records containsObject:line])[records addObject:line];
}

// Native tab bars already have their own material. Do not ever insert another
// effect view, rim, or per-button glass inside their hierarchy.
static BOOL tabRoot(UIView*v){
 NSString*n=cn(v);CGSize z=v.bounds.size;
 if(z.width<140||z.height<24||z.height>145)return NO;
 return [v isKindOfClass:UITabBar.class]||[n isEqualToString:@"fbfloatingtabbar"]||[n isEqualToString:@"fbnativetabbar"]||[n isEqualToString:@"fbtabbarcontainerview"]||[n hasSuffix:@".fbfloatingtabbar"];
}
static BOOL tabAncestor(UIView*v){
 for(UIView*p=v.superview;p;p=p.superview)if(tabRoot(p)||any(cn(p),@[@"fbfloatingtabbar",@"fbnativetabbar",@"fbtabbarcontainerview"]))return YES;
 return NO;
}
static BOOL tabInterior(UIView*v){
 return tabAncestor(v)||any(cn(v),@[@"fbfloatingtabbar",@"fbnativetabbar",@"fbtabbarcontainerview"]);
}
static void tabEffects(UIView*v,UIView*root,NSMutableArray<UIVisualEffectView*>*out,int depth){
 if(depth<0||out.count>=12)return;
 for(UIView*c in v.subviews){
  if(c.hidden||c.alpha<0.03||own(c)||media(c))continue;
  if([c isKindOfClass:UIVisualEffectView.class]){
   CGRect r=[c convertRect:c.bounds toView:root];
   CGRect overlap=CGRectIntersection(r,root.bounds);
   if(!CGRectIsNull(overlap)&&CGRectGetWidth(overlap)>=root.bounds.size.width*0.75&&CGRectGetHeight(overlap)>=root.bounds.size.height*0.65&&((UIVisualEffectView*)c).effect)[out addObject:(UIVisualEffectView*)c];
   continue; // UIKit effect internals are not independent backgrounds.
  }
  tabEffects(c,root,out,depth-1);
 }
}
static void applyTab(UIView*v){
 ++hits[1];
 if(!on(1)||!nativeOK){++skips[1];return;}
 NSMutableArray<UIVisualEffectView*>*effects=[NSMutableArray array];
 tabEffects(v,v,effects,9);
 if(effects.count!=1){
  ++skips[1];
  record(v,1,[NSString stringWithFormat:@"Tab native giữ nguyên | nền tìm thấy %lu | LEM thêm 0",(unsigned long)effects.count]);
  return;
 }
 UIVisualEffectView*e=effects.firstObject;
 if(!objc_getAssociatedObject(e,&kOldEffect)){
  if(![e.effect isKindOfClass:UIBlurEffect.class]&&![e.effect isKindOfClass:NSClassFromString(@"UIGlassEffect")]){
   ++skips[1];record(v,1,@"Tab nền không tương thích | LEM thêm 0");return;
  }
  UIVisualEffect*replacement=glass();
  if(!replacement){++skips[1];return;}
  objc_setAssociatedObject(e,&kOldEffect,e.effect?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  e.effect=replacement;
  objc_setAssociatedObject(e,&kNewEffect,e.effect?:replacement,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
 mark(e);
 if(pureGlass){clearBG(v);cleanChrome(v,1);}
 ++paint[1];record(v,1,@"Tab chỉnh 1 nền gốc | LEM thêm 0 | không viền phụ");
}

static void apply(UIView*v,NSInteger k){
 if(k==1){return;} // tab work is exclusive to applyTab
 hits[k]++;
 if(!on(k)){skips[k]++;return;}
 BOOL outline=v.bounds.size.height>100;
 // Preserve story images and large text surfaces, using a rim only.
 // Large content and story media use an optical rim, not a blur over photographs or text.
 if(outline){rim(v);paint[k]++;record(v,k,@"viền");return;}
 if(!nativeOK){skips[k]++;record(v,k,@"không có native");return;}
 if(covered(v)){if(actionable(v)&&v.bounds.size.height<=85){rim(v);paint[k]++;record(v,k,@"viền, nền kính cha");return;}skips[k]++;record(v,k,@"đã có lớp cha");return;}
 UIVisualEffectView*old=findBG(v,3);
 if(old){
  id prior=objc_getAssociatedObject(old,&kOldEffect);
  if(prior){mark(old);clearBG(v);cleanChrome(v,k);rim(v);paint[k]++;record(v,k,@"native thay nền");return;}
  if(@available(iOS 26.0,*)){if([old.effect isKindOfClass:UIGlassEffect.class]){
   if(pureGlass&&(k==1||k==2)){UIVisualEffect*e=glass();if(e){objc_setAssociatedObject(old,&kOldEffect,old.effect,OBJC_ASSOCIATION_RETAIN_NONATOMIC);old.effect=e;objc_setAssociatedObject(old,&kNewEffect,old.effect?:e,OBJC_ASSOCIATION_RETAIN_NONATOMIC);mark(old);clearBG(v);cleanChrome(v,k);rim(v);paint[k]++;record(v,k,@"native trong thay thế");return;}}
   skips[k]++;record(v,k,@"native có sẵn");return;
  }}
  if([old.effect isKindOfClass:UIBlurEffect.class]){
   UIVisualEffect*e=glass();if(e){
    objc_setAssociatedObject(old,&kOldEffect,old.effect?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    old.effect=e;objc_setAssociatedObject(old,&kNewEffect,old.effect?:e,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    mark(old);clearBG(v);cleanChrome(v,k);rim(v);paint[k]++;record(v,k,@"thay blur");return;
   }
  }
  skips[k]++;record(v,k,@"nền không tương thích");return;
 }
 UIVisualEffectView*g=objc_getAssociatedObject(v,&kGlass);
 if(!g&&hasGlass(v,3)){if(k==1&&has(cn(v),@"fbfloatingtabbar")&&![v isKindOfClass:UIControl.class]){clearBG(v);cleanChrome(v,k);rim(v);paint[k]++;record(v,k,@"giữ kính con, làm trong nền cha");return;}skips[k]++;record(v,k,@"lớp kính con");return;}
 if(!g){UIVisualEffect*e=glass();if(!e)return;
  g=[[UIVisualEffectView alloc]initWithEffect:e];g.userInteractionEnabled=NO;g.accessibilityElementsHidden=YES;
  g.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
  g.clipsToBounds=YES;g.layer.cornerCurve=kCACornerCurveContinuous;
  objc_setAssociatedObject(v,&kGlass,g,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[v insertSubview:g atIndex:0];
 }
 if(g.superview!=v)[v insertSubview:g atIndex:0];
 g.frame=CGRectInset(v.bounds,1,1);
 g.layer.cornerRadius=MIN(k==3?30:26,g.bounds.size.height/2);
 clearBG(v);cleanChrome(v,k);rim(v);paint[k]++;record(v,k,@"native mới");
}
static BOOL isLogo(UIView*v,UIWindow*w){
 CGRect r=[v convertRect:v.bounds toView:w];CGSize z=r.size;
 if(z.width<55||z.width>230||z.height<12||z.height>65||CGRectGetMinY(r)>w.safeAreaInsets.top+95||CGRectGetMinX(r)>w.bounds.size.width*0.55)return NO;
 NSString*n=sig(v);if(any(n,@[@"wordmark",@"facebooklogo"]))return YES;
 if([v isKindOfClass:UILabel.class]&&[((UILabel*)v).text.lowercaseString isEqualToString:@"facebook"])return YES;
 if([v.accessibilityLabel.lowercaseString isEqualToString:@"facebook"]&&z.width>z.height*2)return YES;
 if([v isKindOfClass:UIImageView.class]&&context(v,@[@"navigationbar",@"navheader"])&&fabs(z.width-128)<6&&fabs(z.height-32)<5)return YES;
 return NO;
}
static void walk(UIView*v,UIWindow*w,int depth){
 if(!v||budget--<=0||depth>50||v.hidden||v.alpha<0.03||own(v)||visual(v))return;
 visited++;
 if(!wordmark&&isLogo(v,w)){wordmark=v;logoRect=[v convertRect:v.bounds toView:w];}
 if(eligible(v)){
  if(tabRoot(v)&&!tabAncestor(v))applyTab(v);
  else if(!tabInterior(v)){NSInteger k=classify(v);if(k)apply(v,k);else recordMiss(v);}
 }
 for(UIView*c in [v.subviews copy])walk(c,w,depth+1);
}
static UIViewController *top(UIWindow*w){
 UIViewController*v=w.rootViewController;
 for(int i=0;i<12&&v;i++){UIViewController*n=v.presentedViewController;if(!n&&[v isKindOfClass:UINavigationController.class])n=((UINavigationController*)v).visibleViewController;if(!n&&[v isKindOfClass:UITabBarController.class])n=((UITabBarController*)v).selectedViewController;if(!n||n==v)break;v=n;}
 return v;
}
static void scan(void){
 if(busy||menuOpen)return;busy=YES;serial++;visited=0;memset(hits,0,sizeof hits);memset(paint,0,sizeof paint);memset(skips,0,sizeof skips);[records removeAllObjects];[unmatched removeAllObjects];
 @try{
  for(UIScene*scene in UIApplication.sharedApplication.connectedScenes){
   if(![scene isKindOfClass:UIWindowScene.class]||scene.activationState!=UISceneActivationStateForegroundActive)continue;
   for(UIWindow*w in ((UIWindowScene*)scene).windows){if(!w.isKeyWindow||w.hidden)continue;
    activeWindow=w;wordmark=nil;logoRect=CGRectZero;budget=8000;walk(w,w,0);
   }
  }
  for(UIView*v in tracked.allObjects)if(!enabled||[objc_getAssociatedObject(v,&kStamp) unsignedIntegerValue]!=serial){restore(v);[tracked removeObject:v];}
  NSMutableString*r=[NSMutableString stringWithFormat:@"LEM Glass 3.0 B6\nApp %@ | iOS %@ | Native %@ | %@\nDuyệt %lu views | Logo %@\n",NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]?:@"?",UIDevice.currentDevice.systemVersion,nativeOK?@"OK":@"NO",enabled?@"ON":@"OFF",(unsigned long)visited,wordmark?@"OK":@"MISS"];
  for(int k=1;k<=8;k++)[r appendFormat:@"%@: %lu/%lu phủ, %lu bỏ qua\n",cat(k),(unsigned long)paint[k],(unsigned long)hits[k],(unsigned long)skips[k]];
  [r appendFormat:@"Chế độ kính: %@ | Tab: native-only, không chèn thêm\n",pureGlass?@"Pure":@"Regular"];
  [r appendFormat:@"\n%@\n\nCHƯA NHẬN DIỆN (class + cha, không có nội dung cá nhân):\n%@",[records componentsJoinedByString:@"\n"],[unmatched componentsJoinedByString:@"\n"]];lastReport=[r copy];
 }@catch(NSException*e){lastReport=[NSString stringWithFormat:@"LEM Glass B6 | exception %@",e.name];NSLog(@"[LEMGlass] %@",e.name);}
 busy=NO;
}
static void save(void){NSUserDefaults*d=NSUserDefaults.standardUserDefaults;[d setBool:enabled forKey:masterKey];[d setInteger:mask forKey:maskKey];[d setBool:pureGlass forKey:pureKey];}
static void reset(void){for(UIView*v in tracked.allObjects)restore(v);[tracked removeAllObjects];}
static void openMenu(UIWindow*w);
static void afterMenu(UIWindow*w,BOOL reopen){
 menuOpen=NO;reset();save();scan();
 if(reopen)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{openMenu(w);});
}
static void openMenu(UIWindow*w){
 if(menuOpen||!w)return;UIViewController*v=top(w);if(!v||[v isKindOfClass:UIAlertController.class])return;
 scan();menuOpen=YES;
 UIAlertController*a=[UIAlertController alertControllerWithTitle:@"LEM Liquid Glass 3.0 • B6" message:@"Chạm logo Facebook hoặc giữ 3 ngón để mở. Hiệu ứng chỉ trên máy." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:enabled?@"Tắt toàn bộ":@"Bật toàn bộ" style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){enabled=!enabled;afterMenu(w,YES);}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Bật tất cả vùng kính" style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){enabled=YES;mask=255;afterMenu(w,YES);}]];
 [a addAction:[UIAlertAction actionWithTitle:pureGlass?@"✓ Kính trong tối đa":@"○ Kính trong tối đa" style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){pureGlass=!pureGlass;afterMenu(w,YES);}]];
 for(NSInteger k=1;k<=8;k++){NSString*t=[NSString stringWithFormat:@"%@ %@",(mask&(1UL<<(k-1)))?@"✓":@"○",cat(k)];[a addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){mask^=1UL<<(k-1);afterMenu(w,YES);}]];}
 [a addAction:[UIAlertAction actionWithTitle:@"Chẩn đoán & sao chép" style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){menuOpen=NO;scan();NSString*r=lastReport?:@"Không có dữ liệu";UIPasteboard.generalPasteboard.string=r;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{UIViewController*vc=top(w);if(!vc||[vc isKindOfClass:UIAlertController.class])return;UIAlertController*b=[UIAlertController alertControllerWithTitle:@"Đã sao chép chẩn đoán" message:[[r componentsSeparatedByString:@"\n\n"] firstObject] preferredStyle:UIAlertControllerStyleAlert];[b addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:b animated:YES completion:nil];});}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:^(UIAlertAction*x){menuOpen=NO;}]];
 [v presentViewController:a animated:YES completion:nil];
}
@interface LEMGlassB6Gestures:NSObject<UIGestureRecognizerDelegate>
@end
@implementation LEMGlassB6Gestures
-(BOOL)gestureRecognizer:(UIGestureRecognizer*)g shouldReceiveTouch:(UITouch*)touch{
 if(menuOpen)return NO;
 if([g isKindOfClass:UITapGestureRecognizer.class])return wordmark&&g.view==activeWindow&&CGRectContainsPoint(CGRectInset(logoRect,-5,-5),[touch locationInView:g.view]);
 return YES;
}
-(BOOL)gestureRecognizer:(UIGestureRecognizer*)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer*)other{return YES;}
-(void)tap:(UITapGestureRecognizer*)g{if(g.state==UIGestureRecognizerStateRecognized)openMenu((UIWindow*)g.view);}
-(void)hold:(UILongPressGestureRecognizer*)g{if(g.state==UIGestureRecognizerStateBegan)openMenu((UIWindow*)g.view);}
@end
static LEMGlassB6Gestures*target;
static void tick(void){
 scan();UIWindow*w=activeWindow;if(!w||objc_getAssociatedObject(w,&kGestures))return;
 UITapGestureRecognizer*t=[[UITapGestureRecognizer alloc]initWithTarget:target action:@selector(tap:)];
 t.delegate=target;t.cancelsTouchesInView=NO;t.delaysTouchesBegan=NO;t.delaysTouchesEnded=NO;[w addGestureRecognizer:t];
 UILongPressGestureRecognizer*g=[[UILongPressGestureRecognizer alloc]initWithTarget:target action:@selector(hold:)];
 g.delegate=target;g.numberOfTouchesRequired=3;g.minimumPressDuration=0.8;g.cancelsTouchesInView=NO;[w addGestureRecognizer:g];
 objc_setAssociatedObject(w,&kGestures,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
__attribute__((constructor))static void start(void){dispatch_async(dispatch_get_main_queue(),^{
 NSString*bid=NSBundle.mainBundle.bundleIdentifier.lowercaseString;
 NSString*exe=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleExecutable"];
 if(!has(bid,@"com.facebook.facebook")&&![exe.lowercaseString isEqualToString:@"facebook"])return;
 nativeOK=NSClassFromString(@"UIGlassEffect")!=Nil;tracked=[NSHashTable weakObjectsHashTable];records=[NSMutableArray array];unmatched=[NSMutableArray array];target=[LEMGlassB6Gestures new];
 NSUserDefaults*d=NSUserDefaults.standardUserDefaults;enabled=[d objectForKey:masterKey]?[d boolForKey:masterKey]:YES;mask=[d objectForKey:maskKey]?[d integerForKey:maskKey]&255:255;
 pureGlass=[d objectForKey:pureKey]?[d boolForKey:pureKey]:YES;
 [NSTimer scheduledTimerWithTimeInterval:1.3 repeats:YES block:^(NSTimer*t){tick();}];NSLog(@"[LEMGlass] B6 loaded");
});}
