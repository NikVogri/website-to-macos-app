// Draws the app icon: a browser window with a globe, on the standard macOS icon shape.
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.62, blue: 0.60), Color(red: 0.05, green: 0.34, blue: 0.42)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
            VStack(spacing: 0) {
                HStack(spacing: 20) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(.black.opacity(0.18)).frame(width: 30) }
                    Spacer()
                }
                .padding(.horizontal, 36).frame(height: 88).background(.black.opacity(0.06))
                Image(systemName: "globe").font(.system(size: 250, weight: .regular))
                    .foregroundStyle(Color(red: 0.05, green: 0.38, blue: 0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(.white).clipShape(.rect(cornerRadius: 56, style: .continuous))
            .frame(width: 560, height: 470)
        }
        .frame(width: 824, height: 824).frame(width: 1024, height: 1024)
    }
}

let folder = URL(filePath: CommandLine.arguments[1])
MainActor.assumeIsolated {
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: Icon())
            renderer.scale = Double(points * scale) / 1024
            let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
            try! png.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        }
    }
}
