# 旧聊 iOS 原生版

按 `旧聊_1.0.23-dev.apk` 逆向后重写的 SwiftUI 客户端，协议与服务端完全一致。

- 包名 `oldchat.cn.mcl.ios`　显示名「旧聊」　最低 iOS 14.0
- 传输层：Noise_NK_25519_ChaChaPoly_SHA256（prologue `ocnext-v3`），26 字节帧头 + ChaCha20-Poly1305
- 接口：`POST /v3/rpc` 批量 RPC、`WS /v3/ws` 实时事件、`GET /v3/keys` 公钥、`bootstrap.json` 分发
- 地址：界面默认 `http://oc.mcl0.cn`（分发节点），客户端启动时读它的 bootstrap.json 拿到真正的接口地址；两者混用会 404，代码里已做自动解析与重试
- 功能：登录 / 注册（1.0.28 起强制邮箱验证码）、会话列表、聊天（文本/红包）、实时收发、通讯录、私聊直开、每日签到、资料与设置
- 诊断：设置 → 接口自检，五步分别跑分发节点、公钥、握手、带令牌接口、批量接口，失败会带服务端原话
- 构建：GitHub Actions 上 `xcrun swiftc` 直编 + 手工组 app bundle，产出未签名 ipa

协议细节见 `docs/API.md`（对应 Android 1.0.28：66 个 RPC，含红包与主题市场）。
