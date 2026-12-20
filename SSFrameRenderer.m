#import "SSFrameRenderer.h"
#import <CoreGraphics/CoreGraphics.h>

static CGColorRef SSColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return CGColorCreateSRGB(r, g, b, a);
}

static void SSFillRoundedRect(CGContextRef ctx, CGRect rect, CGFloat radius,
                              CGColorRef top, CGColorRef bottom) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, path);
    CGContextClip(ctx);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[] = {top ? 1 : 0};
    (void)comps;
    // Use the two endpoint colors directly; the vertical gradient runs from
    // the bottom edge (bottom color) to the top edge (top color).
    const CGFloat locs[] = {0.0, 1.0};
    CFArrayCallBacks callbacks = kCFTypeArrayCallBacks;
    CFMutableArrayRef colors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &callbacks);
    if (bottom) CFArrayAppendValue(colors, bottom);
    if (top) CFArrayAppendValue(colors, top);
    CGGradientRef gradient = CGGradientCreateWithColors(space, colors, locs);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(CGRectGetMidX(rect), CGRectGetMinY(rect)),
                                CGPointMake(CGRectGetMidX(rect), CGRectGetMaxY(rect)), 0);
    if (gradient) CGGradientRelease(gradient);
    CFRelease(colors);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(ctx);
    CGPathRelease(path);
}

static void SSFillLinear(CGContextRef ctx, CGRect rect, CGColorRef start, CGColorRef end, BOOL diagonal) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    const CGFloat locs[] = {0.0, 1.0};
    CFMutableArrayRef colors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(colors, start);
    CFArrayAppendValue(colors, end);
    CGGradientRef gradient = CGGradientCreateWithColors(space, colors, locs);
    CGPoint a = CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect));
    CGPoint b = diagonal ? CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect))
                         : CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect));
    CGContextDrawLinearGradient(ctx, gradient, a, b, 0);
    if (gradient) CGGradientRelease(gradient);
    CFRelease(colors);
    CGColorSpaceRelease(space);
}

static void SSFillSolidRounded(CGContextRef ctx, CGRect rect, CGFloat radius, CGColorRef color) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextSetFillColorWithColor(ctx, color);
    CGContextAddPath(ctx, path);
    CGContextFillPath(ctx);
    CGPathRelease(path);
}

static void SSStrokeRounded(CGContextRef ctx, CGRect rect, CGFloat radius, CGColorRef color, CGFloat lineWidth) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextSetStrokeColorWithColor(ctx, color);
    CGContextSetLineWidth(ctx, lineWidth);
    CGContextAddPath(ctx, path);
    CGContextStrokePath(ctx);
    CGPathRelease(path);
}

static void SSDrawSideButton(CGContextRef ctx, CGRect rect, CGColorRef top, CGColorRef bottom) {
    SSFillRoundedRect(ctx, rect, MIN(rect.size.width, rect.size.height) * 0.28f, top, bottom);
}

static CGImageRef SSRenderiPhone(UIImage *screenshot, BOOL dark, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source);
    CGFloat sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;

    CGFloat pad = round(sw * 0.075);
    CGFloat bezel = round(sw * 0.036);
    CGFloat radius = round(sw * 0.135);
    CGFloat screenRadius = round(sw * 0.108);
    CGFloat canvasW = sw + 2 * (pad + bezel);
    CGFloat canvasH = sh + 2 * (pad + bezel);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;

    CGColorRef bgA = dark ? SSColor(0.07, 0.085, 0.12, 1) : SSColor(0.88, 0.92, 0.97, 1);
    CGColorRef bgB = dark ? SSColor(0.14, 0.17, 0.23, 1) : SSColor(0.66, 0.75, 0.87, 1);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    // Soft background glow.
    CGColorRef glow = dark ? SSColor(0.30, 0.43, 0.70, 0.22) : SSColor(1, 1, 1, 0.36);
    CGColorSpaceRef glowSpace = CGColorSpaceCreateDeviceRGB();
    CGColorRef glowEnd = dark ? SSColor(0.30, 0.43, 0.70, 0) : SSColor(1, 1, 1, 0);
    CFMutableArrayRef glowColors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(glowColors, glow); CFArrayAppendValue(glowColors, glowEnd);
    const CGFloat glocs[] = {0, 1};
    CGGradientRef g = CGGradientCreateWithColors(glowSpace, glowColors, glocs);
    CGContextDrawRadialGradient(ctx, g, CGPointMake(canvasW * 0.28, canvasH - canvasH * 0.08),
       0, CGPointMake(canvasW * 0.28, canvasH - canvasH * 0.08), canvasW * 0.65, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g); CFRelease(glowColors); CGColorSpaceRelease(glowSpace);
    CGColorRelease(glow); CGColorRelease(glowEnd);

    CGRect body = CGRectMake(pad, pad, sw + 2 * bezel, sh + 2 * bezel);
    CGColorRef bodyTop = dark ? SSColor(0.31, 0.32, 0.35, 1) : SSColor(0.96, 0.96, 0.97, 1);
    CGColorRef bodyBottom = dark ? SSColor(0.075, 0.08, 0.095, 1) : SSColor(0.66, 0.69, 0.74, 1);
    CGColorRef stroke = dark ? SSColor(0.62, 0.64, 0.69, 0.72) : SSColor(1, 1, 1, 0.92);
    CGColorRef buttonTop = dark ? SSColor(0.27, 0.28, 0.31, 1) : SSColor(0.88, 0.89, 0.91, 1);
    CGColorRef buttonBottom = dark ? SSColor(0.10, 0.11, 0.13, 1) : SSColor(0.58, 0.61, 0.66, 1);
    CGFloat buttonW = MAX(2.0f, bezel * 0.30f);
    CGFloat topEdge = CGRectGetMaxY(body);
    // Side buttons use width-relative lengths so very long screenshots keep
    // realistic button proportions.
    SSDrawSideButton(ctx, CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.245, buttonW, sw * 0.038), buttonTop, buttonBottom); // action
    SSDrawSideButton(ctx, CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.355, buttonW, sw * 0.080), buttonTop, buttonBottom); // vol up
    SSDrawSideButton(ctx, CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.455, buttonW, sw * 0.080), buttonTop, buttonBottom); // vol down
    SSDrawSideButton(ctx, CGRectMake(CGRectGetMaxX(body) - buttonW * 0.45, topEdge - sw * 0.325, buttonW, sw * 0.135), buttonTop, buttonBottom); // power

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.12), pad * 0.30,
                                [UIColor colorWithWhite:0 alpha:dark ? 0.55 : 0.28].CGColor);
    SSFillRoundedRect(ctx, body, radius, bodyTop, bodyBottom);
    CGContextRestoreGState(ctx);
    SSStrokeRounded(ctx, CGRectInset(body, 1.0, 1.0), radius, stroke, MAX(1.0, sw * 0.0022));

    CGRect screen = CGRectInset(body, bezel, bezel);
    CGPathRef screenPath = CGPathCreateWithRoundedRect(screen, screenRadius, screenRadius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, screenPath);
    CGContextClip(ctx);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    CGContextDrawImage(ctx, screen, source);
    CGContextRestoreGState(ctx);
    CGPathRelease(screenPath);
    SSStrokeRounded(ctx, CGRectInset(screen, -1.0, -1.0), screenRadius + 1.0,
                    [UIColor colorWithWhite:0 alpha:0.72].CGColor, MAX(1.0, sw * 0.003));

    CGColorRelease(bodyTop); CGColorRelease(bodyBottom); CGColorRelease(stroke);
    CGColorRelease(buttonTop); CGColorRelease(buttonBottom);

    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSRenderiPad(UIImage *screenshot, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source), sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;
    CGFloat pad = round(sw * 0.075), bezel = round(sw * 0.050);
    CGFloat radius = round(sw * 0.085), screenRadius = round(sw * 0.060);
    CGFloat canvasW = sw + 2 * (pad + bezel), canvasH = sh + 2 * (pad + bezel);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGColorRef bgA = SSColor(0.89, 0.91, 0.95, 1), bgB = SSColor(0.71, 0.77, 0.86, 1);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    CGRect body = CGRectMake(pad, pad, sw + 2 * bezel, sh + 2 * bezel);
    CGColorRef bodyTop = SSColor(0.23, 0.25, 0.29, 1), bodyBottom = SSColor(0.075, 0.085, 0.11, 1);
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.12), pad * 0.30, [UIColor colorWithWhite:0 alpha:0.50].CGColor);
    SSFillRoundedRect(ctx, body, radius, bodyTop, bodyBottom);
    CGContextRestoreGState(ctx);
    SSStrokeRounded(ctx, CGRectInset(body, 1.0, 1.0), radius, SSColor(0.50, 0.53, 0.59, 0.75), MAX(1.0, sw * 0.0022));

    CGRect screen = CGRectInset(body, bezel, bezel);
    CGPathRef screenPath = CGPathCreateWithRoundedRect(screen, screenRadius, screenRadius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, screenPath);
    CGContextClip(ctx);
    CGContextDrawImage(ctx, screen, source);
    CGContextRestoreGState(ctx);
    CGPathRelease(screenPath);
    SSStrokeRounded(ctx, CGRectInset(screen, -1.0, -1.0), screenRadius + 1.0, [UIColor colorWithWhite:0 alpha:0.8].CGColor, MAX(1.0, sw * 0.003));
    // Front camera dot in top bezel.
    CGFloat dot = sw * 0.013;
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0.04 alpha:0.95].CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(CGRectGetMidX(body) - dot / 2, CGRectGetMaxY(body) - bezel / 2 - dot / 2, dot, dot));
    CGColorRelease(bodyTop); CGColorRelease(bodyBottom);

    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSRenderCard(UIImage *screenshot, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source), sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;
    CGFloat pad = round(sw * 0.085), cardPad = round(sw * 0.038);
    CGFloat cardRadius = round(sw * 0.055), screenRadius = round(sw * 0.032);
    CGFloat canvasW = sw + 2 * (pad + cardPad), canvasH = sh + 2 * (pad + cardPad);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGColorRef bgA = SSColor(0.87, 0.91, 0.99, 1), bgB = SSColor(0.98, 0.88, 0.92, 1);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    CGRect card = CGRectMake(pad, pad, sw + 2 * cardPad, sh + 2 * cardPad);
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.10), pad * 0.24, [UIColor colorWithWhite:0 alpha:0.22].CGColor);
    SSFillSolidRounded(ctx, card, cardRadius, [UIColor colorWithWhite:1 alpha:0.97].CGColor);
    CGContextRestoreGState(ctx);
    SSStrokeRounded(ctx, CGRectInset(card, 0.5, 0.5), cardRadius, SSColor(0.75, 0.79, 0.86, 0.55), MAX(1.0, sw * 0.0016));

    CGRect screen = CGRectInset(card, cardPad, cardPad);
    CGPathRef screenPath = CGPathCreateWithRoundedRect(screen, screenRadius, screenRadius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, screenPath);
    CGContextClip(ctx);
    CGContextDrawImage(ctx, screen, source);
    CGContextRestoreGState(ctx);
    CGPathRelease(screenPath);
    SSStrokeRounded(ctx, CGRectInset(screen, -0.5, -0.5), screenRadius + 0.5, SSColor(0.62, 0.67, 0.76, 0.45), MAX(1.0, sw * 0.0014));

    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

NSString *SSFrameTemplateName(NSInteger templateIndex) {
    switch (templateIndex) {
        case SSFrameTemplateiPhoneDark: return @"iPhone · 黑色钛金属";
        case SSFrameTemplateiPhoneLight: return @"iPhone · 银色";
        case SSFrameTemplateiPad: return @"iPad · 深空灰";
        case SSFrameTemplateCard: return @"极简 · 卡片";
        default: return @"无套壳";
    }
}

UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex) {
    if (!screenshot || !screenshot.CGImage) return screenshot;
    if (templateIndex <= SSFrameTemplateNone || templateIndex >= SSFrameTemplateCount) return screenshot;
    CGSize size = CGSizeZero;
    CGImageRef rendered = NULL;
    switch (templateIndex) {
        case SSFrameTemplateiPhoneDark: rendered = SSRenderiPhone(screenshot, YES, &size); break;
        case SSFrameTemplateiPhoneLight: rendered = SSRenderiPhone(screenshot, NO, &size); break;
        case SSFrameTemplateiPad: rendered = SSRenderiPad(screenshot, &size); break;
        case SSFrameTemplateCard: rendered = SSRenderCard(screenshot, &size); break;
        default: break;
    }
    if (!rendered) return screenshot;
    UIImage *image = [UIImage imageWithCGImage:rendered scale:screenshot.scale orientation:UIImageOrientationUp];
    CGImageRelease(rendered);
    NSLog(@"[ScrollshotCC] framed template=%ld size=%.0fx%.0f", (long)templateIndex, size.width, size.height);
    return image ?: screenshot;
}