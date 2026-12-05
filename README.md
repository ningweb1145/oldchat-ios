# 旧聊 iOS

旧聊的 iOS 原生客户端，协议与服务端（Android 1.0.40-dev）完全一致。同一个账号、同一套服务，两个分支之间可以互相收发消息。

## 两个分支

| 分支 | 界面 | 最低系统 | 版本 | 适合谁 |
| --- | --- | --- | --- | --- |
| `master`（当前） | SwiftUI + Material 3 Expressive | iOS 14.0 | 2.3.8 (30) | 新系统，默认用这个 |
| [`ios12`](https://github.com/ningweb1145/oldchat-ios/tree/ios12) | 全 UIKit，功能对齐 | iOS 12.0 | 2.3.6 (28) | iPhone 6 / 6s / 7 / 8 / X 等停在 iOS 12 的机器 |

两个分支的 Bundle ID 都是 `oldchat.cn.mcl.ios`，装哪个都能覆盖安装，聊天记录和登录态保留。
iOS 12 版把 SwiftUI 换成 UIKit、async-await 换成同步回调、Combine 换成 NotificationCenter、
CryptoKit 换成纯 Swift 密码学，协议层与 master 完全相同。

- 包名 `oldchat.cn.mcl.ios` · 显示名「旧聊」
- 纯 Swift，无 CocoaPods / SPM 依赖，`swiftc` 直编，[Releases](https://github.com/ningweb1145/oldchat-ios/releases) 提供未签名 ipa
- master 约 14,700 行、44 个源文件；ios12 分支约 7,100 行、32 个源文件（界面代码少了 SwiftUI 的声明式封装）

> 本仓库只包含客户端。服务端接口说明见 [`docs/API.md`](docs/API.md)。
> 下面列的是 master（iOS 14 / SwiftUI）的功能，`ios12` 分支实现同一套功能，只是界面换成了 UIKit。

## 功能

**消息**

- 文本 / 图片 / 动图 / 视频 / 语音 / 文件 / 红包 / 名片 / 系统消息 / 合并转发，正文是富文本 JSON 时自动取 `text`，不会把花括号渲染出来
- **动图**：GIF 原样上传（不转 JPEG），聊天里按帧播放，点开可全屏；会话列表预览显示「[动图]」
- **视频**：发送前一律转成 mp4（相册里的 mov 也转），压到 720p；按官方的 `type=9` + `video` 对象发送（带首帧缩略图），别的客户端也能正常显示成视频气泡，不再是「文件」；气泡显示首帧 + 播放键 + 时长，点开全屏播放（AVPlayer，可拖动进度 / 全屏）
- **引用可追溯**：点引用块跳到原消息并闪三下高亮，目标在更早的历史里会自动往前翻页查找（最多 6 页）
- **群聊 @**：输入 `@` 弹成员面板选人，长按别人头像直接 `@` 他；正文里的 `@昵称` 高亮，@ 到自己时主色加粗；发送时带 `mentions` 数组，文字删了 uid 也跟着删
- 正在输入提示（头像 + 昵称 + 三点跳动），昵称来自好友列表 / 群成员名单 / 历史消息作者名三路合并
- 长按菜单：复制、引用、转发、撤回、删除；左滑快速引用
- 聊天内搜索、聊天文件、精确已读、回到底部、未读计数

**发送**

- 相册图片（压缩后上传）、视频（720p 压缩后上传）、系统文件选择器、录音上传
- 输入栏「+」改成一张**连体小卡片**：表情 / 相册 / 视频 / 文件 / 语音 / 红包 / 名片 七行连着排，贴着加号上沿弹出，不再占满半屏
- 红包、名片（选好友或群，发 `type=7` 的 `{"card":{...}}`）
- 合并转发（多选会话）
- **表情**：聊天输入栏「+ → 表情」打开面板，分「我的 / 表情广场」两页
  - 我的：从相册添加，点一下直接发送；长按可复制图片或删除
  - 广场：挑喜欢的「收藏」，图片当场下载到本机；收藏过的会打书签角标
  - 发出的是带 `{"emoji":1}` 标记的图片消息，两端都按无气泡小贴纸渲染

**个性化**

- **主页背景**：我 → 外观 → 主页背景，选一张相册图片，自动裁切压缩后存进 App 自己的目录
  （不保存相册地址或外链），可调模糊与压暗；会话列表的卡片会变成半透明，文字始终清楚
- 主题色、自定义色相、跟随系统 / 浅色 / 深色

**群聊**

- 群资料、公告、全员禁言、成员网格、邀请、踢人、设/撤管理员、改群昵称、转让群主、退群、解散、建群、加入群聊
- 群名片页：群号、成员数、加群方式，按钮三态「进入群聊 / 加入群聊 / 等待审核」

**社交**

- 好友申请列表与同意/拒绝、按用户名/旧号/UID 搜人、加好友附言、备注、删好友
- 朋友圈：发布多图、点赞、评论、删除、查看某人的朋友圈

**新接口（1.1.x）**

- 群邀请：通讯录「群邀请」列表，接受后直接进入该群
- 群成员禁言：群资料里点成员，禁言 1 小时 / 24 小时 / 解除
- 举报：资料页右上角「举报」，选类型填说明；「我 → 我的举报」看进度
- 账号注销：设置 → 账号 → 注销账号，密码 + 输入「注销」双重确认
- 先锋榜：我 → 先锋榜
- 主题更新检查、小程序卡片渲染所需字段已在接口层就位

**账号**

- **多账号**：最多保存 8 个账号，登录页点头像直接切，设置页可切换 / 添加 / 删除
- 账号密码存 Keychain，切换时用保存的密码重新登录，不用重输
- 每个账号一套独立的消息缓存目录，切回来还是各自的聊天记录
- 退出登录不删账号，随时能从列表切回

**其它**

- 表情广场、主题市场（浏览 / 下载 / 发布 ZIP / 删除）、称号（目录 / 解锁 / 佩戴 / 自定义）
- 刮刮乐、签到、钱包余额、找回账号、重置密码、改密码、绑定邮箱、编辑资料
- 外观：11 种预设色 + 色相自定义 + 跟随系统/浅色/深色，动态种子色生成整套色板
- 设置 → 存储与缓存：分项统计聊天记录 / 图片与网络缓存 / 临时文件 / 主题包的占用，可整体或分项清理，清完 toast 显示释放量
- 设置 → 接口自检：六步跑分发节点、公钥、握手、鉴权、会话、增量，一键复制诊断信息
- **自动重登录**：没有 refresh 接口，凭证存 Keychain，遇 401 静默重登并重放原请求

**降级**：服务端没开的方法（`UNKNOWN_METHOD`）显示「这个功能在当前服务端版本上没有开启」，不会把整页卡死。

## 技术要点

| 项 | 说明 |
|---|---|
| 传输层 | `Noise_NK_25519_ChaChaPoly_SHA256`（prologue `ocnext-v3`），26 字节帧头 + ChaCha20-Poly1305，纯 Swift 实现（`Noise.swift`） |
| 接口 | `POST /v3/rpc` 批量 RPC、`WS /v3/ws` 实时事件、`GET /v3/keys` 公钥、`bootstrap.json` 分发 |
| 入口 | 默认 `http://oc.mcl0.cn`，启动时读 `bootstrap.json` 拿真正的接口地址，两者混用会 404，代码里做了自动解析与 404 重试 |
| 实时 | WS 收 `pts` 增量事件（kind 1 新消息 / 2 未读清零 / 3 已读回执 / 4 @提醒 / 7 会话设置 / 8 系统事件）；另有 3 秒轮询 `sync.getDifference` 兜底，前台跑后台停 |
| 存储 | 会话消息按会话落盘（`Application Support/oc_messages`），凭证在 Keychain，其余偏好走 UserDefaults |
| 构建 | 无 SPM / Pods，全部源码进 `Sources/OldChat`，靠 `find` 一次喂给 `swiftc` |

## 目录结构

```
Sources/OldChat/
├── OldChatApp.swift      入口、Scene、生命周期
├── RootView.swift        悬浮胶囊底栏 + Tab 切换 + 全局 toast
├── Rpc.swift             批量 RPC、401 自动重登重放
├── Noise.swift           Noise_NK 握手与加解密
├── Live.swift            WebSocket + 增量事件分发
├── Store.swift           全局状态：会话、消息、typing、名字池、成员缓存
├── Models.swift          消息 / 引用 / 名片 / 富文本编解码
├── Models2.swift         会话、群、成员、好友等模型
├── Api*.swift            按域拆分的接口封装（会话/消息/好友/账号/媒体/红包/主题/发现/经济/同步）
├── ChatView.swift        聊天页：消息列表、引用追溯、@ 输入、输入栏
├── MentionPickerView.swift / CardPickerView.swift / GroupCardSheet.swift
├── ChatsView.swift       会话列表
├── ChatInfoView.swift    群资料 / 成员管理
├── SettingsView.swift    设置、缓存统计与清理
├── CacheCleaner.swift    缓存统计与清理实现
├── Design.swift          Material 3 组件、色板、动效、图片缓存
└── ...
```

## 构建

需要 macOS + Xcode（`xcrun --sdk iphoneos`），整个流程三步：

1. `xcrun --sdk iphoneos swiftc` 直编 `-target arm64-apple-ios14.0`
2. 手工组 app bundle（`actool` 编 `Assets.car`，保证主屏 / 切换器 / 设置里图标一致）
3. ad-hoc 签名后 `zip` 成未签名 ipa

产物是**未签名** ipa，装到真机需要自行重签（Sideloadly / AltStore / TrollStore）。现成的包见 [Releases](https://github.com/ningweb1145/oldchat-ios/releases)。

### 编译命令

```bash
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -sdk "$SDK" \
  -target arm64-apple-ios14.0 -swift-version 5 \
  -O -whole-module-optimization -parse-as-library \
  -module-name OldChat -o build/OldChat \
  $(find Sources/OldChat -name '*.swift' | sort)
```

然后把 `OldChat` 二进制、`Info.plist`、`Assets.car` 一起放进 `Payload/OldChat.app`，`zip` 成 ipa。

老系统版本见 [`ios12` 分支](https://github.com/ningweb1145/oldchat-ios/tree/ios12)：构建参数是
`-target arm64-apple-ios12.0`，并且会把 Swift 运行时 dylib 内嵌进 `Frameworks/`
（iOS 12.0 / 12.1 系统不自带 Swift ABI 库），启动图用 `LaunchScreen.storyboard`
（`UILaunchScreen` 是 iOS 14 才认的键）。

## 安装

1. 下载 [Releases](https://github.com/ningweb1145/oldchat-ios/releases) 里的 ipa
2. 用 Sideloadly / AltStore 重签安装（需要自己的 Apple ID，免费证书 7 天有效）
3. 首次启动填服务器地址、账号密码

iOS 12 的老设备请到 [`v2.3.6-ios12`](https://github.com/ningweb1145/oldchat-ios/releases/tag/v2.3.6-ios12) 下载 UIKit 版。

## 版本

| 版本 | 主要变化 |
|---|---|
| 2.3.8 | 视频改用官方 `type=9` 格式发送（带 `video` 对象与首帧缩略图），其他客户端不再显示成「文件」；收到别的客户端的视频也能正常渲染成视频气泡，不再是一段文字 |
| 2.3.7 | 发送视频统一转 mp4（mov 不再被当成文件发出去），转码失败会提示而不是硬发；引用图片/语音时引用框不再显示「原消息内容已不可用」 |
| 2.3.6 | 视频消息（720p 压缩、首帧气泡、全屏播放）；GIF 动图上传播放；附件菜单改为连体小卡片 |
| 2.3.5 | 主页背景图（本机存图，可调模糊/压暗）；聊天「更多 → 表情」面板：相册添加、广场收藏、贴纸发送 |
| 2.3.4 | 跟到服务端 1.1.x：群邀请与审批、成员禁言、举报提交与我的举报、账号注销、先锋榜、主题更新检查；启动屏与首屏同色，点开就是界面 |
| 2.3.3 | 多账号：账号簿存 Keychain、登录页一键切换、消息缓存按账号隔离；启动屏去掉文字与动画 |
| 2.3.2 | `ios12` 分支：UIKit 全功能重写，最低 iOS 12.0，内嵌 Swift 运行时 + LaunchScreen.storyboard |
| 2.3.1 | 群聊 @ 提醒（输入 @ 选人 / 长按头像），发送名片 |
| 2.2.9 | 设置页缓存统计与分项清理 |
| 2.2.8 | 引用可追溯原消息、输入状态显示昵称、一批交互动画、清理 U+FFFC 空框 |
| 2.2.6 | 群名片页 |
| 2.2.5 | 适配服务端 1.0.40 协议（JWT、kind 事件、名片消息、自动重登录） |
| 2.0.0 | Material 3 Expressive 全量重写 |

## 说明

- 本项目是第三方客户端，与服务端运营方无隶属关系，仅供学习 iOS 客户端开发与自定义加密协议实现。
- 请自行确认所在地区法律法规与目标服务的使用条款，使用风险自负。
- 仓库内不含任何证书、描述文件或账号凭证。

## License

[MIT](LICENSE)
