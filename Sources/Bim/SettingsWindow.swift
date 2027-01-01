import AppKit
import SwiftUI

enum SettingsWindow {
    private static let window: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: SettingsView().environmentObject(Preferences.shared)))
        window.title = "bim 设置"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()

    static func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Text("通用") }
            KeyReference().tabItem { Text("键位") }
        }
        .padding()
        .frame(width: 560, height: 480)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        Form {
            Section {
                Toggle("停顿时显示编码提示", isOn: $preferences.showsHints)
                Toggle("中文标点", isOn: $preferences.usesFullWidthPunctuation)
            }
            Section("按键") {
                LabeledContent("常用字", value: "字母 字母")
                LabeledContent("其他字", value: "字母 控制键 字母")
                LabeledContent("控制键", value: "空格  ,  .  ;  '  /  [")
                LabeledContent("忘了编码", value: "Control-Shift-B, 然后输入全拼")
                LabeledContent("中英文切换", value: "Caps Lock, 需在系统设置中开启")
                LabeledContent("英文单词", value: "以大写字母开头, 到空格为止")
                LabeledContent("中英文标点切换", value: "Control-句号")
            }
        }
        .formStyle(.grouped)
    }
}

private struct KeyReference: View {
    private static let keys: [(key: String, initial: String, finals: String)] = [
        ("Q", "", "iu"), ("W", "", "ei"), ("E", "", "e"), ("R", "", "uan"), ("T", "", "ue"),
        ("Y", "", "un"), ("U", "sh", "u"), ("I", "ch", "i"), ("O", "", "uo o"), ("P", "", "ie"),
        ("A", "", "a"), ("S", "", "ong iong"), ("D", "", "ai"), ("F", "", "en"), ("G", "", "eng"),
        ("H", "", "ang"), ("J", "", "an"), ("K", "", "ing uai"), ("L", "", "iang uang"),
        ("Z", "", "ou"), ("X", "", "ia ua"), ("C", "", "ao"), ("V", "zh", "ui v"), ("B", "", "in"),
        ("N", "", "iao"), ("M", "", "ian"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 6) {
                row(0..<10)
                row(10..<19)
                row(19..<26)
            }
            .frame(maxWidth: .infinity)
            Text("每个音节的两键归这个音最常用的字, 例如 他 ta, 站 vj. 声母是第一键, 韵母是第二键, 蓝色是 zh ch sh.")
            Text("没有声母时先按韵母的首字母: 啊 aa, 爱 ai, 安 an, 昂 ah, 而 er.")
            Text("剩下的两键码优先给首键相同的高频字. 三键码的首尾两键尽量沿用读音, 中间的控制键没有含义.")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
    }

    private func row(_ range: Range<Int>) -> some View {
        HStack(spacing: 6) {
            ForEach(Self.keys[range], id: \.key) { key in
                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        Text(key.key).bold()
                        Text(key.initial).foregroundStyle(.blue)
                    }
                    Text(key.finals.replacingOccurrences(of: " ", with: "\n"))
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 44, height: 56)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}
