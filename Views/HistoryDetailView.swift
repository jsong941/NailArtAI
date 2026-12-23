import SwiftUI
import SwiftData

struct HistoryDetailView: View {
    let session: HistorySession
    @State private var animateIn = false

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 20) {

                    // Color palette card
                    HStack(spacing: 12) {
                        ForEach(session.colors) { color in
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(color.swiftUIColor)
                                    .frame(width: 44, height: 44)
                                    .shadow(color: color.swiftUIColor.opacity(0.35), radius: 6, x: 0, y: 3)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                Text(color.name)
                                    .font(.system(size: 11))
                                    .foregroundColor(Color.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(18)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 3)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .opacity(animateIn ? 1 : 0)
                    .animation(.easeOut(duration: 0.4).delay(0.05), value: animateIn)

                    ForEach(session.designsNewestFirst) { design in
                        if let image = design.image {
                            VStack(spacing: 12) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                    .shadow(color: Color.black.opacity(0.08), radius: 16, x: 0, y: 6)

                                ShareLink(
                                    item: Image(uiImage: image),
                                    preview: SharePreview("My nail design", image: Image(uiImage: image))
                                ) {
                                    Label("Save or Share", systemImage: "square.and.arrow.up")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(Color.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 50)
                                        .background(Color.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.divider, lineWidth: 1))
                                }
                            }
                            .padding(.horizontal, 24)
                        }
                    }

                    // Shop This Look
                    VStack(alignment: .leading, spacing: 12) {
                        ShopThisLookCard(colors: session.colors)
                            .padding(.horizontal, 24)
                    }
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 16)
                    .animation(.easeOut(duration: 0.45).delay(0.15), value: animateIn)

                    Spacer().frame(height: 40)
                }
                .readableContentWidth()
            }
        }
        .navigationTitle(session.createdAt.formatted(.dateTime.month(.wide).day().year()))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { animateIn = true }
    }
}
