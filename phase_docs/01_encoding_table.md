# Phase 01 - 编码表设计

## 目标

生成 4056 个常用汉字的确定型编码表, 并保证容量, 频率和小鹤锚点约束可以自动验证.

## 任务

- [x] 固定 CCL 2026-07-24 现代汉语字频快照和 SHA-256.
- [x] 验证 CSV schema, 唯一单 Han 字符, 降序计数和末尾合计.
- [x] 整理小鹤双拼 initial, final 和零声母映射.
- [x] 全局预留所有小鹤语义锚点, 再按字频填满 676 个 2 键编码.
- [x] 将其余 3380 字分配到 3 键层.
- [x] 填满 `26 x 26 x 6 = 4056` 个单字编码槽位.
- [x] 将 `ju/jv`, `qu/qv`, `xu/xv` 作为成对语义槽.
- [x] 收敛为单一 ordered JSON resource.
- [x] 添加字符, 编码, 容量和频率顺序 regression tests.
- [x] 直接按 CCL 前 4056 字重排开发版编码, 并同步重建冷启动联想.
- [ ] TODO: 正式发布前决定是否用 `通用规范汉字表` 过滤 CCL 原始排名.
- [ ] TODO: 在真实输入中人工审查高频前 200 字. 调整必须作为显式稳定映射迁移.

## 产出

- `bim-core/Sources/BimEngine/encoding_table.json`.
- `scripts/generate_encoding.py`.
- `scripts/check_y.py`.

## 状态

工程实现完成. 人工可用性评估保留为明确 TODO.
