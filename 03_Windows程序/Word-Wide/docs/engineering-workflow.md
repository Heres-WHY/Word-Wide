# 返工预防、验证流程与后续工作

日期：2026-12-01。来源见 engineering-audit.md；当前规则在根 AGENTS.md。

## 返工案例的因果链

| 记录 | 触发 / 反复表现 | 原因分类 | 避免再付同样代价的做法 |
|---|---|---|---|
| 52c87fd | 删除后词库循环、历史单向关系修复 | _buildRows 的节点集已排除删除词，但邻接边仍引用无效节点；diff 明确加入 validIds 与边两端过滤，不是可凭标题归因的刷新循环 | 构图前使节点/边集合一致；覆盖软删除、筛选、孤立节点；双向关系修复另做兼容验证 |
| 38a23ae 及后续导航/笔记修复 | 前进后退与最后输入保存 | 页面生命周期未作为持久化边界 | 返回前 await，保存代际/dirty guard，立即返回后重开验证 |
| 436c8e1 及本会话后续选区修复 | 格式 undo/redo、侧栏挤压、跨段选择和持续选择 | 一次用户动作改变了文本、布局、焦点多个所有权 | 原文坐标唯一，划词不改变宽度，动作序列测试而非只找按钮 |
| 85f24c9→3e35a43→58c8a85→a4d673a，以及本会话行尾修复 | 图标位置、点击区域、展开/删除和换行多轮修改 | 先按视觉放置，未同时固定几何、hitbox 和选区契约 | 测量实际文字与全部点击区域；窄宽/缩放/局部字号、前后段落、增删后的矩阵 |
| 本会话主题和卡片反复 | 统一配色后要求保留独立卡片、控件字体多次调整 | 部分是偏好澄清，部分是修改范围过大；不能全部算 Bug | 修改前列页面影响表，区分语义色/品牌卡片/阅读纸色；保留一组视觉基准 |
| d74139a→e9c191c | 内置微软雅黑后来改为系统字体 | 本机体验目标掩盖资源分发约束 | 字体/数据/模型入库时确认来源；发布守卫检查源码和完整历史 |
| 9598669 与历史性能记录 | 中文路径构建、测试占用 sqlite3.dll、Profile 构建失败 | 环境约束及并行 native assets 争用 | 保留路径映射，脚本共享互斥，按风险选择测试 |
| e9c191c | 很多行为与许可整理积攒到一个大提交 | 变更和验证单元过大 | 单一原因小提交；实际命令/结果随提交记录，不补造历史 |
| 本轮故障注入 | studyWord 抛错后卡已前进，事件/任务未跟进 | 跨表动作缺失共同事务 | 原子写单元 + 中途失败测试；当前已复现，待修复 |

这是原因分类，不是按提交标题计算的精确 Bug 数量。用户改变偏好属于需求演进；没有以 Revert 开头的提交也不代表没发生行为回退。

## 已落地的本地自动化

Python 3.9+ 仅用于这些维护检查，不是应用运行依赖。Flutter 环境沿用 README。

```powershell
# 重新采集本地提交与热点证据（不推断工时）
python tools/audit_history.py --output local-audit-evidence.json
# 只读结构/资源/旧迁移守卫
python tools/project_guard.py
# 对外 Git 仓库使用；原私有历史保留旧字体时会故意失败
python tools/project_guard.py --public
# 验证守卫确实能拒绝违规（临时文件，无正式数据库）
python tools/test_project_guard.py

# 先看将运行哪些现有测试，不启动 Flutter
powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Area reader -DryRun
# 只运行守卫
powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -CheckOnly
# 实际按风险域验证
powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Area learning
# 发布候选：完整正常回归 + 原子性门禁，均通过才构建（包含原子性回归）
powershell -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Area release
```

| Area | 覆盖重点 |
|---|---|
| reader | 原文/显示坐标、跨段选区、格式、批注、不同尺寸 |
| data | 迁移、旧库/备份、词条、笔记离开保存 |
| learning | 任务、评分、SRS、测验、预测/统计与兼容特性 |
| appearance | 字体、全局主题、二级页面与阅读几何 |
| navigation | 导航历史、最近记录、目录与二级页面 |
| all | test/ 全部现有测试 |
| release | all 已含原子性验收，全部通过才 Windows 构建；源码公开历史检查另加 -Public |

多个风险域或跨持久化/UI 的改动用 all，不机械地为每处文案变化跑完整构建。名称映射到现有测试文件，不另造测试体系。失败先定位，不反复无修改地重跑求绿。

verify 和 build 脚本使用同名进程间 Mutex。一个脚本正运行时，另一个立即明确报 busy，避免两个工作目录共享 Flutter/native 工具链时的冲突；同一验证流程内嵌套 build 可重入。脚本异常退出由 finally 释放，abandoned mutex 可接管。**直接运行 flutter 命令绕过了此保护**；打包是构建完成后的独立步骤，不和构建并发。

## 守卫做什么、不做什么

- 固定已发布 schemaV1–V8 内容指纹；版本号、声明和迁移列表一致。新迁移可以追加，旧 SQL 不能原地改。
- 拒绝提交个人 DB、userdata、模型权重、未批准字体及明显私有 env/key 文件；忽略 build/dist/.dart_tool 等生成目录。
- 大页面行数和 UI 中 `AppServices.db` 标记采用现状棘轮。它是粗粒度提醒，不能发现所有 SQL 别名/动态调用，也不证明基线合理。
- 防止在 app.dart 重新接入被停用的 SyncScreen。不是完整运行调用图验证。
- --public 查可达 Git 对象名称，防止旧字体仅在 HEAD 删除却仍保留历史。不能替代完整秘密扫描、授权审核或所有不可达对象审查。
- 有合理例外时，在同一变更写明原因、风险和验证，更新基线；不把规则解释为额外用户审批要求，也不靠缩写代码绕行。

## 原子性验收（已修复并纳入正常回归）

```powershell
flutter test --no-pub test/study_atomicity_test.dart
# 旧审计命令仍可使用，直接转发到同一组回归
flutter test --no-pub tools/repro_study_atomicity_test.dart
```

16 项测试覆盖四种评分、写卡/事件/任务失败、被忽略的更新、首次建卡、无效评分、暂停、错误任务、重复学习与旧同步日志失败。release 流程运行整个 test/，因此自然包含事务验收，不重复再跑一次相同测试。原审计的受控失败事实保留在证据文件中，不能通过接受部分写入的断言来消除失败。

## 审计阶段实际验证（历史记录）

- project_guard.py 对当前工作树检查通过；未把私有原历史误当对外发布历史。
- 守卫 7 个独立测试通过（含追加新迁移的正例），含旧迁移修改、页面膨胀/新 UI 查询、私有库/字体、被停同步入口等负例。
- PowerShell 脚本语法检查通过；7 种 Area 的 DryRun 均找到实际存在的测试文件。
- 分别启动子进程 build / verify：持有锁时两者均在实际 Flutter 工作之前拒绝竞争；同线程锁重入检查通过。
- 在独立源码副本实际运行 verify -Area learning：27 项现有学习域测试通过。没有重跑无变化的全部 221 项，也没有重新打包应用二进制。
- 使用模拟 Flutter 执行器验证 release 门禁失败后不会继续构建；完整真实 release 全流程未重复运行，因为已知原子性验收仍失败。
- 独立故障注入诊断实际观察到 before=new、after=reviewing、events=0、task=pending。随后提供正确原子性期望的 opt-in 验收复现；它的失败是已知风险，不掩饰为绿色结果。

## 下一批小变更顺序与完成标准

| 顺序 | 变更 | 验收标准 |
|---|---|---|
| 已完成 | studyWord 原子事务 | 事件/任务失败都全部回滚；正常评分和当天补排无重复，原子性复现转为通过 |
| 2 | 删除无调用 SearchService、停用 SyncScreen、无调用数据库助手 | 每次一个原因；没有丢页面入口；相应静态/导航/搜索回归通过 |
| 3 | 词条详情查询快照 | 关系词名批量读取，查询数下降有记录；显示、最后字符保存和来源跳转不变 |
| 4 | 精读查词/AI 对话框分离 | ArticlesScreen 更小；跨段原文/格式/焦点/取消请求行为不变 |
| 5 | 明确同步退役边界 | 仓储不再依赖同步类型；旧数据/备份仍可恢复，HTTP/Ollama 不被误删 |
| 6 | 历史关系修复收敛 | 新库、旧库、恢复旧备份均满足双向关系；第二次启动不逐条全量扫描 |

## 今后的交付指标

有真实远程 PR 后再收集 opened、ready for review、首次 review、merged、CI 开始/结束与复审次数。按 PR 周期、等待、CI 执行和变更规模分别观察，不把任何一项换算成人工工时。缺陷记录区分新需求、回归、兼容、环境、发布资源与数据一致性；比较重开/同根因复发，而不只数“修复”标题。

本轮未创建定时任务或自动消息，也未发布 GitHub；这些是本地规则、脚本与未来 PR 模板。
