# 滚动长截图 CC 2.0.0（实验构建）

本工程把逆向得到的 YJScrollShot 拼接核心并入越狱插件。控制中心磁贴不启动 Picsew，也不调用 Picsew 广播扩展。

## 当前架构

- **CC bundle 在 SpringBoard**：管理磁贴状态，点击后发 Darwin start/stop 通知。
- **PCWCaptureAgent 注入 UIKit App**：仅当前前台 App 进程响应；调用公开 ReplayKit `RPScreenRecorder.startCaptureWithHandler:` 获取系统屏幕视频帧。
- **算法核心**：累计帧经 FAST-9 / BRIEF-256 / Hamming 匹配 / ZNCC 偏移搜索 / 固定 UI 掩膜拼接。
- **相册保存**：在采集 App 进程用 PhotoKit Add Only 写入。
- **不带 Picsew App、Picsew extension 或 helper App。**

因此“删掉 Picsew App 后使用”是设计目标；实际采集由插件注入的前台 UIKit App 执行，SpringBoard 本身不采集。

## 使用流程

1. 先打开要做长截图的 App，并让页面处于可滚动位置。
2. 打开控制中心，点“滚动长截图 CC”。磁贴收起后，ReplayKit 可能显示系统授权提示，确认开始。
3. 回到目标页面，缓慢向下滚动；保持画面有足够重叠（建议每屏滚动不超过约 70%）。
4. 再点 CC 磁贴停止；或者到达帧上限后自动停止。
5. 首次保存时，系统可能请求“仅添加照片”权限；授权后拼接结果写入照片图库。

## 工程文件

- `PCWCaptureAgent.m`：前台 App 内采集、关键帧、拼接和 Photos 写入。
- `YJScrollShot.c/.h`：纯 C 算法核心。
- `YJScrollShotKit.m/.h`：UIImage、CMSampleBuffer/ReplayKit pixel buffer 与拼接器适配。
- `PicsewCC.m`：稳定的 stock `CCUIToggleModule` 磁贴，保留原透明 P 图标和可调尺寸设置。
- `PCWCaptureAgent.plist`：`Classes = UIApplication`，注入 UIKit App。
- `PCWPrefs.plist`：设置页只注入 Preferences。
- `Makefile`：theos 构建 CC bundle 与两个 tweak dylib。

## 构建

```sh
export THEOS=/path/to/theos
./build.sh
```

输出 `dist/ScrollshotCC-rootless.deb` 与 `dist/ScrollshotCC-roothide.deb`。iOS 16.5 SDK、arm64+arm64e；roothide 打包脚本会重定位 dylib install name。

源文件在当前环境已通过 `clang -target arm64-apple-ios15.0 -fsyntax-only` 检查。ReplayKit 授权、Photos TCC Add Only 权限、真实设备上的跨进程通知与 roothide 加载仍需 iOS 16.3.1 目标机验证。

## 重要实现边界

- `RPScreenRecorder.startCaptureWithHandler:` 从前台 UIKit App 进程调用；系统掌控屏幕采集权限与提示。CC 磁贴触发后需要回到目标 App 滚动。
- Photos Add Only 使用宿主 App 的 TCC 身份。工程运行时提供 usage-description 字符串 shim，但 TCC 是否采纳运行时 Info.plist 改写，要以设备实测为准。
- 如目标系统对 Photos TCC 校验静态 bundle Info.plist，存图回调会报授权错误；届时应改用经过实机验证的 SpringBoard/ScreenshotServices 写入路径，或提供一个无界面宿主 target。那仍不需要 Picsew，但会成为包内的 host target。
- 本次只完成源码重构、接口编译检查和构建配置；尚未在 iPhone 上运行验证，暂不把它标作可直接安装的最终 deb。
