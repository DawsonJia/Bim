# Phase 05 - Local Personalized Predictions

## 目标

在不改变确定编码语义的前提下, 提供只读的下一字教学提示, 并让排序长期适应用户自己的输入习惯.

## 任务

- [x] 实现稀疏 1/2 字 context personal language model.
- [x] 让个人证据平滑压过 cold-start prior, 并支持旧习惯衰减.
- [x] 限制 context, successor, weight 和 logical clock 的增长.
- [x] 从 pinned Rime Essay source 可复现生成单一 bundled prior.
- [x] 只持久化聚合 snapshot, 不保存完整句子.
- [x] 默认开启联想和本地学习, 支持关闭和清除.
- [x] 在 Application Support 使用 versioned JSON, atomic write, `0700` directory 和 `0600` file.
- [x] 让最近 32 个字符保留修正能力, 普通 Backspace 不学习被撤销字符.
- [x] 对 Undo, 选区替换和未知 context mismatch 使用保守 discard 语义.
- [x] 使用 read-only nonactivating `NSPanel` 显示完整编码, 不允许点击或快捷提交.
- [x] 让 passive association panel 和 composition candidate grid 保持互斥.
- [x] 按 input session 隔离 panel lifecycle, client identity 和 async generation.
- [x] 更新设置页, README, PRD 和隐私说明.
- [x] 通过 model regression tests, generator check, clean Debug 和 signed Release build.
- [x] 验证 Release Hardened Runtime, strict code signature, bundled resources 和 no `.appex`.
- [ ] TODO: 安装后在 TextEdit, browser, Terminal, 多 client 和垂直文本场景做人工 smoke test.
- [ ] TODO: 用真实长期输入评估 prior strength, decay 和 32 字 correction window.

## 状态

实现和自动验证完成. 系统级交互和长期质量评估保留为显式 TODO.
