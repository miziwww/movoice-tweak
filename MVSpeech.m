#import "MVSpeech.h"
#import <AVFoundation/AVFoundation.h>

@interface MVSpeech ()
@property (nonatomic, strong, nullable) AVSpeechSynthesizer *synth;
@end

@implementation MVSpeech

+ (instancetype)shared {
    static MVSpeech *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [MVSpeech new]; });
    return instance;
}

- (AVSpeechUtterance *)utteranceForText:(NSString *)text rate:(float)rate {
    AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:text];
    u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"zh-CN"];
    u.rate = (rate > 0.0f) ? rate : AVSpeechUtteranceDefaultSpeechRate;
    u.pitchMultiplier = 1.0f;
    u.volume = 1.0f;
    return u;
}

- (void)speakText:(NSString *)text rate:(float)rate {
    NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.synth) self.synth = [AVSpeechSynthesizer new];
        [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
        [self.synth speakUtterance:[self utteranceForText:clean rate:rate]];
    });
}

- (void)prepareText:(NSString *)text
               rate:(float)rate
         completion:(void (^)(NSURL * _Nullable, NSError * _Nullable))completion {
    NSString *clean = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) {
        if (completion) {
            completion(nil, [NSError errorWithDomain:@"MoVoice" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: @"没有可合成的文字"}]);
        }
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *name = [NSString stringWithFormat:@"movoice-%@.caf", NSUUID.UUID.UUIDString];
        NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
        NSError *err = nil;
        BOOL ok = [self synthesizeText:clean rate:rate toURL:url error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok ? url : nil, err);
        });
    });
}

/// 同步合成：writeUtterance:toBufferCallback: 把 PCM 写进 AVAudioFile，信号量等待结束。
- (BOOL)synthesizeText:(NSString *)text rate:(float)rate toURL:(NSURL *)url error:(NSError **)error {
    AVSpeechSynthesizer *synth = [[AVSpeechSynthesizer alloc] init];
    __block AVAudioFile *file = nil;
    __block NSError *fileErr = nil;
    __block BOOL finished = NO;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);

    AVSpeechUtterance *u = [self utteranceForText:text rate:rate];
    [synth writeUtterance:u toBufferCallback:^(AVAudioBuffer * _Nonnull buffer) {
        if (finished) return;
        if (buffer == nil) {
            finished = YES;
            dispatch_semaphore_signal(sem);
            return;
        }
        if (![buffer isKindOfClass:[AVAudioPCMBuffer class]]) return;
        AVAudioPCMBuffer *pcm = (AVAudioPCMBuffer *)buffer;
        if (pcm.frameLength == 0) {
            finished = YES;
            dispatch_semaphore_signal(sem);
            return;
        }
        if (file == nil) {
            AVAudioFormat *fmt = pcm.format;
            file = [[AVAudioFile alloc] initForWriting:url
                                              settings:fmt.settings
                                          commonFormat:fmt.commonFormat
                                             interleaved:fmt.isInterleaved
                                                   error:&fileErr];
        }
        if (file) {
            [file writeFromBuffer:pcm error:&fileErr];
        }
    }];

    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)));
    if (!finished) {
        if (error) *error = [NSError errorWithDomain:@"MoVoice" code:2
                                            userInfo:@{NSLocalizedDescriptionKey: @"语音合成超时"}];
        return NO;
    }
    // 关闭 AVAudioFile（释放引用会 flush 文件）。
    file = nil;
    if (fileErr) {
        if (error) *error = fileErr;
        return NO;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
        if (error) *error = [NSError errorWithDomain:@"MoVoice" code:3
                                            userInfo:@{NSLocalizedDescriptionKey: @"合成的音频文件不存在"}];
        return NO;
    }
    return YES;
}

- (BOOL)replaceRecordingAtURL:(NSURL *)recordingURL
                     settings:(NSDictionary * _Nullable)settings
                      fromCaf:(NSURL *)cafURL
                        error:(NSError **)error {
    if (!recordingURL || !cafURL) return NO;
    unsigned int formatID = [settings[AVFormatIDKey] unsignedIntValue];

    // 1) m4a / AAC：导出为 AppleM4A
    if (formatID == kAudioFormatMPEG4AAC) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:cafURL
                                                options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
        AVAssetExportSession *ex = [[AVAssetExportSession alloc] initWithAsset:asset
                                                                    presetName:AVAssetExportPresetAppleM4A];
        if (!ex) {
            if (error) *error = [NSError errorWithDomain:@"MoVoice" code:10
                                                userInfo:@{NSLocalizedDescriptionKey: @"无法创建音频导出器"}];
            return NO;
        }
        ex.outputURL = recordingURL;
        ex.outputFileType = AVFileTypeAppleM4A;
        ex.shouldOptimizeForNetworkUse = NO;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [ex exportAsynchronouslyWithCompletionHandler:^{ dispatch_semaphore_signal(sem); }];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)));
        if (ex.status != AVAssetExportSessionStatusCompleted) {
            if (error) *error = ex.error ?: [NSError errorWithDomain:@"MoVoice" code:11
                                                             userInfo:@{NSLocalizedDescriptionKey: @"m4a 导出失败"}];
            return NO;
        }
        return YES;
    }

    // 2) 默认 / LinearPCM：把合成的 PCM 直接写入 App 的录音 URL
    NSError *e = nil;
    AVAudioFile *src = [[AVAudioFile alloc] initForReading:cafURL error:&e];
    if (!src) {
        if (error) *error = e;
        return NO;
    }
    AVAudioFormat *fmt = src.processingFormat;
    AVAudioFile *dst = [[AVAudioFile alloc] initForWriting:recordingURL
                                                  settings:fmt.settings
                                              commonFormat:fmt.commonFormat
                                                 interleaved:fmt.isInterleaved
                                                       error:&e];
    if (!dst) {
        if (error) *error = e;
        return NO;
    }
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:4096];
    while (YES) {
        buf.frameLength = 0;
        if (![src readIntoBuffer:buf error:&e] || buf.frameLength == 0) break;
        [dst writeFromBuffer:buf error:&e];
        if (e) break;
    }
    dst = nil;
    if (e) {
        if (error) *error = e;
        return NO;
    }
    return YES;
}

@end
