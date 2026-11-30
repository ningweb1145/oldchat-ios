import Foundation

// MARK: - 好友关系

extension Api {

    static func friendRequests() throws -> [FriendRequest] {
        let r = try Rpc12.shared.call("friends.requests", [:], token: Prefs.token)
        var list = r.arr("requests")
        if list.isEmpty { list = r.arr("items") }
        return list.compactMap { FriendRequest.from($0) }
    }

    /// 加好友
    static func addFriend(uid: Int, message: String = "") throws {
        var params: [String: Any] = ["to_user_id": uid]
        if !message.isEmpty { params["message"] = message }
        _ = try Rpc12.shared.call("friends.request", params, token: Prefs.token)
    }

    static func respondFriendRequest(id: Int, accept: Bool) throws {
        _ = try Rpc12.shared.call("friends.respond",
                                      ["request_id": id, "accept": accept], token: Prefs.token)
    }

    static func deleteFriend(uid: Int) throws {
        _ = try Rpc12.shared.call("friends.delete", ["friend_user_id": uid], token: Prefs.token)
    }

    static func setRemark(uid: Int, remark: String) throws {
        _ = try Rpc12.shared.call("friends.remark",
                                      ["friend_user_id": uid, "remark": remark], token: Prefs.token)
    }
}
