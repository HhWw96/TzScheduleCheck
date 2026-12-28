# 日历预检应用

源码用户请先在根目录运行 `moon update` 及 `node scripts/build.mjs`。运行包中已附带独立应用，可以直接运行以下命令。示例返回 1，表示检测到新增重叠。将文件名改成 moved.ics 再检查，返回 0。

```sh
node dist/calendar.js scripts/calendar/weekly/original.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
```

将标准输出保存为 UTF-8 JSON 后，可运行 `node scripts/report.mjs result.json result.html`。如果没有有效时段，请直接查看 JSON 中的原因和去向。下方介绍如何从公开库重新编译。

在自己的 MoonBit 项目中使用 `moon add HhWw96/tzschedulecheck`，导入 `"HhWw96/tzschedulecheck/calendar" @icalcheck`。`@icalcheck.preflight` 接收日历字节、地点映射字节、旧新清单字节和加载函数。函数参数依次为是否读取候选版本和时区名，返回 TZif 字节。调用方式见 [cmd/calendar](../../cmd/calendar/main.mbt)。

以下为可选的独立工程验证。请在项目根目录或解压的运行包中操作。使用 Python 3.11+、MoonBit、Node.js 22.13+。首次安装需要网络，编译后的 JS 与输入文件可单独带到离线电脑。选择一个尚不存在的输出路径。

```sh
moon update
python scripts/calendar_app.py --self-test
python scripts/calendar_app.py --build calendar.js
node calendar.js scripts/calendar/demo.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
```

最后一步返回 1 是预期结果。示例是模拟预约。Lab 被映射为独占的 lab-1。11 月 9 日 16 时的温哥华预约按新规则落到 UTC 23 时，和当日 UTC 23:30 至 23:45 的固定占用重叠。将固定占用起点改为 22:45，结束时刻恰好衔接，返回 0。

## 带进自己的工程

`python scripts/calendar_app.py --export ../tz-calendar` 在新目录生成完整的 moon.mod、moon.pkg 和 MoonBit 源码。进入该目录执行 `moon build . --target js --release --output-json`，用 Node 运行输出中 local/tz_calendar 对应的 JS。工程只声明公开依赖，文件读写、参数与退出状态由 Node 提供。开发者可以在库源码根目录加 `--candidate` 自测未发布版本。

- 四个参数依次为 ICS、UTF-8 JSON 对象、旧快照目录、新快照目录。地点名映射到资源编号，同一编号视为独占，同一间屋子的别名可合并。请先核实资源用途，地点名相同本身无法证明独占。
- 每个事件有唯一 UID、LOCATION、秒精度 DTSTART 和同一时区的 DTEND 或 PT 格式时长。使用 UTC 的 Z 后缀或明确的 IANA TZID。按原始当地时间分别查询两套快照。快照准备见[主说明](../../README.md)。不展开内嵌 VTIMEZONE，不猜测无时区时间。
- 标准输出是一份 JSON。audit 按从 0 起的输入序号记录 UID 和处理结果。report.events 保留换算前的时间、资源和两套规则下的 UTC。只以最外层 exit_code 为准。0 表示检查完整且无新增重叠，1 表示发现新增重叠，2 表示未完成。出现问题时检查 issues 或 error 和 report 内的异常。即使部分数据已经有冲突，整体仍须复核。
- 输入上限为 16 MiB、1 万个组件，地点映射上限为 512 KiB。应使用完整导出，未确认、透明、无法识别的时间、地点或不支持的排程规则都须复核。解析失败、快照缺失时有可能只返回整体错误。不要将本地报告中的 UID 和地点公开。

## FOSDEM 2026

```sh
python scripts/fosdem.py --output audit.json
python scripts/fosdem.py --live
```

用 [大会归档](https://archive.fosdem.org/2026/schedule/) 的 [iCal](https://archive.fosdem.org/2026/schedule/ical) 检查导入，用 [XML](https://archive.fosdem.org/2026/schedule/xml) 的带偏移时间、时长和房间字段独立计算预期。两种格式出自同一发布方。两次检查均从独立应用的输出按 UID 核对原始地点、当地起止、时区和 UTC 起止。可按 UID 在 [reference.json](fosdem/reference.json) 和导出的 audit.json 中追查。发现差异会列出编号和字段。

1. 默认用离线的精简 ICS 和 XML 派生字段，去掉人名和摘要。在线模式重取原始文件并核对[来源指纹](fosdem/sources.json)，将完整日历直接交给 MoonBit。源文件变化或网络失败时请单列为待核实。
2. 仅本样本显式传入 `--fosdem-2026`。核对日历的 Europe/Brussels、逐场的 Europe-Brussels、编号后缀和[官方 CET 说明](https://archive.fosdem.org/2026/schedule/rooms/)。两版 Brussels 快照都与 XML 的 +01:00 对照。普通导入不会套用这一约定。
3. 1,079 条记录涉及 37 种地点文本。scope 为 schedule_only，仅验证导入和换算，无法认定独占或批准房间排程。人为从结果去掉一场、改错地点、将 UTC 错移一小时，核对器应各自定位到对应 UID 和字段。

数据来源为 FOSDEM 2026，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 缩减和转换。详情见 [THIRD_PARTY.md](../../THIRD_PARTY.md)。

## 每周预约与例外

重复规则仅接收 `FREQ=WEEKLY;COUNT=N`，从 DTSTART 起每七个当地日期一次，N 为 1 到 52。用 EXDATE 排除一次，或用同一 UID 和原定的 RECURRENCE-ID 指定例外。取消记录写 STATUS:CANCELLED。改期记录写 STATUS:CONFIRMED 和完整的新起止与地点。原定时间与例外要使用一致的时区。保留原始 UID、原定时间、主记录和例外记录的输入序号，便于从报告回溯。

```sh
node calendar.js scripts/calendar/weekly/original.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b 2026-11-01 2026-12-01
```

两个可选日期限定**实际起点**，含首日、不含末日。当地预约用所在时区日期，固定 UTC 占用用 UTC 日期。先处理所有例外再筛选，因此移入和移出都按新时间判断。此筛选用于核对起点，可能漏掉窗口外开始的跨界占用。正式重叠检查请省略日期，对完整输入执行。有效场次为零时 report 可以为空，仍保留 audit。单项排除、取消、替换和范围外分别显示 excluded、cancelled、replaced 和 outside。

**模拟**占用仅见 [weekly](weekly)。每周温哥华 16 时的预约和 11 月 9 日 UTC 23:30–23:45 的独占占用返回 1。把文件名换为 cancelled.ics、moved.ics、unmatched.ics，依次得到 0、0、2。两端周不变，改期后只有一次 17 时的预约。未匹配的取消会保留查到的重叠，整体结果优先为 2。无上限、其他频率、RANGE、矛盾例外和超限系列都要求复核。独立核对用 Python zoneinfo 从同一 TZif 解码并逐对检查 UTC 区间。

## W3C 四周记录

```sh
python scripts/w3c.py --output four-weeks.json
python scripts/w3c.py --live
```

由[周会邀请](https://lists.w3.org/Archives/Public/www-style/2026Jul/0002.html)和 [10 月 28 日](https://lists.w3.org/Archives/Public/www-style/2026Oct/0007.html)、[11 月 4 日](https://lists.w3.org/Archives/Public/www-style/2026Oct/0009.html)两条取消通知重建四周输入。只取 2026 年 10 月 21 日至 11 月 11 日间四个星期三，其余日期超出核对范围。对照依据为[逐场日历](https://www.w3.org/events/meetings/f7fc20fd-5d9e-4427-94cd-34268db72ca8/past/?page=2026)公布的起止、偏移和状态，见[来源与摘要](w3c/sources.json)和[四场预期](w3c/reference.json)。在线复验重新解析 7 个页面的有关字段，同时输出当前摘要。

10 月 21 日和 11 月 11 日有效，10 月 28 日与 11 月 4 日取消。纽约当地正午对应 16:00 或 17:00 UTC，属于正常换季。此组只检查日历状态，无法证明实际出席、会议室独占或时区升级导致事故。离线文件由上述事实重建，未转载原始邮件或网页。
