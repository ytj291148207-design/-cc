# 测试说明（SpringBoard 全屏采集版）

## 安装

1. 卸载旧版 PicsewCC / ScrollshotCC。
2. Respring。
3. roothide 设备装 `ScrollshotCC-roothide.deb`；rootless 装 `ScrollshotCC-rootless.deb`。
4. 再次 Respring。

## 测试

1. 打开任意页面（不需要先切到某个 App；当前显示什么就抓什么）。
2. 打开控制中心，点“滚动长截图CC”。
3. CC 收起后应震动一次，表示全屏采集开始。
4. 在页面上慢速向下滚动，保持帧间重叠。
5. 再点磁贴停止。
6. 拼接并保存完成后再震动一次，磁贴关闭。
7. 打开照片 App，在“最近项目”查看。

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