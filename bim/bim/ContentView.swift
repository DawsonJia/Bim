import AppKit
import SwiftUI

struct ContentView: View {
    @AppStorage(PersonalizationSettings.enabledKey)
    private var personalizedPredictionsEnabled = true
    @State private var showsClearConfirmation = false
    @State private var showsClearFailure = false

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

                setupStep(1, "先移除旧输入源和旧 bim.app, 再将新版放入 ~/Library/Input Methods/. 不要合并覆盖 bundle.")
                setupStep(2, "退出登录并重新登录 macOS, 让系统发现新的输入法.")
                setupStep(3, "打开 系统设置 > 键盘 > 文本输入 > 编辑, 添加简体中文下的 bim.")
                setupStep(4, "切换到 bim, 在 TextEdit 输入 ha, 应得到 哈.")
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("开始输入")
                    .font(.title2.bold())

                setupStep(1, "先按一个字母. 候选窗口会显示每个下一键及其确定字符.")
                setupStep(2, "按提示的第二个字母直接出字, 不需要空格确认.")
                setupStep(3, "扩展字符使用 字母 + 空格或 , . ; ' + 字母 的三键编码.")

                Text("例如: ha -> 哈, de -> 的, ju -> 具, jv -> 据. 空闲状态下的控制符会原样输出.")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("联想学习")
                    .font(.title2.bold())

                Toggle("联想提示和本地学习", isOn: $personalizedPredictionsEnabled)
                    .onChange(of: personalizedPredictionsEnabled) { _ in
                        PersonalizationSettings.notifyChange()
                    }

                Text("提交汉字后, 光标旁最多显示 5 个下一字及完整编码. 提示不能点击或直接上屏, 请按编码自己输入.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Text("关闭后停止提示和学习, 已有计数会保留到手动清除.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("清除本地学习数据...") {
                        showsClearConfirmation = true
                    }
                }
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
                    "默认开启. bim 只读取光标前最多 2 个受支持汉字, 在本机保存下一字的聚合计数. 不保存完整句子, 不上传.",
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
        .alert("清除本地学习数据?", isPresented: $showsClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                if !PersonalizationStore.shared.clear() {
                    DispatchQueue.main.async {
                        showsClearFailure = true
                    }
                }
            }
        } message: {
            Text("这个操作会删除 bim 保存的个人下一字计数. 内置的冷启动提示不会被删除.")
        }
        .alert("无法清除本地学习数据", isPresented: $showsClearFailure) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请检查 Application Support 的磁盘空间和文件权限, 然后重试.")
        }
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
