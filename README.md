# bim

bim 是一个面向 macOS 的确定型中文输入法. 每个字符都有唯一编码, 输入 2 个或 3 个键后直接出字, 不需要从同音候选中选择.

当前版本是一个 standalone InputMethodKit app, 支持 macOS 13 及以上系统. 它覆盖 4056 个常用汉字, 提供下一键提示和本地个性化联想, 并包含一个可独立测试的 Swift engine 和终端原型.

## 输入方法

- 2 键层: `字母 + 字母`, 共 676 个编码. 所有有效小鹤音节码先分配给同音字, 剩余槽位再按字频补齐.
- 3 键层: `字母 + 控制符 + 字母`. 控制符为 `space`, `,`, `.`, `;`, `'`, 槽位分配优先级依次为 `;`, `space`, `'`, `,`, `.`.
- 空闲状态下, 这些控制符原样输出.
- 汉字提交后, 光标旁会短暂显示可能的下一字及其完整编码. 输入首键或控制键后, 同一提示条会把候选缩小到匹配当前编码前缀的字符, 并继续按前文相关度排序.
- 两种提示默认都显示 10 个, 可在设置中选择 1 到 10 个. 提示不能点击或直接上屏, 每个完整编码仍然只有一个确定结果.

示例:

```text
de -> 的
ha -> 哈
he -> 和
hi -> 合
ju -> 据
jv -> 具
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

## 快速查字和中英文切换

遇到提示中没有的字时, 按 `Control-Shift-B` 打开 `查找 bim 编码` 窗口. bim 会自动切换到上次用于查字的已启用中文输入法; 首次使用且只有一个可选中文输入法时直接使用它, 有多个时从系统输入菜单手动选择一次即可. 输入或粘贴一个或多个汉字后, 窗口会实时显示每个字的确定编码. 三键编码中的空格显示为 `␠`; 不在编码表内的字符明确显示为 `未收录`.

查字不会提交字符到原文, 也不会把未完成的 bim 编码或查询内容写入个人学习数据. 再按一次 `Control-Shift-B`, 按 `Escape`, 点击 `返回 bim` 或标题栏关闭按钮都会结束查询, 随后恢复打开前的应用, 输入位置和输入源. 如需换一种中文输入法, 可以从系统输入菜单手动切换; 关闭时会记住它供下次查字使用.

bim 通过 Apple 的 [`TICapsLockLanguageSwitchCapable`](https://developer.apple.com/documentation/bundleresources/information-property-list/ticapslocklanguageswitchcapable) 声明 macOS 原生语言切换能力. 在 `系统设置 > 键盘 > 文本输入 > 编辑 > 所有输入源` 开启 `Use the Caps Lock key to switch to and from ABC` 后, 短按 Caps Lock 会在 bim 与 ABC 或上次使用的拉丁输入源之间切换, 再按一次由系统切回. 系统选项关闭时, bim 不接管 Caps Lock, 也不维护第二套英文模式.

## 个性化联想

联想功能默认开启, 但不会改变字符的确定编码. 首次安装时使用随 app 提供的稀疏冷启动模型. 之后 bim 根据光标前 1 到 4 个受支持汉字, 在本机累计下一字的聚合权重. 预测优先使用最长的可靠上下文; 已有两个连续汉字时不会退化成只按最后一个字组词. 没有可靠的全域联想时不显示猜测, 输入下一编码的首键后仍按确定字频提示匹配字符. 个人样本越多, 排序越偏向用户自己的习惯; 旧习惯会逐步衰减, 数据量有固定上限.

当前输入中的最后 32 个汉字先保留在可修正区. 在这一区间内按 `Backspace` 删除的字符不会进入长期模型. 标点, 换行, 明确的键盘边界, 切换应用或输入会话结束时, 已确定的部分才会汇总为统计. 如果程序化编辑或鼠标操作让上下文无法确认, bim 会丢弃待学习片段, 不猜测用户是否保留了原文.

设置窗口中可以关闭 `联想提示和本地学习`, 也可以单独清除已经保存的个人计数. 关闭不会自动删除旧数据, 重新开启后可以继续使用; `清除本地学习数据...` 只删除个人数据, 不删除内置冷启动模型.

## 构建和测试

Engine 和 CLI 使用 Swift Package Manager:

```sh
cd bim-core
swift test
swift run BimCore
```

只做无签名编译检查时, 使用固定 DerivedData 并在完成后执行 clean. Xcode 会自动向 LaunchServices 注册 macOS app 的构建产物, clean 会注销这条临时路径:

```sh
xcodebuild \
  -project bim/bim.xcodeproj \
  -scheme bim \
  -configuration Release \
  -derivedDataPath /tmp/bim-check-derived \
  build CODE_SIGNING_ALLOWED=NO

xcodebuild \
  -project bim/bim.xcodeproj \
  -scheme bim \
  -configuration Release \
  -derivedDataPath /tmp/bim-check-derived \
  clean
```

需要在系统中测试时不要手动复制这个构建产物, 直接使用下面的开发安装脚本.

## 本地安装

在项目根目录运行:

```sh
./scripts/install-dev.sh
```

脚本会先保留现有安装用于失败回滚, 然后完成以下工作:

- 精确注销 bundle ID 为 `me.dawnera.inputmethod.bim` 的旧 LaunchServices 路径, 不删除这些路径上的文件.
- 在临时 DerivedData 中构建并验证签名后的 Release app, 注销 Xcode 自动加入的构建路径, 再原子替换 `~/Library/Input Methods/bim.app`.
- 调用 TIS API 注册 bim 并请求启用, 重启当前用户的文字输入服务, 再启动并验证 IMK connection.

首次安装时, macOS 仍可能要求用户在 `系统设置 > 键盘 > 文本输入 > 编辑` 中显式添加一次键盘输入法. 脚本会检测这个状态并打开键盘设置. 添加 bim 后不需要退出登录; 以后重复运行脚本更新也不需要重新添加. 从菜单栏切换到 bim, 在 TextEdit 中输入 `ha`. 首键 `h` 应出现下一键提示, 完成后应得到 `哈`. 输入法菜单中的 `bim 设置...` 可以再次打开使用说明.

若系统中能看到 bim, 但切换后没有任何输入, 先检查 server 和输入会话是否真的启动:

```sh
/usr/bin/log show --last 5m --style compact \
  --predicate 'subsystem == "me.dawnera.inputmethod.bim" OR (process == "imklaunchagent" AND subsystem == "com.apple.inputmethodkit")'
```

正常启动后应看到 `Input method server started`. 切换到 bim 并聚焦文本框后, 还应看到 `Input session activated`. 也可以直接检查 IMK connection:

```sh
osascript -l JavaScript -e '
ObjC.import("Foundation")
const server = $.NSPortNameServer.systemDefaultPortNameServer
const port = server.portForName("me.dawnera.inputmethod.bim_Connection")
console.log(ObjC.unwrap(port) === undefined ? "missing" : "registered")
'
```

结果应为 `registered`. `install-dev.sh` 会把 connection 检查作为安装验收; 若脚本失败, 它会恢复安装前的 app 并保留错误信息. 修复错误后重新运行脚本即可, 不需要退出登录.

正式分发应把 app 安装到 `/Library/Input Methods/`, 使用 Developer ID 签名的 `.pkg`, 并完成 notarization. macOS 不支持把第三方输入法作为 app extension 或通过 Mac App Store 分发. 参见 [Apple QA1810](https://developer.apple.com/library/archive/qa/qa1810/_index.html) 和 [Apple DTS 说明](https://developer.apple.com/forums/thread/134115).

## 编码表

唯一权威数据是 [encoding_table.json](bim-core/Sources/BimEngine/encoding_table.json). 它是按字符频率排序的 JSON array. `encoding`, `lookup` 和候选索引都由 engine 在加载时派生, 仓库中没有第二份 lookup 真源.

频率源是北京大学中国语言学研究中心 CCL 语料库在 2026-07-24 发布的[现代汉语字频统计](https://corpus.pku.edu.cn/statistics/ccl_corpus_statistics.html). 当前快照统计了 10,968,083,572 个汉字, [CSV](https://corpus.pku.edu.cn/statistics/xiandai_char_freq/xiandai_chinese.csv) 的 SHA-256 和 `pypinyin==0.55.0` 都由生成器固定:

```sh
uv run scripts/generate_encoding.py --check
uv run scripts/generate_encoding.py
```

生成器会从 CCL 下载快照并校验 SHA-256; 已有相同文件时也可以用 `--source-file PATH` 离线生成. 它严格验证 `Character,Count` schema, 唯一单 Han 字符, 正整数降序计数和末尾合计, 再按源顺序截取前 4056 字. CCL 的[使用说明](https://cclcorpus.pku.edu.cn/CCLCorpus_Introduction.html)限定纯学术, 非营利用途, 当前数据只用于开发验证; 商业分发前必须取得授权或更换频率源.

使用本快照时按 CCL 要求引用:

- 詹卫东, 郭锐, 常宝宝, 谌贻荣, 陈龙. 2019. [北京大学 CCL 语料库的研制](https://ccl.pku.edu.cn/doubtfire/papers/2019_Intro_CCL_Corpus_ZhanWeidong.pdf). `语料库语言学`, 6(1), 71-86.
- 詹卫东, 郭锐, 谌贻荣. 2003. 北京大学中国语言学研究中心 CCL 语料库. [https://corpus.pku.edu.cn](https://corpus.pku.edu.cn).

生成结果包含:

- 4056 个唯一 Han 字符.
- 676 个 2 键编码.
- 3380 个 3 键编码.
- 0 个保留槽位.

双键层先让 397 个自然小鹤锚点由对应读音的最高频字符占用, 再让 `jv/qv/xv` 3 个配对槽使用同音次高频字符. 其余 276 个槽位分配给尚未入选的高频字符. 因此 `ha` 固定表示 `哈`, 不会被其他读音的高频字占用.

本次开发版直接从旧版 3500 字编码迁移到 CCL 前 4056 字, 填满 `26 x 26 x 6` 的整个空间. 新表保留了旧表中的 3414 字, 新增 642 字并移除 86 字; 共同字符中有 2530 字改码. `詹`在 CCL 中排名第 2595, 计数 174,378, 现编码为 `v␠n`. 个人联想模型按字符而不是编码保存统计, 但已经移除字符的历史统计不会再参与提示.

已经发布的字符编码属于用户记忆的一部分. 更新频率源或分配规则时, 必须把编码迁移视为显式的产品变更, 不能在普通构建中漂移.

冷启动联想的权威产物是 [prediction_priors.json](bim-core/Sources/BimEngine/prediction_priors.json). 它由 [Rime Essay](https://github.com/rime/rime-essay) 的固定 revision 生成, 保留通过上下文总权重门槛的全部可编码后继. UI 的 1 到 10 条限制只在运行时应用, 不会提前截断模型数据. 生成器固定了源文件 SHA-256 和 `opencc==1.1.9`:

```sh
uv run scripts/generate_prediction_priors.py --check
uv run scripts/generate_prediction_priors.py
```

生成资源包含 26,206 个稀疏上下文和 396,019 个候选权重. Rime Essay 使用 LGPL-3.0, 许可证副本随 engine resource 一起分发.

## 隐私

联想和本地学习默认开启. 运行时最多读取光标前 4 个受支持汉字, 保存 `1 到 4 字上下文 -> 下一字权重` 的聚合统计, 不保存完整句子或按键流水. 数据只写入 `~/Library/Application Support/me.dawnera.inputmethod.bim/personal-language-model.json`, 目录权限为 `0700`, 文件权限为 `0600`.

输入法没有运行时网络请求, 不上传输入或个人模型. OSLog 仅记录不含字符, 编码或输入内容的生命周期和持久化错误. 设置页可以停止联想和学习, 或永久清除本地个人模型.

开发时运行生成器会下载并校验固定的 CCL 字频快照或 Rime Essay 数据, 这与输入法运行时完全分离.

## 项目结构

- `bim/`: standalone macOS InputMethodKit app.
- `bim-core/`: `BimEngine` library, CLI 和 regression tests.
- `scripts/`: 可复现的编码生成和检查工具.
- `phase_docs/`: 各阶段目标, 决策和验收状态.
- `prd.txt`: 编码空间和分配策略的详细设计.

## 当前边界

- 当前只支持 macOS, 不包含 iOS keyboard extension.
- 提示只用于学习确定编码, 不自动提交字符, 不提供大模型生成或整句续写.
- 词组编码和 `[` 生僻字 escape layer 尚未实现. 当前 4056 个单字已经占满现有编码空间, 新层必须使用独立前缀或扩展语法.
- TODO: 正式发布前决定是否用 `通用规范汉字表` 过滤 CCL 原始排名. 当前按本次开发要求直接使用源表前 4056 字, 因而包含少量繁体字.
- TODO: 在真实日常输入中人工评估高频前 200 字, 再以显式版本迁移方式调整不顺手的稳定映射.
- TODO: 安装后在支持垂直文本的真实客户端验证提示条位置, 并验证超过 32 字后回删的长期统计行为.
- TODO: 添加覆盖 `TIS -> IMKServer -> BimInputController -> NSTextView` 的 macOS integration smoke, 避免 engine tests 通过但系统输入链路未启动.
