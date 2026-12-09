import Foundation
import SwiftUI

/// Record / play controls shown above the tool palette.
struct AudioBar: View {
    let model: NotebookEditorModel

    @State private var confirmDelete = false

    init(model: NotebookEditorModel) {
        self.model = model
    }

    var body: some View {
        HStack(spacing: 12) {
            if model.isRecording {
                recording
            } else {
                recordButton

                if model.isPlaybackActive {
                    playback
                } else if let page = model.currentPage, page.hasAudio {
                    ready(page)
                } else {
                    hint
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .confirmationDialog(
            "Delete this recording?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Recording", role: .destructive) {
                Task { await model.deleteRecording() }
            }
        }
    }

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
        .help(model.currentPage?.hasAudio == true ? "Record again" : "Record audio for this page")
        .accessibilityLabel(model.currentPage?.hasAudio == true ? "Record again" : "Record audio")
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

    private func ready(_ page: PageRef) -> some View {
        HStack(spacing: 10) {
            Button {
                Task { await model.startPlayback() }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play recording")

            Text(timeText(page.audioDuration ?? 0))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Menu {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Delete Recording", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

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
