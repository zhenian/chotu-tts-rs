#import "ChotuTTS.h"
#import "chotu.h"

static bool send_pcm(void *ctx, const float *samples, size_t count) {
    @autoreleasepool {
        ChotuPcmSink sink = (__bridge ChotuPcmSink)ctx;
        return sink([NSData dataWithBytes:samples length:count * sizeof(float)]);
    }
}

@implementation ChotuTTS {
    dispatch_queue_t _worker;
    uint64_t _handle;
    uint64_t _generation;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _worker = dispatch_queue_create("com.chotu.tts", DISPATCH_QUEUE_SERIAL);
        _handle = chotu_create();
        if (!_handle) return nil;
    }
    return self;
}

- (void)synthesize:(NSString *)text voice:(ChotuVoice)voice toFile:(NSURL *)file
               pcm:(ChotuPcmSink)sink completion:(ChotuCompletion)completion {
    NSString *input = [text copy];
    @synchronized (self) {
        uint64_t handle = _handle, epoch = _generation;
        dispatch_async(_worker, ^{
            @autoreleasepool {
                ChotuResult result = ChotuResultInvalid;
                NSData *bytes = [input dataUsingEncoding:NSUTF8StringEncoding];
                NSData *dest = [file.path dataUsingEncoding:NSUTF8StringEncoding];
                if (handle && bytes && (!file || (file.isFileURL && dest.length))
                    && (file || sink) && (voice == ChotuVoiceWenjing || voice == ChotuVoiceZheyuan)) {
                    result = (ChotuResult)chotu_run(handle, epoch, bytes.bytes ?: (const void *)"",
                        bytes.length, (int32_t)voice, dest.bytes, dest.length,
                        sink ? send_pcm : NULL, (__bridge void *)sink);
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    BOOL stale;
                    @synchronized (self) {
                        stale = handle != self->_handle || epoch != self->_generation;
                    }
                    completion(stale ? ChotuResultCancelled : result);
                });
            }
        });
    }
}

- (void)cancel {
    @synchronized (self) {
        if (_handle) _generation = chotu_cancel(_handle);
    }
}
- (void)close {
    @synchronized (self) {
        if (_handle) chotu_destroy(_handle);
        _handle = 0;
    }
}
- (void)dealloc {
    if (_handle) chotu_destroy(_handle);
}
@end
