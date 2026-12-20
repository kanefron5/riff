import AppState
import RiffUI
import SwiftUI

package struct Welcome: View {
    package init() {}

    @Environment(Store.self) var store
    package var body: some View {
        let scanning = !store.scans.isEmpty
        let fresh = store.sources.isEmpty
        VStack(spacing: 12) {
            Vinyl().frame(width: 212, height: 156).padding(.bottom, 5)
            Text(scanning ? "Сканируем папки" : fresh ? "Ваша музыка на этом Mac" : "Пока нет треков")
                .font(.system(size: 25, weight: .bold)).multilineTextAlignment(.center)
            Text(scanning ? "Обработано файлов: \(store.scans.values.reduce(0,+))" : fresh
                ? "Выберите папки на Mac или внешнем диске. Треки, альбомы и исполнители появятся здесь."
                : "Проверьте доступность папок и добавьте файлы с музыкой.")
                .frame(maxWidth: 350).lineSpacing(3).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            GreenButton(title: fresh ? "Добавить папку" : "Папки с музыкой", icon: "folder.badge.plus") {
                if fresh { store.pickFolder() } else { store.go(.settings) }
            }.padding(.top, 9)
        }.frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

// Vector illustration for an empty library. The grooves stay crisp on Retina displays.
struct Vinyl: View {
    package var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(LinearGradient(colors: [Color(hex: 0x8559ff), Color(hex: 0x30176e)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 124, height: 124).rotationEffect(.degrees(-14)).offset(x: -27)
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(hex: 0x171719), Color(hex: 0x53545b), .black, Color(hex: 0x151519), Color(hex: 0x4a4b51), .black, Color(hex: 0x171719)], center: .center))
                ForEach(0..<15, id: \.self) { i in
                    Circle().stroke(Color.white.opacity(i % 4 == 0 ? 0.20 : 0.10), lineWidth: 0.7)
                        .padding(CGFloat(i)*2.65 + 1)
                }
                Circle().fill(Color.greenRI).frame(width: 44, height: 44)
                Circle().fill(Color.paneRI).frame(width: 8, height: 8)
            }.frame(width: 130, height: 130).offset(x: 28, y: 1)
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Color(hex: 0xbaf9d8), Color(hex: 0x2ad879)], startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack(spacing: 4) {
                    ForEach([22, 38, 64, 48, 30, 52, 34, 20], id: \.self) { n in
                        Capsule().fill(.black).frame(width: 6, height: CGFloat(n))
                    }
                }
            }.frame(width: 116, height: 116).rotationEffect(.degrees(4)).offset(x: -40, y: 8)
        }.shadow(color: .black.opacity(0.4), radius: 10, y: 6)
    }
}
