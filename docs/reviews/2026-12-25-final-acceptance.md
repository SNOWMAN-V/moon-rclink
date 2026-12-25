# moon-rclink 最终验收与后续优化

> **状态更新 · 2026-12-25**
>
> [e9441d3](https://github.com/SNOWMAN-V/moon-rclink/tree/e9441d33a87e836a9b0814f082beb6a1ffe90698) 已完成并独立通过本文第 4 节全部四项待处理 P1（[P1-3 `dd4fc80`](https://github.com/SNOWMAN-V/moon-rclink/commit/dd4fc80) 去重 CRSF CRC、[P1-4 `0c25bf3`](https://github.com/SNOWMAN-V/moon-rclink/commit/0c25bf3) 长度区间与地址集合错误、[P1-2 `1ad2f10`](https://github.com/SNOWMAN-V/moon-rclink/commit/1ad2f10) 严格编码入口、[P1-1 + 覆盖率 `1162ea9`](https://github.com/SNOWMAN-V/moon-rclink/commit/1162ea9) / [文档 `e9441d3`](https://github.com/SNOWMAN-V/moon-rclink/commit/e9441d3)），仓库核心库 Wasm 覆盖率由 87.8%（389/443）提升至 99.2%（467/471），73/73 测试在四个目标上全部通过。随后继续推进了实用型协议诊断 CLI、公开真实抓包测试与基准、GitHub Actions CI 及 `encode_crsf_strict()` 跨协议标签检查。
>
> 以下保留 `a2abb5d` 验收时的原文记录，文中“待处理”状态仅反映当时快照。

---

2026-12-25 · [验收版本 a2abb5d](https://github.com/SNOWMAN-V/moon-rclink/tree/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6) · [原始审查报告](2026-12-25-protocol-review.md) · [修复差异](https://github.com/SNOWMAN-V/moon-rclink/compare/961f7387a9eb5f3d1a8a37d51bf4e3c361201624...a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6)

**软件验收通过，建议提交复审。** 原审查的五组 P0 已全部关闭。本轮未发现阻断当前 MVP 的新问题。下文列出的五项 P1 中，四项留待维护者评估，历史报告状态说明已随本文补齐。

验证覆盖接收机串行字节编解码、流式解析、库 API、CLI 和 README 示例。输入来自软件生成向量和公开 iBUS 样例。尚未验证真实接收机、串口电气特性、实时控制或飞行行为。赛事资格与最终评选由主办方决定。

## 1. P0 复验结果

向量标签对应[原报告的九组十六进制样例](2026-12-25-protocol-review.md#fixtures)，已逐字节核对仓库中的固定向量。

| 项目 | 复验行为 | 证据 |
| --- | --- | --- |
| P0-1 混合流 | 完整、CRC 正确的未知类型 U 不输出内层 R，丢弃 30 字节，CRC 和格式错误均为 0。后续独立 R 正常输出。 | [回归测试](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L188-L212) |
| P0-2 终结处理 | `C8 3E 16` 后接 R，普通输入保留 29 字节，`finish()` 恢复 R 并丢弃 3 字节。合成的 64 字节外帧 L 按 51+13 分块时等待外层完整，仅输出一帧。 | [终结与重置测试](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L323-L395) |
| P0-3 广播与扩展 | 单帧和流均接受广播 `00`。X、Y 读取已知字段，扩展字节受 CRC 保护。拒绝载荷过短的 T 和声明长度之外的多余字节。 | [兼容性测试](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L234-L304) |
| P0-4 参数边界 | 两个校验函数对非法范围返回 −1，合法空区间分别返回 0 和 65535。极端 Int32 输入不再反向饱和。 | [范围测试](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L397-L425) |
| P0-5 文档与演示 | README 的独立示例可直接运行。文档说明了 SBUS 同步局限、已建模字段往返、标定与 TBS 换算的区别、来源与硬件验证边界。CLI 仅报告状态。 | [库示例](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/README.md#L118-L189) · [演示与来源](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/README.md#L191-L236) |

## 2. 测试结果与验证范围

Windows，`moon 0.1.20261207`，`moonc v1.0.0-rc2`。使用干净副本执行格式检查、接口生成、严格检查和默认目标构建，全部通过。`moon info` 后跟踪的接口文件无差异。

| 目标 | 仓库测试 | 隔离副本加测，Release | CLI 对照 README | 示例对照 README |
| --- | ---: | ---: | --- | --- |
| wasm | 68/68 | 89/89 | 28 行一致 | 4 行一致 |
| wasm-gc | 68/68 | 89/89 | 28 行一致 | 4 行一致 |
| js | 68/68 | 89/89 | 28 行一致 | 4 行一致 |
| native | 68/68 | 89/89 | 28 行一致 | 4 行一致 |

**从仓库直接运行应看到 68 项。** 每列在四个目标上复用同一套测试。89 项包含仓库的 68 项、首轮隔离验证的 16 项及本轮新增的 5 组检查。额外检查未放入仓库，其中一组用于记录边界行为，见第 4 节。旧报告中的 44 项和 60 项分别属于修改前版本和当时的独立候选方案。

- [仓库回归矩阵](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L427-L571) 覆盖 176 个通道数据位、16 种 SBUS 标志组合、101 个双块切点、544 处单比特破坏及全部 256 种 CRSF 长度字节。
- 隔离加测使用固定随机种子 `20261225` 生成 128 组通道数据与端点，独立按位打包并用多项式长除计算 CRC。另遍历 `0x14` 载荷长度 0–60，轮换五种支持的地址。
- 混合流检查对多种分块宽度比较帧序列、缓存上限、计数和重复终结。另对三种协议各运行 500 组含噪输入，比较整块与分块结果。分块一致性只能证明两种喂入方式行为一致，不能证明任意噪声下均可找回真实帧。
- CLI 第四场景从 104 字节恢复 3 帧，首通道依次为 300、1200、1750，丢弃 29 字节。独立示例前四字节输出 0 帧，后十字节输出 1 帧，得到上行 SNR −128 dB、功率 250 mW。比对时统一了换行符。

### 核心库覆盖情况

仅统计仓库内 68 项测试在 Wasm 上产生的核心包覆盖点，排除 CLI、示例和隔离加测。覆盖率衡量执行范围，不能替代断言或实机验证。

| 文件 | 已覆盖 / 总计 | 覆盖率 |
| --- | ---: | ---: |
| `sbus.mbt` | 54 / 54 | 100% |
| `ibus.mbt` | 50 / 50 | 100% |
| `stream.mbt` | 86 / 87 | 98.9% |
| `normalize.mbt` | 49 / 51 | 96.1% |
| `moon_rclink.mbt` | 13 / 14 | 92.9% |
| `crsf.mbt` | 114 / 129 | 88.4% |
| `types.mbt` | 23 / 58 | 39.7% |
| **合计** | **389 / 443** | **87.8%** |

建议优先补充 `types.mbt` 的功率码转换和错误格式化断言，以及 CRSF 统计字段的非法值用例。

### 七次提交逐版检查

分别提取每个提交，执行 `moon check --deny-warn` 和 `moon test --target wasm`。七版严格检查均通过。中间版本只做了 Wasm 测试，四目标结果对应最终版本。

| 提交 | 变化 | 通过数 |
| --- | --- | ---: |
| [b23f705](https://github.com/SNOWMAN-V/moon-rclink/commit/b23f705dbf3e6c12ef19727bcc819561dbc18c8b) | 固定 B、R、S、I 向量 | 50/50 |
| [2a2e422](https://github.com/SNOWMAN-V/moon-rclink/commit/2a2e4222e6d7d9748e904530589127d5ee4ce6e2) | 未知类型整包跳过 | 52/52 |
| [09369a4](https://github.com/SNOWMAN-V/moon-rclink/commit/09369a4ec57d281e2c58a2c5c5ea4c994e59bd3d) | 广播与扩展载荷 | 58/58 |
| [1cfec7d](https://github.com/SNOWMAN-V/moon-rclink/commit/1cfec7d0915cfcbcde22d104b917c6ba301185c9) | 显式终结 | 62/62 |
| [8ffecbb](https://github.com/SNOWMAN-V/moon-rclink/commit/8ffecbb629e5b145a54eceadd494b2d77469e3b5) | 范围保护与归一化 | 64/64 |
| [d4ff84d](https://github.com/SNOWMAN-V/moon-rclink/commit/d4ff84d856903e20c351b68ad132e99654b8007c) | 位映射、切点、误码和长度矩阵 | 68/68 |
| [a2abb5d](https://github.com/SNOWMAN-V/moon-rclink/commit/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6) | README 与 CLI 说明 | 68/68 |

## 3. 生态与公开仓库复核

验收时 GitHub 默认分支为公开的 `main`，本地与远端均指向 `a2abb5d`。当时共有 22 次提交。[模块清单](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/moon.mod) 无第三方依赖，许可与 [LICENSE](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/LICENSE) 一致。

2026-12-25 再次读取 [mooncakes 模块索引](https://mooncakes.io/api/v0/modules)，当次返回 4,777 个模块名，其中 4,619 条未撤回。较首轮各增加一条。复查 [SBUS](https://github.com/search?q=SBUS+in%3Areadme+language%3AMoonBit&type=repositories)、[CRSF](https://github.com/search?q=CRSF+in%3Areadme+language%3AMoonBit&type=repositories)、[iBUS](https://github.com/search?q=iBUS+in%3Areadme+language%3AMoonBit&type=repositories)、FlySky、RC receiver 等词，未发现另一款同定位的公开 MoonBit 库。另两个 GitHub iBUS 命中涉及桌面输入法。该结论受公开范围和索引时效限制。

[README 的生态对照](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/README.md#L23-L34) 已说明 MAVLink 消息与接收机原始字节的区别。README 中的 4,776 是早一次检索的快照，两次计数对应不同时间点。

## 4. P1 后续优化清单

以下编号沿用本轮验收反馈。首轮的其他可选建议仍可在[旧报告](2026-12-25-protocol-review.md#p1)查阅。

### P1-1　说明受损 CRSF 外帧的恢复边界 · 待处理

[流式扫描](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/stream.mbt#L141-L209) 只有在长度完整、CRC 正确时才信任外层边界。可用 [U 向量](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/fixtures_test.mbt#L181-L201) 复验。每次使用新建的 CRSF 解析器，U 的载荷恰好是一帧有效的 R。

| 输入 | 实测结果 |
| --- | --- |
| 完整 U，共 30 字节 | `feed` 输出 0 帧，丢弃 30 字节 |
| 删除 U 末尾的 `99`，只喂前 29 字节 | `feed` 输出 0 帧，`finish()` 输出 1 帧，丢弃 3 字节 |
| 将 U 的末字节由 `99` 换成 `00` | `feed` 输出 1 帧，CRC 错误计数加 1 |

建议在 README 说明，损坏或截断后逐字节搜索可能恢复出内层合法帧。此时接收者无法仅凭现有字节判定它是否为独立发送的通道帧。优先补充边界用例，按实际场景考虑是否需要更保守的可选策略。不要直接对所有 CRC 错误跳过声明长度，否则可能吞掉后续真实帧。

复验时保留上表三例、坏 CRC 后紧跟独立 R、假长帧头后接 R，以及 L 按 51+13 分包的测试。若新增策略，应分别写明默认模式与可选模式的输出和计数。

### P1-2　明确 RcFrame 互斥字段的编码规则 · 待处理

[统一帧模型](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/types.mbt#L78-L112) 可以同时携带通道、链路统计和告警标志。实测构造 CRSF 帧，传入 R 的 16 个通道、S 的统计和 `failsafe=true`。经 `encode` 和 `decode_crsf` 后仍有 16 个通道，统计变为 `None`，标志变为 `false`。[现有编码分支](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/crsf.mbt#L217-L225) 优先输出通道。

建议先给出协议与可编码字段的对照，说明现有优先顺序。若要阻止静默丢失，可提供严格编码入口或互斥的消息类型，并评估既有调用的兼容性。

复验时覆盖纯通道、纯统计、同时提供两者、两者均空及 CRSF 携带 SBUS 专用标志。对每种输入断言明确结果，合法 R、S 的字节输出不变。

### P1-3　避免完整 CRSF 包重复计算 CRC · 待处理

[扫描器](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/stream.mbt#L179-L205) 先验证 CRC，成功后调用 [decode_crsf](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/crsf.mbt#L235-L265) 再算一次。静态检查确认重复路径，本次没有测量耗时或吞吐收益。

建议让公开单帧入口与流式入口复用内部校验函数，或在完成长度和 CRC 验证后调用私有载荷解析函数。保留公开入口的完整校验及流式入口对不可信边界的逐字节恢复。

复验时通过调用计数确认正常完整包只算一次 CRC。检查 U、T、X、Y、L、坏 CRC 及分包用例，保证帧序列与统计不变。

### P1-4　让错误信息准确表达合法范围 · 待处理

[CRSF 解码器](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/crsf.mbt#L235-L258) 将最大长度或默认地址作为唯一期望值交给 [错误格式化函数](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/types.mbt#L160-L180)。以下均为十六进制输入，显示中的长度使用十进制。

| 输入 | 当前提示 | 建议表达 |
| --- | --- | --- |
| `C8 01 16 00` | `expected 62, got 1` | 合法长度 2–62，收到 1 |
| `C8 3F 16 00` | `expected 62, got 63` | 合法长度 2–62，收到 63 |
| `99 02 16 00` | `expected [0xC8], got [0x99]` | 本库接受 00、C8、EA、EC、EE，收到 99 |

建议区分固定长度、长度区间和地址集合，避免改变 SBUS、iBUS 固定格式的错误语义。对上表的结构化错误和最终提示分别增加断言。若调整公开枚举，检查已有模式匹配及生成接口的差异。

### P1-5　标明旧报告的处理状态 · 已完成

[原报告顶部](2026-12-25-protocol-review.md) 已加入验收版本、五组 P0 的结果和本文链接。保留基线原文，便于追溯当时的失败样例和候选方案。

## 5. 复验命令

从仓库根目录运行。为复现仓库内的 68 项测试及演示，使用验收版本 `a2abb5d` 的干净副本。`moon info` 会更新生成接口，随后检查差异。

```sh
moon fmt --check
moon info
git diff --exit-code -- pkg.generated.mbti cmd/main/pkg.generated.mbti
moon check --deny-warn
moon build
moon test --target wasm
moon test --target wasm-gc
moon test --target js
moon test --target native
moon run cmd/main
```

单独测量仓库测试对核心包的覆盖情况时，使用干净的构建目录，避免混入其他测试记录。

```sh
moon test --target wasm --enable-coverage
moon coverage report -p snowman-v/moon-rclink -f full_summary
```

复验文档示例时，按 [README](https://github.com/SNOWMAN-V/moon-rclink/blob/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6/README.md#L118-L189) 在副本中创建 `cmd/example/moon.pkg` 和 `cmd/example/main.mbt`，运行 `moon run cmd/example`。分别给两个 `moon run` 命令追加 `--target wasm`、`--target wasm-gc`、`--target js`、`--target native`，按行对比文档输出。
