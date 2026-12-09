import Foundation
import SwiftUI

/// Record and play controls for the current page.
///
/// Each recording stays on its own chip, so recording again keeps the earlier
/// clips. The same bar is shown in reading mode with `allowsRecording: false`,
/// which makes existing recordings visible and playable while reading.
struct AudioBar: View {
    let model: NotebookEditorModel
    var allowsRecording = true

    @State private var confirmDeleteAll = false

    init(model: NotebookEditorModel, allowsRecording: Bool = true) {
        self.model = model
        self.allowsRecording = allowsRecording
    }

    var body: some View {
        HStack(spacing: 12) {
            if model.isRecording {
                recording
            } else {
                if allowsRecording {
                    recordButton
                }

                if model.isPlaybackActive {
                    playback
                } else if let page = model.currentPage, page.hasAudio {
                    clipList(page)
                } else if allowsRecording {
                    hint
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
        .confirmationDialog(
            "Delete all recordings on this page?",
            isPresented: $confirmDeleteAll,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                Task { await model.deleteAllRecordings() }
            }
        }
    }

    // MARK: - Record

    private var recordButton: some View {
        Button {
            Task { await model.startRecording() }
        } label: {
            Image(systemName: "record.circle")
                .font(.title3)
                .foregroundStyle(.red)
        }
        .buttonStyle(.borderless)
        .keyboardShortcut("r", modifiers: .command)
        .help(hasClips ? "Record another clip" : "Record audio for this page")
        .accessibilityLabel(hasClips ? "Record another clip" : "Record audio")
    }

    private var recording: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(.red)
                .frame(width: 10, height: 10)

            Text(timeText(model.recordingSeconds))
                .font(.footnote.monospacedDigit())

            Text("Recording")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                Task { await model.stopRecording() }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .keyboardShortcut("r", modifiers: .command)
            .help("Stop and save the recording")
        }
    }

    // MARK: - Clips

    private func clipList(_ page: PageRef) -> some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(page.audioClips.enumerated()), id: \.element.id) { index, clip in
                        clipChip(clip, number: index + 1)
                    }
                }
                .padding(.vertical, 1)
            }

            if allowsRecording {
                Menu {
                    Button(role: .destructive) {
                        confirmDeleteAll = true
                    } label: {
                        Label("Delete All Recordings", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Recording options")
            }
        }
    }

    private func clipChip(_ clip: AudioClip, number: Int) -> some View {
        let isActive = model.isActiveClip(clip)
        let isPlaying = isActive && model.isPlaying

        return Button {
            if isPlaying {
                model.pausePlayback()
            } else {
                Task { await model.startPlayback(clipID: clip.id) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.caption2)

                Text(timeText(clip.duration))
                    .font(.footnote.monospacedDigit())
            }
            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isActive
                            ? Color.accentColor.opacity(0.18)
                            : Color.secondary.opacity(0.12)
                    )
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                Task { await model.deleteClip(clip) }
            } label: {
                Label("Delete Recording", systemImage: "trash")
            }
        }
        .accessibilityLabel("Recording \(number), \(timeText(clip.duration))")
    }

    // MARK: - Playback

    private var playback: some View {
        HStack(spacing: 10) {
            Button {
                model.togglePlayback()
            } label: {
                Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(model.isPlaying ? "Pause" : "Play")

            Slider(
                value: Binding(
                    get: { model.playbackSeconds },
                    set: { model.seekPlayback(to: $0) }
                ),
                in: 0...max(model.playbackDuration, 0.1)
            )
            .frame(minWidth: 80)

            Text("\(timeText(model.playbackSeconds)) / \(timeText(model.playbackDuration))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()

            if let position = clipPositionText {
                Text(position)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }

            Button {
                model.stopPlayback()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Stop playback")
        }
    }

    private var clipPositionText: String? {
        guard let page = model.currentPage,
              let clipID = model.playbackClipID,
              page.audioClips.count > 1,
              let index = page.audioClips.firstIndex(where: { $0.id == clipID })
        else { return nil }

        return "\(index + 1)/\(page.audioClips.count)"
    }

    // MARK: - Helpers

    private var hasClips: Bool {
        model.currentPage?.hasAudio == true
    }

    private var hint: some View {
        HStack {
            Text("Record audio to replay your writing")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
