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

    /// iOS 16–25 的毛玻璃降级（无 Liquid Glass）：
    /// `.ultraThinMaterial` 基底 + 微妙着色/白霜 + 顶部弯月面内高光 + 方向性镜面描边 + 柔和双层阴影
    @ViewBuilder
    private func legacyGlass<S: InsettableShape>(shape: S, tint: Color, interactive: Bool) -> some View {
        let rimTint: Color = (tint == .clear) ? Color.cyan : tint
        self
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if tint == .clear {
                        shape.fill(Color.white.opacity(0.05))
                    } else {
                        shape.fill(tint.opacity(0.35))
                    }
                    // 内顶部高光：white 0.18 从顶部渐隐到 40% 高度，模拟玻璃弯月面的厚度与折射
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.18), location: 0.0),
                                .init(color: Color.white.opacity(0.0), location: 0.40)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            )
            .overlay(
                // 方向性镜面边缘：左上白 0.45 → 中部淡白 0.10 → 右下 tint/青色 0.22
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.45), location: 0.0),
                            .init(color: Color.white.opacity(0.10), location: 0.50),
                            .init(color: rimTint.opacity(0.22), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.26), radius: 12, x: 0, y: 6)
            .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
    }
}

// MARK: - Glass button styles

/// iOS 16–25 降级主按钮样式：发光渐变胶囊 + 顶部高光 + 镜面边 + 彩色柔光阴影 + 按压缩放 0.97
@available(iOS 16.0, *)
struct FrostedProminentButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        FrostedProminentButtonBody(configuration: configuration, tint: tint)
    }
}

@available(iOS 16.0, *)
private struct FrostedProminentButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isSmall = controlSize == .small
        configuration.label
            .foregroundStyle(.white)
            .padding(.vertical, isSmall ? 6 : 10)
            .padding(.horizontal, isSmall ? 10 : 14)
            .background(
                ZStack {
                    Capsule().fill(
                        LinearGradient(
                            colors: [tint, tint.opacity(0.72)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    Capsule().fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.34), location: 0.0),
                                .init(color: Color.white.opacity(0.0), location: 0.45)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.65), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
            )
            .clipShape(Capsule())
            .shadow(color: tint.opacity(isEnabled ? 0.38 : 0.0), radius: 10, x: 0, y: 5)
            .shadow(color: Color.black.opacity(0.22), radius: 4, x: 0, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// iOS 16–25 降级次级按钮样式：.ultraThinMaterial 胶囊 + 白色薄霜 + 方向性镜面边 + 按压缩放 0.97
@available(iOS 16.0, *)
struct FrostedGlassButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        FrostedGlassButtonBody(configuration: configuration, tint: tint)
    }
}

@available(iOS 16.0, *)
private struct FrostedGlassButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isSmall = controlSize == .small
        let rimTint: Color = (tint == Color.white) ? Color.white : tint
        configuration.label
            .foregroundStyle(.white)
            .padding(.vertical, isSmall ? 6 : 10)
            .padding(.horizontal, isSmall ? 10 : 14)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.16), location: 0.0),
                                .init(color: Color.white.opacity(0.0), location: 0.40)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.45), location: 0.0),
                                .init(color: Color.white.opacity(0.10), location: 0.50),
                                .init(color: rimTint.opacity(0.20), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
            )
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(0.20), radius: 8, x: 0, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// 主操作按钮：iOS 26+ 原生 .glassProminent；iOS 16–25 使用自定义磨砂渐变胶囊样式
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
                .buttonStyle(FrostedProminentButtonStyle(tint: tint))
        }
        #else
        content
            .buttonStyle(FrostedProminentButtonStyle(tint: tint))
        #endif
    }
}

/// 次级操作按钮：iOS 26+ 原生 .glass；iOS 16–25 使用自定义磨砂材质胶囊样式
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
                .buttonStyle(FrostedGlassButtonStyle(tint: tint))
        }
        #else
        content
            .buttonStyle(FrostedGlassButtonStyle(tint: tint))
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
