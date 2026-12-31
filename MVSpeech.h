#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 文字转语音引擎：AVSpeechSynthesizer → PCM(.caf) → 目标 App 录音格式。
@interface MVSpeech : NSObject

+ (instancetype)shared;

/// 直接朗读（试听）。
- (void)speakText:(NSString *)text rate:(float)rate;

/// 合成到临时 .caf 文件。completion 在主线程回调。
- (void)prepareText:(NSString *)text
               rate:(float)rate
         completion:(void (^)(NSURL * _Nullable cafURL, NSError * _Nullable error))completion;

/// 用合成好的 .caf 覆盖录制文件，格式按 AVAudioRecorder 的 settings 转换：
///   - kAudioFormatMPEG4AAC  → 导出 .m4a（AVAssetExportSession）
///   - 其它（默认/LinearPCM）→ 以源 PCM 格式写入录制 URL
- (BOOL)replaceRecordingAtURL:(NSURL *)recordingURL
                     settings:(NSDictionary * _Nullable)settings
                      fromCaf:(NSURL *)cafURL
                        error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
