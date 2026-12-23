import UIKit

/// iOS 12–15 传统 UIKit 界面的配色与通用控件工厂（不使用任何 iOS 13+ 专属 API）
enum LegacyTheme {
    static let background = UIColor(red: 0.05, green: 0.11, blue: 0.22, alpha: 1.0)
    static let backgroundDeep = UIColor(red: 0.02, green: 0.06, blue: 0.16, alpha: 1.0)
    static let card = UIColor(red: 0.10, green: 0.21, blue: 0.36, alpha: 0.80)
    static let border = UIColor.white.withAlphaComponent(0.20)
    static let textPrimary = UIColor.white
    static let textSecondary = UIColor.white.withAlphaComponent(0.68)
    static let accent = UIColor(red: 0.05, green: 0.78, blue: 0.96, alpha: 1.0)
    static let green = UIColor(red: 0.22, green: 0.88, blue: 0.55, alpha: 1.0)
    static let orange = UIColor(red: 1.0, green: 0.68, blue: 0.22, alpha: 1.0)
    static let red = UIColor(red: 1.0, green: 0.36, blue: 0.36, alpha: 1.0)
    static let purple = UIColor(red: 0.68, green: 0.48, blue: 1.0, alpha: 1.0)

    static func monoFont(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        return UIFont(name: "Menlo-Regular", size: size) ?? UIFont.systemFont(ofSize: size, weight: weight)
    }

    /// 深色毛玻璃卡片（iOS 8+ UIVisualEffectView）
    static func makeGlassCard(cornerRadius: CGFloat = 18) -> UIVisualEffectView {
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = cornerRadius
        blur.layer.masksToBounds = true
        blur.layer.borderWidth = 1
        blur.layer.borderColor = border.cgColor
        blur.backgroundColor = card.withAlphaComponent(0.35)
        return blur
    }

    /// 胶囊风格按钮
    static func stylePillButton(_ button: UIButton, selected: Bool = false, tint: UIColor? = nil) {
        let color = tint ?? accent
        button.layer.cornerRadius = 16
        button.layer.masksToBounds = true
        button.backgroundColor = selected ? color.withAlphaComponent(0.55) : UIColor.white.withAlphaComponent(0.10)
        button.layer.borderWidth = 1
        button.layer.borderColor = (selected ? color : UIColor.white.withAlphaComponent(0.24)).cgColor
        button.setTitleColor(UIColor.white, for: .normal)
        button.setTitleColor(UIColor.white.withAlphaComponent(0.4), for: .disabled)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
    }

    static func stylePrimaryButton(_ button: UIButton, color: UIColor) {
        button.layer.cornerRadius = 14
        button.layer.masksToBounds = true
        button.backgroundColor = color
        button.setTitleColor(UIColor.white, for: .normal)
        button.setTitleColor(UIColor.white.withAlphaComponent(0.5), for: .disabled)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
    }

    static func styleCardButton(_ button: UIButton) {
        button.layer.cornerRadius = 12
        button.layer.masksToBounds = true
        button.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
        button.setTitleColor(UIColor.white, for: .normal)
        button.setTitleColor(UIColor.white.withAlphaComponent(0.4), for: .disabled)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
    }

    static func configureNavigationBar(_ navBar: UINavigationBar) {
        navBar.tintColor = accent
        navBar.barStyle = .black
        navBar.isTranslucent = true
        navBar.titleTextAttributes = [
            NSAttributedString.Key.foregroundColor: UIColor.white,
            NSAttributedString.Key.font: UIFont.systemFont(ofSize: 17, weight: .semibold)
        ]
    }
}

/// 深蓝渐变背景视图
final class LegacyGradientView: UIView {
    override class var layerClass: AnyClass {
        return CAGradientLayer.self
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        if let gradient = layer as? CAGradientLayer {
            gradient.colors = [LegacyTheme.background.cgColor, LegacyTheme.backgroundDeep.cgColor]
            gradient.startPoint = CGPoint(x: 0.0, y: 0.0)
            gradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        }
        backgroundColor = LegacyTheme.background
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
