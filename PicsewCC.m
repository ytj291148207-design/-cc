#import <UIKit/UIKit.h>
#import <ControlCenterUIKit/CCUIToggleModule.h>
#import <Photos/Photos.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <string.h>
#import <stdlib.h>
#import "YJScrollShotKit.h"

// Private UIKit screen capture used by SpringBoard's own screenshot pipeline.
extern UIImage *_UICreateScreenUIImage(void);

// Add-only TCC text for the SpringBoard host process; SpringBoard also carries
// the PhotosAdd private entitlement used by the native screenshot pipeline.
@interface NSBundle (ScrollshotPhotoUsage)
- (NSDictionary *)scrollshot_infoDictionary;
- (id)scrollshot_objectForInfoDictionaryKey:(NSString *)key;
@end
@implementation NSBundle (ScrollshotPhotoUsage)
- (NSDictionary *)scrollshot_infoDictionary {
    NSDictionary *d=[self scrollshot_infoDictionary];
    if(self!=NSBundle.mainBundle || d[@"NSPhotoLibraryAddUsageDescription"]) return d;
    NSMutableDictionary *m=[d mutableCopy] ?: [NSMutableDictionary dictionary];
    m[@"NSPhotoLibraryAddUsageDescription"]=@"保存滚动长截图到照片图库";
    return m;
}
- (id)scrollshot_objectForInfoDictionaryKey:(NSString *)key {
    id v=[self scrollshot_objectForInfoDictionaryKey:key];
    if(self==NSBundle.mainBundle && [key isEqualToString:@"NSPhotoLibraryAddUsageDescription"] && !v) return @"保存滚动长截图到照片图库";
    return v;
}
@end

static NSString * const kPCWSettingsPath = @"/var/mobile/Library/Preferences/com.minis.scrollshotcc.plist";
static NSString * const kPCWIconDirectory = @"/var/mobile/Library/Preferences/PicsewCC";
static const char kPCWIconChangedNotification[] = "com.minis.picsewcc.iconchanged";
static const CGFloat kPCWTileCanvasSize = 56.0;

@interface CCUIContentModuleContext : NSObject
- (id)delegate;
- (void)dismissModule;
@end

static id gPCWModule = nil;
static BOOL gPCWRecordingActive = NO;
static BOOL gPCWSuppressSelection = NO;
static BOOL gPCWSaving = NO;
static NSUInteger gPCWStartGeneration = 0;
static int gPCWIconToken = -1;
static NSTimer *gPCWStartTimer = nil;
static NSTimer *gPCWCaptureTimer = nil;
static YJScrollShotAccumulator *gPCWAccumulator = nil;
static dispatch_queue_t gPCWFrameQueue;
static NSUInteger gPCWFrameCount = 0;
static CFTimeInterval gPCWFirstTick = 0;
static CFTimeInterval gPCWLastChangeTime = 0;
static CFTimeInterval gPCWLastCaptureTime = 0;
static BOOL gPCWHasScrolled = NO;
static UIImage *gPCWLastCompareImage = nil;
static int gPCWIdleSeconds = 1;

#pragma mark - Settings and glyph

static CGFloat PCWConfiguredIconSize(void) {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:kPCWSettingsPath];
    NSNumber *value = [dict[@"iconSize"] isKindOfClass:[NSNumber class]] ? dict[@"iconSize"] : nil;
    CGFloat size = value ? value.doubleValue : 24.0;
    if (size < 8.0 || size > 48.0) size = 24.0;
    return size;
}

static UIImage *PCWCropTransparentGlyph(UIImage *image) {
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) return image;
    NSUInteger width = CGImageGetWidth(cgImage);
    NSUInteger height = CGImageGetHeight(cgImage);
    if (width < 2 || height < 2) return image;

    NSUInteger bytesPerRow = width;
    uint8_t *alpha = calloc(height * bytesPerRow, sizeof(uint8_t));
    if (!alpha) return image;
    CGContextRef context = CGBitmapContextCreate(alpha, width, height, 8, bytesPerRow, NULL, kCGImageAlphaOnly);
    if (!context) {
        free(alpha);
        return image;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), cgImage);

    NSUInteger minX = width, minY = height, maxX = 0, maxY = 0;
    for (NSUInteger y = 0; y < height; y++) {
        for (NSUInteger x = 0; x < width; x++) {
            // Ignore faint glow. The Picsew logo has a soft right-side glow;
            // centering only the solid body avoids an optical left shift.
            if (alpha[y * bytesPerRow + x] <= 96) continue;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    CGContextRelease(context);
    free(alpha);
    if (minX == width || minY == height) return image;

    CGRect crop = CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1);
    CGImageRef cropped = CGImageCreateWithImageInRect(cgImage, crop);
    if (!cropped) return image;
    UIImage *result = [UIImage imageWithCGImage:cropped scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cropped);
    return result;
}

static UIImage *PCWCreateGlyphCanvas(UIImage *image) {
    if (!image) return nil;
    CGFloat targetSize = PCWConfiguredIconSize();
    CGFloat canvasSide = kPCWTileCanvasSize;
    CGSize canvas = CGSizeMake(canvasSide, canvasSide);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = UIScreen.mainScreen.scale;
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGSize source = image.size;
        if (source.width <= 0.0 || source.height <= 0.0) return;
        CGFloat scale = MIN(targetSize / source.width, targetSize / source.height);
        CGSize drawSize = CGSizeMake(source.width * scale, source.height * scale);
        CGRect rect = CGRectMake((canvasSide - drawSize.width) / 2.0, (canvasSide - drawSize.height) / 2.0, drawSize.width, drawSize.height);
        [image drawInRect:rect];
    }];
}

static UIImage *PCWLoadCustomGlyph(void) {
    NSString *bundlePath = [[NSBundle bundleForClass:NSClassFromString(@"PicsewCC") ?: [NSObject class]] bundlePath];
    NSMutableArray<NSString *> *roots = [NSMutableArray array];
    if (bundlePath) [roots addObject:[bundlePath stringByAppendingPathComponent:@"CustomIcons"]];
    [roots addObject:kPCWIconDirectory];
    NSArray<NSArray *> *candidates = @[
        @[@"Icon@3x.png", @3.0],
        @[@"Glyph@3x.png", @3.0],
        @[@"Icon@2x.png", @2.0],
        @[@"Glyph@2x.png", @2.0],
        @[@"Icon.png", @1.0],
        @[@"Glyph.png", @1.0]
    ];
    for (NSString *customRoot in roots) {
        for (NSArray *candidate in candidates) {
            NSString *path = [customRoot stringByAppendingPathComponent:candidate[0]];
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (!data) continue;
            UIImage *image = [UIImage imageWithData:data scale:[candidate[1] doubleValue]];
            if (image.CGImage) return image;
        }
    }
    return nil;
}

static UIImage *PCWLoadGlyph(void) {
    UIImage *image = PCWLoadCustomGlyph();
    if (!image) {
        NSBundle *bundle = [NSBundle bundleForClass:NSClassFromString(@"PicsewCC") ?: [NSObject class]];
        image = [UIImage imageNamed:@"Icon" inBundle:bundle compatibleWithTraitCollection:nil];
    }
    if (!image) return nil;
    return PCWCreateGlyphCanvas(PCWCropTransparentGlyph(image));
}

#pragma mark - SpringBoard full-screen capture

static void PCWVibrate(void) {
    AudioServicesPlaySystemSound(4095);
}

static void PCWSetSelectedProgrammatically(BOOL selected) {
    if (!gPCWModule) return;
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ PCWSetSelectedProgrammatically(selected); }); return; }
    gPCWSuppressSelection = YES;
    if (!selected && [gPCWModule respondsToSelector:@selector(forceInactive)]) ((void (*)(id,SEL))objc_msgSend)(gPCWModule, @selector(forceInactive));
    else ((void (*)(id,SEL,BOOL))objc_msgSend)(gPCWModule, @selector(setSelected:), selected);
    gPCWSuppressSelection = NO;
}

static void PCWSaveAndFinish(UIImage *image, NSError *error);

static void PCWFinishCapture(void) {
    if (!gPCWRecordingActive && !gPCWCaptureTimer && !gPCWAccumulator) return;
    if (gPCWSaving) return;
    gPCWSaving = YES;
    PCWVibrate(); // automatic stop feedback, no second tap required
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    [gPCWCaptureTimer invalidate]; gPCWCaptureTimer = nil;
    gPCWRecordingActive = NO;
    NSUInteger generation = ++gPCWStartGeneration;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    dispatch_async(gPCWFrameQueue, ^{
        NSError *err = nil;
        UIImage *image = nil;
        if (gPCWAccumulator && gPCWFrameCount >= 2) image = [gPCWAccumulator finishWithSteps:nil error:&err];
        else if (gPCWAccumulator) [gPCWAccumulator cancel];
        gPCWAccumulator = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != gPCWStartGeneration) return;
            PCWSaveAndFinish(image, err);
        });
    });
}

static void PCWSaveAndFinish(UIImage *image, NSError *error) {
    if (!image) {
        NSLog(@"[ScrollshotCC] stitch failed: %@", error);
        gPCWSaving = NO;
        PCWSetSelectedProgrammatically(NO);
        return;
    }
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
            NSLog(@"[ScrollshotCC] Photos Add Only status=%ld", (long)status);
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSaving=NO; PCWSetSelectedProgrammatically(NO); });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetChangeRequest creationRequestForAssetFromImage:image];
        } completionHandler:^(BOOL saved, NSError *saveError) {
            NSLog(@"[ScrollshotCC] Photos saved=%d error=%@", saved, saveError);
            dispatch_async(dispatch_get_main_queue(), ^{ gPCWSaving=NO; PCWSetSelectedProgrammatically(NO); });
        }];
    }];
}

static BOOL PCWControlCenterVisible(void) {
    static CFTimeInterval lastLog = 0;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.hidden || w.alpha < 0.01) continue;
        NSString *windowClass = NSStringFromClass([w class]);
        NSString *controllerClass = w.rootViewController ? NSStringFromClass([w.rootViewController class]) : @"";
        if ([windowClass containsString:@"ControlCenter"] || [windowClass containsString:@"CCUI"] ||
            [controllerClass containsString:@"ControlCenter"] || [controllerClass containsString:@"CCUI"]) {
            CFTimeInterval now = CACurrentMediaTime();
            if (now - lastLog > 2.0) { NSLog(@"[ScrollshotCC] skipping frame while CC window is visible (%@/%@)",windowClass,controllerClass); lastLog=now; }
            return YES;
        }
    }
    return NO;
}

static BOOL PCWGlyphDiffer(UIImage *a, UIImage *b) {
    if (!a || !b) return NO;
    CGImageRef ca = a.CGImage, cb = b.CGImage;
    if (!ca || !cb) return NO;
    size_t aw = CGImageGetWidth(ca), ah = CGImageGetHeight(ca);
    size_t bw = CGImageGetWidth(cb), bh = CGImageGetHeight(cb);
    if (aw != bw || ah != bh || aw == 0 || ah == 0) return NO;
    const size_t w = 48, h = 96;
    uint8_t pa[w*h], pb[w*h];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
    CGContextRef c1 = CGBitmapContextCreate(pa,w,h,8,w,cs,kCGImageAlphaNone);
    CGContextRef c2 = CGBitmapContextCreate(pb,w,h,8,w,cs,kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    if (!c1 || !c2) { if (c1) CGContextRelease(c1); if (c2) CGContextRelease(c2); return NO; }
    CGContextDrawImage(c1, CGRectMake(0,0,w,h), ca);
    CGContextDrawImage(c2, CGRectMake(0,0,w,h), cb);
    CGContextRelease(c1); CGContextRelease(c2);
    size_t changed = 0;
    for (size_t i = 0; i < w*h; i++) {
        int d = (int)pa[i] - (int)pb[i];
        if (d < 0) d = -d;
        if (d > 2) changed++;
    }
    return changed > 40; // 0.9% of 4608 samples; ignores status-bar tick/clock noise
}

static void PCWTick(void) {
    if (!gPCWRecordingActive || !gPCWAccumulator) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - gPCWLastCaptureTime < 0.18) return;
    gPCWLastCaptureTime = now;
    if (PCWControlCenterVisible()) return;
    UIImage *image = _UICreateScreenUIImage();
    if (!image) {
        NSLog(@"[ScrollshotCC] UICreateScreenUIImage returned nil");
        if (gPCWFirstTick > 0 && now - gPCWFirstTick > 3.0) PCWFinishCapture();
        return;
    }
    if (PCWGlyphDiffer(gPCWLastCompareImage, image)) {
        gPCWLastChangeTime = now;
        gPCWHasScrolled = YES;
    }
    gPCWLastCompareImage = image;
    dispatch_async(gPCWFrameQueue, ^{
        if (!gPCWAccumulator) return;
        [gPCWAccumulator addImage:image];
        gPCWFrameCount = gPCWAccumulator.frameCount;
        if (gPCWFrameCount >= 12) dispatch_async(dispatch_get_main_queue(), ^{ PCWFinishCapture(); });
    });
    // Auto stop 1s after the page stops moving, and only after scrolling began.
    CFTimeInterval idle = now - gPCWLastChangeTime;
    if (gPCWHasScrolled && gPCWFrameCount >= 2 && idle > gPCWIdleSeconds) {
        NSLog(@"[ScrollshotCC] idle %.2fs; auto-finishing with %lu frames", idle, (unsigned long)gPCWFrameCount);
        PCWFinishCapture();
        return;
    }
    if (now - gPCWFirstTick > 30.0) PCWFinishCapture();
}

static void PCWStartCapture(void) {
    if (gPCWRecordingActive || gPCWSaving) return;
    [gPCWStartTimer invalidate]; gPCWStartTimer = nil;
    gPCWRecordingActive = YES;
    gPCWFrameCount = 0;
    gPCWHasScrolled = NO;
    gPCWLastCompareImage = nil;
    gPCWFirstTick = CACurrentMediaTime();
    gPCWLastChangeTime = 0;
    gPCWLastCaptureTime = 0;
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPCWSettingsPath];
    NSNumber *idle = [prefs[@"idleSeconds"] isKindOfClass:[NSNumber class]] ? prefs[@"idleSeconds"] : nil;
    gPCWIdleSeconds = idle ? MAX(1, MIN(10, idle.intValue)) : 1;
    if (!gPCWFrameQueue) gPCWFrameQueue = dispatch_queue_create("com.minis.scrollshot.capture", DISPATCH_QUEUE_SERIAL);
    YJScrollShotOptions *options = [YJScrollShotOptions defaultOptions];
    options.workingHeight = 480;
    options.maxOutputWidth = 900;
    options.maxFrames = 12;
    options.minStepRatio = 0.28;
    options.cropFixedTop = YES;
    gPCWAccumulator = [[YJScrollShotAccumulator alloc] initWithOptions:options];
    [gPCWCaptureTimer invalidate];
    gPCWCaptureTimer = [NSTimer scheduledTimerWithTimeInterval:0.18 repeats:YES block:^(__unused NSTimer *timer) {
        PCWTick();
    }];
    PCWSetSelectedProgrammatically(YES);
    NSLog(@"[ScrollshotCC] SpringBoard full-screen capture started; auto stop after %ds idle", gPCWIdleSeconds);
}

#pragma mark - Module

@interface PicsewCC : CCUIToggleModule {
    BOOL _selected;
}
@property (nonatomic, strong) CCUIContentModuleContext *pcwContext;
- (void)forceInactive;
- (void)dismissControlCenter;
@end

@implementation PicsewCC

- (instancetype)init {
    self = [super init];
    if (self) {
        gPCWModule = self;
        notify_register_dispatch(kPCWIconChangedNotification, &gPCWIconToken, dispatch_get_main_queue(), ^(__unused int token) {
            if (!gPCWModule) return;
            if ([gPCWModule respondsToSelector:@selector(reconfigureView)]) {
                ((void (*)(id, SEL))objc_msgSend)(gPCWModule, @selector(reconfigureView));
            }
            [gPCWModule refreshState];
        });
    }
    return self;
}

- (UIImage *)iconGlyph {
    UIImage *glyph = PCWLoadGlyph();
    return glyph ?: [UIImage systemImageNamed:@"record.circle"];
}

- (UIImage *)selectedIconGlyph {
    UIImage *glyph = PCWLoadGlyph();
    return glyph ?: [UIImage systemImageNamed:@"record.circle.fill"];
}

- (UIColor *)selectedColor { return UIColor.systemRedColor; }
- (BOOL)isSelected { return _selected; }

- (void)setContentModuleContext:(id)context {
    _pcwContext = (CCUIContentModuleContext *)context;
}

- (void)dismissControlCenter {
    id context = self.pcwContext;
    if (!context) return;
    // CCUIContentModuleContext's dismissModule only dismisses expanded content.
    // The actual Control Center overlay is dismissed by its delegate.
    id delegate = [context respondsToSelector:@selector(delegate)] ? ((id (*)(id, SEL))objc_msgSend)(context, @selector(delegate)) : nil;
    SEL dismissSel = NSSelectorFromString(@"dismissControlCenterForContentModuleContext:");
    if (delegate && [delegate respondsToSelector:dismissSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(delegate, dismissSel, context);
        return;
    }
    if ([context respondsToSelector:@selector(dismissModule)]) {
        ((void (*)(id, SEL))objc_msgSend)(context, @selector(dismissModule));
    }
}

- (void)forceInactive {
    _selected = NO;
    // CCUIToggleModule keeps its own selected state as well. Synchronize it so
    // the tile really turns off after the broadcast ends.
    [super setSelected:NO];
    [super refreshState];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_selected = NO;
        [super refreshState];
    });
}

- (void)setSelected:(BOOL)selected {
    _selected = selected;
    [super setSelected:selected];
    [super refreshState];
    if (gPCWSuppressSelection) return;

    if (gPCWSaving) return;
    if (!selected) {
        // Auto-stop handles ending; a second tap during recording is ignored so
        // the tile state stays locked to the capture session.
        return;
    }

    if (gPCWRecordingActive) return;

    // Immediate feedback: haptic + dismiss CC, then capture after CC animates out.
    PCWVibrate();
    dispatch_async(dispatch_get_main_queue(), ^{ [self dismissControlCenter]; });
    NSUInteger generation = ++gPCWStartGeneration;
    gPCWStartTimer = [NSTimer scheduledTimerWithTimeInterval:0.55 repeats:NO block:^(__unused NSTimer *timer) {
        if (generation == gPCWStartGeneration) PCWStartCapture();
    }];
}
@end