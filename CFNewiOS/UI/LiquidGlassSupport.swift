import SwiftUI

// MARK: - 自适应玻璃表面色（浅色 = 清透霜白卡 + 深墨描边；深色 = 深色玻璃 + 白色高光）
private enum CFGlassSurface {
    static let frost = Color.adaptive(light: 0xFFFFFF, lightAlpha: 0.68, dark: 0xFFFFFF, darkAlpha: 0.05)
    static let tintedBase = Color.adaptive(light: 0xFFFFFF, lightAlpha: 0.50, dark: 0x000000, darkAlpha: 0)
    static let topHighlight = Color.adaptive(light: 0xFFFFFF, lightAlpha: 0.55, dark: 0xFFFFFF, darkAlpha: 0.18)
    static let topHighlightClear = Color.adaptive(light: 0xFFFFFF, lightAlpha: 0, dark: 0xFFFFFF, darkAlpha: 0)
    static let strokeTop = Color.adaptive(light: 0xFFFFFF, lightAlpha: 0.95, dark: 0xFFFFFF, darkAlpha: 0.45)
    static let strokeMid = Color.adaptive(light: 0x141C30, lightAlpha: 0.12, dark: 0xFFFFFF, darkAlpha: 0.10)
    static let shadow = Color.adaptive(light: 0x141C30, lightAlpha: 0.14, dark: 0x000000, darkAlpha: 0.26)
    static let shadowSoft = Color.adaptive(light: 0x141C30, lightAlpha: 0.08, dark: 0x000000, darkAlpha: 0.12)
    static let label = Color.adaptive(light: 0x141C30, dark: 0xF5F7FF)
}

// MARK: - iOS 26 液态玻璃支持层
//
// 所有原生 Liquid Glass API（glassEffect / GlassEffectContainer / glassEffectID /
// .buttonStyle(.glass) / .buttonStyle(.glassProminent)）都收拢在这里，
// 用 `#if compiler(>=6.2)` + `if #available(iOS 26.0, *)` 双重保护：
//   iOS 26+   -> 原生 Liquid Glass
//   iOS 15–25 -> 超薄毛玻璃材质 + 顶部弯月面高光 + 方向性镜面描边（Dopamine / TrollStore 设备）
//
// 约定（v1.2.1 修复的经验）：**绝不把 interactive: true 的玻璃放进 Button label 里**，
// 交互式玻璃的手势会抢走点击；按钮本身用 `.cfnewProminentButton` / `.cfnewGlassButton`。

/// iOS 26+ 使用原生 GlassEffectContainer 让多个玻璃元素融合、形变；旧系统直接透传内容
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

extension View {
    /// 玻璃卡片（大圆角矩形）
    @ViewBuilder
    func cfnewGlassCard(cornerRadius: CGFloat = 20, tint: Color = .clear, interactive: Bool = false) -> some View {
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
            legacyGlass(shape: shape, tint: tint)
        }
        #else
        legacyGlass(shape: shape, tint: tint)
        #endif
    }

    /// 玻璃胶囊（药丸、徽标、筛选芯片）
    @ViewBuilder
    func cfnewGlassPill(tint: Color = .clear, interactive: Bool = false) -> some View {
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
            legacyGlass(shape: shape, tint: tint)
        }
        #else
        legacyGlass(shape: shape, tint: tint)
        #endif
    }

    /// 玻璃圆形按钮底（图标按钮）
    @ViewBuilder
    func cfnewGlassCircle(tint: Color = .clear, interactive: Bool = false) -> some View {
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
            legacyGlass(shape: shape, tint: tint)
        }
        #else
        legacyGlass(shape: shape, tint: tint)
        #endif
    }

    /// iOS 26+ 玻璃元素形变 ID（配合 GlassEffectContainer + Namespace 使用）
    @ViewBuilder
    func cfnewGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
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

    /// iOS 15–25 的毛玻璃降级（无 Liquid Glass）：
    /// `.ultraThinMaterial` 基底 + 微妙着色/白霜 + 顶部弯月面内高光 + 方向性镜面描边 + 柔和双层阴影
    @ViewBuilder
    private func legacyGlass<S: InsettableShape>(shape: S, tint: Color) -> some View {
        let rimTint: Color = (tint == .clear) ? Color.cyan : tint
        self
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if tint == .clear {
                        shape.fill(CFGlassSurface.frost)
                    } else {
                        shape.fill(CFGlassSurface.tintedBase)
                        shape.fill(tint.opacity(0.42))
                    }
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: CFGlassSurface.topHighlight, location: 0.0),
                                .init(color: CFGlassSurface.topHighlightClear, location: 0.38)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: CFGlassSurface.strokeTop, location: 0.0),
                            .init(color: CFGlassSurface.strokeMid, location: 0.50),
                            .init(color: rimTint.opacity(0.26), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
            .clipShape(shape)
            .shadow(color: CFGlassSurface.shadow, radius: 12, x: 0, y: 6)
            .shadow(color: CFGlassSurface.shadowSoft, radius: 2, x: 0, y: 1)
    }
}

// MARK: - Glass button styles

/// iOS 15–25 降级主按钮样式：发光渐变胶囊 + 顶部高光 + 镜面边 + 彩色柔光阴影 + 按压缩放 0.97
struct FrostedProminentButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        FrostedProminentButtonBody(configuration: configuration, tint: tint)
    }
}

private struct FrostedProminentButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .foregroundColor(.white)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(
                ZStack {
                    // 实心饱和主色底：白字对主色保持 ≥ 4.5:1（不再用 opacity 渐隐把底变浅）
                    Capsule().fill(tint)
                    Capsule().fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.14), location: 0.0),
                                .init(color: Color.white.opacity(0.0), location: 0.36),
                                .init(color: Color.black.opacity(0.0), location: 0.60),
                                .init(color: Color.black.opacity(0.14), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
            )
            .clipShape(Capsule())
            .shadow(color: tint.opacity(isEnabled ? 0.32 : 0.0), radius: 10, x: 0, y: 5)
            .shadow(color: Color.black.opacity(0.18), radius: 4, x: 0, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// iOS 15–25 降级次级按钮样式：.ultraThinMaterial 胶囊 + 白色薄霜 + 方向性镜面边 + 按压缩放 0.97
struct FrostedGlassButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        FrostedGlassButtonBody(configuration: configuration, tint: tint)
    }
}

private struct FrostedGlassButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let rimTint: Color = (tint == Color.white) ? Color.cyan : tint
        configuration.label
            .foregroundColor(CFGlassSurface.label)
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color.adaptive(light: 0xFFFFFF, lightAlpha: 0.64, dark: 0xFFFFFF, darkAlpha: 0.07))
                    Capsule().fill(
                        LinearGradient(
                            stops: [
                                .init(color: CFGlassSurface.topHighlight, location: 0.0),
                                .init(color: CFGlassSurface.topHighlightClear, location: 0.38)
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
                                .init(color: CFGlassSurface.strokeTop, location: 0.0),
                                .init(color: CFGlassSurface.strokeMid, location: 0.50),
                                .init(color: rimTint.opacity(0.26), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
            )
            .clipShape(Capsule())
            .shadow(color: CFGlassSurface.shadow, radius: 8, x: 0, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// 主操作按钮：iOS 26+ 原生 .glassProminent；iOS 15–25 使用自定义磨砂渐变胶囊样式
struct CFNewGlassProminentButtonModifier: ViewModifier {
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

/// 次级操作按钮：iOS 26+ 原生 .glass；iOS 15–25 使用自定义磨砂材质胶囊样式
struct CFNewGlassButtonModifier: ViewModifier {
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

extension View {
    func cfnewProminentButton(tint: Color) -> some View {
        modifier(CFNewGlassProminentButtonModifier(tint: tint))
    }

    func cfnewGlassButton(tint: Color = .primary) -> some View {
        modifier(CFNewGlassButtonModifier(tint: tint))
    }
}
