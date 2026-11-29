import Foundation

// MARK: - 朋友圈 / 表情广场

extension Api {

    private static func momentList(_ r: [String: Any]) -> [Moment] {
        var list = r.arr("moments")
        if list.isEmpty { list = r.arr("items") }
        if list.isEmpty { list = r.arr("feed") }
        return list.compactMap { Moment.from($0) }
    }

    static func momentsFeed(beforeID: Int = 0, limit: Int = 20) async throws -> [Moment] {
        var params: [String: Any] = ["limit": limit]
        if beforeID > 0 { params["before_id"] = beforeID }
        let r = try await Rpc.shared.call("moments.feed", params, token: Prefs.token)
        return momentList(r)
    }

    static func userMoments(uid: Int, beforeID: Int = 0, limit: Int = 20) async throws -> [Moment] {
        var params: [String: Any] = ["user_id": uid, "limit": limit]
        if beforeID > 0 { params["before_id"] = beforeID }
        let r = try await Rpc.shared.call("moments.user", params, token: Prefs.token)
        return momentList(r)
    }

    @discardableResult
    static func createMoment(body: String, mediaIDs: [Int] = []) async throws -> Moment? {
        var params: [String: Any] = ["body": body]
        if !mediaIDs.isEmpty { params["media_ids"] = mediaIDs }
        let r = try await Rpc.shared.call("moments.create", params, token: Prefs.token)
        return Moment.from(r.o("moment") ?? r)
    }

    /// 点赞 / 取消点赞，返回最新状态
    static func likeMoment(id: Int) async throws -> (liked: Bool, count: Int) {
        let r = try await Rpc.shared.call("moments.like", ["moment_id": id], token: Prefs.token)
        let liked = r.b("liked") || r.b("is_liked")
        let count = r.firstInt("like_count", "likes")
        return (liked, count)
    }

    @discardableResult
    static func commentMoment(id: Int, body: String, replyTo: Int = 0) async throws -> MomentComment? {
        var params: [String: Any] = ["moment_id": id, "body": body]
        // 1.0.40 新增：回复某条评论时带上目标 uid，不带就是普通评论
        if replyTo > 0 { params["reply_to_user_id"] = replyTo }
        let r = try await Rpc.shared.call("moments.comment", params, token: Prefs.token)
        return MomentComment.from(r.o("comment") ?? r)
    }

    static func deleteMoment(id: Int) async throws {
        _ = try await Rpc.shared.call("moments.delete", ["moment_id": id], token: Prefs.token)
    }

    // MARK: 表情

    static func emojiPlaza(q: String = "") async throws -> [EmojiItem] {
        let r = try await Rpc.shared.call("emoji.plaza", ["q": q], token: Prefs.token)
        var list = r.arr("items")
        if list.isEmpty { list = r.arr("emojis") }
        if list.isEmpty { list = r.arr("plaza") }
        return list.compactMap { EmojiItem.from($0) }
    }

    /// 把自己上传的图片放进表情广场
    static func publishEmoji(mediaID: Int) async throws {
        _ = try await Rpc.shared.call("emoji.publish", ["media_id": mediaID], token: Prefs.token)
    }
}
