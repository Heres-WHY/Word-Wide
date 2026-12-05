# Word Wide · 外刊学习助手

面向 Windows 的本地英语学习工具。围绕 **读文章 → 查词 → 收集生词与原句 → 标记掌握度 / 间隔复习 → 查看学习记录**，尽量让查词与深入学习不打断阅读。

**参赛信息**：协同码力实践挑战 · 原创赛道 · 赛题 1「外刊学习助手」；个人参赛，唯一成员为项目作者 IDeal1st，无团队成员排名。作品由作者已有个人项目迭代而来，参赛增量见[开发文档](docs/development.md)。视频由作者另行录制；当前源码不包含演示视频，不将其标记为已完成。

## 功能与赛题对应

| 要求 | 当前可用功能 | 使用入口 |
|---|---|---|
| 文章获取与阅读 | 新建文章、手动粘贴正文；字号、行距、字体、纸色、日夜模式；跨段选择、局部格式、段落批注 | 文章精读 |
| 划词查词 | 选区旁悬浮卡片；我的词库优先，再按逐本优先级读取词书及默认 ECDICT 完整词典（约40万词条）；无释义可 AI 联网查词；基础词形还原，不自动收词 | 选择英文；设置 → 释义来源默认顺序 |
| 生词本 | 添加 / 关联个人词库，保留文章位置，收词时自动添加原文例句（异常文本可用 AI 辅助选句），删除、自评掌握度 | 划词菜单、我的词库、词条详情 |
| 阅读进度与日历 | 保存阅读位置、按最远滚动位置估计进度；手动打卡 / 标记读完；阅读日历与热力图 | 文章选项、学习统计 → 阅读 |
| 难度标注 | 结合基础词、四级 / 六级词、词表外词和句长，查看计算依据 | 文章难度标签 |
| 进阶：SRS | SM-2 风格间隔调度，忘记后分钟级重学，今日到期任务补排；间隔预览、阅读原句回顾与返回原文 | 今日学习、未来复习计划 |
| 进阶：语境释义 | 本地 Ollama / 云端 API 按需解释；无本地释义时可用 DeepSeek 真实检索，分开展示本词意思与情景释义 | 选词卡片、AI 管理 |
| 进阶：长难句解析 | 主干、结构拆分、理解难点和译文；复用 AI 管理服务 | 选句菜单 / 选句学习 → 解析句子 |
| 进阶：选句朗读 | Windows 系统英美语音、慢速、停止；关闭弹窗停止播放 | 选句菜单 / 选句学习 → 朗读选句 |
| 其他 | 系统语音发音、词书与词族、检测与错词、最近活动、JSON 备份恢复 | 各对应页面 |

文章获取目前采用手动粘贴；不提供外刊站点全文自动抓取。词汇和阅读统计分区展示。基础阅读、离线词典和 SRS 不依赖 Ollama。难度是启发式估计，未进行 CEFR 标定；阅读时间未测量，打开文章不自动计为打卡。

全局「搜索词汇」支持英文和中文释义，先返回词库结果，再补充完整离线词典匹配；词典预览不自动收词。原有 `#分类`、多个条件及自定义别名保持有效，带条件时不会混入范围外的词典条目。AI 辅助查询复用「AI 管理」中的 Ollama/云端设置，可给出词义和查询修正建议；模型生成内容会标明，建议仅在点击后重新检索，不自动修改筛选或保存。

「设置 → 字体设置」可单独调整用法、例句的中英文字体；用法默认 Georgia 英文与微软雅黑中文，预览保留 Markdown 加粗、链接与文本选择。

「设置 → 主题色」可用 ＋ 保存当前颜色，通过「管理」删除收藏，数量不限于六个；点击「应用」保存本次管理结果，取消则放弃。颜色收藏可为空，页面原有底色与独立卡片配色保持原样。

完整参考词典、词性规范、划词释义顺序、词书优先级及 AI 搜索限制见[阅读划词卡片说明](docs/reading-word-card.md)。

页面跳转采用即时切换，取消进入与返回时的淡入淡出动画；前进、后退及离开页面前保存仍然保留。内容读取时间取决于本机数据量与设备性能。

## 快速体验（Windows x64）

使用作者提供的 Windows 发布 ZIP：**完整解压整个目录**，再运行 `Word Wide.exe`。不要只复制 exe，旁边的 DLL 和 `data/` 都是运行依赖。如提示缺少 VCRUNTIME140.dll / MSVCP140.dll，请安装[微软官方 Visual C++ x64 运行库](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist?view=msvc-170)。首次运行没有个人文章和学习记录，可按[演示指南](docs/demo-guide.md)建立测试数据。

带 `word_wide.portable` 标记的发布包使用旁边的 `userdata/` 存储个人数据库与备份。开发运行默认使用系统应用支持目录，并兼容旧数据目录。显式 `--data-dir` 优先于自动选择：

```powershell
& '.\Word Wide.exe' '--data-dir=C:\WordWideDemo'
```

请使用可写目录；分享时不要包含自己的 `userdata/`、数据库和备份。[数据与隐私说明](docs/development.md#数据与隐私)。

## 技术栈与已验证环境

- Flutter / Dart，Material 3 桌面界面；SQLite（sqflite / FFI）本地持久化。
- HTTP 调用本机 Ollama / HTTPS 调用 OpenAI 兼容接口；JSON / Markdown / ZIP 导入导出。
- 已验证：Windows x64、Flutter **3.47.9 stable**、Dart **3.13.7**、Visual Studio 2022 Build Tools（Desktop development with C++、Windows SDK、CMake）。
- 本次交付以 Windows 为验收平台；仓库保留 Web 和历史同步代码，不声明其他平台已完成本轮验收。当前单机入口不启用同步服务。

## 从源码运行

先安装 Flutter，加入 PATH；安装 Visual Studio 2022 的 **使用 C++ 的桌面开发**工作负载。首次安装依赖和缺失的工具缓存需要网络。建议使用与上面一致的 Flutter 版本。

```powershell
flutter --version
flutter doctor -v
flutter pub get
flutter run -d windows
```

应用依赖已锁定在 `pubspec.lock`。首次运行不要使用 `pub get --offline` 或跳过依赖安装。若工程所在路径包含中文，建议使用下面的构建脚本；本次发布构建由该脚本处理路径映射。

```powershell
# 默认从 PATH 查找 Flutter，不依赖作者电脑的 D 盘路径。
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_windows.ps1
# Flutter 不在 PATH 时显式指定：
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_windows.ps1 -Flutter 'C:\flutter\bin\flutter.bat'
```

输出目录：`build/windows/x64/runner/Release/`。脚本临时映射空闲英文盘符，完成后解除映射，不移动源码。`-Offline` 仅适用于已完整缓存依赖的环境；可用 `-Clean` 显式清理构建缓存。发布包生成方式见[构建与发布说明](docs/build-and-release.md)。

## 测试与已知限制

```powershell
flutter pub get
flutter test --no-pub --concurrency=4
flutter analyze
```

测试使用隔离的临时数据库。当前验证结果见[验证记录](docs/verification.md)，不把历史测试数字或模拟模型响应当作真实模型效果。代码仍有部分既有 lint / 弃用提示，未宣称零警告。

AI 为可选功能：在「AI 管理」选择本地 Ollama 或云端 API。本地模型需自行安装，模型权重不随包分发；云端填写支持 Chat Completions 与 JSON 输出的服务地址、模型名和 API Key。地址与模型名会保存，**密钥由 Windows 当前账户加密保存，重启自动读取，不进入数据库或 JSON 备份**。普通语境释义和解析在点击生成时请求；打开词条或展开例句时，缺少中文译文的例句会使用已配置的 AI 自动翻译，按顺序生成并保存，跳过已有译文；失败可重试，可能产生服务商费用；收词遇到过长或不规范原文时可自动调用已配置 AI 辅助选句；测试调用也可能计费。句子解析复用同一服务与配置，DeepSeek 官方接口关闭默认思考模式以适配短回答。阅读提词的批量推荐仍使用本地 Ollama。已验证模拟接口与失败回退，尚未用真实密钥验证服务商兼容性、计费、模型质量或速度。单词详情的“名句例句搜索”使用 DeepSeek 官方搜索接口检索网页，再从原文挑选带来源链接的短句，可选择添加；未直接导入“不背单词”例句库。系统发音依赖本机英语语音。[配置步骤与边界](docs/ai-context-plan.md)。

## AI 工具使用声明（独立声明）

开发过程中使用 **OpenAI Codex / ChatGPT**，涉及方案分析、代码生成与修改、调试、自动测试及文档整理；AI 参与了大量实质性实现，并非仅用于界面或宣传包装。

参赛者提出真实需求，决定产品取舍、阅读交互与功能优先级，通过多轮体验反馈指导修改；AI 根据这些需求实现、解释并验证代码。测试执行及其结果记录由开发工具辅助完成，不能表述为全部由参赛者手工完成。项目使用 AI 辅助开发，不表示应用必须联网调用 ChatGPT。Ollama 是作品内的可选功能，和开发用的 Codex / ChatGPT 分开说明。

完整的人机分工、实现案例、证据边界及参赛者需理解的核心代码见 [AI 使用说明](docs/ai-usage.md)。作者提交前须核对说明与自己实际贡献一致；本仓库不虚构人工逐行编码、模型名称或完成记录。

## 第三方资源与许可证

ECDICT、四六级词表及 Flutter/Dart 依赖的来源、许可证和保留的授权文本见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 及 `third_party/licenses/`。本项目**不再打包微软雅黑或其他 Windows 字体文件**，仅按字体名称调用设备已安装字体；缺字或缺失字体由系统回退。旧字体偏好兼容读取。

示例文章为本次提交编写的原创短文；不捆绑用户个人文章、商业外刊全文、个人数据库、密钥或模型权重。本仓库暂未为原创代码指定通用开源许可证，不把第三方 MIT 许可扩大解释为整个项目均采用 MIT。

## 提交材料导航

- [提交包与无个人数据库的首次运行](docs/submission-package.md)
- [功能对照与快速验收](docs/evaluation-guide.md)
- [单人成员排名与分工](docs/member-ranking.md)

- [开发文档与参赛增量](docs/development.md)
- [AI 使用与人机协作](docs/ai-usage.md)
- [构建与发布](docs/build-and-release.md)
- [验证记录](docs/verification.md)
- [句子解析、朗读与复习使用指南](docs/reading-depth.md)
- [自动例句、详情页名句搜索与密钥保存](docs/examples-and-credentials.md)
- [视频录制及基础闭环指南](docs/demo-guide.md)
- [提交清单](docs/submission-checklist.md)
- [真实开发历史与发布整理说明](docs/development-history.md)

`docs/history/` 是历史记录，仅供追溯；涉及旧界面、旧路径或旧测试数量时，以本 README、当前开发文档和验证记录为准。


## 工程维护与审计（2026-12-01）

- [工程考古、架构演进、清理候选与瓶颈](docs/engineering-audit.md)
- [新工程师接手路线与概念表](docs/onboarding.md)
- [返工根因、风险域验证与实际检查结果](docs/engineering-workflow.md)
- 项目规则见根 `AGENTS.md`；可运行 `python tools/project_guard.py`，或 `tools/verify.ps1 -Area reader -DryRun` 了解验证范围。Python 3.9+ 仅供这些维护检查使用，不是应用运行依赖。

**学习写入原子性已修复**：LearningService.studyWord 使用共同事务完成首次建卡、评分、复习事件和任务更新；失败时全部回滚，旧同步日志（如启用）也使用同一事务。原始故障证据保留在审计文档中，16 项原子性测试已纳入正常回归。旧复现命令保留为兼容入口。

数据库结构与既有个人记录保持兼容；未启用同步或删除 Unit/笔记数据。后续修复与清理记录见 docs/atomicity-and-cleanup.md。
