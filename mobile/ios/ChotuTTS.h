#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, ChotuVoice) {
    ChotuVoiceWenjing = 0, ChotuVoiceZheyuan = 1
};
typedef NS_ENUM(NSInteger, ChotuResult) {
    ChotuResultOK = 0, ChotuResultSkipped, ChotuResultCancelled,
    ChotuResultInvalid, ChotuResultFailed, ChotuResultIOError
};

/// Called on the synthesis queue with 24 kHz mono Float32 PCM. Return NO to cancel.
typedef BOOL (^ChotuPcmSink)(NSData *samples);
/// Delivered on the main queue exactly once per request.
typedef void (^ChotuCompletion)(ChotuResult result);

@interface ChotuTTS : NSObject
/// Provide a destination WAV file URL in an existing directory, a PCM sink, or both.
- (void)synthesize:(NSString *)text
             voice:(ChotuVoice)voice
            toFile:(nullable NSURL *)file
               pcm:(nullable ChotuPcmSink)sink
        completion:(ChotuCompletion)completion;
/// Cancel existing and queued requests, keeping the model available.
- (void)cancel;
- (void)close;
@end
NS_ASSUME_NONNULL_END
