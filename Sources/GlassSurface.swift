// [INPUT]: 依赖 SwiftUI、AppKit 与无障碍显示偏好
// [OUTPUT]: 提供 GlassEffectView 与带静态噪点的 glassSurface
// [POS]: Sources 中的原生玻璃表面，统一模糊、纹理与边界
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit

/// AppKit 采样窗口背后的内容，并跟随系统外观和透明度偏好。
struct GlassEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = max(0, cornerRadius)
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = cornerRadius > 0
    }
}

/// 同一张中性灰度纹理在所有面板复用，不随刷新重新采样。
private enum GlassNoiseTexture {
    static let image: NSImage = {
        let pixelSize = 128
        let pointSize = NSSize(width: 64, height: 64)
        var seed: UInt32 = 0x544F444F
        let samples = (0..<(pixelSize * pixelSize)).map { _ -> UInt8 in
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return UInt8(truncatingIfNeeded: seed)
        }
        guard let provider = CGDataProvider(data: Data(samples) as CFData),
              let image = CGImage(
                width: pixelSize,
                height: pixelSize,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: pixelSize,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return NSImage(size: pointSize)
        }
        return NSImage(cgImage: image, size: pointSize)
    }()
}

private struct GlassNoiseView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(nsImage: GlassNoiseTexture.image)
            .resizable(resizingMode: .tile)
            .interpolation(.none)
            .blendMode(.softLight)
            .opacity(colorScheme == .dark ? 0.055 : 0.035)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 原生材质、静态中性噪点与细边界组成共享面板表面。
private struct GlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat
    var usesLiveBlur: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background {
                ZStack {
                    if reduceTransparency {
                        Color(nsColor: .windowBackgroundColor)
                    } else if usesLiveBlur {
                        GlassEffectView()
                    } else {
                        Rectangle().fill(.ultraThinMaterial)
                    }
                    if !reduceTransparency {
                        GlassNoiseView()
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.09), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat, usesLiveBlur: Bool = true) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius, usesLiveBlur: usesLiveBlur))
    }
}
