import SwiftUI

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))"
    }
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    BrandMark().padding(8).frame(width: 52, height: 52)
                        .background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("墨流").font(.headline)
                        Text("\(version) · by Levi Tan").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 8)
            }
            Section {
                LabeledContent("作者", value: "Levi Tan")
                Link(destination: URL(string: "https://github.com/Levi-Tan/Moliu-iPhone")!) {
                    Label("源代码", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Link(destination: URL(string: "https://github.com/Levi-Tan/memos-moliu")!) {
                    Label("Memos 扩展", systemImage: "globe")
                }
                Link(destination: URL(string: "https://github.com/Levi-Tan/Moliu-iPhone/blob/main/LICENSE")!) {
                    LabeledContent("开源许可", value: "AGPL-3.0")
                }
            }
        }.tint(Theme.green).navigationTitle("关于墨流").navigationBarTitleDisplayMode(.inline)
    }
}
