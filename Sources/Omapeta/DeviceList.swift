import OmapetaCore
import SwiftUI

/// LocalSend の送り先。
struct DeviceList: View {
    let contents: [Entry.Content]
    let model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("送るもの").font(.caption).foregroundStyle(.secondary)
            Text(summary).lineLimit(4)
            Text("LocalSend の送り先").font(.headline).padding(.top, 8)
            devices
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    @ViewBuilder
    private var devices: some View {
        if let found = model.devices {
            if found.isEmpty {
                Text("端末が見つかりません。相手の LocalSend を開き、同じネットワークにつないでください")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, device in
                    row(device, isSelected: index == model.deviceIndex)
                        .onTapGesture { model.deliver(to: index) }
                }
            }
        } else {
            ProgressView("探しています").controlSize(.small)
        }
    }

    private func row(_ device: LocalSend.Device, isSelected: Bool) -> some View {
        Text(device.model.isEmpty ? device.alias : "\(device.alias)（\(device.model)）")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }

    private var summary: String {
        contents.map { content in
            switch content {
            case .text(let text): String(text.prefix(300)).trimmingCharacters(in: .whitespacesAndNewlines)
            case .image: "画像"
            case .files(let paths): paths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n")
            }
        }.joined(separator: "\n")
    }
}
