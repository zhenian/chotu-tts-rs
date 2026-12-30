#import "ChotuTtsPlugin.h"
#import <AVFoundation/AVFoundation.h>
#import <ChotuTTS.h>

@interface ChotuTtsPlugin () <AVAudioPlayerDelegate>
@property(nonatomic, strong) FlutterMethodChannel *channel;
@property(nonatomic, strong) ChotuTTS *engine;
@property(nonatomic, strong) AVAudioPlayer *player;
@property(nonatomic, copy) FlutterResult playback;
@end

@implementation ChotuTtsPlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    ChotuTtsPlugin *plugin = [ChotuTtsPlugin new];
    plugin.channel = [FlutterMethodChannel methodChannelWithName:@"com.chotu.tts/flutter"
                                                binaryMessenger:registrar.messenger];
    [registrar addMethodCallDelegate:plugin channel:plugin.channel];
    [registrar publish:plugin];
    [NSNotificationCenter.defaultCenter addObserver:plugin selector:@selector(interrupted:)
        name:AVAudioSessionInterruptionNotification object:nil];
}

- (void)detachFromEngineForRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    self.channel = nil;
    [self finish:NO error:nil];
    [self.engine close];
    self.engine = nil;
}

- (void)interrupted:(NSNotification *)note {
    if ([note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] ==
        AVAudioSessionInterruptionTypeBegan) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:NO error:nil]; });
    }
}

- (void)finish:(BOOL)completed error:(NSString *)error {
    FlutterResult pending = self.playback;
    self.playback = nil;
    self.player.delegate = nil;
    [self.player stop];
    self.player = nil;
    if (!pending) return;
    [AVAudioSession.sharedInstance setActive:NO
        withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    if (!self.channel) return;
    if (error) pending([FlutterError errorWithCode:@"playback" message:error details:nil]);
    else pending(@(completed));
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)ok {
    if (player == self.player) [self finish:ok error:ok ? nil : @"Playback failed"];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player == self.player) [self finish:NO error:@"Invalid WAV"];
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    NSString *method = call.method;
    NSDictionary *args = [call.arguments isKindOfClass:NSDictionary.class] ? call.arguments : nil;
    NSString *path = [args[@"path"] isKindOfClass:NSString.class] ? args[@"path"] : nil;
    if ([method isEqualToString:@"synthesize"]) {
        NSString *text = args[@"text"];
        NSNumber *voice = args[@"voice"];
        NSNumber *request = [args[@"pcm"] isKindOfClass:NSNumber.class] ? args[@"pcm"] : nil;
        if (![text isKindOfClass:NSString.class] || ![voice isKindOfClass:NSNumber.class] ||
            (!path.length && !request)) {
            result([FlutterError errorWithCode:@"invalid" message:@"Missing synthesis argument" details:nil]);
            return;
        }
        if (!self.engine) self.engine = [ChotuTTS new];
        if (!self.engine) {
            result([FlutterError errorWithCode:@"native" message:@"Cannot load speech engine" details:nil]);
            return;
        }
        __weak typeof(self) weakSelf = self;
        ChotuPcmSink sink = nil;
        if (request) {
            sink = ^BOOL(NSData *samples) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf.channel invokeMethod:@"pcm"
                        arguments:@[request, [FlutterStandardTypedData typedDataWithFloat32:samples]]];
                });
                return YES;
            };
        }
        [self.engine synthesize:text voice:voice.integerValue
            toFile:path.length ? [NSURL fileURLWithPath:path] : nil pcm:sink
            completion:^(ChotuResult status) {
                if (weakSelf.channel) result(@(status));
            }];
        return;
    } else if ([method isEqualToString:@"play"]) {
        [self finish:NO error:nil];
        if (!path.length || ![args[@"speed"] isKindOfClass:NSNumber.class]) {
            result([FlutterError errorWithCode:@"invalid" message:@"Missing playback argument" details:nil]);
            return;
        }
        self.playback = result;
        AVAudioSession *session = AVAudioSession.sharedInstance;
        self.player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
        self.player.delegate = self;
        self.player.enableRate = YES;
        self.player.rate = [args[@"speed"] floatValue];
        if (!self.player || ![session setCategory:AVAudioSessionCategoryPlayback error:nil] ||
            ![session setActive:YES error:nil] || ![self.player play]) {
            [self finish:NO error:@"Cannot play local WAV"];
        }
        return;
    } else if ([method isEqualToString:@"pause"]) {
        [self.player pause];
    } else if ([method isEqualToString:@"resume"]) {
        if (self.player && ![self.player play]) [self finish:NO error:@"Cannot resume"];
    } else if ([method isEqualToString:@"speed"] && [call.arguments isKindOfClass:NSNumber.class]) {
        self.player.rate = [call.arguments floatValue];
    } else if ([method isEqualToString:@"stop"] || [method isEqualToString:@"cancel"]) {
        [self.engine cancel];
        if ([method isEqualToString:@"stop"]) [self finish:NO error:nil];
    } else if ([method isEqualToString:@"close"]) {
        [self finish:NO error:nil];
        [self.engine close];
        self.engine = nil;
    } else {
        result(FlutterMethodNotImplemented);
        return;
    }
    result(nil);
}
@end
