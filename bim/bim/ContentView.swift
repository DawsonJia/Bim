import AppKit
import SwiftUI

struct ContentView: View {
    static var isInstalled: Bool {
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        let userInputMethodsPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods", isDirectory: true)
            .standardizedFileURL.path + "/"
        return bundlePath.hasPrefix(userInputMethodsPath)
            || bundlePath.hasPrefix("/Library/Input Methods/")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "keyboard")
                    .font(.system(size: 34))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("bim")
                        .font(.largeTitle.bold())
                    Text("确定, 快速的双键中文输入法")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label(
                    Self.isInstalled ? "已安装" : "尚未安装",
                    systemImage: Self.isInstalled ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                )
                .foregroundStyle(Self.isInstalled ? Color.green : Color.orange)
            }

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                Text("安装并启用")
                    .font(.title2.bold())

                setupStep(1, "将 bim.app 放入 ~/Library/Input Methods/ 文件夹.")
                setupStep(2, "退出登录并重新登录 macOS, 让系统发现新的输入法.")
                setupStep(3, "打开 系统设置 > 键盘 > 文本输入 > 编辑, 添加简体中文下的 bim.")
                setupStep(4, "从菜单栏的输入法菜单切换到 bim, 然后即可开始输入.")
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("开始输入")
                    .font(.title2.bold())

                setupStep(1, "先按一个字母. 候选窗口会显示每个下一键及其确定字符.")
                setupStep(2, "按提示的第二个字母直接出字, 不需要空格确认.")
                setupStep(3, "扩展字符使用 字母 + 空格或 , . ; ' + 字母 的三键编码.")

                Text("例如: de -> 的, ju -> 具, jv -> 据. 空闲状态下的控制符会原样输出.")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button("打开 Input Methods 文件夹") {
                    openInputMethodsDirectory()
                }
                Button("打开键盘设置") {
                    openKeyboardSettings()
                }
                Button("在 Finder 中显示 bim") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            }

            GroupBox {
                Label(
                    "bim 不记录或上传按键与输入内容. 输入只在当前应用的组合区内处理.",
                    systemImage: "hand.raised.fill"
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("更新应用后如果输入法没有立即生效, 请再次退出登录并重新登录.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(width: 600)
    }

    private func setupStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(.tint, in: Circle())
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func openInputMethodsDirectory() {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(directory)
        } catch {
            NSSound.beep()
        }
    }

    private func openKeyboardSettings() {
        guard let keyboardSettings = URL(
            string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        ) else {
            return
        }
        if !NSWorkspace.shared.open(keyboardSettings) {
            NSSound.beep()
        }
    }
}
