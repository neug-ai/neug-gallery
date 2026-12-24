import 'package:flutter/widgets.dart';

bool useChineseMetadataLabels(BuildContext context) => Localizations.localeOf(context).languageCode == 'zh';

String localizedMetadataDirectoryTitle(String title) {
  const labels = {
    'Exif IFD0': '图像信息（EXIF IFD0）',
    'Exif SubIFD': '拍摄参数（EXIF）',
    'Exif Thumbnail': '缩略图（EXIF）',
    'Exif Interoperability': '兼容性信息（EXIF）',
    'Interoperability': '兼容性信息（EXIF）',
    'GPS': '位置信息（GPS）',
    'File': '文件信息',
    'File Type': '文件类型',
    'JPEG': 'JPEG 图像信息',
    'Adobe JPEG': 'Adobe JPEG 信息',
    'Ducky': 'Ducky 图像信息',
    'JFIF': 'JFIF 图像信息',
    'Huffman': '霍夫曼编码表',
    'Huffman Tables': '霍夫曼编码表',
    'PNG': 'PNG 图像信息',
    'PNG Textual Data': 'PNG 文本信息',
    'WebP': 'WebP 图像信息',
    'ICC Profile': '色彩配置（ICC）',
    'IPTC': '新闻元数据（IPTC）',
    'XMP': '扩展元数据（XMP）',
    'Photoshop': 'Photoshop 信息',
    'QuickTime': 'QuickTime 信息',
    'MP4': 'MP4 媒体信息',
    'Media': '媒体信息',
    'User Data': '用户数据',
    'Comment': '注释信息',
    'DNG': 'DNG 图像信息',
    'BMP Header': 'BMP 图像头',
    'GIF Header': 'GIF 图像头',
    'GIF Control': 'GIF 控制信息',
    'GIF Image': 'GIF 图像信息',
    'GIF Animation': 'GIF 动画信息',
    'GIF Comment': 'GIF 注释',
    'HEIF': 'HEIF 图像信息',
    'PSD Header': 'PSD 图像头',
    'AVI': 'AVI 媒体信息',
    'WAV': 'WAV 音频信息',
    'GeoTIFF': '地理信息（GeoTIFF）',
    'Cover': '封面信息',
  };
  final direct = labels[title];
  if (direct != null) return direct;

  final indexed = RegExp(r'^(.*?)( \d+)$').firstMatch(title);
  if (indexed != null) {
    final base = labels[indexed.group(1)];
    if (base != null) return '$base${indexed.group(2)}';
  }
  if (title.endsWith(' Makernote')) {
    return '${title.substring(0, title.length - ' Makernote'.length)} 厂商信息';
  }
  if (title.startsWith('PNG-')) {
    return 'PNG 数据块（${title.substring(4)}）';
  }
  if (title.startsWith('QuickTime ')) {
    const quickTimeLabels = {
      'Movie Header': '影片头',
      'Track Header': '轨道头',
      'Video': '视频信息',
      'Sound': '音频信息',
      'Metadata Header': '元数据头',
      'Metadata': '元数据',
      'User Data': '用户数据',
    };
    final suffix = title.substring('QuickTime '.length);
    return 'QuickTime ${quickTimeLabels[suffix] ?? suffix}';
  }
  return title;
}

String localizedMetadataTagLabel(String label) {
  const labels = {
    'Image Width': '图像宽度',
    'Image Height': '图像高度',
    'Image Description': '图像说明',
    'Make': '相机厂商',
    'Model': '相机型号',
    'Orientation': '方向',
    'Bits Per Sample': '每通道位数',
    'Photometric Interpretation': '像素构成',
    'Samples Per Pixel': '每像素采样数',
    'Rows Per Strip': '每条带行数',
    'Strip Offsets': '条带偏移量',
    'Strip Byte Counts': '条带字节数',
    'Planar Configuration': '平面配置',
    'YCbCr Positioning': 'YCbCr 定位',
    'Reference Black/White': '黑白参考值',
    'X Resolution': '水平分辨率',
    'Y Resolution': '垂直分辨率',
    'Resolution Unit': '分辨率单位',
    'Software': '处理软件',
    'Date/Time': '修改时间',
    'Artist': '作者',
    'Copyright': '版权',
    'Exposure Time': '曝光时间',
    'F-Number': '光圈值',
    'Exposure Program': '曝光程序',
    'ISO Speed Ratings': 'ISO 感光度',
    'Sensitivity Type': '感光度类型',
    'Recommended Exposure Index': '推荐曝光指数',
    'Exif Version': 'EXIF 版本',
    'Components Configuration': '分量配置',
    'Compressed Bits Per Pixel': '每像素压缩位数',
    'Date/Time Original': '拍摄时间',
    'Date/Time Digitized': '数字化时间',
    'Shutter Speed Value': '快门速度',
    'Aperture Value': '光圈',
    'Brightness Value': '亮度',
    'Exposure Bias Value': '曝光补偿',
    'Max Aperture Value': '最大光圈',
    'Subject Distance': '主体距离',
    'Metering Mode': '测光模式',
    'Light Source': '光源',
    'Flash': '闪光灯',
    'Focal Length': '焦距',
    'User Comment': '用户注释',
    'Sub-Sec Time': '亚秒时间',
    'Sub-Sec Time Original': '拍摄亚秒时间',
    'Sub-Sec Time Digitized': '数字化亚秒时间',
    'FlashPix Version': 'FlashPix 版本',
    'Color Space': '色彩空间',
    'Exif Image Width': 'EXIF 图像宽度',
    'Exif Image Height': 'EXIF 图像高度',
    'White Balance Mode': '白平衡',
    'Digital Zoom Ratio': '数码变焦',
    'Focal Length 35': '等效 35mm 焦距',
    'Focal Length 35mm': '等效 35mm 焦距',
    'Focal Plane X Resolution': '焦平面水平分辨率',
    'Focal Plane Y Resolution': '焦平面垂直分辨率',
    'Focal Plane Resolution Unit': '焦平面分辨率单位',
    'Sensing Method': '感光方式',
    'File Source': '文件来源',
    'Scene Type': '场景类型',
    'Custom Rendered': '自定义处理',
    'Exposure Mode': '曝光模式',
    'Scene Capture Type': '场景拍摄类型',
    'Gain Control': '增益控制',
    'Contrast': '对比度',
    'Saturation': '饱和度',
    'Sharpness': '锐度',
    'Subject Distance Range': '主体距离范围',
    'Body Serial Number': '机身序列号',
    'Lens Specification': '镜头规格',
    'Lens Make': '镜头厂商',
    'Lens Model': '镜头型号',
    'Lens Serial Number': '镜头序列号',
    'Interoperability Index': '兼容性标识',
    'Interoperability Version': '兼容性版本',
    'Related Image File Format': '关联图像格式',
    'Related Image Width': '关联图像宽度',
    'Related Image Height': '关联图像高度',
    'GPS Latitude Ref': '纬度方向',
    'GPS Latitude': '纬度',
    'GPS Longitude Ref': '经度方向',
    'GPS Longitude': '经度',
    'GPS Altitude Ref': '海拔基准',
    'GPS Altitude': '海拔',
    'GPS Time-Stamp': 'GPS 时间',
    'GPS Date Stamp': 'GPS 日期',
    'File Name': '文件名',
    'File Size': '文件大小',
    'File Modified Date': '文件修改时间',
    'Detected File Type Name': '文件类型',
    'Detected MIME Type': 'MIME 类型',
    'Expected File Name Extension': '文件扩展名',
    'Compression Type': '压缩类型',
    'Data Precision': '数据精度',
    'Number of Components': '颜色分量数',
    'Number of Tables': '编码表数量',
    'Version': '版本',
    'Units': '单位',
    'Thumbnail Width Pixels': '缩略图宽度',
    'Thumbnail Height Pixels': '缩略图高度',
    'Thumbnail Data': '缩略图数据',
    'Offset Time': '时区偏移',
    'Offset Time Original': '拍摄时区偏移',
    'Offset Time Digitized': '数字化时区偏移',
    'CMM Type': '色彩管理模块类型',
    'Class': '配置文件类别',
    'Color space': '色彩空间',
    'Profile Connection Space': '配置文件连接空间',
    'Profile Date/Time': '配置文件创建时间',
    'Signature': '配置文件签名',
    'Primary Platform': '主要平台',
    'CMM Flags': '色彩管理模块标志',
    'Device Manufacturer': '设备制造商',
    'Device Model': '设备型号',
    'Device Attributes': '设备属性',
    'Rendering Intent': '渲染意图',
    'XYZ values': 'XYZ 参考值',
    'Profile Creator': '配置文件创建者',
    'Tag Count': '标签数量',
    'Profile Description': '配置文件说明',
    'Profile Copyright': '配置文件版权',
    'Profile Size': '配置文件大小',
    'Media White Point': '介质白点',
    'Red Colorant': '红色原色点',
    'Green Colorant': '绿色原色点',
    'Blue Colorant': '蓝色原色点',
    'Red TRC': '红色调响应曲线（TRC）',
    'Green TRC': '绿色调响应曲线（TRC）',
    'Blue TRC': '蓝色调响应曲线（TRC）',
    'Technology': '显示技术',
  };
  final direct = labels[label];
  if (direct != null) return direct;

  final component = RegExp(r'^Component (\d+)$').firstMatch(label);
  if (component != null) return '颜色分量 ${component.group(1)}';
  final huffmanTable = RegExp(r'^Huffman Table (\d+)$').firstMatch(label);
  if (huffmanTable != null) return '霍夫曼编码表 ${huffmanTable.group(1)}';
  final parsingError = RegExp(r'^Error\[\d+\]$').firstMatch(label);
  if (parsingError != null) return '解析提示';
  return label;
}

String localizedMetadataValue(String value) {
  value = value.replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]'), '').replaceAll('\uFFFD', '').trim();

  // ICC `mluc` values are described as e.g. `1 enUS(sRGB\0...)` by
  // metadata-extractor. Keep the actual text and hide the record count,
  // locale wrapper and NUL padding from the presentation layer.
  final iccLocalizedText = RegExp(r'^\d+\s+[A-Za-z]{4}\((.*)\)$', dotAll: true).firstMatch(value);
  if (iccLocalizedText != null) {
    value = iccLocalizedText.group(1)!.trim();
  }

  if (value.startsWith('ICC data describes an invalid date/time:')) {
    return 'ICC 配置中的日期和时间无效（原始值为全零）';
  }

  const values = {
    'Unknown': '未知',
    'Horizontal (normal)': '水平（正常）',
    'Mirror horizontal': '水平镜像',
    'Rotate 180': '旋转 180°',
    'Mirror vertical': '垂直镜像',
    'Mirror horizontal and rotate 270 CW': '水平镜像并顺时针旋转 270°',
    'Rotate 90 CW': '顺时针旋转 90°',
    'Mirror horizontal and rotate 90 CW': '水平镜像并顺时针旋转 90°',
    'Rotate 270 CW': '顺时针旋转 270°',
    'Inch': '英寸',
    'Centimetre': '厘米',
    'Auto exposure': '自动曝光',
    'Manual exposure': '手动曝光',
    'Auto bracket': '自动包围曝光',
    'Auto white balance': '自动白平衡',
    'Manual white balance': '手动白平衡',
    'No flash': '未使用闪光灯',
    'Flash did not fire': '闪光灯未触发',
    'Flash fired': '闪光灯已触发',
    'Normal process': '标准处理',
    'Custom process': '自定义处理',
    'Standard': '标准',
    'Landscape': '风景',
    'Portrait': '人像',
    'Night scene': '夜景',
    'Directly photographed image': '直接拍摄图像',
    'One-chip color area sensor': '单芯片彩色区域传感器',
    'Digital still camera': '数码相机',
    'Input Device': '输入设备',
    'Display Device': '显示设备',
    'Output Device': '输出设备',
    'Device Link': '设备链接',
    'Color Space Conversion': '色彩空间转换',
    'Named Color': '命名颜色',
    'Perceptual': '感知',
    'Media-Relative Colorimetric': '媒体相对色度',
    'Saturation': '饱和度',
    'ICC-Absolute Colorimetric': 'ICC 绝对色度',
  };
  final direct = values[value];
  if (direct != null) return direct;
  return value.replaceAllMapped(
    RegExp(r'(\d+) bytes\b'),
    (match) => '${match.group(1)} 字节',
  );
}
