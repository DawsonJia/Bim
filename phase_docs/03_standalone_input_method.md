# Phase 03 - Standalone macOS Input Method

## 目标

把 prototype 收敛为 Apple 支持的 standalone InputMethodKit app, 并提供安全, 可发现的安装和输入体验.

## 任务

- [x] 将 container 和 app extension 收敛为单一 `.app` target.
- [x] 删除 `.appex`, duplicate controller, empty UI tests 和 placeholder unit-test target.
- [x] 用单一 `AppDelegate` 强持有唯一 `IMKServer`.
- [x] 在无 storyboard/nib 的程序入口中显式安装 `NSApp.delegate`, 确保 lifecycle callback 会创建 server.
- [x] 使用 macOS 接受的独立 IMK connection name, 并让 plist 与 runtime 共享同一个配置值.
- [x] 统一使用 `inputText(_:key:modifiers:client:)` 事件入口.
- [x] 修复 Backspace, Escape, Return, invalid input, modifier 和 focus lifecycle.
- [x] 正确使用 marked text selection 和 replacement ranges.
- [x] 提供按真实 next key 标记的 scrolling-grid candidate hints.
- [x] 删除所有 input-content logging.
- [x] 统一所有 input-source 和 bundle fallback 使用同一个 16 pt 双分辨率图标, 并为 input mode 提供本地化名称.
- [x] 提供按需打开的设置窗口, 安装步骤和快速输入说明.
- [x] 提供可回滚的开发安装脚本, 只注册最终安装路径并在刷新 TIS 服务后验证 IMK connection.
- [x] 设置 macOS 13 minimum target 和 Release Hardened Runtime.
- [x] 通过 engine tests, plist/resource 检查和 clean signed Release build.
- [ ] TODO: 安装到 `~/Library/Input Methods/` 后, 在 TextEdit, browser, Terminal 和多 client 场景做人工 smoke test. 首次安装需要用户在键盘设置中显式添加一次, 但不需要重新登录.
- [ ] TODO: 添加走完整 TIS 和 InputMethodKit 链路的自动化 integration smoke.

## 状态

实现, bundle metadata 和构建验收完成. 系统级人工安装验收保留为显式 TODO.
