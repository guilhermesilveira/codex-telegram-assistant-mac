import SwiftUI

enum AssistantDesignSystem {
    enum Spacing {
        static let compact: CGFloat = 6
        static let standard: CGFloat = 12
        static let section: CGFloat = 20
        static let page: CGFloat = 28
    }

    static let contentMaxWidth: CGFloat = 940
    static let fieldWidth: CGFloat = 360
    static let compactFieldWidth: CGFloat = 220
    static let cornerRadius: CGFloat = 10
}

struct AssistantSection<Content: View>: View {
    let title: String
    let subtitle: String?
    let systemImage: String
    @ViewBuilder let content: Content

    init(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: AssistantDesignSystem.Spacing.standard) {
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, AssistantDesignSystem.Spacing.compact)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.headline)
        }
    }
}

struct AssistantStatusBadge: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
            .accessibilityLabel(title)
    }
}

struct AssistantMetric: View {
    let title: String
    let value: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: AssistantDesignSystem.Spacing.standard) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.headline)
                    .lineLimit(1)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(AssistantDesignSystem.Spacing.standard)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: AssistantDesignSystem.cornerRadius))
        .accessibilityElement(children: .combine)
    }
}
