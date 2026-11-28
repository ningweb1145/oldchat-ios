# 旧聊 iOS 原生版

按 `旧聊_1.0.23-dev.apk` 逆向后重写的 SwiftUI 客户端，协议与服务端完全一致。

- 包名 `oldchat.cn.mcl.ios`　显示名「旧聊」　最低 iOS 14.0
- 传输层：Noise_NK_25519_ChaChaPoly_SHA256（prologue `ocnext-v3`），26 字节帧头 + ChaCha20-Poly1305
- 接口：`POST /v3/rpc` 批量 RPC、`WS /v3/ws` 实时事件、`GET /v3/keys` 公钥、`bootstrap.json` 分发
- 功能：登录 / 注册、会话列表、聊天（文本）、实时收发、通讯录、私聊直开、资料与设置
- 构建：GitHub Actions 上 `xcrun swiftc` 直编 + 手工组 app bundle，产出未签名 ipa

协议细节见仓库外的 `旧聊-Next-API.md`。
