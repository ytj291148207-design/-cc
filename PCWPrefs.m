#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#import <notify.h>
#import "PCWConfig.h"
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
@property(nonatomic) NSInteger selectedTemplate;

@property(nonatomic, strong) UIView *hudPreviewPill;
@property(nonatomic, strong) UILabel *hudPreviewLabel;
@property(nonatomic, strong) NSLayoutConstraint *hudPreviewWidth;
@property(nonatomic, strong) NSLayoutConstraint *hudPreviewHeight;
@property(nonatomic, strong) UISlider *hudWidthSlider;
@property(nonatomic, strong) UISlider *hudHeightSlider;
@property(nonatomic, strong) UISlider *hudXSlider;
@property(nonatomic, strong) UISlider *hudYSlider;
@property(nonatomic, strong) UILabel *hudWidthLabel;
@property(nonatomic, strong) UILabel *hudHeightLabel;
@property(nonatomic, strong) UILabel *hudXLabel;
@property(nonatomic, strong) UILabel *hudYLabel;
@property(nonatomic, strong) UIButton *hudTextColorButton;
@property(nonatomic, strong) UIButton *hudBackgroundColorButton;
@property(nonatomic) NSInteger colorPickerTarget;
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
    button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    button.layer.cornerRadius = 10.0;
    [button.heightAnchor constraintEqualToConstant:46.0].active = YES;
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"滚动长截图CC";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 10.0;
    [scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-28],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-40]
    ]];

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
    [iconView.widthAnchor constraintEqualToConstant:76.0].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:76.0].active = YES;
    UILabel *headerTitle = PCWMakeLabel(@"滚动长截图CC", [UIFont systemFontOfSize:24.0 weight:UIFontWeightBold], UIColor.labelColor);
    headerTitle.textAlignment = NSTextAlignmentCenter;
    UILabel *headerMeta = PCWMakeLabel([NSString stringWithFormat:@"作者：Ntonia    版本：%@", version],
        [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    headerMeta.textAlignment = NSTextAlignmentCenter;
    [header addArrangedSubview:iconView];
    [header setCustomSpacing:6.0 afterView:iconView];
    [header addArrangedSubview:headerTitle];
    [header addArrangedSubview:headerMeta];
    [stack addArrangedSubview:header];

    // 1. Icon size
    [stack setCustomSpacing:20 afterView:header];
    [stack addArrangedSubview:PCWMakeLabel(@"磁贴图标大小", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor)];
    self.iconSizeLabel = PCWMakeLabel(@"当前：24 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.iconSizeLabel];
    self.iconSizeSlider = [UISlider new];
    self.iconSizeSlider.minimumValue = 8.0f;
    self.iconSizeSlider.maximumValue = 48.0f;
    self.iconSizeSlider.continuous = YES;
    [self.iconSizeSlider addTarget:self action:@selector(iconSizeChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.iconSizeSlider];

    // 2. Idle stop timing
    UILabel *idleTitle = PCWMakeLabel(@"停止滚动后自动保存", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:18 afterView:self.iconSizeSlider];
    [stack addArrangedSubview:idleTitle];
    self.idleLabel = PCWMakeLabel(@"页面停止滚动 2.3 秒后自动保存", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.idleLabel];
    self.idleSlider = [UISlider new];
    self.idleSlider.minimumValue = 1.0f;
    self.idleSlider.maximumValue = 5.0f;
    self.idleSlider.continuous = YES;
    [self.idleSlider addTarget:self action:@selector(idleChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.idleSlider];
    UILabel *idleHint = PCWMakeLabel(@"页面内容停止移动满该时间后自动结束并唤醒震动。滑动这个滑块立即生效，不用 Respring。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    idleHint.numberOfLines = 0;
    [stack addArrangedSubview:idleHint];

    // 3. Keyboard pasteboard integration
    UIStackView *pasteRow = [[UIStackView alloc] init];
    pasteRow.axis = UILayoutConstraintAxisHorizontal;
    pasteRow.alignment = UIStackViewAlignmentCenter;
    pasteRow.spacing = 12.0;
    UILabel *pasteLabel = PCWMakeLabel(@"进入键盘粘贴板", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    pasteLabel.numberOfLines = 0;
    pasteLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.pasteboardSwitch = [UISwitch new];
    self.pasteboardSwitch.onTintColor = UIColor.systemBlueColor;
    [self.pasteboardSwitch addTarget:self action:@selector(pasteboardChanged:) forControlEvents:UIControlEventValueChanged];
    [pasteRow addArrangedSubview:pasteLabel];
    [pasteRow addArrangedSubview:self.pasteboardSwitch];
    [stack setCustomSpacing:18 afterView:idleHint];
    [stack addArrangedSubview:pasteRow];
    UILabel *pasteHint = PCWMakeLabel(@"开启后，长截图保存成功会同时复制到系统粘贴板，可在输入法/键盘的粘贴板中使用。默认开启。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    pasteHint.numberOfLines = 0;
    [stack addArrangedSubview:pasteHint];

    // 4. HUD popup customization
    UILabel *hudTitle = PCWMakeLabel(@"运行弹窗", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:20 afterView:pasteHint];
    [stack addArrangedSubview:hudTitle];

    UIView *previewWrap = [UIView new];
    previewWrap.translatesAutoresizingMaskIntoConstraints = NO;
    previewWrap.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    previewWrap.layer.cornerRadius = 12.0;
    [previewWrap.heightAnchor constraintEqualToConstant:76.0].active = YES;
    self.hudPreviewPill = [UIView new];
    self.hudPreviewPill.translatesAutoresizingMaskIntoConstraints = NO;
    self.hudPreviewPill.layer.masksToBounds = YES;
    self.hudPreviewPill.layer.borderWidth = 1.0;
    [previewWrap addSubview:self.hudPreviewPill];
    self.hudPreviewLabel = PCWMakeLabel(@"长截图正在运行", [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold], UIColor.systemGreenColor);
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
    [stack addArrangedSubview:previewWrap];

    self.hudWidthLabel = PCWMakeLabel(@"弹窗宽度：190 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.hudWidthLabel];
    self.hudWidthSlider = [UISlider new];
    self.hudWidthSlider.minimumValue = 140.0f;
    self.hudWidthSlider.maximumValue = 340.0f;
    self.hudWidthSlider.continuous = YES;
    [self.hudWidthSlider addTarget:self action:@selector(hudWidthChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.hudWidthSlider];

    self.hudHeightLabel = PCWMakeLabel(@"弹窗高度：38 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.hudHeightLabel];
    self.hudHeightSlider = [UISlider new];
    self.hudHeightSlider.minimumValue = 28.0f;
    self.hudHeightSlider.maximumValue = 72.0f;
    self.hudHeightSlider.continuous = YES;
    [self.hudHeightSlider addTarget:self action:@selector(hudHeightChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.hudHeightSlider];

    self.hudXLabel = PCWMakeLabel(@"水平位置：居中", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.hudXLabel];
    self.hudXSlider = [UISlider new];
    self.hudXSlider.minimumValue = -140.0f;
    self.hudXSlider.maximumValue = 140.0f;
    self.hudXSlider.continuous = YES;
    [self.hudXSlider addTarget:self action:@selector(hudXChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.hudXSlider];

    self.hudYLabel = PCWMakeLabel(@"垂直位置（灵动岛下方）：10 pt", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.hudYLabel];
    self.hudYSlider = [UISlider new];
    self.hudYSlider.minimumValue = 0.0f;
    self.hudYSlider.maximumValue = 220.0f;
    self.hudYSlider.continuous = YES;
    [self.hudYSlider addTarget:self action:@selector(hudYChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.hudYSlider];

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
    [stack addArrangedSubview:hudColorRow];
    UILabel *hudHint = PCWMakeLabel(@"弹窗默认显示在刘海/灵动岛下方；拖动滑块调整大小与位置。点击颜色按钮使用系统颜色选择器，支持透明度。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    hudHint.numberOfLines = 0;
    [stack addArrangedSubview:hudHint];

    // 5. Frame templates
    UILabel *frameTitle = PCWMakeLabel(@"长截图套壳模板", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:20 afterView:hudHint];
    [stack addArrangedSubview:frameTitle];
    UILabel *frameHint = PCWMakeLabel(@"长截图拼接完成后，自动套入所选模板再保存到相册。截图本身保持原始像素尺寸。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    frameHint.numberOfLines = 0;
    [stack addArrangedSubview:frameHint];

    NSMutableArray<UIButton *> *templateButtons = [NSMutableArray array];
    for (NSInteger index = 0; index < SSFrameTemplateCount; index++) {
        UIButton *button = PCWMakeButton(SSFrameTemplateName(index));
        button.tag = index;
        [button addTarget:self action:@selector(templateTapped:) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:button];
        [templateButtons addObject:button];
    }
    self.templateButtons = templateButtons;

    // 4. Icon assets
    UILabel *iconTitle = PCWMakeLabel(@"磁贴图标素材", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:18 afterView:templateButtons.lastObject];
    [stack addArrangedSubview:iconTitle];
    UIButton *iconButton = PCWMakeButton(@"用 Filza 打开图标素材目录");
    [iconButton addTarget:self action:@selector(openIconDirectory) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:iconButton];
    UIButton *refreshButton = PCWMakeButton(@"刷新磁贴图标");
    [refreshButton addTarget:self action:@selector(refreshIcon) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:refreshButton];
    UILabel *iconHint = PCWMakeLabel(@"把透明的 Icon@3x.png（144×144）或 Icon@2x.png（96×96）放进该目录，返回设置页或点“刷新磁贴图标”即可生效。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    iconHint.numberOfLines = 0;
    [stack addArrangedSubview:iconHint];

    // 5. Reset
    UIButton *resetButton = PCWMakeButton(@"恢复默认设置");
    [resetButton addTarget:self action:@selector(resetSettings) forControlEvents:UIControlEventTouchUpInside];
    [stack setCustomSpacing:20 afterView:iconHint];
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

    CGFloat hudWidth = fmax(140.0, fmin(340.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat hudHeight = fmax(28.0, fmin(72.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat hudX = fmax(-140.0, fmin(140.0, PCWConfigDouble(@"hudHorizontalOffset", 0.0)));
    CGFloat hudY = fmax(0.0, fmin(220.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
    self.hudWidthSlider.value = (float)hudWidth;
    self.hudHeightSlider.value = (float)hudHeight;
    self.hudXSlider.value = (float)hudX;
    self.hudYSlider.value = (float)hudY;
    [self updateHUDAppearance];

    NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    self.selectedTemplate = template;
    [self updateTemplateButtons];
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

- (void)hudXChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudHorizontalOffset", @(value));
    [self updateHUDAppearance];
}

- (void)hudYChanged:(UISlider *)slider {
    float value = roundf(slider.value);
    slider.value = value;
    PCWConfigSetObject(@"hudVerticalOffset", @(value));
    [self updateHUDAppearance];
}

- (void)updateHUDAppearance {
    CGFloat width = fmax(140.0, fmin(340.0, PCWConfigDouble(@"hudWidth", 190.0)));
    CGFloat height = fmax(28.0, fmin(72.0, PCWConfigDouble(@"hudHeight", 38.0)));
    CGFloat dx = fmax(-140.0, fmin(140.0, PCWConfigDouble(@"hudHorizontalOffset", 0.0)));
    CGFloat top = fmax(0.0, fmin(220.0, PCWConfigDouble(@"hudVerticalOffset", 10.0)));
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
    if (fabs(dx) < 0.5) self.hudXLabel.text = @"水平位置：居中";
    else self.hudXLabel.text = [NSString stringWithFormat:@"水平位置：%@%.0f pt", dx > 0 ? @"右移 " : @"左移 ", fabs(dx)];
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
    [self updateTemplateButtons];
}

- (void)updateTemplateButtons {
    for (UIButton *button in self.templateButtons) {
        NSInteger index = button.tag;
        BOOL selected = index == self.selectedTemplate;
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
    PCWConfigSetObject(@"copyToPasteboard", @(YES));
    PCWConfigSetObject(@"hudWidth", @(190.0));
    PCWConfigSetObject(@"hudHeight", @(38.0));
    PCWConfigSetObject(@"hudHorizontalOffset", @(0.0));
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