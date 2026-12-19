// YJScrollShotKit.h — iOS/theos 封装（UIImage / 视频 / 流式累加）
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface YJScrollShotOptions : NSObject
@property (nonatomic) NSInteger workingHeight;      // 默认 480
@property (nonatomic) CGFloat   fastThreshold;      // 默认 4.0
@property (nonatomic) NSInteger briefBits;          // 默认 256
@property (nonatomic) CGFloat   maxDistance;        // 默认 0.34
@property (nonatomic) NSInteger maxDX;              // 默认 4（工作分辨率）
@property (nonatomic) NSInteger tileSize;           // 默认 48
@property (nonatomic) NSInteger perTile;            // 默认 40
@property (nonatomic) NSInteger maxPoints;          // 默认 900
@property (nonatomic) CGFloat   minStepRatio;       // 默认 0.28
@property (nonatomic) BOOL      cropFixedTop;       // 默认 YES
@property (nonatomic) BOOL      verbose;
@property (nonatomic) NSInteger maxOutputWidth;      // 默认 1600，超出则等比缩小
@property (nonatomic) NSInteger maxFrames;           // 默认 40（累加器）
+ (instancetype)defaultOptions;
@end

@interface YJScrollShot : NSObject

/// 一次性把若干张按滚动顺序排列的截图拼成长图。同步执行，建议放到后台队列。
+ (nullable UIImage *)stitchImages:(NSArray<UIImage *> *)images
                           options:(nullable YJScrollShotOptions *)options
                          progress:(nullable void (^)(CGFloat progress))progress
                             steps:(NSArray<NSNumber *> * _Nullable * _Nullable)steps
                             error:(NSError * _Nullable * _Nullable)error;

/// 从录屏视频抽帧、选关键帧并拼接。异步执行，回调在主线程。
+ (void)stitchVideoAtURL:(NSURL *)url
                 options:(nullable YJScrollShotOptions *)options
                progress:(nullable void (^)(CGFloat progress))progress
              completion:(void (^)(UIImage * _Nullable image,
                                   NSArray<NSNumber *> * _Nullable steps,
                                   NSError * _Nullable error))completion;

@end

/// 流式累加器：一边滚动一边 addImage:，结束后 finish 出图。
@interface YJScrollShotAccumulator : NSObject
- (instancetype)initWithOptions:(nullable YJScrollShotOptions *)options;
- (BOOL)addImage:(UIImage *)image;                 // 像素格式/尺寸必须一致
- (BOOL)addPixelBuffer:(CVPixelBufferRef)pixelBuffer; // ReplayKit video sample，可直接接入
- (BOOL)addPixelBuffer:(CVPixelBufferRef)pixelBuffer orientation:(NSUInteger)orientation; // CGImagePropertyOrientation
- (void)cancel;                                     // 释放帧缓存，不输出结果
- (nullable UIImage *)finishWithSteps:(NSArray<NSNumber *> * _Nullable * _Nullable)steps
                                 error:(NSError * _Nullable * _Nullable)error;
@property (nonatomic, readonly) NSUInteger frameCount;
@end

NS_ASSUME_NONNULL_END