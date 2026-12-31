#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "MVSpeech.h"

static NSString *const kMVArmedCafKey = @"com.moyao.movoice.armed.caf";

#pragma mark - 录音器 URL / settings 记录

@interface MVRecorderStore : NSObject
@property (nonatomic, strong) NSMapTable *urls;
@property (nonatomic, strong) NSMapTable *settings;
+ (instancetype)shared;
@end

@implementation MVRecorderStore
+ (instancetype)shared {
    static MVRecorderStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [MVRecorderStore new];
        store.urls = [NSMapTable weakToStrongObjectsMapTable];
        store.settings = [NSMapTable weakToStrongObjectsMapTable];
    });
    return store;
}
@end

#pragma mark - 工具

static UIWindow *MVKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    if ([UIApplication sharedApplication].keyWindow) return [UIApplication sharedApplication].keyWindow;
    return UIApplication.sharedApplication.windows.firstObject;
}

static UIViewController *MVTopViewController(void) {
    UIViewController *vc = MVKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).visibleViewController ?: vc;
    } else if ([vc isKindOfClass:[UITabBarController class]]) {
        vc = ((UITabBarController *)vc).selectedViewController ?: vc;
    }
    return vc;
}

/// 从视图树里找当前聊天输入框的文字（找不到则用剪贴板）。
static NSString *MVCurrentInputText(void) {
    __block NSString *found = nil;
    __block void (^walk)(UIView *);
    walk = ^(UIView *v) {
        if (found.length) return;
        if ([v isKindOfClass:[UITextView class]]) {
            NSString *t = ((UITextView *)v).text;
            if (t.length) { found = t; return; }
        } else if ([v isKindOfClass:[UITextField class]]) {
            NSString *t = ((UITextField *)v).text;
            if (t.length) { found = t; return; }
        }
        for (UIView *sub in v.subviews) walk(sub);
    };
    UIViewController *top = MVTopViewController();
    if (top.view) walk(top.view);
    if (!found.length) found = UIPasteboard.generalPasteboard.string ?: @"";
    return found;
}

#pragma mark - 悬浮按钮

@interface MVOverlay : NSObject
@property (nonatomic, weak) UIButton *button;
+ (instancetype)shared;
- (void)attachIfNeeded;
@end

@implementation MVOverlay

+ (instancetype)shared {
    static MVOverlay *o;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ o = [MVOverlay new]; });
    return o;
}

- (void)attachIfNeeded {
    if (self.button.window) return;
    UIWindow *win = MVKeyWindow();
    if (!win) return;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(win.bounds.size.width - 66, win.bounds.size.height * 0.45, 52, 52);
    btn.layer.cornerRadius = 26;
    btn.backgroundColor = [UIColor colorWithRed:0.32 green:0.40 blue:0.91 alpha:0.95];
    btn.layer.shadowColor = UIColor.blackColor.CGColor;
    btn.layer.shadowOpacity = 0.3;
    btn.layer.shadowRadius = 6;
    btn.layer.shadowOffset = CGSizeMake(0, 2);
    [btn setTitle:@"TTS" forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    [btn addTarget:self action:@selector(onTap) forControlEvents:UIControlEventTouchUpInside];
    [btn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)]];
    [win addSubview:btn];
    self.button = btn;
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint p = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + p.x, v.center.y + p.y);
    [g setTranslation:CGPointZero inView:v.superview];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                     message:message
                                                              preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [MVTopViewController() presentViewController:ac animated:YES completion:nil];
    });
}

- (void)onTap {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"墨声 TTS"
                                                                 message:@"输入要转成语音的文字"
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = MVCurrentInputText(); }];

    __weak MVOverlay *weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"试听"
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
        NSString *text = ac.textFields.firstObject.text;
        [[MVSpeech shared] speakText:text rate:0.5f];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"准备发送"
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
        NSString *text = ac.textFields.firstObject.text;
        if (text.length == 0) return;
        [[MVSpeech shared] prepareText:text rate:0.5f completion:^(NSURL *cafURL, NSError *error) {
            if (!cafURL) {
                [weakSelf showAlertTitle:@"合成失败" message:error.localizedDescription ?: @"未知错误"];
                return;
            }
            [NSUserDefaults.standardUserDefaults setObject:cafURL.path forKey:kMVArmedCafKey];
            [NSUserDefaults.standardUserDefaults synchronize];
            weakSelf.button.backgroundColor = [UIColor colorWithRed:0.20 green:0.66 blue:0.35 alpha:0.95];
            [weakSelf showAlertTitle:@"已就绪"
                             message:@"现在去聊天页按住/点击语音键录一条语音，松手后发出的就是上面的文字语音。"];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [MVTopViewController() presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - Hook: 悬浮按钮跟随界面出现

%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ [[MVOverlay shared] attachIfNeeded]; });
}
%end

#pragma mark - Hook: AVAudioRecorder（把手动录音替换为合成语音）

%hook AVAudioRecorder

- (instancetype)initWithURL:(NSURL *)url settings:(NSDictionary *)settings error:(NSError **)outError {
    self = %orig;
    if (self) {
        MVRecorderStore *store = [MVRecorderStore shared];
        if (url) [store.urls setObject:url forKey:self];
        if (settings) [store.settings setObject:settings forKey:self];
    }
    return self;
}

- (void)stop {
    MVRecorderStore *store = [MVRecorderStore shared];
    NSURL *url = [store.urls objectForKey:self];
    NSDictionary *settings = [store.settings objectForKey:self];
    %orig;

    NSString *cafPath = [NSUserDefaults.standardUserDefaults stringForKey:kMVArmedCafKey];
    if (cafPath.length == 0 || !url) return;
    if (![[NSFileManager defaultManager] fileExistsAtPath:cafPath]) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:kMVArmedCafKey];
        return;
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kMVArmedCafKey];
    NSError *error = nil;
    BOOL ok = [[MVSpeech shared] replaceRecordingAtURL:url
                                              settings:settings
                                               fromCaf:[NSURL fileURLWithPath:cafPath]
                                                 error:&error];
    NSLog(@"[MoVoice] replace %@ -> %@ (err=%@)", url.lastPathComponent, ok ? @"OK" : @"FAILED", error);
    dispatch_async(dispatch_get_main_queue(), ^{
        [MVOverlay shared].button.backgroundColor = [UIColor colorWithRed:0.32 green:0.40 blue:0.91 alpha:0.95];
    });
}
%end

%ctor {
    NSLog(@"[MoVoice] loaded in %@", NSBundle.mainBundle.bundleIdentifier);
}
