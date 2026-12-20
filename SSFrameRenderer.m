#import "SSFrameRenderer.h"
#import <CoreGraphics/CoreGraphics.h>

typedef struct {
    CGFloat bgTop[4];
    CGFloat bgBottom[4];
    CGFloat glow[4];
    CGFloat glowEnd[4];
    CGFloat bodyTop[4];
    CGFloat bodyBottom[4];
    CGFloat stroke[4];
    CGFloat buttonTop[4];
    CGFloat buttonBottom[4];
    CGFloat shadowAlpha;
    BOOL light;
} SSPhonePalette;

static const SSPhonePalette kPhoneBlack = {
    .bgTop = {0.07, 0.085, 0.12, 1}, .bgBottom = {0.14, 0.17, 0.23, 1},
    .glow = {0.30, 0.43, 0.70, 0.22}, .glowEnd = {0.30, 0.43, 0.70, 0},
    .bodyTop = {0.31, 0.32, 0.35, 1}, .bodyBottom = {0.075, 0.08, 0.095, 1},
    .stroke = {0.62, 0.64, 0.69, 0.72},
    .buttonTop = {0.27, 0.28, 0.31, 1}, .buttonBottom = {0.10, 0.11, 0.13, 1},
    .shadowAlpha = 0.55, .light = NO
};
static const SSPhonePalette kPhoneSilver = {
    .bgTop = {0.88, 0.92, 0.97, 1}, .bgBottom = {0.66, 0.75, 0.87, 1},
    .glow = {1, 1, 1, 0.36}, .glowEnd = {1, 1, 1, 0},
    .bodyTop = {0.96, 0.96, 0.97, 1}, .bodyBottom = {0.66, 0.69, 0.74, 1},
    .stroke = {1, 1, 1, 0.92},
    .buttonTop = {0.88, 0.89, 0.91, 1}, .buttonBottom = {0.58, 0.61, 0.66, 1},
    .shadowAlpha = 0.28, .light = YES
};
static const SSPhonePalette kPhoneGold = {
    .bgTop = {0.17, 0.13, 0.10, 1}, .bgBottom = {0.29, 0.23, 0.17, 1},
    .glow = {0.95, 0.72, 0.42, 0.24}, .glowEnd = {0.95, 0.72, 0.42, 0},
    .bodyTop = {0.85, 0.71, 0.52, 1}, .bodyBottom = {0.42, 0.31, 0.20, 1},
    .stroke = {0.96, 0.85, 0.67, 0.76},
    .buttonTop = {0.77, 0.62, 0.43, 1}, .buttonBottom = {0.37, 0.27, 0.17, 1},
    .shadowAlpha = 0.50, .light = NO
};
static const SSPhonePalette kPhoneBlue = {
    .bgTop = {0.04, 0.09, 0.17, 1}, .bgBottom = {0.06, 0.20, 0.32, 1},
    .glow = {0.25, 0.55, 0.90, 0.22}, .glowEnd = {0.25, 0.55, 0.90, 0},
    .bodyTop = {0.24, 0.38, 0.53, 1}, .bodyBottom = {0.07, 0.17, 0.28, 1},
    .stroke = {0.55, 0.72, 0.90, 0.72},
    .buttonTop = {0.19, 0.31, 0.44, 1}, .buttonBottom = {0.05, 0.12, 0.20, 1},
    .shadowAlpha = 0.55, .light = NO
};
static const SSPhonePalette kiPadSpaceGray = {
    .bgTop = {0.89, 0.91, 0.95, 1}, .bgBottom = {0.71, 0.77, 0.86, 1},
    .glow = {1, 1, 1, 0.22}, .glowEnd = {1, 1, 1, 0},
    .bodyTop = {0.23, 0.25, 0.29, 1}, .bodyBottom = {0.075, 0.085, 0.11, 1},
    .stroke = {0.50, 0.53, 0.59, 0.75},
    .buttonTop = {0.20, 0.22, 0.25, 1}, .buttonBottom = {0.07, 0.08, 0.10, 1},
    .shadowAlpha = 0.50, .light = YES
};
static const SSPhonePalette kiPadSilver = {
    .bgTop = {0.94, 0.96, 0.99, 1}, .bgBottom = {0.78, 0.83, 0.91, 1},
    .glow = {1, 1, 1, 0.40}, .glowEnd = {1, 1, 1, 0},
    .bodyTop = {0.98, 0.98, 0.99, 1}, .bodyBottom = {0.74, 0.77, 0.82, 1},
    .stroke = {1, 1, 1, 0.95},
    .buttonTop = {0.93, 0.94, 0.96, 1}, .buttonBottom = {0.68, 0.71, 0.76, 1},
    .shadowAlpha = 0.26, .light = YES
};

static CGColorRef SSColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return CGColorCreateSRGB(r, g, b, a);
}
static CGColorRef SSColor4(const CGFloat c[4]) {
    return CGColorCreateSRGB(c[0], c[1], c[2], c[3]);
}

static void SSFillLinear(CGContextRef ctx, CGRect rect, CGColorRef start, CGColorRef end, BOOL diagonal) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    const CGFloat locs[] = {0.0, 1.0};
    CFMutableArrayRef colors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(colors, start); CFArrayAppendValue(colors, end);
    CGGradientRef gradient = CGGradientCreateWithColors(space, colors, locs);
    CGPoint a = CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect));
    CGPoint b = diagonal ? CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect))
                         : CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect));
    CGContextDrawLinearGradient(ctx, gradient, a, b, 0);
    if (gradient) CGGradientRelease(gradient);
    CFRelease(colors);
    CGColorSpaceRelease(space);
}

static void SSFillRounded(CGContextRef ctx, CGRect rect, CGFloat radius, CGColorRef top, CGColorRef bottom) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, path);
    CGContextClip(ctx);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    const CGFloat locs[] = {0.0, 1.0};
    CFMutableArrayRef colors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(colors, bottom); CFArrayAppendValue(colors, top);
    CGGradientRef gradient = CGGradientCreateWithColors(space, colors, locs);
    CGContextDrawLinearGradient(ctx, gradient,
        CGPointMake(CGRectGetMidX(rect), CGRectGetMinY(rect)),
        CGPointMake(CGRectGetMidX(rect), CGRectGetMaxY(rect)), 0);
    if (gradient) CGGradientRelease(gradient);
    CFRelease(colors);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(ctx);
    CGPathRelease(path);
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

static void SSDrawScreen(CGContextRef ctx, CGRect screen, CGFloat radius, CGImageRef source) {
    CGPathRef path = CGPathCreateWithRoundedRect(screen, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, path);
    CGContextClip(ctx);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    CGContextDrawImage(ctx, screen, source);
    CGContextRestoreGState(ctx);
    CGPathRelease(path);
}

static void SSDot(CGContextRef ctx, CGPoint center, CGFloat diameter, CGFloat white, CGFloat alpha) {
    CGColorRef color = SSColor(white, white, white, alpha);
    CGContextSetFillColorWithColor(ctx, color);
    CGContextFillEllipseInRect(ctx, CGRectMake(center.x - diameter / 2, center.y - diameter / 2, diameter, diameter));
    CGColorRelease(color);
}

static CGImageRef SSDrawPhone(UIImage *screenshot, const SSPhonePalette *p, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source), sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;
    CGFloat pad = round(sw * 0.075), bezel = round(sw * 0.036);
    CGFloat radius = round(sw * 0.135), screenRadius = round(sw * 0.108);
    CGFloat canvasW = sw + 2 * (pad + bezel), canvasH = sh + 2 * (pad + bezel);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;

    CGColorRef bgA = SSColor4(p->bgTop), bgB = SSColor4(p->bgBottom);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    CGColorRef glow = SSColor4(p->glow), glowEnd = SSColor4(p->glowEnd);
    CGColorSpaceRef glowSpace = CGColorSpaceCreateDeviceRGB();
    CFMutableArrayRef glowColors = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(glowColors, glow); CFArrayAppendValue(glowColors, glowEnd);
    const CGFloat glocs[] = {0, 1};
    CGGradientRef g = CGGradientCreateWithColors(glowSpace, glowColors, glocs);
    CGPoint gp = CGPointMake(canvasW * 0.28, canvasH - canvasH * 0.08);
    CGContextDrawRadialGradient(ctx, g, gp, 0, gp, canvasW * 0.65, kCGGradientDrawsAfterEndLocation);
    if (g) CGGradientRelease(g);
    CFRelease(glowColors); CGColorSpaceRelease(glowSpace);
    CGColorRelease(glow); CGColorRelease(glowEnd);

    CGRect body = CGRectMake(pad, pad, sw + 2 * bezel, sh + 2 * bezel);
    CGColorRef bodyTop = SSColor4(p->bodyTop), bodyBottom = SSColor4(p->bodyBottom);
    CGColorRef stroke = SSColor4(p->stroke);
    CGColorRef buttonTop = SSColor4(p->buttonTop), buttonBottom = SSColor4(p->buttonBottom);
    CGFloat buttonW = MAX(2.0f, bezel * 0.30f), topEdge = CGRectGetMaxY(body);
    CGFloat buttonRadius = buttonW * 0.28f;
    CGRect b1 = CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.245, buttonW, sw * 0.038);
    CGRect b2 = CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.355, buttonW, sw * 0.080);
    CGRect b3 = CGRectMake(pad - buttonW * 0.55, topEdge - sw * 0.455, buttonW, sw * 0.080);
    CGRect b4 = CGRectMake(CGRectGetMaxX(body) - buttonW * 0.45, topEdge - sw * 0.325, buttonW, sw * 0.135);
    SSFillRounded(ctx, b1, buttonRadius, buttonTop, buttonBottom);
    SSFillRounded(ctx, b2, buttonRadius, buttonTop, buttonBottom);
    SSFillRounded(ctx, b3, buttonRadius, buttonTop, buttonBottom);
    SSFillRounded(ctx, b4, buttonRadius, buttonTop, buttonBottom);

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.12), pad * 0.30,
                                [UIColor colorWithWhite:0 alpha:p->shadowAlpha].CGColor);
    SSFillRounded(ctx, body, radius, bodyTop, bodyBottom);
    CGContextRestoreGState(ctx);
    SSStrokeRounded(ctx, CGRectInset(body, 1.0, 1.0), radius, stroke, MAX(1.0, sw * 0.0022));

    CGRect screen = CGRectInset(body, bezel, bezel);
    SSDrawScreen(ctx, screen, screenRadius, source);
    CGColorRef screenBorder = SSColor(0, 0, 0, 0.72);
    SSStrokeRounded(ctx, CGRectInset(screen, -1.0, -1.0), screenRadius + 1.0, screenBorder, MAX(1.0, sw * 0.003));
    CGColorRelease(screenBorder);
    CGColorRelease(bodyTop); CGColorRelease(bodyBottom); CGColorRelease(stroke);
    CGColorRelease(buttonTop); CGColorRelease(buttonBottom);
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSDrawTablet(UIImage *screenshot, const SSPhonePalette *p, CGSize *outSize) {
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
    CGColorRef bgA = SSColor4(p->bgTop), bgB = SSColor4(p->bgBottom);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    CGRect body = CGRectMake(pad, pad, sw + 2 * bezel, sh + 2 * bezel);
    CGColorRef bodyTop = SSColor4(p->bodyTop), bodyBottom = SSColor4(p->bodyBottom), stroke = SSColor4(p->stroke);
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.12), pad * 0.30, [UIColor colorWithWhite:0 alpha:p->shadowAlpha].CGColor);
    SSFillRounded(ctx, body, radius, bodyTop, bodyBottom);
    CGContextRestoreGState(ctx);
    SSStrokeRounded(ctx, CGRectInset(body, 1.0, 1.0), radius, stroke, MAX(1.0, sw * 0.0022));

    CGRect screen = CGRectInset(body, bezel, bezel);
    SSDrawScreen(ctx, screen, screenRadius, source);
    CGColorRef screenBorder = SSColor(0, 0, 0, 0.80);
    SSStrokeRounded(ctx, CGRectInset(screen, -1.0, -1.0), screenRadius + 1.0, screenBorder, MAX(1.0, sw * 0.003));
    CGColorRelease(screenBorder);
    CGFloat dot = sw * 0.013;
    SSDot(ctx, CGPointMake(CGRectGetMidX(body), CGRectGetMaxY(body) - bezel / 2), dot, 0.04, 0.95);
    CGColorRelease(bodyTop); CGColorRelease(bodyBottom); CGColorRelease(stroke);
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSDrawCard(UIImage *screenshot, CGSize *outSize) {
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
    CGColorRef white = SSColor(1, 1, 1, 0.97);
    SSFillSolidRounded(ctx, card, cardRadius, white);
    CGColorRelease(white);
    CGContextRestoreGState(ctx);
    CGColorRef border = SSColor(0.75, 0.79, 0.86, 0.55);
    SSStrokeRounded(ctx, CGRectInset(card, 0.5, 0.5), cardRadius, border, MAX(1.0, sw * 0.0016));
    CGColorRelease(border);

    CGRect screen = CGRectInset(card, cardPad, cardPad);
    SSDrawScreen(ctx, screen, screenRadius, source);
    CGColorRef screenBorder = SSColor(0.62, 0.67, 0.76, 0.45);
    SSStrokeRounded(ctx, CGRectInset(screen, -0.5, -0.5), screenRadius + 0.5, screenBorder, MAX(1.0, sw * 0.0014));
    CGColorRelease(screenBorder);
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSDrawNeon(UIImage *screenshot, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source), sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;
    CGFloat pad = round(sw * 0.085), bezel = round(sw * 0.036), border = MAX(2.0, sw * 0.011);
    CGFloat radius = round(sw * 0.135), screenRadius = round(sw * 0.105);
    CGFloat canvasW = sw + 2 * (pad + bezel), canvasH = sh + 2 * (pad + bezel);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGColorRef bgA = SSColor(0.02, 0.02, 0.06, 1), bgB = SSColor(0.07, 0.02, 0.13, 1);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);

    CGColorSpaceRef gs = CGColorSpaceCreateDeviceRGB();
    const CGFloat glocs[] = {0, 1};
    CGColorRef c1 = SSColor(0.00, 0.82, 1.00, 0.30), c1e = SSColor(0.00, 0.82, 1.00, 0);
    CFMutableArrayRef ca1 = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(ca1, c1); CFArrayAppendValue(ca1, c1e);
    CGGradientRef g1 = CGGradientCreateWithColors(gs, ca1, glocs);
    CGPoint p1 = CGPointMake(canvasW * 0.18, canvasH * 0.85);
    CGContextDrawRadialGradient(ctx, g1, p1, 0, p1, canvasW * 0.62, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g1); CFRelease(ca1); CGColorRelease(c1); CGColorRelease(c1e);
    CGColorRef c2 = SSColor(1.00, 0.15, 0.72, 0.26), c2e = SSColor(1.00, 0.15, 0.72, 0);
    CFMutableArrayRef ca2 = CFArrayCreateMutable(kCFAllocatorDefault, 2, &kCFTypeArrayCallBacks);
    CFArrayAppendValue(ca2, c2); CFArrayAppendValue(ca2, c2e);
    CGGradientRef g2 = CGGradientCreateWithColors(gs, ca2, glocs);
    CGPoint p2 = CGPointMake(canvasW * 0.86, canvasH * 0.25);
    CGContextDrawRadialGradient(ctx, g2, p2, 0, p2, canvasW * 0.60, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g2); CFRelease(ca2); CGColorRelease(c2); CGColorRelease(c2e);
    CGColorSpaceRelease(gs);

    CGRect body = CGRectMake(pad, pad, sw + 2 * bezel, sh + 2 * bezel);
    CGColorRef neonA = SSColor(0.00, 0.82, 1.00, 1.0), neonB = SSColor(1.00, 0.15, 0.72, 1.0);
    SSFillRounded(ctx, body, radius, neonA, neonB);
    CGColorRelease(neonA); CGColorRelease(neonB);
    CGRect inner = CGRectInset(body, border, border);
    CGColorRef dark = SSColor(0.035, 0.04, 0.075, 1.0);
    SSFillSolidRounded(ctx, inner, MAX(1.0, radius - border), dark);
    CGColorRelease(dark);

    CGRect screen = CGRectInset(body, bezel, bezel);
    SSDrawScreen(ctx, screen, screenRadius, source);
    CGColorRef screenBorder = SSColor(1, 1, 1, 0.25);
    SSStrokeRounded(ctx, CGRectInset(screen, -1.0, -1.0), screenRadius + 1.0, screenBorder, MAX(1.0, sw * 0.0025));
    CGColorRelease(screenBorder);
    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

static CGImageRef SSDrawPaper(UIImage *screenshot, CGSize *outSize) {
    CGImageRef source = screenshot.CGImage;
    if (!source) return NULL;
    CGFloat sw = (CGFloat)CGImageGetWidth(source), sh = (CGFloat)CGImageGetHeight(source);
    if (sw < 1 || sh < 1) return NULL;
    CGFloat pad = round(sw * 0.09), cardPad = round(sw * 0.045);
    CGFloat cardRadius = round(sw * 0.035), screenRadius = round(sw * 0.028);
    CGFloat canvasW = sw + 2 * (pad + cardPad), canvasH = sh + 2 * (pad + cardPad);
    if (outSize) *outSize = CGSizeMake(canvasW, canvasH);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)canvasW, (size_t)canvasH, 8,
        (size_t)canvasW * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return NULL;
    CGColorRef bgA = SSColor(0.95, 0.90, 0.84, 1), bgB = SSColor(0.86, 0.76, 0.66, 1);
    SSFillLinear(ctx, CGRectMake(0, 0, canvasW, canvasH), bgA, bgB, YES);
    CGColorRelease(bgA); CGColorRelease(bgB);
    CGColorRef dots = SSColor(1, 1, 1, 0.16);
    CGContextSetFillColorWithColor(ctx, dots);
    CGFloat step = MAX(14.0, sw * 0.035);
    for (CGFloat y = step / 2; y < canvasH; y += step)
        for (CGFloat x = step / 2; x < canvasW; x += step)
            CGContextFillEllipseInRect(ctx, CGRectMake(x, y, 2.0, 2.0));
    CGColorRelease(dots);

    CGRect card = CGRectMake(pad, pad, sw + 2 * cardPad, sh + 2 * cardPad);
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -pad * 0.10), pad * 0.20, [UIColor colorWithWhite:0.25 alpha:0.22].CGColor);
    CGColorRef paperTop = SSColor(1.0, 0.99, 0.96, 1), paperBottom = SSColor(0.94, 0.91, 0.86, 1);
    SSFillRounded(ctx, card, cardRadius, paperTop, paperBottom);
    CGContextRestoreGState(ctx);
    CGColorRelease(paperTop); CGColorRelease(paperBottom);
    CGColorRef border = SSColor(0.70, 0.60, 0.49, 0.55);
    SSStrokeRounded(ctx, CGRectInset(card, 0.5, 0.5), cardRadius, border, MAX(1.0, sw * 0.0018));
    CGColorRelease(border);

    CGRect screen = CGRectInset(card, cardPad, cardPad);
    SSDrawScreen(ctx, screen, screenRadius, source);
    CGColorRef sb = SSColor(0.45, 0.36, 0.27, 0.55);
    SSStrokeRounded(ctx, CGRectInset(screen, -0.5, -0.5), screenRadius + 0.5, sb, MAX(1.0, sw * 0.0015));
    CGColorRelease(sb);

    CGFloat tapeW = sw * 0.20, tapeH = sw * 0.052;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, CGRectGetMidX(card), CGRectGetMaxY(card));
    CGContextRotateCTM(ctx, -0.06);
    CGRect tape = CGRectMake(-tapeW / 2, -tapeH / 2, tapeW, tapeH);
    CGColorRef tapeColor = SSColor(0.95, 0.78, 0.48, 0.78);
    SSFillSolidRounded(ctx, tape, tapeH * 0.12, tapeColor);
    CGColorRelease(tapeColor);
    CGContextRestoreGState(ctx);

    CGImageRef result = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return result;
}

NSString *SSFrameTemplateName(NSInteger templateIndex) {
    switch (templateIndex) {
        case SSFrameTemplateiPhoneBlack: return @"iPhone · 黑色钛金属";
        case SSFrameTemplateiPhoneSilver: return @"iPhone · 银色";
        case SSFrameTemplateiPhoneGold: return @"iPhone · 沙漠金";
        case SSFrameTemplateiPhoneBlue: return @"iPhone · 深海蓝";
        case SSFrameTemplateiPadSpaceGray: return @"iPad · 深空灰";
        case SSFrameTemplateiPadSilver: return @"iPad · 银色";
        case SSFrameTemplateCard: return @"极简 · 卡片";
        case SSFrameTemplateNeon: return @"霓虹 · 暗夜";
        case SSFrameTemplatePaper: return @"柔光 · 纸感";
        default: return @"无套壳";
    }
}

UIImage *SSApplyFrameTemplate(UIImage *screenshot, NSInteger templateIndex) {
    if (!screenshot || !screenshot.CGImage) return screenshot;
    if (templateIndex <= SSFrameTemplateNone || templateIndex >= SSFrameTemplateCount) return screenshot;
    CGSize size = CGSizeZero;
    CGImageRef rendered = NULL;
    switch (templateIndex) {
        case SSFrameTemplateiPhoneBlack: rendered = SSDrawPhone(screenshot, &kPhoneBlack, &size); break;
        case SSFrameTemplateiPhoneSilver: rendered = SSDrawPhone(screenshot, &kPhoneSilver, &size); break;
        case SSFrameTemplateiPhoneGold: rendered = SSDrawPhone(screenshot, &kPhoneGold, &size); break;
        case SSFrameTemplateiPhoneBlue: rendered = SSDrawPhone(screenshot, &kPhoneBlue, &size); break;
        case SSFrameTemplateiPadSpaceGray: rendered = SSDrawTablet(screenshot, &kiPadSpaceGray, &size); break;
        case SSFrameTemplateiPadSilver: rendered = SSDrawTablet(screenshot, &kiPadSilver, &size); break;
        case SSFrameTemplateCard: rendered = SSDrawCard(screenshot, &size); break;
        case SSFrameTemplateNeon: rendered = SSDrawNeon(screenshot, &size); break;
        case SSFrameTemplatePaper: rendered = SSDrawPaper(screenshot, &size); break;
        default: break;
    }
    if (!rendered) return screenshot;
    UIImage *image = [UIImage imageWithCGImage:rendered scale:screenshot.scale orientation:UIImageOrientationUp];
    CGImageRelease(rendered);
    NSLog(@"[ScrollshotCC] framed template=%ld size=%.0fx%.0f", (long)templateIndex, size.width, size.height);
    return image ?: screenshot;
}