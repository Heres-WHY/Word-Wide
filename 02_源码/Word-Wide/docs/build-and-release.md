# 构建与发布

主交付：Windows x64。参照 README 安装 Flutter 和 Visual Studio 2022 C++ 桌面组件；首次需要网络下载依赖。已验证工具版本见验证文档。

## 构建

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_windows.ps1 -Flutter 'C:\flutter\bin\flutter.bat'
```

不传 `-Flutter` 时依次使用 `FLUTTER_ROOT/bin/flutter.bat` 和 PATH 中的 Flutter。脚本先执行 `pub get`，再构建 release；`-Offline` 是缓存齐全时的可选开关。`-Clean` 仅清理 Flutter 构建缓存，不操作个人数据库。临时盘符映射在 finally 中解除，避免中文路径编码导致原生构建失败。

完成后检查 `build/windows/x64/runner/Release/Word Wide.exe`，同目录 DLL、data 等必须一起保留。便携标记已由 CMake 安装。

## 打包

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\package_windows.ps1
```

打包脚本只从 Release 构建产物复制，拒绝捆绑 userdata、数据库、备份、Windows 字体或模型权重；加入 README、第三方说明与许可证。输出到 `dist/Word-Wide-Windows/` 和 `dist/Word-Wide-Windows.zip`。若目标已存在，脚本停止，避免覆盖已有包；可显式传 `-OutputName` 使用不同名称。

不要直接压缩整个安装目录。exe 旁的 `data/` 是运行资源，`userdata/` 是个人数据，两者不可混淆。

## 隔离验证

```powershell
& '.\build\windows\x64\runner\Release\Word Wide.exe' '--data-dir=C:\WordWideDemo'
```

验证首次启动、导入样文、查词、收词、复习、打卡与重开持久化。示例数据目录应为空的新目录；不要让录像过程改动正式个人词库。

## 第三方许可更新

依赖版本以 `pubspec.lock` 为准，已收集的许可证位于 `third_party/licenses/`。更新依赖后可用 Python 3 执行 `python tools/collect_licenses.py` 重建清单；Python 只用于维护清单，不是应用运行依赖。脚本读取 pub get 生成的 `.dart_tool/package_config.json` 与锁文件，不下载或猜测授权文本。

## 本地 Git 与公开导出

原开发仓库保留在原目录；参赛副本清除历史中打包的 Windows 字体及不应分发的本机产物。过滤会改变提交 SHA，但保持可保留提交的真实作者时间和消息；不倒填新提交日期。作者目前要求暂缓 GitHub 发布，因此本轮没有公开远程地址。
