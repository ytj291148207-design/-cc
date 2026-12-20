# 测试说明（2.7.0）

## 安装
1. 卸载旧版 ScrollshotCC，Respring。
2. roothide 安装 `ScrollshotCC-2.7.0-roothide.deb`；rootless 安装 `ScrollshotCC-2.7.0-rootless.deb`。
3. Respring。

## 设置页
打开系统「设置 → 滚动长截图CC」。顶部显示新图标、作者 Ntonia、版本号 2.7.0。
可调项：停止滚动后自动保存（1–5s）、进入键盘粘贴板、运行弹窗（宽度/高度/水平/垂直位置/文字颜色/背景颜色）、套壳模板（10 种）、图标大小与素材。

## 运行流程
1. 控制中心点「滚动长截图CC」→ 立即弹窗「长截图正在运行」，收起控制中心。
2. 2 秒后关闭弹窗、震动并开始采集。
3. 慢速滚动，停止滚动达到设置秒数后自动停止，第二次震动并弹窗「长截图运行已结束」。
4. 拼接 → 套壳（可选）→ PNG 保存相册 → 若开关开启，复制到系统粘贴板。

## 日志
```sh
log stream --style compact --predicate 'eventMessage CONTAINS "ScrollshotCC"'
```
关注 `setting hudWidth=...`、`framed template=...`、`lossless PNG Photos saved=1`、`copied to general pasteboard`。
