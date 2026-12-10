// LEM Profile Lab 1.1: remove old fake follower controls + metadata-only inspector.
// Compiled as part of the existing Reels companion. No Facebook model or network changes.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface LEMProfileLab : NSObject
@property(nonatomic,strong) UIButton *labButton;
@property(nonatomic,strong) UIView *shield;
@property(nonatomic,strong) UILabel *instruction;
@property(nonatomic,strong) UIView *highlight;
@property(nonatomic,weak) UIView *selected;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,strong) NSMutableArray<NSString *> *samples;
@property(nonatomic) BOOL armed;
@end

static UIWindow *LEMProfileWindow(void){
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if(scene.activationState!=UISceneActivationStateForegroundActive||![scene isKindOfClass:UIWindowScene.class])continue;
        for(UIWindow *w in ((UIWindowScene *)scene).windows)if(w.isKeyWindow&&!w.hidden)return w;
    }
    return nil;
}
static UIViewController *LEMProfilePresenter(UIWindow *w){
    UIViewController *v=w.rootViewController;
    for(NSUInteger n=0;v&&n<20;n++){
        UIViewController *next=v.presentedViewController;
        if(!next&&[v isKindOfClass:UINavigationController.class])next=((UINavigationController *)v).visibleViewController;
        if(!next&&[v isKindOfClass:UITabBarController.class])next=((UITabBarController *)v).selectedViewController;
        if(!next||next==v)break;v=next;
    }
    return v;
}
@implementation LEMProfileLab
- (instancetype)init{
    if((self=[super init])){
        _samples=[NSMutableArray new];
    }return self;
}
- (void)clearSelection{
    [self.highlight removeFromSuperview];
    self.highlight=nil;self.selected=nil;
}
- (void)disarm{
    self.armed=NO;[self.shield removeFromSuperview];self.shield=nil;
    self.instruction=nil;self.labButton.hidden=NO;
}
- (BOOL)targetVisible:(UIView *)v{
    if(!v||v.window!=self.window)return NO;
    for(UIView *p=v;p;p=p.superview)if(p.hidden||p.alpha<.05)return NO;
    CGRect f=[v convertRect:v.bounds toView:self.window];
    CGRect area=CGRectIntersection(f,self.window.bounds);
    return !CGRectIsNull(area)&&area.size.width>0&&area.size.height>0;
}
- (void)tick{
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    UIWindow *w=LEMProfileWindow();
    if(w!=self.window){[self disarm];[self clearSelection];[self.labButton removeFromSuperview];self.window=w;}
    if(!w)return;
    if(!self.labButton){
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:@"UI" forState:UIControlStateNormal];b.titleLabel.font=[UIFont boldSystemFontOfSize:13];
        b.tintColor=UIColor.whiteColor;b.backgroundColor=[UIColor.systemPinkColor colorWithAlphaComponent:.9];
        b.layer.cornerRadius=19;b.accessibilityLabel=@"LEM Profile Lab";
        [b addTarget:self action:@selector(menu:) forControlEvents:UIControlEventTouchUpInside];
        self.labButton=b;
    }
    if(self.labButton.superview!=w)[w addSubview:self.labButton];
    // Keep this small utility away from Reels' native right-side action stack.
    self.labButton.frame=CGRectMake(7,MAX(w.safeAreaInsets.top+110,w.bounds.size.height*.48),38,38);
    self.labButton.hidden=self.armed;
    if(self.armed){self.shield.frame=w.bounds;[w bringSubviewToFront:self.shield];return;}
    if(self.selected&&![self targetVisible:self.selected])[self clearSelection];
    [w bringSubviewToFront:self.labButton];
}
- (void)arm{
    UIWindow *w=self.window;if(!w)return;
    [self disarm];[self.highlight removeFromSuperview];
    self.armed=YES;self.labButton.hidden=YES;
    UIView *shield=[[UIView alloc]initWithFrame:w.bounds];shield.backgroundColor=UIColor.clearColor;
    shield.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(pick:)];
    [shield addGestureRecognizer:tap];
    UILabel *label=[[UILabel alloc]initWithFrame:CGRectMake(12,w.safeAreaInsets.top+4,w.bounds.size.width-24,46)];
    label.backgroundColor=[UIColor colorWithWhite:.1 alpha:.95];label.textColor=UIColor.whiteColor;
    label.font=[UIFont boldSystemFontOfSize:13];label.textAlignment=NSTextAlignmentCenter;label.numberOfLines=2;
    label.text=@"UI Inspector • Chạm vào số follower\nChạm dòng này để thoát";
    label.layer.cornerRadius=12;label.clipsToBounds=YES;label.userInteractionEnabled=NO;
    [shield addSubview:label];self.instruction=label;self.shield=shield;[w addSubview:shield];
}
- (void)pick:(UITapGestureRecognizer *)tap{
    UIWindow *w=self.window;if(!w||!self.armed)return;
    CGPoint pt=[tap locationInView:w];BOOL cancel=CGRectContainsPoint(self.instruction.frame,pt);
    [self disarm];if(cancel)return;
    // Hit-test after removing the shield; the original gesture is consumed.
    self.labButton.hidden=YES;UIView *hit=[w hitTest:pt withEvent:nil];self.labButton.hidden=NO;
    if(!hit||hit==w)return;
    // UILabel and other text views often disable hit testing. Inspect geometric descendants too.
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:hit];
    UIView *best=hit;CGFloat bestArea=CGFLOAT_MAX;NSUInteger visited=0;
    while(queue.count&&visited++<400){
        UIView *v=queue.lastObject;[queue removeLastObject];
        if(v.hidden||v.alpha<.05)continue;
        CGRect f=[v convertRect:v.bounds toView:w];
        if(!CGRectContainsPoint(f,pt))continue;
        CGFloat area=f.size.width*f.size.height;
        if(area>0&&area<bestArea){best=v;bestArea=area;}
        [queue addObjectsFromArray:v.subviews];
    }
    hit=best;
    [self clearSelection];self.selected=hit;
    CGRect r=[hit convertRect:hit.bounds toView:w];
    NSMutableArray *chain=[NSMutableArray new];
    for(UIView *v=hit;v&&chain.count<9;v=v.superview){
        CGRect f=[v convertRect:v.bounds toView:w];
        [chain addObject:[NSString stringWithFormat:@"%@ | %.0f,%.0f %.0fx%.0f",NSStringFromClass(v.class),f.origin.x,f.origin.y,f.size.width,f.size.height]];
    }
    NSString *sample=[NSString stringWithFormat:@"Sample %lu\n%@",(unsigned long)self.samples.count+1,[chain componentsJoinedByString:@"\n"]];
    if(self.samples.count>=8)[self.samples removeObjectAtIndex:0];
    [self.samples addObject:sample];
    UIView *outline=[[UIView alloc]initWithFrame:r];outline.userInteractionEnabled=NO;
    outline.layer.borderColor=UIColor.systemPinkColor.CGColor;outline.layer.borderWidth=2;
    self.highlight=outline;[w addSubview:outline];
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{[outline removeFromSuperview];if(weakSelf.highlight==outline)weakSelf.highlight=nil;});
    [self tick];
}
- (void)exportLog{
    UIViewController *vc=LEMProfilePresenter(self.window);if(!vc||vc.presentedViewController)return;
    NSString *log=[NSString stringWithFormat:@"LEM Profile Lab 1.1\nFacebook %@ | iOS %@\nMetadata only: classes and frames; no labels, IDs, messages or images.\n\n%@",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"?",UIDevice.currentDevice.systemVersion,[self.samples componentsJoinedByString:@"\n\n"]];
    NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-Profile-UI-%@.txt",NSUUID.UUID.UUIDString]]];
    if(![log writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL])return;
    UIActivityViewController *share=[[UIActivityViewController alloc]initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView=self.labButton;
    share.popoverPresentationController.sourceRect=self.labButton.bounds;
    share.completionWithItemsHandler=^(__unused UIActivityType t,__unused BOOL completed,__unused NSArray *items,__unused NSError *err){[NSFileManager.defaultManager removeItemAtURL:url error:NULL];};
    [vc presentViewController:share animated:YES completion:nil];
}
- (void)menu:(UIButton *)sender{
    UIViewController *vc=LEMProfilePresenter(self.window);if(!vc||vc.presentedViewController)return;
    NSString *message=[NSString stringWithFormat:@"%lu mẫu UI • Đã yêu cầu tắt follower giả cũ.",(unsigned long)self.samples.count];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Profile Lab 1.1" message:message preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    [a addAction:[UIAlertAction actionWithTitle:@"Nhận diện UI (chạm số follower)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf arm];});}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xuất log UI (.txt)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf exportLog];});}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xóa mẫu / vị trí" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x){[weakSelf.samples removeAllObjects];[weakSelf clearSelection];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView=sender;a.popoverPresentationController.sourceRect=sender.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}
@end
// Only disable the old local fake follower option and remove its exact settings section.
// The original binary is retained; no other preference or settings row is changed.
typedef BOOL (*LEMReadBoolIMP)(id,SEL,NSString *);
typedef NSInteger (*LEMSectionCountIMP)(id,SEL,UITableView *);
static LEMReadBoolIMP lemOriginalReadBool;
static LEMSectionCountIMP lemOriginalSectionCount;
static BOOL lemClearedFollowerPrefs;
static BOOL LEMReadBoolNoFakeFollowers(id obj,SEL sel,NSString *key){
    if([key isEqualToString:@"fakeFollowers"])return NO;
    return lemOriginalReadBool?lemOriginalReadBool(obj,sel,key):NO;
}
static BOOL LEMIsOldFollowerSection(id section){
    if(![section isKindOfClass:NSDictionary.class])return NO;
    id rows=section[@"rows"];
    if(![rows isKindOfClass:NSArray.class]||[rows count]!=3)return NO;
    NSMutableSet *keys=[NSMutableSet set];
    for(id row in rows){
        if(![row isKindOfClass:NSDictionary.class]||![row[@"key"] isKindOfClass:NSString.class])return NO;
        [keys addObject:row[@"key"]];
    }
    return [keys isEqualToSet:[NSSet setWithArray:@[@"fakeFollowers",@"fakeFollowerCount",@"fakeFollowingCount"]]];
}
static NSInteger LEMCleanSectionCount(id obj,SEL sel,UITableView *table){
    if(NSThread.isMainThread&&[NSStringFromClass([obj class]) isEqualToString:@"FBPSettingsDetailController"]){
        Ivar iv=class_getInstanceVariable([obj class],"_sections");
        if(iv&&ivar_getTypeEncoding(iv)&&ivar_getTypeEncoding(iv)[0]=='@'){
            id sections=object_getIvar(obj,iv);
            if([sections isKindOfClass:NSArray.class]){
                NSMutableArray *kept=[NSMutableArray array];
                for(id section in sections)if(!LEMIsOldFollowerSection(section))[kept addObject:section];
                if(kept.count!=[sections count])object_setIvar(obj,iv,[kept copy]);
            }
        }
    }
    return lemOriginalSectionCount?lemOriginalSectionCount(obj,sel,table):0;
}
static void LEMInstallFollowerCleanup(void){
    Class prefs=NSClassFromString(@"FBPPrefs");
    if(prefs&&!lemOriginalReadBool){
        SEL sel=@selector(boolForKey:);Method m=class_getInstanceMethod(prefs,sel);
        char ret[16]={0},arg[16]={0};
        if(m&&method_getNumberOfArguments(m)==3){
            method_getReturnType(m,ret,sizeof(ret));method_getArgumentType(m,2,arg,sizeof(arg));
            if((ret[0]=='B'||ret[0]=='c')&&arg[0]=='@'){
                lemOriginalReadBool=(LEMReadBoolIMP)method_getImplementation(m);
                if(!class_addMethod(prefs,sel,(IMP)LEMReadBoolNoFakeFollowers,method_getTypeEncoding(m)))
                    method_setImplementation(m,(IMP)LEMReadBoolNoFakeFollowers);
            }
        }
    }
    if(lemOriginalReadBool&&!lemClearedFollowerPrefs){
        NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:@"com.shajon.fbplus"];
        [d setBool:NO forKey:@"fakeFollowers"];
        [d removeObjectForKey:@"fakeFollowerCount"];[d removeObjectForKey:@"fakeFollowingCount"];
        lemClearedFollowerPrefs=YES;
    }
    Class detail=NSClassFromString(@"FBPSettingsDetailController");
    if(detail&&!lemOriginalSectionCount){
        SEL sel=@selector(numberOfSectionsInTableView:);Method m=class_getInstanceMethod(detail,sel);
        char ret[16]={0},arg[16]={0};
        if(m&&method_getNumberOfArguments(m)==3&&class_getInstanceVariable(detail,"_sections")){
            method_getReturnType(m,ret,sizeof(ret));method_getArgumentType(m,2,arg,sizeof(arg));
            if(ret[0]=='q'&&arg[0]=='@'){
                lemOriginalSectionCount=(LEMSectionCountIMP)method_getImplementation(m);
                if(!class_addMethod(detail,sel,(IMP)LEMCleanSectionCount,method_getTypeEncoding(m)))
                    method_setImplementation(m,(IMP)LEMCleanSectionCount);
            }
        }
    }
}

static LEMProfileLab *lemProfileLab;
static void LEMProfileLabStart(void){
    LEMInstallFollowerCleanup();
    lemProfileLab=[LEMProfileLab new];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){
        [lemProfileLab disarm];[lemProfileLab clearSelection];lemProfileLab.labButton.hidden=YES;
    }];
    NSTimer *timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *t){LEMInstallFollowerCleanup();[lemProfileLab tick];}];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
