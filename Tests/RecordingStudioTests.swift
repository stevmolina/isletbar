// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreMedia

/// The studio's microphone meter: silence reads as zero, speech in the
/// middle, and a clipped shout at full scale.
enum RecordingStudioTests {
    static func run(_ suite: TestSuite) {
        suite.expect(abs(RecorderAudioLevel.level(of: buffer(peak: 0)) - 0) < 0.001,
                     "a silent buffer reads as zero level")
        let speech = RecorderAudioLevel.level(of: buffer(peak: 0.1))
        suite.expect(speech > 0.3 && speech < 0.9,
                     "ordinary speech lands mid-scale, got \(speech)")
        suite.expect(RecorderAudioLevel.level(of: buffer(peak: 1)) == 1,
                     "a full-scale buffer reads as full level")
        let quiet = RecorderAudioLevel.level(of: buffer(peak: 0.001))
        suite.expect(quiet < speech, "a quieter buffer reads lower than speech")
    }

    private static func buffer(peak: Float) -> CMSampleBuffer {
        let frames = 512
        var samples = [Float](repeating: 0, count: frames)
        for index in samples.indices {
            samples[index] = index.isMultiple(of: 2) ? peak : -peak
        }
        var description: CMFormatDescription?
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault,
                                       asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil,
                                       extensions: nil, formatDescriptionOut: &description)
        var blockBuffer: CMBlockBuffer?
        let length = frames * MemoryLayout<Float>.size
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
                                           memoryBlock: nil, blockLength: length,
                                           blockAllocator: kCFAllocatorDefault,
                                           customBlockSource: nil, offsetToData: 0,
                                           dataLength: length, flags: 0,
                                           blockBufferOut: &blockBuffer)
        samples.withUnsafeBytes { bytes in
            _ = CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!,
                                              blockBuffer: blockBuffer!,
                                              offsetIntoDestination: 0,
                                              dataLength: length)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                        presentationTimeStamp: .zero,
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: blockBuffer,
                             dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                             formatDescription: description, sampleCount: frames,
                             sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                             sampleSizeEntryCount: 0, sampleSizeArray: nil,
                             sampleBufferOut: &sampleBuffer)
        return sampleBuffer!
    }
}
