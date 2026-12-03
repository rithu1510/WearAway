import SwiftUI

// MARK: - Time of day

/// Part of the day, used for the greeting banner and the background colours.
enum DayPart {
    case morning, afternoon, evening, night

    static func current(at date: Date = .now, calendar: Calendar = .current) -> DayPart {
        switch calendar.component(.hour, from: date) {
        case 5..<12: .morning
        case 12..<17: .afternoon
        case 17..<21: .evening
        default: .night
        }
    }

    var greeting: String {
        switch self {
        case .morning: "Good morning"
        case .afternoon: "Good afternoon"
        case .evening: "Good evening"
        case .night: "Hello"
        }
    }

    var symbolName: String {
        switch self {
        case .morning: "sun.horizon.fill"
        case .afternoon: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .morning: [.orange, .pink]
        case .afternoon: [.blue, .teal]
        case .evening: [.purple, .orange]
        case .night: [.blue, .indigo]
        }
    }
}

// MARK: - Occasion colours

extension Occasion {
    /// Banner gradient for each outing.
    var colors: [Color] {
        switch self {
        case .work: [.blue, .indigo]
        case .evening: [.indigo, .purple]
        case .weekend: [.orange, .pink]
        case .date: [.pink, .red]
        case .party: [.purple, .pink]
        case .formal: [Color(white: 0.25), .indigo]
        case .active: [.green, .teal]
        case .outdoors: [.teal, .green]
        }
    }
}

extension TripSeason {
    /// Banner gradient for a trip in this season.
    var colors: [Color] {
        switch self {
        case .spring: [.green, .teal]
        case .summer: [.orange, .pink]
        case .autumn: [.orange, .brown]
        case .winter: [.indigo, .blue]
        }
    }
}

// MARK: - Background

/// Soft colour wash behind each screen. The blurred blobs give Liquid Glass
/// something to refract, so cards and buttons read as glass rather than flat grey.
struct AppBackground: View {
    var colors: [Color]

    var body: some View {
        ZStack {
            Color(.systemBackground)
            LinearGradient(
                colors: [colors[0].opacity(0.35), colors[colors.count - 1].opacity(0.15), .clear],
                startPoint: .topLeading,
                endPoint: .bottom
            )
            Circle()
                .fill(colors[0].opacity(0.30))
                .frame(width: 320)
                .blur(radius: 80)
                .offset(x: 140, y: -260)
            Circle()
                .fill(colors[colors.count - 1].opacity(0.22))
                .frame(width: 280)
                .blur(radius: 90)
                .offset(x: -150, y: 220)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Banners

/// Bold gradient banner with a large symbol — used for the greeting and the current occasion.
struct GradientBanner<Accessory: View>: View {
    let colors: [Color]
    let symbolName: String
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: Accessory

    init(colors: [Color], symbolName: String, title: String, subtitle: String,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.colors = colors
        self.symbolName = symbolName
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.bold())
                Text(subtitle)
                    .font(.subheadline.weight(.medium))
                    .opacity(0.9)
                accessory
                    .padding(.top, 6)
            }
            Spacer(minLength: 0)
            Image(systemName: symbolName)
                .font(.system(size: 44))
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                // Darken the lower edge slightly so white text stays readable on light gradients.
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom))
        }
        .clipShape(.rect(cornerRadius: 24))
        .shadow(color: colors[0].opacity(0.35), radius: 12, y: 6)
    }
}

/// Smaller glass banner for reminders and tips, with an optional action button.
struct InfoBanner: View {
    let symbolName: String
    let tint: Color
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .glassButton(prominent: true)
                        .tint(tint)
                        .controlSize(.small)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 20, tint: tint)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Glass helpers

extension View {
    /// Liquid Glass card on iOS 26+, frosted material on earlier versions.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint?.opacity(0.12)), in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius))
        }
    }

    /// Liquid Glass button on iOS 26+, standard bordered button on earlier versions.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent)
            } else {
                buttonStyle(.bordered)
            }
        }
    }
}
