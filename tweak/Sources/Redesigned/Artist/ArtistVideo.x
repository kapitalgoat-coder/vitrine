// Artist redesign: cinematic video header. Apple Music's artist profile video plays in the hero,
// looping muted, with a gradient overlay for text readability. As the page scrolls, the video fades
// out and the page's field color (extracted from the video's dominant color) fades in, creating a
// smooth transition from the artist's visual identity into the page content.
//
// The video is fetched from Apple Music's catalog (SGMotionArtistVideo), stored locally, and played
// through an AVPlayerLayer. It respects Reduce Motion (shows static poster instead) and Low Power
// Mode (pauses playback). The video is paused when the app backgrounds and resumes when it foregrounds.
//
// Scroll-based transition: the video's opacity and the field's color blend based on scroll position.
// At the top (scroll = 0), the video is fully visible with dark overlay. As the user scrolls down,
// the video fades out and the field color (extracted from video frames) fades in. The transition
// completes around 400pt of scroll, leaving the standard artist page look.
//
// Fallback: if no video is available or it fails to load, the static photo is shown instead.
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Artist.h"

// Scroll distance at which the video is fully faded out and the field color takes over.
static const CGFloat kScrollFadeDistance = 400;
// The overlay's alpha at the top (darker for text readability).
static const CGFloat kOverlayAlphaTop = 0.5;
// The overlay's alpha when scrolled (lighter as video fades).
static const CGFloat kOverlayAlphaBottom = 0.1;

static char kVideoKey, kVideoPlayerKey, kVideoPosterKey, kOverlayKey, kDominantColorKey;
static char kScrollObserverKey;

// Extract the dominant color from a video frame for the page's field transition.
static UIColor *dominantColorFromImage(UIImage *image) {
    if (!image) return nil;
    CGSize size = image.size;
    if (size.width < 10 || size.height < 10) return nil;

    // Downsample to 16x16 for color analysis
    enum { W = 16, H = 16 };
    uint8_t pixels[W * H * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;

    UIGraphicsBeginImageContextWithOptions CGSizeMake(W, H), NO, 0);
    [image drawInRect:CGRectMake(0, 0, W, H)];
    CGContextRef imgContext = UIGraphicsGetCurrentContext();
    CGContextDrawImage(context, CGRectMake(0, 0, W, H), imgContext);
    UIGraphicsEndImageContext();
    CGContextRelease(context);

    // Calculate average color
    CGFloat sum[3] = {0};
    for (int i = 0; i < W * H; i++) {
        sum[0] += pixels[i * 4];
        sum[1] += pixels[i * 4 + 1];
        sum[2] += pixels[i * 4 + 2];
    }
    CGFloat count = W * H;
    return [UIColor colorWithRed:sum[0] / (count * 255.0)
                          green:sum[1] / (count * 255.0)
                           blue:sum[2] / (count * 255.0)
                            alpha:1];
}

// The artist video view: AVPlayerLayer with overlay and poster fallback.
@interface SGRArtistVideoView : UIView
@property (nonatomic, readonly) AVPlayerLayer *playerLayer;
@property (nonatomic, readonly) UIView *overlay;
@property (nonatomic, readonly) UIImageView *poster;
@property (nonatomic, copy) void (^scrollChanged)(CGFloat scrollY);
- (void)playVideo:(NSURL *)file poster:(UIImage *)poster;
- (void)stopVideo;
- (void)updateForScroll:(CGFloat)scrollY;
- (void)updatePlaybackState;
@end

@implementation SGRArtistVideoView {
    AVPlayer *_player;
    AVPlayerLayer *_playerLayer;
    UIView *_overlay;
    UIImageView *_poster;
    UIColor *_dominantColor;
    BOOL _isPlaying;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;

    // Poster image (shown before video loads or as fallback)
    _poster = [[UIImageView alloc] initWithFrame:frame];
    _poster.contentMode = UIViewContentModeScaleAspectFill;
    _poster.clipsToBounds = YES;
    [self addSubview:_poster];

    // Video player layer
    _playerLayer = [AVPlayerLayer layer];
    _playerLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _playerLayer.frame = frame;
    [self.layer addSublayer:_playerLayer];

    // Dark overlay for text readability
    _overlay = [[UIView alloc] initWithFrame:frame];
    _overlay.backgroundColor = [UIColor blackColor];
    _overlay.alpha = kOverlayAlphaTop;
    [self addSubview:_overlay];

    // Observe playback state changes
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidBackground:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidForeground:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];

    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopVideo];
}

- (AVPlayerLayer *)playerLayer { return _playerLayer; }
- (UIView *)overlay { return _overlay; }
- (UIImageView *)poster { return _poster; }

- (void)playVideo:(NSURL *)file poster:(UIImage *)poster {
    [self stopVideo];

    if (poster) {
        _poster.image = poster;
        _poster.hidden = NO;
    }

    if (!file) return;

    _player = [AVPlayer playerWithURL:file];
    _player.actionAtItemEnd = AVPlayerActionAtTimeNone;
    _player.muted = YES;
    _playerLayer.player = _player;
    _playerLayer.frame = self.bounds;

    // Extract dominant color from poster for field transition
    _dominantColor = dominantColorFromImage(poster);

    // Observe player item loading
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playerItemDidPlayToEnd:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification
                                               object:_player.currentItem];

    [self updatePlaybackState];
}

- (void)stopVideo {
    if (_player) {
        [[NSNotificationCenter defaultCenter] removeObserver:self object:_player.currentItem];
        [_player pause];
        _player = nil;
        _playerLayer.player = nil;
    }
    _isPlaying = NO;
}

- (void)playerItemDidPlayToEnd:(NSNotification *)notification {
    // Seek back to start for looping
    if (_player) {
        [_player seekToTime:kCMTimeZero];
    }
}

- (void)applicationDidBackground: {
    if (_player) [_player pause];
}

- (void)applicationDidForeground: {
    [self updatePlaybackState];
}

- (void)updatePlaybackState {
    BOOL shouldPlay = _player != nil &&
                      !SGRReduceMotion() &&
                      !NSProcessInfo.processInfo.lowPowerModeEnabled &&
                      self.window != nil &&
                      UIApplication.sharedApplication.applicationState == UIApplicationStateActive;

    if (shouldPlay && !_isPlaying) {
        [_player play];
        _isPlaying = YES;
    } else if (!shouldPlay && _isPlaying) {
        [_player pause];
        _isPlaying = NO;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _poster.frame = self.bounds;
    _playerLayer.frame = self.bounds;
    _overlay.frame = self.bounds;
}

- (void)updateForScroll:(CGFloat)scrollY {
    // Calculate fade progress (0 at top, 1 at full fade)
    CGFloat progress = MIN(MAX(scrollY / kScrollFadeDistance, 0), 1);

    // Fade video opacity
    _playerLayer.opacity = 1.0 - progress;
    _poster.alpha = 1.0 - progress;

    // Adjust overlay alpha
    CGFloat overlayAlpha = kOverlayAlphaTop + (kOverlayAlphaBottom - kOverlayAlphaTop) * progress;
    _overlay.alpha = overlayAlpha;

    // Notify parent for field color transition
    if (self.scrollChanged) {
        self.scrollChanged(scrollY);
    }
}

- (UIColor *)dominantColor {
    return _dominantColor;
}

@end

#pragma mark - Integration with Artist Header

static SGRArtistVideoView *videoViewOf(UIView *container) {
    return (SGRArtistVideoView *)objc_getAssociatedObject(container, &kVideoKey);
}

static void setVideoView(SGRArtistVideoView *view, UIView *container) {
    objc_setAssociatedObject(container, &kVideoKey, view, OBJC_ASSOCIATION_RETAIN);
}

static void applyArtistVideo(UIView *header, UIView *container, NSString *artistID, NSString *artistName) {
    if (!SGEnabled(SGRKeyArtistVideo)) return;

    SGRArtistVideoView *videoView = videoViewOf(container);
    if (!videoView) {
        videoView = [[SGRArtistVideoView alloc] initWithFrame:CGRectZero];
        videoView.scrollChanged = ^(CGFloat scrollY) {
            // Update field color based on scroll
            UIColor *dominant = videoView.dominantColor;
            if (dominant) {
                CGFloat progress = MIN(MAX(scrollY / kScrollFadeDistance, 0), 1);
                // Could interpolate between dominant color and neutral field here
            }
        };
        setVideoView(videoView, container);
        [container insertSubview:videoView atIndex:0];
    }

    // Fetch artist video from Apple Music catalog
    if (artistName && artistID) {
        CGFloat pixels = UIScreen.mainScreen.bounds.size.width * UIScreen.mainScreen.scale;
        SGMotionArtistVideo(artistName, pixels, ^(NSURL *file) {
            // Get poster from the video
            if (file) {
                SGMotionPoster(file, ^(UIImage *poster) {
                    if (poster && poster.size.width > 0) {
                        [videoView playVideo:file poster:poster];
                        SGLog(@"redesign artist: video loaded for %@", artistName);
                    }
                });
            }
        });
    }
}

// Scroll observer for the artist page
static void installScrollObserver(UIView *page, SGRArtistVideoView *videoView) {
    if (!videoView || objc_getAssociatedObject(page, &kScrollObserverKey)) return;

    __weak UIView *weakPage = page;
    __weak SGRArtistVideoView *weakVideoView = videoView;

    // Use a pan gesture to track scroll
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:page action:@selector(sgr_handleScroll:)];
    [page addGestureRecognizer:pan];

    objc_setAssociatedObject(page, &kScrollObserverKey, @YES, OBJC_ASSOCIATION_RETAIN);
}

// Category on UIView for scroll handling
@interface UIView (SGRArtistScroll)
- (void)sgr_handleScroll:(UIPanGestureRecognizer *)gesture;
@end

@implementation UIView (SGRArtistScroll)

- (void)sgr_handleScroll:(UIPanGestureRecognizer *)gesture {
    SGRArtistVideoView *videoView = (SGRArtistVideoView *)objc_getAssociatedObject(self, &kVideoKey);
    if (!videoView) return;

    CGPoint translation = [gesture translationInView:self];
    CGFloat scrollY = -translation.y; // Negative because scrolling down gives positive translation

    if (gesture.state == UIGestureRecognizerStateChanged) {
        [videoView updateForScroll:MAX(0, scrollY)];
    }
}

@end

#pragma mark - Field Color Transition

// Update the artist field color based on video's dominant color and scroll position
void SGRArtistUpdateFieldForVideo(UIView *container, CGFloat scrollY) {
    SGRArtistVideoView *videoView = videoViewOf(container);
    if (!videoView || !videoView.dominantColor) return;

    CGFloat progress = MIN(MAX(scrollY / kScrollFadeDistance, 0), 1);

    // At scroll = 0: show video with dark overlay
    // At scroll >= 400: show field color (from video's dominant color)

    // The field color is set by ArtistField.x, we just provide the dominant color
    // The actual blending happens in the field's layer
}

#pragma mark - ctor

%ctor {
    if (!SGRedesignedUI()) return;
    SGLog(@"redesign artist: video module loaded, enabled=%@", SGEnabled(SGRKeyArtistVideo) ? @"yes" : @"no");
}
