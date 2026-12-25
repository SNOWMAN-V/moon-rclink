# moon-rclink 协议交叉检查与修复交接

> **状态更新 · 2026-12-25**
>
> [a2abb5d](https://github.com/SNOWMAN-V/moon-rclink/tree/a2abb5d34a8b21bdadb4aaa72f7d0f97242491f6) 已通过本轮软件验收。下列五组 P0 均已修复并复验，仓库的 68 项测试在 wasm、wasm-gc、js 和 native 上全部通过。详见[最终验收结果与 P1 后续建议](2026-12-25-final-acceptance.md)。
>
> 以下保留初次审查原文。“仍待在项目中实现”描述的是当时的进度。44 项和 60 项测试分别对应原始基线和隔离候选方案。

---

2026-12-25 · [受检版本 0ef565f](https://github.com/SNOWMAN-V/moon-rclink/tree/0ef565f28a233c178dec1e3777c55c746df6423a) · Windows · `moon 0.1.20261207` · `moonc v1.0.0-rc2`

> **本次提交仅含审查文档。** 受检版本有 44 项测试。下文的 `finish()`、广播地址支持、扩展字段兼容及新增测试仅在隔离副本中验证过，仍待在项目中实现。维护者可直接使用本文的字节向量和验收条件，无需取得该副本。

**建议先做 CRSF 混合流回归。** 一个 CRC 正确、类型未知的外层包，能让旧解析器输出本来不属于这条数据流的遥控通道。这个问题直接影响应用收到的帧，比继续扩大协议覆盖范围更紧急。

[验证范围](#scope) · [协议核对](#protocol) · [P0 修复清单](#p0) · [测试向量](#fixtures) · [生态和文档](#ecosystem) · [P1 改进](#p1) · [验收](#acceptance)

<a id="scope"></a>

## 1. 验证范围与证据

| 检查 | 受检版本 | 隔离副本中的候选方案 |
| --- | --- | --- |
| 静态检查 | 格式、接口生成、严格检查通过 | 同样通过，公开接口增加 `StreamParser::finish` |
| wasm、wasm-gc、js、native | 各 44/44 | 各 60/60，四个目标复用同一套测试 |
| CLI | 四个场景可运行 | 保留四个场景，调整告警表述，输出与候选 README 逐字核对 |
| 第三方依赖 | 模块未引入第三方包，测试与 CLI 导入本模块 | 无新增依赖 |

第一次在基线上加测时，原有 44 项和 6 项独立验证通过，5 项边界测试失败，共 50/55。失败涉及未知类型的嵌套帧、广播与扩展兼容的组合测试、极端整数归一化、两个校验函数的越界。随后在隔离副本验证候选修复并增加 5 项测试，得到 60/60。**60 是此次实验的测试组织方式，验收以行为和断言为准。**

本次使用软件生成向量及公开 iBUS 样例，无接收机实机抓包、串口电气验证、实时性能或飞行测试。合成帧仅用于回归测试，未获厂商认证。以下行号均对应受检版本。

<a id="protocol"></a>

## 2. 协议核对结果

| 代码位置 | 已核对的规则 | 结论与适用范围 |
| --- | --- | --- |
| [sbus.mbt L42–81](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/sbus.mbt#L42-L81) | 0 起算的通道 i 的位 k 对应载荷位 `11*i+k`，低位先入。编码最多残留 7 位，解码最多残留 10 位，加下一个值后最多 18 位。 | 16×11=176 位，恰为 22 字节，Int32 足够。SBUS 与 CRSF `0x16` 可共享。 |
| [sbus.mbt L85–166](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/sbus.mbt#L85-L166) | 25 字节。索引 0 为 `0F`，1–22 为数据，23 的 bit 0–3 依次是 ch17、ch18、frame_lost、failsafe，24 为 `00`。 | [经典 SBUS](https://github.com/bolderflight/sbus) 正确。无校验和，标志高四位未建模。 |
| [crsf.mbt L53–70](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/crsf.mbt#L53-L70) 和 [L210–249](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/crsf.mbt#L210-L249) | `len = type + payload + CRC` 的字节数，2–62，总长 4–64。CRC-8/DVB-S2 初值 0，多项式 D5，非反射，无末异或，覆盖索引 2 至总长减 2，包含类型，不包含 CRC。 | `0x16` 基础载荷 22，从索引 3 开始，len=24，总长 26。[CRC 参数表](https://reveng.sourceforge.io/crc-catalogue/all.htm#crc.cat.crc-8-dvb-s2) 的 ASCII `123456789` 自检值为 BC。 |
| [crsf.mbt L250–268](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/crsf.mbt#L250-L268) 和 [types.mbt L26–73](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/types.mbt#L26-L73) | `0x14` 基础载荷 10，len=12，总长 14。索引 3–12 依次是上行 RSSI1、RSSI2、LQ、SNR、天线、RF 模式、功率码、下行 RSSI、LQ、SNR。 | 与 [TBS 字段表](https://github.com/tbs-fpv/tbs-crsf-spec/blob/main/crsf.md#0x14-link-statistics) 一致。RSSI 取负，SNR 按 int8。功率码 0–8 对应 0、10、25、100、500、1000、2000、250、50 mW。 |
| [ibus.mbt L20–101](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/ibus.mbt#L20-L101) | 32 字节，`20 40` 开头。通道 i 从 `2+2*i` 取小端 16 位值。用 `0xFFFF` 减去索引 0–29 的字节和，低 16 位写入索引 30、31，低字节先写。 | 14 通道格式正确。[IBusBM 公共样例](https://github.com/bmellink/IBusBM/blob/master/src/IBusBM.cpp) 校验值 F3DA，线上 DA F3。 |
| [stream.mbt L91–216](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/stream.mbt#L91-L216) | 各循环消费完整帧、前进一字节或退出等数据。检查剩余长度后才切片。 | 未见常规帧路径死循环。返回后 SBUS、CRSF、iBUS 分别最多保留 24、63、31 字节。单次峰值内存还包含输入块和输出帧。 |
| [normalize.mbt L57–164](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/normalize.mbt#L57-L164) | 先归一化、限幅，再对称处理死区。死区内归零，外侧幅度按 `(abs(x)-d)/(1-d)` 缩放，d=1 单独处理。 | 常规数值通过。172–1811 是默认标定，中点 991.5。992 归一化约 0.00061。极端 Int32 输入见 P0-4。 |

<a id="p0"></a>

## 3. P0 必改项

### P0-1　对校验通过的未知 CRSF 类型整帧跳过

将 [向量 U](#fixtures) 单独传给 CRSF 解析器。它的外层 CRC 正确，类型 `7F` 未被本库支持，载荷恰好等于通道帧 R。基线输出 1 帧，预期 0 帧。

[feed_crsf](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/stream.mbt#L121-L160) 把所有解码错误都当成帧边界不可信，仅移动一字节。对于已知长度、完整且 CRC 通过的包，继续在其载荷中搜索会制造伪帧。

**建议的分支语义**

| 候选状态 | 游标动作 | 计数 |
| --- | --- | --- |
| 非候选地址 | 前进 1 字节 | discarded_bytes +1 |
| 非法 len | 前进 1 字节 | framing_errors +1，discarded_bytes +1 |
| 合法长度，数据不足 | 普通 feed 保留候选，终结时见 P0-2 | 等待期间不计错 |
| CRC 不符 | 前进 1 字节，继续找同步 | crc_errors +1，discarded_bytes +1 |
| 完整、CRC 正确、类型未支持 | 跳过整包 | discarded_bytes 加整包长度，不记 CRC 或格式错误 |
| 完整、CRC 正确、已知类型但载荷过短 | 跳过整包 | framing_errors +1，discarded_bytes 加整包长度 |
| 可解码 | 输出并消费整包 | valid_frames +1 |

```moonbit
// 在按声明长度切出完整候选、且 decode_crsf 已验证 CRC 的前提下
Err(UnsupportedFrameType(..)) => {
  self.discarded_bytes = self.discarded_bytes + frame_len
  pos = pos + frame_len
}
```

若调整解码顺序，应显式区分“帧边界已验证”和“尚未验证”。不能对所有 `InvalidLength` 一律跳整包。**验收**为 U 输出 0、丢弃 30、格式错误 0，随后喂 R 恰好输出 1 帧。另测错误 CRC 后紧跟 R，仍应恢复 R。

### P0-2　为短流提供明确的终结操作

输入 `C8 3E 16` 拼接 R。长度 `3E` 合法，解析器预计需要 64 字节。现有 29 字节全部保留，普通 `feed` 输出 0 合理，但文件结束后无法取回 R。

**建议接口**为 `pub fn StreamParser::finish(self : StreamParser) -> Array[RcFrame]`。调用方在 EOF 或确认超时时使用。普通串口读取、任意分块和空块都不应隐式触发终结。

1. 普通 `feed` 仍优先等待完整外帧。终结时，CRSF 遇到尚缺字节的候选，记录一次格式错误，丢弃首字节后继续扫描。
2. 取回全部可恢复的帧。对最后无法组成帧的残片，记一次格式错误并累加剩余丢弃字节。固定长度协议的短尾也按此处理。
3. 清空缓存，保留累计统计，不重复增加 `total_bytes`。空缓存再次调用应返回空数组且计数不变。`reset()` 仍清除所有统计。

**验收。** 上例终结后恢复 R，首通道 172，discarded=3、total=29、pending=0。向量 L 按 51+13 字节分两次输入，第一次即使看见内部 R 也必须等待，第二次只返回外层 1 帧且丢弃 0 字节。两种测试必须一起保留。

### P0-3　按声明长度和完整 CRC 接受扩展载荷

[TBS 帧规则](https://github.com/tbs-fpv/tbs-crsf-spec/blob/main/crsf.md) 允许广播 `00`，并允许新版本在已知字段后附加数据。受检版本的 [地址判定](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/crsf.mbt#L43-L48) 仅接受 `C8/EA/EE/EC`，且解码使用精确载荷长度。扩展帧 X 会报 `expected 22, got 23`。

- 单帧和流式入口共用地址判断，加入广播 `00`。在文档中列出支持的子集，保留默认编码地址 `C8`。增加带连续零字节噪声的回归，观察候选等待行为。
- 保留 `2 <= len <= 62` 和 `total == len + 2`。对整个声明载荷计算 CRC，包括扩展字节。随后才用 `payload_len < 22` 或 `payload_len < 10` 拒绝过短载荷。只读取已知字段。
- 用 X、Y 比较解码结果与基础帧 R、S。翻转 X 的索引 25 而不重算 CRC，应返回 `InvalidChecksum`。短载荷 T 必须拒绝。向完整 R 末尾追加一个未计入 len 的字节，单帧解码也必须拒绝。

### P0-4　保护公开范围参数及归一化运算

[crc8_dvb_s2](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/crsf.mbt#L53-L69) 与 [calc_ibus_checksum](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/ibus.mbt#L20-L30) 暴露 `start` 和 `end`。对单字节输入传入负起点或终点 2 会触发 Wasm 越界，反向范围会被误作空区间。普通解码调用已有长度保护。候选方案保持 Int32 签名，以校验值域外的 −1 表示无效区间。

```moonbit
if start < 0 || start > end || end > data.length() {
  return -1
}
```

测试两个函数的 `(-1,1)`、`(0,2)`、`(1,0)` 以及合法空区间 `(1,1)`。空区间分别返回 0 和 65535。若采用 −1，必须在转成 Byte 前判断错误。也可采用显式 Result，需同步更新调用方和接口文档。

[normalize_range](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/normalize.mbt#L82-L95) 在 Int32 上先做减法会溢出。输入 `(-2147483648,172,1811)` 得到 +1，应为 −1。先转换再相减，保留原有退化区间判断。

```moonbit
let span = raw_max.to_double() - raw_min.to_double()
let ratio = (raw.to_double() - raw_min.to_double()) / span
```

另测 `normalize_range(0,-2147483648,2147483647)` 的绝对值小于 0.000001，原有标定、限幅、死区行为不变。

### P0-5　让用户能从文档复现实例并知道边界

- [README 示例](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/README.md#L97-L122) 中 `incoming_bytes` 未定义，缺少包导入和完整入口。建议提供 `moon.pkg` 与 `fn main`，将 S 拆成前 4 字节和后 10 字节，验证两次输出数量 0、1，上行 SNR −128 dB，功率 250 mW。统计帧通道数组为空，先匹配 `link_stats`。
- `RcFrame` 不保存 CRSF 地址、未知扩展尾或 SBUS 高四位。把 R 首字节换成 `EC`，CRC 仍有效，统一 `encode` 会重新使用 `C8`。改为承诺已建模字段往返。需要指定地址时使用 `encode_crsf(frame, addr=...)`，精确回放应保存原始字节。
- 在一个通道与标志全零的经典 SBUS 帧之前多放一个 `0F`，基线将 CH1 解为 15 并丢弃 1 字节。两个对齐方式都符合头尾规则。写明 SBUS 无校验和，同步只能尽力恢复。单纯检查保留位也无法排除此例。
- [CLI](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/cmd/main/main.mbt) 的 SBUS 告警只展示接收机标志，去掉直接指示返航的措辞。`has_alert()` 不检测停发，应用需要独立追踪最后一次有效通道帧时间。串口配置、信号反相和执行器控制均在库外。
- 增加协议与样例来源段，采用下文的生态表述。README 中说明 `channel_to_us` 是区间标定，避免当成 TBS 的物理换算。

<a id="fixtures"></a>

## 4. 可独立复现的测试向量

每行第一个字母是标签，其后为十六进制字节。B、R、S、X、Y、T、U、L 为人工构造，I 来自 [IBusBM 示例](https://github.com/bmellink/IBusBM/blob/master/src/IBusBM.cpp)。这些输入均可直接作为静态测试数据，避免让待测编码器同时生成期望值。

```text
B  0F AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 0A 00
R  C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85
S  C8 0C 14 44 48 63 80 01 02 07 4A 2B 7F 22
I  20 40 DB 05 DC 05 54 05 DC 05 E8 03 D0 07 D2 05 E8 03 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DA F3
X  C8 19 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 77 FB
Y  C8 0D 14 44 48 63 80 01 02 07 4A 2B 7F 88 1D
T  C8 17 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 FF
U  C8 1C 7F C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85 99
L  C8 3E 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85 00 00 00 00 00 00 00 00 00 00 00 00 E1
```

| 标签 | 断言 |
| --- | --- |
| B、R | 通道依次为 `[172,992,1811,1024,0,2047,500,1500,123,456,789,1011,1213,1415,1617,1819]`。B 仅置 ch18 和 failsafe。两帧均须反向编码到固定字节。 |
| S | 10 个字段依次为 `[68,72,99,-128,1,2,7,74,43,127]`。功率 250 mW。替换首字节为 `00` 即广播用例，无需重算 CRC。 |
| I | 通道依次为 `[1499,1500,1364,1500,1000,2000,1490,1000,1500,1500,1500,1500,1500,1500]`。校验值 `0xF3DA`。 |
| X、Y、T | X 和 Y 的已知字段与 R 和 S 分别相同，T 有有效 CRC 但通道载荷仅 21 字节。 |
| U、L | U 的外层类型未知，流解析输出 0 帧。L 是总长 64 的有效扩展帧，只输出外层 1 帧。 |

**独立计算方法。** 以任意精度整数计算 `sum(ch[i] << (11*i))`，按小端写成 22 字节。CRC 以类型及载荷按出现顺序组成大端位串，末尾补 8 个零，在 GF(2) 上对 `0x1D5` 做多项式长除，余数为期望 CRC。此方法仅用于制作对照向量，运行库不需要大整数依赖。

**建议回归矩阵**

| 组别 | 输入与预期 |
| --- | --- |
| 单比特映射 | 让 22 字节载荷中仅位 k 为 1，遍历 k=0…175。只有通道 `k/11` 取值 `1 << (k%11)`，其中除法为整除。另测标志低四位的 16 种组合。 |
| 双块分包 | B、R、S、I 在 0 到帧长之间逐一切开，含空块共 101 个切点。两次结果合计一帧，剩余和丢弃均为零。 |
| 单比特破坏 | 对 R、S 从类型到 CRC 的每一位及 I 整帧的每一位分别翻转，共 544 例，单帧入口应全部拒绝。 |
| 长度遍历 | 遍历 n=0…255，输入 `C8 n FF` 后接 R。每次建立新解析器。feed 后缓存不超过 63 字节，feed 与 finish 合计恢复一帧，最终缓存为空。 |
| 终结和统计 | 分别喂入 `20 40`、`0F`、`C8` 的协议对应前缀后终结。无输出，累计丢弃等于输入长度，格式错误一次。重复终结不改变计数。 |

<a id="ecosystem"></a>

## 5. 生态复核、来源与项目展示

2026-12-25 检索 [mooncakes 模块元数据](https://mooncakes.io/api/v0/modules)，当次返回 4,776 个模块名，其中 4,618 条未标记撤回。对名称、描述、关键词和仓库地址检索 SBUS、S.BUS、CRSF、iBUS、FlySky、Futaba、ExpressLRS、Crossfire、RC receiver、遥控等。另检索 GitHub 的 MoonBit 仓库、README 以及 `.mbt` 代码样本。

[SBUS](https://github.com/search?q=SBUS+in%3Areadme+language%3AMoonBit&type=repositories) 与 [CRSF](https://github.com/search?q=CRSF+in%3Areadme+language%3AMoonBit&type=repositories) 的 README 查询各只返回本项目。[iBUS](https://github.com/search?q=iBUS+in%3Areadme+language%3AMoonBit&type=repositories) 另有 [dsh.mbt](https://github.com/f4ah6o/dsh.mbt) 和 [luna-native](https://github.com/Kai-GG/luna-native)，语境均为桌面输入法。检索受索引更新时间、语言分类、关键词及公开范围限制。该次索引中也没有发现本项目自身，GitHub 公开和注册表发布需分别说明。

**建议替换 [README 的差异说明](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/README.md#L18-L27)**

> 截至 2026-12-25，在 mooncakes.io 模块元数据和 GitHub 公开 MoonBit 项目中，未发现另一款同定位的接收机串行协议库。moon-rclink 直接处理 SBUS、CRSF、iBUS 原始字节，恢复通道、状态和链路统计。MAVLink 同样能表示遥控通道，但其输入是已封装的 MAVLink 消息。应用可以将本库的输出用于后续消息封装或发布。

| 相关项目 | 可复核的区别 |
| --- | --- |
| [SongYZZZ/moon-dbc](https://github.com/SongYZZZ/moon-dbc) | 使用 DBC 定义解析 CAN / CAN FD 信号。 |
| [lycvvt/mavlink](https://github.com/lycvvt/mavlink) | 支持流解析和遥控通道消息，参见 [MAVLink RC_CHANNELS](https://mavlink.io/en/messages/common.html#RC_CHANNELS)。输入封装与接收机原始帧不同。 |
| [OJII3/ros2-mbt](https://github.com/OJII3/ros2-mbt) | 为 ROS 2 节点提供 DDS/RTPS 互操作，可由应用发布接收机数据。 |

**发布前核对**

- [模块清单](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/moon.mod) 和 [LICENSE](https://github.com/SNOWMAN-V/moon-rclink/blob/0ef565f28a233c178dec1e3777c55c746df6423a/LICENSE) 一致使用 [MIT](https://opensource.org/license/mit)。README 应列明本文引用的 TBS、SBUS、CRC 和 iBUS 资料，注明样例出处。若实际引入第三方代码，另核对许可证和署名要求。
- [赛事公开规则](https://moonbitlang.github.io/Hackathon2026/) 关注公开持续开发、MoonBit 主实现、README、可运行示例、必要测试、许可与参考来源，以及对 AI 辅助成果的解释能力。检查时页面未列出统一的十次提交门槛，另行发布的细则需单独核对。
- [受检历史](https://github.com/SNOWMAN-V/moon-rclink/commits/0ef565f28a233c178dec1e3777c55c746df6423a/) 共 14 次，含 8 次功能、2 次测试、1 次文档与接口、3 次初始化或维护。除首个提交外，其余 13 次集中在 26 秒内，时间戳无法体现完整开发过程。后续按实际工作保留失败用例、修复原因、测试结果和接口变化，无需重写历史。
- 项目名、仓库链接、方向、附件和演示命令应一致。展示时可用 CLI 第四场景核对字节守恒，104 字节输入等于 3×25 字节有效 SBUS 帧加 29 字节丢弃。首通道应依次为 300、1200、1750。

<a id="p1"></a>

## 6. P1 加分优化项

1. **真实设备验证。** 随脱敏样本记录接收机型号、固件、串口设置、摇杆位置及预期输出。区分独立合成、公开样例和本人实机采集。
2. **可选的 SBUS2 帧尾兼容。** [PX4 实现](https://github.com/PX4/PX4-Autopilot/blob/main/src/lib/rc/sbus.cpp) 识别 `04/14/24/34`。保留经典模式默认只接受 `00`，可选模式让单帧与流式入口共用白名单。增加 `44/FF` 反例。识别帧尾不等于支持遥测时隙。
3. **区分标定与物理换算。** 保留 `channel_to_us` 现有默认标定。可单独提供按 [TBS 公式](https://github.com/tbs-fpv/tbs-crsf-spec/blob/main/crsf.md#0x16-rc-channels-packed-payload) 换算的函数 `(ticks-992)*5/8+1500`。192、992、1792 在本库当前输出 1012、1500、1988 µs，按 TBS 得 1000、1500、2000 µs。明确取整和限幅策略。
4. **API 语义。** 明确通道与统计同时存在时的处理，避免静默舍弃字段。区分未知功率码和确切的 0 mW。对范围错误提供上下界，区分结构错误、未支持类型和校验错误。
5. **长期运行与演示。** 评估缓冲区复制、累计字节计数溢出及 Int64 的接口影响。可增加十六进制输入和失败退出码，保留无需硬件的一键演示。将下方检查加入持续集成。

<a id="acceptance"></a>

## 7. 实施顺序与验收

| 顺序 | 涉及文件 | 完成条件 |
| --- | --- | --- |
| 1 | `crsf_test.mbt`、`stream_test.mbt` 或新的黑盒测试文件 | 先固定 U、R、S、X、Y、T 的预期结果，确认基线能复现缺陷。 |
| 2 | `crsf.mbt`、`stream.mbt` | P0-1 至 P0-3 通过。增加终结行为及 L 的分包测试，保留原有坏 CRC 重同步。 |
| 3 | `ibus.mbt`、`crsf.mbt`、`normalize.mbt` | P0-4 两组范围和整数边界测试通过，合法输入不变。 |
| 4 | `README.md`、`cmd/main/main.mbt`、`pkg.generated.mbti` | P0-5 的文档示例可独立运行，演示输出一致，生成接口经核对。 |

在仓库根目录执行以下验收命令。`moon info` 会刷新生成接口，应审阅其差异。

```sh
moon fmt --check
moon info
moon check --deny-warn
moon test --target wasm
moon test --target wasm-gc
moon test --target js
moon test --target native
moon run cmd/main
git diff --check
git status --short
```

保留各目标实测结果。若某目标因工具链缺失无法执行，列出具体原因。合入前核对公开示例所用 API 已存在、测试文件均已纳入版本控制、发布说明只列实际实现的能力。
