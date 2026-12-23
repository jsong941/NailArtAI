import SwiftUI

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("allowsAIPhotoProcessing") private var allowsAI = false

    private let steps: [HelpStep] = [
        HelpStep(
            number: 1,
            icon: "camera",
            title: "Upload a Photo",
            detail: "Tap \"Use Camera\" to take a photo, or \"Choose Photo\" to pick one from your library. Use anything that inspires you — an outfit, a piece of art, nature, or a color you love. Then crop to the part you want to design from."
        ),
        HelpStep(
            number: 2,
            icon: "eyedropper",
            title: "Review Your Color Palette",
            detail: "AI automatically extracts the dominant colors from your photo and displays them as a palette. Then pick the nail shape that suits you — Round, Almond, Stiletto, or Square."
        ),
        HelpStep(
            number: 3,
            icon: "person.fill.questionmark",
            title: "Choose Your Path",
            detail: "Tap \"Generate Design\" and choose how you're getting your nails done:\n• Doing it myself → See matching polishes to buy\n• Going to a professional → Generate AI nail art to show your tech"
        ),
        HelpStep(
            number: 4,
            icon: "bag",
            title: "Shop This Look",
            detail: "For the DIY path, we match your extracted colors to real nail polishes available on Amazon. Tap \"Buy\" on any polish to find it on Amazon."
        ),
        HelpStep(
            number: 5,
            icon: "wand.and.sparkles",
            title: "Generate AI Nail Art",
            detail: "For the professional path, tap \"Generate\" to create a photo-realistic AI nail art design inspired by your photo. You can also add colors from your palette to emphasize and choose a design add-on."
        ),
        HelpStep(
            number: 6,
            icon: "sparkles",
            title: "Design Add-Ons",
            detail: "Customize your AI design with add-ons:\n• French Tip — color tips on a nude base\n• Solid Color — clean, single-color look\n• Gem Stone — crystal and jewel accents\n• Finish — chrome, glitter, mirror, or cat eye"
        ),
        HelpStep(
            number: 7,
            icon: "square.and.arrow.down",
            title: "Save or Share",
            detail: "Once your AI nail art is generated, tap \"Save Design\" to add it to your photo library, the heart to keep it in Favorites, or the Share button to send it to your nail tech. Every design is also kept in History for 7 days."
        )
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {
                        // Header
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(Color.appAccent.opacity(0.1))
                                    .frame(width: 70, height: 70)
                                Image(systemName: "questionmark")
                                    .font(.system(size: 28, weight: .light))
                                    .foregroundColor(Color.appAccent)
                            }
                            .padding(.top, 12)

                            Text("How It Works")
                                .font(.custom("CormorantGaramond-Bold", size: 34))
                                .foregroundColor(Color.textPrimary)

                            Text("Follow these steps to get your perfect nail look.")
                                .font(.system(size: 15))
                                .foregroundColor(Color.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        .padding(.bottom, 28)

                        // Steps
                        VStack(spacing: 0) {
                            ForEach(steps.indices, id: \.self) { i in
                                HelpStepRow(step: steps[i], isLast: i == steps.count - 1)
                            }
                        }
                        .padding(.horizontal, 24)

                        // Tips box
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "lightbulb")
                                    .font(.system(size: 13, weight: .light))
                                    .foregroundColor(Color.appAccent)
                                Text("Tips for Best Results")
                                    .font(.custom("CormorantGaramond-Bold", size: 22))
                                    .foregroundColor(Color.textPrimary)
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                TipRow(text: "Use well-lit, clear photos for more accurate color extraction")
                                TipRow(text: "Colorful images with 3–5 distinct tones work best")
                                TipRow(text: "Regenerate AI nail art multiple times for different variations")
                                TipRow(text: "Polish availability on Amazon can vary — check back if something is sold out")
                            }
                        }
                        .padding(20)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: Color.black.opacity(0.04), radius: 12, x: 0, y: 4)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)

                        // AI privacy
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Share photos with Google AI", isOn: $allowsAI)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Color.textPrimary)
                                .tint(Color.appAccent)
                            Text("Nomi Nail needs this to find colors and create designs. If it's off, we'll ask again before sending your next photo.")
                                .font(.system(size: 13))
                                .foregroundColor(Color.textBody)
                                .fixedSize(horizontal: false, vertical: true)
                            Link("Privacy Policy", destination: PaywallView.privacyPolicyURL)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color.textPrimary)
                        }
                        .padding(20)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: Color.black.opacity(0.04), radius: 12, x: 0, y: 4)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)

                        Spacer().frame(height: 48)
                    }
                    .readableContentWidth()
                }
            }
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color.appAccent)
                }
            }
        }
    }
}

// MARK: - Help Step Model

struct HelpStep {
    let number: Int
    let icon: String
    let title: String
    let detail: String
}

// MARK: - Step Row

struct HelpStepRow: View {
    let step: HelpStep
    let isLast: Bool
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // Number + connector line
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(Color.appAccent.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Text("\(step.number)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color.appAccent)
                }
                if !isLast {
                    Rectangle()
                        .fill(Color.divider)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, 4)
                }
            }

            // Content
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: step.icon)
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(Color.textSecondary)
                            .frame(width: 18)
                        Text(step.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Color.textPrimary)
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.appAccent)
                    }
                }
                .buttonStyle(.plain)

                if expanded {
                    Text(step.detail)
                        .font(.system(size: 14))
                        .foregroundColor(Color.textBody)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                        .padding(.leading, 28)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.bottom, isLast ? 0 : 20)
        }
    }
}

// MARK: - Tip Row

struct TipRow: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color.appAccent)
                .frame(width: 5, height: 5)
                .padding(.top, 7)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(Color.textBody)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
