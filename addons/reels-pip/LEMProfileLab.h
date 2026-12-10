// LEM Profile Lab 1.0: explicitly labelled local preview + metadata-only inspector.
// Compiled as part of the existing Reels companion. No Facebook model or network changes.
#import <UIKit/UIKit.h>

@interface LEMProfileLab : NSObject
@property(nonatomic,strong) UIButton *labButton;
@property(nonatomic,strong) UIView *shield;
@property(nonatomic,strong) UILabel *instruction;
@property(nonatomic,strong) UIView *highlight;
@property(nonatomic,strong) UILabel *preview;
@property(nonatomic,weak) UIView *selected;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,strong) NSMutableArray<NSString *> *samples;
@property(nonatomic) BOOL armed;
@property(nonatomic) BOOL previewEnabled;
@property(nonatomic) NSInteger followers;
@property(nonatomic) NSInteger following;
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
static NSString *LEMProfileNumber(NSInteger value){
    NSNumberFormatter *f=[NSNumberFormatter new];f.locale=[NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    f.numberStyle=NSNumberFormatterDecimalStyle;
    return [f stringFromNumber:@(value)]?:@"0";
}
@implementation LEMProfileLab
- (instancetype)init{
    if((self=[super init])){
        _samples=[NSMutableArray new];
        _followers=125000;_following=120;
    }return self;
}
- (void)clearSelection{
    [self.highlight removeFromSuperview];[self.preview removeFromSuperview];
    self.highlight=nil;self.preview=nil;self.selected=nil;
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
- (void)updatePreview{
    UIView *v=self.selected;UIWindow *w=self.window;
    if(![self targetVisible:v]||!self.previewEnabled||self.armed){
        [self.preview removeFromSuperview];return;
    }
    CGRect r=[v convertRect:v.bounds toView:w];
    if(!self.preview){
        UILabel *label=[UILabel new];label.numberOfLines=3;
        label.textAlignment=NSTextAlignmentCenter;label.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        label.backgroundColor=[UIColor colorWithRed:.13 green:.14 blue:.18 alpha:.96];
        label.textColor=UIColor.whiteColor;label.layer.cornerRadius=12;label.clipsToBounds=YES;
        label.layer.borderWidth=1;label.layer.borderColor=[UIColor systemPinkColor].CGColor;
        label.userInteractionEnabled=NO;self.preview=label;
    }
    self.preview.text=[NSString stringWithFormat:@"MÔ PHỎNG • Chỉ xem thử\n%@ người theo dõi · %@ đang theo dõi",LEMProfileNumber(self.followers),LEMProfileNumber(self.following)];
    CGFloat width=MIN(300,w.bounds.size.width-32),height=54;
    CGFloat x=MAX(16,MIN(CGRectGetMidX(r)-width/2,w.bounds.size.width-width-16));
    CGFloat y=CGRectGetMaxY(r)+8;
    if(y+height>w.bounds.size.height-w.safeAreaInsets.bottom-12)y=CGRectGetMinY(r)-height-8;
    // Never overlay the selected original count. If no room, keep the preview in settings only.
    if(y<w.safeAreaInsets.top+8||CGRectIntersectsRect(CGRectMake(x,y,width,height),r)){[self.preview removeFromSuperview];return;}
    self.preview.frame=CGRectMake(x,y,width,height);
    if(self.preview.superview!=w)[w addSubview:self.preview];
    [w bringSubviewToFront:self.preview];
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
    [self updatePreview];[w bringSubviewToFront:self.labButton];
}
- (void)arm{
    UIWindow *w=self.window;if(!w)return;
    [self disarm];[self.preview removeFromSuperview];[self.highlight removeFromSuperview];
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
    [self updatePreview];[self tick];
}
- (void)exportLog{
    UIViewController *vc=LEMProfilePresenter(self.window);if(!vc||vc.presentedViewController)return;
    NSString *log=[NSString stringWithFormat:@"LEM Profile Lab 1.0\nFacebook %@ | iOS %@\nMetadata only: classes and frames; no labels, IDs, messages or images.\n\n%@",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"?",UIDevice.currentDevice.systemVersion,[self.samples componentsJoinedByString:@"\n\n"]];
    NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-Profile-UI-%@.txt",NSUUID.UUID.UUIDString]]];
    if(![log writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL])return;
    UIActivityViewController *share=[[UIActivityViewController alloc]initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView=self.labButton;
    share.popoverPresentationController.sourceRect=self.labButton.bounds;
    share.completionWithItemsHandler=^(__unused UIActivityType t,__unused BOOL completed,__unused NSArray *items,__unused NSError *err){[NSFileManager.defaultManager removeItemAtURL:url error:NULL];};
    [vc presentViewController:share animated:YES completion:nil];
}
- (void)editCounts{
    UIViewController *vc=LEMProfilePresenter(self.window);if(!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Profile Customizer • Mô phỏng" message:@"Số liệu thật không thay đổi. Bản xem thử có nhãn MÔ PHỎNG." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.keyboardType=UIKeyboardTypeNumberPad;f.placeholder=@"Người theo dõi";f.text=@(self.followers).stringValue;}];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.keyboardType=UIKeyboardTypeNumberPad;f.placeholder=@"Đang theo dõi";f.text=@(self.following).stringValue;}];
    __weak typeof(self) weakSelf=self;
    [a addAction:[UIAlertAction actionWithTitle:@"Lưu mô phỏng" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        weakSelf.followers=(NSInteger)MAX(0,MIN(999999999,a.textFields[0].text.longLongValue));
        weakSelf.following=(NSInteger)MAX(0,MIN(999999999,a.textFields[1].text.longLongValue));
        weakSelf.previewEnabled=YES;[weakSelf updatePreview];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)menu:(UIButton *)sender{
    UIViewController *vc=LEMProfilePresenter(self.window);if(!vc||vc.presentedViewController)return;
    NSString *message=[NSString stringWithFormat:@"MÔ PHỎNG\n%@ người theo dõi · %@ đang theo dõi\n%lu mẫu UI • Không sửa số liệu thật",LEMProfileNumber(self.followers),LEMProfileNumber(self.following),(unsigned long)self.samples.count];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Profile Lab 1.0" message:message preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    [a addAction:[UIAlertAction actionWithTitle:@"Nhận diện UI (chạm số follower)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf arm];});}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Chỉnh số mô phỏng" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf editCounts];});}]];
    [a addAction:[UIAlertAction actionWithTitle:self.previewEnabled?@"Tắt bản xem thử":@"Bật bản xem thử" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){weakSelf.previewEnabled=!weakSelf.previewEnabled;[weakSelf updatePreview];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xuất log UI (.txt)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf exportLog];});}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xóa mẫu / vị trí" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x){[weakSelf.samples removeAllObjects];[weakSelf clearSelection];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView=sender;a.popoverPresentationController.sourceRect=sender.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}
@end
static LEMProfileLab *lemProfileLab;
static void LEMProfileLabStart(void){
    lemProfileLab=[LEMProfileLab new];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){
        [lemProfileLab disarm];[lemProfileLab clearSelection];lemProfileLab.labButton.hidden=YES;
    }];
    NSTimer *timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *t){[lemProfileLab tick];}];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
