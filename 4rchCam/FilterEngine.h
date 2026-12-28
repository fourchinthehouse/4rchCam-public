#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

@class FilterPreset;

/// Блок одного фильтра: входное CIImage -> выходное CIImage.
typedef CIImage *(^FilterApplyBlock)(CIImage *input);

@interface FilterPreset : NSObject

@property (copy, nonatomic, readonly) NSString *name;
@property (copy, nonatomic, readonly) FilterApplyBlock applyBlock;
/// Polaroid: при экспорте фото (не видео/превью) добавляется белая рамка как на снимке.
@property (assign, nonatomic, readonly) BOOL polaroidFrame;

- (instancetype)initWithName:(NSString *)name applyBlock:(FilterApplyBlock)applyBlock;
- (instancetype)initWithName:(NSString *)name applyBlock:(FilterApplyBlock)applyBlock polaroidFrame:(BOOL)polaroidFrame;

@end

/// Движок фильтров. Все методы работают с iOS 8: только CIFilter/CoreImage API своей эры.
@interface FilterEngine : NSObject

+ (NSArray *)allPresets;
+ (CIContext *)sharedCIContext;

/// Применить пресет к изображению. intensity: 0..1 (0 = оригинал, 1 = полный эффект).
+ (CIImage *)applyPreset:(FilterPreset *)preset toCIImage:(CIImage *)input intensity:(CGFloat)intensity;

/// Применить пресет к UIImage, сохраняя scale и orientation оригинала.
+ (UIImage *)applyPreset:(FilterPreset *)preset toUIImage:(UIImage *)input intensity:(CGFloat)intensity;

/// Как предыдущий, плюс центральный кроп к соотношению aspectRatio (width/height логического изображения, напр. 0.75 для 4:3 в портрете). 0 = без кропа.
+ (UIImage *)applyPreset:(FilterPreset *)preset toUIImage:(UIImage *)input intensity:(CGFloat)intensity aspectRatio:(CGFloat)aspectRatio;

/// Применить пресет к кадру с камеры. mirrored — для фронтальной камеры (как в превью).
+ (CIImage *)applyPreset:(FilterPreset *)preset toSampleBuffer:(CMSampleBufferRef)sampleBuffer
               intensity:(CGFloat)intensity mirrored:(BOOL)mirrored;

/// Как предыдущий, плюс центральный кроп к aspectRatio (width/height кадра).
+ (CIImage *)applyPreset:(FilterPreset *)preset toSampleBuffer:(CMSampleBufferRef)sampleBuffer
               intensity:(CGFloat)intensity mirrored:(BOOL)mirrored aspectRatio:(CGFloat)aspectRatio;

/// Центр-кроп CIImage к соотношению width/height. Начало координат результата приводится к (0,0).
+ (CIImage *)cropCIImage:(CIImage *)input toAspectRatio:(CGFloat)aspectRatio roundToEvenDimensions:(BOOL)roundToEvenDimensions;

+ (UIImage *)renderedUIImageFromCIImage:(CIImage *)image
                            orientation:(UIImageOrientation)orientation
                                  scale:(CGFloat)scale;

/// Отрисовка CIImage в существующий CVPixelBuffer (для записи видео).
+ (void)renderCIImage:(CIImage *)image toPixelBuffer:(CVPixelBufferRef)pixelBuffer;

@end
