#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SSFrameTemplate) {
    SSFrameTemplateNone = 0,
    SSFrameTemplateiPhoneDark = 1,
    SSFrameTemplateiPhoneLight = 2,
    SSFrameTemplateiPad = 3,
    SSFrameTemplateCard = 4,
    SSFrameTemplateCount = 5
};

NSString *SSFrameTemplateName(NSInteger templateIndex);
/// Renders a phone/tablet/card bezel around a stitched long screenshot without
/// resampling the screenshot itself. Returns the original image for template 0.
UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex);

NS_ASSUME_NONNULL_END