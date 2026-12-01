# 旧聊 Next (OldChat Next) v1.1.8 协议与 API 文档

> **协议层从 1.0.28 到 1.1.8 没有变**：帧头、Noise NK 握手、`/v3/rpc` 批量调用、
> token 字段全部一致，线上实测握手 + `sys.getServerKeys` 正常。变的只有方法集合，
> 新增的小程序 / 开放平台 / 收银台 / 举报审核见文末 **§11**。
>
> 逆向对象：`旧聊_1.0.28-dev.apk`（665,794 B，sha256 `e459f15b…a29979a`）
> 包名 `oldchat.cn.mcl.debug`　显示名「旧聊」　versionName `1.0.28-dev` / code `10028`
> minSdk 9 / targetSdk 26　dex 754 KB、无 native 库、无第三方网络库
> 文档基于反编译代码 + 对线上服务器的实测（握手、`sys.getServerKeys`、`auth.login` 均跑通）
>
> 相比 1.0.23 的增量：**新增红包（`redpacket.*`）与 UI 主题市场（`theme.*`）两套接口**，
> 方法总数 52 → 68（1.0.23 里已存在但上一版文档漏收的 `titles.*`、`me.checkin`、
> `me.scratch.*`、`users.get`、`chat.members.diff` 也一并补齐）。
> **地址分两层**：`http://oc.mcl0.cn` 只是分发节点，跑接口的是它下发的 `base_url`，混用会 404。

---

## 1. 总体结构

旧聊 Next 没有 REST 风格的资源接口，只有**一条加密 RPC 通道**：

```
GET  /v3/keys           服务器静态公钥（X25519）
POST /v3/rpc            Noise NK 握手 + 批量 RPC（二进制帧）
WS   /v3/ws             实时事件（同样走 Noise 帧）
POST /v3/crash/report   崩溃上报（明文 JSON）
GET  /bootstrap.json    分发配置：主服务器地址、公告、更新、公钥（走独立分发节点）
```

媒体不加密，走普通 HTTP（路径由服务端下发，客户端只认前缀）：

```
/v1/uploads/…            上传后的大文件
/v2/files/…、/v2/resources/…   文件与资源
/v3/media/download       带 token 的媒体下载
/v3/media/proxy          跨域取图的代理
```

> ⚠️ **两个地址不是一回事**：`http://oc.mcl0.cn` 是分发节点，只提供 `/bootstrap.json`、
> `/theme-spec`、`/update/…`，**没有 `/v3/*`**，直接打会得到 Go 的纯文本
> `404 page not found`。真正跑 RPC 的是 bootstrap 里的 `base_url`
> （当前是 `http://39.106.204.155`）。官方 APK 登录页默认填的是分发节点，
> 客户端启动时先读 bootstrap 再切到 `base_url`。

* 所有业务调用都是 `{"calls":[{"id":1,"m":"模块.方法","p":{…}}]}`，一次 HTTP 可以带多条（客户端初始同步一次带 6 条）。
* 传输层是自实现的 **Noise_NK_25519_ChaChaPoly_SHA256**（prologue `ocnext-v3`），应用层不额外加密，但整条 JSON 都在 ChaCha20-Poly1305 里。
* 鉴权只有一枚令牌，放在 RPC 请求体的 `token` 字段，不走 Header。响应里字段名可能是 **`token`**，也可能是 **`access_token`**，两个都要认。刷新用 `refresh_token`（没有独立刷新接口，失效即重登，见 §7）。

### 1.1 分发与寻址

`http://oc.mcl0.cn/bootstrap.json`（备用 `http://oc.mcl0.dpdns.org`）：

```json
{
  "schema_version": 1,
  "updated_at": 1795874448645,
  "base_url": "http://39.106.204.155",
  "backup_urls": [],
  "server_keys": [{ "key_id": 1, "public_hex": "e31a2df4…770a241", "active": true }],
  "announcement": { "id": "welcome-v3", "title": "…", "body": "…", "force": false, "url": "" },
  "update":     { "version_code": 10028, "version_name": "1.0.28",
                  "apk_url": "http://oc.mcl0.cn/update/ocnext-1.0.28-dev.apk",
                  "apk_object_key": "apk/ocnext-1.0.28-dev.apk",
                  "apk_size": 665794, "sha256": "e459f15b…", "changelog": "…", "force": false },
  "dev_update": { "version_code": 10030, "version_name": "1.0.30-dev",
                  "apk_url": "https://oldchat.cn-nb2.rains3.com/apk/ocnext-1.0.30-dev.apk", "…": "…" }
}
```

* `base_url` 是**当前生效的服务端**；本地若设了「手动服务器」则忽略下发的值。
* `server_keys` 与 `/v3/keys` 结构一致，客户端两者都会用（启动时先用 bootstrap 里的，失败再拉 `/v3/keys`）。
* `dev_update` 只对开了「开发版更新」的客户端生效，且 version_code 需 ≥ `update`。

服务器实测：

```
GET http://39.106.204.155/v3/keys
{"keys":[{"key_id":1,"public_hex":"e31a2df4e006db86b706753eb2713f971f504914e50a8b89733352700770a241","active":true,"created_at":1795782626232}]}
```

---

## 2. 二进制帧

所有加密报文都是 `26 字节头 + 载荷`，头部本身作为 AEAD 的 AAD（不加密但被认证）。

| 偏移 | 长度 | 含义 |
|---|---|---|
| 0 | 1 | 版本，固定 `0x01` |
| 1 | 1 | `(type << 6) | key_id`（key_id 低 6 位） |
| 2 | 16 | `session_id`；握手第一帧全 0 |
| 18 | 8 | `counter`，大端 u64 |
| 26 | n | `ciphertext || tag(16)` |

`type`：

| 值 | 名称 | 说明 |
|---|---|---|
| 0 | DATA | 普通加密数据（RPC 请求体 / WS 消息） |
| 1 | HANDSHAKE_MSG1 | 客户端握手，载荷 = 32B 临时公钥 + 密文 |
| 2 | HANDSHAKE_MSG2 | 服务器握手响应（仅服务端发） |
| 3 | TICKET_RESUME | 断线恢复：`u16 ticket 长度 + ticket + 密文` |

`nonce` 是 12 字节：前 4 字节 0，后 8 字节为 counter 的**小端** u64。

```
nonce = 00000000 || counter.to_le_bytes(8)
```

服务端数据帧的 counter 是独立序列，解密时必须用响应头里的 counter，不能复用自己发出的值。

---

## 3. Noise NK 握手

### 3.1 初始化哈希

```text
h  = "Noise_NK_25519_ChaChaPoly_SHA256"（长度 ≤32 时右侧补 0 到 32 字节；>32 时取 SHA-256）
ck = h
h  = SHA256(h || "ocnext-v3")
h  = SHA256(h || server_static_pub)     // 32B，来自 /v3/keys 的 public_hex
```

### 3.2 第一条消息（客户端 → 服务端）

```text
e       = X25519 临时密钥对（每次握手新生成）
h       = SHA256(h || ePub)
ck, k   = HKDF(ck, DH(ePriv, server_static_pub))
ct      = ChaCha20Poly1305(k, nonce=0, AAD=h, plaintext='{"client":"ocnext-android"}')
h       = SHA256(h || ct)
frame   = header(type=1, key_id, sid=0, counter=0) || ePub(32) || ct
POST /v3/rpc, Content-Type: application/octet-stream
```

`HKDF(ck, ikm)` 的具体实现（非标准 HKDF-Expand 全量，只取两块）：

```text
prk  = HMAC-SHA256(key=ck, msg=ikm)
okm1 = HMAC-SHA256(key=prk, msg=0x01)
okm2 = HMAC-SHA256(key=prk, msg=okm1 || 0x02)
return (okm1, okm2)      // okm1 → 新 ck，okm2 → 会话密钥
```

### 3.3 第二条消息（服务端 → 客户端）

```text
frame[0]=1, frame[1]>>6 == 2
sid      = frame[2:18]
server_e = frame[26:58]
ct2      = frame[58:]
h        = SHA256(h || server_e)
ck, k    = HKDF(ck, DH(ePriv, server_e))
pt       = ChaCha20Poly1305.open(k, nonce=0, AAD=h, ct2)
h        = SHA256(h || ct2)
c2s, s2c = HKDF(ck, "")        // ikm 为空
```

`pt` 实测：

```json
{"session_id":"e4dfc828c2add09b9fa85a1134d33d7b",
 "ticket":"O7kjp/PrMYZS3/E+nAAQUk1sL2LgmX8HeF4hEp6lCv1i8…",
 "expires_at":1796473841321,
 "rekey_at":1795955441321}
```

* `ticket` 是 base64（会话恢复票据，服务端签发，客户端只存不解析）。
* `expires_at` 之后要重新握手；`rekey_at` 早于过期时间，客户端到点主动重连。
* `session_id` 与响应头里的 16 字节一致。

### 3.4 会话恢复（type=3）

发送失败若拿到 `SESSION_REQUIRED`，客户端把 `sNeedTicketResume` 置位并重发一次：

```text
frame = header(type=3, key_id, sid, counter) || u16_be(ticket.length) || ticket || ct
```

若拿到 `REPLAY_DETECTED`（counter 被判定重放），直接清空会话重新握手。客户端对这两种错误各重试一次，仍失败才报错。

---

## 4. HTTP RPC

```
POST {base_url}/v3/rpc
Content-Type: application/octet-stream
Body: 加密帧
```

请求明文：

```json
{
  "token": "<access_token>",           // 仅登录态需要，匿名接口可省
  "calls": [
    {"id": 1, "m": "users.me", "p": {}},
    {"id": 3, "m": "dialogs.get", "p": {"since_ms": 0, "limit": 200}}
  ]
}
```

响应明文：

```json
{"results":[
  {"id":1, "ok":true,  "r":{...}},
  {"id":3, "ok":false, "err":"NOT_MEMBER", "msg":"你不在该群"}
]}
```

* `id` 由客户端自定，只用于对账，不要求连续。
* `ok=false` 时还有 `err`（机器码）与 `msg`（给用户看的文案）。
* 单条失败不影响同批其他调用。

### 4.1 HTTP 层错误

| 状态 | 含义 | 客户端处理 |
|---|---|---|
| 200 | 正常（响应体仍需解密） | 解 `results` |
| 401 / 403 | 令牌失效 / 无权限 | 读错误文本，`UNAUTHORIZED` 会触发登录失效 |
| 429 | 限流 | 响应体是纯文本 `FLOOD_WAIT_<秒>`，没有则按 3 秒 |
| 其他 | `HTTP_<code>` | 整批调用都标记失败 |

RPC 错误码里值得处理的：`UNAUTHORIZED`、`PERMISSION_DENIED`、`NOT_MEMBER`、`SESSION_REQUIRED`、`REPLAY_DETECTED`、`INVALID_CREDENTIALS`。

### 4.2 字段类型不固定（踩过）

服务端是 Go 写的，部分结构是手工拼 `map`，同一字段在不同接口里类型不一致：

| 字段 | 可能形态 | 后果 |
|---|---|---|
| `uid` / `user_id` | number 或 `"10001"` | 只按数字解析会得到 0，`isLoggedIn` 判定失败 |
| `seq` | number 或字符串 | 消息全被判为 `seq=0` 直接丢弃 |
| `created_at` / `activity_ms` | 秒或毫秒 | 时间戳差 1000 倍 |
| `ok` | `true` 或 `1` | 只认 Bool 时整批结果被当成失败 |
| `deleted` / `pinned` | bool 或 0/1 | 同上 |

所以解析层必须写成「先试 number，再试字符串，最后兜底」，不能假定 `NSNumber`。

### 4.3 常见错误码

| code | 含义 |
|---|---|
| `INVALID_CREDENTIALS` | 用户名或密码错 |
| `USER_NOT_FOUND` / `INVALID_USERNAME` | 账号不存在 / 用户名不合规 |
| `USERNAME_TAKEN` / `EMAIL_EXISTS` | 用户名或邮箱已被占用 |
| `EMAIL_REQUIRED` / `INVALID_EMAIL` / `EMAIL_NOT_FOUND` | 缺邮箱或邮箱无效 |
| `EMAIL_DOMAIN_NOT_ALLOWED` | 邮箱域名不在白名单 |
| `INVALID_EMAIL_CODE` / `INVALID_CODE` | 验证码错或过期 |
| `CODE_TOO_FREQUENT` / `FLOOD_WAIT` | 发码 / 调接口太频繁 |
| `EMAIL_SEND_FAILED` / `EMAIL_NOT_CONFIGURED` | 服务端发信失败 |
| `NOT_MEMBER` / `NOT_FRIEND` / `CHAT_NOT_FOUND` | 不在群里 / 不是好友 / 会话不存在 |
| `CANNOT_CHAT_SELF` / `OWNER_CANNOT_LEAVE` | 不能和自己聊 / 群主不能直接退群 |
| `MEDIA_NOT_UPLOADED` / `CHAT_OR_MEDIA_NOT_FOUND` | 文件没传完 / 资源不存在 |
| `RED_PACKET_CANNOT_RECALL` | 红包消息不能撤回 |
| `SESSION_REQUIRED` / `REPLAY_DETECTED` | 加密会话过期 / 计数器重放，重握手即可 |

---

## 5. WebSocket 实时通道

* 地址：把 `http(s)://host` 换成 `ws(s)://host` 再加 `/v3/ws`。
* 自实现 RFC6455（帧 ≤4 MB），**二进制帧**承载 Noise 帧；服务端不支持文本帧。
* 连上后先发加密的 hello：

```json
{"type":"hello","token":"<access_token>","pts":12345,"foreground":true}
```

* 之后每 45 秒发 `{"type":"ping"}`；服务端回 `{"type":"pong"}`（客户端不强制校验）。
* 断线重连：`1s << min(attempt,5)`，上限 30 s，带 ±20% 抖动。

### 5.1 服务端事件

| type | 字段 | 说明 |
|---|---|---|
| `hello_ok` | — | 鉴权通过；客户端标记已连接并立刻做一次增量同步 |
| `error` | `err` | `UNAUTHORIZED` 时强制登出 |
| `msg` | `chat_id`, `message`, `sender` | 新消息（群聊也会推） |
| `msg_delete` | `chat_id`, `seq`, `is_latest`, `last_preview` | 撤回/删除 |
| `typing` | `chat_id`, `user_id` | 正在输入 |
| `presence` | `user_id`, `online`, `status` | 在线状态 |
| `upd` | `pts`, `events[]` | 增量事件；`events[i] = {kind, chat_id, payload}`，`kind` 见下 |

`upd.events[].kind`：

| kind | payload | 说明 |
|---|---|---|
| 1 | `{message:{…}}` | 新消息（与 `msg` 等价，用于补漏） |
| 4 | `{seq, preview}` | 有人 @ 你 |
| 8 | `{event:"friend_request", request_id}` | 新的好友申请 |

---

## 6. RPC 方法清单（68 个）

> `p` 为参数对象；「需登录」列表示必须带 `token`。
> 方法名不是猜的：把 dex 里所有 `a.b` 形态的常量按模块前缀筛出来，逐条对线上服务端打了一遍。68 个命中路由（返回 `UNAUTHORIZED` / `INVALID_*` 而不是 `UNKNOWN_METHOD`），另加一个 `no.suchMethod` 做对照确认返回 `UNKNOWN_METHOD`。
> 反例：`contacts.add`、`contacts.refresh`、`me.profile`、`me.downloads` 这些看着像接口，其实是主题包里的**图标槽位名**，服务端一律回 `UNKNOWN_METHOD`，不要当接口用。
> 标注「客户端解析」的返回结构来自反编译里的读取代码，服务端多返回的字段会被忽略。

### 6.1 认证

| 方法 | 需登录 | 参数 |
|---|---|---|
| `auth.login` | 否 | `username`, `password`, `model`, `os_version`, `client_version` |
| `auth.register` | 否 | `username`, `password`, `nickname`, `email`, `email_code`, `model`, `os_version`, `client_version` |
| `auth.sendEmailCode` | 否 | `email`, `purpose`（`register` / `recover` / `bind`） |
| `auth.recoverAccount` | 否 | `email`, `email_code` |
| `auth.resetPassword` | 否 | `email`, `email_code`, `new_password` |
| `auth.changePassword` | 是 | `mode`（`old_password` / `email_code`）, `old_password`?, `email_code`?, `new_password` |
| `auth.logout` | 是 | `{}`（用旧 token 调用） |

`auth.login` 实测（错误密码）：

```json
{"results":[{"id":1,"ok":false,"err":"INVALID_CREDENTIALS"}]}
```

登录成功返回（客户端 `saveLogin` 读取）：

```json
{
  "access_token": "…", "refresh_token": "…",
  "uid": 10001, "user_id": 10001, "ncuid": "…",
  "username": "alice", "display_name": "爱丽丝", "email": "a@b.c",
  "user_title": "", "avatar_url": "…", "cover_url": "…", "signature": "…",
  "coin_balance": 0, "reputation_score": 0, "pts": 128,
  "token_exp_sec": 604800
}
```

`auth.recoverAccount` 返回 `username` / `uid_code` / `nickname`（用于找回后提示）。

> **1.0.28 起注册强制邮箱验证**，实测两种拒绝：
>
> ```
> 不带 email                → {"err":"EMAIL_REQUIRED","msg":"请填写有效的注册邮箱"}
> email 用 example.com      → {"err":"EMAIL_DOMAIN_NOT_ALLOWED","msg":"仅支持 QQ、163、126、Outlook、Hotmail、Gmail 邮箱"}
> ```
>
> 顺序是：先 `auth.sendEmailCode {email, purpose:"register"}`，拿到 6 位码后再把 `email` + `email_code`
> 一起交给 `auth.register`。`purpose` 取值 `register` / `reset_password` / `recover_account`。

**令牌字段名不固定**：官方 `saveLogin` 先读 `token`，读不到才读 `access_token`，两个都要认。
用户资料既可能在顶层、也可能包在 `user` 里；`coins` 与 `coin_balance` 同理。

### 6.2 用户

| 方法 | 需登录 | 参数 | 返回（客户端解析） |
|---|---|---|---|
| `users.me` | 是 | `{}` | 同登录的用户对象 |
| `users.get` | 是 | `ids:[uid]`（≤100） | `{users:[…]}`，批量取资料 |
| `users.profile` | 是 | `user_id` 或 `q`（用户名/旧号） | `{user:{…}}` |
| `users.find` | 是 | `q` | `{users:[…]}`，客户端取 `user` |
| `users.updateProfile` | 是 | `nickname`, `avatar_url`, `bio` | 更新后的用户 |
| `users.bindEmail` | 是 | `email`, `email_code` | `{email}` |

### 6.3 好友

| 方法 | 需登录 | 参数 |
|---|---|---|
| `friends.list` | 是 | `{}` → `{friends:[…]}` |
| `friends.request` | 是 | `to_user_id`, `message`? |
| `friends.requests` | 是 | `{}` → `{requests:[…]}` |
| `friends.respond` | 是 | `request_id`, `accept`(bool) |
| `friends.delete` | 是 | `friend_user_id` |
| `friends.remark` | 是 | `friend_user_id`, `remark` |

好友对象（客户端 `FriendItem`）：`uid`、`uid_code`、`username`、`nickname`、`avatar_url`、`remark`、`online`、`signature`。

### 6.4 会话与群

| 方法 | 需登录 | 参数 |
|---|---|---|
| `dialogs.get` | 是 | `since_ms`, `limit`（默认 200） |
| `chats.openDirect` | 是 | `peer_user_id` → `{chat:{…}}` |
| `chats.getInfo` | 是 | `chat_id` |
| `chats.createGroup` | 是 | `title`, `member_ids:[uid]` |
| `chats.join` | 是 | `chat_id` |
| `chats.leave` | 是 | `chat_id` |
| `chats.kick` | 是 | `chat_id`, `user_id` |
| `chats.invite` | 是 | `chat_id`, `user_ids:[uid]` |
| `chats.dissolve` | 是 | `chat_id` |
| `chats.transferOwner` | 是 | `chat_id`, `new_owner_id` |
| `chats.updateGroup` | 是 | `chat_id`, `title`, `avatar_media_id`, `avatar_url`, `announcement`, `announcement_mode`, `global_mute` |
| `chats.updateMember` | 是 | `chat_id`, `user_id`, `role`, `group_nick` |

会话项（客户端 `ConversationItem` / `dialogs.get` 的 items）：

```json
{"chat_id":10086,"type":1,"title":"产品群","avatar_url":"…",
 "last_preview":"今晚八点","activity_ms":1795867517824,
 "unread":3,"mentions":1,"pinned":false,"top_seq":998,
 "peer_user_id":10001,"member_count":12,"role":2,
 "announcement":"…","announcement_mode":1,"global_mute":false,"is_official":false}
```

`type`：1 私聊 / 2 群聊。`role`：0 成员 / 1 管理员 / 2 群主。

### 6.5 消息

| 方法 | 需登录 | 参数 |
|---|---|---|
| `messages.send` | 是 | `chat_id`, `random_id`, `type`, `body`, `media_id`?, `mentions:[uid]`?, `forward_media_ids:[id]`?, `extra:{duration_ms}`? |
| `messages.getHistory` | 是 | `chat_id`, `anchor_seq`?, `dir`(`before`/`after`), `limit`(默认 30) |
| `messages.read` | 是 | `chat_id`, `max_seq` |
| `messages.delete` | 是 | `chat_id`, `seq` |
| `messages.search` | 是 | `chat_id`, `keyword`, `before_seq`, `limit` |
| `messages.listFiles` | 是 | `chat_id`, `before_seq`, `limit` |

`type` 取值（客户端映射）：

| 值 | 类型 |
|---|---|
| 1 | text |
| 2 | image |
| 3 | voice |
| 4 | resource（文件 / 任意资源） |
| 5 | red_packet |
| 6 | system |

消息对象（`messages.getHistory` 的 items、WS 的 `message`）：

```json
{"chat_id":10086,"seq":998,"sender_id":10001,"type":1,
 "body":"你好","media_id":0,"deleted":false,
 "ext":{"burn_after":0,"file_expires_at":0,"extra":{"duration_ms":3200}},
 "sender":{"uid_code":"…","nickname":"爱丽丝","title":"","avatar_url":"…"}}
```

`seq` 全局单调递增，客户端用 `chat_id:seq` 作为本地主键。语音消息的 `body` 是一段 JSON，`voice_text` 是转写结果。

### 6.6 媒体

| 方法 | 需登录 | 参数 | 返回 |
|---|---|---|---|
| `media.check` | 是 | `md5`, `sha256`, `size` | 已存在则直接给 `media_id` |
| `media.uploadInit` | 是 | `md5`, `sha256`, `size`, `mime`, `filename`, `accept_put` | `{upload_id, …}` |
| `media.uploadChunk` | 是 | `upload_id`, `offset`, `data_b64` | 已收字节数 |
| `media.uploadComplete` | 是 | `upload_id`（或 `media_id`） | `{media_id}` |
| `media.getUrls` | 是 | `chat_id`, `items:[{media_id, kind}]` | `{urls:[{url, fallback_url, expires_at}]}` |

客户端内部用 `ocmedia://{chat_id}/{media_id}/{kind}` 引用媒体，`kind` ∈ `orig` / `thumb` / `voice`。真正取图前调 `media.getUrls` 换签名地址，缓存 9 分钟（`expires_at - 60s`），失败时依次尝试 `url`、`fallback_url`。

### 6.7 朋友圈 / 表情 / 同步

| 方法 | 需登录 | 参数 |
|---|---|---|
| `moments.feed` | 是 | `before_id`, `limit`(20) |
| `moments.user` | 是 | `user_id`, `before_id`, `limit` |
| `moments.create` | 是 | `body`, `media_ids:[id]`? |
| `moments.like` | 是 | `moment_id` |
| `moments.comment` | 是 | `moment_id`, `body` |
| `moments.delete` | 是 | `moment_id` |
| `emoji.plaza` | 是 | `q`（空串为全部） |
| `emoji.publish` | 是 | `media_id` |
| `sync.getState` | 是 | `{}` → `{pts, …}` |
| `sync.getDifference` | 是 | `pts`, `limit`(200) → 增量事件；`too_long=true` 时带 `server_pts` 要求全量重拉 |
| `sys.getServerKeys` | 否 | `{}` → `{keys:[…]}` |

### 6.8 首屏同步（一次批量）

客户端首次登录/冷启动固定发这一批：

```json
{"token":"…","calls":[
 {"id":1,"m":"users.me","p":{}},
 {"id":2,"m":"sync.getState","p":{}},
 {"id":3,"m":"dialogs.get","p":{"since_ms":0,"limit":200}},
 {"id":4,"m":"friends.list","p":{}},
 {"id":5,"m":"sys.getServerKeys","p":{}},
 {"id":6,"m":"sync.getDifference","p":{"pts":0,"limit":200}}
]}
```

`pts` 是全局事件游标：每次 `upd` 或 `sync.getDifference` 后更新，下次带上增量拉取。

### 6.9 红包（1.0.28 新增）

| 方法 | 需登录 | 参数 | 返回 |
|---|---|---|---|
| `redpacket.send` | 是 | `chat_id`, `title`, `total_amount`, `total_count` | 一条 `type=5` 消息对象 + `coin_balance` |
| `redpacket.detail` | 是 | `packet_id` | 详情（见下） |
| `redpacket.claim` | 是 | `packet_id` | `{amount, balance}` |

金额单位是**旧币**，整数，没有小数。私聊固定 `total_count = 1`；群聊 `total_count ≥ 1`，且 `total_amount ≥ total_count`（每人至少 1）。

`redpacket.send` 成功返回的正文就是一条消息，客户端直接塞进会话：

```json
{"message":{"chat_id":10086,"seq":1001,"sender_id":10001,"type":5,
            "body":"{\"text\":\"恭喜发财，大吉大利\",\"packet_id\":\"rp_9f2c…\"}",
            "created_at":1795874000123},
 "coin_balance": 880}
```

也就是说 **红包没有独立的通知**，它就是一条普通消息，`body` 是 JSON，只有 `text`（标题）和 `packet_id` 两个字段。列表页显示 `[红包]`，点开才拉详情。

`redpacket.detail` 返回：

```json
{"title":"恭喜发财，大吉大利","creator_uid":"10001","creator_name":"爱丽丝",
 "total_amount":100,"total_count":5,"remaining_amount":60,"remaining_count":3,
 "status":"active","my_claim_amount":0,"can_claim":true,
 "claims":[{"uid":"10002","display_name":"小明","avatar_url":"…","amount":20,"created_at":1795874100}]}
```

`status`：`active` / `done`。`done` 或 `remaining_count == 0` 视为领完。`can_claim` 由服务端算好，不要自己推。

`redpacket.claim` 返回 `{"amount":25,"balance":905}` —— `amount` 是这次领到的，`balance` 是领完后的余额。重复领取返回业务错误，不是 `ok=false` 的空结果。

### 6.10 UI 主题市场（1.0.28 新增）

| 方法 | 需登录 | 参数 | 返回 |
|---|---|---|---|
| `theme.market` | 是 | `q`?, `sort`(`new`/`hot`/`mine`), `mine`(0/1), `limit`(50) | `{my_uid, items:[…]}` |
| `theme.download` | 是 | `theme_id` | `{item:{zip_ref, …}}`，`zip_ref` 是可直接 GET 的包地址 |
| `theme.publish` | 是 | `zip_media_id`, `name`, `description` | 发布结果 |
| `theme.delete` | 是 | `theme_id` | 仅能删自己上传的 |

市场条目：

```json
{"id":12,"name":"复古拟物 · 暗色","description":"…","style":"retro",
 "owner_name":"爱丽丝","uploader_id":10001,"zip_ref":"http://…/theme_12.zip",
 "zip_size":184320,"asset_count":7,"download_count":233,"preview":{…}}
```

`style` ∈ `retro` / `flat` / `dark` / `custom`。

发布流程（客户端 `ChatStore` 里那套）：

```text
ThemeAssetManager.exportThemeZip()  →  cacheDir/theme_market_upload.zip（≤4 MB）
media.check / uploadInit / uploadChunk / uploadComplete  →  media_id
theme.publish {zip_media_id, name, description}
```

主题包本身是 ZIP，规范在线文档：`http://oc.mcl0.cn/theme-spec`。硬限制：条目 ≤64 个、单文件 ≤2 MB、整包 ≤8 MB；资源引用必须以 `assets/` 开头且不含 `..`。

> `theme.json` 的字段很多（colors 30+ 键、layout、topbar、bottom_nav、dialog、pages、icons 18 个槽位），
> 这里不重复抄，直接看那份在线规范，改动频率比接口高。

### 6.11 金币 / 签到 / 称号 / 刮刮乐

| 方法 | 需登录 | 参数 | 返回 |
|---|---|---|---|
| `me.checkin` | 是 | `{}` | `{already_checked, coin_reward, reputation_reward, coin_balance, reputation_score}` |
| `me.scratch.status` | 是 | `{}` | 今日剩余次数等 |
| `me.scratch.play` | 是 | `{}` | `{total_reward, coin_balance}` |
| `titles.catalog` | 是 | `{}` | 可解锁称号列表 |
| `titles.unlock` | 是 | `title_id` | 解锁结果 |
| `titles.equip` | 是 | `title_id` | 佩戴结果，回写 `user_title` |
| `titles.createCustom` | 是 | `text`, `color` | 自定义称号 |

`me.checkin` 每天一次，重复调用不报错，只回 `already_checked = true`。

### 6.12 群成员增量

| 方法 | 需登录 | 参数 | 返回 |
|---|---|---|---|
| `chat.members.diff` | 是 | `chat_id`, `since_version` | 成员变更增量（新增/退出/改角色） |

---

## 7. 鉴权与令牌

* 令牌放在 RPC 请求体的 `token` 字段；WS 的 `hello` 也用它。响应里可能叫 `token`，也可能叫 `access_token`。
* 客户端把 token 与过期时间存 SharedPreferences（`oldchat_auth`），`token_exp_sec` 用于判断是否需要刷新。
* 收到 `UNAUTHORIZED`（HTTP 401 或 `results[].err`）时客户端会：停 WS、停保活服务、清内存状态、删本地账号、清 Noise 会话、清本地缓存。
* 反编译里没有找到独立的 refresh 接口，`refresh_token` 只被保存；实际失效后走重新登录。

---

## 8. 崩溃上报

```
POST /v3/crash/report
Content-Type: application/json; charset=UTF-8
```

明文 JSON（不加密），字段来自 `CrashReporter.Report`：

```json
{"occurred_at":1795867517824,"app_version":"1.0.28-dev","version_code":10028,
 "android_sdk":26,"android_release":"8.0.0","device_brand":"Xiaomi","device_model":"MI 6",
 "thread":"main","server_host":"http://39.106.204.155","uid":"10001","username":"alice",
 "stacktrace":"java.lang.RuntimeException: …"}
```

`stacktrace` 会被截断到 48 KB。服务端 4xx 视为拒绝，客户端会保留文件下次再报。

---

## 9. 复现：一次完整握手 + RPC（Python）

```python
import hashlib, hmac, json, struct, urllib.request
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

BASE = "http://39.106.204.155"   # 由 oc.mcl0.cn/bootstrap.json 的 base_url 下发，别写分发节点
PROLOGUE = b"ocnext-v3"
PROTOCOL = b"Noise_NK_25519_ChaChaPoly_SHA256"

def hkdf2(salt, ikm):
    prk = hmac.new(salt, ikm, hashlib.sha256).digest()
    o1 = hmac.new(prk, b"\x01", hashlib.sha256).digest()
    o2 = hmac.new(prk, o1 + b"\x02", hashlib.sha256).digest()
    return o1, o2

def mix(h, d): return hashlib.sha256(h + d).digest()
def nonce(c): return b"\0\0\0\0" + struct.pack("<Q", c)
def header(t, kid, sid, c):
    return b"\x01" + bytes([(t << 6) | kid]) + sid.ljust(16, b"\0")[:16] + struct.pack(">Q", c)

keys = json.load(urllib.request.urlopen(BASE + "/v3/keys"))["keys"][0]
kid, spub = keys["key_id"], bytes.fromhex(keys["public_hex"])

h = PROTOCOL.ljust(32, b"\0"); ck = h
h = mix(h, PROLOGUE); h = mix(h, spub)
e = X25519PrivateKey.generate(); epub = e.public_key().public_bytes_raw()
h = mix(h, epub)
ck, key = hkdf2(ck, e.exchange(X25519PublicKey.from_public_bytes(spub)))
ct = ChaCha20Poly1305(key).encrypt(nonce(0), b'{"client":"ocnext-android"}', h)
h = mix(h, ct)
req = urllib.request.Request(BASE + "/v3/rpc", data=header(1, kid, b"", 0) + epub + ct,
                             headers={"Content-Type": "application/octet-stream"})
resp = urllib.request.urlopen(req).read()

sid, body = resp[2:18], resp[26:]
h = mix(h, body[:32])
ck, key = hkdf2(ck, e.exchange(X25519PublicKey.from_public_bytes(body[:32])))
print(ChaCha20Poly1305(key).decrypt(nonce(0), body[32:], h))      # ticket / expires_at
h = mix(h, body[32:])
c2s, s2c = hkdf2(ck, b"")

c = 1
hd = header(0, kid, sid, c)
payload = json.dumps({"calls": [{"id": 1, "m": "sys.getServerKeys", "p": {}}]}, separators=(",", ":")).encode()
out = urllib.request.urlopen(urllib.request.Request(
    BASE + "/v3/rpc", data=hd + ChaCha20Poly1305(c2s).encrypt(nonce(c), payload, hd),
    headers={"Content-Type": "application/octet-stream"})).read()
rc = struct.unpack(">Q", out[18:26])[0]
print(ChaCha20Poly1305(s2c).decrypt(nonce(rc), out[26:], out[:26]))
```

实测输出：`{"results":[{"id":1,"ok":true,"r":{"keys":[…]}}]}`。

---

## 10. 与官方客户端的差异点 / 坑

1. **UA 不校验**：HTTP 与 WS 都不看 `User-Agent`，iOS 端直接用系统默认即可。
2. **明文 HTTP**：`base_url` 是 `http://`，iOS 需要 `NSAllowsArbitraryLoads`。
3. **counter 必须单调递增**：服务端会检测重放（`REPLAY_DETECTED`）。新会话从 `((now_ms × 1000) & 0xFFFFFFFFFFFF) << 16` 起跳，不要从 0 开始。
4. **一个会话绑定一个 host**：换 base_url 必须清空 Noise 会话，否则 `session id mismatch`。
5. **批量上限**：客户端自己按 1 条（普通调用）和 6 条（首屏）发，未见服务端限制；`media.uploadChunk` 是每块一次 RPC，base64 膨胀 4/3。
6. **限流**：429 的响应体是纯文本 `FLOOD_WAIT_n`，不是 JSON；解密流程里读不到它，只能在 HTTP 层判断。
7. **WS 帧上限 4 MB**，文本帧会被丢弃，必须发二进制。
8. **`auth.login` 的 `client_version`** 官方客户端硬编码为 `"1.0.0-ocnext"`，与 APK 版本号无关（1.0.28 仍然没改）。
9. **分发节点 ≠ 接口节点**：`http://oc.mcl0.cn` 只回 `/bootstrap.json`、`/theme-spec`、`/update/*`，`/v3/keys`、`/v3/rpc`、`/v3/ws` 全是 `404 page not found`。把登录页里那个默认地址直接当接口用，就会看到这条 404。正确姿势：先 GET 它的 `bootstrap.json`，用 `base_url` 建会话；换过主机必须重建 Noise 会话。
10. **红包金额是整数旧币**：没有小数、没有分。`total_amount` 与 `total_count` 都要自己校验，服务端对 `total_amount < total_count` 只回业务错误。
11. **主题包有硬上限**：单文件 2 MB、整包 8 MB、条目 64 个，超了客户端本地就拒绝，不会发请求。
12. **别把「解析失败」写成「格式异常」就完事**：客户端最常见的报错其实是把自己的解析 bug 包装成了服务端的锅。排查顺序是
    ① 打印解密后的明文（帧头 26 字节 + ChaCha 解出来的 JSON）② 看 `results[0].err` ③ 再看具体字段。
    1.0.28 的 `EMAIL_REQUIRED`、`token` 字段名差异，都是这样定位的。
13. **注册现在必须走邮箱**：`auth.register` 不带 `email` 一定失败，且只认 QQ / 163 / 126 / Outlook / Hotmail / Gmail 五个域名。

---

*文档由 APK 反编译（androguard/DAD）+ 线上接口实测整理；协议帧与握手已用 Python 复现验证。*


---

## 11. 1.1.x 新增接口（相对 1.0.28）

> 依据：`ocnext-1.1.8-dev.apk`（1,391,684 B，version_code 10108）反编译的调用点与参数键，
> 线上 `bootstrap.json` 当前 `update=1.1.1 (10101)`、`dev_update=1.1.8-dev (10108)`。
> 参数键取自 `const-string` 顺序，和 1.0.28 已知方法的实测参数一一对得上，可信度高；
> 返回字段按客户端解析代码归纳，没把握的标了「未定」。

### 11.1 群：禁言与入群邀请

| 方法 | 参数 | 返回 |
|---|---|---|
| `chats.banMember` | `chat_id`, `user_id`, `minutes`（0 = 解除禁言） | 空 |
| `chats.invites.list` | `{}` | `{invites:[{id, group_name, group_avatar, member_count, inviter_name, inviter_avatar, status, created_at}]}` |
| `chats.invites.respond` | `invite_id`, `accept`(bool) | `{chat_id}`（接受时给出要进入的会话） |

`chats.updateGroup` 新增 `join_approval`（入群需审批）。

### 11.2 举报与审核

| 方法 | 参数 | 说明 |
|---|---|---|
| `report.submit` | `target_type`, `target_id`, `chat_id`?, `category`, `reason`, `screenshots`? | 提交举报 |
| `report.mine` | `limit` | 我提交的举报，列表在 `items` 或 `reports` |
| `report.detail` | `report_id`? | 单条详情 |
| `report.penalties` | `limit` | 我受到的处罚 |
| `report.queue` | `scope`, `limit`, `offset`, `target_type`? | 审核队列 |
| `report.decide` | `report_id`, `result`, `note`?, `mute`?, `mute_hours`?, `ban`?, `ban_hours`? | 处理举报 |
| `report.claim` / `report.release` | `report_id` | 认领 / 释放审核单 |
| `report.stats` / `report.logs` | `{}` / `limit`? | 审核统计 / 日志 |
| `report.audit.queue` | `scope`, `limit`, `offset` | 审核员队列 |
| `report.audit.detail` | `report_id` | 审核详情 |
| `report.audit.decide` | `report_id`, `action`, `note`?, `mute`?, `mute_hours`?, `ban`?, `ban_hours`? | 审核结论 |

`category` 的取值来自客户端：骚扰 / 广告 / 诈骗 / 色情 / 违法违规 / 其他。
`target_type` 至少支持 `user`，消息与群的具体取值未定。

### 11.3 账号

| 方法 | 参数 | 说明 |
|---|---|---|
| `users.deleteAccount` | `password` | 注销账号，需密码二次确认，不可恢复 |
| `users.pioneers` | `limit` | 先锋榜，返回 `{users:[{user_id, uid_code, title_color, …}]}` |

### 11.4 主题与表情

| 方法 | 参数 | 说明 |
|---|---|---|
| `theme.check_updates` | `{}` | 已安装主题的更新，返回 `{items:[…]}` |
| `theme.update_meta` | `theme_id`, `name`, `description` | 改自己上传的主题信息 |
| `emoji.publish` | `media_id`, `name`, `category`, `is_gif` | 比 1.0.28 多了后三个 |

### 11.5 小程序（`miniapp.*`）

小程序包是 `.cip`（`assets/miniapps/*.cip`），客户端用 Lua 跑，**iOS 端没有这层运行时**，
只能做商店浏览、卡片收发与文件管理。

| 方法 | 参数 | 返回 |
|---|---|---|
| `miniapp.store` | `q`?, `sort`(`new`/`hot`), `mine`(0/1), `limit`, `offset` | `{my_uid, items:[…]}` |
| `miniapp.get` | `id` 或 `app_id` | `{item:{…}}` |
| `miniapp.download` | `id` | `{item:{pkg_ref, sha256, version}}`，`pkg_ref` 可直接 GET |
| `miniapp.publish` | `pkg_media_id` | `{updated}` |
| `miniapp.delete` | `id` | 空 |
| `miniapp.update_meta` | `app_id`, `name`, `description` | 空 |

`messages.send` 新增 `type=miniapp`，`body` 里是 `{app_id, page, query, title, desc}`；
`moments.create` 同样支持 `miniapp` 字段。

### 11.6 开放平台与 OAuth

| 方法 | 参数 | 返回 |
|---|---|---|
| `open.my_apps` | `{}` | `{apps:[…]}` |
| `open.create_app` | `name`, `app_id`?, `redirect_uri` | `{client_id, client_secret}`（凭证只在创建时给一次） |
| `open.delete_app` | `client_id` | 空 |
| `open.reset_secret` | `client_id` | `{client_secret}` |
| `oauth.app_info` | `client_id` 或 `app_id` | `{app_name, …}` |
| `oauth.authorize` | `client_id`, `app_id`, `app_name`, `scope`/`scopes`, `profile`? | 授权结果（`code`/`token`，未定） |

### 11.7 旧币收银台

| 方法 | 参数 | 返回 |
|---|---|---|
| `pay.prepare` | `attach`, `title`, `amount`, `to_uid`?, `out_trade_no` | `{prepay_id, app_id, app_name, client_id}` |
| `pay.confirm_order` | `prepay_id` | 支付结果 |

金额是**整数旧币**，没有小数。

### 11.8 两个必须知道的坑

1. **`me.*` / `moments.*` 里有一批不是方法，是主题图标槽位名**：
   `me.notifs`（我的 · 通知中心）、`me.settings`、`me.profile`、`me.downloads`、
   `me.my_reports`、`me.reviewer`、`me.client_review`、`moments.post`、`moments.liked`、
   `emoji.add`、`chat.miniapp_mark` 都属于 `ThemeAssetManager` 的键，别当成 RPC 调用。
2. **`messages.send` 的正文键在文本消息里叫 `text`，在其它类型里叫 `body`**：
   1.1.x 的 `sendCardV3` 走 `body`，纯文本走 `text`，两个都带最稳。
