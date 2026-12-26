import OmapetaCore
import SwiftUI

/// LocalSend の送り先。
struct DeviceList: View {
    let contents: [Entry.Content]
    let model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("送るもの", "To send")).font(.caption).foregroundStyle(.secondary)
            Text(summary).lineLimit(4)
            Text(L("LocalSend の送り先", "Send to")).font(.headline).padding(.top, 8)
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
                Text(L("端末が見つかりません。相手の LocalSend を開き、同じネットワークにつないでください",
                       "No devices found. Open LocalSend on the other device, on the same network"))
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, device in
                    row(device, isSelected: index == model.deviceIndex)
                        .onTapGesture { model.deliver(to: index) }
                }
            }
        } else {
            ProgressView(L("探しています", "Looking for devices")).controlSize(.small)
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
            case .image: L("画像", "Image")
            case .files(let paths): paths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n")
            }
        }.joined(separator: "\n")
    }
}
