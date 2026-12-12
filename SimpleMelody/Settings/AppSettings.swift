// 应用偏好设置（用 UserDefaults 持久化）

import Foundation
import Observation

/// 属性级观察：普通开关不会让只使用字号的应用根层和歌词编辑器刷新。
@Observable
final class AppSettings {
    static let shared = AppSettings()
    @ObservationIgnored private let defaults: UserDefaults

    /// 删除歌曲/段落/灵感前的确认弹窗（默认开）
    var confirmBeforeDelete: Bool {
        didSet {
            guard confirmBeforeDelete != oldValue else { return }
            defaults.set(confirmBeforeDelete, forKey: Key.confirmDelete)
        }
    }

    /// 启动时静默检查 GitHub 版本（默认开；新版本才弹窗）
    var autoCheckUpdates: Bool {
        didSet {
            guard autoCheckUpdates != oldValue else { return }
            defaults.set(autoCheckUpdates, forKey: Key.autoCheckUpdates)
        }
    }

    /// 歌词预览段落下方小字：笔记（默认）、译文或注音
    var previewCaptionSource: PreviewCaptionSource {
        didSet {
            guard previewCaptionSource != oldValue else { return }
            defaults.set(previewCaptionSource.rawValue, forKey: Key.previewCaption)
        }
    }

    /// 界面字号比例。1 为当前默认，滑块范围见 AppFontMetrics。
    var fontScale: Double {
        didSet {
            let clamped = Double(AppFontMetrics.clamp(CGFloat(fontScale)))
            if abs(fontScale - clamped) > 0.0001 {
                fontScale = clamped
                return
            }
            guard fontScale != oldValue else { return }
            defaults.set(clamped, forKey: Key.fontScale)
        }
    }

    private enum Key {
        static let confirmDelete = "app.settings.confirmBeforeDelete"
        static let autoCheckUpdates = "app.settings.autoCheckUpdates"
        static let previewCaption = "app.settings.previewCaptionSource"
        static let fontScale = "app.settings.fontScale"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 默认开。如果 UserDefaults 里有就用 UserDefaults 的值。
        if defaults.object(forKey: Key.confirmDelete) == nil {
            self.confirmBeforeDelete = true
        } else {
            self.confirmBeforeDelete = defaults.bool(forKey: Key.confirmDelete)
        }
        if defaults.object(forKey: Key.autoCheckUpdates) == nil {
            self.autoCheckUpdates = true
        } else {
            self.autoCheckUpdates = defaults.bool(forKey: Key.autoCheckUpdates)
        }
        if let raw = defaults.string(forKey: Key.previewCaption),
           let source = PreviewCaptionSource(rawValue: raw) {
            self.previewCaptionSource = source
        } else {
            self.previewCaptionSource = .notes
        }
        if defaults.object(forKey: Key.fontScale) == nil {
            self.fontScale = Double(AppFontMetrics.defaultScale)
        } else {
            self.fontScale = Double(AppFontMetrics.clamp(CGFloat(defaults.double(forKey: Key.fontScale))))
        }
    }
}
