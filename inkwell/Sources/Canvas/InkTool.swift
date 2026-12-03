import SwiftUI

struct InkTool: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case pen
        case highlighter
        case eraser

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .pen: return "Pen"
            case .highlighter: return "Highlighter"
            case .eraser: return "Eraser"
            }
        }

        var systemImage: String {
            switch self {
            case .pen: return "pencil.tip"
            case .highlighter: return "highlighter"
            case .eraser: return "eraser"
            }
        }
    }

    var kind: Kind = .pen
    var color: Color = .black
    var width: Double = 3
    var eraserWidth: Double = 24

    var activeWidth: Double {
        get { kind == .eraser ? eraserWidth : width }
        set {
            if kind == .eraser {
                eraserWidth = newValue
            } else {
                width = newValue
            }
        }
    }
}

enum InkPalette {
    static let colors: [Color] = [
        .black,
        Color(red: 0.35, green: 0.36, blue: 0.40),
        Color(red: 0.12, green: 0.35, blue: 0.86),
        Color(red: 0.00, green: 0.52, blue: 0.52),
        Color(red: 0.13, green: 0.60, blue: 0.30),
        Color(red: 0.95, green: 0.55, blue: 0.10),
        Color(red: 0.86, green: 0.15, blue: 0.15),
        Color(red: 0.55, green: 0.25, blue: 0.75)
    ]
}
