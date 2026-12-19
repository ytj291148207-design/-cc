// PCWCaptureAgent.m — injected into UIKit apps by the jailbreak tweak.
// The CC tile runs in SpringBoard; this agent captures from the foreground app,
// stitches in-process, then asks PhotoKit Add Only to save the result.
#import <UIKit/UIKit.h>
#import <ReplayKit/ReplayKit.h>
#import <Photos/Photos.h>
#import <notify.h>
#import <objc/runtime.h>
#import "YJScrollShotKit.h"

static const char kStart[]   = "com.minis.picsewcc.capture.start";
static const char kStop[]    = "com.minis.picsewcc.capture.stop";
static const char kStarted[] = "com.minis.picsewcc.capture.started";
static const char kFinished[]= "com.minis.picsewcc.capture.finished";
static const char kFailed[]  = "com.minis.picsewcc.capture.failed";

static RPScreenRecorder *gRecorder;
static YJScrollShotAccumulator *gAccumulator;
static dispatch_queue_t gFrameQueue;
static dispatch_source_t gForegroundTimer;
static int gStartToken=-1, gStopToken=-1;
static BOOL gCapturing=NO, gStopping=NO, gFinishing=NO;
static NSUInteger gGeneration=0, gAcceptedFrames=0;
static CFTimeInterval gLastSample=0;

static void PCWPost(const char *name) { NSLog(@"[ScrollShotCC] notify %s",name); notify_post(name); }

static BOOL PCWIsForegroundUIKitApp(void) {
    NSString *bundleID=NSBundle.mainBundle.bundleIdentifier;
    if ([bundleID isEqualToString:@"com.apple.springboard"] || [bundleID hasPrefix:@"com.apple.springboard."]) return NO;
    UIApplication *app=UIApplication.sharedApplication;
    if (!app || app.applicationState!=UIApplicationStateActive) return NO;
    for (UIWindow *w in app.windows) {
        if (!w.hidden && w.alpha>0.01 && w.windowLevel==UIWindowLevelNormal && w.rootViewController) return YES;
    }
    return NO;
}

// ReplayKit/PhotoKit normally read these privacy strings from the host app's
// Info.plist. This injected tweak adds the Add Only text at runtime; verify the
// TCC prompt and PhotoKit write on the target iOS build.
@interface NSBundle (PCWScrollShotUsage)
- (NSDictionary *)pcw_infoDictionary;
- (id)pcw_objectForInfoDictionaryKey:(NSString *)key;
@end

@implementation NSBundle (PCWScrollShotUsage)
- (NSDictionary *)pcw_infoDictionary {
    NSDictionary *dict=[self pcw_infoDictionary];
    if (self!=NSBundle.mainBundle || dict[@"NSPhotoLibraryAddUsageDescription"]) return dict;
    NSMutableDictionary *copy=[dict mutableCopy] ?: [NSMutableDictionary dictionary];
    copy[@"NSPhotoLibraryAddUsageDescription"]=@"保存滚动长截图到照片图库";
    return copy;
}
- (id)pcw_objectForInfoDictionaryKey:(NSString *)key {
    id value=[self pcw_objectForInfoDictionaryKey:key];
    if (self==NSBundle.mainBundle && [key isEqualToString:@"NSPhotoLibraryAddUsageDescription"] && !value)
        return @"保存滚动长截图到照片图库";
    return value;
}
@end

static void PCWReleaseSessionAndNotify(BOOL success, NSError *error, NSUInteger generation) {
    if (generation!=gGeneration) return;
    gCapturing=NO; gStopping=NO; gFinishing=NO;
    gRecorder=nil; gAccumulator=nil;
    if (gForegroundTimer) { dispatch_source_cancel(gForegroundTimer); gForegroundTimer=nil; }
    if (!success) NSLog(@"[ScrollShotAgent] failed: %@",error);
    PCWPost(success ? kFinished : kFailed);
}

static void PCWSaveLongImage(UIImage *image, NSUInteger generation) {
    if (!image) {
        dispatch_async(dispatch_get_main_queue(), ^{ PCWReleaseSessionAndNotify(NO,nil,generation); });
        return;
    }
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (generation!=gGeneration) return;
        if (status!=PHAuthorizationStatusAuthorized && status!=PHAuthorizationStatusLimited) {
            NSError *e=[NSError errorWithDomain:@"PCWScrollShot" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Photos Add Only authorization denied"}];
            dispatch_async(dispatch_get_main_queue(), ^{ PCWReleaseSessionAndNotify(NO,e,generation); });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetChangeRequest creationRequestForAssetFromImage:image];
        } completionHandler:^(BOOL saved,NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{ PCWReleaseSessionAndNotify(saved,error,generation); });
        }];
    }];
}

static void PCWFinishAfterCapture(BOOL captureSucceeded,NSError *reason,NSUInteger generation) {
    if (generation!=gGeneration || gFinishing) return;
    gCapturing=NO; gStopping=NO; gFinishing=YES;
    if (gForegroundTimer) { dispatch_source_cancel(gForegroundTimer); gForegroundTimer=nil; }
    // startCapture callbacks and stopCapture completion serialize behind frames.
    dispatch_async(gFrameQueue, ^{
        NSError *error=reason;
        UIImage *image=nil;
        if (captureSucceeded && gAccumulator) image=[gAccumulator finishWithSteps:nil error:&error];
        else [gAccumulator cancel];
        if (!image) {
            dispatch_async(dispatch_get_main_queue(), ^{ PCWReleaseSessionAndNotify(NO,error,generation); });
            return;
        }
        PCWSaveLongImage(image,generation);
    });
}

static void PCWStopCapture(void) {
    if (!gCapturing || gStopping || gFinishing || !gRecorder) return;
    gStopping=YES;
    NSUInteger generation=gGeneration;
    [gRecorder stopCaptureWithHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            // A user stop is a normal completion; ReplayKit's callback error is
            // still surfaced in logs and used if no frames were captured.
            BOOL ok=(error==nil || gAcceptedFrames>=2);
            PCWFinishAfterCapture(ok,error,generation);
        });
    }];
}

static void PCWStartCapture(void) {
    // Darwin notifications are broadcast to all processes. Only the active
    // foreground UIKit app responds; SpringBoard and background apps stay idle.
    if (gCapturing || gFinishing || !PCWIsForegroundUIKitApp()) return;
    gGeneration++;
    NSUInteger generation=gGeneration;
    gStopping=NO; gFinishing=NO; gAcceptedFrames=0; gLastSample=0;
    YJScrollShotOptions *options=[YJScrollShotOptions defaultOptions];
    options.workingHeight=480;
    options.maxOutputWidth=900;
    options.maxFrames=12;
    options.minStepRatio=0.28;
    options.cropFixedTop=YES;
    gAccumulator=[[YJScrollShotAccumulator alloc] initWithOptions:options];
    if (!gFrameQueue) gFrameQueue=dispatch_queue_create("com.minis.scrollshot.frames",DISPATCH_QUEUE_SERIAL);
    gRecorder=RPScreenRecorder.sharedRecorder;
    if (!gRecorder || !gRecorder.available) {
        dispatch_async(gFrameQueue, ^{ [gAccumulator cancel]; gAccumulator=nil; });
        PCWReleaseSessionAndNotify(NO,nil,generation);
        return;
    }
    gRecorder.microphoneEnabled=NO;
    gRecorder.cameraEnabled=NO;
    gCapturing=YES; // sample handler may run before ReplayKit's start completion
    [gRecorder startCaptureWithHandler:^(CMSampleBufferRef sample,RPSampleBufferType type,NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ PCWFinishAfterCapture(NO,error,generation); });
            return;
        }
        if (type!=RPSampleBufferTypeVideo || !CMSampleBufferDataIsReady(sample)) return;
        CFTimeInterval now=CACurrentMediaTime();
        if (now-gLastSample<0.18) return; // ~5.5 fps; offset selector drops redundant frames
        gLastSample=now;
        CVPixelBufferRef pixel=CMSampleBufferGetImageBuffer(sample);
        if (!pixel) return;
        NSNumber *orientation=(__bridge NSNumber *)CMGetAttachment(sample,(__bridge CFStringRef)RPVideoSampleOrientationKey,NULL);
        NSUInteger orient=orientation ? orientation.unsignedIntegerValue : 1;
        CVPixelBufferRetain(pixel);
        dispatch_async(gFrameQueue, ^{
            if (!gCapturing || generation!=gGeneration || !gAccumulator) { CVPixelBufferRelease(pixel); return; }
            BOOL accepted=[gAccumulator addPixelBuffer:pixel orientation:orient];
            CVPixelBufferRelease(pixel);
            NSUInteger count=gAccumulator.frameCount;
            if (accepted && count>gAcceptedFrames) {
                gAcceptedFrames=count;
                if (count==1) dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gGeneration) PCWPost(kStarted); });
            }
            if (count>=12) dispatch_async(dispatch_get_main_queue(), ^{ if(generation==gGeneration) PCWStopCapture(); });
        });
    } completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation!=gGeneration) return;
            if (error) PCWFinishAfterCapture(NO,error,generation);
            else if (gAcceptedFrames>0) PCWPost(kStarted);
        });
    }];
    gForegroundTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    dispatch_source_set_timer(gForegroundTimer,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),NSEC_PER_SEC,NSEC_PER_SEC/4);
    dispatch_source_set_event_handler(gForegroundTimer, ^{ if(gCapturing && !PCWIsForegroundUIKitApp()) PCWStopCapture(); });
    dispatch_resume(gForegroundTimer);
}

__attribute__((constructor)) static void PCWCaptureAgentInit(void) {
    gFrameQueue=dispatch_queue_create("com.minis.scrollshot.frames",DISPATCH_QUEUE_SERIAL);
    Method original=class_getInstanceMethod(NSBundle.class,@selector(objectForInfoDictionaryKey:));
    Method replacement=class_getInstanceMethod(NSBundle.class,@selector(pcw_objectForInfoDictionaryKey:));
    if(original && replacement) method_exchangeImplementations(original,replacement);
    original=class_getInstanceMethod(NSBundle.class,@selector(infoDictionary));
    replacement=class_getInstanceMethod(NSBundle.class,@selector(pcw_infoDictionary));
    if(original && replacement) method_exchangeImplementations(original,replacement);
    notify_register_dispatch(kStart,&gStartToken,dispatch_get_main_queue(),^(__unused int t){ PCWStartCapture(); });
    notify_register_dispatch(kStop,&gStopToken,dispatch_get_main_queue(),^(__unused int t){ PCWStopCapture(); });
}
