import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.colorScheme) private var scheme

    @State private var showServer = false
    @State private var showDiagnose = false
    @State private var confirmClear = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.23"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("连接")) {
                    Button {
                        showServer = true
                    } label: {
                        HStack {
                            Text("服务器")
                            Spacer()
                            Text(Prefs.addressSummary)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    HStack {
                        Text("实时通道")
                        Spacer()
                        Text(Live.shared.connected ? "已连接" : "未连接")
                            .foregroundColor(Live.shared.connected ? .green : .secondary)
                    }
                    HStack {
                        Text("加密")
                        Spacer()
                        Text("Noise NK · ChaCha20")
                            .foregroundColor(.secondary)
                    }
                    Button {
                        showDiagnose = true
                    } label: {
                        HStack {
                            Text("接口自检")
                            Spacer()
                            Text("五步定位")
                                .foregroundColor(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if let a = store.announcement {
                    Section(header: Text("公告")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.title).font(.system(size: 14, weight: .semibold))
                            Text(a.body).font(.system(size: 13)).foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(header: Text("账号")) {
                    HStack {
                        Text("用户名")
                        Spacer()
                        Text(Prefs.username.isEmpty ? "—" : Prefs.username).foregroundColor(.secondary)
                    }
                    HStack {
                        Text("UID")
                        Spacer()
                        Text("\(Prefs.uid)").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("事件游标")
                        Spacer()
                        Text("\(Prefs.pts)").foregroundColor(.secondary)
                    }
                }

                Section(header: Text("数据")) {
                    Button("清除本地聊天缓存") {
                        confirmClear = true
                    }
                    .foregroundColor(.red)
                }

                Section(header: Text("关于")) {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(version).foregroundColor(.secondary)
                    }
                    HStack {
                        Text("协议")
                        Spacer()
                        Text("旧聊 Next v3").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("最低系统")
                        Spacer()
                        Text("iOS 14.0").foregroundColor(.secondary)
                    }
                    Text("这是按 1.0.28-dev 的协议实现的原生 iOS 客户端，与 Android 端共用同一套服务端；界面为独立实现。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .navigationBarTitle("设置", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showServer) {
                ServerView().environmentObject(store)
            }
            .sheet(isPresented: $showDiagnose) {
                DiagnoseView()
            }
            .alert(isPresented: $confirmClear) {
                Alert(title: Text("清除本地聊天缓存？"),
                      message: Text("只删本机的消息副本，服务端不受影响，重新进入会话会重新拉取。"),
                      primaryButton: .destructive(Text("清除")) {
                          store.messages = [:]
                          store.show("已清除")
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }
}
