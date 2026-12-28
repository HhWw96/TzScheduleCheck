# 依赖、输入和出处

- [caijiewei295/tzif-engine 0.1.0](https://skills.mooncakes.io/docs/caijiewei295/tzif-engine%400.1.0) 提供 TZif 二进制解析、POSIX footer、ISO 时间及本地候选解析。原包 [归档](https://download.mooncakes.io/user/caijiewei295/tzif-engine/0.1.0.zip) SHA-256 为 `6758791d1cb4fedbd118c1e41a17d98a25c37813a2398367ac8ce8dc2702b921`，Apache-2.0 说明见 `licenses/tzif-engine-LICENSE`。preflight 语义和报告由本项目实现。
- 核心库用 [moonbitlang/x 0.5.7](https://github.com/moonbitlang/x) 对输入和 TZif 字节计算 SHA-256。tzif-engine 声明的 0.4.46 与依赖解析结果一同记录在 [工具链清单](toolchain.json)。日历子包和独立接入工程使用 [justinwongcn/moon-ical 0.6.0](https://mooncakes.io/docs/justinwongcn/moon-ical)，其模块另声明 moonbitlang/async 0.22.5。这些模块均按 Apache-2.0 发布。模块声明日历依赖，核心算法包不导入日历解析器。运行包附带从 `cmd/calendar` 编译的 `dist/calendar.js`。`dist/index.html` 内嵌由 `cmd/browser` 编译的同一日历库、温哥华时区快照及本项目的模拟日历。GitHub Pages 同时提供许可与归属文件。相关 Apache-2.0 许可和上游说明见 [LICENSE](licenses/moon-ical/LICENSE) 与 [THIRD-PARTY-NOTICES](licenses/moon-ical/THIRD-PARTY-NOTICES.md)。其中提到的第三方规则测试集未随本应用编译。
- MoonBit 编译产物链接工具链 core 的部分代码。Apache-2.0 许可证和 NOTICE 见 `licenses/moonbit-core-LICENSE` 和 `licenses/moonbit-core-NOTICE`。[MoonBit core](https://github.com/moonbitlang/core)
- `examples/tzdb` 的 `America/Asuncion` 和 `America/New_York` 分别取自 PyPI 的 `tzdata==2024.2`（IANA 2024b）和 `tzdata==2025.1`（IANA 2025a）。每份 TZif 的摘要见各快照清单。两份 wheel 的 SHA-256 分别为 `a48093786cdcde33cad18c2555e8532f34422074448fbc874186f0abd79565cd` 和 `7e127113816800496f027041c570f50bcd464a020098a3b6b199517772303639`。IANA 数据声明与 Python 打包许可分别保存在 `licenses/tzdb-LICENSE` 与 `licenses/python-tzdata-LICENSE*`。[IANA 实际规则变更](https://data.iana.org/time-zones/tzdb-2025b/NEWS) · [2024.2 wheel](https://pypi.org/pypi/tzdata/2024.2/json) · [2025.1 wheel](https://pypi.org/pypi/tzdata/2025.1/json)
- `examples/paraguay.json` 和 `examples/dst.json` 是合成排程，使用真实 IANA 规则。没有推断发生过一次真实的巴拉圭预约冲突。
- `examples/pycon-us-2025-tutorials.json` 与同名 `.csv` 来自 Python Software Foundation 的 PyCon US 2025 公开日程。抓取于 2026-12-02，原始 JSON 的 SHA-256 为 `469359039797262ab090ad51c03c804a5ceba02258f966b5aea06dfced571349`。`scripts/import_pycon.py` 在 205 条记录中排除 181 条非教程项目。其余 24 条教程均已公开且未取消，保留 ID、房间、开始时间与时长，并从公开的带偏移起止换算出旧 UTC 区间。它不提取讲者、联系信息、标题或摘要。将现场日程建模为匹兹堡当地墙钟固定，源数据在这几天给出 −04:00。原条目标记 CC BY，来源注明于此。该样本用来验证真实日程接入以及无变化对照。[官方日程](https://us.pycon.org/2025/schedule/) · [官方数据 JSON](https://us.pycon.org/2025/schedule/conference.json)
- `examples/tzdb/chile-2025a` 的 Santiago 文件来自同一 `tzdata==2025.1` wheel。`chile-2025b` 的 Santiago 和 Coyhaique 来自 `tzdata==2025.2`，wheel SHA-256 为 `1a403fada01ff9221ca8044d701868fa132215d84beb92242d9acd2147f667a8`。IANA 2025b 为 Aysén 新增 Coyhaique。`examples/chile.json` 使用这次真实规则变更和合成预约。 [IANA 2025b NEWS](https://data.iana.org/time-zones/tzdb-2025b/NEWS) · [2025.2 wheel](https://pypi.org/pypi/tzdata/2025.2/json)

验证使用 Python 标准库 `zoneinfo`，它不会被打包进运行程序。[Python 文档](https://docs.python.org/3.12/library/zoneinfo.html)

## 跨回拨日的公开讲座核对

- 通过 [UBC 物理与天文学系讲座一](https://phas.ubc.ca/astro-colloquium-wendy-freedman)与[讲座二](https://phas.ubc.ca/astro-colloquium-lisa-dang)核对相邻两周的当地起止和同一房间。仅按需在线分析，不随包分发页面、讲座原文或提取的日程。使用前请阅读 [UBC 网站条款](https://www.ubc.ca/site/legal.html)。
- [BC 省政府公告](https://news.gov.bc.ca/releases/2026AG0013-000209)及 [IANA 2026b](https://data.iana.org/time-zones/tzdb/NEWS)说明了取消原定 11 月 1 日回拨的决定。当地起止固定是回放假设。原日程没有提供旧系统 UTC、独占或实际冲突证据。
- [汇总记录](scripts/public-evidence.json)只保存结构化字段摘要、来源、核验时间和派生统计。两条候选均纳入。缺字段、重复或不能确定起止时直接停止核验。PyCon 筛选沿用上文的公开教程规则。

## 温哥华模拟案例

- W3C CSS 周会四周记录依据[公开邀请及单场页面](scripts/calendar/w3c/sources.json)中的日期、时区与取消事实重建。在线检查不存储网页正文，不引用参会人信息。周会冲突样本为单独构造的模拟数据。
- FOSDEM 2026 的[公开日程](https://archive.fosdem.org/2026/schedule/)由 FOSDEM 发布，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 使用。scripts/calendar/fosdem 中的日程已删减与转换，仅保留定位场次、时区、地点与计时所需字段。两份原始文件及房间说明的链接、抓取时间和摘要见 sources.json。
- America/Vancouver 及 Europe/Brussels 来自 [tzdata 2026.1](https://pypi.org/project/tzdata/2026.1/) 和 [2026.2](https://pypi.org/project/tzdata/2026.2/) 的 Python wheel。SHA-256 分别为 `4b1d2be7ac37ceafd7327b961aa3a54e467efbdb563a23655fbfe0d39cfc42a9` 和 `bbe9af844f658da81a5f95019480da3a89415801f6cc966806612cc7169bffe7`。对应 IANA 2026a 和 2026b，见 [官方规则变更](https://data.iana.org/time-zones/tzdb/NEWS)。每个区文件摘要在相应 manifest.json。许可见 licenses 下的 tzdb 和 python-tzdata 文件。
- [活动一](https://vpl.bibliocommons.com/v2/events/6a613a4e4523092f0031e805)与[活动二](https://vpl.bibliocommons.com/v2/events/6a613a7de9de6536001d97f1)的公开索引启发了相邻场次的设计。原站详情未能直接复查，三个 vancouver 文件均按模拟案例处理。场地独占、当地时间固定、UTC 占用、改期和全部编号均为模型设定。未使用场馆内部数据，无场馆事故或采用声明。

## 固定 UTC 时刻

[scripts/display_cases.json](scripts/display_cases.json) 仅记录 2026 年 12 月 28 日核对的 [Nextcloud Calendar #9142](https://github.com/nextcloud/calendar/issues/9142)、[Cal.diy #30104](https://github.com/calcom/cal.diy/issues/30104)、[BC Gov LCFS #5125](https://github.com/bcgov/lcfs/issues/5125) 中的四个 UTC 输入事实及链接。当地值由快照换算，其余五项为自建边界测试。未收录原文、代码、截图或个人日历。仅验证时区转换，未执行第三方产品，也不代表其采用本项目。
