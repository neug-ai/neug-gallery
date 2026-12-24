# NeuG Gallery

NeuG Gallery 是基于 [Aves](https://github.com/deckerst/aves) 独立开发和维护的 Flutter 相册。原项目由 Thibault Deckers 和社区贡献者开发，提供 Android 相册浏览、照片信息查看和管理等功能。感谢 Aves 团队开放源码。

我们在此基础上接入了 [NeuG](https://github.com/alibaba/neug) 和 [Dart SDK](https://github.com/neug-ai/neug-dart)，支持 Android 和 iOS。原图留在系统相册里，应用把照片标识、人物关系、标签和描述存入本机的图数据库。

例如，给合影里的两个人分别取名后，在「探索」的筛选框里用逗号分隔输入两个人名，就能找出两人同框的照片。还可以给照片写上“海边的灯塔”，再用“灯塔”搜索描述。这两种操作都不需要大模型账号。

## 运行

以下命令都在本仓库根目录执行。项目用 Flutter 3.47.2 验证。请先安装 Flutter，再用 `flutter doctor` 检查目标平台的工具。Android 需要 Android SDK 和 JDK 21。iOS 需要 Apple Silicon Mac、完整的 Xcode、iOS 模拟器和 CocoaPods。

```sh
bash scripts/setup_neug.sh
./flutterw pub get
./flutterw devices
```

第一步下载并校验 [NeuG 移动端 SDK 0.4.1](https://github.com/alibaba/neug/releases/tag/v0.4.1)。应用通过相对路径引用同级目录 `../neug-dart`，里面应有 `pubspec.yaml`、`lib/` 和 `native/`。如果该目录已经存在，脚本会保留它。第二步安装 Flutter 依赖。第三步列出电脑能连接到的手机和已启动的模拟器。

### Android

连接 ARM64 手机，或在 Android Studio 的 Device Manager 中启动 ARM64 模拟器。将下面的 `emulator-5554` 换成设备列表里的实际编号。这里的 `china` 是项目中包含 NeuG 的构建配置名称。

```sh
./flutterw run --flavor china -t lib/main_china.dart -d emulator-5554
```

如需单独打包调试版，执行 `./flutterw build apk --debug --flavor china --target-platform android-arm64 -t lib/main_china.dart`。输出文件为 `build/app/outputs/flutter-apk/app-china-debug.apk`。

### iOS

```sh
bash scripts/run_ios_simulator.sh
```

脚本会启动 iPhone 模拟器并运行应用。可在命令后加上要导入系统相册的图片路径。首次构建还要下载 OpenCV。详见 [iOS 使用和测试说明](docs/IOS.md)。

## 试用

1. 允许访问准备好的照片。请至少选一张能看清两个人正脸的合影，另选几张单人照，方便对比。
2. 进入「图集」，点右上方的人脸扫描按钮。扫描完成后打开人物图集，为人物命名。同一个人被分成多组时，可手动合并。扫描只做相似人脸分组，照片里的人的名字由你填写。
3. 打开「探索」，点「按人物、地点和标签筛选」。输入两个名字，例如“甲，乙”，检查结果是否只包含同框照。地点筛选需要照片带坐标和可解析的地址。
4. 打开照片详情，编辑标签和描述。通过「搜索照片描述」查找完整词语。全文检索按分词结果匹配，搜索单字“塔”不一定能找到“灯塔”。

## 数据和可选服务

- 人脸模型随应用打包。图集中的「端侧打标签」另需先下载约 330 MB 的模型。识别结果保存在此应用的私有目录。卸载应用会丢失这些本地数据。
- 地点名称查询可能把坐标交给系统或地图服务。修改时间、地点和删除照片会影响系统相册，请先用测试照片体验。
- 使用千问聊天时，问题及相关照片信息会发送到模型服务。选择需要视觉理解的功能时，还可能发送缩略图。相关调用可能计费。
- 如需本地调试聊天，可把 `.env.example` 复制成 `.env`，填写自己的 `QWEN_API_KEY`，并按账号配置 `QWEN_BASE_URL` 和 `QWEN_MODEL`。在上述 `./flutterw run` 命令后追加 `--dart-define-from-file=.env`。iOS 使用 [手动运行命令](docs/IOS.md)。Android 高德地图的 `AMAP_KEY` 按需填写。请勿提交密钥或分发带有个人密钥的应用包。

## 开发与许可

[NeuG 数据存储](docs/NEUG_STORAGE.md) 介绍了应用、Dart SDK 和原生库各自的职责。运行 `./flutterw analyze` 检查代码。在电脑上运行 `./flutterw test` 还需按存储说明准备桌面原生库。

本项目基于 [Aves 的这一版源码](https://github.com/deckerst/aves/tree/db3e15bbc13026074359b5bbdc291fed45c44498)。Aves 原始版权归属为 Copyright (c) 2020, Thibault Deckers。完整的 BSD 3-Clause 许可、再分发条件和免责声明见 [LICENSE](LICENSE)。

请在 [NeuG Gallery Issues](https://github.com/neug-ai/neug-gallery/issues) 反馈本版本的问题。本项目由 NeuG 社区独立维护，与 Aves 官方发布分开。上游来源、主要改动、其他组件的许可和分发说明见 [NOTICE.md](NOTICE.md)。
