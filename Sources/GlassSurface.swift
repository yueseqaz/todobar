// [INPUT]: 依赖 SwiftUI 与 AppKit 提供原生材质
// [OUTPUT]: 提供 GlassEffectView 与 glassSurface
// [POS]: Sources 中的所有浮层共用的玻璃表面
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import SwiftUI
import Foundation
import AppKit
import Combine
import Carbon
import UserNotifications

// MARK: - 玻璃材质（macOS 亚克力/毛玻璃观感）

/// 桥接 NSVisualEffectView，对窗口背后的桌面内容做实时模糊采样
struct GlassEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        if cornerRadius > 0 {
            let layer = CALayer()
            layer.cornerRadius = cornerRadius
            layer.masksToBounds = true
            view.layer = layer
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// 统一玻璃面板外观：实时模糊底 + 顶部高光渐变 + 玻璃描边
private struct GlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat
    var usesLiveBlur: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background {
                ZStack(alignment: .top) {
                    if usesLiveBlur {
                        GlassEffectView()
                    } else {
                        Rectangle().fill(.ultraThinMaterial)
                    }
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.white.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                }
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.42), Color.white.opacity(0.07), Color.white.opacity(0.2)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat, usesLiveBlur: Bool = true) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius, usesLiveBlur: usesLiveBlur))
    }
}
