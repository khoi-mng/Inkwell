import SwiftUI

struct ToolPalette: View {
    @Binding var tool: InkTool
    let canUndo: Bool
    let canRedo: Bool
    let onUndo: () -> Void
    let onRedo: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(InkTool.Kind.allCases) { kind in
                    Button {
                        tool.kind = kind
                    } label: {
                        Image(systemName: kind.systemImage)
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 38, height: 32)
                            .foregroundStyle(tool.kind == kind ? Color.accentColor : Color.primary)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(tool.kind == kind ? Color.accentColor.opacity(0.16) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.displayName)
                }

                Divider()
                    .frame(height: 24)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(InkPalette.colors.enumerated()), id: \.offset) { _, color in
                            Button {
                                tool.color = color
                                if tool.kind == .eraser { tool.kind = .pen }
                            } label: {
                                Circle()
                                    .fill(color)
                                    .frame(width: 22, height: 22)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: tool.color == color ? 3 : 0)
                                    }
                                    .overlay {
                                        Circle()
                                            .strokeBorder(Color.black.opacity(0.15), lineWidth: 1)
                                    }
                                    .scaleEffect(tool.color == color ? 1.12 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .frame(maxWidth: 260)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                Image(systemName: "lineweight")
                    .foregroundStyle(.secondary)

                Slider(value: widthBinding, in: 1...20)
                    .frame(maxWidth: 220)

                Spacer(minLength: 8)

                Button(action: onUndo) {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.borderless)
                .disabled(!canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .accessibilityLabel("Undo")

                Button(action: onRedo) {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(.borderless)
                .disabled(!canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .accessibilityLabel("Redo")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var widthBinding: Binding<Double> {
        Binding(
            get: { tool.activeWidth },
            set: { tool.activeWidth = $0 }
        )
    }
}
