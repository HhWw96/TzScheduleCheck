# TzScheduleCheck

**在时区数据库升级前，核对通知上的当地时间，找出同一间房里新出现的预约冲突。**

[**在线复算**](https://hhww96.github.io/TzScheduleCheck/) · [下载 v0.0.26 运行包](https://github.com/HhWw96/TzScheduleCheck/releases/download/v0.0.26/TzScheduleCheck-0.0.26.zip) · [五分钟复现](REVIEW.md) · [Mooncakes](https://mooncakes.io/docs/HhWw96/tzschedulecheck@0.0.26) · [持续集成](https://github.com/HhWw96/TzScheduleCheck/actions/workflows/ci.yml)

**先看一条公开记录。** [Nextcloud Calendar #9142](https://github.com/nextcloud/calendar/issues/9142) 给出的 2026 年 11 月 1 日 20:00 UTC，按 IANA 2026a 换算为温哥华 12:00，按 2026b 为 13:00。同一个预约没有移动，通知上的当地时间需要复核。可在页面更换 UTC 时刻，也可解压运行包，使用 Node.js 22.13+ 离线计算。

```sh
node dist/tzschedule.js display --old examples/tzdb/2026a --new examples/tzdb/2026b --zone America/Vancouver --utc 2026-11-01T20:00:00Z
```

预期 `delta_seconds` 为 3600，退出码为 0。[四个公开时刻和五个对照](USAGE.md#固定-utc-预约核对通知上的当地时间)覆盖历史冬季、跨午夜、分歧前一秒等边界。

**用自己的 MoonBit 工程接入。** [独立通知应用](cmd/notify/main.mbt)直接读取日历包的类型化结果。运行 `moon update` 和 `python scripts/alerts.py`，即可在临时工程用发布包复验七组决策。[构建与导出示例](USAGE.md#让-moonbit-应用核对通知)

## 再改一次模拟周会

每周一 16:00 的温哥华周会与一笔固定在 UTC 23:30–23:45 的占用共用实验室。11 月 9 日这场周会原定次日 UTC 00:00 开始。切换规则后提前到当日 UTC 23:00，新增 15 分钟重叠。

1. 在页面第二部分打开周会预检，或解压运行包，直接打开 `dist/index.html`。默认显示使用真实时区规则的**模拟预约**。
2. 把开会时间改到 16:30，再试 16:45。第一种仍重叠 15 分钟，第二种刚好衔接。查看旧规则和新规则下的 UTC 时段。
3. 选择“例外待核”。取消通知指向错误的场次，工具保留已发现的冲突，同时要求人工复核。下载本次日历和 JSON 可在命令行重新计算。

浏览器直接运行由 MoonBit 编译的预检程序，内置示例和两份温哥华 TZif。数据在本机处理。展开“本地核对自己的 .ics 日历”，可在确认单场地映射后检查本地文件。[输入限制与下载复验](USAGE.md#自己动手复算)

## 如何复现

**运行包**需要 Node.js 22.13 或更高版本才能执行命令。在解压目录运行以下命令，可离线核对文件、8 组核心结果和 4 份日历。检查全部符合预期时返回 0。

```sh
node scripts/review.mjs
```

**从源码构建**需要 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js。CI 固定使用 `moonc v1.0.0-rc3+59b6157b9`，见[工具链清单](toolchain.json)。首次下载依赖需要网络。

```sh
git clone --branch v0.0.26 https://github.com/HhWw96/TzScheduleCheck.git
cd TzScheduleCheck
moon update
moon check --target js --deny-warn
moon test --target js
node scripts/build.mjs
node scripts/review.mjs
```

**单独运行一个例子**，在运行包或已构建的源码目录中执行。以下模拟日历预期输出 JSON，退出码为 1。换成 `moved.ics` 返回 0，换成 `unmatched.ics` 返回 2。

```sh
node dist/calendar.js scripts/calendar/weekly/original.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
```

| 退出码 | 含义 | 处理方式 |
| --- | --- | --- |
| 0 | 检查完整，未发现新增重叠 | 可继续升级检查，已有重叠仍须单独处理 |
| 1 | 检查完整，发现新增重叠 | 根据资源、事件编号和交集协调改期，再次预检 |
| 2 | 输入无效或检查不完整 | 先核对快照、时间歧义、例外记录或扫描上限。保留已经确认的冲突 |

## 公开日程验证了什么

| 来源 | 可核对的事实 | 复验方式 |
| --- | --- | --- |
| [FOSDEM 2026](https://archive.fosdem.org/2026/schedule/) | 1,079 条记录、37 个地点，iCalendar 与 XML 逐条对应 | `python scripts/fosdem.py --live` |
| [PyCon US 2025](https://us.pycon.org/2025/schedule/conference.json) | 24 场教程的起止与已公布 UTC 一致 | `python scripts/public_audit.py --live` |
| [UBC 两次讲座](THIRD_PARTY.md) | 按当地起止固定推算，其中一场的 UTC 时间提前一小时 | 同上 |
| [W3C 周会](scripts/calendar/README.md#每周预约与例外) | 连续四周中两次取消可与公开通知逐项核对 | `python scripts/w3c.py --live` |

[查看公开日程报告](https://hhww96.github.io/TzScheduleCheck/review.html#public)。上述验证由项目自主完成，公开记录不能证明场地独占、实际撞期或第三方采用。冲突、取消和改期演示使用另建的模拟数据。完整交叉验证另需 Python 3.11+。

## 在 MoonBit 中使用

```sh
moon add HhWw96/tzschedulecheck@0.0.26
```

选择 JS 目标。按需在 `moon.pkg` 导入以下包。

```moonbit
import {
  "HhWw96/tzschedulecheck" @check,
  "HhWw96/tzschedulecheck/calendar" @icalcheck,
}
```

- [核心库](pkg.generated.mbti)解析 JSON 或 CSV，也能从类型化预约构造输入。用 `@check.snapshot_from_bytes` 校验快照，用 `@check.check_bytes` 回放，再读 `new_overlaps()`、`affected_events()` 和 `review_issues()`。
- [日历包](calendar/pkg.generated.mbti)可用 `@icalcheck.audit_schedule` 读取类型化场次、诊断、冲突和通知。也可通过 `@icalcheck.preflight` 处理日历、地点映射和两套规则，返回导入记录及预检结果。参考[命令行接入](cmd/calendar/main.mbt)和[浏览器接入](cmd/browser/main.mbt)。

## 范围与验证

核心库按同一独占资源比较半开时段，报告新出现的冲突对。日历包支持单次预约及同一星期几、最多 52 次的每周预约，可处理单次排除、取消与改期。暂不支持容量调度、其他重复规则和自动改期。时区改名需显式提供映射。

[CI](.github/workflows/ci.yml) 在 Windows 和 Ubuntu 分别检查、构建、测试，比较同一提交的回放报告、覆盖点统计和浏览器计算结果。两端各跑 68 项 MoonBit 测试，覆盖率要求至少 90%。另用 Python 标准库 `zoneinfo` 对照实际 TZif，逐对枚举验证。完整命令见[使用手册](USAGE.md)。

[更新记录](CHANGELOG.md) · [发布记录与复验](REVIEW.md) · [MIT 许可证](LICENSE) · [依赖和数据来源](THIRD_PARTY.md)
