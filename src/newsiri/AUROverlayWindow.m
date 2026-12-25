/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import "AUROverlayWindow.h"
#import "AURManager.h"
#import <AVFoundation/AVFoundation.h>

@interface AUROverlayWindow () <AVSpeechSynthesizerDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIVisualEffectView *card;
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) AVSpeechSynthesizer *synth;
@property (nonatomic, strong) CAGradientLayer *glow;
@property (nonatomic, strong) NSMutableString *streamText;
@property (nonatomic, assign) BOOL presented;
@property (nonatomic, assign) NSTimeInterval lastLayout;
@end

@implementation AUROverlayWindow

+ (instancetype)shared {
    static AUROverlayWindow *s; static dispatch_once_t t;
    dispatch_once(&t, ^{ s = [AUROverlayWindow new]; });
    return s;
}

#pragma mark - Build

- (void)ensureWindow {
    if (self.window) return;

    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] &&
            s.activationState == UISceneActivationStateForegroundActive) { scene = (id)s; break; }

    self.window = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                        : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.windowLevel = UIWindowLevelAlert + 100;
    self.window.backgroundColor = UIColor.clearColor;
    self.window.userInteractionEnabled = NO;   // never steal Siri's touches

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark];
    self.card = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.card.layer.cornerRadius = 22;
    self.card.layer.cornerCurve = kCACornerCurveContinuous;
    self.card.clipsToBounds = YES;
    [self.window addSubview:self.card];

    self.glow = [CAGradientLayer layer];
    self.glow.colors = @[(id)[UIColor colorWithRed:0.47 green:0.55 blue:1 alpha:0.9].CGColor,
                         (id)[UIColor colorWithRed:0.78 green:0.45 blue:1 alpha:0.9].CGColor];
    self.glow.startPoint = CGPointMake(0, 0);
    self.glow.endPoint = CGPointMake(1, 1);
    self.glow.cornerRadius = 22;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.lineWidth = 1.5; mask.fillColor = UIColor.clearColor.CGColor;
    mask.strokeColor = UIColor.blackColor.CGColor;
    self.glow.mask = mask;
    [self.card.layer addSublayer:self.glow];

    self.label = [UILabel new];
    self.label.numberOfLines = 0;
    self.label.textColor = UIColor.whiteColor;
    self.label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; // Dynamic Type
    self.label.adjustsFontForContentSizeCategory = YES;
    [self.card.contentView addSubview:self.label];

    self.spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = UIColor.whiteColor;
    [self.card.contentView addSubview:self.spinner];

    self.synth = [AVSpeechSynthesizer new];
    self.synth.delegate = self;
}

#pragma mark - Layout

- (void)layoutForText:(NSString *)text {
    CGFloat screenW = self.window.bounds.size.width;
    CGFloat maxW = MIN(screenW - 32, 460);
    CGFloat pad = 18;

    CGSize textSize = text.length
        ? [text boundingRectWithSize:CGSizeMake(maxW - pad*2, CGFLOAT_MAX)
                             options:NSStringDrawingUsesLineFragmentOrigin
                          attributes:@{NSFontAttributeName: self.label.font}
                             context:nil].size
        : CGSizeMake(24, 24);

    CGFloat cardW = maxW;
    CGFloat cardH = ceil(textSize.height) + pad*2;
    CGFloat safeTop = self.window.safeAreaInsets.top;
    CGFloat x = (screenW - cardW) / 2.0;
    CGFloat y = safeTop + 70;

    self.card.frame = CGRectMake(x, y, cardW, cardH);
    self.label.frame = CGRectMake(pad, pad, cardW - pad*2, ceil(textSize.height));
    self.spinner.center = CGPointMake(cardW/2, cardH/2);
    self.glow.frame = self.card.bounds;
    ((CAShapeLayer *)self.glow.mask).path =
        [UIBezierPath bezierPathWithRoundedRect:self.card.bounds cornerRadius:22].CGPath;
}

#pragma mark - Public: thinking / streaming

- (void)showThinking {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureWindow];
        self.label.text = nil;
        [self.spinner startAnimating];
        [self present];
    });
}

- (void)beginStreaming {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureWindow];
        self.streamText = [NSMutableString string];
        self.label.text = nil;
        [self.spinner startAnimating];
        [self present];
    });
}

- (void)appendToken:(NSString *)delta {
    if (delta.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.streamText) self.streamText = [NSMutableString string];
        [self.spinner stopAnimating];
        [self.streamText appendString:delta];
        self.label.text = self.streamText;
        // Throttle relayout to ~30fps so fast token bursts stay smooth.
        NSTimeInterval now = CACurrentMediaTime();
        if (now - self.lastLayout > 0.03) {
            self.lastLayout = now;
            [UIView animateWithDuration:0.12 animations:^{ [self layoutForText:self.streamText]; }];
        }
    });
}

- (void)finishStreamingAndSpeak:(BOOL)speak {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.spinner stopAnimating];
        [self layoutForText:self.streamText];
        if (speak && self.streamText.length) {
            [self speak:[AURManager plainForSpeech:self.streamText]];
        } else {
            NSTimeInterval dur = MAX(3.0, self.streamText.length * 0.045);
            [self scheduleDismissAfter:dur];
        }
    });
}

#pragma mark - Public: one-shot

- (void)showAnswer:(NSString *)text speak:(BOOL)speak {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureWindow];
        [self.spinner stopAnimating];
        self.streamText = text.mutableCopy;
        self.label.alpha = 0;
        self.label.text = text;
        [self layoutForText:text];
        [self present];
        [UIView animateWithDuration:0.25 animations:^{ self.label.alpha = 1; }];
        if (speak) [self speak:[AURManager plainForSpeech:text]];
        else [self scheduleDismissAfter:MAX(3.0, text.length * 0.045)];
    });
}

- (void)showError:(NSString *)message {
    [self showAnswer:[@"\u26A0\uFE0F  " stringByAppendingString:message] speak:NO];
}

#pragma mark - Presentation

- (void)present {
    [self layoutForText:self.label.text];
    BOOL wasHidden = self.window.hidden;
    self.window.hidden = NO;

    if (wasHidden || !self.presented) {
        self.presented = YES;
        // A crisp, Apple-style entrance: light haptic + spring.
        UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc]
            initWithStyle:UIImpactFeedbackStyleLight];
        [h prepare]; [h impactOccurred];

        self.card.alpha = 0;
        self.card.transform = CGAffineTransformMakeScale(0.92, 0.92);
        [UIView animateWithDuration:0.45 delay:0
             usingSpringWithDamping:0.78 initialSpringVelocity:0.4
                            options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.card.alpha = 1;
            self.card.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)scheduleDismissAfter:(NSTimeInterval)secs {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(autoDismiss) object:nil];
    [self performSelector:@selector(autoDismiss) withObject:nil afterDelay:secs];
}

- (void)autoDismiss { [self dismissAnimated:YES]; }

- (void)dismissAnimated:(BOOL)animated {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSObject cancelPreviousPerformRequestsWithTarget:self];
        if (!self.window || self.window.hidden) return;
        self.presented = NO;
        void (^done)(BOOL) = ^(BOOL f){ self.window.hidden = YES; };
        if (!animated) { done(YES); return; }
        [UIView animateWithDuration:0.28 animations:^{
            self.card.alpha = 0;
            self.card.transform = CGAffineTransformMakeScale(0.95, 0.95);
        } completion:done];
    });
}

#pragma mark - TTS with audio ducking

- (void)speak:(NSString *)text {
    if (text.length == 0) { [self scheduleDismissAfter:2.0]; return; }
    AVAudioSession *sess = AVAudioSession.sharedInstance;
    [sess setCategory:AVAudioSessionCategoryPlayback
                 mode:AVAudioSessionModeSpokenAudio
              options:AVAudioSessionCategoryOptionDuckOthers error:nil];
    [sess setActive:YES error:nil];

    [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:text];
    u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:
               [AVSpeechSynthesisVoice currentLanguageCode]];
    u.rate = AVSpeechUtteranceDefaultSpeechRate;
    u.prefersAssistiveTechnologySettings = NO;
    [self.synth speakUtterance:u];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)s
  didFinishSpeechUtterance:(AVSpeechUtterance *)u {
    // Restore other audio (music resumes) and dismiss shortly after.
    [AVAudioSession.sharedInstance setActive:NO
        withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    [self scheduleDismissAfter:1.2];
}

@end
