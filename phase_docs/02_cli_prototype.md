# Phase 02 - CLI 原型

## 目标

用 Swift Package Manager 验证共享 engine, 编码状态机和逐键输入行为.

## 任务

- [x] 创建 `BimEngine` library 和 `BimCore` executable.
- [x] 加载 canonical encoding resource.
- [x] 实现 Initial, AfterFirstKey 和 AfterControl 状态.
- [x] 显示按频率排列的下一键提示.
- [x] 支持 2 键, 3 键, literal fallback 和连续输入.
- [x] 支持 state-aware Backspace 和 standalone Escape.
- [x] 正确设置并恢复 terminal noncanonical mode.
- [x] 关闭 signal 和 software flow-control interception.
- [x] 正确解码 UTF-8 input.
- [x] 整体识别并忽略 CSI/SS3 导航序列, 不吞 pending input.
- [x] 用 PTY 验证 valid, invalid, Unicode, Ctrl+C 和方向键边界.
- [x] 用 clean scratch 运行 engine regression tests.

## 状态

完成.
