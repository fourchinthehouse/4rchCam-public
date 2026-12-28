#import "FilterEngine.h"
#import <QuartzCore/QuartzCore.h>

@implementation FilterPreset

- (instancetype)initWithName:(NSString *)name applyBlock:(FilterApplyBlock)applyBlock {
    return [self initWithName:name applyBlock:applyBlock polaroidFrame:NO];
}

- (instancetype)initWithName:(NSString *)name applyBlock:(FilterApplyBlock)applyBlock polaroidFrame:(BOOL)polaroidFrame {
    self = [super init];
    if (self) {
        _name = [name copy];
        _applyBlock = [applyBlock copy];
        _polaroidFrame = polaroidFrame;
    }
    return self;
}

@end

#pragma mark - Helpers (CIFilter wrappers, все имена существуют с iOS 5-7)

static CIImage *PhotoEffect(NSString *filterName, CIImage *input) {
    CIFilter *filter = [CIFilter filterWithName:filterName];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *ColorControls(CIImage *input, CGFloat saturation, CGFloat contrast, CGFloat brightness) {
    CIFilter *filter = [CIFilter filterWithName:@"CIColorControls"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(saturation) forKey:@"inputSaturation"];
    [filter setValue:@(contrast) forKey:@"inputContrast"];
    [filter setValue:@(brightness) forKey:@"inputBrightness"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *Sepia(CIImage *input, CGFloat intensity) {
    CIFilter *filter = [CIFilter filterWithName:@"CISepiaTone"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(intensity) forKey:@"inputIntensity"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *Vignette(CIImage *input, CGFloat intensity, CGFloat radius) {
    CIFilter *filter = [CIFilter filterWithName:@"CIVignette"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(intensity) forKey:@"inputIntensity"];
    [filter setValue:@(radius) forKey:@"inputRadius"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *Exposure(CIImage *input, CGFloat ev) {
    CIFilter *filter = [CIFilter filterWithName:@"CIExposureAdjust"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(ev) forKey:@"inputEV"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *Temperature(CIImage *input, CGFloat neutralX, CGFloat tintY) {
    CIFilter *filter = [CIFilter filterWithName:@"CITemperatureAndTint"];
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:[CIVector vectorWithX:neutralX Y:tintY] forKey:@"inputNeutral"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *BlendImages(CIImage *base, CIImage *target, CGFloat time) {
    CIFilter *filter = [CIFilter filterWithName:@"CIDissolveTransition"];
    if (!filter) {
        return target;
    }
    [filter setValue:base forKey:kCIInputImageKey];
    [filter setValue:target forKey:@"inputTargetImage"];
    [filter setValue:@(time) forKey:@"inputTime"];
    CIImage *output = filter.outputImage;
    return output ? [output imageByCroppingToRect:base.extent] : target;
}

static CIImage *ChromaticAberration(CIImage *input, CGFloat radius) {
    CIFilter *filter = [CIFilter filterWithName:@"CIChromaticAberration"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:[CIVector vectorWithX:CGRectGetMidX(input.extent) Y:CGRectGetMidY(input.extent)]
              forKey:@"inputACenter"];
    [filter setValue:@(radius) forKey:@"inputRadius"];
    CIImage *output = filter.outputImage;
    return output ? [output imageByCroppingToRect:input.extent] : input;
}

static NSString * const kFilterSwapsAxesKey = @"FilterEngineSwapsAxes";

/// Для фото из CGImage с повёрнутой ориентацией extent повёрнут на 90°:
/// направленные эффекты (сканлайны, сдвиг каналов, трекинг) должны идти поперёк.
static BOOL CurrentImageSwapsAxes(void) {
    NSNumber *value = [[NSThread currentThread].threadDictionary objectForKey:kFilterSwapsAxesKey];
    return [value boolValue];
}

static CIImage *ToneCurve(CIImage *input, NSArray *points) {
    CIFilter *filter = [CIFilter filterWithName:@"CIToneCurve"];
    if (!filter || points.count == 0) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    for (NSUInteger i = 0; i < points.count; i++) {
        [filter setValue:points[i] forKey:[NSString stringWithFormat:@"inputPoint%lu", (unsigned long)i]];
    }
    // Остальные точки фильтра (если есть) добиваем последней заданной,
    // иначе дефолтные identity-точки искажают хвост кривой.
    NSDictionary *attributes = filter.attributes;
    for (NSUInteger i = points.count; i < 8; i++) {
        NSString *key = [NSString stringWithFormat:@"inputPoint%lu", (unsigned long)i];
        if ([attributes.allKeys containsObject:key]) {
            [filter setValue:points.lastObject forKey:key];
        }
    }
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *HueAdjust(CIImage *input, CGFloat angleRadians) {
    CIFilter *filter = [CIFilter filterWithName:@"CIHueAdjust"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(angleRadians) forKey:@"inputAngle"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *BlurBlend(CIImage *input, CGFloat radius, CGFloat blendTime) {
    CIFilter *filter = [CIFilter filterWithName:@"CIGaussianBlur"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(radius) forKey:@"inputRadius"];
    CIImage *blurred = filter.outputImage;
    if (!blurred) {
        return input;
    }
    return BlendImages(input, [blurred imageByCroppingToRect:input.extent], blendTime);
}

/// Пленочное/ленточное зерно поверх картинки. amount: 0..1 (реально хватает 0.02-0.1).
/// colorGrain=NO — монохромный шум, YES — цветной (хроматический шум ленты/сенсора).
static CIImage *GrainInternal(CIImage *input, CGFloat amount, BOOL colorGrain) {
    CIFilter *generator = [CIFilter filterWithName:@"CIRandomGenerator"];
    if (!generator) {
        return input;
    }
    CIImage *noise = generator.outputImage;
    if (!noise) {
        return input;
    }
    CGFloat offset = (CGFloat)((NSInteger)(CACurrentMediaTime() * 12.0) % 251);
    noise = [noise imageByApplyingTransform:CGAffineTransformMakeTranslation(offset, offset * 1.7)];
    noise = [noise imageByCroppingToRect:input.extent];
    if (CGRectIsEmpty(noise.extent)) {
        return input;
    }
    CIFilter *matrix = [CIFilter filterWithName:@"CIColorMatrix"];
    [matrix setValue:noise forKey:kCIInputImageKey];
    if (!colorGrain) {
        [matrix setValue:[CIVector vectorWithX:0.333 Y:0.333 Z:0.333 W:0] forKey:@"inputRVector"];
        [matrix setValue:[CIVector vectorWithX:0.333 Y:0.333 Z:0.333 W:0] forKey:@"inputGVector"];
        [matrix setValue:[CIVector vectorWithX:0.333 Y:0.333 Z:0.333 W:0] forKey:@"inputBVector"];
    }
    [matrix setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:amount] forKey:@"inputAVector"];
    [matrix setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:0] forKey:@"inputBiasVector"];
    noise = matrix.outputImage;
    if (!noise) {
        return input;
    }
    CIFilter *composite = [CIFilter filterWithName:@"CISourceOverCompositing"];
    if (!composite) {
        return input;
    }
    [composite setValue:noise forKey:kCIInputImageKey];
    [composite setValue:input forKey:@"inputBackgroundImage"];
    CIImage *output = composite.outputImage;
    return output ? [output imageByCroppingToRect:input.extent] : input;
}

static CIImage *Grain(CIImage *input, CGFloat amount) {
    return GrainInternal(input, amount, NO);
}

static CIImage *GrainColor(CIImage *input, CGFloat amount) {
    return GrainInternal(input, amount, YES);
}

static CIImage *ColorMatrixApply(CIImage *input, CIVector *rVector, CIVector *gVector, CIVector *bVector,
                                 CIVector *aVector, CIVector *biasVector) {
    CIFilter *filter = [CIFilter filterWithName:@"CIColorMatrix"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    if (rVector) {
        [filter setValue:rVector forKey:@"inputRVector"];
    }
    if (gVector) {
        [filter setValue:gVector forKey:@"inputGVector"];
    }
    if (bVector) {
        [filter setValue:bVector forKey:@"inputBVector"];
    }
    if (aVector) {
        [filter setValue:aVector forKey:@"inputAVector"];
    }
    if (biasVector) {
        [filter setValue:biasVector forKey:@"inputBiasVector"];
    }
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

/// Поканальные усиления и сдвиг (bias): база для плёночных кастов — тёплые блики, холодные тени.
static CIImage *ColorMatrixGainBias(CIImage *input, CGFloat rGain, CGFloat gGain, CGFloat bGain,
                                    CGFloat rBias, CGFloat gBias, CGFloat bBias) {
    return ColorMatrixApply(input,
                            [CIVector vectorWithX:rGain Y:0 Z:0 W:0],
                            [CIVector vectorWithX:0 Y:gGain Z:0 W:0],
                            [CIVector vectorWithX:0 Y:0 Z:bGain W:0],
                            [CIVector vectorWithX:0 Y:0 Z:0 W:1],
                            [CIVector vectorWithX:rBias Y:gBias Z:bBias W:0]);
}

/// Плёночная компрессия диапазона: тени светлее (shadowAmount), блики мягче (highlightAmount).
static CIImage *HighlightShadowAdjust(CIImage *input, CGFloat shadowAmount, CGFloat highlightAmount) {
    CIFilter *filter = [CIFilter filterWithName:@"CIHighlightShadowAdjust"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(shadowAmount) forKey:@"inputShadowAmount"];
    [filter setValue:@(highlightAmount) forKey:@"inputHighlightAmount"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *UnsharpMask(CIImage *input, CGFloat radius, CGFloat intensity) {
    CIFilter *filter = [CIFilter filterWithName:@"CIUnsharpMask"];
    if (!filter) {
        return input;
    }
    [filter setValue:input forKey:kCIInputImageKey];
    [filter setValue:@(radius) forKey:@"inputRadius"];
    [filter setValue:@(intensity) forKey:@"inputIntensity"];
    CIImage *output = filter.outputImage;
    return output ? output : input;
}

static CIImage *AddImages(CIImage *base, CIImage *added) {
    CIFilter *filter = [CIFilter filterWithName:@"CIAdditionCompositor"];
    if (!filter) {
        return base;
    }
    [filter setValue:added forKey:kCIInputImageKey];
    [filter setValue:base forKey:@"inputBackgroundImage"];
    CIImage *output = filter.outputImage;
    return output ? [output imageByCroppingToRect:base.extent] : base;
}

/// Горизонтальный сдвиг цветовых каналов: R и B разъезжаются в стороны — «кровотечение» цвета VHS.
static CIImage *ChromaShift(CIImage *input, CGFloat pixels) {
    if (pixels == 0) {
        return input;
    }
    CIVector *zero = [CIVector vectorWithX:0 Y:0 Z:0 W:0];
    // Альфа обязана быть 1 у всех каналов: с alpha=0 premultiply в CoreImage зануляет цвет.
    CIVector *alphaOne = [CIVector vectorWithX:0 Y:0 Z:0 W:1];
    BOOL swaps = CurrentImageSwapsAxes();
    CGAffineTransform redTransform = swaps ? CGAffineTransformMakeTranslation(0, pixels)
                                           : CGAffineTransformMakeTranslation(pixels, 0);
    CGAffineTransform blueTransform = swaps ? CGAffineTransformMakeTranslation(0, -pixels)
                                            : CGAffineTransformMakeTranslation(-pixels, 0);
    CIImage *red = ColorMatrixApply(input,
                                    [CIVector vectorWithX:1 Y:0 Z:0 W:0], zero, zero, alphaOne, zero);
    red = [[red imageByApplyingTransform:redTransform]
           imageByCroppingToRect:input.extent];
    CIImage *green = ColorMatrixApply(input, zero,
                                      [CIVector vectorWithX:0 Y:1 Z:0 W:0], zero,
                                      alphaOne, zero);
    CIImage *blue = ColorMatrixApply(input, zero, zero,
                                     [CIVector vectorWithX:0 Y:0 Z:1 W:0], alphaOne, zero);
    blue = [[blue imageByApplyingTransform:blueTransform]
            imageByCroppingToRect:input.extent];

    CIImage *result = AddImages(green, red);
    result = AddImages(result, blue);
    return [result imageByCroppingToRect:input.extent] ?: input;
}

/// Сканлайны в отображаемой ориентации. Паттерн кэшируется, для больших кадров
/// рисуется в разрешении не больше 2048px по длинной стороне и масштабируется —
/// иначе 48MP-фोटो потребовало бы битмап на сотни мегабайт.
static CIImage *Scanlines(CIImage *input, CGFloat strength, NSInteger period) {
    if (strength <= 0 || period <= 0) {
        return input;
    }
    CGRect extent = input.extent;
    CGSize size = CGSizeMake(extent.size.width, extent.size.height);
    if (size.width <= 0 || size.height <= 0) {
        return input;
    }

    BOOL swaps = CurrentImageSwapsAxes();
    CGFloat longestSide = MAX(size.width, size.height);
    CGFloat maxPatternSide = 2048.0;
    CGFloat scaleDown = longestSide > maxPatternSide ? maxPatternSide / longestSide : 1.0;
    CGSize patternSize = CGSizeMake(MAX(1, floorf(size.width * scaleDown)),
                                    MAX(1, floorf(size.height * scaleDown)));
    NSInteger patternPeriod = MAX(1, (NSInteger)lroundf((CGFloat)period * scaleDown));

    static NSCache *scanlineCache = nil;
    static dispatch_once_t cacheOnceToken = 0;
    dispatch_once(&cacheOnceToken, ^{
        scanlineCache = [[NSCache alloc] init];
        scanlineCache.countLimit = 4;
    });
    NSString *cacheKey = [NSString stringWithFormat:@"scan-%.0fx%.0f-p%ld-s%.2f-v%d",
                          patternSize.width, patternSize.height, (long)patternPeriod, strength, swaps ? 1 : 0];
    CIImage *overlay = [scanlineCache objectForKey:cacheKey];
    if (!overlay) {
        UIGraphicsBeginImageContextWithOptions(patternSize, NO, 1.0);
        CGContextRef context = UIGraphicsGetCurrentContext();
        if (!context) {
            UIGraphicsEndImageContext();
            return input;
        }
        CGContextClearRect(context, CGRectMake(0, 0, patternSize.width, patternSize.height));
        [[[UIColor blackColor] colorWithAlphaComponent:strength] setFill];
        if (swaps) {
            for (NSInteger x = 0; x < (NSInteger)patternSize.width; x += patternPeriod) {
                CGContextFillRect(context, CGRectMake((CGFloat)x, 0, 1, patternSize.height));
            }
        } else {
            for (NSInteger y = 0; y < (NSInteger)patternSize.height; y += patternPeriod) {
                CGContextFillRect(context, CGRectMake(0, (CGFloat)y, patternSize.width, 1));
            }
        }
        UIImage *patternImage = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (!patternImage || !patternImage.CGImage) {
            return input;
        }
        overlay = [CIImage imageWithCGImage:patternImage.CGImage];
        if (overlay) {
            [scanlineCache setObject:overlay forKey:cacheKey
                                cost:(NSUInteger)(patternSize.width * patternSize.height * 4)];
        }
    }
    if (!overlay) {
        return input;
    }
    if (!CGSizeEqualToSize(patternSize, size)) {
        overlay = [overlay imageByApplyingTransform:CGAffineTransformMakeScale(size.width / patternSize.width,
                                                                                 size.height / patternSize.height)];
    }

    CIFilter *composite = [CIFilter filterWithName:@"CISourceOverCompositing"];
    if (!composite) {
        return input;
    }
    [composite setValue:[overlay imageByCroppingToRect:input.extent] forKey:kCIInputImageKey];
    [composite setValue:input forKey:@"inputBackgroundImage"];
    CIImage *output = composite.outputImage;
    return output ? [output imageByCroppingToRect:input.extent] : input;
}

/// Бегущая светлая полоса трекинга VHS (процедурная, без битмапов).
static CIImage *TrackingBand(CIImage *input, CGFloat strength) {
    if (strength <= 0) {
        return input;
    }
    CGRect extent = input.extent;
    if (extent.size.width <= 0 || extent.size.height <= 0) {
        return input;
    }
    CIImage *solid = [CIImage imageWithColor:[CIColor colorWithRed:1 green:1 blue:1 alpha:strength]];
    if (!solid) {
        return input;
    }
    CGRect bandRect;
    if (CurrentImageSwapsAxes()) {
        CGFloat bandWidth = extent.size.width * 0.06;
        CGFloat travelX = extent.size.width + bandWidth * 2.0;
        CGFloat offsetX = (CGFloat)fmod(CACurrentMediaTime() * extent.size.width * 0.22, travelX) - bandWidth;
        bandRect = CGRectMake(extent.origin.x + offsetX, extent.origin.y, bandWidth, extent.size.height);
    } else {
        CGFloat bandHeight = extent.size.height * 0.06;
        CGFloat travelY = extent.size.height + bandHeight * 2.0;
        CGFloat offsetY = (CGFloat)fmod(CACurrentMediaTime() * extent.size.height * 0.22, travelY) - bandHeight;
        bandRect = CGRectMake(extent.origin.x, extent.origin.y + offsetY, extent.size.width, bandHeight);
    }
    CIImage *band = [solid imageByCroppingToRect:bandRect];
    CIFilter *composite = [CIFilter filterWithName:@"CISourceOverCompositing"];
    if (!composite) {
        return input;
    }
    [composite setValue:band forKey:kCIInputImageKey];
    [composite setValue:input forKey:@"inputBackgroundImage"];
    CIImage *output = composite.outputImage;
    return output ? [output imageByCroppingToRect:input.extent] : input;
}

/// Белая рамка Polaroid (используется только при экспорте фото).
static UIImage *PolaroidFramedImage(UIImage *image) {
    if (!image || CGSizeEqualToSize(image.size, CGSizeZero)) {
        return image;
    }
    CGFloat shortest = MIN(image.size.width, image.size.height);
    CGFloat side = MAX(8.0, round(shortest * 0.07));
    CGFloat bottom = MAX(side, round(shortest * 0.24));
    CGSize canvasSize = CGSizeMake(image.size.width + side * 2.0,
                                   image.size.height + side + bottom);
    UIGraphicsBeginImageContextWithOptions(canvasSize, NO, image.scale);
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (context) {
        CGContextSetFillColorWithColor(context, [UIColor whiteColor].CGColor);
        CGContextFillRect(context, CGRectMake(0, 0, canvasSize.width, canvasSize.height));
    }
    [image drawAtPoint:CGPointMake(side, side)];
    UIImage *framed = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return framed ? framed : image;
}

static FilterPreset *Preset(NSString *name, FilterApplyBlock block) {
    return [[FilterPreset alloc] initWithName:name applyBlock:block];
}

@implementation FilterEngine

+ (NSArray *)allPresets {
    static NSArray *presets = nil;
    static dispatch_once_t onceToken = 0;
    dispatch_once(&onceToken, ^{
        presets = @[
            Preset(@"Original", ^CIImage *(CIImage *input) {
                return input;
            }),
            Preset(@"VHS", ^CIImage *(CIImage *input) {
                // Референс: luma ~3 МГц (~240 TVL), chroma ~0.3 МГц — цвет в разы уже яркости,
                // сдвиг цвета ~2px (SD), шум ленты, строчный шум и полоса трекинга.
                CIImage *image = BlurBlend(input, 2.0, 0.55);
                image = UnsharpMask(image, 2.0, 0.35);
                image = ColorControls(image, 0.68, 1.08, 0.0);
                image = Exposure(image, -0.03);
                image = ToneCurve(image, @[
                    [CIVector vectorWithX:0 Y:0.01],
                    [CIVector vectorWithX:0.25 Y:0.18],
                    [CIVector vectorWithX:0.5 Y:0.52],
                    [CIVector vectorWithX:0.75 Y:0.84],
                    [CIVector vectorWithX:1 Y:0.98]
                ]);
                image = ChromaShift(image, 3.0);
                image = ChromaticAberration(image, 1.5);
                image = Vignette(image, 0.55, 0.0);
                image = Scanlines(image, 0.20, 3);
                image = Grain(image, 0.055);
                image = GrainColor(image, 0.045);
                image = TrackingBand(image, 0.035);
                return image;
            }),
            Preset(@"Video8", ^CIImage *(CIImage *input) {
                // Video8/Hi8 стабильнее VHS: яркость детальнее, цвет без сильного кровотечения,
                // шум мельче, картинка чище. Сканлайны еле заметны, трекинг-полосы нет.
                CIImage *image = BlurBlend(input, 1.2, 0.35);
                image = ColorControls(image, 0.82, 1.08, 0.0);
                image = Temperature(image, 6000, 4);
                image = ToneCurve(image, @[
                    [CIVector vectorWithX:0 Y:0.03],
                    [CIVector vectorWithX:0.25 Y:0.24],
                    [CIVector vectorWithX:0.5 Y:0.51],
                    [CIVector vectorWithX:0.75 Y:0.78],
                    [CIVector vectorWithX:1 Y:0.97]
                ]);
                image = ChromaShift(image, 1.0);
                image = ChromaticAberration(image, 1.2);
                image = Vignette(image, 0.35, 0.0);
                image = Scanlines(image, 0.10, 3);
                image = Grain(image, 0.03);
                image = GrainColor(image, 0.025);
                return image;
            }),
            Preset(@"Nokia", ^CIImage *(CIImage *input) {
                // Ранние камерофоны Nokia (N95-класс): шумный сенсор, мягкая оптика,
                // агрессивный авто-шарп с ореолами, пурпурная кайма, холодный оттенок,
                // фирменные насыщенные цвета и давленые тени.
                CIImage *image = BlurBlend(input, 0.6, 0.2);
                image = UnsharpMask(image, 1.5, 0.5);
                image = ColorControls(image, 1.12, 1.12, 0.01);
                image = Temperature(image, 7000, -15);
                image = Exposure(image, 0.05);
                image = ToneCurve(image, @[
                    [CIVector vectorWithX:0 Y:0.0],
                    [CIVector vectorWithX:0.25 Y:0.19],
                    [CIVector vectorWithX:0.5 Y:0.52],
                    [CIVector vectorWithX:0.75 Y:0.82],
                    [CIVector vectorWithX:1 Y:1.0]
                ]);
                image = ChromaticAberration(image, 2.0);
                image = Grain(image, 0.06);
                image = GrainColor(image, 0.035);
                image = Vignette(image, 0.3, 0.0);
                return image;
            }),
            Preset(@"Kodak", ^CIImage *(CIImage *input) {
                // Kodak Portra по комьюнити-рецептам: экспозиция +, контраст слегка минус,
                // блики свёрнуты (highlights −55), тени открыты (+32), чёрный приподнят (+12),
                // тёплые блики, слегка холодные тени, зелень приглушена, зерно мелкое.
                CIImage *image = Exposure(input, 0.12);
                image = HighlightShadowAdjust(image, 0.3, 0.35);
                image = ColorMatrixGainBias(image, 1.03, 0.99, 0.94, 0.015, 0.005, -0.01);
                image = ColorControls(image, 0.95, 0.94, 0.02);
                image = Temperature(image, 5600, 8);
                image = ToneCurve(image, @[
                    [CIVector vectorWithX:0 Y:0.05],
                    [CIVector vectorWithX:0.25 Y:0.26],
                    [CIVector vectorWithX:0.5 Y:0.51],
                    [CIVector vectorWithX:0.75 Y:0.74],
                    [CIVector vectorWithX:1 Y:0.96]
                ]);
                image = HueAdjust(image, 0.02);
                image = Grain(image, 0.025);
                image = GrainColor(image, 0.012);
                image = Vignette(image, 0.10, 0.0);
                return image;
            }),
            [[FilterPreset alloc] initWithName:@"Polaroid" applyBlock:^CIImage *(CIImage *input) {
                // Polaroid Color 600 по даташиту/обзорам: диапазон ~3.5 стопа, нет чистых
                // чёрного и белого, блики кремово-розовые, тени зеленоватые, тепло,
                // мягкий фокус и практически без зерна.
                CIImage *image = Exposure(input, 0.18);
                image = HighlightShadowAdjust(image, 0.25, 0.2);
                image = ColorMatrixGainBias(image, 1.05, 0.98, 0.92, 0.005, 0.02, 0.005);
                image = ColorControls(image, 0.85, 1.02, 0.03);
                image = Temperature(image, 5800, 10);
                image = ToneCurve(image, @[
                    [CIVector vectorWithX:0 Y:0.12],
                    [CIVector vectorWithX:0.25 Y:0.30],
                    [CIVector vectorWithX:0.5 Y:0.54],
                    [CIVector vectorWithX:0.75 Y:0.76],
                    [CIVector vectorWithX:1 Y:0.90]
                ]);
                image = BlurBlend(image, 0.8, 0.18);
                image = Vignette(image, 0.35, 0.0);
                image = Grain(image, 0.012);
                return image;
            } polaroidFrame:YES],
            Preset(@"Vintage", ^CIImage *(CIImage *input) {
                CIImage *image = Sepia(input, 0.75);
                image = ColorControls(image, 0.8, 1.05, 0.02);
                image = Vignette(image, 0.6, 0.0);
                return image;
            }),
            Preset(@"Noir", ^CIImage *(CIImage *input) {
                CIImage *image = PhotoEffect(@"CIPhotoEffectNoir", input);
                image = ColorControls(image, 1.0, 1.2, -0.03);
                return image;
            }),
            Preset(@"Mono", ^CIImage *(CIImage *input) {
                return PhotoEffect(@"CIPhotoEffectMono", input);
            }),
            Preset(@"Chrome", ^CIImage *(CIImage *input) {
                return PhotoEffect(@"CIPhotoEffectChrome", input);
            }),
            Preset(@"Fade", ^CIImage *(CIImage *input) {
                CIImage *image = PhotoEffect(@"CIPhotoEffectFade", input);
                image = ColorControls(image, 0.85, 0.95, 0.05);
                return image;
            }),
            Preset(@"Instant", ^CIImage *(CIImage *input) {
                return PhotoEffect(@"CIPhotoEffectInstant", input);
            }),
            Preset(@"Film", ^CIImage *(CIImage *input) {
                CIImage *image = PhotoEffect(@"CIPhotoEffectFade", input);
                image = Sepia(image, 0.3);
                image = ColorControls(image, 0.9, 1.05, 0.0);
                image = Vignette(image, 0.7, 0.0);
                return image;
            }),
            Preset(@"Warm", ^CIImage *(CIImage *input) {
                CIImage *image = Temperature(input, 5200, 20);
                image = ColorControls(image, 1.1, 1.02, 0.03);
                return image;
            }),
            Preset(@"Cool", ^CIImage *(CIImage *input) {
                CIImage *image = Temperature(input, 7500, -20);
                image = ColorControls(image, 1.05, 1.02, 0.0);
                return image;
            }),
            Preset(@"Dramatic", ^CIImage *(CIImage *input) {
                CIImage *image = ColorControls(input, 1.15, 1.35, -0.05);
                image = Exposure(image, 0.1);
                image = Vignette(image, 0.9, 0.0);
                return image;
            }),
            Preset(@"Soft", ^CIImage *(CIImage *input) {
                CIFilter *blur = [CIFilter filterWithName:@"CIGaussianBlur"];
                [blur setValue:input forKey:kCIInputImageKey];
                [blur setValue:@3.0 forKey:@"inputRadius"];
                CIImage *blurred = blur.outputImage;
                if (!blurred) {
                    return input;
                }
                return BlendImages(input, [blurred imageByCroppingToRect:input.extent], 0.45);
            }),
        ];
    });
    return presets;
}

+ (CIContext *)sharedCIContext {
    static CIContext *context = nil;
    static dispatch_once_t onceToken = 0;
    dispatch_once(&onceToken, ^{
        context = [CIContext contextWithOptions:nil];
    });
    return context;
}

+ (CIImage *)applyPreset:(FilterPreset *)preset toCIImage:(CIImage *)input intensity:(CGFloat)intensity {
    if (!input) {
        return nil;
    }
    if (!preset || !preset.applyBlock) {
        return input;
    }
    CGFloat clamped = MAX(0.0, MIN(1.0, intensity));
    CIImage *filtered = preset.applyBlock(input);
    if (!filtered) {
        return input;
    }
    // Инвариант: пресет не расширяет холст (blur/unsharp могут добавить поля) —
    // финальный результат всегда в пределах исходного extent.
    filtered = [filtered imageByCroppingToRect:input.extent];
    if (clamped >= 0.999) {
        return filtered;
    }
    // intensity < 1: мягкий бленд оригинала с результатом (CIDissolveTransition как микшер).
    return BlendImages(input, filtered, clamped);
}

+ (UIImage *)renderedUIImageFromCIImage:(CIImage *)image
                            orientation:(UIImageOrientation)orientation
                                  scale:(CGFloat)scale {
    if (!image) {
        return nil;
    }
    CGRect extent = image.extent;
    if (CGRectIsEmpty(extent)) {
        return nil;
    }
    CGImageRef cgImage = [[self sharedCIContext] createCGImage:image fromRect:extent];
    if (!cgImage) {
        return nil;
    }
    UIImage *uiImage = [UIImage imageWithCGImage:cgImage scale:scale orientation:orientation];
    CGImageRelease(cgImage);
    return uiImage;
}

+ (CIImage *)cropCIImage:(CIImage *)input toAspectRatio:(CGFloat)aspectRatio roundToEvenDimensions:(BOOL)roundToEvenDimensions {
    if (!input || aspectRatio <= 0) {
        return input;
    }
    CGRect extent = input.extent;
    CGFloat width = CGRectGetWidth(extent);
    CGFloat height = CGRectGetHeight(extent);
    if (width <= 0 || height <= 0) {
        return input;
    }

    CGFloat cropWidth = width;
    CGFloat cropHeight = height;
    if (width / height > aspectRatio) {
        cropWidth = height * aspectRatio;
    } else {
        cropHeight = width / aspectRatio;
    }
    if (roundToEvenDimensions) {
        cropWidth = floorf(cropWidth / 2.0) * 2.0;
        cropHeight = floorf(cropHeight / 2.0) * 2.0;
        if (cropWidth <= 0 || cropHeight <= 0) {
            return input;
        }
    }

    CGRect cropRect = CGRectMake(extent.origin.x + (width - cropWidth) / 2.0,
                                 extent.origin.y + (height - cropHeight) / 2.0,
                                 cropWidth, cropHeight);
    CIImage *cropped = [input imageByCroppingToRect:cropRect];
    if (!cropped) {
        return input;
    }
    // Нормализовать origin к (0,0), чтобы рендер в CVPixelBuffer не уводил картинку.
    CGFloat originX = cropped.extent.origin.x;
    CGFloat originY = cropped.extent.origin.y;
    if (originX != 0 || originY != 0) {
        cropped = [cropped imageByApplyingTransform:CGAffineTransformMakeTranslation(-originX, -originY)];
    }
    return cropped;
}

+ (UIImage *)applyPreset:(FilterPreset *)preset toUIImage:(UIImage *)input intensity:(CGFloat)intensity {
    return [self applyPreset:preset toUIImage:input intensity:intensity aspectRatio:0];
}

+ (UIImage *)applyPreset:(FilterPreset *)preset toUIImage:(UIImage *)input intensity:(CGFloat)intensity aspectRatio:(CGFloat)aspectRatio {
    if (!input || !input.CGImage) {
        return input;
    }
    CIImage *ciImage = [CIImage imageWithCGImage:input.CGImage];
    // extent у CIImage из CGImage может быть повёрнут на 90° относительно отображаемого:
    // направленные эффекты пресета обязаны знать об этом (thread-local контекст на время вызова).
    BOOL swapsAxes = (input.imageOrientation == UIImageOrientationLeft ||
                      input.imageOrientation == UIImageOrientationRight ||
                      input.imageOrientation == UIImageOrientationLeftMirrored ||
                      input.imageOrientation == UIImageOrientationRightMirrored);
    [[NSThread currentThread].threadDictionary setObject:@(swapsAxes) forKey:kFilterSwapsAxesKey];
    CIImage *filtered = [self applyPreset:preset toCIImage:ciImage intensity:intensity];
    [[NSThread currentThread].threadDictionary removeObjectForKey:kFilterSwapsAxesKey];
    if (aspectRatio > 0 && filtered) {
        // aspectRatio задан в логических координатах (с учетом orientation).
        CGFloat rawAspectRatio = swapsAxes ? 1.0 / aspectRatio : aspectRatio;
        filtered = [self cropCIImage:filtered toAspectRatio:rawAspectRatio roundToEvenDimensions:NO];
    }
    UIImage *result = [self renderedUIImageFromCIImage:filtered
                                           orientation:input.imageOrientation
                                                 scale:input.scale];
    if (!result) {
        return input;
    }
    // Рамка Polaroid добавляется только к статичным фото при экспорте,
    // в живом превью и видео остается просто цветовой эффект.
    if (preset.polaroidFrame) {
        result = PolaroidFramedImage(result);
    }
    return result;
}

+ (CIImage *)applyPreset:(FilterPreset *)preset toSampleBuffer:(CMSampleBufferRef)sampleBuffer
               intensity:(CGFloat)intensity mirrored:(BOOL)mirrored {
    return [self applyPreset:preset toSampleBuffer:sampleBuffer
                   intensity:intensity mirrored:mirrored aspectRatio:0];
}

+ (CIImage *)applyPreset:(FilterPreset *)preset toSampleBuffer:(CMSampleBufferRef)sampleBuffer
               intensity:(CGFloat)intensity mirrored:(BOOL)mirrored aspectRatio:(CGFloat)aspectRatio {
    CVPixelBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuffer) {
        return nil;
    }
    CIImage *ciImage = [CIImage imageWithCVPixelBuffer:pixelBuffer];
    if (!ciImage) {
        return nil;
    }
    if (mirrored) {
        CGFloat width = CGRectGetWidth(ciImage.extent);
        CGAffineTransform transform = CGAffineTransformMakeScale(-1.0, 1.0);
        transform = CGAffineTransformTranslate(transform, width, 0.0);
        ciImage = [ciImage imageByApplyingTransform:transform];
    }
    CIImage *filtered = [self applyPreset:preset toCIImage:ciImage intensity:intensity];
    if (aspectRatio > 0) {
        // Четные размеры обязательны для H.264 в видео, для превью не вредят.
        filtered = [self cropCIImage:filtered toAspectRatio:aspectRatio roundToEvenDimensions:YES];
    }
    return filtered;
}

+ (void)renderCIImage:(CIImage *)image toPixelBuffer:(CVPixelBufferRef)pixelBuffer {
    if (!image || !pixelBuffer) {
        return;
    }
    [[self sharedCIContext] render:image
                   toCVPixelBuffer:pixelBuffer
                     commandBuffer:nil
                        colorSpace:nil];
}

@end
