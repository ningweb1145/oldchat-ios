# iOS 12 分支（UIKit 全功能版）

> 主分支 [`master`](https://github.com/ningweb1145/oldchat-ios) 是 iOS 14 / SwiftUI 版；本分支是 iOS 12 / UIKit 版，功能对齐，两边可以互相收发消息。

**下载**：[`v2.3.4-ios12`](https://github.com/ningweb1145/oldchat-ios/releases/tag/v2.3.4-ios12) 里的 `OldChat-iOS-12-2.3.4.ipa`（未签名，需用 Sideloadly / AltStore 重签后安装）。

这条分支是给 **iOS 12.0 – 12.5 的老机型**准备的完整客户端。master 上的 SwiftUI 版最低要 iOS 14，
两台机器没办法共用一套界面代码，所以这里把整套 UI 用 UIKit 重写了一遍，功能不减。

- 分支：`ios12`
- 版本：`2.3.4 (26)`
- 最低系统：**iOS 12.0**（`MinimumOSVersion = 12.0`，架构 arm64）
- Bundle ID：`oldchat.cn.mcl.ios`（和 master 相同，可以直接覆盖安装，聊天记录、登录态都留着）

## 为什么要单独一条分支

iOS 12 上这些都不能用：

| master 用的 | iOS 12 的替代 |
| --- | --- |
| SwiftUI | UIKit：`UITableViewController` / Auto Layout |
| async / await（iOS 13+） | 同步函数 + `DispatchQueue` + 回调 |
| Combine（iOS 13+） | `NotificationCenter` + 字典状态 |
| CryptoKit（iOS 13+） | 纯 Swift 的 SHA-256 / HMAC / HKDF / MD5 / ChaCha20-Poly1305 / X25519 |
| SF Symbols、`UIColor.system*`、`insetGrouped` | 手写配色 + 文本按钮 + `.grouped` |

协议层（Noise_NK_25519_ChaChaPoly_SHA256、26 字节帧头、`/v3/rpc` 批量调用、
`SESSION_REQUIRED` 重握手重放、`UNAUTHORIZED` 静默重登）和 master 完全一致，
两版连的是同一个服务端，可以互相收发消息。

## 功能对照

- **消息**：会话列表、未读徽章、左滑免打扰、下拉刷新、历史消息分页、3 秒轮询增量同步
- **聊天**：文本、引用、@ 提醒、图片（相册发图自动压到 1600px）、名片、撤回、长按菜单复制
- **联系人**：好友申请、群聊、好友列表、加好友搜索、他人资料页
- **发现**：朋友圈（发布 / 点赞 / 评论 / 删除 / 九宫格看图）、表情广场（含上传）、
  主题市场（下载 zip / 上传主题包）、称号（解锁 / 佩戴 / 自定义）、刮刮乐、金币与签到
- **1.1.x 新接口**：群邀请列表与接受/拒绝、成员禁言（1 小时 / 24 小时 / 解除）、
  举报用户与我的举报、账号注销、先锋榜、主题更新检查
- **账号**：多账号（最多 8 个，登录页点圆钮直接切、设置页可切换 / 添加 / 删除），
  消息缓存按账号分目录，切回来还是各自的记录
- **我**：资料、设置（账号、服务器地址、重新解析接口、缓存分项统计与清理、退出登录）、群资料与退群

启动屏是一张纯色，没有任何文字或图案；登录成功后直接换根控制器，不做淡入过渡。

## 本地构建

```bash
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc \
  -sdk "$SDK" \
  -target arm64-apple-ios12.0 \
  -swift-version 5 -O -whole-module-optimization -parse-as-library \
  -module-name OldChat \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  -o build/OldChat $(find Sources12 -name '*.swift' | sort)
```

打包细节见 `.github/workflows/build-ios12.yml`，两个容易踩的坑：

1. **必须内嵌 Swift 运行时**。iOS 12.0 / 12.1 系统里没有 Swift ABI 库，
   不把 `libswiftCore.dylib` 之类塞进 `Payload/OldChat.app/Frameworks` 并加
   `@executable_path/Frameworks` 的 rpath，装上就是闪退。
2. **启动图用 storyboard**。`UILaunchScreen` 字典是 iOS 14 才认的键，
   iOS 12 上没有启动图会按 320×480 兼容模式渲染，整个界面被缩小一圈。

## 目录

```
Sources12/            全部源码（协议 + 模型 + UIKit 界面）
iOS12/Info.plist      iOS 12 的 Info.plist（MinimumOSVersion 12.0）
iOS12/LaunchScreen.storyboard
.github/workflows/build-ios12.yml
```

协议层的离线自测（RFC 向量）在 master 分支的 `tests/` 里，同一份实现两版共用。

## 验证到哪一步

CI（macos-15 + Xcode 16）上已经确认：

- 全量编译通过（`-target arm64-apple-ios12.0`，32 个源文件一次喂给 `swiftc`）
- ipa 内 `MinimumOSVersion = 12.0`，Mach-O `LC_BUILD_VERSION minos = 12.0.0`，架构 arm64
- 12 个 Swift 运行时 dylib 已内嵌到 `Frameworks/`，rpath 含 `@executable_path/Frameworks`
- `LaunchScreen.storyboardc`（纯色、无内容）、`Assets.car`、图标都在包里，主程序 1.2 MB

还没验证的：真机长时间运行、老机型上的握手耗时。手上没有 iOS 12 设备，
如果装上去有问题，把 Xcode 控制台日志或 `idevicesyslog` 输出贴到 issue 里。
