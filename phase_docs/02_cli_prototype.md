# Phase 02 — CLI 原型

## 目标
用 Swift Package Manager 实现 bim 核心引擎 + 命令行交互，验证状态机和编码表可用。

## 任务

- [ ] 创建 Swift Package（`bim-core`），包含：
  - 状态机：Initial → AfterFirstKey → AfterControl（3键模式）
  - 加载 encoding_table.json
  - 候选提示逻辑（输入第一键后列出候选字及第二键）
- [ ] CLI 可执行目标：逐键响应，实时显示候选和已确认的字
- [ ] 验证场景：2键出字、3键出字、标点直出、连续输入
- [ ] 人工检查高频前 200 字编码是否顺手

## 状态
进行中
