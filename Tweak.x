// CarZoom - zoom/pan the app window shown on the CarPlay display.
// Independent tweak; does not contain or modify CarBridge code.
//
// How it works: every app scene shown on CarPlay is hosted inside a
// _UIScenePresentationView. We scale that view with a CGAffineTransform
// and add a small floating control panel (-, +, 1x, arrows) on the CarPlay window.
// NOTE: this scales the rendered picture (like pinch-zoom), it does not
// re-layout the app, so text gets a little softer at high zoom.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static CFStringRef const kDomain = CFSTR("com.example.carzoom");

// ---- Settings -------------------------------------------------------------
// Apps to zoom (substring match, case-insensitive) against the scene/app id.
static NSArray<NSString *> *gTargets;
// If we cannot work out which app a view belongs to, zoom it anyway?
static BOOL gApplyToUnidentified = YES;

static CGFloat gZoom = 1.0, gOffX = 0, gOffY = 0;
static const CGFloat kMinZoom = 0.5, kMaxZoom = 2.5, kZoomStep = 0.1;

static void LoadPrefs(void) {
    gTargets = @[ @"com.google.ios.youtube" ];
    CFPreferencesAppSynchronize(kDomain);
    CFPropertyListRef z = CFPreferencesCopyAppValue(CFSTR("zoom"), kDomain);
    if (z && CFGetTypeID(z) == CFNumberGetTypeID()) {
        CGFloat v = [(__bridge NSNumber *)z doubleValue];
        gZoom = MIN(kMaxZoom, MAX(kMinZoom, v));
    }
    if (z) CFRelease(z);
    CFPropertyListRef t = CFPreferencesCopyAppValue(CFSTR("targets"), kDomain);
    if (t && CFGetTypeID(t) == CFArrayGetTypeID()) gTargets = (__bridge NSArray *)t;
    if (t) CFRelease(t);
    CFPropertyListRef u = CFPreferencesCopyAppValue(CFSTR("applyToUnidentified"), kDomain);
    if (u && CFGetTypeID(u) == CFBooleanGetTypeID()) gApplyToUnidentified = CFBooleanGetValue(u);
    if (u) CFRelease(u);
}

static void SaveZoom(void) {
    CFPreferencesSetAppValue(CFSTR("zoom"), (__bridge CFNumberRef)@(gZoom), kDomain);
    CFPreferencesAppSynchronize(kDomain);
}

// ---- Private class declarations --------------------------------------------
@interface _UIScenePresentationView : UIView
@end

// ---- Helpers ----------------------------------------------------------------
static BOOL IsCarPlayWindow(UIWindow *w) {
    if (!w || !w.screen) return NO;
    return w.screen.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomCarPlay
        || w.screen != UIScreen.mainScreen;
}

// Best-effort: ask the view (and its view controllers) which app it shows.
static NSString *AppIdentifierFor(UIView *view) {
    static NSArray *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[ @"sceneIdentifier", @"scene.identifier", @"hostedScene.identifier",
                  @"sceneHandle.application.bundleIdentifier",
                  @"sceneHandle.sceneIdentifier",
                  @"application.bundleIdentifier", @"bundleIdentifier" ];
    });
    id obj = view;
    while (obj) {
        for (NSString *k in keys) {
            @try {
                id r = [obj valueForKeyPath:k];
                if ([r isKindOfClass:NSString.class] && [(NSString *)r length]) return r;
            } @catch (__unused NSException *e) {}
        }
        obj = [obj respondsToSelector:@selector(nextResponder)] ? [obj nextResponder] : nil;
    }
    return nil;
}

static BOOL ShouldZoom(UIView *view) {
    NSString *ident = AppIdentifierFor(view);
    NSLog(@"[CarZoom] presentation view id = %@", ident ?: @"(unknown)");
    if (!ident) return gApplyToUnidentified;
    for (NSString *t in gTargets)
        if ([ident rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    return NO;
}

// ---- Controller ---------------------------------------------------------------
@interface CZController : NSObject
@property (nonatomic, strong) NSHashTable<UIView *> *views;
+ (instancetype)shared;
- (void)attach:(UIView *)view;
@end

static const void *kPanelKey = &kPanelKey;

@implementation CZController

+ (instancetype)shared {
    static CZController *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [CZController new]; c.views = [NSHashTable weakObjectsHashTable]; });
    return c;
}

- (void)attach:(UIView *)view {
    UIWindow *win = view.window;
    if (!IsCarPlayWindow(win) || !ShouldZoom(view)) return;
    [self.views addObject:view];
    view.superview.clipsToBounds = YES;
    [self applyTo:view animated:NO];

    if (!objc_getAssociatedObject(win, kPanelKey)) {
        UIView *panel = [self makePanel];
        objc_setAssociatedObject(win, kPanelKey, panel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [win addSubview:panel];
        UILayoutGuide *g = win.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [panel.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-8],
            [panel.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-8] ]];
    }
    [win bringSubviewToFront:objc_getAssociatedObject(win, kPanelKey)];
}

- (void)applyTo:(UIView *)v animated:(BOOL)anim {
    // Offset only makes sense when zoomed in; when zoomed out the view stays centered.
    CGFloat maxX = MAX(0, v.bounds.size.width  * (gZoom - 1) / 2);
    CGFloat maxY = MAX(0, v.bounds.size.height * (gZoom - 1) / 2);
    gOffX = MIN(maxX, MAX(-maxX, gOffX));
    gOffY = MIN(maxY, MAX(-maxY, gOffY));
    void (^b)(void) = ^{ v.transform = CGAffineTransformMake(gZoom, 0, 0, gZoom, gOffX, gOffY); };
    anim ? [UIView animateWithDuration:0.15 animations:b] : b();
}

- (void)applyAll { for (UIView *v in self.views.allObjects) [self applyTo:v animated:YES]; SaveZoom(); }

- (void)zoomIn  { gZoom = MIN(kMaxZoom, gZoom + kZoomStep); [self applyAll]; }
- (void)zoomOut { gZoom = MAX(kMinZoom, gZoom - kZoomStep); if (gZoom <= 1.0) { gOffX = 0; gOffY = 0; } [self applyAll]; }
- (void)reset   { gZoom = 1.0; gOffX = gOffY = 0; [self applyAll]; }

- (void)panBy:(CGPoint)d {
    UIView *v = self.views.allObjects.firstObject; if (!v) return;
    gOffX += d.x * v.bounds.size.width * 0.15;
    gOffY += d.y * v.bounds.size.height * 0.15;
    [self applyAll];
}
- (void)panLeft  { [self panBy:CGPointMake( 1, 0)]; }  // viewport moves left
- (void)panRight { [self panBy:CGPointMake(-1, 0)]; }
- (void)panUp    { [self panBy:CGPointMake( 0, 1)]; }
- (void)panDown  { [self panBy:CGPointMake( 0,-1)]; }

- (UIButton *)buttonTitle:(NSString *)t action:(SEL)s {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    [b setTintColor:UIColor.whiteColor];
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintEqualToConstant:44].active = YES;
    [b.heightAnchor constraintEqualToConstant:44].active = YES;
    return b;
}

- (UIView *)makePanel {
    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self buttonTitle:@"−"  action:@selector(zoomOut)],
        [self buttonTitle:@"1×" action:@selector(reset)],
        [self buttonTitle:@"+"  action:@selector(zoomIn)] ]];
    UIStackView *row2 = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self buttonTitle:@"◀" action:@selector(panLeft)],
        [self buttonTitle:@"▲" action:@selector(panUp)],
        [self buttonTitle:@"▼" action:@selector(panDown)],
        [self buttonTitle:@"▶" action:@selector(panRight)] ]];
    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[ row1, row2 ]];
    col.axis = UILayoutConstraintAxisVertical;
    col.alignment = UIStackViewAlignmentCenter;
    col.layoutMargins = UIEdgeInsetsMake(4, 4, 4, 4);
    col.layoutMarginsRelativeArrangement = YES;
    col.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    col.layer.cornerRadius = 12;
    col.alpha = 0.6;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    return col;
}
@end

// ---- Hooks --------------------------------------------------------------------
%hook _UIScenePresentationView
- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        __weak UIView *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *s = weakSelf; if (s) [[CZController shared] attach:s];
        });
    }
}
%end

%ctor {
    LoadPrefs();
    %init;
}
