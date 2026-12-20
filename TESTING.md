# 测试说明（2.5.0 · 独立设置项 · 粘贴板 · 运行弹窗）

## 安装

1. 卸载旧版 ScrollshotCC。
2. Respring。
3. roothide 设备安装 `ScrollshotCC-2.5.0-roothide.deb`；rootless 安装 `ScrollshotCC-2.5.0-rootless.deb`。
4. 再次 Respring。

## 设置页

打开系统「设置」根级可出现独立的「滚动长截图CC」条目（PreferenceLoader，不再挂在控制中心设置里）。

设置项：

- 磁贴图标大小（8–48 pt）
- 停止滚动后自动保存（1–5 秒，0.1 秒步进，默认 2.3 秒）
- 进入键盘粘贴板（开/关，默认开）：开启后长截图保存成功会同时写入系统粘贴板，可在键盘/输入法粘贴板中使用
- 长截图套壳模板：无套壳 / iPhone 黑色钛金属 / iPhone 银色 / iPad 深空灰 / 极简卡片
- 磁贴图标素材目录与刷新
- 恢复默认设置

设置即时写入 plist 与 CFPreferences，下一次录制生效。

## 运行流程

1. 在控制中心点击「滚动长截图CC」。
2. 立即弹出「长截图正在运行」提示，控制中心收起；此提示会在启动前关闭，不会被截入画面。
3. 点击约 **2 秒后**，提示关闭、第一次震动，开始采集。
4. 在目标页面慢速滚动，保持帧间重叠。
5. 页面停止滚动达到设置秒数后自动停止；第二次震动并弹出「长截图运行已结束」。
6. 拼接 → 按设置套壳 → PNG 写入相册（如开启，同时复制到系统粘贴板）。
7. 打开照片 App 的“最近项目”查看。

## 日志

```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```

重点：

```text
[ScrollshotCC] setting copyToPasteboard=1
[ScrollshotCC] SpringBoard full-screen capture started; auto stop after 1.0s idle
[ScrollshotCC] framed template=1 size=...
[ScrollshotCC] lossless PNG Photos saved=1 error=(null)
[ScrollshotCC] copied to general pasteboard
```

如果设置 1.0 秒后日志仍显示 `auto stop after 2.3s idle`，把完整日志发我。
