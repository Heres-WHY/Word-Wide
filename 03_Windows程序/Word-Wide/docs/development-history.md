# 真实开发记录与参赛整理

本项目来自作者已有的个人英语工具。下表从原本地 Git 日志读取，保留真实时间和消息，不以本轮打包时间冒充全部开发时间。

## 原开发仓库提交摘录（过滤前 SHA）

```text
a4d673a | 2026-11-18T15:29:32+08:00 | Separate paragraph comments into cards and add collapse action
58c8a85 | 2026-11-18T14:42:15+08:00 | Anchor comment badges to rendered text and align article pane controls
3e35a43 | 2026-11-18T09:45:03+08:00 | Place nonempty comment badges inline and preserve expanded article navigation
85f24c9 | 2026-11-18T09:18:45+08:00 | Add persistent paragraph comments and keep catalog navigation expanded
12209c2 | 2026-11-17T20:45:28+08:00 | Record successful Windows profile build and measurement limits
5888cc9 | 2026-11-17T20:44:47+08:00 | Measure native navigation, index quiz candidate membership, restore compact sidebars
2177b65 | 2026-11-10T16:39:09+08:00 | Make Word Wide branding return home and unify selection menu typography
7aabeb3 | 2026-11-10T16:04:09+08:00 | Use a split catalog folder sidebar and clarify usage linking and redo
9da9674 | 2026-11-10T14:54:08+08:00 | Add catalog folders and bidirectional usage links; simplify article reading
436c8e1 | 2026-11-10T13:03:53+08:00 | Fix article formatting history, selection tools and compact navigation
9598669 | 2026-11-10T09:08:04+08:00 | Support Windows builds from the unified Chinese project directory
12776d6 | 2026-11-10T09:02:45+08:00 | Keep portable user data beside the Word Wide application
ad7f598 | 2026-11-10T08:42:28+08:00 | Clarify selected-text usage actions with add-to labels
3039cc0 | 2026-11-10T00:05:36+08:00 | Distinguish contextual usages from libraries and group appearance settings
2bb9f49 | 2026-11-09T23:15:23+08:00 | Unify article word creation and linking entry points
b096d1b | 2026-11-09T22:46:28+08:00 | Replace Word Wide app and web icons with supplied artwork
6fecfa1 | 2026-11-09T12:58:03+08:00 | Exit article focus mode with Escape
493600c | 2026-11-09T09:49:03+08:00 | Polish Markdown reading, resume positions and part-of-speech typography
3f7f35c | 2026-11-08T23:59:56+08:00 | Complete article usage links, note modes and meaning source preferences
2bf0a3c | 2026-11-08T21:26:00+08:00 | Unify definition provenance and priority; add article filters and search aliases
9dcaa17 | 2026-11-08T20:17:19+08:00 | Add independent typography settings and theme-aware reading details
d0b7134 | 2026-11-08T19:24:59+08:00 | Polish reading panels and toolbar; add offline word forms and concise glosses
223e19c | 2026-11-08T17:37:56+08:00 | Complete article links and usage sources; add adaptable reading workspace and preferences
4c113b1 | 2026-11-08T12:15:05+08:00 | Add persistent article reading foundation and catalog word markers
1dc2baa | 2026-11-08T11:21:02+08:00 | Flatten book UI, add safe category deletion and unclassified words
0e9a437 | 2026-11-08T10:32:38+08:00 | Add family mastery, scene catalog and scoped keyboard search
4cc2091 | 2026-11-08T01:55:26+08:00 | Unify vocabulary lists and detail panels, add review visualizations
039c15a | 2026-11-07T23:46:24+08:00 | Compact word detail controls into one row above equal note panels
3b2cb23 | 2026-11-07T23:02:48+08:00 | Rework detail into paired note panels and submit quiz choices immediately
ad604fe | 2026-11-07T22:15:17+08:00 | Refine quiz cards and prioritize capsule-based word notes
38a23ae | 2026-11-07T21:02:29+08:00 | Complete Word Wide offline workspace and repair bidirectional navigation
5efd30c | 2026-11-04T15:11:15+08:00 | 第四阶段：词书导入（CSV/JSON 文件导入）接入界面
faf1ba4 | 2026-11-04T15:07:49+08:00 | 场景进键盘流+焦点高亮；词书去掉Unit直接列单词；主页加场景按钮
40a2f9c | 2026-11-04T14:51:26+08:00 | 合并笔记为'本词专属用法'；搜索支持部分匹配+中文；词族自动分组（主词规则+重命名）；词库全排序/分类视图+场景分类
eb6db66 | 2026-11-04T13:38:38+08:00 | 词族共享用法：单词详情页创建/加入词族 + 共享用法笔记自动保存
52c87fd | 2026-11-04T13:36:06+08:00 | 修复：删除词后词库死循环、双向链接历史数据修复、派生/近义词分栏、回收站彻底删除与清空、重复单词检测
7b93d2a | 2026-11-04T13:23:31+08:00 | 词书选择改为高亮标签+Tab切换；词库主词与无词族单词左对齐
8e28b50 | 2026-11-04T13:08:16+08:00 | 派生/近义词可点击跳转；词库词族分组显示（主词+缩进派生词+折叠）；添加单词去掉Unit、词书回车选择
17c459e | 2026-11-04T12:55:25+08:00 | 派生词/近义词可直接新建单词并链接；添加单词页支持词书/Unit 分类（含先不分类）
d44ced8 | 2026-11-04T09:58:10+08:00 | 词库列表加排序切换与快捷操作（删除/加入词书）；派生词/近义词改为双向链接
746ba5e | 2026-11-04T09:49:38+08:00 | 第三阶段：Markdown 双向链接（[[单词]]跳转+反向链接）、本词专属用法、词库排序（字典序/最近添加）
c7d4bcc | 2026-11-04T09:43:59+08:00 | 第三阶段：回收站（恢复误删单词）+ 单词详情页音标（英/美）与派生词/近义词
d74139a | 2026-11-04T09:40:11+08:00 | 界面字体改为微软雅黑（提取并打包 msyh.ttf/msyhbd.ttf）
37346cc | 2026-11-04T09:35:28+08:00 | 修复年视图灰屏：按月聚合时对 record 排序改为显式比较器
7d4c6e6 | 2026-11-04T09:27:31+08:00 | 修复统计热力图/图表、四选一重复选项；新增正确率折线、周月年切换、添加单词词性字段与回车流
83b12b6 | 2026-11-03T23:00:30+08:00 | 第二阶段：学习统计（每日新词、近7天趋势图、热力图、测试正确率、按日期看记录）+ 测试
f608290 | 2026-11-03T22:50:12+08:00 | 暂停同步（关闭自动/定时同步、隐藏入口、保留代码）+ 修复按词书/Unit抽词去重
0eef23d | 2026-11-03T22:30:15+08:00 | 跨设备同步：WebDAV 传输层、同步服务（凭据存储/自动重试/状态）、同步界面与自动同步 + 测试
88b5b78 | 2026-11-03T22:08:34+08:00 | 修复：今日任务统计漏掉手动任务，改为按新词/复习/手动分类统计并显示总数
77df112 | 2026-11-03T22:04:09+08:00 | 新增'重新学习今日单词'按钮，支持重复学习和重复作答
4e792df | 2026-11-03T21:56:13+08:00 | 修复：词库挑选弹窗标记已在今日任务中的单词，避免'已加入0个'的困惑
4fecd2d | 2026-11-03T20:52:47+08:00 | 学习页改进：明确的生成任务按钮、手动挑词、任务计数与无词原因提示
3a57ffd | 2026-11-03T20:31:37+08:00 | 每日学习与四选一检测界面：任务生成、滚动背诵、SRS 调度、答对答错记录
e5362a1 | 2026-11-03T20:01:07+08:00 | 第二阶段：词书与 Unit 分类（一个单词可属多个 Unit，支持原始/自定义顺序）
d153176 | 2026-11-03T19:57:52+08:00 | 第三阶段：所有写操作接入同步日志（单词/释义/笔记/标签/词书/学习记录）+ 同步集成测试
96556a8 | 2026-11-03T19:37:14+08:00 | 移除未使用的 flutter_tts 依赖（其 Windows 构建需 nuget，阻塞桌面版编译）
f3ce5a1 | 2026-11-03T19:24:02+08:00 | 第三阶段：数据备份/恢复界面（JSON 备份、恢复、Markdown 导出）+ 备份往返测试
7021a86 | 2026-11-03T19:15:28+08:00 | 第二阶段：词汇管理（搜索/重命名/删除/释义增删改/笔记自动保存/标签）
2ee9086 | 2026-11-03T17:56:11+08:00 | P0 收尾：修复同步测试、接入网页端 SQLite、新增单词详情页与笔记编辑流程
a69ce20 | 2026-11-03T16:39:06+08:00 | 基线：Codex 交付的 P0 源码 + 架构文档（评估前快照）
```

## 本轮整理（2026-12-01）

1. 整合已有未提交的阅读、查词、SRS、统计和 Ollama 修改；没有倒填提交日期。
2. 移除内置 Windows 字体，改为调用系统字体，并兼容旧偏好与局部字体格式。
3. 统一 README、开发文档和 AI 声明；旧文档保留在 history 目录。
4. 修正首次构建流程，收集第三方许可，生成不含个人数据的发布包。
5. 本地参赛仓库过滤历史中的字体文件；原开发仓库和备份不改写旧历史。过滤后的提交 SHA 与本表不同，时间和消息可对应。

GitHub / Gitee 按作者要求暂缓发布。AI 辅助修改和测试如实见 ai-usage.md；开发记录不作为虚构人工编码比例的证明。
