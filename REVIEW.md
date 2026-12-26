# 用五分钟判断一次时区升级能否继续

场地管理员要决定能否升级时区规则。先查同一笔预约的 UTC 时间有没有移动，再查同一间房是否因此同时分给两笔预约。时间改变并不必然需要改期。

从 [v0.0.16 发布页](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.16) 下载 `TzScheduleCheck-0.0.16.zip`，对照页面的 SHA-256，解压后打开 `dist/review.html`。界面离线运行。以下演示以已解压为起点。

| 用时 | 点击或运行 | 怎么判断 |
| --- | --- | --- |
| 0–1 分钟 | 公开日程 | PyCon 的 24 场教程有原始带偏移时间，24 个旧 UTC 区间全部吻合。另看 UBC 两次讲座的汇总，按当地时间固定建模，第一场不变，第二场提前 60 分钟并跨过 UTC 日期。两场之间没有新增冲突。 |
| 1–2 分钟 | 原始日程 | 现在切换到独立的温哥华模拟排程。两笔当地时间固定的预约都移动一小时，仍然首尾相接。检查完整，可以继续。 |
| 2–3 分钟 | 加入占用 | 固定 UTC 预约 `simulated-utc` 没有移动，却与 `local-a` 同时占用 `demo-room`。交集为 18:15–18:30 UTC。两个斜纹对应同一对冲突，需改期。 |
| 3–4 分钟 | 改期复检 | 固定占用结束于 18:15，刚好接上第一场。勾选“只看受影响预约”，仍有两笔时间变化，新增冲突降为零。 |
| 4–5 分钟 | 待确认 | 一笔当地时间不存在，一笔有两种解读。两笔都需要核实。即使新增冲突数为零，也不能放行。 |

在解压目录用 Node.js 22 或更新版本运行 `node scripts/review.mjs`。脚本核对包内文件、8 份决策结果和重新生成的 HTML。PyCon JSON 和 CSV 分开检查，合在同一个页签展示。自检成功时返回 0。对单份排程要读实际的 `exit_code`，0 表示完整且无新增冲突，1 表示需要改期，2 表示尚未查完或需人工澄清，优先于 1。

## 追溯公开证据

- [PyCon 公开日程](https://us.pycon.org/2025/schedule/)的固定快照有 205 条记录，181 条不属于教程。余下 24 条全部已公开且未取消，保留房间、事件标识和起止时间等必要字段。核对规则见 [导入脚本](scripts/import_pycon.py)。
- UBC [第一场](https://phas.ubc.ca/astro-colloquium-wendy-freedman)和[第二场](https://phas.ubc.ca/astro-colloquium-lisa-dang)均纳入核对。按当地时间固定这一假设，用 IANA 2026a 和 2026b 分别推算 UTC。公开页面没有给出预约系统保存的旧 UTC 或场地独占规定。只分发[汇总与字段摘要](scripts/public-evidence.json)，不随包分发网页和提取的排程。
- 使用 Python 3.10+ 执行 `python scripts/public_audit.py --live` 可联网核对三处来源。页面失效或内容变更会停止核验。去掉 `--live` 只复验随包的 PyCon 样本。模拟冲突、改期和截断检查均可离线复现，属于项目自测，不能作为场地事故或外部采用的证据。

## 查验发布与持续集成

打开本版发布页的提交及 GitHub Actions 链接。核对同一提交的两项系统检查和 `compare` 都已成功，再对照[交付记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.16/verification/releases/v0.0.16/delivery.json)中的运行包和源码包摘要。[依赖与输入许可](THIRD_PARTY.md)和 [MIT 许可](LICENSE)随包保留。

运行 `python scripts/portability.py` 复验 7 组边界条件 × 3 个进程时区。达到 50,000 对扫描上限或 1,000 对输出上限，都必须返回 2，并保留已确认的冲突。Windows 和 Ubuntu 分别核对后比较业务结果。

安装 MoonBit 后运行以下两条命令。它们在一个空工程安装指定版本的 [Mooncakes 库](https://mooncakes.io/docs/HhWw96/tzschedulecheck@0.0.16)，核对受影响预约的编号和起止、冲突双方和交集、未决原因及退出码。

```sh
moon update
python scripts/consumer_check.py
```

要进一步核对归档，把 GitHub 的两个 ZIP 和 [Mooncakes 原包](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.16.zip)放在当前目录，然后运行下列命令。它读取三个 ZIP，无需解压这三个输入或访问网络。脚本将两个 GitHub 文件的摘要与 Mooncakes 内的交付记录比对，核查清单、共享文件和版本。仍应另从发布页确认来源和摘要。

```sh
python scripts/check_packages.py TzScheduleCheck-0.0.16.zip TzScheduleCheck-0.0.16-source.zip 0.0.16.zip
```

## 前四轮发布记录

每行的标签、提交和 Actions 属于同一版本。三个摘要列出 SHA-256 的前 12 位以便定位。完整 GitHub 归档摘要见各版交付记录，Mooncakes 摘要可通过下载对应归档计算。

| 发布与记录 | 提交 | 自动检查 | 运行包 | 源码包 | Mooncakes |
| --- | --- | --- | --- | --- | --- |
| [v0.0.11](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.11) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.11/verification/releases/v0.0.11/delivery.json) | [9d541188c2](https://github.com/HhWw96/TzScheduleCheck/commit/9d541188c2511b6ff7de578cf9973845454e0301) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51884607093) | `3f4afe686d36` | `f0887efb7e9b` | [`3639d6f0a3e1`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.11.zip) |
| [v0.0.12](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.12) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.12/verification/releases/v0.0.12/delivery.json) | [6ffb6bed8c](https://github.com/HhWw96/TzScheduleCheck/commit/6ffb6bed8c559430fd5256748264768f056727d2) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51885055951) | `52abc2d2f2c9` | `bcb13f2e85ec` | [`f08bae077eb3`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.12.zip) |
| [v0.0.13](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.13) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.13/verification/releases/v0.0.13/delivery.json) | [bf57853211](https://github.com/HhWw96/TzScheduleCheck/commit/bf57853211087f04e47eb758c30b572648db26a4) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51885981051) | `7f6586b2c0b1` | `6271dd21a96b` | [`a8b0111bfcfd`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.13.zip) |
| [v0.0.14](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.14) · [记录](https://github.com/HhWw96/TzScheduleCheck/blob/v0.0.14/verification/releases/v0.0.14/delivery.json) | [0adc66f6c8](https://github.com/HhWw96/TzScheduleCheck/commit/0adc66f6c8cbab7dd9162499044dc4a9ce1ca2c8) | [通过](https://github.com/HhWw96/TzScheduleCheck/actions/runs/51886682530) | `c02630cf18c2` | `a9f6bb336ab5` | [`2825c7e85a2c`](https://download.mooncakes.io/user/HhWw96/tzschedulecheck/0.0.14.zip) |

本版的提交号和 Actions 链接写在 [v0.0.16 发布页](https://github.com/HhWw96/TzScheduleCheck/releases/tag/v0.0.16)。
