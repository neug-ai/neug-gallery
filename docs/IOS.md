# 在 iPhone 上使用 NeuG Gallery

iOS 版用 Apple 的 PhotoKit 读取你允许访问的系统照片。Android 和 iOS 共用人物图集、人物分组、探索、描述检索和数据库代码。iOS 使用苹果地图选点，通过系统相册修改拍摄时间和坐标。原图的文件内容和系统相册显示的信息可能不同。

## 运行模拟器

在 Apple Silicon Mac 上安装完整的 Xcode、iOS 模拟器运行时和 CocoaPods。按照[项目首页](../README.md)安装 SDK。在仓库根目录执行以下命令，把示例路径换成本机照片的路径。

```sh
bash scripts/run_ios_simulator.sh '/path/to/group.jpg' '/path/to/lighthouse.jpg'
```

脚本优先复用已启动的 iPhone 模拟器。下次不传图片路径，就不会重复导入。要指定模拟器，可从 `xcrun simctl list devices available` 中复制设备名称后面的长编号，再设置 `IOS_SIMULATOR_UDID`。

已有运行中的模拟器时，也可以手动运行。把下面的设备编号换成 `./flutterw devices` 列出的 iPhone 编号。如果不使用云端聊天，请去掉最后的配置参数。

```sh
./flutterw run -t lib/main_china.dart -d '设备编号' --dart-define-from-file=.env
```

首次构建时 Xcode 会按 [GalleryVision 的配置](../ios/GalleryVision/Package.swift) 下载指定版本的 OpenCV 并校验。离线构建时可先下载配置中的 zip，核对 SHA-256，再把解压出的 `opencv2.xcframework` 放进 `ios/GalleryVision/`。人脸模型来自仓库内的 [face_models](../android/app/src/china/assets/face_models/) 目录，两端读取相同的文件。

## 验证功能

- 初次启动时选择允许访问的照片。授权范围改变后，切回应用会刷新。只在 iCloud 上、还没有下载到手机的原图可能无法分析。请先用系统「照片」把它下载到本机。
- 在「图集」里扫描人脸，给同框的两个人分别命名。在「探索」里点筛选按钮，输入两个人名，用逗号分开。只出现一次的人脸也会在 iOS 图集中显示。
- 在照片详情里保存标签和描述。例如写入“海边的红色灯塔”，重新打开应用，再到「照片」页点放大镜，搜索“灯塔”。
- 长按照片可多选，然后批量修改拍摄时间、地点或删除。地点菜单可选地图上的位置，也可以直接复制其他照片的坐标。删除后请在系统「照片」的「最近删除」中恢复。修改会影响系统照片库，建议只用测试图片操作。

如果照片有坐标却搜不到地点，可点「照片」页右上角的地图图标，确认启用备用地点查询。Apple 无法返回地名时，应用会将相应坐标交给 Photon 查询。再次点击该图标即可关闭，重启应用后也会恢复关闭状态。地名以实际行政区为准，例如波特兰角灯塔位于 Cape Elizabeth。

## 自动测试

以下命令会创建一台临时模拟器并导入指定照片。请至少提供一张正脸清楚的双人照。测试会给两个人物命名，写入标签和描述，重开数据库，验证同框查询、权限过滤和中文全文检索，再操作「图集」和「探索」页面。测试结束会删除这台临时模拟器。

```sh
bash scripts/test_ios_gallery.sh '/path/to/group.jpg' '/path/to/portrait.jpg'
```

测试程序不使用云端模型。要再次运行普通版，请重新执行 `bash scripts/run_ios_simulator.sh`。真机安装还需要在 Xcode 的 Runner 目标中选择自己的签名团队。
