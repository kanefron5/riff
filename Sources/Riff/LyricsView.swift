import RiffUI
import SwiftUI

struct LyricsView: View {
    @Environment(Store.self) private var store
    @AppStorage("lyrics.zoom") private var zoom = 0
    let text: String
    let title: String

    var body: some View {
        GeometryReader { geo in
            let size = min(48, geo.size.width * 0.048) * (1 + CGFloat(zoom) * 0.1)
            ScrollView {
                Text(verbatim: text)
                    .font(.system(size: size, weight: .bold))
                    .lineSpacing(size * 0.55)
                    .foregroundStyle(Color(red: 0.65, green: 0.82, blue: 0.96))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, geo.size.width * 0.07)
                    .padding(.vertical, geo.size.height * 0.35)
            }
            .background(Color(red: 0.06, green: 0.21, blue: 0.31))
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 100)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                HStack {
                    Text(title).font(.headline).lineLimit(1)
                    Spacer()
                    Glyph("minus.magnifyingglass", "Уменьшить шрифт") {
                        zoom -= 1
                    }.disabled(zoom <= -6)
                    Glyph("plus.magnifyingglass", "Увеличить шрифт") {
                        zoom += 1
                    }.disabled(zoom >= 6)
                    Glyph("xmark", "Закрыть текст песни") {
                        store.showingLyrics = false
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .frame(height: 64)
            }
        }
    }
}
