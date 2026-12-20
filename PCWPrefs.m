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

@interface PCWSettingsController : UIViewController
@property(nonatomic, strong) UILabel *iconSizeLabel;
@property(nonatomic, strong) UISlider *iconSizeSlider;
@property(nonatomic, strong) UILabel *idleLabel;
@property(nonatomic, strong) UISlider *idleSlider;
@property(nonatomic, strong) UISwitch *pasteboardSwitch;
@property(nonatomic, strong) NSArray<UIButton *> *templateButtons;
@property(nonatomic) NSInteger selectedTemplate;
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

    UILabel *toolbarTitle = PCWMakeLabel(@"滚动长截图CC", [UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle], UIColor.labelColor);
    toolbarTitle.numberOfLines = 0;
    [stack addArrangedSubview:toolbarTitle];

    // 1. Icon size
    [stack setCustomSpacing:18 afterView:toolbarTitle];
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

    // 4. Frame templates
    UILabel *frameTitle = PCWMakeLabel(@"长截图套壳模板", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:18 afterView:pasteHint];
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

    NSInteger template = PCWConfigInteger(@"frameTemplate", SSFrameTemplateNone);
    if (template < 0 || template >= SSFrameTemplateCount) template = SSFrameTemplateNone;
    self.selectedTemplate = template;
    [self updateTemplateButtons];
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