import SwiftUI

// MARK: - iOS 26 全量液态玻璃支持层
//
// 所有原生 Liquid Glass API（glassEffect / GlassEffectContainer / glassEffectID /
// .buttonStyle(.glass) / .buttonStyle(.glassProminent)）都收拢在这里，
// 用 `#if compiler(>=6.2)` + `if #available(iOS 26.0, *)` 双重保护：
//   iOS 26+   -> 原生 Liquid Glass
//   iOS 16–25 -> 超薄毛玻璃材质 + 白色高光描边，同样通透
//   iOS 12–15 -> 不进入 SwiftUI，走 LegacyUI 的 UIKit + UIVisualEffectView

/// 动态氛围渐变背景：为液态玻璃的折射、着色与高光提供丰富底色
@available(iOS 16.0, *)
struct AmbientGlassBackground: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.03, green: 0.10, blue: 0.24),
                    Color(red: 0.05, green: 0.22, blue: 0.36),
                    Color(red: 0.04, green: 0.13, blue: 0.28),
                    Color(red: 0.02, green: 0.06, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 青色 / 靛蓝 / 翠绿 光晕
            Circle()
                .fill(Color(red: 0.0, green: 0.85, blue: 0.95).opacity(0.38))
                .frame(width: 340, height: 340)
                .blur(radius: 70)
                .offset(x: animate ? -110 : -60, y: animate ? -260 : -200)

            Circle()
                .fill(Color(red: 0.25, green: 0.35, blue: 1.0).opacity(0.40))
                .frame(width: 320, height: 320)
                .blur(radius: 80)
                .offset(x: animate ? 120 : 80, y: animate ? -40 : 60)

            Circle()
                .fill(Color(red: 0.10, green: 0.92, blue: 0.62).opacity(0.30))
                .frame(width: 300, height: 300)
                .blur(radius: 80)
                .offset(x: animate ? -90 : -30, y: animate ? 260 : 200)

            Circle()
                .fill(Color(red: 0.55, green: 0.30, blue: 0.95).opacity(0.26))
                .frame(width: 260, height: 260)
                .blur(radius: 70)
                .offset(x: animate ? 120 : 60, y: animate ? 330 : 280)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
    }
}

// MARK: - GlassEffectContainer wrapper

/// iOS 26+ 使用原生 GlassEffectContainer 让多个玻璃元素融合、形变；旧系统直接透传内容
@available(iOS 16.0, *)
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat?
    let content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Glass card / pill modifiers

@available(iOS 16.0, *)
extension View {
    /// 玻璃卡片（大圆角矩形）
    @ViewBuilder
    func cfstGlassCard(cornerRadius: CGFloat = 20, tint: Color = .clear, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                if tint == .clear {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                }
            } else {
                if tint == .clear {
                    self.glassEffect(.regular, in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            }
        } else {
            legacyGlass(shape: shape, tint: tint, interactive: interactive)
        }
        #else
        legacyGlass(shape: shape, tint: tint, interactive: interactive)
        #endif
    }

    /// 玻璃胶囊（药丸、徽标、筛选芯片）
    /// 注意：`interactive: true` 只用于“本身就是按钮”的独立玻璃视图（这种视图别放进 Button label）。
    /// 需要按钮时请直接用原生 `.cfstGlassButton` / `.cfstProminentButton`；
    /// 放在 Button label 里的玻璃背景请保持 `interactive: false`，否则 iOS 26 上
    /// 交互式玻璃自带的手势会抢走点击，按钮点不动。
    @ViewBuilder
    func cfstGlassPill(tint: Color = .clear, interactive: Bool = false) -> some View {
        let shape = Capsule()
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                if tint == .clear {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                }
            } else {
                if tint == .clear {
                    self.glassEffect(.regular, in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            }
        } else {
            legacyGlass(shape: shape, tint: tint, interactive: interactive)
        }
        #else
        legacyGlass(shape: shape, tint: tint, interactive: interactive)
        #endif
    }

    /// 玻璃圆形按钮底（图标按钮）
    /// 同 `cfstGlassPill`：默认非交互，避免在 Button label 内抢走点击。
    @ViewBuilder
    func cfstGlassCircle(tint: Color = .clear, interactive: Bool = false) -> some View {
        let shape = Circle()
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                if tint == .clear {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                }
            } else {
                if tint == .clear {
                    self.glassEffect(.regular, in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            }
        } else {
            legacyGlass(shape: shape, tint: tint, interactive: interactive)
        }
        #else
        legacyGlass(shape: shape, tint: tint, interactive: interactive)
        #endif
    }

    /// iOS 26+ 玻璃元素形变 ID（配合 GlassEffectContainer + Namespace 使用）
    @ViewBuilder
    func cfstGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// iOS 16–25 的毛玻璃降级：超薄材质 + 着色 + 白色高光描边
    @ViewBuilder
    private func legacyGlass<S: InsettableShape>(shape: S, tint: Color, interactive: Bool) -> some View {
        self
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if tint != .clear {
                        shape.fill(tint.opacity(0.35))
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.55), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.18), radius: interactive ? 8 : 5, x: 0, y: 3)
    }
}

// MARK: - Glass button styles

/// 主操作按钮：iOS 26+ 原生 .glassProminent，旧系统回退 .borderedProminent
@available(iOS 16.0, *)
struct CFSTGlassProminentButtonModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .tint(tint)
        } else {
            content
                .buttonStyle(.borderedProminent)
                .tint(tint)
        }
        #else
        content
            .buttonStyle(.borderedProminent)
            .tint(tint)
        #endif
    }
}

/// 次级操作按钮：iOS 26+ 原生 .glass，旧系统回退 .bordered
@available(iOS 16.0, *)
struct CFSTGlassButtonModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .tint(tint)
        } else {
            content
                .buttonStyle(.bordered)
                .tint(tint)
        }
        #else
        content
            .buttonStyle(.bordered)
            .tint(tint)
        #endif
    }
}

@available(iOS 16.0, *)
extension View {
    func cfstProminentButton(tint: Color) -> some View {
        modifier(CFSTGlassProminentButtonModifier(tint: tint))
    }

    func cfstGlassButton(tint: Color = .primary) -> some View {
        modifier(CFSTGlassButtonModifier(tint: tint))
    }
}
