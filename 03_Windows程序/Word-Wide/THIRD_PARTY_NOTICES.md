# 第三方资源来源与许可证

本文件只声明本项目使用的第三方资源，不把这些资源的许可证扩大解释为整个原创应用的许可证。

| 资源 | 来源与用途 | 授权文本 |
|---|---|---|
| ECDICT 通用英汉词典 | https://github.com/skywind3000/ECDICT；离线释义、词频和考试标签，转换过程与原始 CSV SHA256 见 assets/dictionary/SOURCE.md | MIT，assets/dictionary/LICENSE.txt |
| 四六级词表 | https://github.com/grhliu/wordtyper-vocabularies/tree/b5790cafcad1795873410e984c834ef1ddac20ac/vocabularies；保留词、音标与译文，底层词典来自 ECDICT | MIT，assets/wordbooks/LICENSES.txt |
| Flutter / Dart 与依赖 | 精确解析版本见 pubspec.lock；开发和运行依赖均列入 third_party/README.md | 完整文本见 third_party/licenses/ |
| Material Icons | Flutter SDK 提供，来源 https://github.com/google/material-design-icons | Apache-2.0，third_party/licenses/material_icons.txt |
| SQLite / 原生插件 | 通过锁定的 SQLite/FFI 依赖提供；相关上游声明保留于依赖许可证和 Flutter 生成的 NOTICES | 见 third_party/licenses/sqlite3.txt 等实际包声明 |
| Windows 字体与系统语音 | 仅调用设备已安装字体和语音；用户自行安装 | 不随源码或发布包分发字体 / 语音文件 |
| Ollama 与可选模型 | https://github.com/ollama/ollama；用户单独安装，本项目仅调用本机 HTTP 接口 | 不随本项目分发服务或权重；用户另行遵循对应服务和模型许可证 |

## 字体分发修正

此前本机开发版本曾打包微软雅黑字体，参赛源码与发布包已移除这些文件，并改用系统字体名称 Microsoft YaHei。系统未安装时由字体回退处理，不下载或复制 Windows 字体。字体使用与再分发的区别参见 https://learn.microsoft.com/en-us/typography/fonts/font-faq 。公开导出的 Git 历史也须过滤旧字体文件，而不只是删除最新版本。

## 示例与原创资产

examples/demo-article.txt 为本次提交由 Codex 辅助编写的样例短文，不复制商业外刊。Word Wide 品牌图为项目既有的作者提供素材，本地提交 b096d1b（Replace Word Wide app and web icons with supplied artwork）记录了导入过程；本轮保留该项目标识，未引入新的第三方图片，也不虚构素材的 AI 生成工具。

## 包内许可证

依赖授权从实际已解析版本的 LICENSE 原文收集，而不是仅写一个 MIT 总声明。版本更新后须重新收集；当前列表可能包含仅用于测试 / 构建的包，保留这些声明不会使其自动成为运行依赖。Flutter 构建还会生成 data/flutter_assets/NOTICES.Z。完整发布包同时保留通知和授权目录。
