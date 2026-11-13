import SwiftUI
import GameKit

/// Android `LegalScreen`: wooden top bar with a back button over the bundled, offline HTML page
/// (JavaScript off; mailto links open Mail, other external links leave the app).
struct LegalScreen: View {
    let doc: LegalDoc
    let nav: Navigator
    @State private var loaded = false

    init(_ doc: LegalDoc, _ nav: Navigator) {
        self.doc = doc
        self.nav = nav
    }

    var body: some View {
        ZStack {
            LagoonBackground()
            VStack(spacing: 0) {
                let bar = RoundedRectangle(cornerRadius: 20, style: .circular)
                HStack(spacing: 0) {
                    RoundButton(.BACK, { nav.pop() }, size: 46)
                    Spacer().frame(width: 8)
                    GameIcon(doc == .PRIVACY ? .SHIELD : .DOC, size: 26)
                    Spacer().frame(width: 8)
                    GameText(doc.title, size: 22, outline: GameColors.WoodDark, align: .leading, maxLines: 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(bar.fill(LinearGradient(colors: [GameColors.WoodLight, GameColors.Wood], startPoint: .top, endPoint: .bottom)))
                .overlay(bar.strokeBorder(GameColors.WoodDark, lineWidth: 3))
                .background(bar.fill(GameColors.Wood).elevation(8))
                .padding(12)
                ZStack {
                    if let url = doc.url {
                        LegalWebView(url: url)
                            .opacity(loaded ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(argb: 0x33FFFFFF))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .circular))
                .padding(.leading, 10)
                .padding(.trailing, 10)
                .padding(.bottom, 10)
            }
        }
        .task {
            // Android fades the page in once it has loaded (tween 350 ms).
            try? await Task.sleep(nanoseconds: 120_000_000)
            withAnimation(.tween(350)) { loaded = true }
        }
    }
}
