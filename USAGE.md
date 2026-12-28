# TzScheduleCheck 使用手册

[快速上手](README.md) · [交互预检](https://hhww96.github.io/TzScheduleCheck/) · [日历导入](scripts/calendar/README.md)

## 自己动手复算

打开[在线演示](https://hhww96.github.io/TzScheduleCheck/)或运行包的 `dist/index.html`，两者均在浏览器中运行 MoonBit 代码，仅内置温哥华快照。公开链接会打开外部网页。可选自建跨日案例、历史冬季或自填整秒 UTC。下载输入和结果后，在运行包根目录用以下 PowerShell 命令复核。请按实际下载位置调整路径。

```powershell
$p = Get-Content -Raw ./instant.json | ConvertFrom-Json
node dist/tzschedule.js display --old "examples/tzdb/$($p.old)" --new "examples/tzdb/$($p.new)" --zone $p.zone --utc $p.utc
```

“本地核对自己的 .ics 日历”只支持 UTF-8、单个不超过 256 KiB 的完整日历、单个独占场地、UTC 和 America/Vancouver。先选文件，再填写与 LOCATION 一致的场地名称，确认映射到 `room-1` 后点击检查。修改文件或场地会撤销确认。页面不上传文件。检查结果包含日历标识、时间及诊断，下载后请自行保管。

可先用 `scripts/calendar/weekly/original.ics` 和场地 `Lab` 试验。保存场地映射为 `rooms.json`，报告为 `calendar-audit.json`。将下面的路径换成自己的输入，即可在终端复算同一份报告。模拟原始周会预期退出码 1。改期示例返回 0，未匹配取消返回 2。

```sh
node dist/calendar.js scripts/calendar/weekly/original.ics rooms.json examples/tzdb/2026a examples/tzdb/2026b
```

日历预检使用场地占用语义。核对固定 UTC 场次的当地通知请用上方单时刻查询，或运行下方独立应用。多场地映射和其他时区请使用[命令行导入](scripts/calendar/README.md)。

## 让 MoonBit 应用核对通知

独立示例的[业务代码](cmd/notify/main.mbt)直接调用日历包。程序只生成供复核的记录，不发送消息。已发布版请在运行包或源码包根目录执行以下命令，使用 Node.js 22.13+、Python 3.11+ 和 MoonBit 工具链。

```sh
moon update
python scripts/alerts.py --build notify.js
node notify.js scripts/calendar/weekly/unmatched.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b America/Vancouver
```

第二步在临时目录新建模块，执行 `moon add --no-update HhWw96/tzschedulecheck@0.0.26` 并检查、构建及测试。七组应用输入包含历史冬季、公开时刻、模拟周会、改期、取消、未匹配取消和未知地点。已存在的输出文件不会被覆盖。第三步应返回 2，结果仍含一对 900 秒重叠和一条提醒。将文件换成 `moved.ics`，重叠消失，固定 UTC 占用的通知仍需复核，返回 0。

需要编辑示例时执行 `python scripts/alerts.py --export my-notices`，在新目录中使用 `moon test --target js` 和 `moon build --target js`。导出内容只有应用、单元测试和模块配置。仓库的 `python scripts/alerts.py --candidate` 仅供开发者在发布前将候选库联编。

### 同一笔预约可以问三个问题

把 Nextcloud 示例的 2026-11-01T20:00:00Z 作为开始时间，给模拟资源添加 15 分钟占用。脚本生成这一输入，资源与时长均为自建。

| 要核对什么 | 使用方式 | 结果 |
| --- | --- | --- |
| UTC 区间有没有动 | v0.0.23 已有的区间检查 | 没有，新增冲突 0 |
| 新版当地时间是多少 | 单独用 2026b 换算 | 13:00 |
| 历史通知是否要核对 | 双快照显示比较 | 12:00 变为 13:00，标为 REVIEW_NOTICE |

`@icalcheck.audit_schedule` 通过 `display_zone` 参数接收查看者所在时区。省略它就不生成通知。上层 `complete` 和 `exit_code` 包含导入错误，`check` 仅反映可以解析的记录。可直接访问 `audit`、`issues`、`display_changes`、`new_overlaps()` 和 `affected_events()`。先处理 REVIEW_INPUT，其次处理 RESCHEDULE，同时保留可确认的通知。原 `preflight` 返回值与默认报告保持兼容。

## 固定 UTC 预约，核对通知上的当地时间

使用 Node.js 22.13 或更高版本，在解压目录执行以下命令。

```sh
node dist/tzschedule.js display --old examples/tzdb/2026a --new examples/tzdb/2026b --zone America/Vancouver --utc 2026-11-01T20:00:00Z
python scripts/test_display.py
```

第一条命令只需要一个时刻。输出的 `before.wall_time` 为 12:00，`after.wall_time` 为 13:00，偏移从 −28800 变为 −25200 秒，`delta_seconds` 为 3600，返回 0。UTC 采用 1970 至 2099 年的整秒格式 YYYY-MM-DDTHH:MM:SSZ。必须显式提供两份清单都有的显示时区。缺少数据或格式错误返回 2。

| 来源或对照 | UTC | 2026a 温哥华 | 2026b 温哥华 |
| --- | --- | --- | --- |
| [Nextcloud Calendar #9142](https://github.com/nextcloud/calendar/issues/9142) | 11 月 1 日 20:00 | 12:00 | 13:00 |
| [Cal.diy #30104 原预约及改期](https://github.com/calcom/cal.diy/issues/30104) | 11 月 23 日 00:00 和 01:00 | 前一天 16:00 和 17:00 | 前一天 17:00 和 18:00 |
| [BC LCFS #5125 验收例](https://github.com/bcgov/lcfs/issues/5125) | 12 月 1 日 18:00 | 10:00 | 11:00 |
| 自建跨日对照 | 11 月 23 日 07:30 | 22 日 23:30 | 23 日 00:30 |

表内均为 2026 年。第二条命令使用 Python 3.11+ 的 zoneinfo 读取相同的 TZif 文件，比对两版每个时刻的日期、时间、秒偏移和数据摘要。共 4 个公开时刻和 5 个自建对照，6 个开始端改变，含 1 个跨日。为验证区间，脚本给每条输入分配独立模拟资源和 1 秒长度。另有 1 条仅在结束端发生改变。2024 年冬季两版均为 UTC−8，可以识别把 UTC−7 套给所有日期的错误。详见[事实与快照摘要](scripts/display_cases.json)。

将 `--utc 时刻` 换成 `--workload 文件.json`，可分别读取 `display_changes` 和 `check`。前者只含两侧均已解析、UTC 区间相同且至少一端当地显示改变的固定 UTC 预约。后者保留原来的冲突和诊断。先检查完整性，再处理通知。单独改变通知不计入 `changed_events` 或 `affected_events`。有新增冲突返回 1，不完整优先返回 2。原来的 `check` 命令不需要新参数。

MoonBit 通过 `@check.snapshot_from_bytes` 验证两侧显示时区，调用 `@check.compare_instant(utc, zone, before, after)` 或 `result.display_changes(zone)`。不要给 UTC 日历记录追加 TZID。

## 获取 v0.0.26

从 [GitHub Release](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.26) 下载 `TzScheduleCheck-0.0.26.zip`，解压后可直接运行下方示例。源码包名称以 `-source.zip` 结尾，使用前需先构建。

在 MoonBit 项目中运行 `moon add HhWw96/tzschedulecheck@0.0.26`，在 `moon.pkg` 中导入 `"HhWw96/tzschedulecheck" @check`，即可使用 `@check.parse_workload`、`@check.parse_manifest` 和 `@check.check`。选择 JS 目标。[Mooncakes 模块文档](https://mooncakes.io/docs/HhWw96/tzschedulecheck@0.0.26)

要直接检查 iCalendar，在 `moon.pkg` 中导入 `"HhWw96/tzschedulecheck/calendar" @icalcheck`。调用 `@icalcheck.preflight` 可从内存读取日历和时区快照。[完整调用示例](cmd/calendar/main.mbt)和[接口定义](calendar/pkg.generated.mbti)随源码提供。

## 在 MoonBit 中构造预约

使用 `@check.encode_bookings([Local("class","room","2026-11-09T16:00:00","America/Vancouver",3600), Utc("hold","room","2026-11-09T23:30:00Z",900)])` 生成经过校验的 JSON 字节。最后一个参数是秒数。预约编号必须唯一。

`@check.snapshot_from_bytes(manifest, ids, files)` 接收清单字节、所需时区名数组和以时区名为键的字节映射，逐份校验 TZif。然后调用 `@check.check_bytes(data, before, after)`。CSV 输入加 `csv=true`。输入错误抛出 InputError，业务判断读取 exit_code()。完整的[独立工程示例](scripts/consumer.mbt.in)从 moon-ical 解析出的 UID 构造预约，直接调用这套接口并复核 8 份旧样本。

## 核对公开日程

当温哥华取消秋季回拨，同一教室相隔一周、当地开始时间相同的两场讲座会怎样变化？按当地时间固定建模，第一场 UTC 不变，第二场提前一小时并跨过 UTC 日期。两场彼此没有新增重叠。场地的原始系统记录未公开，因此这里检验的是规则差异。模拟占用和改期另见下方演示。

```sh
python scripts/public_audit.py
python scripts/public_audit.py --live
```

从运行包根目录执行，源码工程先构建。第一条命令只用离线 PyCon 样本。第二条需联网，向两个来源站点读取公开数据，将当次结果与[已核对的汇总](scripts/public-evidence.json)比对。Python 3.10+ 的 zoneinfo 分别加载两套固定快照，独立核对结果。来源不可用、字段变化或核对失败时命令报错。在线核对与离线回归分开，原网站的变更不会改变既有回归输入。

## 先找需要处理的预约

选择房间后查看时间轴上方的统计，勾选“只看受影响预约”。展开准确起止时间可查看每笔受影响的原因。顶部统计仍是整份日程。早期不含 `affected_events` 的报告保留原有时间轴，不提供这一筛选。

在 MoonBit 中调用 `result.affected_events(resource_id="demo-room")`，省略参数则查询全部资源。返回独立的 `Array[AffectedEvent]`。命令行 JSON 使用同名字段 `affected_events`，包含旧新 UTC 起止、`time_changed`、`needs_review` 和 `new_conflict_count`。判断需核对的原因时结合 `review_issues()`。结果按预约去重，原有重叠本身不算新增。

例如温哥华“加入占用”的 2 笔时间变化加上 1 笔固定 UTC 的冲突另一方，共有 3 笔受影响预约、1 对新增冲突。改期后仍有 2 笔时间变化，但没有新增冲突。达到扫描上限时清单只反映已检查的部分，即使当前房间清单为空也须检查全局完整性。

## 在 MoonBit 中读取结果

`check(...)` 返回的 `CheckResult` 可直接用于业务判断。先读 `exit_code()` 和 `impact().complete`。用 `new_overlaps()` 取得资源、两个预约编号、UTC 起止和重叠秒数。用 `review_issues()` 读取每一侧的失败原因和 UTC 候选。单个预约可能在两版规则中都需要处理。扫描截断是全局状态，单独读 `impact().truncated`。返回列表为独立副本。

## 持续集成

[查看公开检查记录](https://github.com/HhWw96/TzScheduleCheck/actions/workflows/ci.yml)。主分支推送、拉取请求和手动触发都会运行只读检查。Windows 和 Ubuntu 各自安装校验过的 MoonBit 工具链及固定版本的依赖，在临时目录生成命令行报告。独立工程逐项核对本轮结果，再与仓库的预期报告对照。将模拟冲突的预期判定临时改错，检查应能发现差异。最后比较同一提交的两份业务结果摘要。

本仓库提供本地持续集成入口 `python scripts/ci.py`，执行格式、严格类型检查、MoonBit 测试、构建和 Python 交叉检查。安装工具链、Node 和 Python 后在仓库根目录运行。也可用 `git -c core.hooksPath=scripts/hooks push origin HEAD:main` 仅对本次推送启用检查。该钩子检查当前分支且要求工作区干净。

### 在不同机器上核对同一份结果

解压运行包后执行 `python scripts/portability.py`。源码工程需先构建。脚本只改变子进程的 `TZ`，不会修改电脑时区。它先检查 Node.js 实际使用的时差，再在 UTC、温哥华和加德满都各跑 7 组，共 21 次。每组都核对真实的进程退出码与完整 JSON，脚本本身在所有断言通过时返回 0。

| 模拟场景 | 命令行预期 | 需要核对的事实 |
| --- | --- | --- |
| 跨日期、加入占用、首尾相接 | 0 → 1 → 0 | 同一笔当地预约跨过 UTC 午夜。固定占用造成 900 秒重叠，改至刚好接壤后消失。 |
| 仅 UTC 固定 | 0 | UTC 预约不移动。 |
| 时间缺失或有两个候选 | 2 | 两笔需要决定，已选定的另一笔可正常换算。 |
| 扫描上限 | 2 | 已检查 50,000 对，尚未发现新增冲突，不能据此放行。 |
| 冲突输出上限 | 2 | 保留已确认的 1,000 对。仍有未检查部分，先处理完整性。 |

每个系统分别生成 `dist/ci-result.json`。两端对照同一提交的 8 份常规报告、以上 7 份边界报告、独立应用的导入与周会结果、两组新增公开样本，以及由当次结果生成的离线 HTML，保存各自的 CLI 摘要。版本和业务结果必须一致，编译产物按平台记录。运行环境、平台工具链及依赖校验值见 [toolchain.json](toolchain.json)。

## 让一个新项目检查升级

从运行包或源码根目录执行以下命令。需要 MoonBit、Node.js 22+ 与 Python 3.10+。

```sh
moon update
python scripts/consumer_check.py
```

脚本在空目录创建独立项目，用 `moon add` 安装本版公开包。示例源码在 `scripts/consumer.mbt.in`，直接调用库读取 JSON 和 CSV，核对全部 8 份结果。检查完整且无新增冲突才继续（CONTINUE），出现新增冲突则改期（RESCHEDULE），信息不全则暂停核对（REVIEW）。这是集成自测，脚本成功说明判定符合预期。实际发布流程应按每份日程的退出码处理，不能用自测进程的退出码替代业务判断。源码发布前用 `--candidate` 检查本地版本。

## 打开离线报告

解压运行包，双击 `dist/review.html`。依次点“原始日程”“加入占用”“改期复检”，对照 UTC 时间轴上的橙色重叠标记。“公开日程”可按资源切换，“待确认”展示夏令时造成的歧义。顶部汇总覆盖整份日程，时间轴按资源显示。所有数字取自 MoonBit 的检查结果。

```sh
node scripts/report.mjs --demo demo.html
node scripts/report.mjs verification/paraguay.json local.html
```

第二条命令也可读取自行保存的 `--format json` 报告（v0.0.6 及以上，需含 summary）。HTML 包含预约标识、资源和时间，分享前请检查数据。输入错到无法生成日程摘要时，先在命令行处理。

## 离线验收速查

从本版 GitHub Release 下载不带 `-source` 的 ZIP，先用发布页的 .sha256 文件核对归档，再解压。演示只需要 Node.js 22 或更高版本，无需登录或联网。

1. 双击 `dist/review.html`。“公开日程”先查看四组核对结果。在“原始日程”中，两场本地活动的 UTC 时间都提前一小时，仍然首尾相接。
2. 切换到“加入占用”。模拟占用从 UTC 18:00 到 18:30，第一场活动变为 18:15 至 18:45。两条橙色斜纹对应同一对预约，重叠 15 分钟。
3. 切换到“改期复检”。模拟占用改到 17:45 至 18:15，新增冲突消失。“公开日程”对照 24 场 PyCon 教程，“待确认”演示有歧义时暂停。
4. 在解压目录运行以下命令，核对归档内部文件、8 份命令行结果和重新生成的 HTML。

```sh
node scripts/review.mjs
```

成功时输出 `8/8 cases verified` 并返回 0。使用 `--json` 可读取机器结果。这里检查的是示例是否符合预期，单份日程的业务退出码仍按下文的 0、1、2 判定。另有 4 份日历从 ICS 重新生成并逐项比对。离线报告含 11 个选项，PyCon 的 CSV 和 JSON 分开复验、合并展示。

**证据边界。** 公开教程用于验证原始 UTC 记录和输入格式。新增冲突来自真实规则与模拟预约的组合，未声称有场馆实际事故或独立用户采用。独立工程演示的是 Mooncakes 包的可接入性。

## 三步复现一次改期

2026 年加拿大不列颠哥伦比亚省取消秋季回拨。用两版真实时区数据回放一组**模拟场地预约**。两场按当地时间固定的活动都提前了一个小时，仍然首尾相接。再加入一笔固定 UTC 的占用，才产生重叠。数据与假设见 [来源说明](THIRD_PARTY.md)。

```sh
node dist/tzschedule.js check --old examples/tzdb/2026a --new examples/tzdb/2026b --workload examples/vancouver-control.json
node dist/tzschedule.js check --old examples/tzdb/2026a --new examples/tzdb/2026b --workload examples/vancouver-conflict.json
node dist/tzschedule.js check --old examples/tzdb/2026a --new examples/tzdb/2026b --workload examples/vancouver-fixed.json
```

| 输入 | 固定 UTC 占用 | UTC 区间变化 | 新增冲突 | 退出码 |
|---|---|---|---|---|
| control | 无 | 2 笔 | 0 对 | 0 |
| conflict | 18:00–18:30 | 2 笔 | 1 对，18:15–18:30 | 1 |
| fixed | 17:45–18:15 | 2 笔 | 0 对 | 0 |

三个输入都是独立检查。改期由人完成，工具只做复检。第二条命令返回 1 符合预期。真实工作负载另用 PyCon 的 24 场公开教程作对照。
JSON 的 `summary.changed_events` 仅统计两侧均可判定且 UTC 起点或终点发生变化的预约，每笔只计一次。显示偏移变化不算 UTC 位移。`unresolved_events` 统计无法在两侧完成判定的预约。即使它为零，扫描截断时也会返回 `complete=false` 和退出码 2，此时数字仅为已查到的结果。

## 运行示例

在构建后的源码目录或解压后的运行包根目录执行：

```sh
node dist/tzschedule.js check --old examples/tzdb/2024b --new examples/tzdb/2025a --workload examples/paraguay.json
```

这个示例用巴拉圭真实的规则变更和合成的预约。09:00 的 Asunción 墙钟预约从 13:00Z 移到 12:00Z，UTC 固定预约仍在 12:30Z。旧版两个区间在 13:00Z 相接，新版重叠 15 分钟，命令有意返回 `1`。

| 运行用例 | 冲突结果 | 退出码 |
|---|---|---|
| `examples/paraguay.json` | 一对新增冲突，`[12:30Z, 12:45Z)` | 1 |
| `examples/chile.json` | 显式迁移至 Coyhaique 的预约新增一对冲突，重叠 15 分钟 | 1 |
| `examples/pycon-us-2025-tutorials.json` 与 `.csv` | 24 条公开教程日程均与旧 UTC 区间吻合，零新增冲突 | 0 |
| `examples/dst.json` | 跳过的时间和未选策略的重复时间需要处理 | 2 |

将 `--format json` 附在命令尾部可获机器可读报告，默认是文本。`node dist/tzschedule.js --help` 显示用法。样本来源、合成和真实数据的边界见 [THIRD_PARTY.md](THIRD_PARTY.md)。本版尚无经维护者确认的真实新增冲突样本。

## 检查自己的日程

建立一份 UTF-8 JSON 文件。资源 ID 表示一个独占的设备、房间或维护窗口；同一资源应始终使用同一个 ID。逐实例提供开始时间和经过秒数，或为本地事件提供独立的墙钟结束。一个事件只能关联一个资源。

```json
{
  "schema_version": 1,
  "events": [
    {
      "event_id": "local-appointment",
      "resource_id": "room-01",
      "anchor": "local",
      "start": "2025-04-01T09:00:00",
      "duration_seconds": 2700,
      "tzid": "America/Asuncion"
    },
    {
      "event_id": "utc-reservation",
      "resource_id": "room-01",
      "anchor": "utc",
      "start": "2025-04-01T12:30:00Z",
      "duration_seconds": 1800
    }
  ]
}
```

- `local` 固定墙钟时间，`start` 格式为 `YYYY-MM-DDTHH:MM:SS`，必须指定 `tzid`。
- `utc` 固定绝对时间，`start` 必须为 `YYYY-MM-DDTHH:MM:SSZ`。可选 `tzid` 仅用于显示当地偏移。UTC 时间始终不动。
- 如果某地在新版使用新的 TZID，可用 `new_tzid` 指定该事件的候选版时区，旧版仍使用 `tzid`。不指定时保持原 TZID。程序不从名称或地理位置推测迁移。在智利 Aysén 例中，用 `--old examples/tzdb/chile-2025a --new examples/tzdb/chile-2025b --workload examples/chile.json`，只迁移明确指定的预约。
- 当地开始时间不存在时记为 `gap`。有多个 UTC 候选时，必须明确提供 `"fold": "earlier"` 或 `"fold": "later"`。报告列出两版各自的全部有效候选。普通时间上的 `fold` 选择不改变结果。
- 对 `local` 事件，可以用同一 TZID 下、无偏移的 `end` 代替 `duration_seconds`。重复的结束时间用独立的 `end_fold` 选择。夏令时跳时日的 01:30–03:30 墙钟区间可以只经过 1 小时。墙钟结束缺失或重复未选时分别记为 `end_gap`、`end_fold_requires_policy`。两个端点解析后的实际区间仍须大于零且不超过七天。
- 可选 `baseline` 对象接收旧系统实际保存的 `start_utc` 和 `end_utc`，格式均为带 `Z` 的秒级 ISO 时间。若与旧版回放不符，报告会列预期和观察区间，并把该事件的旧基线判为不可用（退出 2）。请从原系统导出这些值；用待检查工具自行推算不能提供独立证据。
- ID 区分大小写，`event_id` 在整个文件内唯一。时长为 1–604800 秒。版本 1 支持 1970–2099 年的开始时间、最多 10,000 条实例、每套快照 64 个不同 TZID 和 4 MiB 输入。请在导出时展开重复日程，保留原始锚定意图和起始时区。

### 直接读取 CSV

```sh
node dist/tzschedule.js check --old examples/tzdb/2024b --new examples/tzdb/2025a --workload examples/pycon-us-2025-tutorials.csv --input-format csv --format json
```

使用 UTF-8、逗号分隔、首行字段名。支持 BOM、LF 和 CRLF。字段内的逗号需要双引号，双引号本身写成 `""`。每行填写 `event_id`、`resource_id`、`anchor`、`start`，并按与 JSON 相同的规则在 `duration_seconds` 和 `end` 中选一项。可选列为 `tzid`、`fold`、`end_fold`、`new_tzid`、`baseline_start_utc` 和 `baseline_end_utc`。空单元格视为缺省，旧 UTC 起止要一起填写。报告记录输入格式和原文件的 SHA-256。

### 准备时区快照

每套数据是一份 `manifest.json` 加 `zones/` 目录。`zones` 在清单内是从 TZID 到小写 SHA-256 的映射。每个被引用的时区文件必须命中其清单散列：

```text
snapshot/
  manifest.json
  zones/
    America/
      Asuncion
```

```sh
python scripts/prepare_snapshot.py --release 2024b --zoneinfo path/to/compiled-zoneinfo --zone America/Asuncion --out snapshots/old
```

用固定 `tzdata` wheel 创建快照时，改用 `--wheel FILE --wheel-sha256 SHA256`，并核对 wheel 内的版本标识。源树有 `tzdata.zi` 时，脚本也核对它的版本行。需要分别为旧版和新版生成目录。TZif 自身没有发行标签，清单和报告哈希证明本次使用的具体字节，数据来源仍由提供者负责。只支持带 POSIX footer、没有闰秒表的 TZif v2/v3。

## 结果如何判读

| 退出码 | 含义 |
|---|---|
| `0` | 全部事件在两版均可计算，且没有新增的同资源重叠。既有冲突可能依然存在。 |
| `1` | 比较完成，至少发现一对新增同资源重叠。 |
| `2` | 比较不完整或输入无效。即使报告中已有确认的新增冲突，`2` 仍优先。 |

区间定义为 `[start, end)`，相接不视为冲突。固定时长按经过秒数计算，墙钟结束时两版分别解出 UTC 端点。报告的结束偏移取排他终点那一刻的偏移。每对事件在新版重叠、旧版两条都已解析且不重叠，才算新增。旧版未解析而新版重叠的事件对会单独计入 `overlaps_without_old_baseline`。报告按字典序稳定输出，相同字节不受本机时区或当前日期影响。对比最多检查 50,000 个新版重叠对并保留 1,000 对新增冲突，达到上限且还有结果待检查时退出 `2`，汇总是部分结果。

核心库处理已展开的独占预约。独立应用支持单次预约和每周同一天、最多 52 次的有限系列，能处理单次排除、取消和改期。暂不处理资源容量、多资源事件、自动识别时区改名、其他重复规则和自动改期。导出的 UTC 时刻和 TZID 不能单独证明当初采用了哪种锚定语义。

## 核心路径测试

在源码根目录运行以下命令，检查 CSV 转义、DST 跳时和重复时段、每周预约例外、时区快照与退出码。另有 16 组独立逐对计算测试，覆盖 512 笔模拟预约。GitHub Actions 分别在 Windows 与 Linux 跑发布模式和覆盖率测试，要求覆盖点命中率至少 90%，并核对两端的业务报告和覆盖点计数。

```sh
moon test --target js --release
moon coverage clean
moon test --target js --enable-coverage
moon coverage report -f summary
```

## 构建与验证

源码验证固定使用 `moonc v1.0.0-rc3+59b6157b9`。准确版本、二进制及 core 摘要见 [toolchain.json](toolchain.json)。用 [官方工具链](https://www.moonbitlang.com/download/) 和 Node.js 22.13+ 可直接构建两个命令行应用、交互预检页及报告和复验示例。

```sh
moon update
moon fmt --check
moon check --target js --deny-warn
moon test --target js
node scripts/build.mjs
node scripts/review.mjs
```

若要在全新工具链下复验，使用 Python 3.12 和 Node.js 24 运行 `python scripts/hosted.py`。公开下载入口可能随时间更新，文件摘要不匹配时会停止。已有经核验的归档可放在环境变量 `TZ_CI_DOWNLOADS` 指向的目录中，仍逐一核验。

不同平台的编译器可能生成字节不同的 JavaScript。源码构建写入本机三个程序的摘要到 `dist/build.json`，复验还会逐一核对版本和业务结果。运行包按随附的 `SHA256SUMS.txt` 核对原始发布文件。

若依赖已下载，构建可加 `--frozen`。若 `moon` 不在 PATH 中，可通过环境变量 `TZ_MOON` 指定可执行文件路径。Python 对照用 `zoneinfo.ZoneInfo.from_file` 分别读取两份实际 TZif，并逐对穷举比较，独立核对 MoonBit 的 UTC 候选、偏移、时长、冲突集合和退出码。

执行 `python scripts/release.py --frozen` 可重复验收、打包并在新解压目录复跑示例。每版生成运行包 `dist/TzScheduleCheck-0.0.x.zip`、源码包 `dist/TzScheduleCheck-0.0.x-source.zip`，以及含测试数、包摘要和复跑退出码的 `verification/releases/v0.0.x/delivery.json`。版本变化见 [CHANGELOG.md](CHANGELOG.md)。
