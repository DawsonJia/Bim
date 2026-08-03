import AppKit
import SwiftUI

struct ContentView: View {
    @AppStorage(PersonalizationSettings.enabledKey)
    private var personalizedPredictionsEnabled = true
    @AppStorage(PersonalizationSettings.predictionLimitKey)
    private var predictionLimit = PersonalizationSettings.defaultPredictionLimit
    @State private var showsClearConfirmation = false
    @State private var showsClearFailure = false

    static var isInstalled: Bool {
        let bundlePath = Bundle.main.bundleURL.standardizedFileURL.path
        let userInputMethodsPath =
            FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods", isDirectory: true)
            .standardizedFileURL.path + "/"
        return bundlePath.hasPrefix(userInputMethodsPath)
            || bundlePath.hasPrefix("/Library/Input Methods/")
    }

    var body: some View {
        ScrollView {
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

                    setupStep(1, "开发测试时, 在项目根目录运行 ./scripts/install-dev.sh.")
                    setupStep(2, "脚本会完整替换旧 bundle, 注册输入源并刷新系统服务, 无需退出登录.")
                    setupStep(3, "从输入法菜单切换到 bim. 若菜单中没有, 再到键盘设置中添加.")
                    setupStep(4, "在 TextEdit 输入 ha, 应得到 哈.")
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("开始输入")
                        .font(.title2.bold())

                    setupStep(1, "先按一个字母. 提示条会结合前文显示最相关的下一键及其确定字符.")
                    setupStep(2, "按提示的第二个字母直接出字, 不需要空格确认.")
                    setupStep(3, "扩展字符使用 字母 + 空格或 , . ; ' + 字母 的三键编码.")

                    Text("例如: ha -> 哈, de -> 的, ju -> 具, jv -> 据. 空闲状态下的控制符会原样输出.")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("快速查字和中英文切换")
                        .font(.title2.bold())

                    setupStep(1, "遇到不会打的字时按 Control-Shift-B. bim 会自动切到上次查字所用的中文输入法, 输入目标汉字后实时显示编码.")
                    setupStep(2, "再次按 Control-Shift-B, 按 Escape, 点返回按钮或标题栏关闭按钮即可返回原来的输入位置和输入源.")
                    setupStep(3, "在系统键盘设置中开启 Caps Lock 切换后, 短按 Caps Lock 可在 bim 与 ABC 或上次使用的拉丁输入源之间切换.")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("提示和联想")
                        .font(.title2.bold())

                    Toggle("联想提示和本地学习", isOn: $personalizedPredictionsEnabled)
                        .onChange(of: personalizedPredictionsEnabled) { _ in
                            PersonalizationSettings.notifyChange()
                        }

                    Stepper(
                        "每次显示 \(predictionLimit) 个提示",
                        value: $predictionLimit,
                        in: PersonalizationSettings.predictionLimitRange
                    )
                    .onChange(of: predictionLimit) { _ in
                        PersonalizationSettings.notifyChange()
                    }

                    Text("提交汉字后显示可能的下一字; 输入编码前缀后, 同一提示条会缩小到匹配编码. 提示不能点击或直接上屏, 请按编码自己输入.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Text("关闭后停止上下文联想和学习; 编码前缀提示仍按固定字频显示. 已有计数会保留到手动清除.")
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
                        "默认开启. bim 只读取光标前最多 4 个受支持汉字, 在本机保存下一字的聚合计数. 不保存完整句子, 不上传.",
                        systemImage: "hand.raised.fill"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("不要手动合并覆盖旧 bundle. 开发更新请重复运行 install-dev.sh, 让安装路径和系统注册保持一致.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
        }
        .frame(width: 600, height: 760)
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
        guard
            let keyboardSettings = URL(
                string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
            )
        else {
            return
        }
        if !NSWorkspace.shared.open(keyboardSettings) {
            NSSound.beep()
        }
    }
}
