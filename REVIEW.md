# 时区升级前，用五分钟核对一间房的预约

先用 [Nextcloud 的公开时刻](https://github.com/nextcloud/calendar/issues/9142)核对 12:00 到 13:00 的变化。切到“跨午夜”，确认两版当地日期不同。再切到“历史冬季”，两边应均为 UTC−8。点击下载输入和结果，可在[终端复核](USAGE.md#自己动手复算)。

[直接在浏览器中试用](https://hhww96.github.io/TzScheduleCheck/)，或打开运行包的 `dist/index.html`。在第二部分点“改到 17:00 复检”，再将时间改为 16:30 和 16:45，对照 15 分钟重叠和首尾相接的区别。点击“下载日历”和“下载检查结果”可以保留用于复算的输入和输出。下表使用另一页的详细报告。

一场温哥华周会约在每周一 16 时。时区规则变化后，哪一周会和已经固定的占用撞在一起？如果只改其中一场，其他周会不会跟着变？

从 [v0.0.26 发布页](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.26) 下载 `TzScheduleCheck-0.0.26.zip`。对照同页的 SHA-256，解压后打开 `dist/review.html`。以下演示从打开文件开始，查看报告无需网络。

| 用时 | 点击 | 重点核对 |
| --- | --- | --- |
| 第 1 分钟 | 公开日程 | FOSDEM 1,079 场逐条核对。W3C 的 10 月 28 日与 11 月 4 日两场取消，前后两场有效。PyCon 有 24 场可以核对原始 UTC。UBC 两场讲座按当地时间固定推算，第二场提前 60 分钟，两场之间没有新增重叠。 |
| 第 2 分钟 | 周会重叠 | 切换到**单独构造的模拟预约**。温哥华 11 月 9 日 16 时，从旧规则的次日 UTC 00:00 变成当日 23:00。这间房在 UTC 23:30–23:45 已有固定占用。两处斜纹对应同一对冲突，返回 1。 |
| 第 3 分钟 | 单次取消 | 选 11 月 9 日，只剩固定占用。再点 2 日、16 日，周会仍保留。返回 0。 |
| 第 4 分钟 | 单次改期 | 只把 9 日那场改为当地 17 时。旧时段释放，改期后的会议只出现一次。新重叠归零，返回 0。 |
| 第 5 分钟 | 例外待核 | 取消通知指向没有例会的 10 日，9 日的重叠仍显示。整体返回 2，先复核。还可点“待确认”查看当地时间不存在或有歧义的情形。 |

## 让程序现场复算

在解压目录用 Node.js 22.13+ 运行 `node scripts/review.mjs`。它核对包内清单、8 份核心结果、4 份日历和重新生成的 HTML。自检全部符合预期才返回 0，单份日程的业务退出码另行判定。下方示例按原预约、取消、改期和无法匹配的取消依次运行，预期为 **1、0、0、2**。

```sh
node dist/calendar.js scripts/calendar/weekly/original.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
node dist/calendar.js scripts/calendar/weekly/cancelled.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
node dist/calendar.js scripts/calendar/weekly/moved.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
node dist/calendar.js scripts/calendar/weekly/unmatched.ics scripts/calendar/rooms.json examples/tzdb/2026a examples/tzdb/2026b
```

在 JSON 的 audit 中查找 `20261109T160000`，对照原始 UID、原定场次与例外序号。用最外层 exit_code 决策。对有有效时段的结果文件运行 `node scripts/report.mjs result.json result.html` 可生成单份离线图。检查不完整时，即使局部存在重叠也优先返回 2。发给他人之前先核实标识和时间能否公开。

### 独立通知应用

执行 `moon update` 和 `python scripts/alerts.py`。核对七组输出。模拟周会改期以后，场地冲突已解除，固定占用仍需核对通知。未匹配的取消优先提示数据不完整，同时保留冲突和通知。详见[通知核对示例](USAGE.md#让-moonbit-应用核对通知)。

v0.0.24 的 README 沿用了前一版的测试计数。该版[实际运行](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52284836432)为 62 项，覆盖 1,392 / 1,514 个点。

## 空工程与独立对照

如果拿到的是源码，请先用 MoonBit 和 Node.js 22.13+ 执行 `moon update`、`node scripts/build.mjs` 和 `node scripts/review.mjs`。这样可直接复现所有离线示例。

另行验证公开依赖时，安装 MoonBit 和 Python 3.11+ 后，在解压目录执行下列命令。首次安装需要网络。自检从公开库构建独立的 MoonBit 应用，校验日历和四份回放。另用 Python zoneinfo 读取相同的 TZif，以逐对枚举计算交集。

```sh
moon update
python scripts/calendar_app.py --self-test
python scripts/calendar_app.py --export ../tz-calendar
```

最后一步导出可自行修改的工程，需要一个未占用的目录名。可在该目录执行 `moon build . --target js --release --output-json`。用自己的日历、地点映射和快照替换示例，见[独立应用说明和支持范围](scripts/calendar/README.md)。完整性检查覆盖同一星期几且次数有限的每周预约。指定日期只筛起点，检查跨界占用时请用完整日历。

## 追溯公开证据

- [FOSDEM 2026](https://archive.fosdem.org/2026/schedule/) 的 iCalendar 和 XML 来自同一发布方。执行 `python scripts/fosdem.py --live` 重取原始文件。逐条核对 UID、地点、当地起止和 UTC 起止，差异可定位到场次和字段。37 种地点写法无法证明独占。见[离线依据](scripts/calendar/fosdem/sources.json)。
- [W3C CSS 周会](https://www.w3.org/events/meetings/f7fc20fd-5d9e-4427-94cd-34268db72ca8/past/?page=2026)只核对 2026 年 10 月 21 日至 11 月 11 日的四场。执行 `python scripts/w3c.py --live`，将邀请与取消通知重建的输入对照四份单场页面。去掉第一条取消通知会多出 10 月 28 日这一场。两场有效会议的 UTC 差异来自纽约正常换季。见[原始链接与摘要](scripts/calendar/w3c/sources.json)。
- 以上命令去掉 `--live` 使用随包数据。来源变更、下载失败或字段无法解释均须单列为未核实，不能并入已验证样本。自测只说明项目在这些数据上的行为。
- [PyCon 公开日程](https://us.pycon.org/2025/schedule/)的固定快照有 205 条记录，181 条不属于教程。余下 24 条全部已公开且未取消，保留房间、事件标识和起止时间等必要字段。核对规则见 [导入脚本](scripts/import_pycon.py)。
- UBC [第一场](https://phas.ubc.ca/astro-colloquium-wendy-freedman)和[第二场](https://phas.ubc.ca/astro-colloquium-lisa-dang)均纳入核对。按当地时间固定这一假设，用 IANA 2026a 和 2026b 分别推算 UTC。公开页面没有给出预约系统保存的旧 UTC 或场地独占规定。只分发[汇总与字段摘要](scripts/public-evidence.json)，不随包分发网页和提取的排程。
- 使用 Python 3.10+ 执行 `python scripts/public_audit.py --live` 可联网核对三处来源。页面失效或内容变更会停止核验。去掉 `--live` 只复验随包的 PyCon 样本。模拟冲突、改期和截断检查均可离线复现，属于项目自测，不能作为场地事故或外部采用的证据。

## 查验发布与持续集成

打开本版发布页的提交及 GitHub Actions 链接。核对同一提交的两项系统检查和 `compare` 都已成功，再对照[交付记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.26/verification/releases/v0.0.26/delivery.json)中的运行包和源码包摘要。[依赖与输入许可](THIRD_PARTY.md)和 [MIT 许可](LICENSE)随包保留。

运行 `python scripts/portability.py` 复验 7 组边界条件 × 3 个进程时区。达到 50,000 对扫描上限或 1,000 对输出上限，都必须返回 2，并保留已确认的冲突。Windows 和 Ubuntu 分别核对后比较业务结果。

安装 MoonBit 后运行以下两条命令。它们在一个空工程安装指定版本的 [Mooncakes 库](https://mooncakes.io/docs/HhWw96/tzschedulecheck@0.0.26)，核对受影响预约的编号和起止、冲突双方和交集、未决原因及退出码。

```sh
moon update
python scripts/consumer_check.py
```

要进一步核对归档，把 GitHub 的两个 ZIP 和 [Mooncakes 原包](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.26.zip)放在当前目录，然后运行下列命令。它读取三个 ZIP，无需解压这三个输入或访问网络。脚本将两个 GitHub 文件的摘要与 Mooncakes 内的交付记录比对，核查清单、共享文件和版本。仍应另从发布页确认来源和摘要。

```sh
python scripts/check_packages.py TzScheduleCheck-0.0.26.zip TzScheduleCheck-0.0.26-source.zip 0.0.26.zip
```

## v0.0.11 至 v0.0.25 的发布记录

每行的标签、提交和 Actions 属于同一版本。三个摘要列出 SHA-256 的前 12 位以便定位。完整 GitHub 归档摘要见各版交付记录，Mooncakes 摘要可通过下载对应归档计算。

| 发布与记录 | 提交 | 自动检查 | 运行包 | 源码包 | Mooncakes |
| --- | --- | --- | --- | --- | --- |
| [v0.0.11](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.11) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.11/verification/releases/v0.0.11/delivery.json) | [9d541188c2](https://github.com/HhWw96/TzScheduleCheck/commit/9d541188c2511b6ff7de578cf9973845454e0301) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51884607093) | `3f4afe686d36` | `f0887efb7e9b` | [`3639d6f0a3e1`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.11.zip) |
| [v0.0.12](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.12) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.12/verification/releases/v0.0.12/delivery.json) | [6ffb6bed8c](https://github.com/HhWw96/TzScheduleCheck/commit/6ffb6bed8c559430fd5256748264768f056727d2) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51885055951) | `52abc2d2f2c9` | `bcb13f2e85ec` | [`f08bae077eb3`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.12.zip) |
| [v0.0.13](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.13) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.13/verification/releases/v0.0.13/delivery.json) | [bf57853211](https://github.com/HhWw96/TzScheduleCheck/commit/bf57853211087f04e47eb758c30b572648db26a4) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51885981051) | `7f6586b2c0b1` | `6271dd21a96b` | [`a8b0111bfcfd`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.13.zip) |
| [v0.0.14](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.14) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.14/verification/releases/v0.0.14/delivery.json) | [0adc66f6c8](https://github.com/HhWw96/TzScheduleCheck/commit/0adc66f6c8cbab7dd9162499044dc4a9ce1ca2c8) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51886682530) | `c02630cf18c2` | `a9f6bb336ab5` | [`2825c7e85a2c`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.14.zip) |
| [v0.0.15](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.15) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.15/verification/releases/v0.0.15/delivery.json) | [96ec2c996b](https://github.com/HhWw96/TzScheduleCheck/commit/96ec2c996bd372f3155e8420bfb8df377e2b0a1c) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51887390054) | `d56bba931d35` | `16d9977ed6d1` | [`3acbaa5ec60f`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.15.zip) |
| [v0.0.16](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.16) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.16/verification/releases/v0.0.16/delivery.json) | [1e108ffcfa](https://github.com/HhWw96/TzScheduleCheck/commit/1e108ffcfaba9bfba44928623d7cb2374ec2f055) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51893995365) | `9dfa774f6cdb` | `6cc721813022` | [`92b5b668eac2`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.16.zip) |
| [v0.0.17](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.17) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.17/verification/releases/v0.0.17/delivery.json) | [67a31eb852](https://github.com/HhWw96/TzScheduleCheck/commit/67a31eb852b9d1e9c900666842bd75a2745e16ed) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51896559961) | `d634b36284f5` | `35531e5c0955` | [`6cd8886bc2d6`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.17.zip) |
| [v0.0.18](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.18) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.18/verification/releases/v0.0.18/delivery.json) | [63bfc5d345](https://github.com/HhWw96/TzScheduleCheck/commit/63bfc5d34550f7fb96f4afa953c8e58da2d82f96) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51897310384) | `4a61117216db` | `75d3806c608d` | [`97710908fa1d`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.18.zip) |
| [v0.0.19](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.19) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.19/verification/releases/v0.0.19/delivery.json) | [1b3593ef13](https://github.com/HhWw96/TzScheduleCheck/commit/1b3593ef1341a5827a9dcdfa62b14bd736bc3744) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51898239816) | `1b9a86de6cc1` | `455fca4131b6` | [`77ea88bc1594`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.19.zip) |
| [v0.0.20](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.20) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.20/verification/releases/v0.0.20/delivery.json) | [ba211e5ef3](https://github.com/HhWw96/TzScheduleCheck/commit/ba211e5ef31a10df2ca5c3d29a50567893002174) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51899135905) | `becd182705c1` | `3db358663868` | [`baa3c7a9977d`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.20.zip) |
| [v0.0.21](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.21) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.21/verification/releases/v0.0.21/delivery.json) | [e8fb5fcead](https://github.com/HhWw96/TzScheduleCheck/commit/e8fb5fcead17c16c4862e4bd1ec2a569a0523ed6) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52268082164) | `c0c65ca8460f` | `65cef202ab24` | [`25fbb019abac`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.21.zip) |
| [v0.0.22](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.22) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.22/verification/releases/v0.0.22/delivery.json) | [8b2fb4261b](https://github.com/HhWw96/TzScheduleCheck/commit/8b2fb4261b4798f74e3fcddfc0cd9520a5e1709f) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52269398702) | `598be2a368a4` | `87204555b39c` | [`e35edb098213`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.22.zip) |
| [v0.0.23](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.23) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.23/verification/releases/v0.0.23/delivery.json) | [76144a56bf](https://github.com/HhWw96/TzScheduleCheck/commit/76144a56bf0cc7d99322cd22ee44ffc632ade9b1) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52271146429) | `30c84b7a0f40` | `92003338c563` | [`c61076e5929f`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.23.zip) |
| [v0.0.24](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.24) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.24/verification/releases/v0.0.24/delivery.json) | [d8f39ac3f9](https://github.com/HhWw96/TzScheduleCheck/commit/d8f39ac3f990b1b99bede23bcca527f42e4a0607) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52284836432) | `6ba6be90d8e3` | `63a91fdcf446` | [`27b56bfcdb01`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.24.zip) |
| [v0.0.25](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.25) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.25/verification/releases/v0.0.25/delivery.json) | [457c253752](https://github.com/HhWw96/TzScheduleCheck/commit/457c253752210cfea1d6c15cb533e29a228025ba) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/52286551246) | `b90b600a191d` | `79c1f3647262` | [`83415c90896e`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.25.zip) |

本版的提交号和 Actions 链接写在 [v0.0.26 发布页](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.26)。
