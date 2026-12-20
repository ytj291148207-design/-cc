# 滚动长截图 CC 2.0.0 — SpringBoard 全屏采集版

这个版本直接在 SpringBoard 的 CC 模块里采集整块屏幕，不再注入前台 App，也不要求先打开目标 App。

## 为什么能抓“任意画面”

- CC 模块运行在 SpringBoard，使用 `UICreateScreenUIImage()` 读取当前显示内容。
- SpringBoard 拥有 `com.apple.QuartzCore.global-capture` 与 `com.apple.private.tcc.allow[kTCCServicePhotosAdd]`，因此可以全屏采集并直接写照片图库。
- 采集期间跳过控制中心自身窗口，避免把 CC 叠层拼进长图。
- 拼接仍由 `YJScrollShot` 完成：FAST-9、BRIEF-256、位移估计、固定 UI 掩膜、长图合成。

## 使用

1. 在任意界面打开控制中心，点“滚动长截图CC”。
2. 模块收起后开始全屏采集，并震动一次。
3. 在目标页面慢速滚动。
4. 再点磁贴结束。
5. 拼接并保存完成后震动一次，磁贴关闭。
6. 到照片图库查看长图。

不再需要：

- 先打开某个 App；
- 安装 Picsew；
- 注入 App 进程；
- ReplayKit 录屏扩展。

## 工程

- `PicsewCC.m`：CC 磁贴、开始/停止、全屏帧采集、拼接、相册保存、震动。
- `YJScrollShot.c/.h`：拼接算法核心。
- `YJScrollShotKit.m/.h`：UIImage 与拼接器适配。
- `PCWPrefs.m`：设置页（图标大小、素材目录）。
- `Resources/Info.plist`：CC bundle 元数据，含 `NSPhotoLibraryAddUsageDescription`。
- `Makefile`：只构建 CC bundle 与 Preferences tweak；不再构建 App 注入 agent。

## 构建

```sh
export THEOS=/path/to/theos
./build.sh
```

输出：

```text
dist/ScrollshotCC-rootless.deb
dist/ScrollshotCC-roothide.deb
```

## 注意

- `UICreateScreenUIImage()` 是 UIKit 私有符号；SpringBoard 进程可用。目标系统 iOS 16.3.1 仍需实测。
- 安全窗口（DRM/银行类）可能返回空白，这是系统保护行为。
- 若目标页面滚动速度过快，保持 20% 以上帧间重叠，算法才能稳定拼接。