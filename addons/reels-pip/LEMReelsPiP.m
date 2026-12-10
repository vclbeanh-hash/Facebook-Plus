#import <UIKit/UIKit.h>
#import "LEMProfileLab.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>
#import <stdatomic.h>

// Scoped media session policy for a user-requested inline PiP only.
// Never deny activation/deactivation, calls, recording or interruptions.
static atomic_bool lemPiPAudioPolicy;
static atomic_uint lemAmbientRequests,lemAmbientKept,lemDeactivateRequests;
static BOOL IsAmbient(NSString *category){
    return [category isEqualToString:AVAudioSessionCategoryAmbient]||[category isEqualToString:AVAudioSessionCategorySoloAmbient];
}
static BOOL PreservePlayback(AVAudioSession *audio,NSString *requested){
    if(!atomic_load(&lemPiPAudioPolicy))return NO;
    if(!IsAmbient(requested)){
        if(![requested isEqualToString:AVAudioSessionCategoryPlayback])atomic_store(&lemPiPAudioPolicy,false);
        return NO;
    }
    atomic_fetch_add(&lemAmbientRequests,1);
    if(![audio.category isEqualToString:AVAudioSessionCategoryPlayback])return NO;
    atomic_fetch_add(&lemAmbientKept,1);
    return YES;
}
typedef BOOL (*LEMCategoryIMP)(id,SEL,NSString *,NSError **);
typedef BOOL (*LEMCategoryOptionsIMP)(id,SEL,NSString *,AVAudioSessionCategoryOptions,NSError **);
typedef BOOL (*LEMCategoryModeIMP)(id,SEL,NSString *,NSString *,AVAudioSessionCategoryOptions,NSError **);
typedef BOOL (*LEMActiveIMP)(id,SEL,BOOL,NSError **);
typedef BOOL (*LEMActiveOptionsIMP)(id,SEL,BOOL,AVAudioSessionSetActiveOptions,NSError **);
static LEMCategoryIMP oldCat;
static LEMCategoryOptionsIMP oldCatOpt;
static LEMCategoryModeIMP oldCatMode;
static LEMActiveIMP oldActive;
static LEMActiveOptionsIMP oldActiveOpt;
static BOOL CatGuard(id obj,SEL cmd,NSString *category,NSError **error){
    if(PreservePlayback(obj,category)){if(error)*error=nil;return YES;}
    return oldCat(obj,cmd,category,error);
}
static BOOL CatOptGuard(id obj,SEL cmd,NSString *category,AVAudioSessionCategoryOptions options,NSError **error){
    if(PreservePlayback(obj,category)){if(error)*error=nil;return YES;}
    return oldCatOpt(obj,cmd,category,options,error);
}
static BOOL CatModeGuard(id obj,SEL cmd,NSString *category,NSString *mode,AVAudioSessionCategoryOptions options,NSError **error){
    if(PreservePlayback(obj,category)){if(error)*error=nil;return YES;}
    return oldCatMode(obj,cmd,category,mode,options,error);
}
static BOOL ActiveProbe(id obj,SEL cmd,BOOL active,NSError **error){
    if(!active&&atomic_load(&lemPiPAudioPolicy))atomic_fetch_add(&lemDeactivateRequests,1);
    return oldActive(obj,cmd,active,error);
}
static BOOL ActiveOptProbe(id obj,SEL cmd,BOOL active,AVAudioSessionSetActiveOptions options,NSError **error){
    if(!active&&atomic_load(&lemPiPAudioPolicy))atomic_fetch_add(&lemDeactivateRequests,1);
    return oldActiveOpt(obj,cmd,active,options,error);
}
static IMP InstallAudioMethod(Class cls,SEL sel,IMP replacement,unsigned int argc){
    Method m=class_getInstanceMethod(cls,sel);
    if(!m||method_getNumberOfArguments(m)!=argc)return NULL;
    char ret[16]={0};method_getReturnType(m,ret,sizeof(ret));
    if(ret[0]!='B'&&ret[0]!='c')return NULL;
    IMP previous=method_getImplementation(m);
    if(!previous||previous==replacement)return NULL;
    if(!class_addMethod(cls,sel,replacement,method_getTypeEncoding(m)))method_setImplementation(m,replacement);
    return previous;
}
static void InstallAudioPolicy(void){
    Class cls=AVAudioSession.class;
    oldCat=(LEMCategoryIMP)InstallAudioMethod(cls,@selector(setCategory:error:),(IMP)CatGuard,4);
    oldCatOpt=(LEMCategoryOptionsIMP)InstallAudioMethod(cls,@selector(setCategory:withOptions:error:),(IMP)CatOptGuard,5);
    oldCatMode=(LEMCategoryModeIMP)InstallAudioMethod(cls,@selector(setCategory:mode:options:error:),(IMP)CatModeGuard,6);
    oldActive=(LEMActiveIMP)InstallAudioMethod(cls,@selector(setActive:error:),(IMP)ActiveProbe,4);
    oldActiveOpt=(LEMActiveOptionsIMP)InstallAudioMethod(cls,@selector(setActive:withOptions:error:),(IMP)ActiveOptProbe,5);
}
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
// Reels Pro 2.0 B1: detect only a unique, visible, actively playing native video.
static UIView *NormalVideoHost(UIWindow *w){
    if(!w)return nil;
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithObject:w];
    UIView *found=nil;AVPlayer *owner=nil;NSUInteger count=0;
    while(q.count&&count++<kMaxViews){
        UIView *v=q.lastObject;[q removeLastObject];
        if(v.hidden||v.alpha<.05||[NSStringFromClass(v.class) isEqualToString:@"LEMInlineReelSurface"])continue;
        if([v.layer isKindOfClass:AVPlayerLayer.class]&&Visible(v,w)){
            AVPlayerLayer *layer=(AVPlayerLayer *)v.layer;AVPlayer *p=layer.player;
            CGRect f=CGRectIntersection([v convertRect:v.bounds toView:w],w.bounds);
            if(p.rate>0&&layer.readyForDisplay&&p.currentItem.status==AVPlayerItemStatusReadyToPlay&&f.size.width>=150&&f.size.height>=120){
                if(owner&&owner!=p)return nil;owner=p;found=v;
            }
        }
        [q addObjectsFromArray:v.subviews];
    }
    return found;
}
static NSString *const LEMSpeedKey=@"lem.reels2.speed";
static NSString *const LEMLoopKey=@"lem.reels2.loop";
static NSString *const LEMVolumeKey=@"lem.reels2.volume";
static float LEMSavedSpeed(void){
    float r=[NSUserDefaults.standardUserDefaults floatForKey:LEMSpeedKey];
    return isfinite(r)&&r>=.25&&r<=3?r:1;
}
static float LEMSavedVolume(void){
    id value=[NSUserDefaults.standardUserDefaults objectForKey:LEMVolumeKey];
    return [value isKindOfClass:NSNumber.class]?MAX(0,MIN(1,[value floatValue])):1;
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
// Only the visible Reels controller; no broad runtime scan, URL logging or caching.
static id SafeGet(id object, NSString *name){
    if(!object)return nil;
    SEL sel=NSSelectorFromString(name);
    Method m=class_getInstanceMethod(object_getClass(object),sel);
    if(!m||method_getNumberOfArguments(m)!=2)return nil;
    char t[32]={0};method_getReturnType(m,t,sizeof(t));
    if(t[0]!='@')return nil;
    @try{return ((id(*)(id,SEL))objc_msgSend)(object,sel);}
    @catch(__unused NSException *e){return nil;}
}
static id SafeIvar(id object,const char *name){
    if(!object)return nil;
    Ivar iv=class_getInstanceVariable(object_getClass(object),name);
    if(!iv||!ivar_getTypeEncoding(iv)||ivar_getTypeEncoding(iv)[0]!='@')return nil;
    @try{return object_getIvar(object,iv);}
    @catch(__unused NSException *e){return nil;}
}
static UIViewController *ReelController(UIView *host){
    Class target=NSClassFromString(@"FBVideoHomeUnifiedPlayerViewController");
    if(!target||!host.window)return nil;
    for(UIResponder *r=host;r;r=r.nextResponder)
        if([r isKindOfClass:target])return (UIViewController *)r;
    UIViewController *root=host.window.rootViewController;
    if(!root)return nil;
    NSMutableArray *q=[NSMutableArray arrayWithObject:root];UIViewController *found=nil;
    NSUInteger count=0;
    while(q.count&&count++<150){
        UIViewController *vc=q.lastObject;[q removeLastObject];
        UIView *v=vc.viewIfLoaded;
        if([vc isKindOfClass:target]&&v.window==host.window&&[host isDescendantOfView:v]){
            if(found&&found!=vc)return nil;found=vc;
        }
        [q addObjectsFromArray:vc.childViewControllers];
        if(vc.presentedViewController)[q addObject:vc.presentedViewController];
    }
    return found;
}
static id ReelPlayback(UIView *host,NSString **report){
    UIViewController *vc=ReelController(host);
    id feed=SafeIvar(vc,"_feedViewController");
    id advance=SafeIvar(feed,"_feedAutoAdvanceController");
    id monitor=SafeIvar(advance,"_currentVideoMonitor");
    id playback=SafeGet(monitor,@"activePlaybackController");
    id item=SafeGet(playback,@"currentVideoPlaybackItem");
    if(report)*report=[NSString stringWithFormat:@"VC %@ • Feed %@ • Monitor %@\nPlayback %@ • Item %@",vc?NSStringFromClass(vc.class):@"0",feed?@"YES":@"0",monitor?@"YES":@"0",playback?NSStringFromClass([playback class]):@"0",item?NSStringFromClass([item class]):@"0"];
    return playback;
}
static NSURL *ReelProgressiveURL(id item){
    for(NSString *key in @[@"HDPlaybackURL",@"hdPlaybackURL",@"SDPlaybackURL",@"sdPlaybackURL"]){
        id val=SafeGet(item,key);NSURL *u=nil;
        if([val isKindOfClass:NSURL.class])u=val;
        else if([val isKindOfClass:NSString.class])u=[NSURL URLWithString:val];
        if(![u.scheme.lowercaseString isEqualToString:@"https"]||u.user.length||u.password.length)continue;
        NSString *domain=u.host.lowercaseString;
        if([domain isEqualToString:@"fbcdn.net"]||[domain hasSuffix:@".fbcdn.net"]||[domain isEqualToString:@"facebook.com"]||[domain hasSuffix:@".facebook.com"]||[domain hasSuffix:@".fbsbx.com"])return u;
    }
    return nil;
}
// Own player, never swizzle the Facebook decoder or replace its media item.
@interface LEMInlineReelSurface : UIView
@property(nonatomic,readonly) AVPlayerLayer *videoLayer;
@end
@implementation LEMInlineReelSurface
+ (Class)layerClass{return AVPlayerLayer.class;}
- (AVPlayerLayer *)videoLayer{return (AVPlayerLayer *)self.layer;}
@end
// Learn only an actual callsite argument used by the active Reel controller.
typedef void (*LEMPauseIMP)(id,SEL,id);
static LEMPauseIMP originalPauseCallsite,originalPauseMonitor;
static __weak id learnedPauseOwner;
static Class learnedPauseClass;
static NSUInteger reusedPauseCalls;
static NSString *learnedPauseToken;
static SEL learnedPauseSelector;
static BOOL learnedNilToken;
static NSString *pauseArgumentType=@"chưa quan sát";
static BOOL observingPauseCall;
static __weak id visiblePauseOwner;
static NSUInteger pauseCalls, offMainPauseCalls, matchingPauseCalls, unsupportedPauseArgs;
static NSTimeInterval learnedPauseAt;
static BOOL CompatiblePauseMethod(Method m){
    if(!m||method_getNumberOfArguments(m)!=3)return NO;
    char ret[16]={0},arg[32]={0};
    method_getReturnType(m,ret,sizeof(ret));method_getArgumentType(m,2,arg,sizeof(arg));
    return ret[0]=='v'&&arg[0]=='@';
}
static void ObservePause(id owner,SEL sel,id arg){
    BOOL offMain=!NSThread.isMainThread;
    if(!offMain&&observingPauseCall)return;
    // Snapshot only type metadata and a bounded string/nil token for the exact visible controller.
    NSString *kind=arg?NSStringFromClass([arg class]):@"nil";
    BOOL valid=!arg||([arg isKindOfClass:NSString.class]&&[(NSString *)arg length]<=128);
    BOOL nilToken=arg==nil;
    NSString *token=valid&&arg?[(NSString *)arg copy]:nil;
    __weak id weakOwner=owner;
    void (^record)(void)=^{
        pauseCalls++;if(offMain)offMainPauseCalls++;
        id liveOwner=weakOwner;
        if(!liveOwner||liveOwner!=visiblePauseOwner||
           UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
        matchingPauseCalls++;
        pauseArgumentType=kind;
        if(!valid){unsupportedPauseArgs++;return;}
        // A callsite string is not a retained controller/context object. Keep the exact class and selector.
        // Prefer the direct API when both paths have been observed in this session.
        if(learnedPauseClass==object_getClass(liveOwner)&&learnedPauseSelector==NSSelectorFromString(@"pauseFromCallsite:")&&sel!=learnedPauseSelector&&NSProcessInfo.processInfo.systemUptime-learnedPauseAt<600)return;
        learnedPauseOwner=liveOwner;learnedPauseClass=object_getClass(liveOwner);learnedPauseSelector=sel;
        learnedNilToken=nilToken;learnedPauseToken=token;
        learnedPauseAt=NSProcessInfo.processInfo.systemUptime;
    };
    if(offMain)dispatch_async(dispatch_get_main_queue(),record);else record();
}
static void PauseCallsiteObserver(id owner,SEL sel,id arg){
    @try{ObservePause(owner,sel,arg);}@catch(__unused NSException *e){}
    if(originalPauseCallsite)originalPauseCallsite(owner,sel,arg);
}
static void PauseMonitorObserver(id owner,SEL sel,id arg){
    @try{ObservePause(owner,sel,arg);}@catch(__unused NSException *e){}
    if(originalPauseMonitor)originalPauseMonitor(owner,sel,arg);
}
static void InstallPauseObserver(NSString *name,LEMPauseIMP replacement,LEMPauseIMP *original){
    if(*original)return;
    Class cls=NSClassFromString(@"FBVideoPlaybackController");
    if(!cls)return;
    SEL sel=NSSelectorFromString(name);Method m=class_getInstanceMethod(cls,sel);
    if(!CompatiblePauseMethod(m))return;
    IMP prev=method_getImplementation(m);
    if(!prev||prev==(IMP)replacement)return;
    *original=(LEMPauseIMP)prev;
    if(!class_addMethod(cls,sel,(IMP)replacement,method_getTypeEncoding(m))){
        method_setImplementation(m,(IMP)replacement);
    }
}
static void InstallPauseObservers(void){
    InstallPauseObserver(@"pauseFromCallsite:",PauseCallsiteObserver,&originalPauseCallsite);
    InstallPauseObserver(@"pauseFromMonitorWithCallsite:",PauseMonitorObserver,&originalPauseMonitor);
}
static BOOL CanUseLearnedPause(id playback){
    if(!playback||!learnedPauseSelector||!learnedPauseClass||
       object_getClass(playback)!=learnedPauseClass||
       ![NSStringFromClass(learnedPauseClass) isEqualToString:@"FBVideoPlaybackController"]||
       NSProcessInfo.processInfo.systemUptime-learnedPauseAt>600||
       (!learnedNilToken&&!learnedPauseToken))return NO;
    return CompatiblePauseMethod(class_getInstanceMethod(object_getClass(playback),learnedPauseSelector));
}
static BOOL TryLearnedPause(id playback){
    if(!NSThread.isMainThread||!CanUseLearnedPause(playback))return NO;
    UIWindow *w=ActiveWindow();UIView *host=w?BestReelHost(w):nil;
    if(!host||ReelPlayback(host,NULL)!=playback||visiblePauseOwner!=playback)return NO;
    BOOL reused=playback!=learnedPauseOwner;
    BOOL ok=NO;observingPauseCall=YES;
    @try{((void(*)(id,SEL,id))objc_msgSend)(playback,learnedPauseSelector,learnedPauseToken);ok=YES;}
    @catch(__unused NSException *e){ok=NO;}
    @finally{observingPauseCall=NO;}
    if(ok&&reused)reusedPauseCalls++;
    return ok;
}
static BOOL PauseObject(id object){
    if(!object)return NO;
    if([object isKindOfClass:AVPlayer.class]){[(AVPlayer *)object pause];return YES;}
    for(NSString *name in @[@"pause",@"pausePlayback",@"pauseVideo",@"pauseVideoPlayback"]){
        SEL sel=NSSelectorFromString(name);
        Method m=class_getInstanceMethod(object_getClass(object),sel);
        if(!m||method_getNumberOfArguments(m)!=2)continue;
        char t[32]={0};method_getReturnType(m,t,sizeof(t));
        if(t[0]!='v')continue;
        @try{((void(*)(id,SEL))objc_msgSend)(object,sel);return YES;}
        @catch(__unused NSException *e){return NO;}
    }
    return NO;
}
static BOOL PauseCurrentReel(id playback,UIView *host){
    if(!playback||!host.window)return NO;
    InstallPauseObservers();
    if(PauseObject(playback)||TryLearnedPause(playback))return YES;
    for(NSString *key in @[@"player",@"avPlayer",@"videoPlayer",@"playbackEngine"]){
        id target=SafeGet(playback,key);
        if([target isKindOfClass:AVPlayer.class]){[(AVPlayer *)target pause];return YES;}
    }
    // Only an unambiguous visible, explicitly labelled native Pause control.
    NSMutableArray<UIView *> *q=[NSMutableArray arrayWithObject:host];
    UIControl *candidate=nil;NSUInteger seen=0;
    NSSet *labels=[NSSet setWithArray:@[@"pause",@"pause video",@"pause playback",@"tạm dừng",@"tạm dừng video"]];
    while(q.count&&seen++<1500){
        UIView *v=q.lastObject;[q removeLastObject];
        if(v.hidden||v.alpha<.05)continue;
        if([v isKindOfClass:UIControl.class]&&((UIControl *)v).enabled&&Visible(v,host.window)){
            NSString *label=[v.accessibilityLabel.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(label&&[labels containsObject:label]){
                if(candidate&&candidate!=v)return NO;
                candidate=(UIControl *)v;
            }
        }
        [q addObjectsFromArray:v.subviews];
    }
    return candidate?[candidate accessibilityActivate]:NO;
}
static NSString *PauseDiagnostic(id playback){
    if(!playback)return @"Playback: 0";
    NSMutableOrderedSet<NSString *> *names=[NSMutableOrderedSet orderedSet];
    for(Class c=object_getClass(playback);c&&c!=NSObject.class&&names.count<24;c=class_getSuperclass(c)){
        unsigned int n=0;Method *methods=class_copyMethodList(c,&n);
        for(unsigned int i=0;i<n&&names.count<24;i++){
            NSString *name=NSStringFromSelector(method_getName(methods[i]));
            if([name.lowercaseString containsString:@"pause"]||[name.lowercaseString containsString:@"playbackrate"]){
                const char *type=method_getTypeEncoding(methods[i]);
                [names addObject:[NSString stringWithFormat:@"%@ %s",name,type?:"?"]];
            }
        }
        free(methods);
    }
    return [NSString stringWithFormat:@"Playback %@\nObserver: %@ • Argument type: %@\nCalls: %lu • Off-main: %lu\nMatched: %lu • Unsupported args: %lu\nLearned: %@ • Same owner: %@\nSelector: %@ • Reused: %lu\nPause API: %@",NSStringFromClass([playback class]),(originalPauseCallsite||originalPauseMonitor)?@"YES":@"NO",pauseArgumentType,(unsigned long)pauseCalls,(unsigned long)offMainPauseCalls,(unsigned long)matchingPauseCalls,(unsigned long)unsupportedPauseArgs,CanUseLearnedPause(playback)?@"YES":@"NO",learnedPauseOwner==playback?@"YES":@"NO",learnedPauseSelector?NSStringFromSelector(learnedPauseSelector):@"--",(unsigned long)reusedPauseCalls,names.count?[[names array] componentsJoinedByString:@"\n"]:@"không thấy"];
}
@interface LEMReelsPiPManager : NSObject <AVPictureInPictureControllerDelegate,AVPlayerViewControllerDelegate>
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,weak) UIView *host;
@property(nonatomic,strong) AVPictureInPictureController *controller;
@property(nonatomic,weak) AVPlayerLayer *layer;
@property(nonatomic) BOOL pending;
@property(nonatomic) NSUInteger lastNative;
@property(nonatomic) NSUInteger lastSample;
@property(nonatomic,strong) UIButton *proButton;
@property(nonatomic,strong) UIButton *optionsButton;
@property(nonatomic) BOOL normalVideo;
@property(nonatomic) BOOL loopSeeking;
@property(nonatomic,weak) AVPlayerItem *loopItem;
@property(nonatomic) CGPoint gestureStart;
@property(nonatomic) float gestureVolume;
@property(nonatomic) double gestureTime;
@property(nonatomic,weak) AVPlayerItem *gestureItem;
@property(nonatomic,strong) UIVisualEffectView *panel;
@property(nonatomic,strong) UISlider *seekBar;
@property(nonatomic,strong) UILabel *timeLabel;
@property(nonatomic,strong) UIButton *speedButton;
@property(nonatomic,weak) AVPlayerItem *scrubItem;
@property(nonatomic,weak) AVPlayer *holdPlayer;
@property(nonatomic,weak) AVPlayerItem *holdItem;
@property(nonatomic) float oldRate;
@property(nonatomic) BOOL holding;
@property(nonatomic) BOOL scrubbing;
@property(nonatomic) BOOL holdConsumed;
@property(nonatomic) BOOL expanded;
@property(nonatomic,weak) AVPlayerItem *qualityItem;
@property(nonatomic) double oldBitrate;
@property(nonatomic) double qualityCap;
@property(nonatomic) BOOL qualitySet;
@property(nonatomic,strong) AVPlayerViewController *nativeViewer;
@property(nonatomic) BOOL viewerPiP;
@property(nonatomic,copy) NSString *priorCategory;
@property(nonatomic,copy) NSString *priorMode;
@property(nonatomic) AVAudioSessionCategoryOptions priorOptions;
@property(nonatomic) BOOL changedAudio;
@property(nonatomic,copy) NSString *audioStatus;
@property(nonatomic,copy) NSString *pipStatus;
@property(nonatomic) BOOL triedBackground;
@property(nonatomic) BOOL didStartPiP;
@property(nonatomic) float rateBeforePiP;
@property(nonatomic) BOOL interrupted;
@property(nonatomic,copy) NSString *lastPiPReport;
@property(nonatomic,strong) LEMInlineReelSurface *inlineSurface;
@property(nonatomic,strong) UIView *inlinePlaceholder;
@property(nonatomic,strong) AVPlayer *inlinePlayer;
@property(nonatomic,weak) UIView *inlineHost;
@property(nonatomic,weak) id inlinePlayback;
@property(nonatomic,weak) id inlineOriginalItem;
@property(nonatomic) NSTimeInterval inlineDeadline;
@property(nonatomic) float inlineRateBeforePiP;
@property(nonatomic) BOOL inlineStarted;
@property(nonatomic) BOOL inlineRestoring;
@property(nonatomic,copy) NSString *backgroundReport;
@property(nonatomic) BOOL homeTransition;
@property(nonatomic) BOOL homeAudioChecked;
@property(nonatomic) NSUInteger homeCategoryRepairs;
@property(nonatomic) BOOL audioRepairInProgress;
@property(nonatomic) float homeResumeRate;
@property(nonatomic,weak) AVPlayerItem *homeResumeItem;
@property(nonatomic) BOOL homeResumeAttempted;
@end
@implementation LEMReelsPiPManager
- (void)alert:(NSString *)message{
    UIViewController *p=Presenter(ActiveWindow());
    if(!p||!p.viewIfLoaded.window||p.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Reels Pro • 2.0 B1 (PiP 4.9)" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [p presentViewController:a animated:YES completion:nil];
}
- (AVPlayer *)visiblePlayer{
    UIWindow *w=ActiveWindow();UIView *host=self.host;
    if(!w||!host||!Visible(host,w))return nil;
    NSUInteger native=0,sample=0;
    AVPlayerLayer *layer=CurrentLayer(host,&native,&sample);
    self.lastNative=native;self.lastSample=sample;
    if(layer.player)return layer.player;
    id playback=ReelPlayback(host,NULL);
    id candidate=SafeGet(playback,@"player");
    if(![candidate isKindOfClass:AVPlayer.class])candidate=SafeGet(playback,@"avPlayer");
    if([candidate isKindOfClass:AVPlayer.class]&&((AVPlayer *)candidate).currentItem.status==AVPlayerItemStatusReadyToPlay)return candidate;
    return nil;
}
- (NSString *)timeString:(double)value{
    if(!isfinite(value)||value<0)return @"--:--";
    NSInteger seconds=(NSInteger)MIN(value,359999);
    return [NSString stringWithFormat:@"%02ld:%02ld",(long)(seconds/60),(long)(seconds%60)];
}
- (UIButton *)control:(NSString *)title action:(SEL)action{
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    b.tintColor=UIColor.whiteColor;
    b.backgroundColor=[UIColor.whiteColor colorWithAlphaComponent:.12];
    b.layer.cornerRadius=12;b.clipsToBounds=YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)applyOwnedOptions:(AVPlayer *)p{
    if(!p)return;
    p.volume=LEMSavedVolume();
    SEL sel=NSSelectorFromString(@"setDefaultRate:");
    if([p respondsToSelector:sel]){
        Method m=class_getInstanceMethod(p.class,sel);char arg[16]={0};
        if(m&&method_getNumberOfArguments(m)==3){method_getArgumentType(m,2,arg,sizeof(arg));if(arg[0]=='f')((void(*)(id,SEL,float))objc_msgSend)(p,sel,LEMSavedSpeed());}
    }
}
- (void)repeatOwnedVideo:(NSNotification *)note{
    if(![NSUserDefaults.standardUserDefaults boolForKey:LEMLoopKey]||self.interrupted||self.loopSeeking)return;
    AVPlayer *p=self.inlinePlayer?:self.nativeViewer.player;
    AVPlayerItem *item=p.currentItem;
    if(!p||!item||note.object!=item||item.status!=AVPlayerItemStatusReadyToPlay)return;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:(self.viewerPiP||self.nativeViewer.viewIfLoaded.window!=nil);
    if(!active)return;
    double d=CMTimeGetSeconds(item.duration);if(!isfinite(d)||d<=0)return;
    self.loopSeeking=YES;self.loopItem=item;
    __weak typeof(self) weakSelf=self;__weak AVPlayer *weakPlayer=p;__weak AVPlayerItem *weakItem=item;
    [p seekToTime:kCMTimeZero toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL finished){
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) strong=weakSelf;AVPlayer *player=weakPlayer;AVPlayerItem *same=weakItem;
            if(!strong||strong.loopItem!=same)return;
            strong.loopSeeking=NO;strong.loopItem=nil;
            BOOL stillActive=strong.inlinePlayer?strong.controller.isPictureInPictureActive:(strong.viewerPiP||strong.nativeViewer.viewIfLoaded.window!=nil);
            if(finished&&same&&player.currentItem==same&&player==(strong.inlinePlayer?:strong.nativeViewer.player)&&stillActive&&!strong.interrupted&&[NSUserDefaults.standardUserDefaults boolForKey:LEMLoopKey])
                [player playImmediatelyAtRate:LEMSavedSpeed()];
        });
    }];
}
- (void)options:(UIButton *)sender{
    UIViewController *vc=Presenter(ActiveWindow());if(!vc||vc.presentedViewController)return;
    BOOL loop=[NSUserDefaults.standardUserDefaults boolForKey:LEMLoopKey];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Reels Pro 2.0 • B1" message:[NSString stringWithFormat:@"Tốc độ lưu: %.2g× • Âm lượng: %.0f%%\nLặp video: %@\nÁp dụng cho trình phát riêng và PiP Reels. Video thường: thử nghiệm AVPlayerLayer native.",LEMSavedSpeed(),LEMSavedVolume()*100,loop?@"Bật":@"Tắt"] preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    [a addAction:[UIAlertAction actionWithTitle:@"Tốc độ mặc định" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf defaultSpeedMenu];});}]];
    [a addAction:[UIAlertAction actionWithTitle:loop?@"Tắt lặp video":@"Bật lặp video" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){[NSUserDefaults.standardUserDefaults setBool:!loop forKey:LEMLoopKey];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Âm lượng trình phát riêng" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf volumeMenu];});}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView=sender;a.popoverPresentationController.sourceRect=sender.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)defaultSpeedMenu{
    UIViewController *vc=Presenter(ActiveWindow());if(!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Ghi nhớ tốc độ" message:@"Áp dụng khi mở trình phát riêng hoặc PiP Reels lần tiếp theo." preferredStyle:UIAlertControllerStyleAlert];
    for(NSNumber *n in @[@.5,@.75,@1,@1.25,@1.5,@2,@2.5,@3]){
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@×",n] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){[NSUserDefaults.standardUserDefaults setFloat:n.floatValue forKey:LEMSpeedKey];}]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)volumeMenu{
    UIViewController *vc=Presenter(ActiveWindow());if(!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Âm lượng riêng" message:@"Không thay đổi âm lượng hệ thống." preferredStyle:UIAlertControllerStyleAlert];
    for(NSNumber *n in @[@0,@.25,@.5,@.75,@1]){
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%.0f%%",n.floatValue*100] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){[NSUserDefaults.standardUserDefaults setFloat:n.floatValue forKey:LEMVolumeKey];}]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)panVideoControls:(UIPanGestureRecognizer *)g{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    if(g.state==UIGestureRecognizerStateBegan){
        self.gestureItem=item;self.gestureTime=CMTimeGetSeconds(p.currentTime);self.gestureVolume=p.volume;return;
    }
    if(!item||item!=self.gestureItem)return;
    CGPoint d=[g translationInView:g.view];
    if(g.state==UIGestureRecognizerStateChanged&&fabs(d.y)>fabs(d.x)){
        p.volume=MAX(0,MIN(1,self.gestureVolume-d.y/100));
        self.timeLabel.text=[NSString stringWithFormat:@"Âm lượng %.0f%%",p.volume*100];
    }
    if(g.state==UIGestureRecognizerStateEnded){
        if(fabs(d.x)>=fabs(d.y)&&fabs(d.x)>8){
            double duration=CMTimeGetSeconds(item.duration);
            if(isfinite(duration)&&duration>0&&isfinite(self.gestureTime))
                [p seekToTime:CMTimeMakeWithSeconds(MAX(0,MIN(duration,self.gestureTime+d.x/5)),600)];
        }
        self.gestureItem=nil;[self updatePanel];
    }
    if(g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){self.gestureItem=nil;[self updatePanel];}
}
- (void)restoreQuality{
    AVPlayerItem *item=self.qualityItem;
    if(item&&self.qualitySet&&fabs(item.preferredPeakBitRate-self.qualityCap)<1)
        item.preferredPeakBitRate=self.oldBitrate;
    self.qualityItem=nil;self.qualitySet=NO;
}
- (void)finishHold{
    AVPlayer *p=self.holdPlayer;
    if(self.holding&&p&&p.currentItem==self.holdItem&&fabs(p.rate-2)<.01)p.rate=self.oldRate;
    self.holding=NO;self.holdItem=nil;self.holdPlayer=nil;
}
- (void)closePanel{
    [self finishHold];[self restoreQuality];
    self.scrubbing=NO;self.scrubItem=nil;self.expanded=NO;
    [self.panel removeFromSuperview];
}
- (void)makePanel{
    if(self.panel)return;
    UIVisualEffectView *panel=[[UIVisualEffectView alloc]initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    panel.layer.cornerRadius=20;panel.clipsToBounds=YES;panel.layer.borderWidth=.5;
    panel.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:.35].CGColor;
    panel.contentView.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.15];
    self.timeLabel=[UILabel new];self.timeLabel.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    self.timeLabel.textColor=UIColor.whiteColor;self.timeLabel.textAlignment=NSTextAlignmentCenter;
    self.timeLabel.userInteractionEnabled=YES;
    [self.timeLabel addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(panVideoControls:)]];
    self.seekBar=[UISlider new];self.seekBar.minimumValue=0;self.seekBar.maximumValue=1;
    self.seekBar.minimumTrackTintColor=UIColor.whiteColor;self.seekBar.maximumTrackTintColor=[UIColor.whiteColor colorWithAlphaComponent:.25];
    [self.seekBar addTarget:self action:@selector(seekDown:) forControlEvents:UIControlEventTouchDown];
    [self.seekBar addTarget:self action:@selector(seekChange:) forControlEvents:UIControlEventValueChanged];
    [self.seekBar addTarget:self action:@selector(seekUp:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside];
    [self.seekBar addTarget:self action:@selector(seekCancel:) forControlEvents:UIControlEventTouchCancel];
    [panel.contentView addSubview:self.timeLabel];[panel.contentView addSubview:self.seekBar];
    UIButton *back=[self control:@"−10s" action:@selector(back:)];back.tag=101;
    self.speedButton=[self control:@"1×" action:@selector(speed:)];self.speedButton.tag=102;
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(holdSpeed:)];
    hold.minimumPressDuration=.25;hold.cancelsTouchesInView=YES;[self.speedButton addGestureRecognizer:hold];
    UIButton *forward=[self control:@"+10s" action:@selector(forward:)];forward.tag=103;
    UIButton *quality=[self control:@"Chất lượng" action:@selector(quality:)];quality.tag=104;
    for(UIButton *b in @[back,self.speedButton,forward,quality])[panel.contentView addSubview:b];
    self.panel=panel;
}
- (void)layoutPanel:(CGRect)frame{
    self.panel.frame=frame;
    CGFloat width=frame.size.width;
    self.timeLabel.frame=CGRectMake(10,7,width-20,20);
    self.seekBar.frame=CGRectMake(14,28,width-28,32);
    CGFloat buttonWidth=(width-20-3*6)/4;
    for(NSInteger i=0;i<4;i++)[self.panel.contentView viewWithTag:101+i].frame=CGRectMake(10+i*(buttonWidth+6),66,buttonWidth,34);
}
- (void)updatePanel{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    if(self.holding&&(p!=self.holdPlayer||item!=self.holdItem))[self finishHold];
    if(self.qualityItem&&self.qualityItem!=item)[self restoreQuality];
    if(self.scrubbing&&item!=self.scrubItem){self.scrubbing=NO;self.scrubItem=nil;}
    double duration=item?CMTimeGetSeconds(item.duration):NAN;
    double current=p?CMTimeGetSeconds(p.currentTime):NAN;
    BOOL usable=item&&isfinite(duration)&&duration>0&&isfinite(current);
    self.seekBar.enabled=usable;
    if(!self.scrubbing){
        self.seekBar.value=usable?(float)MAX(0,MIN(1,current/duration)):0;
        self.timeLabel.text=usable?[NSString stringWithFormat:@"%@  /  %@",[self timeString:current],[self timeString:duration]]:@"Trình phát chưa tương thích";
    }
    [self.speedButton setTitle:p?[NSString stringWithFormat:@"%.2g×",p.rate>0?p.rate:1]:@"1×" forState:UIControlStateNormal];
    for(NSInteger i=101;i<=104;i++)((UIButton *)[self.panel.contentView viewWithTag:i]).enabled=p!=nil;
}
- (NSString *)viewerReport{
    AVPlayer *p=self.inlinePlayer?:self.nativeViewer.player;
    AVPlayerItem *item=p.currentItem;
    AVAudioSession *audio=AVAudioSession.sharedInstance;
    id modes=[NSBundle.mainBundle objectForInfoDictionaryKey:@"UIBackgroundModes"];
    BOOL background=[modes isKindOfClass:NSArray.class]&&[modes containsObject:@"audio"];
    return [NSString stringWithFormat:@"2.0 B1 (PiP 4.9)\nPiP supported: %@ • Background audio: %@\nDelegate: %@\nAudio: %@ / %@\nItem: %ld • TimeControl: %ld • Rate: %.2f\nBuffer empty: %@ • likelyToKeepUp: %@\nError: %@ / %ld\nInterrupted: %@\nAudio guard: %u/%u • Deactivate: %u\n%@",
        [AVPictureInPictureController isPictureInPictureSupported]?@"YES":@"NO",background?@"YES":@"NO",self.pipStatus?:@"--",self.audioStatus?:@"--",audio.category,(long)item.status,(long)p.timeControlStatus,p.rate,item.isPlaybackBufferEmpty?@"YES":@"NO",item.isPlaybackLikelyToKeepUp?@"YES":@"NO",item.error.domain?:p.error.domain?:@"--",(long)(item.error?:p.error).code,self.interrupted?@"YES":@"NO",atomic_load(&lemAmbientKept),atomic_load(&lemAmbientRequests),atomic_load(&lemDeactivateRequests),self.backgroundReport?:@"Home: chưa thử"];
}
- (void)showPiPReport:(UILongPressGestureRecognizer *)gesture{
    if(gesture.state!=UIGestureRecognizerStateBegan)return;
    [self alert:(self.nativeViewer||self.inlinePlayer)?[self viewerReport]:self.lastPiPReport?:@"2.0 B1 (PiP 4.9): chưa thử PiP."];
}
- (void)prepareViewerAudio{
    AVAudioSession *audio=AVAudioSession.sharedInstance;
    self.audioStatus=@"Chưa thiết lập";
    self.changedAudio=NO;
    if([audio.category isEqualToString:AVAudioSessionCategoryPlayAndRecord]||[audio.category isEqualToString:AVAudioSessionCategoryRecord]){
        self.audioStatus=@"Phiên thu âm/đàm thoại đang dùng; không thay đổi";return;
    }
    self.priorCategory=audio.category;self.priorMode=audio.mode;self.priorOptions=audio.categoryOptions;
    NSError *error=nil;
    if(![audio.category isEqualToString:AVAudioSessionCategoryPlayback]){
        if(![audio setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeMoviePlayback options:0 error:&error]){
            self.audioStatus=[NSString stringWithFormat:@"Category lỗi %ld",(long)error.code];return;
        }
        self.changedAudio=YES;
    }
    self.audioStatus=[audio setActive:YES error:&error]?@"Playback OK":[NSString stringWithFormat:@"Activate lỗi %ld",(long)error.code];
}
- (BOOL)recheckPiPAudio{
    if(self.interrupted)return NO;
    AVAudioSession *audio=AVAudioSession.sharedInstance;
    NSString *category=audio.category;
    NSError *error=nil;
    // One transition-time correction, only for our explicitly requested player.
    // Never override recording, calls or other audio categories.
    if([category isEqualToString:AVAudioSessionCategoryAmbient]||
       [category isEqualToString:AVAudioSessionCategorySoloAmbient]){
        NSString *priorMode=audio.mode;
        AVAudioSessionCategoryOptions priorOptions=audio.categoryOptions;
        if(![audio setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeMoviePlayback options:0 error:&error]){
            self.audioStatus=[NSString stringWithFormat:@"PiP category lỗi %ld",(long)error.code];return NO;
        }
        if(!self.changedAudio){self.priorCategory=category;self.priorMode=priorMode;self.priorOptions=priorOptions;}
        self.changedAudio=YES;
    }else if(![category isEqualToString:AVAudioSessionCategoryPlayback]){
        self.audioStatus=@"PiP audio: giữ phiên khác của ứng dụng";return NO;
    }
    BOOL active=[audio setActive:YES error:&error];
    self.audioStatus=active?@"PiP Playback OK":[NSString stringWithFormat:@"PiP activate lỗi %ld",(long)error.code];
    return active;
}
- (void)restoreViewerAudio{
    AVAudioSession *audio=AVAudioSession.sharedInstance;
    if(self.changedAudio&&self.priorCategory&&[audio.category isEqualToString:AVAudioSessionCategoryPlayback]&&[audio.mode isEqualToString:AVAudioSessionModeMoviePlayback]&&audio.categoryOptions==0){
        [audio setCategory:self.priorCategory mode:self.priorMode?:AVAudioSessionModeDefault options:self.priorOptions error:NULL];
    }
    self.changedAudio=NO;self.priorCategory=nil;self.priorMode=nil;
}
- (void)appendHomeStage:(NSString *)stage{
    AVPlayer *player=self.inlinePlayer?:self.nativeViewer.player;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:self.viewerPiP;
    NSString *line=[NSString stringWithFormat:@"%@: PiP %@ • rate %.2f • %@ • source %@",
        stage,active?@"YES":@"NO",player.rate,AVAudioSession.sharedInstance.category,
        self.inlinePlayer?(self.inlineSurface.window?@"attached":@"detached"):@"native"];
    NSString *old=self.backgroundReport?:@"";
    if(old.length>1000)old=[old substringFromIndex:old.length-1000];
    self.backgroundReport=old.length?[old stringByAppendingFormat:@"\n%@",line]:line;
}
- (void)audioCategoryChanged:(NSNotification *)note{
    if([note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue]!=AVAudioSessionRouteChangeReasonCategoryChange)return;
    AVPlayer *player=self.inlinePlayer?:self.nativeViewer.player;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:self.viewerPiP;
    if(!player||!active||self.interrupted||self.audioRepairInProgress)return;
    NSString *category=AVAudioSession.sharedInstance.category;
    if(![category isEqualToString:AVAudioSessionCategoryAmbient]&&![category isEqualToString:AVAudioSessionCategorySoloAmbient])return;
    // Limit repairs to two per explicitly requested PiP session. Never force play.
    if(self.homeCategoryRepairs>=2)return;
    self.homeCategoryRepairs++;
    self.audioRepairInProgress=YES;
    [self appendHomeStage:@"Category changed"];
    [self recheckPiPAudio];
    [self appendHomeStage:@"Category repair"];
    self.audioRepairInProgress=NO;
    self.lastPiPReport=[self viewerReport];
}
- (void)viewerWillResign{
    [self closePanel];
    AVPlayer *player=self.inlinePlayer?:self.nativeViewer.player;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:self.viewerPiP;
    if(!player||!active)return;
    self.homeTransition=YES;self.homeAudioChecked=NO;
    self.homeResumeRate=player.rate>0?player.rate:0;
    self.homeResumeItem=player.currentItem;
    self.homeResumeAttempted=NO;
    [self appendHomeStage:@"Resign"];
    // Preserve the active PiP session even when paused; never force playback.
    if(!self.interrupted){
        self.homeAudioChecked=[self recheckPiPAudio];
        [self appendHomeStage:@"Resign audio"];
    }
    self.lastPiPReport=[self viewerReport];
}
- (void)resumeHomePlaybackOnce{
    // Only a transition from active playback to paused state on the same owned item.
    AVPlayer *player=self.inlinePlayer?:self.nativeViewer.player;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:self.viewerPiP;
    if(!self.homeTransition||self.homeResumeAttempted||!player||!active||self.interrupted||
       UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground||
       self.homeResumeRate<=0||!self.homeResumeItem||player.currentItem!=self.homeResumeItem)return;
    self.homeResumeAttempted=YES;
    if(player.timeControlStatus!=AVPlayerTimeControlStatusPaused||player.rate!=0)return;
    AVPlayerItem *item=player.currentItem;
    double d=CMTimeGetSeconds(item.duration),t=CMTimeGetSeconds(player.currentTime);
    if(item.status!=AVPlayerItemStatusReadyToPlay||!isfinite(t)||t<0||(isfinite(d)&&t>=d-.15))return;
    if(![self recheckPiPAudio])return;
    [player playImmediatelyAtRate:self.homeResumeRate];
    [self appendHomeStage:@"Home resume once"];
    self.lastPiPReport=[self viewerReport];
}
- (void)viewerBackground{
    AVPlayer *player=self.inlinePlayer?:self.nativeViewer.player;
    BOOL active=self.inlinePlayer?self.controller.isPictureInPictureActive:self.viewerPiP;
    if(player&&(active||self.homeTransition)){
        [self appendHomeStage:@"Background"];
        if(active&&!self.interrupted&&
           (!self.homeAudioChecked||![AVAudioSession.sharedInstance.category isEqualToString:AVAudioSessionCategoryPlayback])){
            [self recheckPiPAudio];
            [self appendHomeStage:@"Background audio"];
        }
        self.lastPiPReport=[self viewerReport];
        // One attempt only, immediately in the background transition callback.
        if(active)[self resumeHomePlaybackOnce];
    }
    if(self.nativeViewer&&self.nativeViewer.player.rate>0){self.triedBackground=YES;self.didStartPiP=self.viewerPiP;}
}
- (void)viewerForeground{
    if(self.homeTransition){
        if(self.inlinePlayer||self.nativeViewer){[self appendHomeStage:@"Foreground"];self.lastPiPReport=[self viewerReport];}
        self.homeTransition=NO;self.homeAudioChecked=NO;
        self.homeResumeRate=0;self.homeResumeItem=nil;self.homeResumeAttempted=YES;
    }
    if(!self.triedBackground)return;
    self.triedBackground=NO;
    if(self.didStartPiP||self.viewerPiP||!self.nativeViewer)return;
    [self alert:[self viewerReport]];
}
- (void)openNativeViewer{
    UIView *host=self.host;UIWindow *w=ActiveWindow();
    if(!host||!w||!Visible(host,w)||self.nativeViewer)return;
    NSString *report=nil;id playback=ReelPlayback(host,&report);
    id item=SafeGet(playback,@"currentVideoPlaybackItem");
    NSURL *url=ReelProgressiveURL(item);
    if(!url){[self alert:[NSString stringWithFormat:@"Không có luồng HD/SD trực tiếp tương thích. Không giải mã DASH hoặc nội dung bảo vệ.\n%@",report?:@""]];return;}
    UIViewController *vc=Presenter(w);
    if(!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Mở Reel bằng trình phát iOS?" message:@"Video mở trong trình phát riêng, không tiếp nối chính xác vị trí cũ. Dùng nút Play, tua, tốc độ và PiP của iOS. Nếu âm thanh Facebook vẫn phát, đóng trình phát và tạm dừng Reel trước khi thử lại." preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf=self;__weak id weakItem=item;
    [a addAction:[UIAlertAction actionWithTitle:@"Mở trình phát" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        typeof(self) strong=weakSelf;UIView *active=strong.host;
        id live=SafeGet(ReelPlayback(active,NULL),@"currentVideoPlaybackItem");
        if(!strong||!weakItem||live!=weakItem){[strong alert:@"Reel đã thay đổi. Mở lại PRO trên video hiện tại."];return;}
        NSURL *fresh=ReelProgressiveURL(live);if(!fresh)return;
        UIViewController *presenter=Presenter(ActiveWindow());if(!presenter||presenter.presentedViewController)return;
        [strong closePanel];
        AVPlayerViewController *viewer=[AVPlayerViewController new];
        viewer.player=[AVPlayer playerWithURL:fresh];
        [strong applyOwnedOptions:viewer.player];
        viewer.player.automaticallyWaitsToMinimizeStalling=YES;
        if([viewer.player respondsToSelector:@selector(setAudiovisualBackgroundPlaybackPolicy:)])viewer.player.audiovisualBackgroundPlaybackPolicy=AVPlayerAudiovisualBackgroundPlaybackPolicyContinuesIfPossible;
        strong.backgroundReport=nil;strong.homeCategoryRepairs=0;strong.audioRepairInProgress=NO;
        strong.rateBeforePiP=0;strong.interrupted=NO;
        viewer.allowsPictureInPicturePlayback=YES;
        viewer.canStartPictureInPictureAutomaticallyFromInline=YES;
        strong.pipStatus=@"Chưa nhận delegate";strong.triedBackground=NO;strong.didStartPiP=NO;
        [strong prepareViewerAudio];
        viewer.showsPlaybackControls=YES;
        viewer.modalPresentationStyle=UIModalPresentationFullScreen;
        viewer.delegate=strong;
        if(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion>=16 && [viewer respondsToSelector:@selector(setSpeeds:)] && NSClassFromString(@"AVPlaybackSpeed")){
            NSMutableArray *speeds=[NSMutableArray new];
            for(NSNumber *n in @[@.25,@.5,@.75,@1,@1.25,@1.5,@2,@2.5,@3])
                [speeds addObject:[[AVPlaybackSpeed alloc]initWithRate:n.floatValue localizedName:[NSString stringWithFormat:@"%@ lần",n]]];
            viewer.speeds=speeds;
        }
        strong.nativeViewer=viewer;
        // Start only on explicit play; the system manages audio and PiP.
        [presenter presentViewController:viewer animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)playerViewControllerWillStartPictureInPicture:(AVPlayerViewController *)vc{
    if(vc!=self.nativeViewer)return;
    self.viewerPiP=YES;self.pipStatus=@"WillStart";
    self.rateBeforePiP=vc.player.rate;
    self.interrupted=NO;
}
- (void)playerViewControllerDidStartPictureInPicture:(AVPlayerViewController *)vc{
    if(vc!=self.nativeViewer)return;
    self.viewerPiP=YES;self.didStartPiP=YES;self.pipStatus=@"Native DidStart";
    AVPlayer *player=vc.player;AVPlayerItem *item=player.currentItem;
    BOOL audioOK=[self recheckPiPAudio];
    if(audioOK&&self.rateBeforePiP>0&&!self.interrupted&&item.status==AVPlayerItemStatusReadyToPlay&&
        player.timeControlStatus==AVPlayerTimeControlStatusPaused){
        double d=CMTimeGetSeconds(item.duration),t=CMTimeGetSeconds(player.currentTime);
        if(isfinite(t)&&(!isfinite(d)||t<d-.15)){
            [player playImmediatelyAtRate:self.rateBeforePiP];
            self.pipStatus=@"Native DidStart / resume once";
        }
    }
    self.lastPiPReport=[self viewerReport];
}
- (void)playerViewController:(AVPlayerViewController *)vc failedToStartPictureInPictureWithError:(NSError *)error{if(vc==self.nativeViewer){self.viewerPiP=NO;self.didStartPiP=NO;self.pipStatus=[NSString stringWithFormat:@"%@ / %ld",error.domain,(long)error.code];self.lastPiPReport=[self viewerReport];}}
- (void)playerViewControllerDidStopPictureInPicture:(AVPlayerViewController *)vc{if(vc==self.nativeViewer){self.lastPiPReport=[self viewerReport];self.viewerPiP=NO;if(!vc.presentingViewController){[vc.player pause];self.nativeViewer=nil;[self restoreViewerAudio];}}}
- (void)playerViewController:(AVPlayerViewController *)vc restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completionHandler{
    if(vc!=self.nativeViewer){completionHandler(NO);return;}
    if(vc.presentingViewController){completionHandler(YES);return;}
    UIViewController *p=Presenter(ActiveWindow());
    if(!p||p.presentedViewController){completionHandler(NO);return;}
    [p presentViewController:vc animated:YES completion:^{completionHandler(YES);}];
}
- (void)toggle:(UIButton *)sender{
    if(self.expanded){[self closePanel];return;}
    if(![self visiblePlayer]){
        if(self.normalVideo){[self alert:@"Video thường chưa có trình phát native tương thích."];return;}
        [self openNativeViewer];return;
    }
    self.expanded=YES;[self makePanel];[self tick];
}
- (void)seekDown:(UISlider *)slider{
    self.scrubItem=[self visiblePlayer].currentItem;self.scrubbing=self.scrubItem!=nil;
}
- (void)seekChange:(UISlider *)slider{
    if(!self.scrubbing)return;
    double d=CMTimeGetSeconds(self.scrubItem.duration);
    if(isfinite(d)&&d>0)self.timeLabel.text=[NSString stringWithFormat:@"%@  /  %@",[self timeString:slider.value*d],[self timeString:d]];
}
- (void)seekCancel:(UISlider *)slider{self.scrubbing=NO;self.scrubItem=nil;[self updatePanel];}
- (void)seekUp:(UISlider *)slider{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    if(self.scrubbing&&item&&item==self.scrubItem){
        double d=CMTimeGetSeconds(item.duration);
        if(isfinite(d)&&d>0)[p seekToTime:CMTimeMakeWithSeconds(slider.value*d,600) toleranceBefore:CMTimeMakeWithSeconds(.15,600) toleranceAfter:CMTimeMakeWithSeconds(.15,600)];
    }
    [self seekCancel:slider];
}
- (void)skip:(double)delta{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    if(!item)return;
    double d=CMTimeGetSeconds(item.duration),t=CMTimeGetSeconds(p.currentTime);
    if(!isfinite(d)||d<=0||!isfinite(t))return;
    [p seekToTime:CMTimeMakeWithSeconds(MAX(0,MIN(d,t+delta)),600) toleranceBefore:CMTimeMakeWithSeconds(.15,600) toleranceAfter:CMTimeMakeWithSeconds(.15,600)];
}
- (void)back:(UIButton *)sender{[self skip:-10];}
- (void)forward:(UIButton *)sender{[self skip:10];}
- (void)holdSpeed:(UILongPressGestureRecognizer *)gesture{
    if(gesture.state==UIGestureRecognizerStateBegan){
        AVPlayer *p=[self visiblePlayer];if(!p.currentItem||p.rate<=0)return;
        self.holdPlayer=p;self.holdItem=p.currentItem;self.oldRate=p.rate;self.holding=YES;p.rate=2;
    }else if(gesture.state==UIGestureRecognizerStateEnded||gesture.state==UIGestureRecognizerStateCancelled||gesture.state==UIGestureRecognizerStateFailed){[self finishHold];}
}
- (void)speed:(UIButton *)sender{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    UIViewController *vc=Presenter(ActiveWindow());
    if(!item||!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Tốc độ phát" message:@"Giữ nút tốc độ để phát tạm 2×." preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;__weak AVPlayerItem *weakItem=item;
    for(NSNumber *v in @[@.25,@.5,@.75,@1,@1.25,@1.5,@2,@2.5,@3]){
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@×",v] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
            AVPlayer *active=[weakSelf visiblePlayer];if(weakItem&&active.currentItem==weakItem)active.rate=v.floatValue;
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView=sender;a.popoverPresentationController.sourceRect=sender.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)quality:(UIButton *)sender{
    AVPlayer *p=[self visiblePlayer];AVPlayerItem *item=p.currentItem;
    UIViewController *vc=Presenter(ActiveWindow());if(!item||!vc||vc.presentedViewController)return;
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Giới hạn bitrate" message:@"Chỉ là gợi ý cho trình phát thích ứng, không ép độ phân giải." preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;__weak AVPlayerItem *weakItem=item;
    NSArray *labels=@[@"Tự động",@"Tiết kiệm (1 Mbps)",@"Cân bằng (3 Mbps)",@"Ưu tiên cao (8 Mbps)"];
    NSArray *rates=@[@0,@1000000,@3000000,@8000000];
    for(NSUInteger i=0;i<labels.count;i++){
        NSNumber *rate=rates[i];
        [a addAction:[UIAlertAction actionWithTitle:labels[i] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
            typeof(self) strong=weakSelf;
            AVPlayer *active=[strong visiblePlayer];if(!strong||!weakItem||active.currentItem!=weakItem)return;
            [strong restoreQuality];strong.qualityItem=weakItem;strong.oldBitrate=weakItem.preferredPeakBitRate;
            strong.qualityCap=rate.doubleValue;strong.qualitySet=YES;weakItem.preferredPeakBitRate=strong.qualityCap;
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView=sender;a.popoverPresentationController.sourceRect=sender.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}
- (void)tick{
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    if(self.inlinePlayer&&self.controller){if(self.controller.isPictureInPictureActive){self.lastPiPReport=[self viewerReport];}if(self.pending)return;}
    if(self.nativeViewer){if(self.viewerPiP){self.lastPiPReport=[self viewerReport];return;}if(self.nativeViewer.presentingViewController||self.nativeViewer.viewIfLoaded.window)return;[self.nativeViewer.player pause];self.nativeViewer=nil;[self restoreViewerAudio];}
    UIWindow *w=ActiveWindow();
    UIView *reel=w?BestReelHost(w):nil;
    UIView *host=reel;
    // Never replace the proven Reels path or infer a private regular-video decoder.
    if(!host&&!self.inlinePlayer&&!self.controller)host=NormalVideoHost(w);
    self.normalVideo=host!=nil&&reel==nil;
    visiblePauseOwner=reel?ReelPlayback(reel,NULL):nil;
    if(!host){[self closePanel];[self.button removeFromSuperview];[self.proButton removeFromSuperview];[self.optionsButton removeFromSuperview];self.host=nil;return;}
    if(self.host&&self.host!=host)[self closePanel];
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
    if(!self.proButton){self.proButton=[self control:@"PRO" action:@selector(toggle:)];self.proButton.accessibilityLabel=@"Reels Pro điều khiển video";UILongPressGestureRecognizer *report=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(showPiPReport:)];report.minimumPressDuration=.6;[self.proButton addGestureRecognizer:report];}
    if(self.proButton.superview!=host){[self.proButton removeFromSuperview];[host addSubview:self.proButton];}
    self.proButton.frame=CGRectMake(pos.x+44,pos.y,48,38);
    self.proButton.hidden=self.button.hidden;
    if(!self.optionsButton){self.optionsButton=[self control:@"2.0" action:@selector(options:)];self.optionsButton.accessibilityLabel=@"Reels Pro 2.0 tùy chọn";}
    if(self.optionsButton.superview!=host){[self.optionsButton removeFromSuperview];[host addSubview:self.optionsButton];}
    self.optionsButton.frame=CGRectMake(pos.x+98,pos.y,42,38);self.optionsButton.hidden=self.button.hidden;
    [host bringSubviewToFront:self.optionsButton];
    if(self.expanded&&!self.button.hidden){
        CGFloat width=MIN(330,visible.size.width-28);
        if(width<180){[self closePanel];return;}
        if(self.panel.superview!=host){[self.panel removeFromSuperview];[host addSubview:self.panel];}
        [self layoutPanel:CGRectMake(pos.x,pos.y+46,width,110)];
        [host bringSubviewToFront:self.panel];[self updatePanel];
    }else [self.panel removeFromSuperview];
    [host bringSubviewToFront:self.proButton];
}
- (void)clearInline{
    if(!self.inlinePlayer&&!self.inlineSurface)return;
    self.lastPiPReport=[self viewerReport];
    atomic_store(&lemPiPAudioPolicy,false);
    self.loopSeeking=NO;self.loopItem=nil;
    [self.inlinePlayer pause];
    self.inlineSurface.videoLayer.player=nil;
    [self.inlinePlaceholder removeFromSuperview];
    [self.inlineSurface removeFromSuperview];
    self.inlinePlaceholder=nil;self.inlineSurface=nil;self.inlinePlayer=nil;
    self.inlineHost=nil;self.inlinePlayback=nil;self.inlineOriginalItem=nil;
    self.inlineStarted=NO;self.inlineRestoring=NO;
    [self restoreViewerAudio];
}
- (void)failInline:(NSString *)message{
    self.pipStatus=message;
    self.pending=NO;self.controller=nil;self.layer=nil;
    [self clearInline];[self tick];[self alert:message];
}
- (void)waitForInlinePiP:(AVPictureInPictureController *)p{
    if(p!=self.controller||!self.pending||!self.inlinePlayer)return;
    UIView *host=self.inlineHost;
    id live=ReelPlayback(host,NULL);
    id item=SafeGet(live,@"currentVideoPlaybackItem");
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive||
       !host.window||host!=BestReelHost(host.window)||live!=self.inlinePlayback||
       !item||item!=self.inlineOriginalItem){
        [self failInline:@"Reel đã thay đổi hoặc ứng dụng rời màn hình trước khi PiP sẵn sàng."];return;
    }
    if(self.inlinePlayer.currentItem.status==AVPlayerItemStatusFailed){
        [self failInline:[NSString stringWithFormat:@"Không phát được Reel (%@ / %ld).",self.inlinePlayer.currentItem.error.domain?:@"AVPlayer",(long)self.inlinePlayer.currentItem.error.code]];return;
    }
    if(self.inlinePlayer.currentItem.status==AVPlayerItemStatusReadyToPlay&&
       self.inlineSurface.videoLayer.readyForDisplay&&p.isPictureInPicturePossible){
        self.inlineRateBeforePiP=self.inlinePlayer.rate>0?self.inlinePlayer.rate:1;
        [p startPictureInPicture];
        __weak typeof(self) weakSelf=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            typeof(self) strong=weakSelf;
            if(strong.controller==p&&strong.pending&&!p.isPictureInPictureActive)
                [strong failInline:@"iOS chưa khởi động được cửa sổ nổi."];
        });
        return;
    }
    if(NSProcessInfo.processInfo.systemUptime>=self.inlineDeadline){
        [self failInline:@"Video hoặc PiP chưa sẵn sàng. Giữ PRO để xem trạng thái."];return;
    }
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.25*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf waitForInlinePiP:p];});
}
- (void)startInlineForHost:(UIView *)host playback:(id)playback item:(id)item{
    UIWindow *w=ActiveWindow();
    if(self.pending||self.controller||self.inlinePlayer||self.nativeViewer||
       !host||!w||!Visible(host,w)||host!=BestReelHost(w)||
       ReelPlayback(host,NULL)!=playback||SafeGet(playback,@"currentVideoPlaybackItem")!=item)return;
    NSURL *url=ReelProgressiveURL(item);
    UIView *overlay=nil;
    for(UIView *v in host.subviews)
        if([NSStringFromClass(v.class) containsString:@"ShortsViewerOverlay"]){overlay=v;break;}
    if(!url||!overlay){[self alert:@"Không có luồng video trực tiếp hoặc vùng Reel tương thích. Dùng PRO để mở trình phát riêng."];return;}
    [self closePanel];
    self.pipStatus=@"Inline chuẩn bị";self.interrupted=NO;self.inlineRateBeforePiP=0;
    self.lastPiPReport=@"2.0 B1 (PiP 4.9) • Direct PiP: đang mở luồng video.";
    [self prepareViewerAudio];
    self.inlinePlayer=[AVPlayer playerWithURL:url];
    [self applyOwnedOptions:self.inlinePlayer];
    self.inlinePlayer.automaticallyWaitsToMinimizeStalling=YES;
    if([self.inlinePlayer respondsToSelector:@selector(setAudiovisualBackgroundPlaybackPolicy:)])self.inlinePlayer.audiovisualBackgroundPlaybackPolicy=AVPlayerAudiovisualBackgroundPlaybackPolicyContinuesIfPossible;
    self.backgroundReport=nil;self.homeTransition=NO;self.homeAudioChecked=NO;self.homeCategoryRepairs=0;self.audioRepairInProgress=NO;
    self.inlineHost=host;self.inlinePlayback=playback;self.inlineOriginalItem=item;
    LEMInlineReelSurface *surface=[[LEMInlineReelSurface alloc]initWithFrame:host.bounds];
    surface.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    surface.backgroundColor=UIColor.blackColor;surface.userInteractionEnabled=NO;
    surface.videoLayer.videoGravity=AVLayerVideoGravityResizeAspect;
    surface.videoLayer.player=self.inlinePlayer;self.inlineSurface=surface;
    // Only cover video, below the known Reel overlay so native actions remain accessible.
    [host insertSubview:surface belowSubview:overlay];
    // AVPlayerLayer already renders the system PiP placeholder. No duplicate overlay.
    AVPictureInPictureController *p=[[AVPictureInPictureController alloc]initWithPlayerLayer:surface.videoLayer];
    if(!p){[self failInline:@"Không tạo được PiP native."];return;}
    p.delegate=self;p.canStartPictureInPictureAutomaticallyFromInline=YES;
    self.controller=p;self.layer=surface.videoLayer;self.pending=YES;
    self.inlineDeadline=NSProcessInfo.processInfo.systemUptime+12;
    self.button.hidden=YES;self.proButton.hidden=YES;
    [self.inlinePlayer playImmediatelyAtRate:LEMSavedSpeed()];[self waitForInlinePiP:p];
}
- (void)openInlinePiP{
    self.lastPiPReport=@"2.0 B1 (PiP 4.9) • Direct PiP: đã nhấn nút, chưa mở player.";
    UIView *host=self.host;UIWindow *w=ActiveWindow();
    NSString *report=nil;id playback=ReelPlayback(host,&report);
    id item=SafeGet(playback,@"currentVideoPlaybackItem");
    if(!w||!host||!Visible(host,w)||!ReelProgressiveURL(item)){
        [self alert:[NSString stringWithFormat:@"Không có luồng HD/SD tương thích.\n%@",report?:@""]];return;
    }
    visiblePauseOwner=playback;
    if(PauseCurrentReel(playback,host)){
        [self startInlineForHost:host playback:playback item:item];return;
    }
    self.lastPiPReport=[NSString stringWithFormat:@"2.0 B1 (PiP 4.9) • Chưa có callsite tương thích trong phiên này. Lướt sang Reel khác hoặc tạm dừng một lần rồi thử lại.\n%@",PauseDiagnostic(playback)];
    [self alert:self.lastPiPReport];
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
        if(self.normalVideo){[self alert:@"Video thường chưa có AVPlayerLayer tương thích. Dùng UI Inspector để báo cáo."];return;}
        [self openInlinePiP];return;
    }
    [self closePanel];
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
- (void)pictureInPictureControllerWillStartPictureInPicture:(AVPictureInPictureController *)p{
    if(p==self.controller&&self.inlinePlayer){if(self.inlinePlayer.rate>0)self.inlineRateBeforePiP=self.inlinePlayer.rate;self.pipStatus=@"Inline WillStart";}
}
- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)p{
    if(p!=self.controller)return;
    self.pending=NO;
    if(self.inlinePlayer){
        self.inlineStarted=YES;self.inlinePlaceholder.hidden=NO;self.pipStatus=@"Inline DidStart";
        atomic_store(&lemAmbientRequests,0);atomic_store(&lemAmbientKept,0);atomic_store(&lemDeactivateRequests,0);
        AVPlayer *player=self.inlinePlayer;
        BOOL audioOK=[self recheckPiPAudio];
        atomic_store(&lemPiPAudioPolicy,audioOK&&!self.interrupted);
        if(audioOK&&self.inlineRateBeforePiP>0&&!self.interrupted&&player.currentItem.status==AVPlayerItemStatusReadyToPlay&&player.timeControlStatus==AVPlayerTimeControlStatusPaused){
            double d=CMTimeGetSeconds(player.currentItem.duration),t=CMTimeGetSeconds(player.currentTime);
            if(isfinite(t)&&(!isfinite(d)||t<d-.15))[player playImmediatelyAtRate:self.inlineRateBeforePiP];
        }
        self.lastPiPReport=[self viewerReport];
    }
    [self tick];
}
- (void)pictureInPictureController:(AVPictureInPictureController *)p failedToStartPictureInPictureWithError:(NSError *)error{
    if(p!=self.controller)return;
    if(self.inlinePlayer){[self failInline:[NSString stringWithFormat:@"Inline PiP lỗi %@ / %ld",error.domain,(long)error.code]];return;}
    self.pending=NO;self.controller=nil;[self tick];[self alert:[NSString stringWithFormat:@"iOS từ chối PiP (mã %ld).",(long)error.code]];
}
- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)p{if(p==self.controller){self.pipStatus=@"Inline DidStop";if(self.inlinePlayer)[self appendHomeStage:@"DidStop"];self.pending=NO;self.controller=nil;self.layer=nil;[self clearInline];[self tick];}}
- (void)pictureInPictureController:(AVPictureInPictureController *)p restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completionHandler{
    // Restore only if the original Reel is still visible. Do not force navigation.
    if(self.inlinePlayer){UIView *host=self.inlineHost;BOOL visible=host.window&&host==BestReelHost(host.window);completionHandler(visible);return;}
    completionHandler(self.host.window!=nil&&self.layer!=nil);
}
@end
static LEMReelsPiPManager *gManager;
__attribute__((constructor)) static void LEMPiPBoot(void){
    if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.facebook.Facebook"])return;
    dispatch_async(dispatch_get_main_queue(),^{
        gManager=[LEMReelsPiPManager new];
        LEMProfileLabStart();
        [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[gManager repeatOwnedVideo:n];}];
        InstallAudioPolicy();
        InstallPauseObservers();
        NSTimer *timer=[NSTimer timerWithTimeInterval:.8 repeats:YES block:^(__unused NSTimer *t){InstallPauseObservers();[gManager tick];}];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){[gManager viewerWillResign];}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){[gManager viewerBackground];}];
        [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[gManager audioCategoryChanged:n];}];
        [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){if([n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue]==AVAudioSessionInterruptionTypeBegan&&(gManager.nativeViewer||gManager.inlinePlayer)){atomic_store(&lemPiPAudioPolicy,false);gManager.interrupted=YES;gManager.lastPiPReport=[gManager viewerReport];}}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{[gManager viewerForeground];});}];
    });
}
