import AVFAudio

enum AudioPermission {
    /// Asks for microphone access the first time, then reports the stored
    /// answer. Safe to call repeatedly.
    static func request() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
