# Phase 03 - Standalone macOS Input Method

## 目标

把 prototype 收敛为 Apple 支持的 standalone InputMethodKit app, 并提供安全, 可发现的安装和输入体验.

## 任务

- [x] 将 container 和 app extension 收敛为单一 `.app` target.
- [x] 删除 `.appex`, duplicate controller, empty UI tests 和 placeholder unit-test target.
- [x] 用单一 `AppDelegate` 强持有唯一 `IMKServer`.
- [x] 统一使用 `inputText(_:key:modifiers:client:)` 事件入口.
- [x] 修复 Backspace, Escape, Return, invalid input, modifier 和 focus lifecycle.
- [x] 正确使用 marked text selection 和 replacement ranges.
- [x] 提供按真实 next key 标记的 scrolling-grid candidate hints.
- [x] 删除所有 input-content logging.
- [x] 添加实际存在的 app 和 input-source icon.
- [x] 提供按需打开的设置窗口, 安装步骤和快速输入说明.
- [x] 设置 macOS 13 minimum target 和 Release Hardened Runtime.
- [x] 通过 clean Debug 和 Release unsigned builds.
- [ ] TODO: 安装到 `~/Library/Input Methods/` 后, 在 TextEdit, browser, Terminal 和多 client 场景做人工 smoke test. 这一步需要用户启用输入法并重新登录.

## 状态

实现和构建完成. 系统级人工安装验收保留为显式 TODO.
