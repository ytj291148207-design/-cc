#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
#import "PCWConfig.h"
#import "SSMockupPicker.h"
#import "SSFrameRenderer.h"

static NSString * const kPCWLegacyIconDirectory = @"/var/mobile/Library/Preferences/PicsewCC";
static const char kPCWIconChangedNotification[] = "com.minis.picsewcc.iconchanged";

static NSString *PCWCurrentDylibPath(void) {
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (dladdr((const void *)&PCWCurrentDylibPath, &info) == 0 || !info.dli_fname) return nil;
    return [NSString stringWithUTF8String:info.dli_fname];
}

static NSString *PCWResolveModuleBundlePath(void) {
    Class moduleClass = NSClassFromString(@"PicsewCC");
    if (moduleClass) {
        NSString *path = [NSBundle bundleForClass:moduleClass].bundlePath;
        if (path.length) return path;
    }
    NSString *dylib = PCWCurrentDylibPath();
    NSRange jbrootRange = dylib ? [dylib rangeOfString:@".jbroot-"] : NSMakeRange(NSNotFound, 0);
    if (jbrootRange.location != NSNotFound) {
        NSString *root = [dylib substringToIndex:jbrootRange.location];
        NSString *candidate = [root stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    NSArray<NSString *> *parents = @[ @"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application" ];
    for (NSString *parent in parents) {
        NSArray<NSString *> *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:parent error:nil];
        for (NSString *entry in [entries sortedArrayUsingSelector:@selector(compare:)]) {
            if (![entry hasPrefix:@".jbroot-"]) continue;
            NSString *candidate = [parent stringByAppendingPathComponent:entry];
            candidate = [candidate stringByAppendingString:@"/Library/ControlCenter/Bundles/PicsewCC.bundle"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
        }
    }
    NSArray<NSString *> *fallbacks = @[
        @"/var/jb/Library/ControlCenter/Bundles/PicsewCC.bundle",
        @"/Library/ControlCenter/Bundles/PicsewCC.bundle"
    ];
    for (NSString *candidate in fallbacks) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    return nil;
}

static NSString *PCWResolveIconDirectory(void) {
    NSString *bundle = PCWResolveModuleBundlePath();
    if (bundle.length) return [bundle stringByAppendingPathComponent:@"CustomIcons"];
    return kPCWLegacyIconDirectory;
}

static void PCWPostIconChanged(void) {
    notify_post(kPCWIconChangedNotification);
}

static UIColor *PCWColorFromHexString(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]]) return fallback;
    const char *s = hex.UTF8String;
    if (!s) return fallback;
    if (*s == '#') s++;
    size_t len = strlen(s);
    if (len != 6 && len != 8) return fallback;
    unsigned int v = 0;
    for (size_t i = 0; i < len; i++) {
        int c = s[i], n;
        if (c >= '0' && c <= '9') n = c - '0';
        else if (c >= 'a' && c <= 'f') n = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') n = c - 'A' + 10;
        else return fallback;
        v = (v << 4) | (unsigned int)n;
    }
    if (len == 6) {
        return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                               green:((v >> 8) & 0xFF) / 255.0
                                blue:(v & 0xFF) / 255.0 alpha:1.0];
    }
    return [UIColor colorWithRed:((v >> 24) & 0xFF) / 255.0
                           green:((v >> 16) & 0xFF) / 255.0
                            blue:((v >> 8) & 0xFF) / 255.0
                           alpha:(v & 0xFF) / 255.0];
}

static NSString *PCWHexStringFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        if ([color getWhite:&r alpha:&a]) g = b = r;
        else { r = 1; g = 1; b = 1; a = 1; }
    }
    return [NSString stringWithFormat:@"%02X%02X%02X%02X",
        (unsigned)round(fmax(0, fmin(1, r)) * 255),
        (unsigned)round(fmax(0, fmin(1, g)) * 255),
        (unsigned)round(fmax(0, fmin(1, b)) * 255),
        (unsigned)round(fmax(0, fmin(1, a)) * 255)];
}

static UIColor *PCWContrastColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return UIColor.labelColor;
    CGFloat luminance = 0.299 * r + 0.587 * g + 0.114 * b;
    return luminance > 0.62 ? [UIColor colorWithWhite:0.12 alpha:1] : UIColor.whiteColor;
}

@interface PCWSettingsController : UIViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) UILabel *iconSizeLabel;
@property(nonatomic, strong) UISlider *iconSizeSlider;
@property(nonatomic, strong) UILabel *idleLabel;
@property(nonatomic, strong) UISlider *idleSlider;
@property(nonatomic, strong) UISwitch *pasteboardSwitch;
@property(nonatomic, strong) NSArray<UIButton *> *templateButtons;
@property(nonatomic, strong) UIButton *mockupButton;
@property(nonatomic) NSInteger selectedTemplate;

@property(nonatomic, strong) UIView *hudPreviewPill;
@property(nonatomic, strong) UILabel *hudPreviewLabel;
@property(nonatomic, strong) NSLayoutConstraint *hudPreviewWidth;
@property(nonatomic, strong) NSLayoutConstraint *hudPreviewHeight;
@property(nonatomic, strong) UISlider *hudWidthSlider;
@property(nonatomic, strong) UISlider *hudHeightSlider;
@property(nonatomic, strong) UISlider *hudYSlider;
@property(nonatomic, strong) UILabel *hudWidthLabel;
@property(nonatomic, strong) UILabel *hudHeightLabel;
@property(nonatomic, strong) UILabel *hudYLabel;
@property(nonatomic, strong) UIButton *hudTextColorButton;
@property(nonatomic, strong) UIButton *hudBackgroundColorButton;
@property(nonatomic) NSInteger colorPickerTarget;
@property(nonatomic, strong) CAGradientLayer *backgroundGradient;
@end

@implementation PCWSettingsController
- (void)setSpecifier:(id)specifier {}
- (void)setParentController:(id)parentController {}
- (void)setRootController:(id)rootController {}
- (void)setPreferenceValue:(id)value specifier:(id)specifier {}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSettings];
    PCWPostIconChanged();
}

static UILabel *PCWMakeLabel(NSString *text, UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = font;
    label.textColor = color;
    return label;
}

static UIButton *PCWMakeButton(NSString *title) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    button.backgroundColor = UIColor.tertiarySystemFillColor;
    button.layer.cornerRadius = 10.0;
    [button.heightAnchor constraintEqualToConstant:46.0].active = YES;
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.backgroundGradient.frame = self.view.bounds;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    }
    [self updateGradientBackground];
}

- (void)updateGradientBackground {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (dark) {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.045 green:0.055 blue:0.09 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.095 green:0.115 blue:0.18 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.055 green:0.075 blue:0.125 alpha:1].CGColor
        ];
    } else {
        self.backgroundGradient.colors = @[
            (id)[UIColor colorWithRed:0.94 green:0.96 blue:1.0 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.87 green:0.92 blue:0.99 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.96 green:0.92 blue:0.99 alpha:1].CGColor
        ];
    }
}

- (UIStackView *)addCardToStack:(UIStackView *)stack {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 18.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = UIColor.separatorColor.CGColor;
    UIStackView *inner = [UIStackView new];
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    inner.axis = UILayoutConstraintAxisVertical;
    inner.alignment = UIStackViewAlignmentFill;
    inner.spacing = 10.0;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14]
    ]];
    [stack addArrangedSubview:card];
    return inner;
}

- (UIView *)cardSeparator {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = UIColor.separatorColor;
    [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
    return line;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"滚动长截图";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    self.backgroundGradient = [CAGradientLayer layer];
    self.backgroundGradient.startPoint = CGPointMake(0, 0);
    self.backgroundGradient.endPoint = CGPointMake(1, 1);
    self.backgroundGradient.locations = @[@0.0, @0.52, @1.0];
    [self.view.layer insertSublayer:self.backgroundGradient atIndex:0];
    [self updateGradientBackground];

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.backgroundColor = UIColor.clearColor;
    [self.view addSubview:scrollView];

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 16.0;
    [scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-28],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32]
    ]];

    // Header card: icon, title, author and version.
    UIStackView *headerCard = [self addCardToStack:stack];
    NSBundle *prefsBundle = [NSBundle bundleForClass:[PCWSettingsController class]];
    UIImage *headerImage = nil;
    NSString *headerPath = [prefsBundle pathForResource:@"HeaderIcon" ofType:@"png"];
    if (headerPath) headerImage = [UIImage imageWithContentsOfFile:headerPath];
    if (!headerImage) headerImage = [UIImage imageNamed:@"HeaderIcon.png" inBundle:prefsBundle compatibleWithTraitCollection:nil];
    if (!headerImage) headerImage = [UIImage imageNamed:@"ScrollshotCC.png" inBundle:prefsBundle compatibleWithTraitCollection:nil];
    if (!headerImage) headerImage = [UIImage systemImageNamed:@"photo.on.rectangle.angled"];
    NSString *version = prefsBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"2.6.0";
    UIStackView *header = [[UIStackView alloc] init];
    header.axis = UILayoutConstraintAxisVertical;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = 5.0;
    UIImageView *iconView = [[UIImageView alloc] initWithImage:headerImage];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.layer.cornerRadius = 17.0;
    iconView.layer.masksToBounds = YES;
    [iconView.widthAnchor constraintEqualToConstant:74.0].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:74.0].active = YES;
    UILabel *headerTitle = PCWMakeLabel(@"滚动长截图", [UIFont systemFontOfSize:23.0 weight:UIFontWeightBold], UIColor.labelColor);
    headerTitle.textAlignment = NSTextAlignmentCenter;
    UILabel *headerMeta = PCWMakeLabel([NSString stringWithFormat:@"作者：Ntonia    版本：%@", version],
        [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    headerMeta.textAlignment = NSTextAlignmentCenter;
    [header addArrangedSubview:iconView];
    [header setCustomSpacing:6.0 afterView:iconView];
    [header addArrangedSubview:headerTitle];
    [header addArrangedSubview:headerMeta];
    [headerCard addArrangedSubview:header];

    // Card: capture behavior.
    UIStackView *captureCard = [self addCardToStack:stack];
    [captureCard addArrangedSubview:PCWMakeLabel(@"长截图", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor)];
    [captureCard addArrangedSubview:PCWMakeLabel(@"停止滚动后自动保存", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor)];
    self.idleLabel = PCWMakeLabel(@"页面停止滚动 2.3 秒后自动保存", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [captureCard addArrangedSubview:self.idleLabel];
    self.idleSlider = [UISlider new];
    self.idleSlider.minimumValue = 1.0f;
    self.idleSlider.maximumValue = 5.0f;
    self.idleSlider.continuous = YES;
    [self.idleSlider addTarget:self action:@selector(idleChanged:) forControlEvents:UIControlEventValueChanged];
    [captureCard addArrangedSubview:self.idleSlider];
    UILabel *idleHint = PCWMakeLabel(@"停止移动满该时间后自动结束并震动。即时生效，无需 Respring。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    idleHint.numberOfLines = 0;
    [captureCard addArrangedSubview:idleHint];
    [captureCard addArrangedSubview:[self cardSeparator]];

    UIStackView *pasteRow = [[UIStackView alloc] init];
    pasteRow.axis = UILayoutConstraintAxisHorizontal;
    pasteRow.alignment = UIStackViewAlignmentCenter;
    pasteRow.spacing = 12.0;
    UILabel *pasteLabel = PCWMakeLabel(@"进入键盘粘贴板", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    pasteLabel.numberOfLines = 0;
    self.pasteboardSwitch = [UISwitch new];
    self.pasteboardSwitch.onTintColor = UIColor.systemBlueColor;
    [self.pasteboardSwitch addTarget:self action:@selector(pasteboardChanged:) forControlEvents:UIControlEventValueChanged];
    [pasteRow addArrangedSubview:pasteLabel];
    [pasteRow addArrangedSubview:self.pasteboardSwitch];
    [captureCard addArrangedSubview:pasteRow];
    UILabel *pasteHint = PCWMakeLabel(@"开启后，保存成功的长截图会同时复制到系统粘贴板，可在键盘/输入法粘贴板中使用。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    pasteHint.numberOfLines = 0;
    [captureCard addArrangedSubview:pasteHint];

    // Card: HUD popup customization.
    UIStackView *hudCard = [self addCardToStack:stack];
    [hudCard addArrangedSubview:PCWMakeLabel(@"运行弹窗", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor)];
    UIView *previewWrap = [UIView new];
    previewWrap.translatesAutoresizingMaskIntoConstraints = NO;
    previewWrap.backgroundColor = UIColor.tertiarySystemGroupedBackgroundColor;
    previewWrap.layer.cornerRadius = 12.0;
    [previewWrap.heightAnchor constraintEqualToConstant:72.0].active = YES;
    self.hudPreviewPill = [UIView new];
    self.hudPreviewPill.translatesAutoresizingMaskIntoConstraints = NO;
    self.hudPreviewPill.layer.masksToBounds = YES;
    self.hudPreviewPill.layer.borderWidth = 1.0;
    [previewWrap addSubview:self.hudPreviewPill];
    self.hudPreviewLabel = PCWMakeLabel(@"长截图正在运行", [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold], UIColor.systemGreenColor);
    self.hudPreviewLabel.textAlignment = NSTextAlignmentCenter;
    self.hudPreviewLabel.adjustsFontSizeToFitWidth = YES;
    self.hudPreviewLabel.minimumScaleFactor = 0.7;
    [self.hudPreviewPill addSubview:self.hudPreviewLabel];
    self.hudPreviewWidth = [self.hudPreviewPill.widthAnchor constraintEqualToConstant:190.0];
    self.hudPreviewHeight = [self.hudPreviewPill.heightAnchor constraintEqualToConstant:38.0];
    [NSLayoutConstraint activateConstraints:@[
        [self.hudPreviewPill.centerXAnchor constraintEqualToAnchor:previewWrap.centerXAnchor],
        [self.hudPreviewPill.centerYAnchor constraintEqualToAnchor:previewWrap.centerYAnchor],
        self.hudPreviewWidth,
        self.hudPreviewHeight,
        [self.hudPreviewLabel.leadingAnchor constraintEqualToAnchor:self.hudPreviewPill.leadingAnchor constant:10],
        [self.hudPreviewLabel.trailingAnchor constraintEqualToAnchor:self.hudPreviewPill.trailingAnchor constant:-10],
        [self.hudPreviewLabel.centerYAnchor constraintEqualToAnchor:self.hudPreviewPill.centerYAnchor]
    ]];
    [hudCard addArrangedSubview:previewWrap];

    self.hudWidthLabel = PCWMakeLabel(@"弹窗宽度：190 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [hudCard addArrangedSubview:self.hudWidthLabel];
    self.hudWidthSlider = [UISlider new];
    self.hudWidthSlider.minimumValue = 50.0f;
    self.hudWidthSlider.maximumValue = 200.0f;
    self.hudWidthSlider.continuous = YES;
    [self.hudWidthSlider addTarget:self action:@selector(hudWidthChanged:) forControlEvents:UIControlEventValueChanged];
    [hudCard addArrangedSubview:self.hudWidthSlider];

    self.hudHeightLabel = PCWMakeLabel(@"弹窗高度：38 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [hudCard addArrangedSubview:self.hudHeightLabel];
    self.hudHeightSlider = [UISlider new];
    self.hudHeightSlider.minimumValue = 10.0f;
    self.hudHeightSlider.maximumValue = 50.0f;
    self.hudHeightSlider.continuous = YES;
    [self.hudHeightSlider addTarget:self action:@selector(hudHeightChanged:) forControlEvents:UIControlEventValueChanged];
    [hudCard addArrangedSubview:self.hudHeightSlider];

    self.hudYLabel = PCWMakeLabel(@"垂直位置（灵动岛下方）：10 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [hudCard addArrangedSubview:self.hudYLabel];
    self.hudYSlider = [UISlider new];
    self.hudYSlider.minimumValue = 0.0f;
    self.hudYSlider.maximumValue = 50.0f;
    self.hudYSlider.continuous = YES;
    [self.hudYSlider addTarget:self action:@selector(hudYChanged:) forControlEvents:UIControlEventValueChanged];
    [hudCard addArrangedSubview:self.hudYSlider];

    self.hudTextColorButton = PCWMakeButton(@"文字颜色");
    self.hudTextColorButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [self.hudTextColorButton addTarget:self action:@selector(hudTextColorTapped) forControlEvents:UIControlEventTouchUpInside];
    self.hudBackgroundColorButton = PCWMakeButton(@"背景颜色");
    self.hudBackgroundColorButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [self.hudBackgroundColorButton addTarget:self action:@selector(hudBackgroundColorTapped) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *hudColorRow = [[UIStackView alloc] init];
    hudColorRow.axis = UILayoutConstraintAxisHorizontal;
    hudColorRow.spacing = 10.0;
    hudColorRow.distribution = UIStackViewDistributionFillEqually;
    [hudColorRow addArrangedSubview:self.hudTextColorButton];
    [hudColorRow addArrangedSubview:self.hudBackgroundColorButton];
    [hudCard addArrangedSubview:hudColorRow];
    UILabel *hudHint = PCWMakeLabel(@"弹窗水平固定居中，位置只在垂直方向调节（相对刘海/灵动岛下方）。颜色按钮使用系统颜色选择器，支持透明度。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    hudHint.numberOfLines = 0;
    [hudCard addArrangedSubview:hudHint];

    // Card: frame templates.
    UIStackView *frameCard = [self addCardToStack:stack];
    [frameCard addArrangedSubview:PCWMakeLabel(@"长截图套壳模板", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor)];
    UILabel *frameHint = PCWMakeLabel(@"拼接完成后自动套入所选模板；截图保持原始像素。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    frameHint.numberOfLines = 0;
    [frameCard addArrangedSubview:frameHint];
    NSMutableArray<UIButton *> *templateButtons = [NSMutableArray array];
    NSInteger rowCount = (SSFrameTemplateCount + 1) / 2;
    for (NSInteger row = 0; row < rowCount; row++) {
        UIStackView *rowStack = [[UIStackView alloc] init];
        rowStack.axis = UILayoutConstraintAxisHorizontal;
        rowStack.spacing = 8.0;
        rowStack.distribution = UIStackViewDistributionFillEqually;
        for (NSInteger col = 0; col < 2; col++) {
            NSInteger index = row * 2 + col;
            if (index >= SSFrameTemplateCount) {
                UIView *pad = [UIView new];
                [rowStack addArrangedSubview:pad];
                continue;
            }
            UIButton *button = PCWMakeButton(SSFrameTemplateName(index));
            button.tag = index;
            button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
            button.titleLabel.adjustsFontSizeToFitWidth = YES;
            button.titleLabel.minimumScaleFactor = 0.75;
            button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
            button.contentEdgeInsets = UIEdgeInsetsMake(0, 6, 0, 6);
            [button addTarget:self action:@selector(templateTapped:) forControlEvents:UIControlEventTouchUpInside];
            [rowStack addArrangedSubview:button];
            [templateButtons addObject:button];
        }
        [frameCard addArrangedSubview:rowStack];
    }
    self.templateButtons = templateButtons;

    // Real Picsew device mockups (decrypted from the app).
    self.mockupButton = PCWMakeButton(@"真机套壳");
    self.mockupButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    self.mockupButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.mockupButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.mockupButton.titleLabel.minimumScaleFactor = 0.7;
    [self.mockupButton addTarget:self action:@selector(mockupTapped) forControlEvents:UIControlEventTouchUpInside];
    [frameCard addArrangedSubview:self.mockupButton];
    UILabel *mockupHint = PCWMakeLabel(@"真机套壳为 Picsew 原版素材（204 款，iPhone / iPad / Apple Watch）。长图会按屏幕宽度缩放并纵向延长机身，不裁切内容。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    mockupHint.numberOfLines = 0;
    [frameCard addArrangedSubview:mockupHint];

    // Card: icon settings.
    UIStackView *iconCard = [self addCardToStack:stack];
    [iconCard addArrangedSubview:PCWMakeLabel(@"磁贴图标素材", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor)];
    [iconCard addArrangedSubview:PCWMakeLabel(@"磁贴图标大小", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor)];
    self.iconSizeLabel = PCWMakeLabel(@"当前：24 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [iconCard addArrangedSubview:self.iconSizeLabel];
    self.iconSizeSlider = [UISlider new];
    self.iconSizeSlider.minimumValue = 8.0f;
    self.iconSizeSlider.maximumValue = 48.0f;
    self.iconSizeSlider.continuous = YES;
    [self.iconSizeSlider addTarget:self action:@selector(iconSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [iconCard addArrangedSubview:self.iconSizeSlider];
    UIButton *iconButton = PCWMakeButton(@"用 Filza 打开图标素材目录");
    iconButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [iconButton addTarget:self action:@selector(openIconDirectory) forControlEvents:UIControlEventTouchUpInside];
    [iconCard addArrangedSubview:iconButton];
    UIButton *refreshButton = PCWMakeButton(@"刷新磁贴图标");
    refreshButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [refreshButton addTarget:self action:@selector(refreshIcon) forControlEvents:UIControlEventTouchUpInside];
    [iconCard addArrangedSubview:refreshButton];
    UILabel *iconHint = PCWMakeLabel(@"把透明的 Icon@3x.png（144×144）或 Icon@2x.png（96×96）放进该目录，返回设置页或点“刷新磁贴图标”即可生效。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    iconHint.numberOfLines = 0;
    [iconCard addArrangedSubview:iconHint];

    UIButton *resetButton = PCWMakeButton(@"恢复默认设置");
    resetButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [resetButton addTarget:self action:@selector(resetSettings) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:resetButton];
    UILabel *footer = PCWMakeLabel(@"设置即时生效，无需 Respring。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    footer.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:footer];

    [self reloadSettings];
}

- (void)reloadSettings {
    float iconSize = (float)PCWConfigDouble(@"iconSize", 24.0);
    if (iconSize < 8.0f || iconSize > 48.0f) iconSize = 24.0f;
    self.iconSizeSlider.value = iconSize;
    [self updateIconSizeLabel:iconSize];

    double idle = PCWConfigDouble(@"idleSeconds", 2.3);
    if (idle < 1.0) idle = 1.0;
    if (idle > 5.0) idle = 5.0;
    self.idleSlider.value = (float)idle;
    [self updateIdleLabel:(float)idle];

    self.pasteboardSwitch.on = PCWConfigInteger(@"copyToPasteboard", 1) != 0;

    CGFloat hudWidth = fmax(50.0, fmin(200.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat hudHeight = fmax(10.0, fmin(50.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat hudY = fmax(0.0, fmin(50.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
    self.hudWidthSlider.value = (float)hudWidth;
    self.hudHeightSlider.value = (float)hudHeight;
    self.hudYSlider.value = (float)hudY;
    [self updateHUDAppearance];

    NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    NSString *mockup = PCWConfigString(@"frameMockup", @"");
    self.selectedTemplate = mockup.length ? -1 : template;
    [self updateTemplateButtons];
    [self updateMockupButton];
}

- (void)hudWidthChanged:(UISlider *)slider {
    float width = roundf(slider.value);
    slider.value = width;
    PCWConfigSetObject(@"hudWidth", @(width));
    [self updateHUDAppearance];
}

- (void)hudHeightChanged:(UISlider *)slider {
    float height = roundf(slider.value);
    slider.value = height;
    PCWConfigSetObject(@"hudHeight", @(height));
    [self updateHUDAppearance];
}

- (void)hudYChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudVerticalOffset", @(value));
    [self updateHUDAppearance];
}

- (void)updateHUDAppearance {
    CGFloat width = fmax(50.0, fmin(200.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat height = fmax(10.0, fmin(50.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat top = fmax(0.0, fmin(50.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
    self.hudPreviewWidth.constant = width;
    self.hudPreviewHeight.constant = height;
    self.hudPreviewPill.layer.cornerRadius = height / 2.0;
    UIColor *textColor = PCWColorFromHexString(PCWConfigString(@"hudTextColor", @"058A38FF"),
        [UIColor colorWithRed:0.02 green:0.54 blue:0.22 alpha:1.0]);
    UIColor *bgColor = PCWColorFromHexString(PCWConfigString(@"hudBackgroundColor", @"FFFFFFF2"),
        [UIColor colorWithWhite:1.0 alpha:0.95]);
    self.hudPreviewPill.backgroundColor = bgColor;
    self.hudPreviewPill.layer.borderColor = [textColor colorWithAlphaComponent:0.35].CGColor;
    self.hudPreviewLabel.textColor = textColor;
    self.hudPreviewLabel.font = [UIFont systemFontOfSize:fmax(11.0, fmin(16.0, height * 0.36)) weight:UIFontWeightSemibold];
    self.hudWidthLabel.text = [NSString stringWithFormat:@"弹窗宽度：%.0f pt", width];
    self.hudHeightLabel.text = [NSString stringWithFormat:@"弹窗高度：%.0f pt", height];
    self.hudYLabel.text = [NSString stringWithFormat:@"垂直位置（灵动岛下方）：%.0f pt", top];
    [self.hudTextColorButton setTitle:@"● 文字颜色" forState:UIControlStateNormal];
    [self.hudTextColorButton setTitleColor:textColor forState:UIControlStateNormal];
    [self.hudBackgroundColorButton setTitle:@"● 背景颜色" forState:UIControlStateNormal];
    self.hudBackgroundColorButton.backgroundColor = bgColor;
    [self.hudBackgroundColorButton setTitleColor:PCWContrastColor(bgColor) forState:UIControlStateNormal];
}

- (void)hudTextColorTapped {
    [self presentHUDColorPickerForTarget:0];
}

- (void)hudBackgroundColorTapped {
    [self presentHUDColorPickerForTarget:1];
}

- (void)presentHUDColorPickerForTarget:(NSInteger)target {
    self.colorPickerTarget = target;
    NSString *key = target == 0 ? @"hudTextColor" : @"hudBackgroundColor";
    NSString *fallback = target == 0 ? @"058A38FF" : @"FFFFFFF2";
    UIColor *current = PCWColorFromHexString(PCWConfigString(key, fallback), UIColor.systemGreenColor);
    UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
    picker.delegate = self;
    picker.supportsAlpha = YES;
    picker.selectedColor = current;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)applyPickedHUDColor:(UIColor *)color {
    if (!color) return;
    NSString *key = self.colorPickerTarget == 0 ? @"hudTextColor" : @"hudBackgroundColor";
    PCWConfigSetObject(key, PCWHexStringFromColor(color));
    [self updateHUDAppearance];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self applyPickedHUDColor:viewController.selectedColor];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self applyPickedHUDColor:viewController.selectedColor];
}

- (void)iconSizeChanged:(UISlider *)slider {
    float size = roundf(slider.value);
    slider.value = size;
    PCWConfigSetObject(@"iconSize", @(size));
    [self updateIconSizeLabel:size];
    PCWPostIconChanged();
}

- (void)updateIconSizeLabel:(float)size {
    self.iconSizeLabel.text = [NSString stringWithFormat:@"当前：%.0f pt", size];
}

- (void)idleChanged:(UISlider *)slider {
    float seconds = MAX(1.0f, MIN(5.0f, slider.value));
    seconds = roundf(seconds * 10.0f) / 10.0f;
    slider.value = seconds;
    PCWConfigSetObject(@"idleSeconds", @(seconds));
    [self updateIdleLabel:seconds];
}

- (void)updateIdleLabel:(float)seconds {
    self.idleLabel.text = [NSString stringWithFormat:@"页面停止滚动 %.1f 秒后自动保存", seconds];
}

- (void)pasteboardChanged:(UISwitch *)sender {
    PCWConfigSetObject(@"copyToPasteboard", @(sender.isOn));
}

- (void)templateTapped:(UIButton *)sender {
    NSInteger template = sender.tag;
    if (template < 0 || template >= SSFrameTemplateCount) return;
    self.selectedTemplate = template;
    PCWConfigSetObject(@"frameTemplate", @(template));
    PCWConfigSetObject(@"frameMockup", @"");
    [self updateTemplateButtons];
    [self updateMockupButton];
}

- (void)mockupTapped {
    SSMockupPickerController *picker = [SSMockupPickerController new];
    [self.navigationController pushViewController:picker animated:YES];
}

- (void)updateMockupButton {
    NSString *name = PCWConfigString(@"frameMockup", @"");
    NSString *title = @"真机套壳：未选择（点击选择机型）";
    if (name.length) {
        for (NSDictionary *item in SSMockupList()) {
            if ([item[@"file"] isEqualToString:name]) { title = [NSString stringWithFormat:@"真机套壳：%@", SSMockupDisplayName(item)]; break; }
        }
    }
    [self.mockupButton setTitle:title forState:UIControlStateNormal];
    [self.mockupButton setTitleColor:name.length ? UIColor.systemBlueColor : UIColor.labelColor forState:UIControlStateNormal];
}


- (void)updateTemplateButtons {
    for (UIButton *button in self.templateButtons) {
        NSInteger index = button.tag;
        BOOL selected = (self.selectedTemplate >= 0 && index == self.selectedTemplate);
        NSString *title = [NSString stringWithFormat:@"%@ %@", selected ? @"●" : @"○", SSFrameTemplateName(index)];
        [button setTitle:title forState:UIControlStateNormal];
        [button setTitleColor:selected ? UIColor.systemBlueColor : UIColor.labelColor forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont preferredFontForTextStyle:selected ? UIFontTextStyleHeadline : UIFontTextStyleBody];
    }
}

- (void)resetSettings {
    PCWConfigSetObject(@"iconSize", @(24.0));
    PCWConfigSetObject(@"idleSeconds", @(2.3));
    PCWConfigSetObject(@"frameTemplate", @(SSFrameTemplateNone));
    PCWConfigSetObject(@"frameMockup", @"");
    PCWConfigSetObject(@"copyToPasteboard", @(YES));
    PCWConfigSetObject(@"hudWidth", @(190.0));
    PCWConfigSetObject(@"hudHeight", @(38.0));
    PCWConfigSetObject(@"hudVerticalOffset", @(10.0));
    PCWConfigSetObject(@"hudTextColor", @"058A38FF");
    PCWConfigSetObject(@"hudBackgroundColor", @"FFFFFFF2");
    [self reloadSettings];
    PCWPostIconChanged();
}

- (void)refreshIcon {
    PCWPostIconChanged();
}

- (void)openIconDirectory {
    NSString *directory = PCWResolveIconDirectory();
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *encoded = [directory stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSURL *url = encoded.length ? [NSURL URLWithString:[@"filza://view" stringByAppendingString:encoded]] : nil;
    UIApplication *application = [UIApplication sharedApplication];
    if (url && [application respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [application openURL:url options:@{} completionHandler:^(BOOL success) {
            if (success) return;
            dispatch_async(dispatch_get_main_queue(), ^{ [self showIconDirectoryAlert:directory]; });
        }];
    } else {
        [self showIconDirectoryAlert:directory];
    }
}

- (void)showIconDirectoryAlert:(NSString *)directory {
    NSString *message = [NSString stringWithFormat:@"未打开 Filza。\n\n请通过 Filza/SSH 访问：\n%@\n\n替换 Icon@3x.png（推荐 144×144 透明 PNG）后 Respring。", directory];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"图标素材目录"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end