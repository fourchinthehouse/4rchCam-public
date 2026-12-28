#import "ViewController.h"
#import "FilterEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <Photos/Photos.h>
#import <AVKit/AVKit.h>
#import <MobileCoreServices/MobileCoreServices.h>

typedef NS_ENUM(NSInteger, CameraCaptureMode) {
    CameraCaptureModePhoto = 0,
    CameraCaptureModeVideo = 1
};

static BOOL SystemVersionIsAtLeast(NSString *version) {
    return [[[UIDevice currentDevice] systemVersion] compare:version
                                                     options:NSNumericSearch] != NSOrderedAscending;
}

@interface ViewController () <AVCaptureVideoDataOutputSampleBufferDelegate,
                              UIImagePickerControllerDelegate, UINavigationControllerDelegate>

@property (strong, nonatomic) AVCaptureSession *session;
@property (strong, nonatomic) AVCaptureDeviceInput *videoInput;
@property (strong, nonatomic) AVCaptureStillImageOutput *stillOutput;
@property (strong, nonatomic) AVCaptureVideoDataOutput *videoDataOutput;
@property (strong, nonatomic) dispatch_queue_t captureQueue;
@property (assign, nonatomic) BOOL sessionConfigured;
@property (assign, nonatomic) BOOL isFrontCamera;
@property (assign, nonatomic) BOOL capturingPhoto;
@property (assign, nonatomic) BOOL countdownActive;
@property (assign, nonatomic) BOOL qualitySettingsDirty;
@property (assign, nonatomic) CGFloat lastSourceAspectRatio;
@property (assign, nonatomic) CGFloat currentZoomFactor;
@property (assign, nonatomic) NSInteger previewFrameCounter;
@property (assign, nonatomic) NSInteger previewSkipDivisor;

@property (strong, nonatomic) AVAssetWriter *assetWriter;
@property (strong, nonatomic) AVAssetWriterInput *writerInput;
@property (strong, nonatomic) AVAssetWriterInputPixelBufferAdaptor *pixelBufferAdaptor;
@property (strong, nonatomic) NSURL *recordingFileURL;
@property (assign, nonatomic) BOOL wantRecording;
@property (assign, nonatomic) BOOL recordingSessionStarted;

@property (strong, nonatomic) NSArray *presets;
@property (assign, nonatomic) NSInteger selectedFilterIndex;
@property (assign, nonatomic) CGFloat filterIntensity;
@property (assign, nonatomic) CameraCaptureMode captureMode;

@property (assign, nonatomic) BOOL editingPhoto;
@property (strong, nonatomic) UIImage *editingOriginalImage;
@property (strong, nonatomic) UIImage *editingFilteredImage;

@property (strong, nonatomic) UIImage *lastCapturedImage;
@property (strong, nonatomic) NSURL *lastCapturedVideoURL;
@property (assign, nonatomic) BOOL lastCaptureWasVideo;
@property (copy, nonatomic) NSString *lastCaptureFilterName;
@property (strong, nonatomic) UIView *photoViewerView;
@property (strong, nonatomic) UIImageView *photoViewerImageView;
@property (strong, nonatomic) UILabel *photoViewerInfoLabel;

@property (assign, nonatomic) NSInteger flashIndex;   // 0 Off, 1 On, 2 Auto
@property (assign, nonatomic) NSInteger timerIndex;   // индексы в @[@0, @3, @10]
@property (assign, nonatomic) BOOL gridOn;

// Настройки качества и соотношений (хранятся в NSUserDefaults).
@property (assign, nonatomic) NSInteger photoAspectIndex;
@property (assign, nonatomic) NSInteger videoAspectIndex;
@property (assign, nonatomic) NSInteger videoQualityIndex;  // 0=720p 1=1080p 2=4K
@property (assign, nonatomic) NSInteger frameRateIndex;     // 0=24 1=30 2=60
@property (assign, nonatomic) NSInteger photoQualityIndex;  // 0=High 1=Medium 2=Low
@property (assign, nonatomic) CGFloat activeRecordingAspectRatio;

@property (strong, nonatomic) UIImageView *previewImageView;
@property (strong, nonatomic) UIView *gridView;
@property (strong, nonatomic) UIView *gridLine1;
@property (strong, nonatomic) UIView *gridLine2;
@property (strong, nonatomic) UIView *gridLine3;
@property (strong, nonatomic) UIView *gridLine4;

@property (strong, nonatomic) UIButton *flashButton;
@property (strong, nonatomic) UILabel *statusLabel;
@property (strong, nonatomic) UILabel *countdownLabel;

@property (strong, nonatomic) UIView *bottomBar;
@property (strong, nonatomic) UIScrollView *filterScrollView;
@property (strong, nonatomic) UISlider *intensitySlider;
@property (strong, nonatomic) UILabel *intensityValueLabel;

@property (strong, nonatomic) UIView *cameraControlsView;
@property (strong, nonatomic) UIButton *galleryButton;
@property (strong, nonatomic) UIButton *shutterButton;
@property (strong, nonatomic) UIButton *switchCameraButton;
@property (strong, nonatomic) UIButton *photoModeButton;
@property (strong, nonatomic) UIButton *videoModeButton;
@property (strong, nonatomic) CAGradientLayer *bottomBarGradientLayer;

@property (strong, nonatomic) UIView *editControlsView;
@property (strong, nonatomic) UIButton *saveEditButton;
@property (strong, nonatomic) UIButton *closeEditButton;

@property (strong, nonatomic) UIButton *settingsButton;
@property (strong, nonatomic) UIButton *aspectButton;
@property (strong, nonatomic) UIButton *gridToggleButton;
@property (strong, nonatomic) NSArray *timerButtons;
@property (strong, nonatomic) UIView *settingsPanel;
@property (strong, nonatomic) UIScrollView *aspectScrollView;
@property (strong, nonatomic) NSArray *videoQualityButtons;
@property (strong, nonatomic) NSArray *frameRateButtons;
@property (strong, nonatomic) NSArray *photoQualityButtons;
@property (strong, nonatomic) CAGradientLayer *settingsPanelGradientLayer;

@end

@implementation ViewController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.presets = [FilterEngine allPresets];
    self.selectedFilterIndex = 0;
    self.filterIntensity = 1.0;
    self.captureMode = CameraCaptureModePhoto;
    self.currentZoomFactor = 1.0;
    self.previewSkipDivisor = 2;
    self.gridOn = YES;
    self.captureQueue = dispatch_queue_create("com.example.camera.queue", DISPATCH_QUEUE_SERIAL);
    [self loadQualityDefaults];
    self.activeRecordingAspectRatio = [self currentAspectRatio];

    [self buildPreviewViews];
    [self buildTopControls];
    [self buildBottomControls];
    [self buildEditControls];
    [self buildSettingsControls];
    [self addGestures];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.sessionConfigured && !self.editingPhoto) {
        [self requestCameraPermissionAndSetup];
    }
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (CGFloat)topLayoutInset {
    if (SystemVersionIsAtLeast(@"11.0")) {
        return MAX(20.0, self.view.safeAreaInsets.top);
    }
    return 20.0;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    CGFloat height = CGRectGetHeight(self.view.bounds);
    if (width <= 0 || height <= 0) {
        return;
    }

    self.previewImageView.frame = self.view.bounds;
    self.gridView.frame = self.view.bounds;
    CGFloat thirdX = width / 3.0;
    CGFloat thirdY = height / 3.0;
    self.gridLine1.frame = CGRectMake(thirdX, 0, 1, height);
    self.gridLine2.frame = CGRectMake(thirdX * 2.0, 0, 1, height);
    self.gridLine3.frame = CGRectMake(0, thirdY, width, 1);
    self.gridLine4.frame = CGRectMake(0, thirdY * 2.0, width, 1);

    CGFloat topY = [self topLayoutInset] + 4;
    self.flashButton.frame = CGRectMake(10, topY, 96, 40);
    self.settingsButton.frame = CGRectMake((width - 76) / 2.0, topY, 76, 40);
    self.aspectButton.frame = CGRectMake(width - 106, topY, 96, 40);
    self.statusLabel.frame = CGRectMake(20, topY + 44, width - 40, 24);

    CGFloat panelWidth = width - 20;
    self.settingsPanel.frame = CGRectMake(10, topY + 88, panelWidth, 356);
    self.settingsPanelGradientLayer.frame = self.settingsPanel.bounds;
    self.gridToggleButton.frame = CGRectMake(panelWidth - 86, 36, 64, 32);
    self.aspectScrollView.frame = CGRectMake(96, 132, panelWidth - 108, 34);
    [self layoutSegmentButtons:self.timerButtons y:72 panelWidth:panelWidth];
    [self layoutSegmentButtons:self.videoQualityButtons y:198 panelWidth:panelWidth];
    [self layoutSegmentButtons:self.frameRateButtons y:256 panelWidth:panelWidth];
    [self layoutSegmentButtons:self.photoQualityButtons y:314 panelWidth:panelWidth];
    self.countdownLabel.frame = CGRectMake((width - 120) / 2.0, (height - 120) / 2.0, 120, 120);

    CGFloat bottomHeight = 196;
    self.bottomBar.frame = CGRectMake(0, height - bottomHeight, width, bottomHeight);
    self.bottomBarGradientLayer.frame = self.bottomBar.bounds;
    self.filterScrollView.frame = CGRectMake(0, 8, width, 38);
    self.intensitySlider.frame = CGRectMake(84, 52, width - 84 - 64, 34);
    self.intensityValueLabel.frame = CGRectMake(width - 56, 56, 48, 26);

    self.cameraControlsView.frame = CGRectMake(0, 96, width, 100);
    self.galleryButton.frame = CGRectMake(16, 22, 56, 56);
    CGRect shutterFrame = CGRectMake((width - 112) / 2.0, 22, 112, 56);
    BOOL shutterFrameChanged = !CGRectEqualToRect(self.shutterButton.frame, shutterFrame);
    self.shutterButton.frame = shutterFrame;
    self.shutterButton.layer.cornerRadius = 28;
    if (!self.wantRecording && shutterFrameChanged) {
        [self updateShutterButtonStyle];
    }
    self.switchCameraButton.frame = CGRectMake(width - 72, 22, 56, 56);
    self.photoModeButton.frame = CGRectMake((width - 170) / 2.0, 66, 85, 28);
    self.videoModeButton.frame = CGRectMake((width - 170) / 2.0 + 85, 66, 85, 28);

    self.editControlsView.frame = CGRectMake(0, 96, width, 100);
    self.saveEditButton.frame = CGRectMake(width / 2.0 - 140, 14, 120, 52);
    self.closeEditButton.frame = CGRectMake(width / 2.0 + 20, 14, 120, 52);
}

#pragma mark - UI build

#pragma mark - iOS 6 style helpers

- (UIFont *)ios6FontWithSize:(CGFloat)size bold:(BOOL)bold {
    NSString *name = bold ? @"HelveticaNeue-Bold" : @"HelveticaNeue";
    UIFont *font = [UIFont fontWithName:name size:size];
    return font ? font : [UIFont systemFontOfSize:size];
}

- (UIImage *)ios6GlossyImageWithSelected:(BOOL)selected highlighted:(BOOL)highlighted size:(CGSize)size cornerRadius:(CGFloat)cornerRadius {
    CGSize imageSize = (size.width > 0 && size.height > 0) ? size : CGSizeMake(80, 36);
    CGFloat scale = [UIScreen mainScreen].scale;
    if (scale <= 0) {
        scale = 1.0;
    }

    static NSCache *glossyImageCache = nil;
    static dispatch_once_t cacheOnceToken = 0;
    dispatch_once(&cacheOnceToken, ^{
        glossyImageCache = [[NSCache alloc] init];
        glossyImageCache.countLimit = 64;
    });
    NSString *cacheKey = [NSString stringWithFormat:@"sel:%d-hl:%d-w%.0f-h%.0f-r%.0f-s%.0f",
                          selected ? 1 : 0, highlighted ? 1 : 0,
                          imageSize.width, imageSize.height, cornerRadius, scale];
    UIImage *cachedImage = [glossyImageCache objectForKey:cacheKey];
    if (cachedImage) {
        return cachedImage;
    }

    UIGraphicsBeginImageContextWithOptions(imageSize, NO, scale);
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context) {
        UIGraphicsEndImageContext();
        return nil;
    }

    CGRect rect = CGRectMake(0, 0, imageSize.width, imageSize.height);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(rect, 0.5, 0.5)
                                                    cornerRadius:cornerRadius];

    CGFloat topComponents[4];
    CGFloat bottomComponents[4];
    if (selected) {
        topComponents[0] = 0.45; topComponents[1] = 0.65; topComponents[2] = 0.92; topComponents[3] = 1.0;
        bottomComponents[0] = highlighted ? 0.12 : 0.18;
        bottomComponents[1] = highlighted ? 0.32 : 0.42;
        bottomComponents[2] = highlighted ? 0.65 : 0.76;
        bottomComponents[3] = 1.0;
    } else {
        topComponents[0] = 1.0; topComponents[1] = 1.0; topComponents[2] = 1.0; topComponents[3] = 1.0;
        CGFloat bottomValue = highlighted ? 0.62 : 0.78;
        bottomComponents[0] = bottomValue; bottomComponents[1] = bottomValue;
        bottomComponents[2] = bottomValue; bottomComponents[3] = 1.0;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGFloat components[8];
    for (int i = 0; i < 4; i++) {
        components[i] = topComponents[i];
        components[i + 4] = bottomComponents[i];
    }
    CGGradientRef gradient = CGGradientCreateWithColorSpace(colorSpace, components, NULL, 2);

    CGContextSaveGState(context);
    [path addClip];
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0),
                                CGPointMake(0, imageSize.height), 0);

    // Глянцевый блик на верхней половине — главный признак iOS 6.
    CGFloat glossComponents[8] = {1, 1, 1, 0.55, 1, 1, 1, 0.02};
    CGGradientRef gloss = CGGradientCreateWithColorSpace(colorSpace, glossComponents, NULL, 2);
    CGContextDrawLinearGradient(context, gloss, CGPointMake(0, 0),
                                CGPointMake(0, imageSize.height * 0.55), 0);
    CGGradientRelease(gloss);
    CGContextRestoreGState(context);

    CGGradientRelease(gradient);
    CGColorSpaceRelease(colorSpace);

    [[UIColor colorWithWhite:0 alpha:0.4] setStroke];
    path.lineWidth = 1.0;
    [path stroke];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (image) {
        [glossyImageCache setObject:image forKey:cacheKey];
    }
    return image;
}

- (void)styleIOS6Button:(UIButton *)button selected:(BOOL)selected cornerRadius:(CGFloat)cornerRadius {
    CGSize size = button.bounds.size;
    if (size.width <= 0 || size.height <= 0) {
        size = CGSizeMake(80, 36);
    }
    UIImage *normalImage = [self ios6GlossyImageWithSelected:selected highlighted:NO
                                                        size:size cornerRadius:cornerRadius];
    UIImage *highlightedImage = [self ios6GlossyImageWithSelected:selected highlighted:YES
                                                              size:size cornerRadius:cornerRadius];
    [button setBackgroundImage:normalImage forState:UIControlStateNormal];
    [button setBackgroundImage:highlightedImage forState:UIControlStateHighlighted];
    button.backgroundColor = [UIColor clearColor];
    button.layer.cornerRadius = 0;
    button.layer.borderWidth = 0;
    button.layer.shadowColor = [[UIColor blackColor] colorWithAlphaComponent:0.35].CGColor;
    button.layer.shadowOpacity = 0.6;
    button.layer.shadowRadius = 2.0;
    button.layer.shadowOffset = CGSizeMake(0, 1);
    [button setTitleColor:selected ? [UIColor whiteColor] : [UIColor colorWithWhite:0.15 alpha:1.0]
                 forState:UIControlStateNormal];
    button.titleLabel.shadowColor = selected ? [[UIColor blackColor] colorWithAlphaComponent:0.35]
                                             : [[UIColor whiteColor] colorWithAlphaComponent:0.7];
    button.titleLabel.shadowOffset = CGSizeMake(0, 1);
    button.accessibilityTraits = selected ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected)
                                          : UIAccessibilityTraitButton;
}

- (void)styleIOS6PillButton:(UIButton *)button selected:(BOOL)selected {
    CGFloat cornerRadius = button.bounds.size.height > 0 ? button.bounds.size.height / 2.0 : 17;
    [self styleIOS6Button:button selected:selected cornerRadius:cornerRadius];
}

- (CAGradientLayer *)ios6GradientLayerWithTopColor:(UIColor *)topColor bottomColor:(UIColor *)bottomColor {
    CAGradientLayer *layer = [[CAGradientLayer alloc] init];
    layer.colors = @[(id)topColor.CGColor, (id)bottomColor.CGColor];
    layer.locations = @[@0.0, @1.0];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    return layer;
}

- (UIImage *)ios6SliderThumbImage {
    return [self ios6GlossyImageWithSelected:NO highlighted:NO size:CGSizeMake(24, 24) cornerRadius:12];
}

- (void)layoutSegmentButtons:(NSArray *)buttons y:(CGFloat)y panelWidth:(CGFloat)panelWidth {
    if (buttons.count == 0) {
        return;
    }
    CGFloat spacing = 4;
    CGFloat areaWidth = panelWidth - 108;
    CGFloat buttonWidth = (areaWidth - spacing * (buttons.count - 1)) / buttons.count;
    for (NSUInteger i = 0; i < buttons.count; i++) {
        UIButton *button = buttons[i];
        CGRect newFrame = CGRectMake(96 + i * (buttonWidth + spacing), y, buttonWidth, 32);
        if (!CGRectEqualToRect(button.frame, newFrame)) {
            button.frame = newFrame;
            [self styleIOS6Button:button selected:button.selected cornerRadius:6];
        }
    }
}

- (void)updateSegmentButtons:(NSArray *)buttons selectedIndex:(NSInteger)selectedIndex {
    for (NSUInteger i = 0; i < buttons.count; i++) {
        UIButton *button = buttons[i];
        button.selected = ((NSInteger)i == selectedIndex);
        [self styleIOS6Button:button selected:button.selected cornerRadius:6];
    }
}

- (UIButton *)controlButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [self ios6FontWithSize:15 bold:YES];
    [self styleIOS6Button:button selected:NO cornerRadius:6];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UILabel *)makeLabelWithText:(NSString *)text fontSize:(CGFloat)fontSize {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [self ios6FontWithSize:fontSize bold:NO];
    label.textColor = [UIColor whiteColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.shadowColor = [[UIColor blackColor] colorWithAlphaComponent:0.6];
    label.shadowOffset = CGSizeMake(0, 1);
    return label;
}

- (void)buildPreviewViews {
    self.previewImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.previewImageView.clipsToBounds = YES;
    self.previewImageView.backgroundColor = [UIColor blackColor];
    self.previewImageView.userInteractionEnabled = YES;
    [self.view addSubview:self.previewImageView];

    self.gridView = [[UIView alloc] initWithFrame:CGRectZero];
    self.gridView.userInteractionEnabled = NO;
    self.gridView.backgroundColor = [UIColor clearColor];
    self.gridView.hidden = !self.gridOn;
    [self.view addSubview:self.gridView];

    UIColor *lineColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
    self.gridLine1 = [[UIView alloc] init];
    self.gridLine2 = [[UIView alloc] init];
    self.gridLine3 = [[UIView alloc] init];
    self.gridLine4 = [[UIView alloc] init];
    for (UIView *line in @[self.gridLine1, self.gridLine2, self.gridLine3, self.gridLine4]) {
        line.backgroundColor = lineColor;
        [self.gridView addSubview:line];
    }
}

- (void)buildTopControls {
    self.flashButton = [self controlButtonWithTitle:@"⚡ Off" action:@selector(flashButtonTapped)];
    self.aspectButton = [self controlButtonWithTitle:@"▭" action:@selector(aspectTopButtonTapped)];
    [self.view addSubview:self.flashButton];
    [self.view addSubview:self.aspectButton];

    self.statusLabel = [self makeLabelWithText:@"" fontSize:15];
    self.statusLabel.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.75];
    self.statusLabel.layer.cornerRadius = 4;
    self.statusLabel.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35].CGColor;
    self.statusLabel.layer.borderWidth = 1.0;
    self.statusLabel.clipsToBounds = YES;
    self.statusLabel.hidden = YES;
    [self.view addSubview:self.statusLabel];

    self.countdownLabel = [self makeLabelWithText:@"" fontSize:72];
    self.countdownLabel.font = [self ios6FontWithSize:72 bold:YES];
    self.countdownLabel.hidden = YES;
    [self.view addSubview:self.countdownLabel];
}

- (void)buildBottomControls {
    self.bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.bottomBar.backgroundColor = [UIColor blackColor];
    self.bottomBarGradientLayer = [self ios6GradientLayerWithTopColor:[UIColor colorWithWhite:0.18 alpha:1.0]
                                                          bottomColor:[UIColor colorWithWhite:0.02 alpha:1.0]];
    [self.bottomBar.layer insertSublayer:self.bottomBarGradientLayer atIndex:0];
    [self.view addSubview:self.bottomBar];

    self.filterScrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.filterScrollView.showsHorizontalScrollIndicator = NO;
    [self.bottomBar addSubview:self.filterScrollView];
    [self buildFilterButtons];

    UILabel *intensityLabel = [self makeLabelWithText:@"Effect" fontSize:14];
    intensityLabel.frame = CGRectMake(4, 56, 76, 26);
    [self.bottomBar addSubview:intensityLabel];

    self.intensitySlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.intensitySlider.minimumValue = 0;
    self.intensitySlider.maximumValue = 1;
    self.intensitySlider.value = 1;
    self.intensitySlider.minimumTrackTintColor = [UIColor colorWithRed:0.22 green:0.42 blue:0.78 alpha:1.0];
    self.intensitySlider.maximumTrackTintColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    [self.intensitySlider setThumbImage:[self ios6SliderThumbImage] forState:UIControlStateNormal];
    [self.intensitySlider setThumbImage:[self ios6SliderThumbImage] forState:UIControlStateHighlighted];
    [self.intensitySlider addTarget:self action:@selector(intensityChanged:)
                   forControlEvents:UIControlEventValueChanged];
    [self.bottomBar addSubview:self.intensitySlider];

    self.intensityValueLabel = [self makeLabelWithText:@"100%" fontSize:14];
    [self.bottomBar addSubview:self.intensityValueLabel];

    self.cameraControlsView = [[UIView alloc] initWithFrame:CGRectZero];
    [self.bottomBar addSubview:self.cameraControlsView];

    self.galleryButton = [self controlButtonWithTitle:@"Gallery" action:@selector(galleryButtonTapped)];
    self.galleryButton.accessibilityLabel = @"Gallery";
    [self.cameraControlsView addSubview:self.galleryButton];

    self.shutterButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.shutterButton setTitle:@"●" forState:UIControlStateNormal];
    self.shutterButton.titleLabel.font = [self ios6FontWithSize:34 bold:YES];
    [self.shutterButton setTitleColor:[UIColor colorWithWhite:0.15 alpha:1.0] forState:UIControlStateNormal];
    self.shutterButton.backgroundColor = [UIColor whiteColor];
    self.shutterButton.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1.0].CGColor;
    self.shutterButton.layer.borderWidth = 2.0;
    self.shutterButton.layer.shadowColor = [[UIColor blackColor] colorWithAlphaComponent:0.6].CGColor;
    self.shutterButton.layer.shadowOpacity = 0.8;
    self.shutterButton.layer.shadowRadius = 3.0;
    self.shutterButton.layer.shadowOffset = CGSizeMake(0, 2);
    [self.shutterButton addTarget:self action:@selector(shutterButtonTapped)
                 forControlEvents:UIControlEventTouchUpInside];
    [self.cameraControlsView addSubview:self.shutterButton];

    self.switchCameraButton = [self controlButtonWithTitle:@"Switch" action:@selector(switchCameraButtonTapped)];
    [self.cameraControlsView addSubview:self.switchCameraButton];

    self.photoModeButton = [self controlButtonWithTitle:@"Photo" action:@selector(photoModeButtonTapped)];
    [self.cameraControlsView addSubview:self.photoModeButton];
    self.videoModeButton = [self controlButtonWithTitle:@"Video" action:@selector(videoModeButtonTapped)];
    [self.cameraControlsView addSubview:self.videoModeButton];
    [self updateModeButtonStates];
}

- (void)buildFilterButtons {
    CGFloat x = 8;
    UIFont *font = [self ios6FontWithSize:15 bold:YES];
    for (NSUInteger i = 0; i < self.presets.count; i++) {
        FilterPreset *preset = self.presets[i];
        CGSize textSize = [preset.name sizeWithAttributes:@{NSFontAttributeName: font}];
        CGFloat buttonWidth = textSize.width + 28;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.frame = CGRectMake(x, 2, buttonWidth, 34);
        button.tag = (NSInteger)i;
        [button setTitle:preset.name forState:UIControlStateNormal];
        button.titleLabel.font = font;
        [self styleIOS6PillButton:button selected:(i == self.selectedFilterIndex)];
        [button addTarget:self action:@selector(filterButtonTapped:)
         forControlEvents:UIControlEventTouchUpInside];
        [self.filterScrollView addSubview:button];
        x += buttonWidth + 8;
    }
    self.filterScrollView.contentSize = CGSizeMake(x + 8, 38);
    [self updateFilterButtonStates];
}

- (void)buildEditControls {
    self.editControlsView = [[UIView alloc] initWithFrame:CGRectZero];
    self.editControlsView.hidden = YES;
    [self.bottomBar addSubview:self.editControlsView];

    self.saveEditButton = [self controlButtonWithTitle:@"Save" action:@selector(saveEditButtonTapped)];
    [self.editControlsView addSubview:self.saveEditButton];

    self.closeEditButton = [self controlButtonWithTitle:@"Close" action:@selector(closeEditButtonTapped)];
    [self.editControlsView addSubview:self.closeEditButton];
}

#pragma mark - Settings: quality and aspect ratio

- (void)loadQualityDefaults {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.photoAspectIndex = [defaults objectForKey:@"photoAspectIndex"] ? [defaults integerForKey:@"photoAspectIndex"] : 1;
    self.videoAspectIndex = [defaults objectForKey:@"videoAspectIndex"] ? [defaults integerForKey:@"videoAspectIndex"] : 0;
    self.videoQualityIndex = [defaults objectForKey:@"videoQualityIndex"] ? [defaults integerForKey:@"videoQualityIndex"] : 1;
    self.frameRateIndex = [defaults objectForKey:@"frameRateIndex"] ? [defaults integerForKey:@"frameRateIndex"] : 1;
    self.photoQualityIndex = [defaults objectForKey:@"photoQualityIndex"] ? [defaults integerForKey:@"photoQualityIndex"] : 0;

    self.photoAspectIndex = MAX(0, MIN(3, self.photoAspectIndex));
    self.videoAspectIndex = MAX(0, MIN(8, self.videoAspectIndex));
    self.videoQualityIndex = MAX(0, MIN(2, self.videoQualityIndex));
    self.frameRateIndex = MAX(0, MIN(2, self.frameRateIndex));
    self.photoQualityIndex = MAX(0, MIN(2, self.photoQualityIndex));
}

- (void)saveQualityDefaults {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:self.photoAspectIndex forKey:@"photoAspectIndex"];
    [defaults setInteger:self.videoAspectIndex forKey:@"videoAspectIndex"];
    [defaults setInteger:self.videoQualityIndex forKey:@"videoQualityIndex"];
    [defaults setInteger:self.frameRateIndex forKey:@"frameRateIndex"];
    [defaults setInteger:self.photoQualityIndex forKey:@"photoQualityIndex"];
    [defaults synchronize];
}

// Фото (портрет): Full, 3:4, 1:1, 9:16 — значения это width/height результата.
- (NSArray *)photoAspectLabels {
    return @[@"Full", @"3:4", @"1:1", @"9:16"];
}

- (NSArray *)photoAspectValues {
    return @[@0, @0.75, @1.0, @(9.0 / 16.0)];
}

// Видео: Фильмовый/социальный набор шире, чем у фото.
- (NSArray *)videoAspectLabels {
    return @[@"Full", @"1:1", @"4:5", @"3:4", @"9:16", @"4:3", @"16:9", @"17:9", @"21:9"];
}

- (NSArray *)videoAspectValues {
    return @[@0, @1.0, @0.8, @0.75, @(9.0 / 16.0), @(4.0 / 3.0), @(16.0 / 9.0), @(17.0 / 9.0), @(21.0 / 9.0)];
}

- (CGFloat)aspectValueAtIndex:(NSInteger)index values:(NSArray *)values {
    if (index < 0 || index >= (NSInteger)values.count) {
        return 0;
    }
    NSNumber *value = values[index];
    return [value floatValue];
}

- (CGFloat)photoAspectRatio {
    return [self aspectValueAtIndex:self.photoAspectIndex values:[self photoAspectValues]];
}

- (CGFloat)currentAspectRatio {
    if (self.editingPhoto) {
        return [self photoAspectRatio];
    }
    if (self.captureMode == CameraCaptureModeVideo) {
        return [self aspectValueAtIndex:self.videoAspectIndex values:[self videoAspectValues]];
    }
    return [self photoAspectRatio];
}

- (NSArray *)segmentButtonsWithTitles:(NSArray *)titles selectedIndex:(NSInteger)selectedIndex action:(SEL)action {
    NSMutableArray *buttons = [NSMutableArray array];
    UIFont *font = [self ios6FontWithSize:13 bold:YES];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = (NSInteger)i;
        button.selected = ((NSInteger)i == selectedIndex);
        [button setTitle:titles[i] forState:UIControlStateNormal];
        button.titleLabel.font = font;
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        [self styleIOS6Button:button selected:button.selected cornerRadius:6];
        [buttons addObject:button];
    }
    return [buttons copy];
}

- (void)buildSettingsControls {
    self.settingsButton = [self controlButtonWithTitle:@"Settings" action:@selector(settingsButtonTapped)];
    [self.view addSubview:self.settingsButton];

    self.settingsPanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.settingsPanel.backgroundColor = [UIColor whiteColor];
    self.settingsPanelGradientLayer = [self ios6GradientLayerWithTopColor:[UIColor colorWithWhite:0.98 alpha:0.96]
                                                            bottomColor:[UIColor colorWithWhite:0.82 alpha:0.96]];
    self.settingsPanelGradientLayer.cornerRadius = 10;
    self.settingsPanelGradientLayer.masksToBounds = YES;
    [self.settingsPanel.layer insertSublayer:self.settingsPanelGradientLayer atIndex:0];
    self.settingsPanel.layer.cornerRadius = 10;
    self.settingsPanel.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1.0].CGColor;
    self.settingsPanel.layer.borderWidth = 1.0;
    self.settingsPanel.layer.shadowColor = [[UIColor blackColor] colorWithAlphaComponent:0.55].CGColor;
    self.settingsPanel.layer.shadowOpacity = 0.7;
    self.settingsPanel.layer.shadowRadius = 6.0;
    self.settingsPanel.layer.shadowOffset = CGSizeMake(0, 2);
    self.settingsPanel.hidden = YES;
    [self.view addSubview:self.settingsPanel];

    CGFloat panelWidth = CGRectGetWidth(self.view.bounds) - 20;
    UILabel *titleLabel = [self makeLabelWithText:@"4rchCam" fontSize:16];
    titleLabel.font = [self ios6FontWithSize:16 bold:YES];
    titleLabel.textColor = [UIColor colorWithWhite:0.13 alpha:1.0];
    titleLabel.shadowColor = [[UIColor whiteColor] colorWithAlphaComponent:0.7];
    titleLabel.frame = CGRectMake(0, 6, panelWidth, 24);
    [self.settingsPanel addSubview:titleLabel];

    NSArray *labelDefinitions = @[
        @{@"text": @"Grid", @"y": @38},
        @{@"text": @"Timer", @"y": @74},
        @{@"text": @"Aspect", @"y": @110},
        @{@"text": @"Video", @"y": @176},
        @{@"text": @"FPS", @"y": @234},
        @{@"text": @"Photo", @"y": @292}
    ];
    for (NSDictionary *definition in labelDefinitions) {
        UILabel *label = [self makeLabelWithText:definition[@"text"] fontSize:14];
        label.textAlignment = NSTextAlignmentLeft;
        label.textColor = [UIColor colorWithWhite:0.13 alpha:1.0];
        label.shadowColor = [[UIColor whiteColor] colorWithAlphaComponent:0.7];
        label.frame = CGRectMake(12, [definition[@"y"] floatValue], 80, 24);
        [self.settingsPanel addSubview:label];
    }

    for (NSNumber *separatorY in @[@68, @106, @168, @232, @290]) {
        UIView *separator = [[UIView alloc] initWithFrame:CGRectMake(8, [separatorY floatValue], panelWidth - 16, 1)];
        separator.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.12];
        separator.userInteractionEnabled = NO;
        [self.settingsPanel addSubview:separator];
    }

    self.gridToggleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.gridToggleButton.selected = self.gridOn;
    self.gridToggleButton.accessibilityLabel = @"Grid";
    [self.gridToggleButton setTitle:(self.gridOn ? @"ON" : @"OFF") forState:UIControlStateNormal];
    self.gridToggleButton.titleLabel.font = [self ios6FontWithSize:13 bold:YES];
    [self.gridToggleButton addTarget:self action:@selector(gridButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self styleIOS6Button:self.gridToggleButton selected:self.gridOn cornerRadius:14];
    [self.settingsPanel addSubview:self.gridToggleButton];

    self.timerButtons = [self segmentButtonsWithTitles:@[@"Off", @"3s", @"10s"]
                                         selectedIndex:self.timerIndex
                                                action:@selector(timerButtonTapped:)];
    for (UIButton *button in self.timerButtons) {
        [self.settingsPanel addSubview:button];
    }

    self.aspectScrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.aspectScrollView.showsHorizontalScrollIndicator = NO;
    [self.settingsPanel addSubview:self.aspectScrollView];
    [self rebuildAspectOptions];

    self.videoQualityButtons = [self segmentButtonsWithTitles:@[@"720p", @"1080p", @"4K"]
                                                selectedIndex:self.videoQualityIndex
                                                       action:@selector(videoQualityChanged:)];
    for (UIButton *button in self.videoQualityButtons) {
        [self.settingsPanel addSubview:button];
    }

    self.frameRateButtons = [self segmentButtonsWithTitles:@[@"24", @"30", @"60"]
                                             selectedIndex:self.frameRateIndex
                                                    action:@selector(frameRateChanged:)];
    for (UIButton *button in self.frameRateButtons) {
        [self.settingsPanel addSubview:button];
    }

    self.photoQualityButtons = [self segmentButtonsWithTitles:@[@"High", @"Medium", @"Low"]
                                                selectedIndex:self.photoQualityIndex
                                                       action:@selector(photoQualityChanged:)];
    for (UIButton *button in self.photoQualityButtons) {
        [self.settingsPanel addSubview:button];
    }
}

- (void)updateAspectTopButtonTitle {
    BOOL isVideo = (self.captureMode == CameraCaptureModeVideo && !self.editingPhoto);
    NSArray *labels = isVideo ? [self videoAspectLabels] : [self photoAspectLabels];
    NSInteger index = isVideo ? self.videoAspectIndex : self.photoAspectIndex;
    index = MAX(0, MIN((NSInteger)labels.count - 1, index));
    [self.aspectButton setTitle:[NSString stringWithFormat:@"▭ %@", labels[index]] forState:UIControlStateNormal];
}

- (void)rebuildAspectOptions {
    for (UIView *view in [self.aspectScrollView.subviews copy]) {
        [view removeFromSuperview];
    }

    BOOL isVideo = (self.captureMode == CameraCaptureModeVideo && !self.editingPhoto);
    NSArray *labels = isVideo ? [self videoAspectLabels] : [self photoAspectLabels];
    NSInteger selectedIndex = isVideo ? self.videoAspectIndex : self.photoAspectIndex;

    CGFloat x = 0;
    UIFont *font = [self ios6FontWithSize:13 bold:YES];
    for (NSUInteger i = 0; i < labels.count; i++) {
        NSString *title = labels[i];
        CGFloat buttonWidth = [title sizeWithAttributes:@{NSFontAttributeName: font}].width + 24;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.frame = CGRectMake(x, 0, buttonWidth, 34);
        button.tag = (NSInteger)i;
        [button setTitle:title forState:UIControlStateNormal];
        button.titleLabel.font = font;
        [self styleIOS6PillButton:button selected:((NSInteger)i == selectedIndex)];
        [button addTarget:self action:@selector(aspectOptionTapped:)
         forControlEvents:UIControlEventTouchUpInside];
        [self.aspectScrollView addSubview:button];
        x += buttonWidth + 6;
    }
    self.aspectScrollView.contentSize = CGSizeMake(x, 34);
    [self updateAspectButtonStatesWithSelectedIndex:selectedIndex];
    [self updateAspectTopButtonTitle];
}

- (void)updateAspectButtonStatesWithSelectedIndex:(NSInteger)selectedIndex {
    for (UIView *view in self.aspectScrollView.subviews) {
        if (![view isKindOfClass:[UIButton class]]) {
            continue;
        }
        UIButton *button = (UIButton *)view;
        BOOL selected = (button.tag == selectedIndex);
        [self styleIOS6PillButton:button selected:selected];
    }
}

- (void)settingsButtonTapped {
    self.settingsPanel.hidden = !self.settingsPanel.hidden;
    [self.settingsButton setTitle:(self.settingsPanel.hidden ? @"Settings" : @"Done") forState:UIControlStateNormal];
    if (!self.settingsPanel.hidden) {
        [self.view bringSubviewToFront:self.settingsPanel];
        [self.view bringSubviewToFront:self.settingsButton];
    }
}

- (void)aspectOptionTapped:(UIButton *)sender {
    if (self.captureMode == CameraCaptureModeVideo && !self.editingPhoto) {
        self.videoAspectIndex = sender.tag;
    } else {
        self.photoAspectIndex = sender.tag;
    }
    [self saveQualityDefaults];
    [self updateAspectButtonStatesWithSelectedIndex:sender.tag];
    if (self.editingPhoto) {
        [self refreshEditedImage];
    }
}

- (void)videoQualityChanged:(UIButton *)sender {
    self.videoQualityIndex = sender.tag;
    [self saveQualityDefaults];
    [self updateSegmentButtons:self.videoQualityButtons selectedIndex:self.videoQualityIndex];
    self.qualitySettingsDirty = YES;
    [self applyCaptureQualitySettings];
}

- (void)frameRateChanged:(UIButton *)sender {
    self.frameRateIndex = sender.tag;
    [self saveQualityDefaults];
    [self updateSegmentButtons:self.frameRateButtons selectedIndex:self.frameRateIndex];
    self.qualitySettingsDirty = YES;
    [self applyFrameRateToCurrentDevice];
    if (!self.capturingPhoto) {
        self.qualitySettingsDirty = NO;
    }
}

- (void)photoQualityChanged:(UIButton *)sender {
    self.photoQualityIndex = sender.tag;
    [self saveQualityDefaults];
    [self updateSegmentButtons:self.photoQualityButtons selectedIndex:self.photoQualityIndex];
    NSArray *titles = @[@"High", @"Medium", @"Low"];
    [self showStatus:[NSString stringWithFormat:@"Photo quality: %@", titles[self.photoQualityIndex]]];
}

- (void)addGestures {
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(previewTapped:)];
    [self.previewImageView addGestureRecognizer:tap];

    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self
                                                                                action:@selector(previewPinched:)];
    [self.previewImageView addGestureRecognizer:pinch];
}

#pragma mark - Helpers

- (FilterPreset *)selectedPreset {
    if (self.selectedFilterIndex < 0 || self.selectedFilterIndex >= (NSInteger)self.presets.count) {
        return self.presets.firstObject;
    }
    return self.presets[self.selectedFilterIndex];
}

- (void)showStatus:(NSString *)text {
    self.statusLabel.text = text;
    self.statusLabel.hidden = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        self.statusLabel.hidden = YES;
    });
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                     message:message
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)updateFilterButtonStates {
    for (UIView *view in self.filterScrollView.subviews) {
        if (![view isKindOfClass:[UIButton class]]) {
            continue;
        }
        UIButton *button = (UIButton *)view;
        BOOL selected = (button.tag == self.selectedFilterIndex);
        [self styleIOS6PillButton:button selected:selected];
    }
}

- (AVCaptureDevice *)currentVideoDevice {
    return self.videoInput ? self.videoInput.device : nil;
}

- (AVCaptureDevice *)deviceForPosition:(AVCaptureDevicePosition)position {
    NSArray *devices = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
    for (AVCaptureDevice *device in devices) {
        if (device.position == position) {
            return device;
        }
    }
    return nil;
}

#pragma mark - Capture quality application

- (NSInteger)selectedFrameRate {
    NSArray *values = @[@24, @30, @60];
    if (self.frameRateIndex < 0 || self.frameRateIndex >= (NSInteger)values.count) {
        return 30;
    }
    return [values[self.frameRateIndex] integerValue];
}

- (NSString *)desiredSessionPreset {
    if (self.captureMode != CameraCaptureModeVideo) {
        return AVCaptureSessionPresetHigh;
    }
    switch (self.videoQualityIndex) {
        case 0:
            return AVCaptureSessionPreset1280x720;
        case 2:
            // Строка вместо AVCaptureSessionPreset3840x2160: константа появилась в iOS 9,
            // прямая ссылка на нее ломала бы запуск на iOS 8.
            return SystemVersionIsAtLeast(@"9.0") ? @"3840x2160" : AVCaptureSessionPresetHigh;
        default:
            return AVCaptureSessionPreset1920x1080;
    }
}

- (void)applyCaptureQualitySettings {
    if (!self.session || !self.sessionConfigured || self.wantRecording || self.capturingPhoto) {
        return;
    }
    if (!self.qualitySettingsDirty) {
        return;
    }
    self.qualitySettingsDirty = NO;
    NSArray *candidates = @[
        [self desiredSessionPreset],
        AVCaptureSessionPresetHigh,
        AVCaptureSessionPreset1920x1080,
        AVCaptureSessionPreset1280x720
    ];
    [self.session beginConfiguration];
    for (NSString *preset in candidates) {
        if ([self.session canSetSessionPreset:preset]) {
            self.session.sessionPreset = preset;
            break;
        }
    }
    [self.session commitConfiguration];
    [self applyFrameRateToCurrentDevice];
}

- (void)applyFrameRateToCurrentDevice {
    AVCaptureDevice *device = [self currentVideoDevice];
    if (!device || self.wantRecording || self.capturingPhoto) {
        return;
    }

    NSInteger fps = [self selectedFrameRate];
    CGFloat targetArea = 1920 * 1080;
    if (self.videoQualityIndex == 0) {
        targetArea = 1280 * 720;
    } else if (self.videoQualityIndex == 2) {
        targetArea = 3840 * 2160;
    }

    AVCaptureDeviceFormat *bestFormat = nil;
    CGFloat bestArea = 0;
    for (AVCaptureDeviceFormat *format in device.formats) {
        BOOL supportsFps = NO;
        for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
            if (range.minFrameRate <= fps && range.maxFrameRate >= fps) {
                supportsFps = YES;
                break;
            }
        }
        if (!supportsFps) {
            continue;
        }
        CMVideoDimensions dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription);
        CGFloat area = (CGFloat)dimensions.width * (CGFloat)dimensions.height;
        if (area <= targetArea && area > bestArea) {
            bestArea = area;
            bestFormat = format;
        }
    }

    BOOL shouldSetDurations = (bestFormat != nil);
    if (!bestFormat) {
        for (AVFrameRateRange *range in device.activeFormat.videoSupportedFrameRateRanges) {
            if (range.minFrameRate <= fps && range.maxFrameRate >= fps) {
                shouldSetDurations = YES;
                break;
            }
        }
    }

    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        if (bestFormat) {
            device.activeFormat = bestFormat;
        }
        if (shouldSetDurations) {
            device.activeVideoMinFrameDuration = CMTimeMake(1, (int32_t)fps);
            device.activeVideoMaxFrameDuration = CMTimeMake(1, (int32_t)fps);
        }
        device.videoZoomFactor = 1.0;
        self.currentZoomFactor = 1.0;
        [device unlockForConfiguration];
        [self applyTorchState];
    }
}

#pragma mark - Permission and session setup

- (void)requestCameraPermissionAndSetup {
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (status == AVAuthorizationStatusAuthorized) {
        [self setupSession];
    } else if (status == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo
                                 completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (granted) {
                    [self setupSession];
                } else {
                    [self showCameraDeniedAlert];
                }
            });
        }];
    } else {
        [self showCameraDeniedAlert];
    }
}

- (void)showCameraDeniedAlert {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Camera unavailable"
                                                                     message:@"Allow camera access in Settings to take photos and videos."
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *settingsAction = [UIAlertAction actionWithTitle:@"Settings" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
            if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
                [[UIApplication sharedApplication] openURL:url];
            }
        }];
    [alert addAction:settingsAction];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setupSession {
    if (self.sessionConfigured) {
        return;
    }

    self.session = [[AVCaptureSession alloc] init];

    AVCaptureDevice *device = [self deviceForPosition:AVCaptureDevicePositionBack];
    if (!device) {
        device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    }
    self.isFrontCamera = (device.position == AVCaptureDevicePositionFront);

    NSError *error = nil;
    AVCaptureDeviceInput *input = [[AVCaptureDeviceInput alloc] initWithDevice:device error:&error];
    if (!input || error) {
        [self showAlertWithTitle:@"Camera error" message:error.localizedDescription ?: @"No camera input."];
        return;
    }
    self.videoInput = input;
    if ([self.session canAddInput:input]) {
        [self.session addInput:input];
    } else {
        [self showAlertWithTitle:@"Camera error" message:@"Cannot add camera input."];
        return;
    }

    for (NSString *preset in @[[self desiredSessionPreset], AVCaptureSessionPresetHigh,
                               AVCaptureSessionPreset1920x1080, AVCaptureSessionPreset1280x720]) {
        if ([self.session canSetSessionPreset:preset]) {
            self.session.sessionPreset = preset;
            break;
        }
    }

    self.videoDataOutput = [[AVCaptureVideoDataOutput alloc] init];
    self.videoDataOutput.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA) };
    self.videoDataOutput.alwaysDiscardsLateVideoFrames = YES;
    [self.videoDataOutput setSampleBufferDelegate:self queue:self.captureQueue];
    if ([self.session canAddOutput:self.videoDataOutput]) {
        [self.session addOutput:self.videoDataOutput];
    }

    self.stillOutput = [[AVCaptureStillImageOutput alloc] init];
    self.stillOutput.outputSettings = @{ AVVideoCodecKey: AVVideoCodecJPEG };
    if ([self.session canAddOutput:self.stillOutput]) {
        [self.session addOutput:self.stillOutput];
    }

    [self configurePortraitOrientationOnConnection:self.videoDataOutput.connections.firstObject];
    [self configurePortraitOrientationOnConnection:self.stillOutput.connections.firstObject];

    [self applyFrameRateToCurrentDevice];
    self.qualitySettingsDirty = NO;
    self.sessionConfigured = YES;

    dispatch_async(self.captureQueue, ^{
        [self.session startRunning];
    });
}

- (void)configurePortraitOrientationOnConnection:(AVCaptureConnection *)connection {
    if (connection && [connection isVideoOrientationSupported]) {
        connection.videoOrientation = AVCaptureVideoOrientationPortrait;
    }
}

#pragma mark - Top controls

- (void)flashButtonTapped {
    self.flashIndex = (self.flashIndex + 1) % 3;
    NSArray *titles = @[@"⚡ Off", @"⚡ On", @"⚡ Auto"];
    [self.flashButton setTitle:titles[self.flashIndex] forState:UIControlStateNormal];
    if (self.captureMode == CameraCaptureModeVideo) {
        [self applyTorchState];
    }
}

- (void)gridButtonTapped {
    self.gridOn = !self.gridOn;
    self.gridView.hidden = !self.gridOn;
    self.gridToggleButton.selected = self.gridOn;
    self.gridToggleButton.accessibilityLabel = @"Grid";
    [self.gridToggleButton setTitle:(self.gridOn ? @"ON" : @"OFF") forState:UIControlStateNormal];
    [self styleIOS6Button:self.gridToggleButton selected:self.gridOn cornerRadius:14];
}

- (void)timerButtonTapped:(UIButton *)sender {
    self.timerIndex = sender.tag;
    [self updateSegmentButtons:self.timerButtons selectedIndex:self.timerIndex];
}

- (void)aspectTopButtonTapped {
    BOOL isVideo = (self.captureMode == CameraCaptureModeVideo && !self.editingPhoto);
    NSArray *labels = isVideo ? [self videoAspectLabels] : [self photoAspectLabels];
    NSInteger currentIndex = isVideo ? self.videoAspectIndex : self.photoAspectIndex;
    NSInteger nextIndex = (currentIndex + 1) % (NSInteger)labels.count;
    if (isVideo) {
        self.videoAspectIndex = nextIndex;
    } else {
        self.photoAspectIndex = nextIndex;
    }
    [self saveQualityDefaults];
    [self rebuildAspectOptions];
}

- (NSInteger)selectedTimerSeconds {
    NSArray *values = @[@0, @3, @10];
    return [values[self.timerIndex] integerValue];
}

#pragma mark - Filters UI

- (void)filterButtonTapped:(UIButton *)sender {
    self.selectedFilterIndex = sender.tag;
    [self updateFilterButtonStates];
    if (self.editingPhoto) {
        [self refreshEditedImage];
    }
}

- (void)intensityChanged:(UISlider *)sender {
    self.filterIntensity = sender.value;
    self.intensityValueLabel.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(sender.value * 100)];
    if (self.editingPhoto) {
        [self refreshEditedImage];
    }
}

#pragma mark - Gestures: tap-focus, pinch-zoom

- (CGPoint)normalizedPointForTap:(CGPoint)point {
    UIImage *image = self.previewImageView.image;
    CGSize boundsSize = self.previewImageView.bounds.size;
    if (!image || CGSizeEqualToSize(image.size, CGSizeZero) || CGSizeEqualToSize(boundsSize, CGSizeZero)) {
        return CGPointMake(-1, -1);
    }
    CGFloat scale = MAX(boundsSize.width / image.size.width, boundsSize.height / image.size.height);
    CGFloat displayedWidth = image.size.width * scale;
    CGFloat displayedHeight = image.size.height * scale;
    CGFloat originX = (boundsSize.width - displayedWidth) / 2.0;
    CGFloat originY = (boundsSize.height - displayedHeight) / 2.0;
    if (point.x < originX || point.y < originY ||
        point.x > originX + displayedWidth || point.y > originY + displayedHeight) {
        return CGPointMake(-1, -1);
    }
    CGFloat normalizedX = (point.x - originX) / displayedWidth;
    CGFloat normalizedY = (point.y - originY) / displayedHeight;

    // Тап сделан в уже кропнутом превью, а pointOfInterest живёт в координатах
    // полного сенсора: пересчитываем обратно через долю видимой области.
    CGFloat targetAspect = [self currentAspectRatio];
    CGFloat sourceAspect = self.lastSourceAspectRatio;
    if (targetAspect > 0 && sourceAspect > 0) {
        if (sourceAspect > targetAspect) {
            CGFloat visibleFraction = targetAspect / sourceAspect;
            normalizedX = (1.0 - visibleFraction) / 2.0 + normalizedX * visibleFraction;
        } else if (sourceAspect < targetAspect) {
            CGFloat visibleFraction = sourceAspect / targetAspect;
            normalizedY = (1.0 - visibleFraction) / 2.0 + normalizedY * visibleFraction;
        }
    }
    if (self.isFrontCamera) {
        normalizedX = 1.0 - normalizedX;
    }
    return CGPointMake(normalizedX, normalizedY);
}

- (void)previewTapped:(UITapGestureRecognizer *)gesture {
    if (self.editingPhoto || !self.session || self.wantRecording) {
        return;
    }
    CGPoint point = [gesture locationInView:self.previewImageView];
    CGPoint normalized = [self normalizedPointForTap:point];
    if (normalized.x < 0) {
        return;
    }
    [self focusAtNormalizedPoint:normalized];
    [self showFocusIndicatorAtPoint:point];
}

- (void)focusAtNormalizedPoint:(CGPoint)point {
    AVCaptureDevice *device = [self currentVideoDevice];
    if (!device) {
        return;
    }
    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        if ([device isFocusPointOfInterestSupported]) {
            device.focusPointOfInterest = point;
            device.focusMode = AVCaptureFocusModeAutoFocus;
        }
        if ([device isExposurePointOfInterestSupported]) {
            device.exposurePointOfInterest = point;
            device.exposureMode = AVCaptureExposureModeAutoExpose;
        }
        [device unlockForConfiguration];
    }
}

- (void)showFocusIndicatorAtPoint:(CGPoint)point {
    UIView *indicator = [[UIView alloc] initWithFrame:CGRectMake(point.x - 35, point.y - 35, 70, 70)];
    indicator.layer.borderColor = [UIColor yellowColor].CGColor;
    indicator.layer.borderWidth = 2.0;
    indicator.backgroundColor = [UIColor clearColor];
    indicator.alpha = 1.0;
    [self.previewImageView addSubview:indicator];
    [UIView animateWithDuration:0.8 animations:^{
        indicator.alpha = 0.0;
    } completion:^(BOOL finished) {
        [indicator removeFromSuperview];
    }];
}

- (void)previewPinched:(UIPinchGestureRecognizer *)gesture {
    if (self.editingPhoto || !self.session) {
        return;
    }
    if (gesture.state == UIGestureRecognizerStateChanged ||
        gesture.state == UIGestureRecognizerStateEnded) {
        CGFloat factor = self.currentZoomFactor * gesture.scale;
        gesture.scale = 1.0;
        [self applyZoomFactor:factor];
    }
}

- (void)applyZoomFactor:(CGFloat)factor {
    AVCaptureDevice *device = [self currentVideoDevice];
    if (!device) {
        return;
    }
    CGFloat maxZoom = 8.0;
    if ([device respondsToSelector:@selector(videoMaxZoomFactor)]) {
        maxZoom = device.videoMaxZoomFactor;
    }
    CGFloat clamped = MAX(1.0, MIN(factor, maxZoom));
    self.currentZoomFactor = clamped;

    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        if (SystemVersionIsAtLeast(@"10.0") && [device respondsToSelector:@selector(rampToVideoZoomFactor:withRate:)]) {
            [device rampToVideoZoomFactor:clamped withRate:3.0];
        } else {
            device.videoZoomFactor = clamped;
        }
        [device unlockForConfiguration];
    }
}

#pragma mark - Camera controls

- (void)updateModeButtonStates {
    BOOL photoSelected = (self.captureMode == CameraCaptureModePhoto);
    self.photoModeButton.selected = photoSelected;
    self.videoModeButton.selected = !photoSelected;
    [self styleIOS6Button:self.photoModeButton selected:photoSelected cornerRadius:6];
    [self styleIOS6Button:self.videoModeButton selected:!photoSelected cornerRadius:6];
}

- (void)updateShutterButtonStyle {
    self.shutterButton.accessibilityLabel = self.wantRecording ? @"Stop recording"
        : (self.captureMode == CameraCaptureModeVideo ? @"Start recording" : @"Take photo");
    if (self.wantRecording) {
        [self.shutterButton setBackgroundImage:nil forState:UIControlStateNormal];
        self.shutterButton.backgroundColor = [UIColor colorWithRed:0.75 green:0.12 blue:0.12 alpha:1.0];
        [self.shutterButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        self.shutterButton.backgroundColor = [UIColor whiteColor];
        [self styleIOS6PillButton:self.shutterButton selected:NO];
        [self.shutterButton setTitleColor:[UIColor colorWithWhite:0.15 alpha:1.0] forState:UIControlStateNormal];
    }
}

- (void)photoModeButtonTapped {
    [self setCaptureMode:CameraCaptureModePhoto];
}

- (void)videoModeButtonTapped {
    [self setCaptureMode:CameraCaptureModeVideo];
}

- (void)setCaptureMode:(CameraCaptureMode)mode {
    self.countdownActive = NO;
    self.countdownLabel.hidden = YES;
    if (self.wantRecording) {
        [self stopRecording];
    }
    self.captureMode = mode;
    [self applyTorchState];
    [self.shutterButton setTitle:@"●" forState:UIControlStateNormal];
    [self updateShutterButtonStyle];
    [self updateModeButtonStates];
    [self rebuildAspectOptions];
    self.qualitySettingsDirty = YES;
    [self applyCaptureQualitySettings];
}

- (void)switchCameraButtonTapped {
    if (!self.session) {
        return;
    }
    self.countdownActive = NO;
    self.countdownLabel.hidden = YES;
    if (self.wantRecording) {
        [self stopRecording];
    }
    AVCaptureDevicePosition newPosition = self.isFrontCamera ? AVCaptureDevicePositionBack
                                                             : AVCaptureDevicePositionFront;
    AVCaptureDevice *device = [self deviceForPosition:newPosition];
    if (!device) {
        [self showAlertWithTitle:@"Camera" message:@"This position is not available."];
        return;
    }
    NSError *error = nil;
    AVCaptureDeviceInput *newInput = [[AVCaptureDeviceInput alloc] initWithDevice:device error:&error];
    if (!newInput || error) {
        [self showAlertWithTitle:@"Camera error" message:error.localizedDescription ?: @"Cannot switch camera."];
        return;
    }

    AVCaptureDeviceInput *oldInput = self.videoInput;
    BOOL switched = NO;
    [self.session beginConfiguration];
    [self.session removeInput:oldInput];
    if ([self.session canAddInput:newInput]) {
        [self.session addInput:newInput];
        self.videoInput = newInput;
        self.isFrontCamera = (newPosition == AVCaptureDevicePositionFront);
        self.currentZoomFactor = 1.0;
        switched = YES;
    } else if (oldInput && [self.session canAddInput:oldInput]) {
        [self.session addInput:oldInput];
    }
    [self.session commitConfiguration];
    if (switched) {
        [self applyFrameRateToCurrentDevice];
        self.qualitySettingsDirty = NO;
    }
    [self applyTorchState];
    self.previewImageView.image = nil;
}

- (void)applyTorchState {
    AVCaptureDevice *device = [self currentVideoDevice];
    if (!device || !device.hasTorch) {
        return;
    }
    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        AVCaptureTorchMode torchMode = (self.flashIndex == 1 && self.captureMode == CameraCaptureModeVideo)
                                       ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
        device.torchMode = torchMode;
        [device unlockForConfiguration];
    }
}

- (void)shutterButtonTapped {
    if (self.editingPhoto || !self.session) {
        return;
    }
    if (self.captureMode == CameraCaptureModeVideo) {
        if (self.wantRecording) {
            [self stopRecording];
        } else {
            [self startRecording];
        }
        return;
    }

    if (self.countdownActive) {
        return;
    }
    NSInteger seconds = [self selectedTimerSeconds];
    if (seconds > 0) {
        self.countdownActive = YES;
        [self countdownFromSeconds:seconds];
    } else {
        [self capturePhotoNow];
    }
}

- (void)countdownFromSeconds:(NSInteger)seconds {
    if (!self.countdownActive) {
        self.countdownLabel.hidden = YES;
        return;
    }
    if (seconds <= 0) {
        self.countdownActive = NO;
        self.countdownLabel.hidden = YES;
        [self capturePhotoNow];
        return;
    }
    self.countdownLabel.hidden = NO;
    self.countdownLabel.text = [NSString stringWithFormat:@"%ld", (long)seconds];
    __weak __typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [weakSelf countdownFromSeconds:seconds - 1];
    });
}

- (void)updateGalleryThumbnailWithImage:(UIImage *)image {
    if (!image || CGSizeEqualToSize(image.size, CGSizeZero)) {
        return;
    }
    CGSize thumbnailSize = CGSizeMake(120, 120);
    CGFloat shortestSide = MIN(image.size.width, image.size.height);
    CGFloat scaleFactor = thumbnailSize.width / shortestSide;
    CGSize drawnSize = CGSizeMake(image.size.width * scaleFactor, image.size.height * scaleFactor);
    CGRect drawRect = CGRectMake((thumbnailSize.width - drawnSize.width) / 2.0,
                                 (thumbnailSize.height - drawnSize.height) / 2.0,
                                 drawnSize.width, drawnSize.height);

    UIGraphicsBeginImageContextWithOptions(thumbnailSize, NO, image.scale);
    [image drawInRect:drawRect];
    UIImage *thumbnail = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    if (thumbnail) {
        [self.galleryButton setBackgroundImage:thumbnail forState:UIControlStateNormal];
        [self.galleryButton setTitle:@"" forState:UIControlStateNormal];
        self.galleryButton.accessibilityLabel = @"Last capture. Tap to view result";
    }
}

#pragma mark - Export quality (photo resolution)

- (UIImage *)imageForExport:(UIImage *)image {
    if (!image) {
        return image;
    }
    CGFloat maxDimension = 0;
    if (self.photoQualityIndex == 1) {
        maxDimension = 2048;
    } else if (self.photoQualityIndex == 2) {
        maxDimension = 1024;
    }
    if (maxDimension <= 0) {
        return image;
    }

    CGFloat longestSidePixels = MAX(image.size.width, image.size.height) * image.scale;
    if (longestSidePixels <= maxDimension) {
        return image;
    }
    CGFloat scaleFactor = maxDimension / longestSidePixels;
    CGSize newSize = CGSizeMake(floor(image.size.width * scaleFactor),
                                floor(image.size.height * scaleFactor));
    if (newSize.width < 1 || newSize.height < 1) {
        return image;
    }

    UIGraphicsBeginImageContextWithOptions(newSize, NO, image.scale);
    [image drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *resized = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return resized ? resized : image;
}

#pragma mark - Photo capture

- (void)capturePhotoNow {
    if (!self.session || self.capturingPhoto || self.editingPhoto || self.captureMode != CameraCaptureModePhoto) {
        return;
    }
    if (!self.session.isRunning) {
        [self showStatus:@"Camera is starting..."];
        return;
    }
    AVCaptureConnection *connection = self.stillOutput.connections.firstObject;
    if (!connection) {
        [self showAlertWithTitle:@"Camera" message:@"No still image connection."];
        return;
    }

    AVCaptureDevice *device = [self currentVideoDevice];
    if (device && device.hasFlash) {
        AVCaptureFlashMode flashMode = AVCaptureFlashModeOff;
        if (self.flashIndex == 1) {
            flashMode = AVCaptureFlashModeOn;
        } else if (self.flashIndex == 2) {
            flashMode = AVCaptureFlashModeAuto;
        }
        self.stillOutput.flashMode = flashMode;
    }

    self.capturingPhoto = YES;
    __weak __typeof(self) weakSelf = self;
    [self.stillOutput captureStillImageAsynchronouslyFromConnection:connection
        completionHandler:^(CMSampleBufferRef sampleBuffer, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __typeof(self) strongSelf = weakSelf;
                if (!strongSelf) {
                    return;
                }
                strongSelf.capturingPhoto = NO;
                if (error || !sampleBuffer) {
                    [strongSelf showAlertWithTitle:@"Capture failed"
                                           message:error.localizedDescription ?: @"Empty photo buffer."];
                    return;
                }
                NSData *jpegData = [AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:sampleBuffer];
                UIImage *captured = [UIImage imageWithData:jpegData];
                if (!captured) {
                    [strongSelf showAlertWithTitle:@"Capture failed" message:@"Cannot decode photo."];
                    return;
                }
                UIImage *filtered = [FilterEngine applyPreset:[strongSelf selectedPreset]
                                                    toUIImage:captured
                                                    intensity:strongSelf.filterIntensity
                                                  aspectRatio:[strongSelf currentAspectRatio]];
                UIImage *exported = [strongSelf imageForExport:filtered];
                strongSelf.lastCapturedImage = exported;
                strongSelf.lastCaptureWasVideo = NO;
                strongSelf.lastCaptureFilterName = [strongSelf selectedPreset].name;
                [strongSelf updateGalleryThumbnailWithImage:exported];
                UIImageWriteToSavedPhotosAlbum(exported, strongSelf,
                                               @selector(image:didFinishSavingWithError:contextInfo:), nil);
            });
        }];
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    if (error) {
        [self showAlertWithTitle:@"Save failed" message:error.localizedDescription];
    } else {
        [self showStatus:@"Saved to Photos"];
    }
}

#pragma mark - Video recording (filtered, via AVAssetWriter)

- (void)startRecording {
    if (!self.session || self.wantRecording) {
        return;
    }
    if (!self.session.isRunning) {
        [self showStatus:@"Camera is starting..."];
        return;
    }
    [self applyCaptureQualitySettings];
    self.wantRecording = YES;
    self.activeRecordingAspectRatio = [self currentAspectRatio];
    self.settingsPanel.hidden = YES;
    [self.settingsButton setTitle:@"Settings" forState:UIControlStateNormal];
    self.settingsButton.enabled = NO;
    self.aspectButton.enabled = NO;
    self.photoModeButton.enabled = NO;
    self.videoModeButton.enabled = NO;
    self.switchCameraButton.enabled = NO;
    [self.shutterButton setTitle:@"■" forState:UIControlStateNormal];
    [self updateShutterButtonStyle];
    [self applyTorchState];
    [self showStatus:@"Recording..."];
}

- (void)stopRecording {
    if (!self.wantRecording) {
        return;
    }
    self.wantRecording = NO;
    self.settingsButton.enabled = YES;
    self.aspectButton.enabled = YES;
    self.photoModeButton.enabled = YES;
    self.videoModeButton.enabled = YES;
    self.switchCameraButton.enabled = YES;
    [self.shutterButton setTitle:@"●" forState:UIControlStateNormal];
    [self updateShutterButtonStyle];
    [self applyTorchState];

    // Финализация писателя — только на capture queue, иначе гонка с кадрами:
    // AVAssetWriterInput нельзя трогать из двух очередей одновременно.
    __weak __typeof(self) weakSelf = self;
    dispatch_async(self.captureQueue, ^{
        __typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }

        AVAssetWriter *writer = strongSelf.assetWriter;
        NSURL *fileURL = strongSelf.recordingFileURL;
        AVAssetWriterInput *writerInput = strongSelf.writerInput;
        strongSelf.assetWriter = nil;
        strongSelf.writerInput = nil;
        strongSelf.pixelBufferAdaptor = nil;
        strongSelf.recordingFileURL = nil;
        strongSelf.recordingSessionStarted = NO;

        if (!writer) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf showStatus:@"Recording stopped"];
            });
            return;
        }
        if (writer.status != AVAssetWriterStatusWriting) {
            [writer cancelWriting];
            [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf showStatus:@"Recording stopped"];
            });
            return;
        }
        if (writerInput) {
            [writerInput markAsFinished];
        }

        [writer finishWritingWithCompletionHandler:^{
            if (writer.status == AVAssetWriterStatusCompleted && fileURL) {
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    NSURL *permanentURL = [strongSelf permanentCopyOfRecordingAtURL:fileURL];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        strongSelf.lastCapturedVideoURL = permanentURL ?: fileURL;
                        strongSelf.lastCaptureWasVideo = YES;
                        strongSelf.lastCaptureFilterName = [strongSelf selectedPreset].name;
                        [strongSelf updateGalleryThumbnailWithVideoAtURL:strongSelf.lastCapturedVideoURL];
                        [strongSelf showStatus:@"Saving video..."];
                        [strongSelf saveVideoAtURL:fileURL];
                    });
                });
            } else {
                [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [strongSelf showAlertWithTitle:@"Video failed"
                                           message:writer.error.localizedDescription ?: @"Cannot finish video."];
                });
            }
        }];
    });
}

- (NSURL *)permanentCopyOfRecordingAtURL:(NSURL *)fileURL {
    if (!fileURL) {
        return nil;
    }
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *documentsPath = paths.firstObject;
    if (!documentsPath) {
        return nil;
    }
    NSURL *destinationURL = [[NSURL fileURLWithPath:documentsPath] URLByAppendingPathComponent:@"last-recording.mov"];
    [[NSFileManager defaultManager] removeItemAtURL:destinationURL error:nil];
    NSError *error = nil;
    [[NSFileManager defaultManager] copyItemAtURL:fileURL toURL:destinationURL error:&error];
    return error ? nil : destinationURL;
}

- (BOOL)createWriterForPixelWidth:(CGFloat)width pixelHeight:(CGFloat)height {
    NSString *fileName = [NSString stringWithFormat:@"recording-%@.mov",
                          [[NSUUID UUID] UUIDString]];
    NSURL *fileURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:fileName];
    [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];

    NSError *error = nil;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:fileURL
                                                      fileType:AVFileTypeQuickTimeMovie
                                                         error:&error];
    if (!writer || error) {
        return NO;
    }

    NSInteger bitrate = 12000000;
    if (self.videoQualityIndex == 0) {
        bitrate = 5000000;
    } else if (self.videoQualityIndex == 2) {
        bitrate = 35000000;
    }
    NSInteger fps = [self selectedFrameRate];
    NSDictionary *compressionProperties = @{
        AVVideoAverageBitRateKey: @(bitrate),
        AVVideoExpectedSourceFrameRateKey: @(fps),
        AVVideoMaxKeyFrameIntervalKey: @(fps)
    };
    NSDictionary *settings = @{
        AVVideoCodecKey: AVVideoCodecH264,
        AVVideoWidthKey: @(width),
        AVVideoHeightKey: @(height),
        AVVideoCompressionPropertiesKey: compressionProperties
    };
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
                                                                   outputSettings:settings];
    input.expectsMediaDataInRealTime = YES;

    NSDictionary *bufferAttributes = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (id)kCVPixelBufferWidthKey: @(width),
        (id)kCVPixelBufferHeightKey: @(height)
    };
    AVAssetWriterInputPixelBufferAdaptor *adaptor =
        [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                                                          sourcePixelBufferAttributes:bufferAttributes];

    if (![writer canAddInput:input]) {
        return NO;
    }
    [writer addInput:input];
    if (![writer startWriting]) {
        [writer cancelWriting];
        return NO;
    }

    self.assetWriter = writer;
    self.writerInput = input;
    self.pixelBufferAdaptor = adaptor;
    self.recordingFileURL = fileURL;
    self.recordingSessionStarted = NO;
    return YES;
}

- (void)saveVideoAtURL:(NSURL *)fileURL {
    [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status != PHAuthorizationStatusAuthorized) {
                [self showAlertWithTitle:@"Photos access"
                                 message:@"Allow Photos access to save videos."];
                return;
            }
            [[PHPhotoLibrary sharedLibrary] performChanges:^{
                [PHAssetChangeRequest createAssetFromVideoAtFileURL:fileURL];
            } completionHandler:^(BOOL success, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (success) {
                        // Темп можно удалить, если просмотр результата смотрит в копию в Documents.
                        if (![self.lastCapturedVideoURL isEqual:fileURL]) {
                            [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
                        }
                        [self showStatus:@"Video saved to Photos"];
                    } else {
                        [self showAlertWithTitle:@"Save failed"
                                         message:error.localizedDescription ?: @"Cannot save video."];
                    }
                });
            }];
        });
    }];
}

#pragma mark - Sample buffer delegate: filtered preview + filtered video frames

- (void)captureOutput:(AVCaptureOutput *)captureOutput
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
       fromConnection:(AVCaptureConnection *)connection {
    if (captureOutput != self.videoDataOutput || self.editingPhoto) {
        return;
    }

    if (self.wantRecording) {
        [self appendFilteredFrameForRecording:sampleBuffer];
        return;
    }

    if (self.photoViewerView && !self.photoViewerView.hidden) {
        return;
    }

    // Превью: адаптивный пропуск кадров. Старт с каждого второго кадра;
    // если обработка на этом железе медленная — пропускаем чаще (до 1 из 6).
    self.previewFrameCounter += 1;
    NSInteger divisor = MAX(1, self.previewSkipDivisor);
    if (self.previewFrameCounter % divisor != 0) {
        return;
    }
    CVPixelBufferRef sourcePixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (sourcePixelBuffer && CVPixelBufferGetHeight(sourcePixelBuffer) > 0) {
        self.lastSourceAspectRatio = (CGFloat)CVPixelBufferGetWidth(sourcePixelBuffer) /
                                     (CGFloat)CVPixelBufferGetHeight(sourcePixelBuffer);
    }
    CFTimeInterval processingStart = CACurrentMediaTime();
    CIImage *filtered = [FilterEngine applyPreset:[self selectedPreset]
                               toSampleBuffer:sampleBuffer
                                    intensity:self.filterIntensity
                                   mirrored:self.isFrontCamera
                                  aspectRatio:[self currentAspectRatio]];
    UIImage *previewImage = [FilterEngine renderedUIImageFromCIImage:filtered
                                                         orientation:UIImageOrientationUp
                                                               scale:1.0];
    if (!previewImage) {
        return;
    }
    CFTimeInterval processingElapsed = CACurrentMediaTime() - processingStart;
    if (processingElapsed > 0.05 && self.previewSkipDivisor < 6) {
        self.previewSkipDivisor += 1;
    } else if (processingElapsed < 0.016 && self.previewSkipDivisor > 2) {
        self.previewSkipDivisor -= 1;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.wantRecording && !self.editingPhoto &&
            (!self.photoViewerView || self.photoViewerView.hidden)) {
            self.previewImageView.image = previewImage;
        }
    });
}

- (void)appendFilteredFrameForRecording:(CMSampleBufferRef)sampleBuffer {
    CVPixelBufferRef sourcePixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!sourcePixelBuffer) {
        return;
    }
    if (self.assetWriter && ![self.pixelBufferAdaptor isReadyForMoreMediaData]) {
        return;
    }

    CIImage *filtered = [FilterEngine applyPreset:[self selectedPreset]
                               toSampleBuffer:sampleBuffer
                                    intensity:self.filterIntensity
                                   mirrored:self.isFrontCamera
                                  aspectRatio:self.activeRecordingAspectRatio];
    if (!filtered) {
        return;
    }

    if (!self.assetWriter) {
        CGFloat width = CGRectGetWidth(filtered.extent);
        CGFloat height = CGRectGetHeight(filtered.extent);
        if (![self createWriterForPixelWidth:width pixelHeight:height]) {
            self.wantRecording = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.settingsButton.enabled = YES;
                self.aspectButton.enabled = YES;
                self.photoModeButton.enabled = YES;
                self.videoModeButton.enabled = YES;
                self.switchCameraButton.enabled = YES;
                [self.shutterButton setTitle:@"●" forState:UIControlStateNormal];
                [self updateShutterButtonStyle];
                [self showAlertWithTitle:@"Video failed" message:@"Cannot start video writer."];
            });
            return;
        }
    }

    CMTime timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer);
    if (!self.recordingSessionStarted) {
        [self.assetWriter startSessionAtSourceTime:timestamp];
        self.recordingSessionStarted = YES;
    }
    if (self.assetWriter.status != AVAssetWriterStatusWriting) {
        return;
    }

    CVPixelBufferRef outputPixelBuffer = NULL;
    CVPixelBufferPoolRef pool = self.pixelBufferAdaptor.pixelBufferPool;
    if (!pool || CVPixelBufferPoolCreatePixelBuffer(pool, &outputPixelBuffer) != kCVReturnSuccess) {
        return;
    }
    [FilterEngine renderCIImage:filtered toPixelBuffer:outputPixelBuffer];
    if ([self.pixelBufferAdaptor isReadyForMoreMediaData]) {
        [self.pixelBufferAdaptor appendPixelBuffer:outputPixelBuffer withPresentationTime:timestamp];
    }
    CVPixelBufferRelease(outputPixelBuffer);
}

#pragma mark - Result viewer (last capture)

- (void)showPhotoViewer {
    if (!self.lastCapturedImage) {
        return;
    }
    if (!self.photoViewerView) {
        CGFloat width = CGRectGetWidth(self.view.bounds);
        CGFloat height = CGRectGetHeight(self.view.bounds);

        self.photoViewerView = [[UIView alloc] initWithFrame:self.view.bounds];
        self.photoViewerView.backgroundColor = [UIColor blackColor];

        self.photoViewerImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
        self.photoViewerImageView.contentMode = UIViewContentModeScaleAspectFit;
        self.photoViewerImageView.backgroundColor = [UIColor blackColor];
        [self.photoViewerView addSubview:self.photoViewerImageView];

        self.photoViewerInfoLabel = [self makeLabelWithText:@"" fontSize:14];
        self.photoViewerInfoLabel.frame = CGRectMake(20, height - 52, width - 40, 30);
        self.photoViewerInfoLabel.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.65];
        self.photoViewerInfoLabel.layer.cornerRadius = 4;
        self.photoViewerInfoLabel.clipsToBounds = YES;
        [self.photoViewerView addSubview:self.photoViewerInfoLabel];

        UIButton *doneButton = [self controlButtonWithTitle:@"Done" action:@selector(closePhotoViewer)];
        doneButton.frame = CGRectMake(10, 24, 76, 36);
        [self.photoViewerView addSubview:doneButton];

        UIButton *editButton = [self controlButtonWithTitle:@"Edit" action:@selector(editFromPhotoViewer)];
        editButton.frame = CGRectMake(width - 86, 24, 76, 36);
        [self.photoViewerView addSubview:editButton];

        [self.view addSubview:self.photoViewerView];
    }

    self.photoViewerImageView.image = self.lastCapturedImage;
    NSInteger pixelWidth = (NSInteger)lroundf(self.lastCapturedImage.size.width * self.lastCapturedImage.scale);
    NSInteger pixelHeight = (NSInteger)lroundf(self.lastCapturedImage.size.height * self.lastCapturedImage.scale);
    self.photoViewerInfoLabel.text = [NSString stringWithFormat:@"%@ • %ld×%ld",
                                      self.lastCaptureFilterName ?: @"", (long)pixelWidth, (long)pixelHeight];
    self.photoViewerView.hidden = NO;
    [self.view bringSubviewToFront:self.photoViewerView];
}

- (void)closePhotoViewer {
    self.photoViewerView.hidden = YES;
}

- (void)editFromPhotoViewer {
    [self closePhotoViewer];
    [self openPhotoLibraryPicker];
}

- (void)showVideoPlayer {
    if (!self.lastCapturedVideoURL) {
        return;
    }
    AVPlayer *player = [AVPlayer playerWithURL:self.lastCapturedVideoURL];
    AVPlayerViewController *playerViewController = [[AVPlayerViewController alloc] init];
    playerViewController.player = player;
    [self presentViewController:playerViewController animated:YES completion:^{
        [player play];
    }];
}

- (void)updateGalleryThumbnailWithVideoAtURL:(NSURL *)fileURL {
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        AVAsset *asset = [AVURLAsset URLAssetWithURL:fileURL options:nil];
        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        generator.appliesPreferredTrackTransform = YES;
        NSError *error = nil;
        CGImageRef cgImage = [generator copyCGImageAtTime:CMTimeMake(1, 2) actualTime:NULL error:&error];
        if (!cgImage) {
            return;
        }
        UIImage *frameImage = [UIImage imageWithCGImage:cgImage];
        CGImageRelease(cgImage);
        dispatch_async(dispatch_get_main_queue(), ^{
            __typeof(self) strongSelf = weakSelf;
            if (strongSelf && frameImage) {
                [strongSelf updateGalleryThumbnailWithImage:frameImage];
            }
        });
    });
}

- (void)openPhotoLibraryPicker {
    if (self.wantRecording) {
        [self showAlertWithTitle:@"Recording" message:@"Stop recording first."];
        return;
    }
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        [self showAlertWithTitle:@"Gallery" message:@"Photo library is not available."];
        return;
    }
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.mediaTypes = @[(NSString *)kUTTypeImage];
    picker.allowsEditing = NO;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

#pragma mark - Gallery: pick photo and edit with filters

- (void)galleryButtonTapped {
    if (self.wantRecording) {
        [self showAlertWithTitle:@"Recording" message:@"Stop recording first."];
        return;
    }
    // Миниатюра слева — последний результат съемки: смотрим, что получилось.
    if (self.lastCaptureWasVideo && self.lastCapturedVideoURL) {
        [self showVideoPlayer];
        return;
    }
    if (self.lastCapturedImage) {
        [self showPhotoViewer];
        return;
    }
    [self openPhotoLibraryPicker];
}

- (void)imagePickerController:(UIImagePickerController *)picker
didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *image = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        if (image) {
            [self enterEditingWithImage:image];
        }
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)enterEditingWithImage:(UIImage *)image {
    self.countdownActive = NO;
    self.countdownLabel.hidden = YES;
    self.editingPhoto = YES;
    self.editingOriginalImage = image;
    dispatch_async(self.captureQueue, ^{
        [self.session stopRunning];
    });

    self.cameraControlsView.hidden = YES;
    self.editControlsView.hidden = NO;
    self.flashButton.hidden = YES;
    self.settingsButton.hidden = YES;
    self.aspectButton.hidden = YES;
    self.settingsPanel.hidden = YES;
    self.gridView.hidden = YES;

    [self refreshEditedImage];
}

- (void)exitEditing {
    self.editingPhoto = NO;
    self.editingOriginalImage = nil;
    self.editingFilteredImage = nil;

    self.cameraControlsView.hidden = NO;
    self.editControlsView.hidden = YES;
    self.flashButton.hidden = NO;
    self.settingsButton.hidden = NO;
    self.aspectButton.hidden = NO;
    [self.settingsButton setTitle:@"Settings" forState:UIControlStateNormal];
    self.gridView.hidden = !self.gridOn;
    self.previewImageView.image = nil;

    if (self.session && self.sessionConfigured) {
        dispatch_async(self.captureQueue, ^{
            [self.session startRunning];
        });
    }
}

- (void)refreshEditedImage {
    if (!self.editingOriginalImage) {
        return;
    }
    self.editingFilteredImage = [FilterEngine applyPreset:[self selectedPreset]
                                                toUIImage:self.editingOriginalImage
                                                intensity:self.filterIntensity
                                              aspectRatio:[self currentAspectRatio]];
    self.previewImageView.image = self.editingFilteredImage;
}

- (void)saveEditButtonTapped {
    if (!self.editingFilteredImage) {
        return;
    }
    UIImage *exported = [self imageForExport:self.editingFilteredImage];
    self.lastCapturedImage = exported;
    self.lastCaptureWasVideo = NO;
    self.lastCaptureFilterName = [self selectedPreset].name;
    [self updateGalleryThumbnailWithImage:exported];
    UIImageWriteToSavedPhotosAlbum(exported, self,
                                   @selector(image:didFinishSavingWithError:contextInfo:), nil);
}

- (void)closeEditButtonTapped {
    [self exitEditing];
}

@end
