// LEM Liquid Glass 3.0 Beta 1 standalone cosmetic-only experiment.
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
static char kGlass,kColor,kGesture,kOldEffect,kEffectChanged,kBadge;
static NSUInteger matches,applied,existing,blocked;
static CFTimeInterval showUntil;
static BOOL nativeReady;
static NSHashTable<UIView *> *tracked;
static NSString *const kEnabled=@"LEMGlassStandaloneEnabledB2";
static BOOL enabled=YES, scanning=NO;
static unsigned budget;
static Class glassClass;
static BOOL has(NSString*s,NSString*q){return [s containsString:q];}
static NSString *name(UIView*v){return NSStringFromClass(v.class).lowercaseString;}
static BOOL own(UIView*v){return v.superview && objc_getAssociatedObject(v.superview,&kGlass)==v;}
static BOOL native(UIVisualEffectView*v){return glassClass && [v.effect isKindOfClass:glassClass];}
static BOOL visual(UIView*v){return [v isKindOfClass:UIVisualEffectView.class]&&!own(v);}
static BOOL descendants(UIView*v,int d){
 if(d<0)return NO;
 for(UIView*c in v.subviews){if(own(c))continue;if(visual(c)||descendants(c,d-1))return YES;}return NO;
}
static BOOL ancestor(UIView*v){for(UIView*p=v.superview;p;p=p.superview)if(visual(p)||objc_getAssociatedObject(p,&kGlass))return YES;return NO;}
static BOOL video(UIView*v){int i=0;for(UIView*p=v.superview;p&&i<7;p=p.superview,i++){NSString*n=name(p);if(has(n,@"video")||has(n,@"reels")||has(n,@"player"))return YES;}return NO;}
static int candidate(UIView*v){
 NSString*n=name(v);CGSize s=v.bounds.size;
 if(s.width<28||s.height<25||s.height>140||s.width>1200)return 0;
 if(([v isKindOfClass:UITabBar.class]||has(n,@"fbfloatingtabbar")||has(n,@"fbnativetabbar")||has(n,@"fbtabbarcontainerview"))&&s.width>140)return 1;
 if(([v isKindOfClass:UISearchBar.class]||(has(n,@"fb")&&(has(n,@"searchbar")||has(n,@"searchfield"))))&&s.width>100&&s.height<=80)return 2;
 if(has(n,@"fb")&&has(n,@"comment")&&(has(n,@"composer")||has(n,@"inputbar"))&&s.width>100&&s.height<=100)return 3;
 if(video(v)&&((has(n,@"playpause")&&s.width<=100)||(has(n,@"seekbar")&&s.height<=65)||([v isKindOfClass:UISlider.class]&&s.height<=65)))return 4;
 return 0;
}
static UIVisualEffect *effect(void){
 if(!nativeReady)return nil;
 return [UIGlassEffect effectWithStyle:UIGlassEffectStyleClear];
}
static UIVisualEffectView *backgroundEffect(UIView*v,int d){
 if(d<0)return nil;
 for(UIView*c in v.subviews){
  if(own(c)||c.hidden||c.alpha<0.03)continue;
  if(visual(c)&&CGRectGetWidth(c.bounds)>=CGRectGetWidth(v.bounds)*0.8&&CGRectGetHeight(c.bounds)>=CGRectGetHeight(v.bounds)*0.7)return (UIVisualEffectView*)c;
  if(CGRectGetWidth(c.bounds)>=CGRectGetWidth(v.bounds)*0.8&&CGRectGetHeight(c.bounds)>=CGRectGetHeight(v.bounds)*0.7){UIVisualEffectView*r=backgroundEffect(c,d-1);if(r)return r;}
 }return nil;
}
static void removeGlass(UIView*v){
 if([v isKindOfClass:UIVisualEffectView.class]&&objc_getAssociatedObject(v,&kEffectChanged)){
  UIVisualEffectView*e=(UIVisualEffectView*)v;id old=objc_getAssociatedObject(v,&kOldEffect);
  e.effect=old==NSNull.null?nil:old;
  objc_setAssociatedObject(v,&kOldEffect,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(v,&kEffectChanged,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 }
 UIView*g=objc_getAssociatedObject(v,&kGlass);if(!g)return;
 id old=objc_getAssociatedObject(v,&kColor);[g removeFromSuperview];
 if([v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=(old==NSNull.null?nil:old);
 objc_setAssociatedObject(v,&kGlass,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 objc_setAssociatedObject(v,&kColor,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void apply(UIView*v,int kind){
 UIVisualEffectView*g=objc_getAssociatedObject(v,&kGlass);
 if(!enabled||!kind||!nativeReady){if(g)removeGlass(v);return;}
 ++matches;
 if(ancestor(v)){if(g)removeGlass(v);++blocked;return;}
 UIVisualEffectView*old=backgroundEffect(v,3);
 if(old){
  if(g)removeGlass(v);
  if(objc_getAssociatedObject(old,&kEffectChanged)){++applied;return;}
  if(native(old)){++existing;return;}
  // Replace only full-size background blur on a recognized surface, never overlay it.
  if([old.effect isKindOfClass:UIBlurEffect.class]){
   UIVisualEffect*e=effect();
   if(e){objc_setAssociatedObject(old,&kOldEffect,old.effect?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(old,&kEffectChanged,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [tracked addObject:old];old.effect=e;++applied;return;}
  }
  ++blocked;return;
 }
 if(descendants(v,3)){if(g)removeGlass(v);++blocked;return;}
 if(!g){
  UIVisualEffect *e=effect();
  if(![e isKindOfClass:UIVisualEffect.class])return;
  if([e respondsToSelector:@selector(setInteractive:)])((void(*)(id,SEL,BOOL))objc_msgSend)(e,@selector(setInteractive:),YES);
  g=[[UIVisualEffectView alloc]initWithEffect:e];
  g.accessibilityElementsHidden=YES;g.userInteractionEnabled=NO;g.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
  objc_setAssociatedObject(v,&kColor,v.backgroundColor?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(v,&kGlass,g,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [v insertSubview:g atIndex:0];[tracked addObject:v];
 }
 ++applied;
 if(g.superview!=v)[v insertSubview:g atIndex:0];
 CGFloat inset=kind==1?3:2;
 g.frame=CGRectInset(v.bounds,inset,inset);g.layer.cornerRadius=MIN(28,g.bounds.size.height/2);g.clipsToBounds=YES;
 if(![v.backgroundColor isEqual:UIColor.clearColor]){
  objc_setAssociatedObject(v,&kColor,v.backgroundColor?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  v.backgroundColor=UIColor.clearColor;
 }
}
static void walk(UIView*v,int d){
 if(!v||!budget||d>48||own(v)||v==objc_getAssociatedObject(v.window,&kBadge))return;--budget;
 if(enabled&&(v.hidden||v.alpha<0.02))return;
 int k=enabled&&!visual(v)?candidate(v):0;
 if(k||objc_getAssociatedObject(v,&kGlass))apply(v,k);
 for(UIView*c in v.subviews)walk(c,d+1);
}
@interface LEMGlassToggle:NSObject
-(void)toggle:(UILongPressGestureRecognizer*)g;
@end
static LEMGlassToggle*target;
static void showStatus(UIWindow*w){
 UILabel*b=objc_getAssociatedObject(w,&kBadge);
 if(CACurrentMediaTime()>showUntil){[b removeFromSuperview];objc_setAssociatedObject(w,&kBadge,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return;}
 if(!b){b=[UILabel new];b.userInteractionEnabled=NO;b.accessibilityElementsHidden=YES;b.textAlignment=NSTextAlignmentCenter;b.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];b.textColor=UIColor.whiteColor;b.backgroundColor=[UIColor colorWithWhite:0.08 alpha:0.88];b.layer.cornerRadius=12;b.clipsToBounds=YES;b.numberOfLines=2;objc_setAssociatedObject(w,&kBadge,b,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[w addSubview:b];}
 b.frame=CGRectMake(12,w.safeAreaInsets.top+4,MAX(0,w.bounds.size.width-24),40);
 b.text=[NSString stringWithFormat:@"LEM Glass B2 • %@ • %@\nVùng: %lu | Phủ: %lu | Có sẵn: %lu | Bỏ qua: %lu",enabled?@"ON":@"OFF",nativeReady?@"Native OK":@"Native unavailable",(unsigned long)matches,(unsigned long)applied,(unsigned long)existing,(unsigned long)blocked];[w bringSubviewToFront:b];
}
static void refresh(void){
 if(scanning)return;scanning=YES;
 if(!enabled){for(UIView*v in tracked.allObjects)removeGlass(v);}
 matches=applied=existing=blocked=0;
 @try{
  for(UIScene*s in UIApplication.sharedApplication.connectedScenes){
   if(![s isKindOfClass:UIWindowScene.class]||s.activationState!=UISceneActivationStateForegroundActive)continue;
   for(UIWindow*w in ((UIWindowScene*)s).windows){
    if(w.hidden||w.alpha<0.02)continue;
    if(!objc_getAssociatedObject(w,&kGesture)){
     UILongPressGestureRecognizer*g=[[UILongPressGestureRecognizer alloc]initWithTarget:target action:@selector(toggle:)];
     g.numberOfTouchesRequired=3;g.minimumPressDuration=0.8;g.cancelsTouchesInView=NO;g.delaysTouchesBegan=NO;g.delaysTouchesEnded=NO;
     [w addGestureRecognizer:g];objc_setAssociatedObject(w,&kGesture,g,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if(!w.isKeyWindow)continue;
    budget=6500;if(nativeReady&&enabled)walk(w,0);showStatus(w);
   }
  }
 }@catch(NSException*e){NSLog(@"[LEMGlass] scan skipped: %@",e);}
 scanning=NO;
}
@implementation LEMGlassToggle
-(void)toggle:(UILongPressGestureRecognizer*)g{
 if(g.state!=UIGestureRecognizerStateBegan)return;enabled=!enabled;showUntil=CACurrentMediaTime()+10;
 [NSUserDefaults.standardUserDefaults setBool:enabled forKey:kEnabled];refresh();
 NSLog(@"[LEMGlass] %@",enabled?@"ON":@"OFF");
}
@end
__attribute__((constructor))static void start(void){
 dispatch_async(dispatch_get_main_queue(),^{
  NSString*bid=NSBundle.mainBundle.bundleIdentifier.lowercaseString;
  NSString*exe=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleExecutable"];
  if(!has(bid,@"com.facebook.facebook")&&![exe.lowercaseString isEqualToString:@"facebook"])return;
  glassClass=NSClassFromString(@"UIGlassEffect");
  nativeReady=glassClass&&[glassClass respondsToSelector:@selector(effectWithStyle:)];
  tracked=[NSHashTable weakObjectsHashTable];showUntil=CACurrentMediaTime()+20;
  NSUserDefaults*d=NSUserDefaults.standardUserDefaults;enabled=[d objectForKey:kEnabled]?[d boolForKey:kEnabled]:YES;
  target=[LEMGlassToggle new];
  [NSTimer scheduledTimerWithTimeInterval:1.3 repeats:YES block:^(NSTimer*t){refresh();}];
  NSLog(@"[LEMGlass] 3.0 beta 2 diagnostic loaded");
 });
}
