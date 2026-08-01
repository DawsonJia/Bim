# Phase 04 - Engine and Encoding Quality

## 目标

让 engine, canonical data, generator 和两个 consumer 共享一套确定且不可丢字的语义.

## 任务

- [x] 定义单一 canonical ordered encoding resource.
- [x] 在 allocation 前清洗并验证 frequency data.
- [x] 让最小按键目标优先于 anchor reservation.
- [x] 统一 `ju/jv`, `qu/qv`, `xu/xv` 双槽规则.
- [x] 保留 frequency order in candidate hints.
- [x] 让 engine 直接返回完整 `.literal(String)` fallback.
- [x] 消除 CLI 和 InputMethodKit controller 各自重建 raw code 的平行逻辑.
- [x] 修复 terminal mode, UTF-8, escape sequence 和 restore lifecycle.
- [x] 添加 engine, encoding 和 consumer-boundary regression checks.
- [x] 验证联网和 pinned local source 重生成 byte-for-byte 相同.

## 状态

完成.
