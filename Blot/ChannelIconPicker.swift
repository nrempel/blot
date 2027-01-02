import SwiftUI

struct ChannelIconPicker: View {
    let selected: String
    let select: (String) -> Void

    static func name(for symbol: String) -> String {
        ChannelPresets.icons.first { $0.symbol == symbol }?.name ?? "Sparkles"
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 4)], spacing: 4) {
            ForEach(ChannelPresets.icons, id: \.symbol) { icon in
                Button {
                    select(icon.symbol)
                } label: {
                    ChannelSymbol(symbol: icon.symbol, size: 44)
                        .overlay {
                            if selected == icon.symbol {
                                Circle().strokeBorder(InkColor.primary, lineWidth: 2)
                            }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.name)
                .accessibilityAddTraits(selected == icon.symbol ? .isSelected : [])
                .accessibilityIdentifier("channel-icon-\(icon.symbol)")
            }
        }
    }
}
