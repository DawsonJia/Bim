# bim

bim 是一个面向 macOS 的确定型中文输入法. 每个字符都有唯一编码, 输入 2 个或 3 个键后直接出字, 不需要从同音候选中选择.

当前版本是一个 standalone InputMethodKit app, 支持 macOS 13 及以上系统. 它覆盖 3500 个常用汉字, 提供下一键提示, 并包含一个可独立测试的 Swift engine 和终端原型.

## 输入方法

- 2 键层: `字母 + 字母`, 共 676 个编码. 频率最高的 676 个字符全部位于这一层.
- 3 键层: `字母 + 控制符 + 字母`. 控制符为 `space`, `,`, `.`, `;`, `'`.
- 空闲状态下, 这些控制符原样输出.
- 首键后, 候选窗口显示下一键和对应字符. 它是学习提示, 每个完整编码仍然只有一个确定结果.

示例:

```text
de -> 的
ju -> 具
jv -> 据
qu -> 去
qv -> 区
```

`ju/jv`, `qu/qv`, `xu/xv` 是有意保留的双槽. `u` 分配给该音节在固定频率表中的最高频字符, `v` 分配给次高频字符.

组合期间的行为:

- `Backspace` 删除一层未提交编码, 不删除已经提交的正文.
- `Escape` 取消当前组合.
- `Return` 提交尚未完成的原始编码, 不额外插入换行.
- 无映射或被其他键打断的编码按原文提交, 不吞键.
- `Command`, `Control`, `Option` 组合键不参与编码.

## 构建和测试

Engine 和 CLI 使用 Swift Package Manager:

```sh
cd bim-core
swift test
swift run BimCore
```

构建 macOS app:

```sh
xcodebuild \
  -project bim/bim.xcodeproj \
  -scheme bim \
  -configuration Release \
  -derivedDataPath /tmp/bim-derived \
  build
```

产物位于 `/tmp/bim-derived/Build/Products/Release/bim.app`. 若只需要无签名的编译检查, 可追加 `CODE_SIGNING_ALLOWED=NO`.

## 本地安装

1. 如果曾安装旧的 prototype, 先在 Finder 中把旧 `bim.app` 移到废纸篓. 不要把新 bundle 合并覆盖到旧 bundle, 否则已删除的 `.appex` 可能残留.
2. 将新构建的 `bim.app` 放入 `~/Library/Input Methods/`.
3. 退出登录并重新登录 macOS.
4. 打开 `系统设置 > 键盘 > 文本输入 > 编辑`, 在简体中文下添加 bim.
5. 从菜单栏切换到 bim. 输入法菜单中的 `bim 设置...` 可以再次打开使用说明.

正式分发应把 app 安装到 `/Library/Input Methods/`, 使用 Developer ID 签名的 `.pkg`, 并完成 notarization. macOS 不支持把第三方输入法作为 app extension 或通过 Mac App Store 分发. 参见 [Apple QA1810](https://developer.apple.com/library/archive/qa/qa1810/_index.html) 和 [Apple DTS 说明](https://developer.apple.com/forums/thread/134115).

## 编码表

唯一权威数据是 [encoding_table.json](bim-core/Sources/BimEngine/encoding_table.json). 它是按字符频率排序的 JSON array. `encoding`, `lookup` 和候选索引都由 engine 在加载时派生, 仓库中没有第二份 lookup 真源.

生成器固定了上游 commit, CSV SHA-256 和 `pypinyin==0.55.0`:

```sh
uv run scripts/generate_encoding.py --check
uv run scripts/generate_encoding.py
```

生成结果包含:

- 3500 个唯一 Han 字符.
- 676 个 2 键编码.
- 2824 个 3 键编码.
- 556 个保留槽位.

已经发布的字符编码属于用户记忆的一部分. 更新频率源或分配规则时, 必须把编码迁移视为显式的产品变更, 不能在普通构建中漂移.

## 隐私

输入法运行时不记录或上传按键, marked text 或 committed text. 运行时只使用本地 bundle 中的编码表, 没有网络请求. OSLog 仅记录不含输入内容的生命周期事件.

开发时运行生成器会下载固定版本的公开频率 CSV, 这与输入法运行时完全分离.

## 项目结构

- `bim/`: standalone macOS InputMethodKit app.
- `bim-core/`: `BimEngine` library, CLI 和 regression tests.
- `scripts/`: 可复现的编码生成和检查工具.
- `phase_docs/`: 各阶段目标, 决策和验收状态.
- `prd.txt`: 编码空间和分配策略的详细设计.

## 当前边界

- 当前只支持 macOS, 不包含 iOS keyboard extension.
- 词组和 `[` 生僻字 escape layer 尚未实现. 现有 556 个空槽位为未来扩展保留.
- TODO: 在真实日常输入中人工评估高频前 200 字, 再以显式版本迁移方式调整不顺手的稳定映射.
