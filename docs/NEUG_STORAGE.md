# 相册怎样使用 NeuG

系统相册保存原图。Android 使用系统媒体库里的标识，iOS 将 PhotoKit 的本地标识加上 `ph://` 前缀。应用用这个标识把系统照片和 NeuG 里的照片记录对应起来。两个设备各自在本机建库，应用不会在设备之间自动同步人物姓名或标签。

## 人物、标签和描述

扫描人脸时，OpenCV 先用 YuNet 找出人脸，再用 SFace 为每张脸计算一组描述外观特征的数字。应用按相似度分组，并把结果写入图数据库。例如，一张合影里的两张脸分别属于甲和乙。

```text
照片 ── HAS_FACE ── 人脸 1 ── IDENTIFIES ── 甲
  └─── HAS_FACE ── 人脸 2 ── IDENTIFIES ── 乙
```

[人物索引](../lib/model/face/face_index.dart) 管理扫描、命名和合并。[筛选逻辑](../lib/model/explore/photo_search_repository.dart) 从 NeuG 读出照片和人物的关系，再对当前有权访问的照片，逐张检查指定的人名是否全部出现。地点来自系统照片的坐标和地址。输入地点时还会筛选地址，缺少地名的照片可能需要联网查询。

[标签和描述](../lib/model/explore/photo_labels.dart) 也保存在 NeuG 中。描述通过 `HAS_CAPTION` 关联到照片。应用使用 NeuG 的全文检索扩展 FTS 和结巴分词查找描述，最后只展示当前可见的照片。手写的描述和自动生成的描述会分开标记。

## 数据库调用

[NeugStore](../lib/model/db/neug_store.dart) 管理相册的数据结构、查询和事务。它通过 [Dart SDK](https://github.com/neug-ai/neug-dart) 调用 NeuG 的 C 接口，SDK 负责管理原生对象和后台执行。数据库位于应用私有的数据库目录下，目录名为 `neug`。

例如，以下操作会在一个事务中创建或找到一条照片记录，再替换它的标签。任一步失败，数据库会撤销这次事务中的修改。

```dart
await neugStore.init();
await neugStore.transaction(() async {
  await neugStore.query(
    r'MERGE (p:Photo {uri:$uri})',
    params: {'uri': uri},
  );
  await neugStore.replacePhotoTags(uri, ['海边']);
});
```

应用按 200 字节分段保存较长的人脸特征等数据。读取多个片段时使用 `readTransaction()`，以免读取过程中其他操作修改了记录。事务回调内的辅助函数会复用同一个事务，请勿嵌套开启事务。

## 编译和验证

通常只需按[项目首页](../README.md)准备移动端 SDK。Flutter 构建时会自动选择相应原生库。当前 Android 的 `china` 构建只打包 ARM64。iOS 真机和 ARM64 模拟器分别使用 `ios_arm64_device` 和 `ios_arm64_simulator` 中的库。

如要在电脑上运行 `./flutterw test`，还需准备电脑对应的 NeuG 原生库。移动端下载包没有这份库。例如在 Apple Silicon Mac 上，把同版本、含所需扩展的 macOS 版 `libneug.dylib` 放到 `../neug-dart/native/macos_arm64/`。请勿拿 iOS 模拟器的库代替。仅运行手机应用或 [iOS 模拟器测试](IOS.md) 不需要这份桌面库。

修改引擎时可参考 NeuG 主库的 [Android 构建说明](https://github.com/alibaba/neug/blob/main/scripts/README.android.md) 和 [iOS 构建脚本](https://github.com/alibaba/neug/blob/main/scripts/build_ios.sh)。更换数据库版本前请保留数据备份。
