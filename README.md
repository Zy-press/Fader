# Fader

A macOS menu bar mixer for adjusting the volume of individual apps. Turn down a game while keeping a voice call at full volume, or mute a browser without changing the system volume.

**0.2.0 · Preview** — macOS 14.2 or later, Apple silicon and Intel. Live per-app audio routing has not been fully verified on hardware.

## Build and run

Use a macOS 26 SDK or newer with the Swift and Clang toolchains. From the repository root, run

```sh
bash build.sh
open build/Fader.app
```

The default build produces a locally signed universal app. To build for the current Mac only, run `ARCHS="$(uname -m)" bash build.sh`. Move the app to Applications before enabling launch at login.

## Using Fader

1. Play audio in an app and click the sliders icon in the menu bar.
2. Drag its slider from 100% toward 0% or click mute. Allow system audio recording when macOS asks.
3. Return the slider to 100% and unmute to release that app’s audio route. Pause mixing to bypass all adjustments without losing your settings.

Fader follows the default output. Master volume and mute controls depend on device support. The current engine expects single-stream mono or stereo 32-bit float audio. Multichannel and some external interfaces may be unavailable.

## Privacy and development

Fader processes selected apps’ audio locally using Core Audio process taps. It does not save or transmit audio. When enabled, volume preferences are stored locally by app identifier.

Run `bash test.sh` for rendering and mixer model checks. The optional `bash signals.sh` builds two separate tone generators for manual testing. They play only when launched.

---

## 中文说明

Fader 是一款 macOS 菜单栏音量合成器，可单独调低或静音正在播放声音的应用，也可以切换输出设备、记住各应用的音量。界面支持简体中文和英文，macOS 26 及以上使用液态玻璃效果。

当前为 **0.2.0 预览版**，支持 macOS 14.2 及以上，逐应用调音尚未完成真机验证。使用 macOS 26 或更新版本的 SDK，在项目根目录运行上面的构建命令即可启动。

首次调低某个应用的音量时，请按系统提示允许录制系统音频。音频仅在本机实时处理，不保存、不上传。恢复到 100% 并取消静音即可让该应用恢复原有音频路径。部分外接声卡和多声道设备暂不支持。
