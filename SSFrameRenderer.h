#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SSFrameTemplate) {
    SSFrameTemplateNone = 0,
    SSFrameTemplateiPhoneBlack = 1,
    SSFrameTemplateiPhoneSilver = 2,
    SSFrameTemplateiPhoneGold = 3,
    SSFrameTemplateiPhoneBlue = 4,
    SSFrameTemplateiPadSpaceGray = 5,
    SSFrameTemplateiPadSilver = 6,
    SSFrameTemplateCard = 7,
    SSFrameTemplateNeon = 8,
    SSFrameTemplatePaper = 9,
    SSFrameTemplateCount = 10
};

NSString *SSFrameTemplateName(NSInteger templateIndex);
/// Draws a device / card bezel around the stitched screenshot. Screenshot pixels
/// are copied 1:1 without resampling. Returns the original image for template 0.
UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex);

NS_ASSUME_NONNULL_END