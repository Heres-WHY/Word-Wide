# 新工程师接手路线与概念表

本路线基于原开发仓库 7c3ac27；审计中发现的 studyWord 原子性问题已修复，跟进记录见 atomicity-and-cleanup.md。不要先做目录大搬家或上新状态框架。

## 第一阶段：先运行一条闭环

1. 阅读根 README 的 Windows 环境、字体、数据目录与已知限制。用独立 --data-dir 运行，确认没有打开正式 userdata。
2. 打开 examples/demo-article.txt：粘贴文章、查词、明确收词、查看词条、学习、打卡、查看统计。注意查词不是收藏、打开不是打卡。
3. 阅读 AGENTS.md，执行 `python tools/project_guard.py` 和 `tools/verify.ps1 -DryRun -Area reader`，了解本项目的验证入口。
4. `test/study_atomicity_test.dart` 是正常回归中的事务验收；旧 `flutter test tools/repro_study_atomicity_test.dart` 命令已转发到同一测试，不维护第二套断言。

## 第二阶段：只读这几条调用链

### 启动与生命周期

`lib/main.dart` → `AppServices.init` → `resolveWindowsDataDirectory` → `AppDatabase.open` → repositories / learning / backup → `VocabApp` → workspace routes。

AppServices 与 AppDatabase 都有进程级静态状态。当前正常应用是单进程单库；不应在同一进程关闭数据库后假设重新 init 会自动重建所有引用。测试通常使用临时数据库或按文件隔离；多资料库切换若成为新需求，先设计明确的 dispose/reset，而不是改几个路径字符串。

### 阅读与源位置

`ArticlesScreen` 处理文章打开/保存/选区动作 → `ArticleReadingText` 负责连续显示与批注 → `ArticleDisplay` 映射显示/原文 → `ArticleRepository` / `text_ranges.dart` 保存与重定位。

UTF-16 源位置不是屏幕像素、不是按单词编号，也不是 Unicode 字符个数。插入显示空行不能改变数据库中的 start_pos/end_pos。请求号、dirty 标记和输入法 composing 保护都有作用，不因“状态太多”就合并。

### 查词到个人词库

`WordRepository.lookup` 先读已有释义，再查考试/通用只读词典；`addPersonalWord` 才改变个人归属，文章 anchor/example 保存语境。静态词典缓存不是个人数据库，也不能因切换词书就清空或复制所有词典项。

### 学习与统计

`LearningService` → `DailyTaskGenerator` / `StudyRepository` → `SrsScheduler` → study_card / review_event / daily_task → `StatsService`。

自评、调度卡状态和检测正确率是三套不同概念。studyWord 现已使用共同事务，仓储的 executor 参数必须传递到每次读写及旧同步日志；事务回调内不使用外层 Database。

### 笔记与用法图

`WordDetailScreen` 同时接触 note、usage_note、word_family、usage_item、usage_article_source、usage_word_link。先看概念表，再看 `_load`、`_saveNoteNow` 与 `_leavePage`。兼容标记 `word_notes_unified:<id>` 不代表所有备份都已经迁移。

## 容易误解的概念

| 名称 | 实际含义 | 不应混为一谈 |
|---|---|---|
| ReadingScreen | 阅读提词/候选收集 | ArticlesScreen 精读器 |
| OllamaManagementScreen | 本机模型管理，当前定义在 reading_screen.dart | 通用 Agent 或同步服务 |
| Word | 稳定词条身份 | 某本词书中的一个独立学习副本 |
| source / personalWordPredicate | 来源与个人库归属规则共同作用 | 一个简单收藏布尔值 |
| Wordbook / Scene / Unit | 词书；基于标签的场景；历史及导入保留的层级数据 | 三种同名分类容器 |
| note | 当前词条笔记 | 可任意删除的缓存 |
| usage_note | 旧整份专属/共享用法笔记存储，部分仍在使用 | usage_item 片段 |
| usage_item | 带 owner/scope 与原文范围的用法片段 | 整份 Markdown 文本 |
| article_word / article_anchor | 文章与词条的关联 / 具体文本位置 | 同一种重复行 |
| self_mastery | 用户自评 | study_card.state 或检测正确率 |
| sync_operation / applied_op | 已停用同步能力的历史数据结构 | 当前仍自动上传的后台任务 |
| PerformanceProbe | 默认关闭的诊断通道 | 每次启动必然采样的监控服务 |

## 最小阅读集与排期假设

先读 main.dart、services.dart、data_profile.dart、README / development.md；再按负责功能选择一个入口，不从 models.dart 全文和全部 schema 开始背。

范围/数据修改要补读 schema.dart、backup.dart、text_ranges.dart；UI 修改要补读 workspace_frame、interface_preferences 和相关页面的保存 guard。架构历史只在需要解释“为什么还留这个接口”时查，不作为当前需求来源。

预计跑通闭环 0.5–1 天、能安全改普通功能 2–4 天、熟悉兼容/范围/生命周期 1–2 周，仅是接手计划假设，不是测得工时。验收应以“能解释读写路径、能复现风险、能选对回归测试”为准。

## 第一批适合的修改

1. 先阅读已修复的学习写入事务及失败注入测试，理解为何所有读写必须共享 executor。
2. 每个小提交只删除一个无调用服务/旧入口，运行静态分析和对应风险域。
3. 把详情的读取装配和关系目标批量读取做成一个查询结果，保留界面与保存行为。
4. 提取精读查词/AI 对话框，避免同时触碰原文映射与数据库格式。

不建议第一天清空 Unit/旧笔记表、重写数据目录、合并三种掌握度，或把同步抽象扩展成新的通用 Provider 平台。
