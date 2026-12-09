#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <QuartzCore/QuartzCore.h>

static const NSInteger kPiPTag=0x4C504950;
static const NSUInteger kMaxViews=3000;
static BOOL Visible(UIView *v, UIWindow *w){
    if(!v||v.window!=w)return NO;
    for(UIView *p=v;p;p=p.superview)if(p.hidden||p.alpha<.05)return NO;
    CGRect r=[v convertRect:v.bounds toView:w];CGRect i=CGRectIntersection(r,w.bounds);
    return !CGRectIsNull(i)&&i.size.width>=24&&i.size.height>=24;
}
static UIView *OverlayFor(UIView *v){
    for(UIView *p=v;p;p=p.superview)
        if([NSStringFromClass(p.class) containsString:@"ShortsViewerOverlay"])return p;
    return nil;
}
static UIView *BestReelHost(UIWindow *w){
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:w];
    UIView *best=nil;CGFloat score=0;NSUInteger seen=0;
    while(pending.count&&seen++<kMaxViews){
        UIView *v=pending.lastObject;[pending removeLastObject];
        if(v.hidden||v.alpha<.05)continue;
        if([NSStringFromClass(v.class) isEqualToString:@"FBShortsSideBarView"]){
            UIView *overlay=OverlayFor(v),*host=overlay.superview;
            if(host&&Visible(v,w)&&Visible(host,w)){
                CGRect f=CGRectIntersection([host convertRect:host.bounds toView:w],w.bounds);
                CGFloat a=f.size.width*f.size.height;
                if(f.size.width>w.bounds.size.width*.55&&f.size.height>w.bounds.size.height*.35&&a>score){best=host;score=a;}
            }
        }
        [pending addObjectsFromArray:v.subviews];
    }
    return best;
}
static BOOL LayerVisible(CALayer *l,CALayer *root){
    for(CALayer *p=l;p;p=p.superlayer){
        if(p.hidden||p.opacity<.05)return NO;
        if(p==root)return YES;
    }
    return NO;
}
static AVPlayerLayer *CurrentLayer(UIView *host, NSUInteger *nativeCount, NSUInteger *sampleCount){
    if(!host.window)return nil;
    NSMutableArray<CALayer *> *pending=[NSMutableArray arrayWithObject:host.layer];
    AVPlayerLayer *best=nil;CGFloat bestScore=0;NSUInteger seen=0;
    while(pending.count&&seen++<3500){
        CALayer *l=pending.lastObject;[pending removeLastObject];
        if(!LayerVisible(l,host.layer))continue;
        if([l isKindOfClass:AVSampleBufferDisplayLayer.class])(*sampleCount)++;
        if([l isKindOfClass:AVPlayerLayer.class]){
            (*nativeCount)++;
            AVPlayerLayer *p=(AVPlayerLayer *)l;
            AVPlayer *player=p.player;AVPlayerItem *item=player.currentItem;
            CGRect rect=[p convertRect:p.bounds toLayer:host.layer];
            CGRect area=CGRectIntersection(rect,host.bounds);
            if(item&&item.status==AVPlayerItemStatusReadyToPlay&&!CGRectIsNull(area)&&area.size.width>80&&area.size.height>80){
                CGFloat score=area.size.width*area.size.height*(player.rate>0?2:1);
                if(score>bestScore){best=p;bestScore=score;}
            }
        }
        [pending addObjectsFromArray:l.sublayers?:@[]];
    }
    return best;
}
static UIWindow *ActiveWindow(void){
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if(scene.activationState!=UISceneActivationStateForegroundActive||![scene isKindOfClass:UIWindowScene.class])continue;
        for(UIWindow *w in ((UIWindowScene *)scene).windows)if(w.isKeyWindow&&!w.hidden)return w;
    }
    return nil;
}
static UIViewController *Presenter(UIWindow *window){
    UIViewController *v=window.rootViewController;
    for(NSUInteger i=0;v&&i<20;i++){
        UIViewController *next=v.presentedViewController;
        if(!next&&[v isKindOfClass:UINavigationController.class])next=((UINavigationController *)v).visibleViewController;
        if(!next&&[v isKindOfClass:UITabBarController.class])next=((UITabBarController *)v).selectedViewController;
        if(!next||next==v)break;v=next;
    }
    return v;
}
@interface LEMReelsPiPManager : NSObject <AVPictureInPictureControllerDelegate>
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,weak) UIView *host;
@property(nonatomic,strong) AVPictureInPictureController *controller;
@property(nonatomic,weak) AVPlayerLayer *layer;
@property(nonatomic) BOOL pending;
@property(nonatomic) NSUInteger lastNative;
@property(nonatomic) NSUInteger lastSample;
@end
@implementation LEMReelsPiPManager
- (void)alert:(NSString *)message{
    UIViewController *p=Presenter(ActiveWindow());
    if(!p||!p.viewIfLoaded.window||p.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Reels PiP • Beta 1" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [p presentViewController:a animated:YES completion:nil];
}
- (void)tick{
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    UIWindow *w=ActiveWindow();
    UIView *host=w?BestReelHost(w):nil;
    if(!host){[self.button removeFromSuperview];self.host=nil;return;}
    if(!self.button){
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
        b.tag=kPiPTag;b.tintColor=UIColor.whiteColor;b.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.42];
        b.layer.cornerRadius=19;b.layer.borderWidth=.5;b.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:.45].CGColor;
        b.accessibilityLabel=@"Cửa sổ video nổi";
        UIImageSymbolConfiguration *cfg=[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
        [b setImage:[UIImage systemImageNamed:@"pip.enter" withConfiguration:cfg] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
        self.button=b;
    }
    if(self.button.superview!=host){[self.button removeFromSuperview];[host addSubview:self.button];}
    self.host=host;
    CGRect visible=CGRectIntersection([host convertRect:host.bounds toView:w],w.bounds);
    CGFloat y=MAX(CGRectGetMinY(visible)+12,w.safeAreaInsets.top+54);
    CGPoint pos=[host convertPoint:CGPointMake(CGRectGetMinX(visible)+14,y) fromView:w];
    self.button.frame=CGRectMake(pos.x,pos.y,38,38);
    self.button.hidden=self.pending||self.controller.isPictureInPictureActive;
    [host bringSubviewToFront:self.button];
}
- (void)tap:(UIButton *)sender{
    if(self.pending||self.controller.isPictureInPictureActive)return;
    if(![AVPictureInPictureController isPictureInPictureSupported]){
        [self alert:@"Thiết bị hoặc cấu hình ứng dụng hiện không hỗ trợ PiP native."];return;
    }
    UIView *host=self.host;UIWindow *w=ActiveWindow();
    if(!host||!w||!Visible(host,w))return;
    NSUInteger native=0,sample=0;
    AVPlayerLayer *layer=CurrentLayer(host,&native,&sample);
    self.lastNative=native;self.lastSample=sample;
    if(!layer){
        [self alert:[NSString stringWithFormat:@"Không tìm thấy AVPlayerLayer đang sẵn sàng trong Reel này.\nAVPlayerLayer: %lu • SampleBuffer: %lu.\nBản Beta 1 không can thiệp vào bộ giải mã riêng của Facebook.",(unsigned long)native,(unsigned long)sample]];return;
    }
    AVPictureInPictureController *p=[[AVPictureInPictureController alloc]initWithPlayerLayer:layer];
    if(!p){[self alert:@"Không tạo được bộ điều khiển PiP."];return;}
    p.delegate=self;
    self.layer=layer;self.controller=p;self.pending=YES;self.button.hidden=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.18*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        typeof(self) s=weakSelf;if(!s||s.controller!=p)return;
        if(!s.layer||!p.isPictureInPicturePossible){
            s.controller=nil;s.pending=NO;[s tick];
            [s alert:@"iOS chưa cho phép PiP trên lớp video này. Có thể do cấu hình phát nền hoặc trình phát Facebook."];return;
        }
        [p startPictureInPicture];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            typeof(self) strong=weakSelf;if(strong.controller==p&&strong.pending&&!p.isPictureInPictureActive){strong.controller=nil;strong.pending=NO;[strong tick];[strong alert:@"PiP chưa bắt đầu được."];}
        });
    });
}
- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)p{if(p==self.controller){self.pending=NO;[self tick];}}
- (void)pictureInPictureController:(AVPictureInPictureController *)p failedToStartPictureInPictureWithError:(NSError *)error{
    if(p!=self.controller)return;self.pending=NO;self.controller=nil;[self tick];[self alert:[NSString stringWithFormat:@"iOS từ chối PiP (mã %ld).",(long)error.code]];
}
- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)p{if(p==self.controller){self.pending=NO;self.controller=nil;[self tick];}}
- (void)pictureInPictureController:(AVPictureInPictureController *)p restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completionHandler{
    // Restore only if the original Reel is still visible. Do not force navigation.
    completionHandler(self.host.window!=nil&&self.layer!=nil);
}
@end
static LEMReelsPiPManager *gManager;
__attribute__((constructor)) static void LEMPiPBoot(void){
    if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.facebook.Facebook"])return;
    dispatch_async(dispatch_get_main_queue(),^{
        gManager=[LEMReelsPiPManager new];
        NSTimer *timer=[NSTimer timerWithTimeInterval:.8 repeats:YES block:^(__unused NSTimer *t){[gManager tick];}];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
