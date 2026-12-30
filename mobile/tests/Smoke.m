#import <Foundation/Foundation.h>
#import <ChotuTTS.h>
#import <sys/resource.h>

static void run(ChotuTTS *tts, NSURL *file, NSInteger index) {
    NSString *text = index < 2 ? @"重庆银行的行长正在看小说。" :
        index == 2 ? @"……" : @"混读 Rust M5 Pro，2.2 毫秒。";
    __block double first = 0;
    __block NSUInteger samples = 0;
    __block float peak = 0;
    double start = NSProcessInfo.processInfo.systemUptime;
    [tts synthesize:text voice:index%2 toFile:file pcm:^BOOL(NSData *chunk) {
        if (!first) first = NSProcessInfo.processInfo.systemUptime;
        const float *buffer = chunk.bytes;
        for (NSUInteger i = 0; i < chunk.length/4; i++) {
            assert(isfinite(buffer[i]));
            peak = fmaxf(peak, fabsf(buffer[i]));
        }
        samples += chunk.length/4;
        if (index == 3) [tts cancel];
        return YES;
    } completion:^(ChotuResult result) {
        double end = NSProcessInfo.processInfo.systemUptime;
        static NSUInteger female;
        if (index == 2 || index == 3) {
            assert(result == (index==2 ? ChotuResultSkipped : ChotuResultCancelled));
            assert(![NSFileManager.defaultManager fileExistsAtPath:file.path]);
        } else {
            assert(result==ChotuResultOK && peak>0.01 && samples);
            NSData *data = [NSData dataWithContentsOfURL:file];
            assert(data.length == 44+samples*2);
            assert(!memcmp(data.bytes, "RIFF", 4));
            assert(((const uint32_t*)data.bytes)[6] == 24000);
            assert([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
            if (index == 0) female=samples;
            if (index == 1) assert(female!=samples);
            printf("voice=%ld samples=%lu first=%.1fms WAV=%.1fms peak=%.3f\n",
                   (long)index%2,(unsigned long)samples,(first-start)*1000,(end-start)*1000,peak);
        }
        if (index<4) { run(tts,file,index+1); return; }
        [tts close];
        [tts close];
        struct rusage usage;
        getrusage(RUSAGE_SELF,&usage);
        printf("Chotu Objective-C PASS maxrss=%ld\n",usage.ru_maxrss);
        exit(0);
    }];
}

int main(void) {
    @autoreleasepool {
        NSString *name = [NSUUID.UUID.UUIDString stringByAppendingString:@"朗读.wav"];
        NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
        double start = NSProcessInfo.processInfo.systemUptime;
        ChotuTTS *tts = [ChotuTTS new];
        printf("wrapper=%.2fms (lazy model)\n", (NSProcessInfo.processInfo.systemUptime-start)*1000);
        run(tts,url,0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60*NSEC_PER_SEC),dispatch_get_main_queue(),^{abort();});
        dispatch_main();
    }
}
