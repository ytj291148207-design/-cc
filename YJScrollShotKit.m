// YJScrollShotKit.m — iOS 封装实现（ARC）
#import "YJScrollShotKit.h"
#import "YJScrollShot.h"
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>

static NSString *const YJSSErrorDomain = @"YJScrollShot";

@interface YJScrollShotAccumulator ()
- (BOOL)addRGBA:(uint8_t *)rgba width:(int)w height:(int)h;
- (BOOL)addPixelBuffer:(CVPixelBufferRef)pb;
@end

static void YJReleaseBuffer(void *info, const void *data, size_t size) {
    free((void *)data);
}

static UIImage *YJNormalizedImage(UIImage *img) {
    if (img.imageOrientation == UIImageOrientationUp) return img;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:img.size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
    }];
}

static UIImage *YJMaybeDownscale(UIImage *img, NSInteger maxW) {
    if (maxW <= 0) return img;
    CGSize s = img.size;
    if (s.width <= maxW || s.width <= 0) return img;
    CGFloat k = (CGFloat)maxW / s.width;
    CGSize ns = CGSizeMake(maxW, floor(s.height * k));
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:ns format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [img drawInRect:CGRectMake(0, 0, ns.width, ns.height)];
    }];
}

static uint8_t *YJRGBAFromImage(UIImage *img, int *ow, int *oh) {
    UIImage *n = YJNormalizedImage(img);
    CGImageRef cg = n.CGImage;
    if (!cg) return NULL;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (w == 0 || h == 0 || w > 20000 || h > 40000) return NULL;
    uint8_t *buf = calloc(w * h * 4, 1);
    if (!buf) return NULL;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); return NULL; }
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    *ow = (int)w; *oh = (int)h;
    return buf;
}

static uint8_t *YJRotateRGBA8(const uint8_t *src, int sw, int sh, NSUInteger orient, int *ow, int *oh) {
    BOOL swap=(orient>=5 && orient<=8);
    int W=swap?sh:sw, H=swap?sw:sh;
    uint8_t *dst=malloc((size_t)W*H*4);
    if(!dst) return NULL;
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
        int sx=x,sy=y;
        switch(orient) {
            case 2: sx=sw-1-x; sy=y; break;
            case 3: sx=sw-1-x; sy=sh-1-y; break;
            case 4: sx=x; sy=sh-1-y; break;
            case 5: sx=y; sy=x; break;
            case 6: sx=y; sy=sh-1-x; break;
            case 7: sx=sw-1-y; sy=sh-1-x; break;
            case 8: sx=sw-1-y; sy=x; break;
            default: break;
        }
        memcpy(dst+((size_t)y*W+x)*4,src+((size_t)sy*sw+sx)*4,4);
    }
    *ow=W; *oh=H; return dst;
}

static UIImage *YJImageFromRGBA(uint8_t *rgba, int w, int h) {
    if (!rgba || w <= 0 || h <= 0) return nil;
    size_t len = (size_t)w * h * 4;
    CGDataProviderRef prov = CGDataProviderCreateWithData(NULL, rgba, len, YJReleaseBuffer);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGImageRef cg = CGImageCreate(w, h, 8, 32, (size_t)w * 4, cs,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
        prov, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(cs);
    CGDataProviderRelease(prov);
    if (!cg) { free(rgba); return nil; }
    UIImage *img = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

static void YJFillCOptions(YJScrollShotOptions *src, yjss_options *dst) {
    yjss_default_options(dst);
    if (!src) return;
    dst->working_height = (int)src.workingHeight;
    dst->fast_threshold = (float)src.fastThreshold;
    dst->brief_bits = (int)src.briefBits;
    dst->max_distance = (float)src.maxDistance;
    dst->max_dx = (int)src.maxDX;
    dst->tile_size = (int)src.tileSize;
    dst->per_tile = (int)src.perTile;
    dst->max_points = (int)src.maxPoints;
    dst->min_step_ratio = (float)src.minStepRatio;
    dst->crop_fixed_top = src.cropFixedTop ? 1 : 0;
    dst->verbose = src.verbose ? 1 : 0;
}

@implementation YJScrollShotOptions
- (instancetype)init {
    self = [super init];
    if (self) {
        yjss_options c; yjss_default_options(&c);
        self.workingHeight = c.working_height;
        self.fastThreshold = c.fast_threshold;
        self.briefBits = c.brief_bits;
        self.maxDistance = c.max_distance;
        self.maxDX = c.max_dx;
        self.tileSize = c.tile_size;
        self.perTile = c.per_tile;
        self.maxPoints = c.max_points;
        self.minStepRatio = c.min_step_ratio;
        self.cropFixedTop = c.crop_fixed_top ? YES : NO;
        self.maxOutputWidth = 1600;
        self.maxFrames = 40;
    }
    return self;
}

+ (instancetype)defaultOptions {
    YJScrollShotOptions *o = [[YJScrollShotOptions alloc] init];
    yjss_options c; yjss_default_options(&c);
    o.workingHeight = c.working_height;
    o.fastThreshold = c.fast_threshold;
    o.briefBits = c.brief_bits;
    o.maxDistance = c.max_distance;
    o.maxDX = c.max_dx;
    o.tileSize = c.tile_size;
    o.perTile = c.per_tile;
    o.maxPoints = c.max_points;
    o.minStepRatio = c.min_step_ratio;
    o.cropFixedTop = c.crop_fixed_top ? YES : NO;
    o.maxOutputWidth = 1600;
    o.maxFrames = 40;
    return o;
}
@end

@implementation YJScrollShot

+ (UIImage *)stitchImages:(NSArray<UIImage *> *)images
                  options:(YJScrollShotOptions *)options
                 progress:(void (^)(CGFloat))progress
                    steps:(NSArray<NSNumber *> **)stepsOut
                    error:(NSError **)error {
    if (images.count < 2) {
        if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:1
                             userInfo:@{NSLocalizedDescriptionKey: @"至少需要两帧"}];
        return nil;
    }
    NSMutableArray<NSValue *> *ptrs = [NSMutableArray arrayWithCapacity:images.count];
    NSMutableArray<NSNumber *> *sizes = [NSMutableArray arrayWithCapacity:images.count];
    int w = 0, h = 0;
    NSInteger maxW = options ? options.maxOutputWidth : 1600;
    for (UIImage *img in images) {
        int iw = 0, ih = 0;
        uint8_t *p = YJRGBAFromImage(YJMaybeDownscale(img, maxW), &iw, &ih);
        if (!p) {
            for (NSValue *v in ptrs) free(v.pointerValue);
            if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:2
                                 userInfo:@{NSLocalizedDescriptionKey: @"图像解码失败"}];
            return nil;
        }
        if (w == 0) { w = iw; h = ih; }
        if (iw != w || ih != h) {
            free(p);
            for (NSValue *v in ptrs) free(v.pointerValue);
            if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:3
                                 userInfo:@{NSLocalizedDescriptionKey: @"所有帧尺寸必须一致"}];
            return nil;
        }
        [ptrs addObject:[NSValue valueWithPointer:p]];
        [sizes addObject:@(iw)];
    }
    const uint8_t **arr = malloc(sizeof(void *) * ptrs.count);
    for (NSUInteger i = 0; i < ptrs.count; i++) arr[i] = (const uint8_t *)ptrs[i].pointerValue;
    yjss_options co; YJFillCOptions(options, &co);
    yjss_result r;
    if (progress) progress(0.05);
    int rc = yjss_stitch(arr, (int)ptrs.count, w, h, &co, &r);
    if (progress) progress(0.95);
    free(arr);
    for (NSValue *v in ptrs) free(v.pointerValue);
    if (rc != 0) {
        if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:rc
                             userInfo:@{NSLocalizedDescriptionKey: @"拼接失败"}];
        return nil;
    }
    if (stepsOut) {
        NSMutableArray *s = [NSMutableArray arrayWithCapacity:r.frame_count];
        for (int i = 0; i < r.frame_count - 1; i++) [s addObject:@(r.steps[i])];
        *stepsOut = s;
    }
    UIImage *img = YJImageFromRGBA(r.rgba, r.width, r.height);
    r.rgba = NULL;                 // 所有权交给 UIImage
    yjss_free(&r);
    if (progress) progress(1.0);
    return img;
}

+ (void)stitchVideoAtURL:(NSURL *)url
                 options:(YJScrollShotOptions *)options
                progress:(void (^)(CGFloat))progress
              completion:(void (^)(UIImage *, NSArray<NSNumber *> *, NSError *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        AVAssetTrack *track = [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
        if (!track) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, nil, [NSError errorWithDomain:YJSSErrorDomain code:10
                    userInfo:@{NSLocalizedDescriptionKey: @"视频轨道缺失"}]);
            });
            return;
        }
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&err];
        if (!reader) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil, nil, err); });
            return;
        }
        NSDictionary *settings = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)};
        AVAssetReaderTrackOutput *output = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:settings];
        output.alwaysCopiesSampleData = NO;
        if ([reader canAddOutput:output]) [reader addOutput:output];
        [reader startReading];

        YJScrollShotAccumulator *acc = [[YJScrollShotAccumulator alloc] initWithOptions:options];
        double duration = CMTimeGetSeconds(asset.duration);
        double interval = 0.08;      // 12.5 fps 取样，关键帧由累加器筛
        double nextT = 0.0;
        while (reader.status == AVAssetReaderStatusReading) {
            CMSampleBufferRef sb = [output copyNextSampleBuffer];
            if (!sb) break;
            double t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb));
            if (t + 1e-6 >= nextT) {
                nextT = t + interval;
                CVPixelBufferRef pb = CMSampleBufferGetImageBuffer(sb);
                if (pb) [acc addPixelBuffer:pb];
                if (progress && duration > 0) {
                    CGFloat p = (CGFloat)(t / duration) * 0.9;
                    dispatch_async(dispatch_get_main_queue(), ^{ progress(p); });
                }
            }
            CFRelease(sb);
        }
        NSArray<NSNumber *> *steps = nil;
        NSError *ferr = nil;
        UIImage *img = [acc finishWithSteps:&steps error:&ferr];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (progress) progress(1.0);
            if (completion) completion(img, steps, ferr);
        });
    });
}

@end

#pragma mark - 累加器

@implementation YJScrollShotAccumulator {
    yjss_options _opt;
    YJScrollShotOptions *_pub;
    NSMutableArray<NSValue *> *_frames;   // malloc 的 RGBA
    int _w, _h;
    int _lastStep;
    NSValue *_pending;                    // 尚未达到 minStep 的最新帧
    BOOL _hasPending;
}

- (instancetype)initWithOptions:(YJScrollShotOptions *)options {
    self = [super init];
    if (self) {
        _pub = options ?: [YJScrollShotOptions defaultOptions];
        YJFillCOptions(_pub, &_opt);
        _opt.min_step_ratio = 0.0f;       // 累加器自己筛帧，stitch 阶段全保留
        _frames = [NSMutableArray array];
        _w = _h = 0;
        _lastStep = 0;
    }
    return self;
}

- (NSUInteger)frameCount { return _frames.count + (_hasPending ? 1 : 0); }

- (BOOL)addImage:(UIImage *)image {
    int w = 0, h = 0;
    uint8_t *p = YJRGBAFromImage(YJMaybeDownscale(image, _pub.maxOutputWidth), &w, &h);
    if (!p) return NO;
    BOOL ok = [self addRGBA:p width:w height:h];
    if (!ok) free(p);
    return ok;
}

- (BOOL)addPixelBuffer:(CVPixelBufferRef)pb {
    return [self addPixelBuffer:pb orientation:1];
}

- (BOOL)addPixelBuffer:(CVPixelBufferRef)pb orientation:(NSUInteger)orientation {
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    size_t w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb);
    size_t stride = CVPixelBufferGetBytesPerRow(pb);
    const uint8_t *src = CVPixelBufferGetBaseAddress(pb);
    if (!src) { CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly); return NO; }
    uint8_t *dst = malloc(w * h * 4);
    if (!dst) { CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly); return NO; }
    for (size_t y = 0; y < h; y++) {
        const uint8_t *s = src + y * stride;
        uint8_t *row = dst + y * w * 4;
        for (size_t x = 0; x < w; x++) {
            row[x*4+0] = s[x*4+2];   // BGRA -> RGBA
            row[x*4+1] = s[x*4+1];
            row[x*4+2] = s[x*4+0];
            row[x*4+3] = 255;
        }
    }
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    if (orientation!=1) {
        int rw=0,rh=0;
        uint8_t *rot=YJRotateRGBA8(dst,(int)w,(int)h,orientation,&rw,&rh);
        free(dst); dst=rot; w=(size_t)rw; h=(size_t)rh;
        if(!dst) return NO;
    }
    BOOL ok = [self addRGBA:dst width:(int)w height:(int)h];
    if (!ok) free(dst);
    return ok;
}

- (BOOL)addRGBA:(uint8_t *)rgba width:(int)w height:(int)h {
    if (!rgba || w <= 0 || h <= 0) return NO;
    if (_w == 0) {
        _w = w; _h = h;
        [_frames addObject:[NSValue valueWithPointer:rgba]];
        return YES;
    }
    if (w != _w || h != _h) return NO;
    NSInteger cap = _pub.maxFrames > 0 ? _pub.maxFrames : 40;
    if ((NSInteger)_frames.count >= cap) return NO;   // 上限，防止爆内存
    // 与上一保留帧比较
    const uint8_t *last = (const uint8_t *)_frames.lastObject.pointerValue;
    int step = 0;
    if (yjss_offset_between(last, rgba, _w, _h, &_opt, &step) != 0) {
        // 估计失败：当作小步长，留在 pending
        step = 0;
    }
    int minStep = (int)(_h * _pub.minStepRatio);
    if (minStep < 8) minStep = 8;
    _lastStep = step;
    if (step >= minStep) {
        [_frames addObject:[NSValue valueWithPointer:rgba]];
        _hasPending = NO;
        _pending = nil;
        return YES;
    }
    // 没达到步长：替换 pending（旧 pending 释放）
    if (_hasPending) free(_pending.pointerValue);
    _pending = [NSValue valueWithPointer:rgba];
    _hasPending = YES;
    return YES;
}

- (void)cancel {
    if (_hasPending) { free(_pending.pointerValue); _pending=nil; _hasPending=NO; }
    for (NSValue *v in _frames) free(v.pointerValue);
    [_frames removeAllObjects];
    _w=_h=0;
}

- (UIImage *)finishWithSteps:(NSArray<NSNumber *> **)stepsOut error:(NSError **)error {
    if (_hasPending) {
        [_frames addObject:_pending];
        _pending = nil; _hasPending = NO;
    }
    if (_frames.count < 2) {
        if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:20
                             userInfo:@{NSLocalizedDescriptionKey: @"有效帧不足"}];
        for (NSValue *v in _frames) free(v.pointerValue);
        [_frames removeAllObjects];
        return nil;
    }
    const uint8_t **arr = malloc(sizeof(void *) * _frames.count);
    for (NSUInteger i = 0; i < _frames.count; i++) arr[i] = (const uint8_t *)_frames[i].pointerValue;
    yjss_result r;
    int rc = yjss_stitch(arr, (int)_frames.count, _w, _h, &_opt, &r);
    free(arr);
    for (NSValue *v in _frames) free(v.pointerValue);
    [_frames removeAllObjects];
    if (rc != 0) {
        if (error) *error = [NSError errorWithDomain:YJSSErrorDomain code:rc
                             userInfo:@{NSLocalizedDescriptionKey: @"拼接失败"}];
        return nil;
    }
    if (stepsOut) {
        NSMutableArray *s = [NSMutableArray arrayWithCapacity:r.frame_count];
        for (int i = 0; i < r.frame_count - 1; i++) [s addObject:@(r.steps[i])];
        *stepsOut = s;
    }
    UIImage *img = YJImageFromRGBA(r.rgba, r.width, r.height);
    r.rgba = NULL;
    yjss_free(&r);
    return img;
}

@end