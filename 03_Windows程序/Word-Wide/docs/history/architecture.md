> 历史架构记录：多端/同步规划已由 Windows 单机版范围取代。当前状态与验证以 release-readiness.md 和 README.md 为准。

# 个人英语词汇学习软件 —— 架构设计文档

> 依据《英语单词软件_修订版.md》编写。本文档对应需求文档“八、Agent 工作规则 / 8.1 开发前”要求的交付物：
> 数据模型、模块划分、三端同步方案分析、技术栈比较、项目目录结构、分阶段任务清单、第三方依赖与潜在付费、离线能力说明。

## 1. 项目理解

目标不是“一次性背单词工具”，而是一个可长期积累、可自由组织、可建立知识关联的个人英语词汇知识库。核心能力有四个维度：

1. 词汇知识管理（Obsidian 式：Markdown、双链、分类、长期积累）
2. 科学记忆与练习（每日任务、滚动学习、四选一、间隔重复）
3. AI 智能辅助（文本分析、提词、辅助整理，必须可替换模型、离线不受影响）
4. 跨设备同步（电脑/手机/平板共用词库、进度、笔记，不依赖长期运行的 PC）

一条贯穿全文的硬约束：**所有功能共用一份词汇数据**。词书 / Unit / 标签 / 任务 / 练习只通过词条 ID 引用词汇库，不为“同一个词进入多个词书”复制笔记或学习状态。

必须严格区分的三组概念（对应需求 3.1、4.4）：

- **词汇关系**（WordRelation：派生、近义、双链）≠ **词族成员关系**（WordFamilyMember）
- **词族共享用法**（family 作用域，按 family_id 关联，单一逻辑副本）≠ **单词专属用法**（word 作用域，按 word_id 关联）
- 即使共享用法，各词的 **StudyCard / 掌握度 / 测试历史 / 复习计划** 依然独立

## 2. 技术选型结论

### 2.1 总览

| 层面 | 选型 | 理由 |
| --- | --- | --- |
| UI 框架 | **Flutter (Dart)** | 单代码库覆盖 Windows / Android / iOS / Web；成熟；触控+宽屏适配好；与需求建议一致 |
| 本地存储 | **SQLite + FTS5**（sqflite / sqflite_common_ffi） | 免费、离线、单文件、支持全文索引；FTS5 做前缀/大小写无关/模糊搜索 |
| Markdown | flutter_markdown 渲染 + 原生编辑器 | 保留原文，编辑/预览分离 |
| 间隔重复 | **FSRS**（`fsrs` 包），接口抽象可替换 | 需求点名“建议采用 FSRS，并预留算法替换接口” |
| 发音 | 词典音频 URL（合法源） + `flutter_tts` 系统 TTS 兜底 | 音标 / 词典音频 / TTS 三源分离，缺失时显式标注 |
| 同步 | **本地优先 + 操作日志 + 版本化快照**，传输层可插拔（WebDAV / Syncthing / 云盘），预留 Supabase 等托管后端 | 低成本、离线优先、可合并、不依赖长期运行 PC |
| AI | 可插拔 Provider，优先 OpenAI 兼容接口 | 可换模型；API Key 安全存储；离线不受影响 |
| 词典 | 可插拔 Dictionary Provider（首选 ECDICT 类社区词库，需确认授权；预留联网 API） | 免费、离线可用、来源可标注 |

### 2.2 为什么不选其他方案

- **原生多端（Windows C# + Android Kotlin）**：三端体验最好，但同一逻辑需多份实现，长期维护成本高；单人或小团队不划算。
- **Electron / Tauri + Web**：桌面体验可接受，但 Android 需另行开发或 WebView 封装，触控体验与系统集成（TTS、通知、小组件）弱；Flutter 一次覆盖三端更优。
- **React Native**：移动端成熟，但 Windows 桌面需要第三方方案（react-native-windows），稳定性与打包链不如 Flutter 的官方 Windows 支持。
- **云端数据库（Firebase/Supabase 直连为唯一存储）**：引入持续服务器成本与账号系统，且离线能力弱。本方案采用“本地 SQLite 为唯一事实源 + 可插拔同步”，离线优先更符合需求。

Flutter 的主要代价：桌面包体积较大、Dart 生态相对较小；但三端复用与官方支持的收益覆盖该成本。

## 3. 数据模型

所有关键记录带稳定 UUID、`created_at`、`updated_at`、`source`（来源）与 `deleted`（可同步删除标记，不物理删除）。

### 3.1 实体清单（对应需求 3.2）

```
Word(id, headword, normalized, display, kind[word|phrase], note_id, created_at, updated_at, deleted, source)
    └── 同形异义词：不同 Word 记录共享 headword，但 id 不同；搜索时按 headword 聚合列出多个词条供选择。

Sense(id, word_id, pos, gloss, gloss_en, rank)                 # 词性 + 义项（多义项结构化）
Pronunciation(id, word_id, accent[uk|us], ipa, audio_url, source)   # 音标/音频三源分离
Note(id, word_id, markdown, updated_at)                        # 单词个人 Markdown 笔记
Example(id, word_id, en, zh, source, remark, added_at, is_favorite, sort, is_primary, inflected_form)
WordRelation(id, from_word_id, to_word_id, type[derivation|synonym|antonym|collocation|confusable|link], source, note)
WordFamily(id, name, markdown, created_at, updated_at, deleted)       # 共享用法为 family 的单一字段
WordFamilyMember(id, family_id, word_id, role[member], created_at)    # 一个词首版至多关联一个默认共享词族
UsageNote(id, scope[word|family], word_id?, family_id?, markdown, source, updated_at)  # scope 区分专属/共享
Wordbook(id, name, desc, source)
Unit(id, wordbook_id, name, sort)
WordbookEntry(id, wordbook_id, unit_id?, word_id, sort, original_order)
Tag(id, name, color)
WordTag(word_id, tag_id)
StudyCard(id, word_id, state[new|learning|reviewing|mastered|paused], srs_data(json), due_at, last_reviewed_at, lapses)
DailyTask(id, date, word_id, kind[new|review|manual], state[pending|done|skipped], sort, created_at)
ReviewEvent(id, word_id, reviewed_at, mode, rating, is_first_learning, prev_state, next_state, next_due_at)
QuizSession(id, started_at, finished_at, scope, total, correct)
QuizAttempt(id, session_id, word_id, options_json, selected_id, correct_id, is_correct, answered_at)
UserSettings(key, value)                                       # 区分设备特有设置
SyncOperation(id, entity, entity_id, op[upsert|delete], base_version, timestamp, device_id)
```

### 3.2 关键设计决策

- **Word / StudyCard / QuizAttempt 分离**：一个词可有多个义项，可被学习、复习、测试多次；统计按 ReviewEvent 重算，不存冗余计数器（“正误次数”为聚合视图）。
- **字典序是视图排序**：`normalized` 小写化作为排序键；排序方案单独存储，不改 Word 存储关系。
- **双链底层用 word_id**：`[[word]]` 解析为 headword 引用，落库时解析为 `word_id`；重命名后通过 `headword` 重解析维护关系。
- **共享用法单一逻辑副本**：`UsageNote(scope=family, family_id=X)` 只有一条；导出批量时每个词族单独一份文件、单词文件引用，避免多份副本分歧。
- **删除**：`deleted=1` 软删除 + SyncOperation 记录 delete，保证跨端传播且不静默丢失。

## 4. 模块划分与分层架构

```
lib/
  app.dart                      # 路由、主题、依赖装配
  core/                         # 纯工具：ID、Result、时间、配置
  data/
    schema.dart                 # SQL 建表 + 迁移版本
    database.dart               # 打开连接（Windows ffi / Android sqflite）
    models.dart                 # 实体类
    repositories/               # 各实体 CRUD + 查询
  domain/
    search/                     # FTS 搜索 + 组合筛选
    sorting/                    # 字典序/自定义/多视图
  learning/
    srs.dart                    # SRS 接口 + FSRS 实现 + 简单策略兜底
    daily_task.dart             # 每日任务生成
    quiz.dart                   # 四选一出题
    stats.dart                  # 日/周/月统计
  import_export/
    wordbook_importer.dart      # CSV/JSON 字段映射 + 预览
    markdown_importer.dart      # 从 Markdown 文件夹导入
    markdown_exporter.dart      # 单词/Unit/词书/全库导出 + ZIP
    backup.dart                 # JSON 版本化备份/恢复
  sync/
    sync_engine.dart            # 操作日志 + 合并 + 冲突
    transports/                 # WebDAV / Syncthing / 目录 / 预留托管
  providers/
    dictionary.dart             # 词典接口 + ECDICT 实现
    ai.dart                     # AI 接口 + OpenAI 兼容实现
  platform/                     # TTS、通知、小组件桥接
  ui/                           # 按 M01~M11 组织页面（P0 优先 M02/M03/M06/M07/M08/M10）
```

分层规则：UI → Domain ← Repository（Storage）→ SQLite；Learning Engine / Import-Export / Sync / Dictionary / AI / Platform 均为可替换接口。禁止把学习算法、数据库操作、UI 逻辑耦合在单文件。

## 5. 三端同步方案分析

### 5.1 方案对比

| 方案 | 成本 | 离线 | 冲突处理 | 结论 |
| --- | --- | --- | --- | --- |
| 托管数据库（Supabase/Firebase）直连 | 持续费用+账号 | 弱 | 自带 | 备用，不选为首选（增加服务器与维护成本） |
| WebDAV（Nextcloud/坚果云等） | 低（自建或个人云） | 强 | 自行实现合并 | **首选传输层之一** |
| Syncthing 同步“应用设计的同步文件” | 免费 | 强 | 自行实现合并 | **首选传输层之一**（用户可自选） |
| 直接同步 SQLite 活动库 | 低 | — | 会损坏 | **明确禁止**（需求 10.3 强制要求） |

### 5.2 推荐方案：本地优先 + 操作日志合并

1. 每个设备本地 SQLite 是事实源；每次写操作产生 `SyncOperation`（稳定 ID、幂等）。
2. 同步引擎把本地变更导出为**版本化操作日志 + 安全快照**，上传到 WebDAV/同步目录；再从远端拉取其他设备日志按时间与 `base_version` 合并。
3. 幂等合并：相同操作 ID 只应用一次；不同字段可自动合并（如释义 vs 例句）；同字段冲突生成冲突记录，保留双版本由用户处理。
4. Markdown（含词族共享用法）无法安全三方合并时，**保留两份版本并提示**，不静默覆盖。
5. 删除用 `deleted` 标记传播；词族成员增删/合并/拆分参与同步，不得导致共享内容静默删除。
6. 学习记录永不去重丢失；同一复习行为以 ReviewEvent ID 幂等。

同步状态 UI：已同步 / 等待同步 / 正在同步 / 同步失败 / 存在冲突。

## 6. 分阶段任务清单

### P0 —— 可用的核心版本

- 词库本地数据库（含迁移框架）
- 单词增删改查、字典序与自定义排序、字母前缀过滤
- 词书 / Unit / 标签（一个词可属多个 Unit）
- 基本释义与音标、英美发音（TTS 兜底 + 音频 URL）
- Markdown 笔记（编辑/预览/自动保存/双链）
- 单词专属用法（UsageNote scope=word，结构预兼容 P1 共享用法）
- 通用双链 `[[word]]`（跳转 + 反向链接 + 自动补全 + 新建词条）
- 手动例句
- 四六级词书 CSV/JSON 导入（字段映射 + 预览）
- 每日新词 + 复习任务（FSRS 或简单 SRS + 可替换接口）
- 基础滚动学习、四选一测试、正误次数记录
- 每周学习统计
- Markdown 导出 + 完整 JSON 备份/恢复
- Windows + Android 最小同步闭环（操作日志 + 快照，WebDAV/目录传输）

### P1 —— 完善学习体验

- 更成熟的 FSRS 调度、错词专项、更多图表
- 派生词/近义词专栏 + 来源切换（全部/字典/我的整理）
- 词族创建/成员管理/共享用法 + 双端编辑同步
- 字典一键导入（字段选择、预览、不覆盖、按来源删除）
- AI 文本提词、生词推荐、例句提取、Agent 批量整理

### P2 —— 高级扩展

- Android 桌面小组件、iOS 适配
- 联网真实例句、关系图谱、高级分析
- 本地 AI 模型、更多词书与格式、更多学习模式

## 7. 第三方依赖与潜在付费

- 全部核心依赖免费开源：Flutter SDK、sqflite/sqlite3、flutter_markdown、flutter_tts、fsrs、archive（ZIP）、uuid、path_provider 等。
- 词典：优先离线社区词库（ECDICT 类，**导入前需确认授权协议**）；联网字典 API 需按其条款，可能有限额或付费。
- AI：按用量计费（用户自行配置 API Key），离线时完全不可用也不影响学习功能。
- 同步：WebDAV/Syncthing 可零成本；若选托管后端（Supabase）会有免费额度与超量费用。
- 发音：优先免版税/授权音频源，否则 TTS 兜底。

## 8. 离线能力清单

离线可用：词库浏览/搜索/排序/分类、Markdown 笔记编辑、学习/复习/测试、统计、导入导出、备份恢复、发音（已缓存音频 + TTS）。

需联网（UI 明确标注）：AI 文本提词/整理、在线词典查询、联网真实例句、多端同步、托管后端。

## 9. 数据安全与测试

- 升级/同步不无提示覆盖个人笔记；批量删除需确认 + 软删除可恢复；迁移失败回滚。
- API Key 不入日志、不入公开配置；同步走安全连接。
- 测试：SRS 调度、导入导出、统计、迁移、同步冲突、关键流程（对应需求 6.3 / 场景 1~12）。
