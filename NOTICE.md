# NeuG Gallery 的来源与许可

## Aves

NeuG Gallery 基于 Thibault Deckers 和社区贡献者开发的 [Aves](https://github.com/deckerst/aves)。上游基线为 [`db3e15bbc13026074359b5bbdc291fed45c44498`](https://github.com/deckerst/aves/tree/db3e15bbc13026074359b5bbdc291fed45c44498)。[上游提交记录](https://github.com/deckerst/aves/commits/db3e15bbc13026074359b5bbdc291fed45c44498/)保留了原项目的开发历史。

Copyright (c) 2020, Thibault Deckers. All rights reserved.

仓库根目录的 [LICENSE](LICENSE) 保留了 Aves 的 [BSD 3-Clause 许可原文](https://github.com/deckerst/aves/blob/db3e15bbc13026074359b5bbdc291fed45c44498/LICENSE)。NeuG Gallery 独立维护，对上游项目的引用仅用于说明代码来源。

Aves 提供了 Android 相册、媒体浏览、元数据处理、地图界面、翻译和相关测试。NeuG Gallery 在此基础上增加了以下功能。

- 通过 Dart SDK 在设备上运行 NeuG，保存照片与人物、标签、描述之间的关系。
- 支持本地人脸分组、多人合照筛选、照片描述全文检索和可选的模型服务。
- 使用 Apple PhotoKit 接入 iOS 系统相册，并在 Android 和 iOS 之间共用检索逻辑。

部分包名和目录保留了上游的 `aves` 命名。请将本版本的使用问题和修改建议提交给 [NeuG Gallery](https://github.com/neug-ai/neug-gallery/issues)。

## 其他组件

各组件保留各自的版权声明和许可。以下列出随仓库提供的主要第三方材料。

| 组件 | 来源与许可 |
| --- | --- |
| World Atlas 地图数据以及 Aves 改编的 Flutter、draggable_scrollbar、photo_view 和 flutter_highlight 代码 | [许可原文与来源](assets/THIRD_PARTY_NOTICES.txt)，代码对应关系见 [pubspec.yaml](pubspec.yaml) 的 Adaptations 部分 |
| AndroidX ExifInterface 的修改版 | [Apache License 2.0](android/exifinterface/LICENSE.txt)，原始版权声明见对应 Java 文件 |
| YuNet 与 SFace 人脸模型 | [来源、文件校验值和许可](android/app/src/china/assets/face_models/SOURCES.md) |
| lib_llama_cpp 插件 | [上游项目](https://github.com/gsmlg-app/lib_llama_cpp) 和 [MIT 许可](plugins/lib_llama_cpp/LICENSE) |
| NeuG Dart SDK | [安装脚本](scripts/setup_neug.sh) 单独下载 SDK。请保留所用版本随附的 LICENSE 和 NOTICE.txt。本项目收录了 [0.4.1 版本的声明](assets/THIRD_PARTY_NOTICES.txt) |

## 再分发

发布源码时请保留 [LICENSE](LICENSE) 中完整的版权声明、许可条件和免责声明。发布安装包时也要在配套文档或其他随附材料中提供这些内容。未经事先书面许可，不得使用原版权持有人或贡献者的名义为衍生产品背书或推广。

Android 可在「关于」页查看许可，iOS 可点「照片」页左上角的信息按钮查看许可。自行发布安装包时，还需核对实际打包的依赖、模型和地图服务各自的条款。
