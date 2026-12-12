// v1.6.1: macOS 系统原生 NSSwitch 包装
//
// 原因：SwiftUI 的 .toggleStyle(.switch) 在某些 view hierarchy（嵌套 VStack + HStack）里
//       thumb（白色滑块）首次渲染时不会画出，要点击后才出现。改用原生 NSViewRepresentable 包裹
//       NSSwitch 来确保首次渲染稳定。
//
// 初次加入窗口后补一次布局，保留首次显示滑块的修复；普通更新交给 NSSwitch 自身动画。

import SwiftUI
import AppKit

struct SystemSwitchToggle: NSViewRepresentable {
    @Binding var isOn: Bool

    func makeNSView(context: Context) -> NSSwitch {
        let sw = NSSwitch()
        sw.target = context.coordinator
        sw.action = #selector(Coordinator.switchChanged(_:))
        sw.state = isOn ? .on : .off
        // 给个默认 frame，下一帧会被 updateNSView 修正
        sw.frame = NSRect(x: 0, y: 0, width: 38, height: 22)
        // 主线程下一轮：NSSwitch 已经被 SwiftUI 加到 view hierarchy 后强制 layout + display
        // 这是修首次 thumb 不显示的关键
        DispatchQueue.main.async {
            sw.frame = NSRect(x: 0, y: 0, width: 38, height: 22)
            sw.layoutSubtreeIfNeeded()
            sw.needsDisplay = true
        }
        return sw
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSwitch, context: Context) -> CGSize? {
        // 显式告诉 SwiftUI NSSwitch 的尺寸（38×22），避免 SwiftUI 用 0×0 layout
        return CGSize(width: 38, height: 22)
    }

    func updateNSView(_ nsView: NSSwitch, context: Context) {
        // 同步外部状态到原生控件
        let targetState: NSControl.StateValue = isOn ? .on : .off
        if nsView.state != targetState {
            nsView.state = targetState
        }
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject {
        var parent: SystemSwitchToggle
        init(parent: SystemSwitchToggle) {
            self.parent = parent
        }

        @objc func switchChanged(_ sender: NSSwitch) {
            parent.isOn = (sender.state == .on)
        }
    }
}
