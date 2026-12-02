# ForegroundVPN

面向 Dopamine 无根越狱、iOS 16.3 的 Theos 插件。设置页可多选应用；SpringBoard 根据当前最前台应用控制系统已选的 VPN，插件不调用 VPN 厂商 App，也不新建或切换 VPN 配置。

## 编译安装

1. 将本目录里的文件放到 GitHub 仓库根目录（保留隐藏的 `.github` 目录）。
2. 在 **Actions → Build rootless deb → Run workflow** 运行。推送代码也会触发构建。
3. 下载构建产物 `ForegroundVPN-rootless`，解压后用 Sileo 安装 `.deb`，重启桌面并重新打开设置。
4. 先在「设置 → VPN」手动选定配置并确认该配置可以连接。再在「设置 → ForegroundVPN」勾选目标应用，开启「启用」。默认关闭。

本地有完整 Xcode、Theos、ldid、dpkg 和含 Preferences 链接桩的 iPhoneOS 16.5 SDK 时，可以用：

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless \
  SYSROOT="$THEOS/sdks/iPhoneOS16.5.sdk" SDKVERSION=16.5 INCLUDE_SDKVERSION=16.5
```

## 行为

- 每 0.5 秒取一次 SpringBoard 前台应用；连续两次判断一致才生效。返回桌面、锁屏或切换到未选应用后，目标状态为断开。快速切换时，如果中间态未稳定到两次采样，则保持原状态。
- 自动化开启期间，手动切换系统 VPN 后，插件会重新按前台状态同步。关闭插件总开关后停止同步，不再改动当时的 VPN 状态。
- 设置页固定列出指定的五个 Bundle ID，内置常用应用，并尝试通过 LaunchServices 枚举已安装应用。新装应用后，重新启动「设置」以刷新列表。
- 需要先装好系统 VPN 配置；按需连接、厂商自动重连和 MDM Always-On 可能在断开后重新连接。插件不改动这些策略。插件也不会阻止应用在 VPN 建立前发出网络请求。

## 真机验收

建议先用关闭「按需连接」的 VPN 配置，在 iOS 16.3 实测：

| 操作 | 预期 |
| --- | --- |
| 启用，打开已勾选的 A | 系统 VPN 连接 |
| A 快速切换到已勾选的 B | VPN 保持连接（过渡画面未稳定时） |
| B 回桌面、锁屏或切到未选应用 | 系统 VPN 断开 |
| 返回 A 后从切换器结束 A，最终停留桌面 | 系统 VPN 断开 |
| 关闭插件总开关后手动开关 VPN | 插件不再同步 |

前台识别及 VPN 调用依赖 iOS 私有接口，已做选择器存在性检查；侧重普通个人或企业 VPN，不承诺 MDM 强制配置可断开。VPN 控制器接口参考 [BetterCCVPN 的 VPNStore](https://github.com/brkr1/BetterCCVPN/blob/main/VPNStore.m)。当前交付为源码及 CI 配置，需在 GitHub 上完成实际打包，并用目标设备验收。
