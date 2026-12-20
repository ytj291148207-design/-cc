# 测试说明（SpringBoard 全屏采集版）

## 安装

1. 卸载旧版 PicsewCC / ScrollshotCC。
2. Respring。
3. roothide 设备装 `ScrollshotCC-roothide.deb`；rootless 装 `ScrollshotCC-rootless.deb`。
4. 再次 Respring。

## 测试

1. 打开任意页面（不需要先切到某个 App；当前显示什么就抓什么）。
2. 在控制中心点“滚动长截图CC”：立即震动，控制中心收起后约 0.55 秒开始采集，不需要再次点击模块。
3. 慢速滚动页面，确保帧间有重叠。
4. 页面首次发生滚动后，静止满设置的秒数（1–5 秒，默认 1 秒）自动停止，并震动一次；不需要手动暂停。
5. 拼接并保存到照片图库后，打开“照片”App 查看“最近项目”。

等待期间让画面静止，不要继续滚动；否则空闲计时会重新开始。

## 日志

```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```

重点：

```text
SpringBoard full-screen capture started
UICreateScreenUIImage returned nil
Photos saved=1 error=(null)
Photos Add Only status=...
```

若出现 `UICreateScreenUIImage returned nil`，检查目标系统是否仍导出该 UIKit 私有符号；若出现 `Photos saved=0`，把 error 内容发我。