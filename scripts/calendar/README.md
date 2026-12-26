# 日历预检应用

从安装公开库开始。请在项目根目录或解压的运行包中操作。使用 Python 3.11+、MoonBit、Node.js 22.13+。首次安装需要网络，编译后的 JS 与输入文件可单独带到离线电脑。选择一个尚不存在的输出路径。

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
