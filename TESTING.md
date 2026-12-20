# 测试说明（2.4.0 · SpringBoard 全屏采集 + 套壳模板）

## 安装

1. 卸载旧版 ScrollshotCC。
2. Respring。
3. roothide 设备安装 `ScrollshotCC-2.4.0-roothide.deb`；rootless 安装 `ScrollshotCC-2.4.0-rootless.deb`。
4. 再次 Respring。

## 设置页

打开系统「设置」→「滚动长截图CC」，可以看到：

- 磁贴图标大小（8–48 pt）
- 停止滚动后自动保存（1–5 秒，默认 2.3 秒，0.1 秒步进）
- 长截图套壳模板：无套壳 / iPhone 黑色钛金属 / iPhone 银色 / iPad 深空灰 / 极简卡片
- 磁贴图标素材目录与刷新按钮
- 恢复默认设置

设置保存后立即生效，无需 Respring。停止滑块改为 1.0 秒后，下一次采集会在最后一次有效滚动后约 1 秒自动停止。可查看日志中的 `auto stop after 1.0s idle` 确认值已生效。

## 测试

1. 打开任意页面。
2. 在控制中心点“滚动长截图CC”：立即震动，控制中心收起后约 0.55 秒开始采集，不需要再次点击模块。
3. 慢速滚动页面，确保帧间有重叠。
4. 页面首次发生滚动后，静止满设置的秒数（默认 2.3 秒）自动停止，并震动一次。
5. 自动拼接；若选了套壳模板，会先套壳再写入照片图库（PNG）。
6. 打开“照片”App 查看“最近项目”。

## 日志

```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```

重点：

```text
[ScrollshotCC] setting idleSeconds=1.0
[ScrollshotCC] SpringBoard full-screen capture started; auto stop after 1.0s idle
[ScrollshotCC] framed template=1 size=...
[ScrollshotCC] lossless PNG Photos saved=1 error=(null)
```

如果设置 1.0 秒后日志仍显示 `auto stop after 2.3s idle`，请把完整日志发我。
