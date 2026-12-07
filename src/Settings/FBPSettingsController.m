// Settings UI.
//
// A top-level menu of categories (each a row with a monochrome glyph, a title
// and a short summary) plus two info cards (app versions, developer / links).
// Tapping a category pushes a page holding only that category's switches: the
// iOS Settings pattern, short per screen rather than one long mixed list.
//
// The whole panel uses a fixed dark palette (FBPPanelColor / FBPCardColor),
// pinned regardless of the host app's OLED / dark / light setting.

#import "FBPSettingsController.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPAlert.h"
#import "FBPSheet.h"
#import "FBPToast.h"
#import "FBPAppIconController.h"
#import "FBPDownloadManagerController.h"
#import "FBPDownloadStore.h"
#import "FBPFontController.h"
#import "FBPLanguageController.h"
#import "FBPWelcomeController.h"
#import "FBPUpdateChecker.h"
#import "FBPCacheCleaner.h"
#import "FBPTrace.h"

#import <objc/runtime.h>
#import <Security/Security.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import "LEMCustomBadge.h"
#import "LEMStudio.h"

// The tweak's version is injected from the control file at build time
// (-DFBP_VERSION in the Makefile), so it is never hardcoded here.
#ifndef FBP_VERSION
#define FBP_VERSION @"—"
#endif

#pragma mark - Row / section model keys

static NSString *const kRowType    = @"type";
static NSString *const kRowKey     = @"key";     // pref key, action id, or link URL
static NSString *const kRowTitle   = @"title";
static NSString *const kRowDesc    = @"desc";
static NSString *const kRowIcon    = @"icon";
static NSString *const kRowValue   = @"value";   // trailing value text (info / action)
static NSString *const kRowLink    = @"link";    // tappable URL (info rows)
static NSString *const kRowDanger  = @"danger";
static NSString *const kRowCategory = @"category"; // detail sections for a menu row
static NSString *const kRowConfirm  = @"confirmOnEnable"; // {title,message,confirm} alert shown before a switch turns on
// Set on a row whose own switch is off upstream: it is drawn in a muted colour
// and stops responding to touch entirely, rather than offering a choice that
// changes nothing. See FBPPlusModeRow and FBPRowGatesOtherRows.
static NSString *const kRowDisabled = @"disabled";

// Defined with the row builders below, used by the switch handler above them.
static BOOL FBPRowGatesOtherRows(NSString *key);

// Associated-object key for a switch's confirm-on-enable payload. Its address is
// the key; the stored value is the kRowConfirm dictionary.
static const void *kFBPSwitchConfirmKey = &kFBPSwitchConfirmKey;
static const void *kFBPSliderValueLabelKey = &kFBPSliderValueLabelKey;

static NSString *const kTypeSwitch   = @"switch";
static NSString *const kTypeAction   = @"action";
static NSString *const kTypeInfo     = @"info";
static NSString *const kTypeCategory = @"catnav";
static NSString *const kTypeButton   = @"button";  // title with a trailing pill button
static NSString *const kTypeSlider   = @"slider";  // title + percentage badge + inline UISlider

static NSString *const kSecRows   = @"rows";
static NSString *const kSecFooter = @"footer";

static NSString *const kActionClearCache  = @"clearCache";
static NSString *const kActionCacheSchedule = @"cacheSchedule";
static NSString *const kActionAppIcon     = @"appIcon";
static NSString *const kActionBadgePreview = @"lemBadgePreview";
static NSString *const kActionStudio = @"lemStudio";
static NSString *const kActionAnalyzer = @"lemProfileAnalyzer";
static NSString *const kActionFonts       = @"fonts";
static NSString *const kActionWelcome     = @"welcome";
static NSString *const kActionReset       = @"reset";
static NSString *const kActionSuspend     = @"suspend";
static NSString *const kActionLanguage    = @"language";
static NSString *const kActionCheckUpdate = @"checkUpdate";
static NSString *const kActionDownloads   = @"downloads";
static NSString *const kActionLogExport  = @"logExport";
static NSString *const kActionLogClear   = @"logClear";
static NSString *const kActionPlusMode   = @"plusMode";

static NSString *const kCellIdentifier = @"fbp.settings.row";
static NSString *const kTelegramURL    = @"https://t.me/ReFacebookPlus";

// The row follows contentView's own layout margins, the guide system cells lay
// out against, so it tracks whatever inset UIKit draws the card with. This is
// the hard floor for when those margins come back at zero.
static const CGFloat kContentFloor = 12.0;

#pragma mark - Icon loading

/// Monochrome bundled glyph by default; a few assets are solid brand / app logos
/// and are rendered in their own colours instead of flattened to white.
static UIImage *FBPSettingsIcon(NSString *name) {
    static NSSet *original;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ original = [NSSet setWithArray:@[@"facebook", @"logo", @"telegram"]]; });

    if ([original containsObject:name]) {
        UIImage *img = [UIImage imageNamed:name
                                  inBundle:NSBundle.fbp_resourceBundle
             compatibleWithTraitCollection:nil];
        return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    UIImage *img = [UIImage fbp_imageNamed:name];
    if (!img) img = [UIImage fbp_symbolNamed:name size:20 weight:UIImageSymbolWeightRegular];
    return img;
}

#pragma mark - Cell

@interface FBPSettingsCell : UITableViewCell
@property (nonatomic, strong) UIView *iconTile;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UIStackView *labelStack;
@property (nonatomic, strong) UIView *accessoryContainer;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) NSLayoutConstraint *iconCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *iconTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelBottomRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderTopConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderBottomConstraint;
- (void)setSliderMode:(BOOL)sliderMode;
@end

@implementation FBPSettingsCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = FBPCardColor();
        self.clipsToBounds = YES;
        self.contentView.clipsToBounds = NO;

        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.selectedBackgroundView = selected;

        // Invisible slot that keeps the glyph aligned and the label indent
        // consistent; the glyph is monochrome, with no coloured tile.
        _iconTile = [[UIView alloc] init];
        _iconTile.backgroundColor = UIColor.clearColor;
        _iconTile.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iconTile];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = FBPIconColor();
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconTile addSubview:_iconView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = FBPFont(16, UIFontWeightRegular);
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _titleLabel.allowsDefaultTighteningForTruncation = YES;
        [_titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                       forAxis:UILayoutConstraintAxisHorizontal];

        _descLabel = [[UILabel alloc] init];
        _descLabel.font = FBPFont(12, UIFontWeightRegular);
        _descLabel.textColor = UIColor.secondaryLabelColor;
        _descLabel.numberOfLines = 0;
        _descLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [_descLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                    forAxis:UILayoutConstraintAxisHorizontal];
        [_descLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                      forAxis:UILayoutConstraintAxisHorizontal];

        _labelStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _descLabel]];
        _labelStack.axis = UILayoutConstraintAxisVertical;
        _labelStack.alignment = UIStackViewAlignmentLeading;
        _labelStack.spacing = 1.5;
        _labelStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_labelStack];

        _accessoryContainer = [[UIView alloc] init];
        _accessoryContainer.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_accessoryContainer];

        _slider = [[UISlider alloc] init];
        _slider.translatesAutoresizingMaskIntoConstraints = NO;
        _slider.hidden = YES;
        [self.contentView addSubview:_slider];

        [_labelStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentHuggingPriority:UILayoutPriorityRequired
                                               forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                             forAxis:UILayoutConstraintAxisHorizontal];

        _iconCenterYConstraint = [_iconTile.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _iconTopSliderConstraint = [_iconTile.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12];

        _labelCenterYConstraint = [_labelStack.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _labelCenterYConstraint.priority = UILayoutPriorityDefaultHigh;
        _labelTopSliderConstraint = [_labelStack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11];
        _labelBottomRegularConstraint = [self.contentView.bottomAnchor constraintGreaterThanOrEqualToAnchor:_labelStack.bottomAnchor constant:9];

        _accessoryCenterYRegularConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _accessoryCenterYSliderConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor];

        _sliderTopConstraint = [_slider.topAnchor constraintEqualToAnchor:_labelStack.bottomAnchor constant:8];
        _sliderBottomConstraint = [self.contentView.bottomAnchor constraintEqualToAnchor:_slider.bottomAnchor constant:12];
        _sliderBottomConstraint.priority = UILayoutPriorityDefaultHigh;

        NSLayoutConstraint *cvWidth = [self.contentView.widthAnchor constraintEqualToAnchor:self.widthAnchor];
        cvWidth.priority = UILayoutPriorityDefaultHigh;

        // Equal distances on both sides, from the same guide, so the icon and the
        // switch are always the same distance from the border as each other.
        // Breakable, so the floor below wins if the margins are ever zero.
        UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
        NSLayoutConstraint *iconLeadingToMargin =
            [_iconTile.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor];
        NSLayoutConstraint *accessoryTrailingToMargin =
            [_accessoryContainer.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor];
        iconLeadingToMargin.priority = UILayoutPriorityDefaultHigh;
        accessoryTrailingToMargin.priority = UILayoutPriorityDefaultHigh;

        [NSLayoutConstraint activateConstraints:@[
            cvWidth,

            iconLeadingToMargin,
            [_iconTile.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor
                                                                constant:kContentFloor],
            _iconCenterYConstraint,
            [_iconTile.widthAnchor constraintEqualToConstant:29],
            [_iconTile.heightAnchor constraintEqualToConstant:29],

            [_iconView.centerXAnchor constraintEqualToAnchor:_iconTile.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconTile.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:22],
            [_iconView.heightAnchor constraintEqualToConstant:22],

            [_labelStack.leadingAnchor constraintEqualToAnchor:_iconTile.trailingAnchor constant:12],
            _labelCenterYConstraint,
            [_labelStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor
                                                               constant:9],
            _labelBottomRegularConstraint,
            [_labelStack.trailingAnchor constraintLessThanOrEqualToAnchor:_accessoryContainer.leadingAnchor
                                                                 constant:-10],

            accessoryTrailingToMargin,
            [_accessoryContainer.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor
                                                                        constant:-kContentFloor],
            _accessoryCenterYRegularConstraint,
            [_slider.leadingAnchor constraintEqualToAnchor:_labelStack.leadingAnchor],
            [_slider.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:52],
        ]];
    }
    return self;
}

- (void)setSliderMode:(BOOL)sliderMode {
    self.slider.hidden = !sliderMode;
    if (sliderMode) {
        self.iconCenterYConstraint.active = NO;
        self.labelCenterYConstraint.active = NO;
        self.labelBottomRegularConstraint.active = NO;
        self.accessoryCenterYRegularConstraint.active = NO;

        self.iconTopSliderConstraint.active = YES;
        self.labelTopSliderConstraint.active = YES;
        self.accessoryCenterYSliderConstraint.active = YES;
        self.sliderTopConstraint.active = YES;
        self.sliderBottomConstraint.active = YES;
    } else {
        self.iconTopSliderConstraint.active = NO;
        self.labelTopSliderConstraint.active = NO;
        self.accessoryCenterYSliderConstraint.active = NO;
        self.sliderTopConstraint.active = NO;
        self.sliderBottomConstraint.active = NO;

        self.iconCenterYConstraint.active = YES;
        self.labelCenterYConstraint.active = YES;
        self.labelBottomRegularConstraint.active = YES;
        self.accessoryCenterYRegularConstraint.active = YES;
    }
}

- (void)layoutSubviews {
    CGFloat accessoryW = self.accessoryContainer.frame.size.width;
    if (accessoryW <= 0) accessoryW = 51.0;
    CGFloat textWidth = self.contentView.layoutMarginsGuide.layoutFrame.size.width
                        - 29 - 12 - 10 - accessoryW;
    if (textWidth > 0) {
        if (self.titleLabel.preferredMaxLayoutWidth != textWidth) {
            self.titleLabel.preferredMaxLayoutWidth = textWidth;
        }
        if (self.descLabel.preferredMaxLayoutWidth != textWidth) {
            self.descLabel.preferredMaxLayoutWidth = textWidth;
        }
    }
    [super layoutSubviews];

#if FBP_DIAG
    // The card is the cell's own background, so both gaps are measured against
    // the cell. The accessory's own subview is reported too: a switch can draw
    // itself wider than the box it was given.
    static NSInteger reported = 0;
    if (reported < 4 && self.window && self.bounds.size.width > 1) {
        reported++;
        CGRect icon = [self convertRect:self.iconTile.bounds fromView:self.iconTile];
        CGRect acc = [self convertRect:self.accessoryContainer.bounds
                              fromView:self.accessoryContainer];
        UIView *inner = self.accessoryContainer.subviews.firstObject;
        CGRect innerRect = inner ? [self convertRect:inner.bounds fromView:inner] : CGRectZero;
        UIEdgeInsets m = self.contentView.layoutMargins;
        UIEdgeInsets cm = self.layoutMargins;
        FBPDiag(@"settings",
                @"w=%.1f cv=%@ cvMargins=(%.1f,%.1f) cellMargins=(%.1f,%.1f) "
                @"icon=%@ acc=%@ inner=%@(%@) gapL=%.1f gapR=%.1f gapRInner=%.1f",
                self.bounds.size.width,
                NSStringFromCGRect(self.contentView.frame),
                m.left, m.right, cm.left, cm.right,
                NSStringFromCGRect(icon), NSStringFromCGRect(acc),
                NSStringFromCGRect(innerRect),
                inner ? NSStringFromClass(inner.class) : @"none",
                CGRectGetMinX(icon),
                self.bounds.size.width - CGRectGetMaxX(acc),
                inner ? self.bounds.size.width - CGRectGetMaxX(innerRect) : -1.0);
    }
#endif
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self setSliderMode:NO];
    [self.slider removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    objc_setAssociatedObject(self.slider, @selector(tag), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self.slider, kFBPSliderValueLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *subview in self.accessoryContainer.subviews) [subview removeFromSuperview];
    for (NSLayoutConstraint *c in self.accessoryContainer.constraints.copy) {
        [self.accessoryContainer removeConstraint:c];
    }
    self.titleLabel.text = nil;
    self.titleLabel.textColor = UIColor.labelColor;
    self.descLabel.text = nil;
    self.descLabel.hidden = YES;
    self.iconView.image = nil;
    self.iconView.tintColor = FBPIconColor();
    self.selectionStyle = UITableViewCellSelectionStyleNone;
}

@end

#pragma mark - Base table controller

@interface FBPTableController : UITableViewController
@end

@implementation FBPTableController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // Pin a fixed dark appearance so the host app's theme can never shift it.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor();
    self.view.tintColor = FBPTintColor();

    // In a UITableViewController self.view *is* the table, so the panel colour has
    // to live on the table itself — setting it clear let the cards show for a
    // frame over whatever was behind during a push/present, which read as the
    // background arriving late and a janky slide. A backgroundView keeps the
    // surface solid through overscroll as well.
    self.tableView.backgroundColor = FBPPanelColor();
    UIView *panelBackground = [[UIView alloc] init];
    panelBackground.backgroundColor = FBPPanelColor();
    self.tableView.backgroundView = panelBackground;
    self.tableView.separatorInset = UIEdgeInsetsZero;      // full-width hairlines
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.08];
    if (@available(iOS 15.0, *)) self.tableView.sectionHeaderTopPadding = 0;
    [self.tableView registerClass:FBPSettingsCell.class forCellReuseIdentifier:kCellIdentifier];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = FBPPanelColor();
    appearance.shadowColor = UIColor.clearColor;
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName : UIColor.whiteColor,
        NSFontAttributeName : FBPFont(20, UIFontWeightSemibold),
    };
    self.navigationController.navigationBar.standardAppearance = appearance;
    self.navigationController.navigationBar.scrollEdgeAppearance = appearance;
    self.navigationController.navigationBar.compactAppearance = appearance;
    self.navigationController.navigationBar.tintColor = FBPTintColor();
}

#pragma mark Spacing (tight, even gaps between cards)

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return section == 0 ? 4 : 12;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return [[UIView alloc] init];
}
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if ([self respondsToSelector:@selector(tableView:titleForFooterInSection:)]) {
        NSString *footer = [(id<UITableViewDataSource>)self tableView:tableView
                                             titleForFooterInSection:section];
        if (footer.length) return UITableViewAutomaticDimension;
    }
    return CGFLOAT_MIN;
}

#pragma mark Cell configuration (shared)

static CGFloat FBPTitleFontSize(NSString *text, CGFloat availableWidth) {
    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    CGFloat baseSize = 16.0;
    if (screenW <= 320.0) {
        baseSize = 14.5;
    } else if (screenW <= 375.0) {
        baseSize = 15.5;
    }
    if (!text.length || availableWidth <= 0) return baseSize;

    UIFont *font = FBPFont(baseSize, UIFontWeightRegular);
    CGSize size = [text sizeWithAttributes:@{ NSFontAttributeName : font }];
    if (size.width <= availableWidth) {
        return baseSize;
    }

    // Attempt to scale down to fit on a single line
    CGFloat minSingleLineSize = screenW <= 320.0 ? 12.0 : 13.0;
    CGFloat scale = availableWidth / size.width;
    CGFloat target = baseSize * scale;
    if (target >= minSingleLineSize) {
        return floor(target * 2.0) / 2.0;
    }

    // If it cannot fit on 1 line even at minSingleLineSize, allow wrapping with a comfortable font size
    return screenW <= 320.0 ? 13.5 : 14.5;
}

- (void)configureCell:(FBPSettingsCell *)cell withRow:(NSDictionary *)row {
    BOOL disabled = [row[kRowDisabled] boolValue];

    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    if (screenW <= 0) screenW = 375.0;
    // Estimated text width: screen width minus card insets (16*2), content insets (16*2), icon (29), spacing (12+10), accessory (51)
    CGFloat estimatedTextWidth = screenW - 32.0 - 134.0;
    if (estimatedTextWidth <= 0) estimatedTextWidth = 150.0;

    NSString *title = row[kRowTitle];
    cell.titleLabel.text = title;
    CGFloat titleSize = FBPTitleFontSize(title, estimatedTextWidth);
    cell.titleLabel.font = FBPFont(titleSize, UIFontWeightRegular);
    cell.titleLabel.textColor = disabled      ? UIColor.tertiaryLabelColor
                              : [row[kRowDanger] boolValue] ? UIColor.systemRedColor
                                                            : UIColor.labelColor;
    NSString *desc = row[kRowDesc];
    cell.descLabel.text = desc;
    cell.descLabel.hidden = (desc.length == 0);
    CGFloat descSize = screenW <= 320.0 ? 11.0 : (screenW <= 375.0 ? 11.5 : 12.0);
    cell.descLabel.font = FBPFont(descSize, UIFontWeightRegular);

    UIImage *icon = FBPSettingsIcon(row[kRowIcon]);
    cell.iconView.image = icon;
    cell.iconView.tintColor = FBPIconColor();

    NSString *type = row[kRowType];
    [cell setSliderMode:[type isEqualToString:kTypeSlider]];

    if ([type isEqualToString:kTypeSwitch]) {
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.onTintColor = FBPTintColor();
        toggle.on = FBPEnabled(row[kRowKey]);
        [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        objc_setAssociatedObject(toggle, @selector(tag), row[kRowKey],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (row[kRowConfirm]) {
            objc_setAssociatedObject(toggle, kFBPSwitchConfirmKey, row[kRowConfirm],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [toggle addTarget:self action:@selector(fbpToggleSwitch:)
         forControlEvents:UIControlEventValueChanged];
        [self setAccessory:toggle inCell:cell];

    } else if ([type isEqualToString:kTypeSlider]) {
        cell.slider.minimumValue = 0.0;
        cell.slider.maximumValue = 1.0;
        NSString *key = row[kRowKey];
        cell.slider.value = [FBPPrefs.shared doubleForKey:key];
        cell.slider.accessibilityLabel = row[kRowTitle];
        cell.slider.continuous = NO;
        __weak UISlider *weakSlider = cell.slider;
        [cell.slider addAction:[UIAction actionWithHandler:^(__kindof UIAction *action) {
            UISlider *slider = weakSlider;
            if (!slider) return;
            [FBPPrefs.shared setDouble:slider.value forKey:key];
            [FBPPrefs.shared commit];
        }] forControlEvents:UIControlEventValueChanged];
    } else if ([type isEqualToString:kTypeInfo]) {
        NSString *link = row[kRowLink];
        UILabel *value = [[UILabel alloc] init];
        value.text = row[kRowValue];
        value.font = FBPFont(15, link.length ? UIFontWeightMedium : UIFontWeightRegular);
        value.textColor = link.length ? FBPTintColor() : UIColor.labelColor;
        value.textAlignment = NSTextAlignmentRight;
        [self setAccessory:value inCell:cell];
        cell.selectionStyle = link.length ? UITableViewCellSelectionStyleDefault
                                          : UITableViewCellSelectionStyleNone;

    } else if ([type isEqualToString:kTypeButton]) {
        // A trailing pill: "Request" to ask for Photos access, or a green
        // "Granted" once it is on. The button is the only control — the row
        // itself does not select. Status is read live, so a reloadData (after a
        // grant, or on the next -viewWillAppear) flips the pill with no stored
        // state.
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        BOOL granted = [self fbpPhotosAddAccessGranted];

        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        [pill setTitle:(granted ? FBPL(@"download.permission.granted")
                                 : FBPL(@"download.permission.request"))
              forState:UIControlStateNormal];
        [pill setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        pill.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
        pill.backgroundColor = granted ? UIColor.systemGreenColor : FBPTintColor();
        pill.layer.cornerRadius = 15.0;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.contentEdgeInsets = UIEdgeInsetsMake(6, 16, 6, 16);
        [pill addTarget:self action:@selector(fbpPhotoPermissionTapped:)
       forControlEvents:UIControlEventTouchUpInside];
        [self setAccessory:pill inCell:cell];

    } else {   // action / category — value and/or chevron
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        NSMutableArray<UIView *> *pieces = [NSMutableArray array];
        NSString *value = row[kRowValue];
        if (value.length) {
            UILabel *valueLabel = [[UILabel alloc] init];
            valueLabel.font = FBPFont(15, UIFontWeightRegular);
            valueLabel.textColor = UIColor.secondaryLabelColor;
            valueLabel.text = value;
            [pieces addObject:valueLabel];
        }
        // The unlock-method row opens an action sheet, so it gets the up/down
        // menu glyph rather than the push chevron the other rows use.
        BOOL isPicker = [row[kRowKey] isEqualToString:kActionPlusMode] ||
                        [row[kRowKey] isEqualToString:kActionCacheSchedule];
        BOOL showChevron = [type isEqualToString:kTypeCategory] ||
                           row[kRowCategory] != nil ||
                           isPicker ||
                           [row[kRowKey] isEqualToString:kActionAppIcon] ||
                           [row[kRowKey] isEqualToString:kActionBadgePreview] ||
                           [row[kRowKey] isEqualToString:kActionStudio] ||
                           [row[kRowKey] isEqualToString:kActionFonts] ||
                           [row[kRowKey] isEqualToString:kActionLanguage] ||
                           [row[kRowKey] isEqualToString:kActionDownloads] ||
                           [row[kRowKey] isEqualToString:kActionWelcome];
        if (showChevron) {
            UIImageView *chevron = [[UIImageView alloc] initWithImage:
                [UIImage fbp_symbolNamed:(isPicker ? @"chevron.up.chevron.down" : @"chevron.right")
                                    size:13 weight:UIImageSymbolWeightSemibold]];
            chevron.tintColor = UIColor.tertiaryLabelColor;
            [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [chevron setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [pieces addObject:chevron];
        }
        if (pieces.count) {
            UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:pieces];
            stack.axis = UILayoutConstraintAxisHorizontal;
            stack.alignment = UIStackViewAlignmentCenter;
            stack.spacing = 7;
            [stack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [stack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [self setAccessory:stack inCell:cell];
        }
    }

    // Frozen, and it has to *look* frozen. Applied last so it covers whatever
    // the branches above put in the cell — the value label, the chevron, the
    // icon — rather than being undone by them. userInteractionEnabled is what
    // actually stops the touch; the colours are what stop the user reaching for
    // it in the first place. Cells are reused, so the enabled case resets every
    // one of these explicitly.
    cell.contentView.alpha = disabled ? 0.4 : 1.0;
    cell.userInteractionEnabled = !disabled;
    if (disabled) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.iconView.tintColor = UIColor.tertiaryLabelColor;
    }
}

- (void)setAccessory:(UIView *)view inCell:(FBPSettingsCell *)cell {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.accessoryContainer addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:cell.accessoryContainer.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:cell.accessoryContainer.trailingAnchor],
        [view.centerYAnchor constraintEqualToAnchor:cell.accessoryContainer.centerYAnchor],
        [view.topAnchor constraintGreaterThanOrEqualToAnchor:cell.accessoryContainer.topAnchor],
        [view.bottomAnchor constraintLessThanOrEqualToAnchor:cell.accessoryContainer.bottomAnchor],
    ]];
    // The switch sizes the container, never a constant: iOS 26 made UISwitch
    // wider than the 51x31 it had been for years, so a fixed width is a
    // conflicting required constraint and the solver picks which one loses.
    if ([view isKindOfClass:UISwitch.class]) {
        [NSLayoutConstraint activateConstraints:@[
            [view.topAnchor constraintEqualToAnchor:cell.accessoryContainer.topAnchor],
            [view.bottomAnchor constraintEqualToAnchor:cell.accessoryContainer.bottomAnchor],
        ]];
    }
}

- (void)fbpToggleSwitch:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, @selector(tag));
    if (!key) return;

    if (sender.isOn && [key isEqualToString:@"lemFaceIDLock"]) {
        [sender setOn:NO animated:NO];
        NSString *reason = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSFaceIDUsageDescription"];
        LAContext *context = [[LAContext alloc] init];
        if (!reason.length || ![context canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:NULL]) {
            [FBPAlert showWithTitle:@"Không thể bật Face ID"
                message:@"Hãy bật Face ID và mật mã thiết bị. IPA cũng phải có mô tả quyền Face ID."
                cancelTitle:nil confirmTitle:@"OK" destructive:NO onConfirm:nil onCancel:nil];
            return;
        }
        sender.enabled = NO;
        [context evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Xác nhận bật khóa LEM Facebook" reply:^(BOOL success, NSError *error) {
            (void)error;
            dispatch_async(dispatch_get_main_queue(), ^{
                sender.enabled = YES;
                if (!success) return;
                [FBPPrefs.shared setBool:YES forKey:key];
                [FBPPrefs.shared commit];
                [sender setOn:YES animated:YES];
            });
        }];
        return;
    }

    NSDictionary *confirm = objc_getAssociatedObject(sender, kFBPSwitchConfirmKey);
    if (sender.isOn && confirm) {
        // Ask before turning this on. Snap the switch back to off first, so a
        // cancel (or a dismiss) leaves both the UI and the stored preference
        // exactly as they were; only the confirm action commits.
        [sender setOn:NO animated:NO];
        [FBPAlert showWithTitle:confirm[@"title"]
                        message:confirm[@"message"]
                    cancelTitle:FBPL(@"common.cancel")
                   confirmTitle:confirm[@"confirm"]
                    destructive:YES
                      onConfirm:^{
            [sender setOn:YES animated:YES];
            [FBPPrefs.shared setBool:YES forKey:key];
            [FBPPrefs.shared commit];
            if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
        }
                       onCancel:nil];
        return;
    }

    [FBPPrefs.shared setBool:sender.isOn forKey:key];
    [FBPPrefs.shared commit];

    // Rows this switch gates have to redraw now, not on the next time the page
    // is opened: turning Facebook Plus off has to grey the unlock-method row
    // while the user is looking at it.
    if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
}

#pragma mark Photos permission

/// Add-only is all a download save needs; a full-access grant covers it too.
- (BOOL)fbpPhotosAddAccessGranted {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
        return (status == PHAuthorizationStatusAuthorized ||
                status == PHAuthorizationStatusLimited);
    }
    return YES;
}

- (void)fbpPhotoPermissionTapped:(UIButton *)sender {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];

        // Never asked yet: let iOS show its "Add Photos Only" prompt in place,
        // then reload so the pill flips to "Granted".
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                                       handler:^(__unused PHAuthorizationStatus granted) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self.tableView reloadData]; });
            }];
            return;
        }

        // Already granted: nothing to ask. The pill already reads "Granted".
        if (status == PHAuthorizationStatusAuthorized ||
            status == PHAuthorizationStatusLimited) {
            return;
        }
    }

    // Denied or restricted: iOS will not prompt again, so Settings is the only
    // way back on. -viewWillAppear reloads on return, flipping the pill if it
    // was changed there.
    NSURL *settings = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (settings && [UIApplication.sharedApplication canOpenURL:settings]) {
        [UIApplication.sharedApplication openURL:settings options:@{} completionHandler:nil];
    }
}

@end

#pragma mark - Row builders (shared helpers)

static NSDictionary *FBPSwitchRow(NSString *key, NSString *title, NSString *desc, NSString *icon) {
    NSMutableDictionary *row = [@{ kRowType : kTypeSwitch, kRowKey : key,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    return row;
}
// A switch that asks for confirmation the moment it is turned on. `alertTitle` /
// `alertMessage` / `confirmButton` are the alert's text; cancelling leaves the
// switch off and writes nothing (see fbpToggleSwitch:).
static NSDictionary *FBPActionRow(NSString *action, NSString *title, NSString *desc,
                                  NSString *icon, BOOL danger) {
    NSMutableDictionary *row = [@{ kRowType : kTypeAction, kRowKey : action,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    if (danger) row[kRowDanger] = @YES;
    return row;
}
static NSDictionary *FBPInfoRow(NSString *title, NSString *value, NSString *icon, NSString *link) {
    NSMutableDictionary *row = [@{ kRowType : kTypeInfo, kRowTitle : title,
                                   kRowValue : value, kRowIcon : icon } mutableCopy];
    if (link.length) row[kRowLink] = link;
    return row;
}
static NSDictionary *FBPSection(NSString *footer, NSArray *rows) {
    NSMutableDictionary *s = [@{ kSecRows : rows } mutableCopy];
    if (footer.length) s[kSecFooter] = footer;
    return s;
}

/// The "Request Permission" row: a title with a trailing pill that asks for (or
/// reports) add-only Photos access, so a save that Photos refused can be put
/// right from the Downloads page itself.
static NSDictionary *FBPPhotoPermissionRow(void) {
    return @{ kRowType : kTypeButton,
              kRowTitle : FBPL(@"download.permission.title"),
              kRowIcon : @"photo.badge.plus" };
}

/// The download manager row, with the number of running downloads as its
/// trailing value.
///
/// Built by its own function rather than inline because the count is read at
/// build time and the category list is rebuilt in -viewWillAppear, so walking
/// back into Settings from anywhere shows a current number.
static NSDictionary *FBPDownloadManagerRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionDownloads, FBPL(@"download.manager.title"),
                      FBPL(@"download.manager.rowDesc"), @"arrow.down.circle", NO) mutableCopy];

    NSUInteger active = FBPDownloadStore.shared.activeCount;
    if (active > 0) {
        row[kRowValue] = [NSString stringWithFormat:FBPL(@"download.manager.activeCount"),
                                                    (long)active];
    }
    return row;
}

// The Facebook Plus unlock-method picker. Shows the current mode as its trailing
// value; tapping it opens an action sheet (see plusModeTapped).

// The automatic-sweep schedule. Shows the chosen setting as its trailing value;
// tapping it opens an action sheet (see presentCacheSchedulePicker).
static NSDictionary *FBPCacheScheduleRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionCacheSchedule, FBPL(@"row.cacheschedule.title"),
                      FBPL(@"row.cacheschedule.desc"), @"clock.arrow.circlepath", NO) mutableCopy];

    NSString *choice = [FBPPrefs.shared stringForKey:FBPKeyCacheSchedule];
    if ([choice isEqualToString:@"12"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.12h");
    } else if ([choice isEqualToString:@"24"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.24h");
    } else {
        row[kRowValue] = FBPL(@"row.cacheschedule.off");
    }
    // With the launch switch on, every launch already sweeps and the schedule
    // never gets a turn. Offering it there invites a change that does nothing,
    // so it is frozen instead — muted, and not tappable.
    if (FBPEnabled(FBPKeyAutoClearCache)) row[kRowDisabled] = @YES;
    return row;
}

/// YES when turning this switch changes whether *other* rows are usable, so the
/// table has to be redrawn rather than just the switch moved.
static BOOL FBPRowGatesOtherRows(NSString *key) {
    return [key isEqualToString:FBPKeyMetaPlus] ||
           [key isEqualToString:FBPKeyAutoClearCache];
}

#pragma mark - Category definitions

/// The categories as written: each has a title, summary, menu glyph, and the
/// grouped sections shown on its own page. Read through FBPCategories(), which
/// decides the order they are shown in.
static NSArray<NSDictionary *> *FBPCategoryCatalog(void) {
    return @[
        @{ kRowTitle : FBPL(@"cat.ads.title"), kRowDesc : FBPL(@"cat.ads.summary"),
           kRowIcon : @"ads", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoAds, FBPL(@"row.noads.title"), FBPL(@"row.noads.desc"), @"ads"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoRecs, FBPL(@"row.norecs.title"), FBPL(@"row.norecs.desc"), @"magic"),
                FBPSwitchRow(FBPKeyNoReels, FBPL(@"row.noreels.title"), nil, @"reels"),
                FBPSwitchRow(FBPKeyNoReelsRecommended, FBPL(@"row.noreelsrecommended.title"), FBPL(@"row.noreelsrecommended.desc"), @"reels"),
                FBPSwitchRow(FBPKeyNoThreads, FBPL(@"row.nothreads.title"), FBPL(@"row.nothreads.desc"), @"at"),
            ]),
            FBPSection(FBPL(@"footer.feedClutter"), @[
                FBPSwitchRow(FBPKeyNoPYMK, FBPL(@"row.nopymk.title"), nil, @"people"),
                FBPSwitchRow(FBPKeyNoGroupSuggestions, FBPL(@"row.nogroups.title"), nil, @"group"),
                FBPSwitchRow(FBPKeyNoSuggestedPages, FBPL(@"row.nosuggestedpages.title"), nil, @"group"),
                FBPSwitchRow(FBPKeyNoSurveys, FBPL(@"row.nosurveys.title"), FBPL(@"row.nosurveys.desc"), @"magic"),
                FBPSwitchRow(FBPKeyNoCommentProductBanner, FBPL(@"row.nocommentbanner.title"), FBPL(@"row.nocommentbanner.desc"), @"ads"),
                FBPSwitchRow(FBPKeyNoCommentEmojiBar, FBPL(@"row.nocommentemojibar.title"), FBPL(@"row.nocommentemojibar.desc"), @"ads"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.confirm.title"), kRowDesc : FBPL(@"cat.confirm.summary"),
           kRowIcon : @"alert", kRowCategory : @[
            FBPSection(FBPL(@"footer.confirm"), @[
                FBPSwitchRow(FBPKeyFeedLike, FBPL(@"row.feedlike.title"), FBPL(@"row.feedlike.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmComment, FBPL(@"row.confirmcomment.title"), FBPL(@"row.confirmcomment.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmShare, FBPL(@"row.confirmshare.title"), FBPL(@"row.confirmshare.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmPost, FBPL(@"row.confirmpost.title"), FBPL(@"row.confirmpost.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmFriend, FBPL(@"row.confirmfriend.title"), FBPL(@"row.confirmfriend.desc"), @"people"),
                FBPSwitchRow(FBPKeyConfirmFollow, FBPL(@"row.confirmfollow.title"), FBPL(@"row.confirmfollow.desc"), @"group"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.stories.title"), kRowDesc : FBPL(@"cat.stories.summary"),
           kRowIcon : @"incognito", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoMainStories, FBPL(@"row.nomainstories.title"), FBPL(@"row.nomainstories.desc"), @"incognito"),
                FBPSwitchRow(FBPKeyNoStories, FBPL(@"row.nostories.title"), FBPL(@"row.nostories.desc"), @"incognito"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAnonymousStories, FBPL(@"row.anonstories.title"), FBPL(@"row.anonstories.desc"), @"incognito"),
                FBPSwitchRow(FBPKeyNoAutoNext, FBPL(@"row.noautonext.title"), nil, @"reels"),
                FBPSwitchRow(FBPKeyNoStoryPYMK, FBPL(@"row.nostorypymk.title"), FBPL(@"row.nostorypymk.desc"), @"people"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.downloads.title"), kRowDesc : FBPL(@"cat.downloads.summary"),
           kRowIcon : @"download", kRowCategory : @[
            // The manager sits at the top of the category, above the switches
            // that decide whether downloads happen at all: it is the one row
            // here the user comes back to repeatedly rather than sets once.
            FBPSection(nil, @[
                FBPDownloadManagerRow(),
                FBPPhotoPermissionRow(),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyReelsDownloaderEnabled, FBPL(@"row.downloadreels.title"), FBPL(@"row.downloadreels.desc"), @"download"),
                FBPSwitchRow(FBPKeyStoryDownloaderEnabled, FBPL(@"row.downloadstories.title"), FBPL(@"row.downloadstories.desc"), @"download"),
                FBPSwitchRow(FBPKeyDownloadQualityPicker, FBPL(@"row.downloadquality.title"), FBPL(@"row.downloadquality.desc"), @"arrow.down.circle"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.appearance.title"), kRowDesc : FBPL(@"cat.appearance.summary"),
           kRowIcon : @"magic", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(@"lemGlassEnabled", @"Liquid Glass", @"Kính trên các bề mặt tương thích", @"square.on.square"),
                FBPSwitchRow(@"lemPureGlass", @"Pure Glass", @"Vật liệu kính trong suốt", @"drop"),
                FBPSwitchRow(@"lemOpticalHighlights", @"Phản sáng quang học", @"Viền sáng nhẹ, nháy khi thanh tab thu gọn hoặc mở lại", @"sparkle"),
                @{ kRowType : kTypeSlider, kRowKey : @"lemGlassTransparency", kRowTitle : @"Độ trong suốt", kRowIcon : @"slider.horizontal.3" },
                FBPSwitchRow(@"lemGlassHeader", @"Kính thanh tiêu đề", nil, @"rectangle.topthird.inset.filled"),
                FBPSwitchRow(@"lemGlassComments", @"Kính bình luận (Beta)", nil, @"bubble.left"),
                FBPSwitchRow(@"lemGlassElastic", @"Đàn hồi", nil, @"waveform.path"),
                FBPSwitchRow(@"lemGlassAutoCompact", @"Thu gọn kính theo cuộn", nil, @"arrow.down.right.and.arrow.up.left"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyDisableHDR, FBPL(@"row.disablehdr.title"), FBPL(@"row.disablehdr.desc"), @"sun.max"),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionAppIcon, FBPL(@"row.appicon.title"), FBPL(@"row.appicon.desc"), @"app.badge.fill", NO),
                FBPActionRow(kActionBadgePreview, @"LEM Profile Badges", @"13 mẫu biểu tượng • Demo và trang trí LEM", @"sparkles", NO),
                FBPActionRow(kActionFonts, FBPL(@"row.fonts.title"), FBPL(@"row.fonts.desc"), @"textformat", NO),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.sidebar.title"), kRowDesc : FBPL(@"cat.sidebar.summary"),
           kRowIcon : @"line.3.horizontal", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyHideSidebarUpgrades, FBPL(@"row.hidesidebarupgrades.title"), nil, @"line.3.horizontal"),
                FBPSwitchRow(FBPKeyHideSidebarAlsoFromMeta, FBPL(@"row.hidesidebaralsometa.title"), nil, @"line.3.horizontal"),
            ]),
        ]},
        @{ kRowTitle : @"Premium Demo", kRowDesc : @"Chỉ minh họa, không có quyền lợi trả phí",
           kRowIcon : @"crown.fill", kRowCategory : @[
            FBPSection(nil, @[
                FBPInfoRow(@"Premium Demo", @"Mô phỏng", @"crown.fill", nil),
                FBPInfoRow(@"Quyền lợi thực tế", @"Không kích hoạt", @"lock.fill", nil),
            ]),
        ]},
        @{ kRowTitle : @"Hiệu năng & an toàn", kRowDesc : @"Nhiệt độ • Pin • Khôi phục giao diện",
           kRowIcon : @"gauge", kRowCategory : @[
            FBPSection(@"Chế độ an toàn chỉ tắt các hiệu ứng đồ họa LEM, không vô hiệu hóa toàn bộ tweak. Mở lại Facebook nếu giao diện chưa phục hồi.", @[
                FBPSwitchRow(@"lemGraphicsSafeMode", @"Chế độ an toàn đồ họa", @"Tạm tắt kính và trang trí", @"shield"),
                FBPSwitchRow(@"lemThermalGuard", @"Bảo vệ nhiệt", @"Tắt kính khi iOS báo nhiệt độ nghiêm trọng", @"thermometer"),
                FBPSwitchRow(@"lemSmartPerformance", @"Tiết kiệm pin", @"Giảm hiệu ứng khi bật chế độ nguồn điện thấp", @"battery.75"),
            ]),
        ]},
        @{ kRowTitle : @"Phân tích tài khoản", kRowDesc : @"Bạn bè • Follower • Lịch sử cục bộ",
           kRowIcon : @"chart.xyaxis.line", kRowCategory : @[
            FBPSection(@"Lưu số liệu từ chính trang cá nhân của bạn. Không tự truy xuất Facebook hoặc sử dụng dữ liệu giả.", @[
                FBPActionRow(kActionAnalyzer, @"LEM Profile Analyzer", @"Số liệu, biến động và biểu đồ", @"chart.line.uptrend.xyaxis", NO),
            ]),
        ]},
        @{ kRowTitle : @"Tùy chỉnh thanh tab", kRowDesc : @"Ẩn tab tùy chọn trên giao diện tương thích",
           kRowIcon : @"rectangle.split.3x1", kRowCategory : @[
            FBPSection(@"Trang chủ và Menu luôn được giữ. Mở lại Facebook nếu tab chưa cập nhật.", @[
                FBPSwitchRow(@"lemHideReelsTab", @"Ẩn Reels", nil, @"play.rectangle"),
                FBPSwitchRow(@"lemHideGroupsTab", @"Ẩn Nhóm", nil, @"person.3"),
                FBPSwitchRow(@"lemHideMarketplaceTab", @"Ẩn Marketplace", nil, @"storefront"),
                FBPSwitchRow(@"lemHideFriendsTab", @"Ẩn Bạn bè", nil, @"person.2"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.general.title"), kRowDesc : FBPL(@"cat.general.summary"),
           kRowIcon : @"setting", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(@"lemFaceIDLock", @"Khóa Face ID (Beta)", @"Khóa giao diện khi quay lại ứng dụng; dùng mật mã máy nếu cần", @"faceid"),
                FBPSwitchRow(FBPKeyLinksInSafari, FBPL(@"row.linksinsafari.title"), FBPL(@"row.linksinsafari.desc"), @"safari.fill"),
                FBPActionRow(kActionLanguage, FBPL(@"row.language.title"), nil, @"globe", NO),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAutoClearCache, FBPL(@"row.autoclear.title"), nil, @"arrow.triangle.2.circlepath"),
                FBPCacheScheduleRow(),
                FBPActionRow(kActionClearCache, FBPL(@"row.clearcache.title"), nil, @"trash.fill", NO),
                FBPActionRow(kActionCheckUpdate, FBPL(@"row.checkupdate.title"), FBPL(@"row.checkupdate.desc"), @"arrow.down.circle", NO),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionReset, FBPL(@"row.reset.title"), nil, @"arrow.counterclockwise", YES),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.logs.title"), kRowDesc : FBPL(@"cat.logs.summary"),
           kRowIcon : @"ladybug.fill", kRowCategory : @[
            FBPSection(nil, @[
                FBPInfoRow(FBPL(@"logs.recordedlines"),
                           [NSString stringWithFormat:@"%lu", (unsigned long)FBPLogLineCount()],
                           @"doc.text", nil),
                FBPSwitchRow(FBPKeyLogsKeep, FBPL(@"row.logskeep.title"),
                             FBPL(@"row.logskeep.desc"), @"tray.and.arrow.down.fill"),
#if FBP_DIAG
                FBPSwitchRow(FBPKeyOLEDGreyDiag, FBPL(@"row.oledgreydiag.title"),
                             FBPL(@"row.oledgreydiag.desc"), @"ladybug.fill"),
#endif
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionLogExport, FBPL(@"row.logexport.title"),
                             FBPL(@"row.logexport.desc"), @"square.and.arrow.up", NO),
                FBPActionRow(kActionLogClear, FBPL(@"row.logclear.title"),
                             FBPL(@"row.logclear.desc"), @"trash.fill", NO),
            ]),
        ]},
    ];
}

/// The categories in the order the menu shows them: alphabetical by the title
/// the user is actually reading, rather than the order they happen to be
/// written in above.
///
/// Sorted here and not by reordering the catalog, because the catalog is
/// written in the order the features were built and the titles are translated:
/// A to Z in English is not A to Z in Arabic or Japanese, so the order has to
/// be decided after the strings are resolved. -localizedStandardCompare: is the
/// comparison the Finder sorts filenames with, which is the one that treats
/// case, accents and digits the way the current language expects.
///
/// Nothing depends on the position: a pushed page is matched back to its
/// category by glyph (see -reloadCurrentCategory), never by index.
static NSArray<NSDictionary *> *FBPCategories(void) {
    return [FBPCategoryCatalog() sortedArrayUsingComparator:
        ^NSComparisonResult(NSDictionary *first, NSDictionary *second) {
        NSString *left = first[kRowTitle];
        NSString *right = second[kRowTitle];
        return [left localizedStandardCompare:right];
    }];
}

// LEM's isolated badge design preview. Never changes a Facebook account,
// profile view, verification property, network request or entitlement.
// Imported artwork stays in a separately labeled preview library. Never
// forward imported images to the live Facebook presentation hooks.
static NSURL *LEMIconFolder(void) {
    NSURL *base = [[[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
        inDomains:NSUserDomainMask] firstObject];
    NSURL *folder = [base URLByAppendingPathComponent:@"LEMCustomIcons" isDirectory:YES];
    if (folder) [[NSFileManager defaultManager] createDirectoryAtURL:folder
        withIntermediateDirectories:YES attributes:nil error:NULL];
    return folder;
}
static NSURL *LEMIconURL(NSString *identifier) {
    if (!identifier.length || ![[NSUUID alloc] initWithUUIDString:identifier]) return nil;
    return [LEMIconFolder() URLByAppendingPathComponent:[identifier stringByAppendingPathExtension:@"png"]];
}
static UIImage *LEMIconRead(NSString *identifier) {
    NSURL *url = LEMIconURL(identifier);
    return url ? [[UIImage imageWithContentsOfFile:url.path] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] : nil;
}
static NSString *LEMIconSave(UIImage *image) {
    NSData *png = image ? UIImagePNGRepresentation(image) : nil;
    if (!png.length) return nil;
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSURL *url = LEMIconURL(identifier);
    return url && [png writeToURL:url options:NSDataWritingAtomic error:NULL] ? identifier : nil;
}
static UIImage *LEMIconDecode(NSURL *url) {
    if (!url) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@256,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES};
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) return nil;
    UIImage *image = [UIImage imageWithCGImage:thumbnail];
    CGImageRelease(thumbnail);
    return image;
}

@interface FBPLEMIconLibraryController : UITableViewController
@property(nonatomic,strong) NSMutableArray<NSString *> *identifiers;
@property(nonatomic,copy) void (^onSelect)(NSString *);
@property(nonatomic,copy) void (^onDelete)(NSString *);
@end
@implementation FBPLEMIconLibraryController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Kho icon • Demo";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.identifiers = [NSMutableArray array];
    NSURL *folder = LEMIconFolder();
    NSArray<NSURL *> *files = folder ? [[NSFileManager defaultManager]
        contentsOfDirectoryAtURL:folder includingPropertiesForKeys:@[NSURLContentModificationDateKey]
        options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL] : @[];
    files = [files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a,NSURL *b) {
        NSDate *ad=nil,*bd=nil;
        [a getResourceValue:&ad forKey:NSURLContentModificationDateKey error:NULL];
        [b getResourceValue:&bd forKey:NSURLContentModificationDateKey error:NULL];
        return [(bd ?: NSDate.distantPast) compare:(ad ?: NSDate.distantPast)];
    }];
    for (NSURL *file in files) {
        NSString *identifier = file.lastPathComponent.stringByDeletingPathExtension;
        if ([file.pathExtension.lowercaseString isEqualToString:@"png"] &&
            [[NSUUID alloc] initWithUUIDString:identifier]) [self.identifiers addObject:identifier];
    }
    self.tableView.rowHeight = 64;
    if (!self.identifiers.count) {
        UILabel *empty = [[UILabel alloc] init];
        empty.text = @"Chưa có icon. Quay lại để nhập ảnh.";
        empty.textColor = UIColor.secondaryLabelColor;
        empty.textAlignment = NSTextAlignmentCenter;
        empty.numberOfLines = 0;
        self.tableView.backgroundView = empty;
    }
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section; return self.identifiers.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"LEMIcon"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"LEMIcon"];
    NSString *identifier = self.identifiers[indexPath.row];
    UIImage *original = LEMIconRead(identifier);
    if (original) {
        UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40,40)];
        cell.imageView.image = [r imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
            CGFloat scale = MIN(40.0/original.size.width,40.0/original.size.height);
            CGSize sz = CGSizeMake(original.size.width*scale,original.size.height*scale);
            [original drawInRect:CGRectMake((40-sz.width)/2,(40-sz.height)/2,sz.width,sz.height)];
        }];
    } else cell.imageView.image = [UIImage systemImageNamed:@"photo"];
    cell.textLabel.text = [NSString stringWithFormat:@"Icon %ld",(long)indexPath.row+1];
    cell.detailTextLabel.text = @"Màu gốc • Xem trước";
    cell.accessoryType = [identifier isEqualToString:[FBPPrefs.shared stringForKey:@"lemBadgePreviewImage"]] ?
        UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *identifier = self.identifiers[indexPath.row];
    if (self.onSelect && LEMIconRead(identifier)) self.onSelect(identifier);
    [self.navigationController popViewControllerAnimated:YES];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSString *identifier = self.identifiers[indexPath.row];
    NSURL *url = LEMIconURL(identifier);
    if (!url || ![[NSFileManager defaultManager] removeItemAtURL:url error:NULL]) return;
    if (self.onDelete) self.onDelete(identifier);
    [self.identifiers removeObjectAtIndex:indexPath.row];
    [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}
@end

@interface FBPLEMStudioController : UIViewController
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UILabel *brandPreview;
@property(nonatomic,strong) UIImageView *emojiPreview;
@property(nonatomic,strong) UIView *glassPreview;
@property(nonatomic,strong) UISegmentedControl *motion;
@property(nonatomic,strong) UISlider *speed;
@property(nonatomic,strong) UISlider *glass;
@property(nonatomic,strong) UILabel *glassValue;
@property(nonatomic,strong) UITextField *nameField;
@property(nonatomic,strong) UITextField *hexField;
@property(nonatomic,strong) UITextField *sequenceField;
@property(nonatomic,strong) NSTimer *previewTimer;
@property(nonatomic,strong) NSArray<UIStackView *> *studioPages;
@property(nonatomic,strong) UISegmentedControl *studioTabs;
@property(nonatomic,strong) UIButton *themePicker;
@property(nonatomic,strong) UIButton *effectPicker;
@property(nonatomic,strong) UISegmentedControl *effectDensity;
@property(nonatomic,strong) UISwitch *themeSwitch;
@property(nonatomic,strong) UITextField *baseField;
@property(nonatomic,strong) UITextField *cardField;
@property(nonatomic,strong) UIView *themeSample;
@property(nonatomic,strong) UILabel *christmasNote;
@end
@implementation FBPLEMStudioController
- (UILabel *)label:(NSString *)text {
    UILabel *l=[[UILabel alloc] init]; l.text=text; l.numberOfLines=0; l.font=[UIFont systemFontOfSize:15]; return l;
}
- (void)addSwitch:(NSString *)title key:(NSString *)key {
    UIStackView *row=[[UIStackView alloc] init]; row.alignment=UIStackViewAlignmentCenter; row.spacing=10;
    [row addArrangedSubview:[self label:title]];
    [row addArrangedSubview:[[UIView alloc] init]];
    UISwitch *sw=[[UISwitch alloc] init]; sw.accessibilityIdentifier=key; sw.on=FBPEnabled(key); sw.onTintColor=LEMStudioColor();
    [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    [row addArrangedSubview:sw]; [self.stack addArrangedSubview:row];
}
- (UITextField *)field:(NSString *)title key:(NSString *)key fallback:(NSString *)fallback {
    [self.stack addArrangedSubview:[self label:title]];
    UITextField *field=[[UITextField alloc] init]; field.borderStyle=UITextBorderStyleRoundedRect;
    field.text=[FBPPrefs.shared stringForKey:key] ?: fallback; field.accessibilityIdentifier=key;
    field.autocorrectionType=UITextAutocorrectionTypeNo; field.returnKeyType=UIReturnKeyDone;
    [field addTarget:self action:@selector(saveField:) forControlEvents:UIControlEventEditingDidEnd];
    [field addTarget:self action:@selector(doneField:) forControlEvents:UIControlEventEditingDidEndOnExit];
    [self.stack addArrangedSubview:field]; return field;
}
- (UIStackView *)studioPage {
    UIStackView *page=[[UIStackView alloc] init]; page.axis=UILayoutConstraintAxisVertical; page.spacing=14; return page;
}
- (void)studioTabChanged:(UISegmentedControl *)tabs {
    [self.view endEditing:YES];
    for (NSUInteger i=0;i<self.studioPages.count;i++) self.studioPages[i].hidden=(i!=(NSUInteger)tabs.selectedSegmentIndex);
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"Chủ đề & giao diện"; self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    self.view.backgroundColor=FBPPanelColor();
    UIScrollView *scroll=[[UIScrollView alloc] init]; scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag; [self.view addSubview:scroll];
    self.stack=[[UIStackView alloc] init]; self.stack.axis=UILayoutConstraintAxisVertical; self.stack.spacing=14;
    self.stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:self.stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [self.stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [self.stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [self.stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [self.stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]]];
    self.brandPreview=[self label:@"lembook"]; self.brandPreview.font=[UIFont systemFontOfSize:30 weight:UIFontWeightHeavy];
    [self.stack addArrangedSubview:self.brandPreview];
    UIStackView *line=[[UIStackView alloc] init]; line.alignment=UIStackViewAlignmentCenter; line.spacing=8;
    [line addArrangedSubview:[self label:@"Trang cá nhân"]];
    self.emojiPreview=[[UIImageView alloc] init]; self.emojiPreview.contentMode=UIViewContentModeScaleAspectFit;
    [self.emojiPreview.widthAnchor constraintEqualToConstant:28].active=YES;
    [self.emojiPreview.heightAnchor constraintEqualToConstant:28].active=YES;
    [line addArrangedSubview:self.emojiPreview]; [line addArrangedSubview:[[UIView alloc] init]];
    [self.stack addArrangedSubview:line];
    self.glassPreview=[[UIView alloc] init]; self.glassPreview.layer.cornerRadius=18;
    [self.glassPreview.heightAnchor constraintEqualToConstant:42].active=YES; [self.stack addArrangedSubview:self.glassPreview];
    UIStackView *rootStack=self.stack;
    self.studioTabs=[[UISegmentedControl alloc] initWithItems:@[@"Chủ đề",@"Hiệu ứng",@"Logo",@"Kính"]];
    self.studioTabs.selectedSegmentIndex=0;
    self.studioTabs.selectedSegmentTintColor=[LEMStudioColor() colorWithAlphaComponent:0.6];
    [self.studioTabs addTarget:self action:@selector(studioTabChanged:) forControlEvents:UIControlEventValueChanged];
    [rootStack addArrangedSubview:self.studioTabs];
    UIStackView *theme=[self studioPage], *flowers=[self studioPage], *identity=[self studioPage], *glass=[self studioPage];
    self.studioPages=@[theme,flowers,identity,glass];
    for (UIStackView *page in self.studioPages) [rootStack addArrangedSubview:page];
    self.stack=theme;
    [self addThemeControls];
    self.stack=identity;
    [self addSwitch:@"Tên tùy chỉnh trong Facebook" key:@"lemStudioBranding"];
    self.nameField=[self field:@"Tên logo (tối đa 24 ký tự)" key:@"lemStudioBrand" fallback:@"lembook"];
    self.stack=flowers;
    [self addSwitch:@"Hiệu ứng rơi trên bảng tin" key:@"lemSakuraPetals"];
    [self.stack addArrangedSubview:[self label:@"Kiểu hiệu ứng"]];
    self.effectPicker=[self studioButton:@"Chọn hiệu ứng" action:@selector(chooseEffect:)];
    [self.stack addArrangedSubview:self.effectPicker];
    [self.stack addArrangedSubview:[self label:@"Mật độ hoa rơi"]];
    UISegmentedControl *density=[[UISegmentedControl alloc] initWithItems:@[@"Ít · 12",@"Vừa · 20",@"Nhiều · 30"]];
    density.accessibilityIdentifier=@"lemSakuraDensity";
    self.effectDensity=density;
    density.selectedSegmentIndex=MAX(0,MIN(2,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemSakuraDensity"]));
    density.selectedSegmentTintColor=[LEMStudioColor() colorWithAlphaComponent:0.6];
    [density addTarget:self action:@selector(sakuraOption:) forControlEvents:UIControlEventValueChanged];
    [self.stack addArrangedSubview:density];
    UILabel *petalNote=[self label:@"Tự tắt khi tiết kiệm pin hoặc giảm chuyển động. Hiệu ứng chạy trên bảng tin khi bật chủ đề."]; petalNote.textColor=UIColor.secondaryLabelColor; [self.stack addArrangedSubview:petalNote];
    self.stack=glass;
    [self addSwitch:@"Màu nhấn nút & Story (Beta)" key:@"lemSakuraAccent"];
    [self addSwitch:@"Kính màu khi tắt chủ đề" key:@"lemStudioPink"];
    [self addSwitch:@"Liquid Glass 2.0" key:@"lemGlassEnabled"];
    [self addSwitch:@"Đàn hồi khi chuyển trạng thái" key:@"lemGlassElastic"];
    [self addSwitch:@"Thu gọn kính theo cuộn native" key:@"lemGlassAutoCompact"];
    [self addSwitch:@"Pure Glass" key:@"lemPureGlass"];
    [self addSwitch:@"OLED đen khi tắt chủ đề" key:FBPKeyOLED];
    [self addSwitch:@"Đường phân cách bài viết" key:FBPKeyOLEDDividers];
    [self addSwitch:@"Giảm hiệu ứng khi pin yếu" key:@"lemSmartPerformance"];
    [self addSwitch:@"Glass Comments (Beta)" key:@"lemGlassComments"];
    self.glassValue=[self label:@"Độ trong suốt của kính"]; [self.stack addArrangedSubview:self.glassValue];
    self.glass=[[UISlider alloc] init]; self.glass.minimumValue=0; self.glass.maximumValue=1; self.glass.minimumTrackTintColor=LEMStudioColor(); self.glass.maximumTrackTintColor=[UIColor.whiteColor colorWithAlphaComponent:0.25];
    self.glass.value=[FBPPrefs.shared doubleForKey:@"lemGlassTransparency"]; [self.glass addTarget:self action:@selector(sliders:) forControlEvents:UIControlEventValueChanged]; [self.stack addArrangedSubview:self.glass];
    self.stack=identity;
    [self.stack addArrangedSubview:[self label:@"Animated Emoji (trang cá nhân và icon nổi)"]];
    self.motion=[[UISegmentedControl alloc] initWithItems:@[@"Tắt",@"Glow",@"Nhảy",@"Pulse",@"Lắc",@"Fade"]];
    self.motion.selectedSegmentTintColor=[LEMStudioColor() colorWithAlphaComponent:0.6];
    self.motion.selectedSegmentIndex=MAX(0,MIN(5,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemStudioMotion"]));
    [self.motion addTarget:self action:@selector(sliders:) forControlEvents:UIControlEventValueChanged]; [self.stack addArrangedSubview:self.motion];
    [self.stack addArrangedSubview:[self label:@"Tốc độ chuyển động"]];
    self.speed=[[UISlider alloc] init]; self.speed.minimumValue=0.5; self.speed.maximumValue=2; self.speed.minimumTrackTintColor=LEMStudioColor(); self.speed.maximumTrackTintColor=[UIColor.whiteColor colorWithAlphaComponent:0.25];
    self.speed.value=[FBPPrefs.shared doubleForKey:@"lemStudioSpeed"]; [self.speed addTarget:self action:@selector(sliders:) forControlEvents:UIControlEventValueChanged]; [self.stack addArrangedSubview:self.speed];
    [self addSwitch:@"Tự đổi emoji mỗi 6 giây (trang cá nhân)" key:@"lemStudioRotate"];
    self.sequenceField=[self field:@"Chuỗi emoji trang trí, cách nhau bằng dấu cách" key:@"lemStudioSequence" fallback:@"🐰 🌸 🦋 💖"];
    UILabel *note=[self label:@"Thay đổi chỉ trên máy này. Ảnh tự nhập và huy hiệu xác minh không dùng cho hiệu ứng cạnh tên. RichText inline chưa hỗ trợ chuyển động."]; note.textColor=UIColor.secondaryLabelColor; [self.stack addArrangedSubview:note];
    self.stack=rootStack;
    [self studioTabChanged:self.studioTabs];
    [self refresh];
}
- (UIButton *)studioButton:(NSString *)title action:(SEL)action {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg=[UIButtonConfiguration tintedButtonConfiguration];
    cfg.title=title; cfg.baseForegroundColor=LEMStudioColor();
    button.configuration=cfg;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:42].active=YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (NSArray<NSArray<NSString *> *> *)themePresets {
    return @[
        @[@"Sakura",@"#160E18",@"#251925",@"#F58AB3"],
        @[@"OLED",@"#000000",@"#181818",@"#FFFFFF"],
        @[@"Ocean",@"#071722",@"#102B3D",@"#68C9F5"],
        @[@"Lavender",@"#171022",@"#29203D",@"#BD9AF7"],
        @[@"Luxury Gold",@"#12110D",@"#292319",@"#D4B882"],
        @[@"Matcha",@"#101B13",@"#203326",@"#A6C98A"],
        @[@"Snow",@"#111D2D",@"#20334A",@"#D4EAFF"],
        @[@"Crimson",@"#1C0B10",@"#321820",@"#FF526E"],
        @[@"Noel 🎄",@"#210C0F",@"#38161B",@"#F1D08A"]
    ];
}
- (void)addThemeControls {
    UIStackView *row=[[UIStackView alloc] init]; row.alignment=UIStackViewAlignmentCenter;
    [row addArrangedSubview:[self label:@"Áp dụng chủ đề"]];
    [row addArrangedSubview:[[UIView alloc] init]];
    self.themeSwitch=[[UISwitch alloc] init]; self.themeSwitch.accessibilityIdentifier=@"lemStudioSakura";
    self.themeSwitch.on=LEMThemeEnabled(); self.themeSwitch.onTintColor=LEMStudioColor();
    [self.themeSwitch addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    [row addArrangedSubview:self.themeSwitch]; [self.stack addArrangedSubview:row];
    self.themePicker=[self studioButton:@"Chọn chủ đề" action:@selector(chooseTheme:)];
    [self.stack addArrangedSubview:self.themePicker];
    self.themeSample=[[UIView alloc] init]; self.themeSample.layer.cornerRadius=14;
    [self.themeSample.heightAnchor constraintEqualToConstant:48].active=YES;
    [self.stack addArrangedSubview:self.themeSample];
    self.baseField=[self field:@"Màu nền chính · HEX" key:@"lemThemeBase" fallback:@"#160E18"];
    self.cardField=[self field:@"Màu bài viết & menu · HEX" key:@"lemThemeCard" fallback:@"#251925"];
    self.hexField=[self field:@"Màu nhấn · HEX" key:@"lemStudioColor" fallback:@"#F58AB3"];
    [self.stack addArrangedSubview:[self studioButton:@"Lưu / tải bộ màu cá nhân" action:@selector(themeLibrary:)]];
    self.christmasNote=[self label:@"🎄 Christmas Night: đỏ rượu vang, mũ Noel, dây đèn ấm, tuyết đọng trên kính và quà rơi. Chọn Noel sẽ bật hiệu ứng, mật độ 30 và kính."];
    self.christmasNote.textColor=UIColor.secondaryLabelColor; [self.stack addArrangedSubview:self.christmasNote];
    UILabel *note=[self label:@"Chủ đề dùng bảng màu tối để chữ dễ đọc. Chọn preset hoặc nhập màu HEX riêng. Chữ và hình ảnh gốc được giữ nguyên."];
    note.textColor=UIColor.secondaryLabelColor; [self.stack addArrangedSubview:note];
}
- (void)showStudioSheet:(UIAlertController *)sheet from:(UIButton *)sender {
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=sender;
    sheet.popoverPresentationController.sourceRect=sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)applyTheme:(NSArray<NSString *> *)entry {
    if (entry.count!=4 || !LEMThemeDarkHex(entry[1]) || !LEMThemeDarkHex(entry[2]) || !LEMThemeHex(entry[3])) return;
    [FBPPrefs.shared setString:entry[0] forKey:@"lemThemeName"];
    [FBPPrefs.shared setString:entry[1] forKey:@"lemThemeBase"];
    [FBPPrefs.shared setString:entry[2] forKey:@"lemThemeCard"];
    [FBPPrefs.shared setString:entry[3] forKey:@"lemStudioColor"];
    [FBPPrefs.shared setBool:YES forKey:@"lemStudioSakura"];
    if ([entry[0] isEqualToString:@"Noel 🎄"]) {
        [FBPPrefs.shared setDouble:7 forKey:@"lemSakuraFlowerStyle"];
        [FBPPrefs.shared setDouble:2 forKey:@"lemSakuraDensity"];
        [FBPPrefs.shared setBool:YES forKey:@"lemSakuraPetals"];
        [FBPPrefs.shared setBool:YES forKey:@"lemSakuraAccent"];
        [FBPPrefs.shared setBool:YES forKey:@"lemGlassEnabled"];
    }
    self.baseField.text=entry[1]; self.cardField.text=entry[2]; self.hexField.text=entry[3];
    self.themeSwitch.on=YES; [FBPPrefs.shared commit]; [self refresh];
}
- (void)chooseTheme:(UIButton *)sender {
    [self.view endEditing:YES];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"Chọn chủ đề" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    for (NSArray<NSString *> *entry in [self themePresets]) {
        [sheet addAction:[UIAlertAction actionWithTitle:entry[0] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[weakSelf applyTheme:entry];}]];
    }
    [self showStudioSheet:sheet from:sender];
}
- (NSArray<NSString *> *)savedTheme:(NSUInteger)slot {
    NSString *key=[NSString stringWithFormat:@"lemThemeSlot%lu",(unsigned long)slot];
    NSString *json=[FBPPrefs.shared stringForKey:key];
    id value=json.length?[NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL]:nil;
    if (![value isKindOfClass:NSArray.class] || [value count]!=4) return nil;
    for (id item in value) if (![item isKindOfClass:NSString.class]) return nil;
    return value;
}
- (void)themeLibrary:(UIButton *)sender {
    [self.view endEditing:YES];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"Kho theme cá nhân" message:@"3 ô lưu, lưu lại sẽ thay bộ màu cũ trong ô đó." preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    for (NSUInteger i=1;i<=3;i++) {
        NSArray<NSString *> *saved=[self savedTheme:i];
        if (saved) [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Tải ô %lu · %@",(unsigned long)i,saved[0]] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[weakSelf applyTheme:saved];}]];
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Lưu vào ô %lu",(unsigned long)i] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
            NSArray *entry=@[[FBPPrefs.shared stringForKey:@"lemThemeName"] ?: @"Custom",
                [FBPPrefs.shared stringForKey:@"lemThemeBase"] ?: @"#160E18",
                [FBPPrefs.shared stringForKey:@"lemThemeCard"] ?: @"#251925",
                [FBPPrefs.shared stringForKey:@"lemStudioColor"] ?: @"#F58AB3"];
            NSData *data=[NSJSONSerialization dataWithJSONObject:entry options:0 error:NULL];
            if (data) {
                NSString *key=[NSString stringWithFormat:@"lemThemeSlot%lu",(unsigned long)i];
                [FBPPrefs.shared setString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] forKey:key];
                [FBPPrefs.shared commit];
            }
            [weakSelf refresh];
        }]];
    }
    [self showStudioSheet:sheet from:sender];
}
- (NSArray<NSString *> *)effectNames {
    return @[@"Hoa anh đào 🌸",@"Cánh hoa",@"Trái tim 🩷",@"Hoa hỗn hợp",@"Tuyết ❄️",@"Lá phong 🍁",@"Ngôi sao ⭐",@"Noel 🎄❄️"];
}
- (void)chooseEffect:(UIButton *)sender {
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"Kiểu hiệu ứng" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf=self;
    NSArray<NSString *> *names=[self effectNames];
    for (NSUInteger i=0;i<names.count;i++) [sheet addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        [FBPPrefs.shared setDouble:i forKey:@"lemSakuraFlowerStyle"]; [FBPPrefs.shared commit]; [weakSelf refresh];
    }]];
    [self showStudioSheet:sheet from:sender];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; __weak typeof(self) weakSelf=self;
    self.previewTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer){ [weakSelf refresh]; }];
    [self refresh];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.view endEditing:YES]; [self.previewTimer invalidate]; self.previewTimer=nil; }
- (void)sakuraOption:(UISegmentedControl *)control {
    [FBPPrefs.shared setDouble:control.selectedSegmentIndex forKey:control.accessibilityIdentifier];
    [FBPPrefs.shared commit];
}
- (void)toggle:(UISwitch *)sw { [FBPPrefs.shared setBool:sw.on forKey:sw.accessibilityIdentifier]; [FBPPrefs.shared commit]; [self refresh]; }
- (void)doneField:(UITextField *)f { [f resignFirstResponder]; }
- (void)saveField:(UITextField *)f {
    NSString *value=[f.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (f==self.hexField || f==self.baseField || f==self.cardField) {
        BOOL surface=(f!=self.hexField);
        NSString *valid=LEMThemeHex(value);
        if (!valid || (surface && !LEMThemeDarkHex(valid))) {
            f.text=[FBPPrefs.shared stringForKey:f.accessibilityIdentifier];
            UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Màu chưa hợp lệ"
                message:surface?@"Nhập màu HEX 6 ký tự, nền tối (mỗi kênh RGB tối đa 60 hex) để chữ trắng dễ đọc.":@"Nhập mã HEX 6 ký tự, ví dụ #F58AB3."
                preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            if (!self.presentedViewController && self.view.window) [self presentViewController:alert animated:YES completion:nil];
            return;
        }
        value=valid;
        if (![[FBPPrefs.shared stringForKey:f.accessibilityIdentifier] isEqualToString:value]) {
            [FBPPrefs.shared setString:@"Custom" forKey:@"lemThemeName"];
            [FBPPrefs.shared setBool:YES forKey:@"lemStudioSakura"]; self.themeSwitch.on=YES;
        }
    } else if (f==self.nameField && (!value.length || value.length>24)) value=@"lembook";
    else if (f==self.sequenceField && value.length>256) value=@"🐰 🌸 🦋 💖";
    f.text=value; [FBPPrefs.shared setString:value forKey:f.accessibilityIdentifier]; [FBPPrefs.shared commit]; [self refresh];
}
- (void)color:(UIButton *)button { self.hexField.text=button.accessibilityIdentifier; [self saveField:self.hexField]; }
- (void)sliders:(id)sender { (void)sender; [FBPPrefs.shared setDouble:self.motion.selectedSegmentIndex forKey:@"lemStudioMotion"]; [FBPPrefs.shared setDouble:self.speed.value forKey:@"lemStudioSpeed"]; [FBPPrefs.shared setDouble:self.glass.value forKey:@"lemGlassTransparency"]; [FBPPrefs.shared commit]; [self refresh]; }
- (void)refresh {
    self.view.backgroundColor=FBPPanelColor();
    self.themeSample.backgroundColor=LEMThemeSurface(1);
    self.christmasNote.hidden=!LEMChristmasTheme();
    self.themeSample.layer.borderWidth=LEMChristmasTheme()?1:0;
    self.themeSample.layer.borderColor=LEMChristmasTheme()?LEMChristmasGold().CGColor:NULL;
    self.effectDensity.selectedSegmentIndex=MAX(0,MIN(2,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemSakuraDensity"]));
    for (UIStackView *page in self.studioPages) {
        for (UIView *row in page.arrangedSubviews) if ([row isKindOfClass:UIStackView.class]) {
            for (UIView *child in ((UIStackView *)row).arrangedSubviews) if ([child isKindOfClass:UISwitch.class]) {
                UISwitch *sw=(UISwitch *)child;
                if (sw.accessibilityIdentifier.length) sw.on=FBPEnabled(sw.accessibilityIdentifier);
                sw.onTintColor=LEMStudioColor();
            }
        }
    }
    NSString *name=[FBPPrefs.shared stringForKey:@"lemThemeName"] ?: @"Sakura";
    UIButtonConfiguration *themeCfg=self.themePicker.configuration; themeCfg.title=[@"Chủ đề: " stringByAppendingString:name]; themeCfg.baseForegroundColor=LEMStudioColor(); self.themePicker.configuration=themeCfg;
    UIButtonConfiguration *effectCfg=self.effectPicker.configuration;
    NSInteger effect=MAX(0,MIN(7,(NSInteger)[FBPPrefs.shared doubleForKey:@"lemSakuraFlowerStyle"]));
    effectCfg.title=[self effectNames][effect]; effectCfg.baseForegroundColor=LEMStudioColor(); self.effectPicker.configuration=effectCfg;
    self.themeSwitch.onTintColor=LEMStudioColor();
    UIColor *color=LEMStudioColor(); self.brandPreview.text=LEMThemeBrand([FBPPrefs.shared stringForKey:@"lemStudioBrand"]);
    self.brandPreview.textColor=color; self.glassPreview.backgroundColor=[color colorWithAlphaComponent:(1-self.glass.value)*0.24];
    self.glassValue.text=[NSString stringWithFormat:@"Độ trong suốt của kính: %.0f%%",self.glass.value*100];
    self.glass.minimumTrackTintColor=color; self.speed.minimumTrackTintColor=color;
    self.motion.selectedSegmentTintColor=[color colorWithAlphaComponent:0.6];
    self.studioTabs.selectedSegmentTintColor=[color colorWithAlphaComponent:0.6];
    self.emojiPreview.image=LEMStudioRotatingEmoji() ?: LEMDecorativeEmojiImage() ?: LEMRenderEmoji(@"🐰");
    LEMStudioAnimate(self.emojiPreview);
}
@end

@interface FBPLEMBadgePreviewController : UIViewController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic,strong) UIImageView *badgeView;
@property(nonatomic,strong) UILabel *selectionLabel;
@property(nonatomic,strong) UILabel *sizeLabel;
@property(nonatomic,strong) NSLayoutConstraint *badgeWidth;
@property(nonatomic,strong) NSLayoutConstraint *badgeHeight;
@property(nonatomic,strong) NSArray<NSDictionary *> *models;
@property(nonatomic,strong) UISegmentedControl *palette;
@property(nonatomic,strong) UISlider *sizeSlider;
@property(nonatomic,strong) UISlider *gapSlider;
@property(nonatomic,strong) UISlider *verticalSlider;
@property(nonatomic,strong) UILabel *gapLabel;
@property(nonatomic,strong) UILabel *verticalLabel;
@property(nonatomic,strong) UIStackView *badgeLine;
@property(nonatomic,strong) UILabel *previewName;
@property(nonatomic,strong) UISwitch *glowSwitch;
@property(nonatomic,strong) UISwitch *profileSwitch;
@property(nonatomic,strong) UISwitch *everywhereSwitch;
@property(nonatomic,strong) UITextField *profileName;
@property(nonatomic,strong) NSArray<UIButton *> *choices;
@property(nonatomic) NSInteger selected;
@property(nonatomic,strong) UILabel *customStatus;
- (void)refreshPreview;
@end

@implementation FBPLEMBadgePreviewController

- (UILabel *)label:(NSString *)text size:(CGFloat)size bold:(BOOL)bold {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = FBPFont(size, bold ? UIFontWeightSemibold : UIFontWeightRegular);
    label.textColor = UIColor.labelColor;
    label.numberOfLines = 0;
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LEM Profile Badges";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor();
    self.models = @[
        @{@"title":@"Tích xanh", @"symbol":@"checkmark.circle.fill", @"color":@0x168AFF},
        @{@"title":@"Tích vàng", @"symbol":@"checkmark.circle.fill", @"color":@0xE9B949},
        @{@"title":@"Tích bạc", @"symbol":@"checkmark.circle.fill", @"color":@0xA8B5C7},
        @{@"title":@"Hoàng gia", @"symbol":@"crown.fill", @"color":@0xEBC46C},
        @{@"title":@"Kim cương", @"symbol":@"diamond.fill", @"color":@0x66D9FF},
        @{@"title":@"Khiên bảo vệ", @"symbol":@"shield.lefthalf.filled", @"color":@0x36C98B},
        @{@"title":@"Ngôi sao", @"symbol":@"star.fill", @"color":@0xF8CC53},
        @{@"title":@"Ngọn lửa", @"symbol":@"flame.fill", @"color":@0xFF7043},
        @{@"title":@"Trái tim", @"symbol":@"heart.fill", @"color":@0xFF548B},
        @{@"title":@"Ngôi sao LEM", @"symbol":@"sparkles", @"color":@0xBF99FF},
        @{@"title":@"Mặt trăng", @"symbol":@"moon.stars.fill", @"color":@0xC1CCFF},
        @{@"title":@"Tia sét", @"symbol":@"bolt.fill", @"color":@0xF5DE60},
        @{@"title":@"Thỏ", @"symbol":@"hare.fill", @"color":@0xF7B6D2},
    ];
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    UILabel *notice = [self label:@"DEMO • Mẫu thiết kế — không phải xác minh Meta" size:14 bold:YES];
    notice.textColor = UIColor.systemYellowColor;
    [stack addArrangedSubview:notice];

    UIStackView *preview = [[UIStackView alloc] init];
    preview.axis = UILayoutConstraintAxisVertical;
    preview.spacing = 10;
    preview.backgroundColor = FBPCardColor();
    preview.layer.cornerRadius = 18;
    preview.layoutMarginsRelativeArrangement = YES;
    preview.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18,18,18,18);
    UIStackView *line = [[UIStackView alloc] init];
    line.alignment = UIStackViewAlignmentCenter;
    line.spacing = 8;
    UIImageView *avatar = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.crop.circle.fill"]];
    avatar.tintColor = UIColor.secondaryLabelColor;
    avatar.contentMode = UIViewContentModeScaleAspectFit;
    [NSLayoutConstraint activateConstraints:@[
        [avatar.widthAnchor constraintEqualToConstant:42],
        [avatar.heightAnchor constraintEqualToConstant:42]
    ]];
    [line addArrangedSubview:avatar];
    UILabel *name = [self label:@"Hồ sơ mẫu" size:17 bold:YES];
    [name setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [line addArrangedSubview:name];
    self.badgeLine = line;
    self.previewName = name;
    self.badgeView = [[UIImageView alloc] init];
    self.badgeView.contentMode = UIViewContentModeScaleAspectFit;
    self.badgeWidth = [self.badgeView.widthAnchor constraintEqualToConstant:20];
    self.badgeHeight = [self.badgeView.heightAnchor constraintEqualToConstant:20];
    [NSLayoutConstraint activateConstraints:@[self.badgeWidth,self.badgeHeight]];
    [line addArrangedSubview:self.badgeView];
    [line addArrangedSubview:[[UIView alloc] init]];
    [preview addArrangedSubview:line];
    self.selectionLabel = [self label:@"DEMO" size:14 bold:YES];
    [preview addArrangedSubview:self.selectionLabel];
    [stack addArrangedSubview:preview];

    [stack addArrangedSubview:[self label:@"Chọn biểu tượng" size:17 bold:YES]];
    NSMutableArray<UIButton *> *choices = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)self.models.count; i += 3) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = 8;
        for (NSInteger j = i; j < i+3; j++) {
            if (j >= (NSInteger)self.models.count) { [row addArrangedSubview:[[UIView alloc] init]]; continue; }
            NSDictionary *model = self.models[j];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
            config.title = model[@"title"];
            config.image = [UIImage systemImageNamed:model[@"symbol"]];
            config.imagePlacement = NSDirectionalRectEdgeTop;
            config.imagePadding = 7;
            config.baseBackgroundColor = FBPCardColor();
            config.baseForegroundColor = [self colorForValue:[model[@"color"] unsignedIntValue]];
            config.contentInsets = NSDirectionalEdgeInsetsMake(10,3,10,3);
            button.configuration = config;
            button.tag = j;
            [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
            [button.heightAnchor constraintGreaterThanOrEqualToConstant:78].active = YES;
            [row addArrangedSubview:button];
            [choices addObject:button];
        }
        [stack addArrangedSubview:row];
    }
    self.choices = choices;
    [stack addArrangedSubview:[self label:@"Custom Icon" size:17 bold:YES]];
    self.customStatus = [self label:@"Emoji trang trí cạnh tên; ảnh nhập chỉ xem trước Demo." size:13 bold:NO];
    self.customStatus.textColor = UIColor.secondaryLabelColor;
    [stack addArrangedSubview:self.customStatus];
    NSArray *actions = @[@[@"Chọn ảnh từ thư viện",@"photo.on.rectangle",NSStringFromSelector(@selector(pickPhoto))],
        @[@"Nhập ảnh từ Tệp",@"folder",NSStringFromSelector(@selector(pickFile))],
        @[@"Emoji nguyên bản",@"face.smiling",NSStringFromSelector(@selector(pickEmoji))],
        @[@"Kho icon đã lưu",@"square.grid.2x2",NSStringFromSelector(@selector(openIconLibrary))],
        @[@"Quay về icon có sẵn",@"arrow.uturn.backward",NSStringFromSelector(@selector(clearCustom))]];
    for (NSArray *action in actions) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
        cfg.title = action[0]; cfg.image = [UIImage systemImageNamed:action[1]];
        cfg.imagePadding = 10;
        button.configuration = cfg;
        button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [button addTarget:self action:NSSelectorFromString(action[2]) forControlEvents:UIControlEventTouchUpInside];
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [stack addArrangedSubview:button];
    }
    [stack addArrangedSubview:[self label:@"Màu sắc" size:17 bold:YES]];
    self.palette = [[UISegmentedControl alloc] initWithItems:@[@"Gốc",@"Xanh",@"Vàng",@"Hồng",@"Tím"]];
    [self.palette addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.palette];
    self.sizeLabel = [self label:@"Kích thước" size:16 bold:YES];
    [stack addArrangedSubview:self.sizeLabel];
    self.sizeSlider = [[UISlider alloc] init];
    self.sizeSlider.minimumValue = 12;
    self.sizeSlider.maximumValue = 30;
    [self.sizeSlider addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.sizeSlider];
    self.gapLabel = [self label:@"Khoảng cách ngang" size:16 bold:YES];
    [stack addArrangedSubview:self.gapLabel];
    self.gapSlider = [[UISlider alloc] init];
    self.gapSlider.minimumValue = 0;
    self.gapSlider.maximumValue = 32;
    self.gapSlider.accessibilityLabel = @"Khoảng cách ngang";
    [self.gapSlider addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.gapSlider];
    self.verticalLabel = [self label:@"Căn cao thấp" size:16 bold:YES];
    [stack addArrangedSubview:self.verticalLabel];
    self.verticalSlider = [[UISlider alloc] init];
    self.verticalSlider.minimumValue = -12;
    self.verticalSlider.maximumValue = 12;
    self.verticalSlider.accessibilityLabel = @"Căn cao thấp";
    [self.verticalSlider addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.verticalSlider];
    UIStackView *glow = [[UIStackView alloc] init];
    glow.alignment = UIStackViewAlignmentCenter;
    [glow addArrangedSubview:[self label:@"Phát sáng nhẹ" size:16 bold:NO]];
    [glow addArrangedSubview:[[UIView alloc] init]];
    self.glowSwitch = [[UISwitch alloc] init];
    [self.glowSwitch addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [glow addArrangedSubview:self.glowSwitch];
    [stack addArrangedSubview:glow];

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"Khôi phục mặc định" forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(resetPreview) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:reset];
    [stack addArrangedSubview:[self label:@"Trang trí tên trên máy này (Beta)" size:17 bold:YES]];
    UILabel *hint = [self label:@"Nhập đúng tên hiển thị. Căn khoảng cách và độ cao bằng hai thanh trượt. Dấu tích tròn là biểu tượng trang trí, không phải xác minh Meta." size:13 bold:NO];
    hint.textColor = UIColor.secondaryLabelColor;
    [stack addArrangedSubview:hint];
    self.profileName = [[UITextField alloc] init];
    self.profileName.borderStyle = UITextBorderStyleRoundedRect;
    self.profileName.placeholder = @"Tên hiển thị chính xác";
    self.profileName.text = [FBPPrefs.shared stringForKey:@"lemProfileDecorationName"];
    [self.profileName addTarget:self action:@selector(saveProfileDecoration:) forControlEvents:UIControlEventEditingDidEnd];
    [stack addArrangedSubview:self.profileName];
    UIStackView *profileRow = [[UIStackView alloc] init];
    profileRow.alignment = UIStackViewAlignmentCenter;
    [profileRow addArrangedSubview:[self label:@"Hiện cạnh tên" size:16 bold:NO]];
    [profileRow addArrangedSubview:[[UIView alloc] init]];
    self.profileSwitch = [[UISwitch alloc] init];
    self.profileSwitch.on = FBPEnabled(@"lemProfileDecorationEnabled");
    [self.profileSwitch addTarget:self action:@selector(saveProfileDecoration:) forControlEvents:UIControlEventValueChanged];
    [profileRow addArrangedSubview:self.profileSwitch];
    [stack addArrangedSubview:profileRow];
    UIStackView *allRow = [[UIStackView alloc] init];
    allRow.alignment = UIStackViewAlignmentCenter;
    allRow.spacing = 10;
    [allRow addArrangedSubview:[self label:@"Bài viết và bình luận (Beta)" size:16 bold:NO]];
    [allRow addArrangedSubview:[[UIView alloc] init]];
    self.everywhereSwitch = [[UISwitch alloc] init];
    self.everywhereSwitch.on = FBPEnabled(@"lemBadgeEverywhere");
    [self.everywhereSwitch addTarget:self action:@selector(saveProfileDecoration:) forControlEvents:UIControlEventValueChanged];
    [allRow addArrangedSubview:self.everywhereSwitch];
    [stack addArrangedSubview:allRow];
    UILabel *scopeHint = [self label:@"Chỉ icon trang trí tương thích. Các dấu tích tròn hiện chỉ hỗ trợ trang cá nhân. Tên nằm trong dòng trạng thái dài chỉ được trang trí nếu lớp chữ hỗ trợ." size:13 bold:NO];
    scopeHint.textColor = UIColor.secondaryLabelColor;
    [stack addArrangedSubview:scopeHint];
    self.selected = MAX(0, MIN((NSInteger)self.models.count - 1, (NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewIndex"]));
    self.palette.selectedSegmentIndex = MAX(0, MIN(4, (NSInteger)[FBPPrefs.shared doubleForKey:@"lemBadgePreviewPalette"]));
    self.sizeSlider.value = MAX(12, MIN(30, [FBPPrefs.shared doubleForKey:@"lemBadgePreviewSize"]));
    self.glowSwitch.on = FBPEnabled(@"lemBadgePreviewGlow");
    self.gapSlider.value = MAX(0, MIN(32, [FBPPrefs.shared doubleForKey:@"lemBadgeGap"]));
    self.verticalSlider.value = MAX(-12, MIN(12, [FBPPrefs.shared doubleForKey:@"lemBadgeVertical"]));
    [self refreshPreview];
}
- (UIColor *)colorForValue:(unsigned int)value {
    return [UIColor colorWithRed:((value >> 16) & 255)/255.0
        green:((value >> 8) & 255)/255.0 blue:(value & 255)/255.0 alpha:1.0];
}
- (void)customMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Custom Icon" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)selectImage:(NSString *)identifier {
    [FBPPrefs.shared setString:identifier forKey:@"lemBadgePreviewImage"];
    [FBPPrefs.shared commit];
    [self refreshPreview];
}
- (void)importFinished:(NSString *)identifier {
    if (identifier.length) [self selectImage:identifier];
    else [self customMessage:@"Không đọc được ảnh hoặc không lưu được tệp."];
}
- (void)pickPhoto {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.filter = PHPickerFilter.imagesFilter;
    cfg.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) return;
        NSString *type = UTTypeImage.identifier;
        for (NSString *candidate in provider.registeredTypeIdentifiers) {
            if ([[UTType typeWithIdentifier:candidate] conformsToType:UTTypeImage]) { type = candidate; break; }
        }
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
            NSString *identifier = error ? nil : LEMIconSave(LEMIconDecode(url));
            dispatch_async(dispatch_get_main_queue(), ^{ [self importFinished:identifier]; });
        }];
    }];
}
- (void)pickFile {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *url = urls.firstObject;
    if (!url) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSString *identifier = LEMIconSave(LEMIconDecode(url));
        if (scoped) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{ [self importFinished:identifier]; });
    });
}
- (void)pickEmoji {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Emoji nguyên bản"
        message:@"Nhập 1 emoji từ bàn phím, ví dụ 😂 🐰 😍. Emoji trang trí tương thích sẽ hiện cạnh tên, ảnh và ký hiệu khác chỉ xem trước."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder=@"🐰";
        field.autocorrectionType=UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Sử dụng" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!value.length || value.length>32 || [value rangeOfComposedCharacterSequenceAtIndex:0].length != value.length) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf customMessage:@"Hãy nhập đúng một emoji."]; });
            return;
        }
        if ([LEMDecorativeEmojiChoices() containsObject:value]) {
            [FBPPrefs.shared setString:value forKey:@"lemBadgeEmoji"];
            [FBPPrefs.shared setString:@"" forKey:@"lemBadgePreviewImage"];
            [FBPPrefs.shared commit];
            [weakSelf refreshPreview];
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf customMessage:@"Emoji này chưa hỗ trợ cạnh tên. Hãy chọn emoji cảm xúc, động vật, hoa hoặc trái tim từ bàn phím."]; });
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)openIconLibrary {
    FBPLEMIconLibraryController *library = [[FBPLEMIconLibraryController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak typeof(self) weakSelf=self;
    library.onSelect = ^(NSString *identifier) { [weakSelf selectImage:identifier]; };
    library.onDelete = ^(NSString *identifier) {
        if ([identifier isEqualToString:[FBPPrefs.shared stringForKey:@"lemBadgePreviewImage"]]) {
            [FBPPrefs.shared setString:@"" forKey:@"lemBadgePreviewImage"];
            [FBPPrefs.shared commit];
            [weakSelf refreshPreview];
        }
    };
    [self.navigationController pushViewController:library animated:YES];
}
- (void)clearCustom {
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgeEmoji"];
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgePreviewImage"];
    [FBPPrefs.shared commit];
    [self refreshPreview];
}
- (void)choose:(UIButton *)button {
    self.selected = button.tag;
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgeEmoji"];
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgePreviewImage"];
    [self changed:button];
    [FBPPrefs.shared commit];
}
- (void)changed:(id)sender {
    (void)sender;
    [FBPPrefs.shared setDouble:self.selected forKey:@"lemBadgePreviewIndex"];
    [FBPPrefs.shared setDouble:self.palette.selectedSegmentIndex forKey:@"lemBadgePreviewPalette"];
    [FBPPrefs.shared setDouble:self.sizeSlider.value forKey:@"lemBadgePreviewSize"];
    [FBPPrefs.shared setBool:self.glowSwitch.on forKey:@"lemBadgePreviewGlow"];
    [FBPPrefs.shared setDouble:roundf(self.gapSlider.value) forKey:@"lemBadgeGap"];
    [FBPPrefs.shared setDouble:roundf(self.verticalSlider.value) forKey:@"lemBadgeVertical"];
    // Store local preview settings only. No global appearance-change broadcast.
    [self refreshPreview];
}
- (void)saveProfileDecoration:(id)sender {
    (void)sender;
    NSString *name = [self.profileName.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if (name.length == 0) [self.profileSwitch setOn:NO animated:YES];
    [FBPPrefs.shared setString:name forKey:@"lemProfileDecorationName"];
    [FBPPrefs.shared setBool:self.profileSwitch.on forKey:@"lemProfileDecorationEnabled"];
    [FBPPrefs.shared setBool:self.everywhereSwitch.on forKey:@"lemBadgeEverywhere"];
    [FBPPrefs.shared commit];
}
- (void)resetPreview {
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgeEmoji"];
    [FBPPrefs.shared setString:@"" forKey:@"lemBadgePreviewImage"];
    self.selected = 0;
    self.palette.selectedSegmentIndex = 0;
    self.sizeSlider.value = 19;
    self.gapSlider.value = 14;
    self.verticalSlider.value = 0;
    self.glowSwitch.on = NO;
    [self changed:nil];
    [FBPPrefs.shared commit];
}
- (void)refreshPreview {
    NSDictionary *model = self.models[self.selected];
    NSArray<NSNumber *> *colors = @[@0,@0x168AFF,@0xE9B949,@0xFF548B,@0xBF99FF];
    NSInteger p = self.palette.selectedSegmentIndex;
    unsigned int rgb = p > 0 && p < (NSInteger)colors.count ? colors[p].unsignedIntValue : [model[@"color"] unsignedIntValue];
    UIColor *color = [self colorForValue:rgb];
    CGFloat size = roundf(self.sizeSlider.value);
    self.badgeWidth.constant = size;
    self.badgeHeight.constant = size;
    UIImage *imported = LEMIconRead([FBPPrefs.shared stringForKey:@"lemBadgePreviewImage"]);
    UIImage *emoji = LEMDecorativeEmojiImage();
    UIImage *image = imported ?: emoji ?: [UIImage systemImageNamed:model[@"symbol"]];
    BOOL originalColor = imported != nil || emoji != nil;
    self.palette.enabled = !originalColor;
    self.customStatus.text = imported ? @"Ảnh màu gốc • Chỉ xem trước Demo. Muốn đổi icon cạnh tên, hãy chọn Emoji nguyên bản." :
        emoji ? @"Emoji màu gốc • Có thể hiện cạnh tên trên giao diện tương thích." :
        @"Emoji trang trí cạnh tên; ảnh nhập chỉ xem trước Demo.";
    self.badgeView.image = image ?: [UIImage systemImageNamed:@"star.fill"];
    self.badgeView.tintColor = color;
    self.badgeView.layer.shadowColor = color.CGColor;
    self.badgeView.layer.shadowOpacity = self.glowSwitch.on ? 0.65 : 0;
    self.badgeView.layer.shadowRadius = 6;
    self.badgeView.layer.shadowOffset = CGSizeZero;
    self.selectionLabel.text = [NSString stringWithFormat:@"DEMO • %@ • Không xác minh",imported ? @"Ảnh tự chọn" : emoji ? LEMSelectedDecorativeEmoji() : model[@"title"]];
    self.sizeLabel.text = [NSString stringWithFormat:@"Kích thước: %.0f pt",size];
    CGFloat gap = roundf(self.gapSlider.value);
    CGFloat vertical = roundf(self.verticalSlider.value);
    self.gapLabel.text = [NSString stringWithFormat:@"Khoảng cách ngang: %.0f pt",gap];
    self.verticalLabel.text = [NSString stringWithFormat:@"Căn cao thấp: %+.0f pt",vertical];
    [self.badgeLine setCustomSpacing:gap afterView:self.previewName];
    self.badgeView.transform = CGAffineTransformMakeTranslation(0, vertical);
    for (UIButton *button in self.choices) {
        button.layer.cornerRadius = 10;
        button.layer.borderWidth = !originalColor && button.tag == self.selected ? 2 : 0;
        button.layer.borderColor = color.CGColor;
        button.accessibilityTraits = UIAccessibilityTraitButton | (!originalColor && button.tag == self.selected ? UIAccessibilityTraitSelected : 0);
    }
}
@end

#pragma mark - Category detail page


#pragma mark - LEM Profile Analyzer (local, explicit snapshots)

static NSString *const kLEMAnalyzerKey = @"lemAnalyzerSnapshotsV1";

static NSArray<NSDictionary *> *LEMAnalyzerRead(void) {
    NSString *raw = [FBPPrefs.shared stringForKey:kLEMAnalyzerKey];
    NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length) return @[];
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![object isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSDictionary *> *valid = [NSMutableArray array];
    for (id entry in (NSArray *)object) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        if (![entry[@"friends"] isKindOfClass:NSNumber.class] ||
            ![entry[@"followers"] isKindOfClass:NSNumber.class] ||
            ![entry[@"time"] isKindOfClass:NSNumber.class]) continue;
        if ([entry[@"friends"] longLongValue] < 0 || [entry[@"followers"] longLongValue] < 0 ||
            [entry[@"friends"] longLongValue] > 1000000000LL ||
            [entry[@"followers"] longLongValue] > 1000000000LL ||
            [entry[@"time"] doubleValue] <= 0) continue;
        [valid addObject:entry];
    }
    [valid sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"time"] compare:b[@"time"]];
    }];
    return valid.count > 180 ? [valid subarrayWithRange:NSMakeRange(valid.count - 180, 180)] : valid;
}

static BOOL LEMAnalyzerWrite(NSArray<NSDictionary *> *entries) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:entries options:0 error:NULL];
    if (!data) return NO;
    NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!raw) return NO;
    [FBPPrefs.shared setString:raw forKey:kLEMAnalyzerKey];
    [FBPPrefs.shared commit];
    return YES;
}

static NSNumber *LEMAnalyzerCount(NSString *text) {
    NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!clean.length || clean.length > 10 ||
        [clean rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound) return nil;
    long long value = clean.longLongValue;
    return value <= 1000000000LL ? @(value) : nil;
}

static NSString *LEMAnalyzerNumber(NSNumber *value) {
    return [NSNumberFormatter localizedStringFromNumber:value numberStyle:NSNumberFormatterDecimalStyle];
}

static NSString *LEMAnalyzerDate(NSNumber *time) {
    return [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:time.doubleValue]
        dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
}

@interface LEMAnalyzerGraph : UIView
@property(nonatomic, copy) NSArray<NSDictionary *> *entries;
@property(nonatomic, copy) NSString *metric;
@property(nonatomic, strong) UIColor *lineColor;
@end
@implementation LEMAnalyzerGraph
- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGRect plot = CGRectInset(self.bounds, 14, 14);
    if (plot.size.width <= 0 || plot.size.height <= 0 || !self.entries.count) return;
    double lo = [self.entries.firstObject[self.metric] doubleValue];
    double hi = lo;
    for (NSDictionary *entry in self.entries) {
        double value = [entry[self.metric] doubleValue];
        lo = MIN(lo, value); hi = MAX(hi, value);
    }
    UIColor *grid = UIColor.separatorColor;
    [grid setStroke];
    UIBezierPath *guides = [UIBezierPath bezierPath]; guides.lineWidth = 0.5;
    for (NSInteger i = 0; i < 3; i++) {
        CGFloat y = CGRectGetMinY(plot) + plot.size.height * i / 2.0;
        [guides moveToPoint:CGPointMake(CGRectGetMinX(plot), y)];
        [guides addLineToPoint:CGPointMake(CGRectGetMaxX(plot), y)];
    }
    [guides stroke];
    double start = [self.entries.firstObject[@"time"] doubleValue];
    double finish = [self.entries.lastObject[@"time"] doubleValue];
    UIBezierPath *line = [UIBezierPath bezierPath]; line.lineWidth = 2.5;
    line.lineJoinStyle = kCGLineJoinRound;
    [self.lineColor setStroke]; [self.lineColor setFill];
    NSUInteger i = 0;
    for (NSDictionary *entry in self.entries) {
        double x = finish > start ? ([entry[@"time"] doubleValue] - start) / (finish - start) : 0.5;
        double value = [entry[self.metric] doubleValue];
        double y = hi > lo ? (value - lo) / (hi - lo) : 0.5;
        CGPoint p = CGPointMake(CGRectGetMinX(plot) + x * plot.size.width,
                                 CGRectGetMaxY(plot) - y * plot.size.height);
        if (i++ == 0) [line moveToPoint:p]; else [line addLineToPoint:p];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x-2.5,p.y-2.5,5,5)] fill];
    }
    [line stroke];
}
@end

@interface LEMProfileAnalyzerController : UIViewController
@property(nonatomic, strong) UIStackView *stack;
@end
@implementation LEMProfileAnalyzerController
- (UILabel *)label:(NSString *)text size:(CGFloat)size secondary:(BOOL)secondary {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:secondary ? UIFontWeightRegular : UIFontWeightSemibold];
    label.textColor = secondary ? UIColor.secondaryLabelColor : UIColor.labelColor;
    label.numberOfLines = 0;
    return label;
}
- (UIButton *)button:(NSString *)title action:(SEL)action destructive:(BOOL)destructive {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = [UIButtonConfiguration tintedButtonConfiguration];
    cfg.title = title; cfg.baseForegroundColor = destructive ? UIColor.systemRedColor : UIColor.systemBlueColor;
    button.configuration = cfg;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LEM Profile Analyzer";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 12;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:self.stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],
        [self.stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [self.stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [self.stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [self.stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    [self render];
}
- (void)addMetric:(NSString *)title key:(NSString *)key color:(UIColor *)color entries:(NSArray<NSDictionary *> *)entries {
    NSDictionary *last = entries.lastObject;
    [self.stack addArrangedSubview:[self label:[NSString stringWithFormat:@"%@: %@",title,LEMAnalyzerNumber(last[key])] size:24 secondary:NO]];
    if (entries.count > 1) {
        long long delta = [last[key] longLongValue] - [entries[entries.count-2][key] longLongValue];
        UILabel *change = [self label:[NSString stringWithFormat:@"%+lld so với lần lưu trước",delta] size:15 secondary:YES];
        change.textColor = delta > 0 ? UIColor.systemGreenColor : (delta < 0 ? UIColor.systemRedColor : UIColor.secondaryLabelColor);
        [self.stack addArrangedSubview:change];
    }
    NSArray *recent = entries.count > 30 ? [entries subarrayWithRange:NSMakeRange(entries.count-30,30)] : entries;
    NSNumber *min = recent.firstObject[key], *max = min;
    for (NSDictionary *entry in recent) {
        if ([entry[key] compare:min] == NSOrderedAscending) min = entry[key];
        if ([entry[key] compare:max] == NSOrderedDescending) max = entry[key];
    }
    LEMAnalyzerGraph *graph = [[LEMAnalyzerGraph alloc] init];
    graph.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    graph.layer.cornerRadius = 14;
    graph.entries = recent; graph.metric = key; graph.lineColor = color;
    graph.contentMode = UIViewContentModeRedraw;
    graph.isAccessibilityElement = YES;
    graph.accessibilityLabel = [NSString stringWithFormat:@"Biểu đồ %@, từ %@ đến %@",title,LEMAnalyzerNumber(min),LEMAnalyzerNumber(max)];
    [graph.heightAnchor constraintEqualToConstant:130].active = YES;
    [self.stack addArrangedSubview:graph];
    [self.stack addArrangedSubview:[self label:[NSString stringWithFormat:@"Thấp nhất %@ · Cao nhất %@ · %lu lần lưu\n%@ – %@",LEMAnalyzerNumber(min),LEMAnalyzerNumber(max),(unsigned long)recent.count,LEMAnalyzerDate(recent.firstObject[@"time"]),LEMAnalyzerDate(recent.lastObject[@"time"])] size:12 secondary:YES]];
}
- (void)render {
    for (UIView *view in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:view]; [view removeFromSuperview];
    }
    NSArray<NSDictionary *> *entries = LEMAnalyzerRead();
    [self.stack addArrangedSubview:[self label:@"Số liệu trang cá nhân" size:22 secondary:NO]];
    [self.stack addArrangedSubview:[self label:@"Beta • Nhập số bạn bè và follower thật đang hiển thị trên Facebook của bạn. Dữ liệu chỉ lưu trên máy, chưa tự đồng bộ. Chỉ dùng cho một tài khoản; xóa lịch sử trước khi đổi tài khoản." size:14 secondary:YES]];
    [self.stack addArrangedSubview:[self button:@"Lưu số liệu hôm nay" action:@selector(addSnapshot) destructive:NO]];
    if (!entries.count) {
        [self.stack addArrangedSubview:[self label:@"Chưa có dữ liệu. Lưu lần đầu để tạo mốc thống kê; lưu lần tiếp theo để thấy mức tăng giảm." size:16 secondary:YES]];
        return;
    }
    [self.stack addArrangedSubview:[self label:[@"Cập nhật: " stringByAppendingString:LEMAnalyzerDate(entries.lastObject[@"time"])] size:13 secondary:YES]];
    [self addMetric:@"Bạn bè" key:@"friends" color:UIColor.systemBlueColor entries:entries];
    [self addMetric:@"Người theo dõi" key:@"followers" color:UIColor.systemTealColor entries:entries];
    [self.stack addArrangedSubview:[self label:@"Lịch sử (30 lần gần nhất)" size:20 secondary:NO]];
    NSUInteger shown = 0;
    for (NSDictionary *entry in entries.reverseObjectEnumerator) {
        if (shown++ >= 30) break;
        [self.stack addArrangedSubview:[self label:[NSString stringWithFormat:@"%@\n%@ bạn bè · %@ follower",LEMAnalyzerDate(entry[@"time"]),LEMAnalyzerNumber(entry[@"friends"]),LEMAnalyzerNumber(entry[@"followers"])] size:14 secondary:YES]];
    }
    [self.stack addArrangedSubview:[self button:@"Xóa toàn bộ lịch sử" action:@selector(clearHistory) destructive:YES]];
}
- (void)message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"LEM Analyzer" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)addSnapshot {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Ghi nhận số liệu" message:@"Chỉ nhập số nguyên chính xác; không dùng số làm tròn như 1,2K." preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder=@"Số bạn bè"; f.keyboardType=UIKeyboardTypeNumberPad; }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder=@"Số người theo dõi"; f.keyboardType=UIKeyboardTypeNumberPad; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSArray<UITextField *> *fields = weakAlert.textFields;
        if (fields.count != 2) return;
        NSNumber *friends=LEMAnalyzerCount(fields[0].text), *followers=LEMAnalyzerCount(fields[1].text);
        if (!friends || !followers) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf message:@"Vui lòng nhập hai số nguyên hợp lệ."]; });
            return;
        }
        NSMutableArray *entries = [LEMAnalyzerRead() mutableCopy];
        [entries addObject:@{@"friends":friends,@"followers":followers,@"time":@([NSDate date].timeIntervalSince1970)}];
        if (entries.count > 180) [entries removeObjectsInRange:NSMakeRange(0,entries.count-180)];
        if (LEMAnalyzerWrite(entries)) [weakSelf render];
        else dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf message:@"Không lưu được dữ liệu."]; });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)clearHistory {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xóa lịch sử?" message:@"Thao tác này chỉ xóa số liệu LEM trên máy." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Xóa" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
        if (LEMAnalyzerWrite(@[])) [weakSelf render];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end


@interface FBPSettingsDetailController : FBPTableController
- (instancetype)initWithCategory:(NSDictionary *)category;
@end

@implementation FBPSettingsDetailController {
    NSDictionary *_category;
    NSArray<NSDictionary *> *_sections;
}

- (instancetype)initWithCategory:(NSDictionary *)category {
    if ((self = [super init])) {
        _category = category;
        _sections = category[kRowCategory];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _category[kRowTitle];
}

- (NSArray<NSDictionary *> *)rowsInSection:(NSInteger)section {
    return _sections[section][kSecRows];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self rowsInSection:section].count;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return _sections[section][kSecFooter];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:[self rowsInSection:indexPath.section][indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = [self rowsInSection:indexPath.section][indexPath.row];
    if (![row[kRowType] isEqualToString:kTypeAction]) return;
    // A frozen row already refuses the touch through userInteractionEnabled;
    // this is the guard for anything that reaches the delegate another way,
    // such as a keyboard or accessibility activation.
    if ([row[kRowDisabled] boolValue]) return;
    NSString *action = row[kRowKey];

    if ([action isEqualToString:kActionClearCache]) {
        [self clearCache];
    } else if ([action isEqualToString:kActionAnalyzer]) {
        [self.navigationController pushViewController:[[LEMProfileAnalyzerController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionStudio]) {
        [self.navigationController pushViewController:[[FBPLEMStudioController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionBadgePreview]) {
        [self.navigationController pushViewController:[[FBPLEMBadgePreviewController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionAppIcon]) {
        [self.navigationController pushViewController:[[FBPAppIconController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionFonts]) {
        [self.navigationController pushViewController:[[FBPFontController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLanguage]) {
        [self.navigationController pushViewController:[[FBPLanguageController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionDownloads]) {
        [self.navigationController
            pushViewController:[[FBPDownloadManagerController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionCheckUpdate]) {
        [FBPUpdateChecker checkManuallyFromViewController:self];
    } else if ([action isEqualToString:kActionWelcome]) {
        [self dismissViewControllerAnimated:YES completion:^{ [FBPWelcomeController present]; }];
    } else if ([action isEqualToString:kActionReset]) {
        [self confirmReset];
    } else if ([action isEqualToString:kActionLogExport]) {
        [self exportLogs];
    } else if ([action isEqualToString:kActionLogClear]) {
        FBPLogClear();
        // Rebuild the page so the "Recorded Lines" row drops to 0 at once, instead
        // of showing the pre-clear count until the user leaves and comes back.
        [self reloadCurrentCategory];
        [FBPToastManager.shared showMessage:FBPL(@"toast.logCleared") success:YES];
    } else if ([action isEqualToString:kActionPlusMode]) {
        [self presentPlusModePicker];
    } else if ([action isEqualToString:kActionCacheSchedule]) {
        [self presentCacheSchedulePicker];
    }
}

// Action sheet to pick how often the caches are swept automatically.
- (void)presentCacheSchedulePicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.cacheschedule.title")
                         message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);

    void (^choose)(NSString *) = ^(NSString *value) {
        [FBPPrefs.shared setString:value forKey:FBPKeyCacheSchedule];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    };
    NSArray<NSArray<NSString *> *> *choices = @[
        @[ @"24",  FBPL(@"row.cacheschedule.24h") ],
        @[ @"12",  FBPL(@"row.cacheschedule.12h") ],
        @[ @"off", FBPL(@"row.cacheschedule.off") ],
    ];
    for (NSArray<NSString *> *choice in choices) {
        NSString *value = choice.firstObject;
        [sheet addAction:[UIAlertAction actionWithTitle:choice.lastObject
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) { choose(value); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;

    // iPad: anchor the popover to the centre of the screen so it does not crash
    // for want of a source view.
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Action sheet to pick the Facebook Plus unlock method. "Direct" forces the
// reveal gate outright; "Trial" makes the app believe an active trial is running.
- (void)presentPlusModePicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.plusmode.title")
                         message:FBPL(@"row.plusmode.desc")
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);

    void (^choose)(NSString *) = ^(NSString *mode) {
        [FBPPrefs.shared setString:mode forKey:FBPKeyMetaPlusMode];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    };
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"row.plusmode.direct")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { choose(@"direct"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"row.plusmode.trial")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { choose(@"trial"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;

    // iPad: anchor the popover to the centre of the screen so it does not crash
    // for want of a source view.
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Re-reads the live category (FBPCategories rebuilds each call, so dynamic row
// values like the recorded-line count are recomputed) and reloads the table.
- (void)reloadCurrentCategory {
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    [self.tableView reloadData];
}

// Re-localize when returning from a pushed page (e.g. the language picker).
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    self.title = _category[kRowTitle];
    [self.tableView reloadData];
}

#pragma mark Actions

// Write the in-memory diagnostic log to a text file and hand it to the share
// sheet, so a bug report can carry it.
- (void)exportLogs {
    if (FBPLogLineCount() == 0) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    NSURL *file = FBPLogWriteExportFile();
    if (!file) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)confirmReset {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:FBPL(@"reset.title")
                                            message:FBPL(@"reset.message")
                                     preferredStyle:UIAlertControllerStyleAlert];
    FBPCenterAlertText(alert);
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"reset.confirm")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        [FBPPrefs.shared resetToDefaults];
        [self.tableView reloadData];
        [FBPToastManager.shared showMessage:FBPL(@"toast.settingsReset") success:YES];
    }]];
    alert.view.tintColor = FBPTintColor();
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearCache {
    [FBPCacheCleaner clearAllCachesWithCompletion:^(unsigned long long bytesFreed) {
        NSString *msg = bytesFreed > 0
            ? [NSString stringWithFormat:@"%@ (%@)", FBPL(@"toast.cacheCleared"), [FBPCacheCleaner formattedByteSize:bytesFreed]]
            : FBPL(@"toast.cacheCleared");
        [FBPToastManager.shared showMessage:msg success:YES];
    }];
}

@end

#pragma mark - Top-level menu

@interface FBPSettingsMenuController : FBPTableController
@end

@implementation FBPSettingsMenuController {
    NSArray<NSDictionary *> *_categories;
    NSArray<NSArray<NSDictionary *> *> *_sections;  // menu sections of rows
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LEM Pure Edition";
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"]
                                         style:UIBarButtonItemStylePlain
                                        target:self action:@selector(dismissSettings)];
    self.navigationItem.leftBarButtonItem.tintColor = FBPTintColor();
    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
    [self.tableView reloadData];
}

- (void)rebuild {
    _categories = FBPCategories();

    NSMutableArray *categoryRows = [NSMutableArray array];
    for (NSDictionary *category in _categories) {
        [categoryRows addObject:@{
            kRowType : kTypeCategory,
            kRowTitle : category[kRowTitle],
            kRowDesc : category[kRowDesc],
            kRowIcon : category[kRowIcon],
            kRowCategory : category[kRowCategory],
        }];
    }

    _sections = @[
        categoryRows,
        // Keep the restart action available for settings that require a fresh launch.
        @[
            FBPActionRow(kActionSuspend, FBPL(@"row.suspend.title"), FBPL(@"row.suspend.desc"),
                         @"power", NO),
        ],
    ];
}

- (void)dismissSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_sections[section].count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:_sections[indexPath.section][indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = _sections[indexPath.section][indexPath.row];

    if ([row[kRowType] isEqualToString:kTypeCategory]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:row] animated:YES];
        return;
    }
    if ([row[kRowKey] isEqualToString:kActionSuspend]) {
        [self suspendApp];
        return;
    }
    NSString *link = row[kRowLink];
    if (link.length) {
        NSURL *url = [NSURL URLWithString:link];
        if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

/// Force-closes Facebook: suspends it to the background (so it animates away
/// like a normal home-button exit rather than vanishing), then terminates the
/// process. Reopening the app from the home screen gives a clean, fresh launch
/// that applies any options which only take effect at startup.
- (void)suspendApp {
    UIApplication *app = UIApplication.sharedApplication;
    if ([app respondsToSelector:@selector(suspend)]) {
        [app performSelector:@selector(suspend)];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ exit(0); });
}

@end

#pragma mark - Public entry

@implementation FBPSettingsController

+ (void)presentFromViewController:(UIViewController *)viewController {
    UIViewController *host = viewController ?: [FBPSheetPresenter topViewController];
    while (host.presentedViewController) host = host.presentedViewController;
    if (!host) return;

    FBPSettingsMenuController *menu = [[FBPSettingsMenuController alloc] init];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:menu];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    // Paint the container black up front so the panel slides in already-dark —
    // otherwise the cards appear a frame before the background fills in.
    navigation.view.backgroundColor = FBPPanelColor();
    [host presentViewController:navigation animated:YES completion:nil];
}

@end
