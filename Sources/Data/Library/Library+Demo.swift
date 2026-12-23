import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Library {
    /// The demo database and its generated files live outside the user's library.
    package func prepareDemo() throws {
        let count = try db.query("SELECT COUNT(*) FROM sources") { $0.integer(0) }
        guard count.first == 0 else { return }
        let media = directory.appendingPathComponent("Media", isDirectory: true)
        let art = directory.appendingPathComponent("Artwork", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        let silence = media.appendingPathComponent("silence.wav")
        if !FileManager.default.fileExists(atPath: silence.path) {
            var wav = Data()
            func ascii(_ s: String) { wav.append(contentsOf: s.utf8) }
            func word<T: FixedWidthInteger>(_ n: T) {
                var value = n.littleEndian
                withUnsafeBytes(of: &value) { wav.append(contentsOf: $0) }
            }
            let bytes: UInt32 = 8_000 * 2 * 240
            ascii("RIFF"); word(bytes + 36); ascii("WAVEfmt "); word(UInt32(16))
            word(UInt16(1)); word(UInt16(1)); word(UInt32(8_000)); word(UInt32(16_000))
            word(UInt16(2)); word(UInt16(16)); ascii("data"); word(bytes)
            wav.append(Data(count: Int(bytes)))
            try wav.write(to: silence, options: .atomic)
        }
        let albums: [(String, String, String, Int, [String])] = [
            ("Michael Jackson", "Thriller", "Pop", 1982, ["Wanna Be Startin' Somethin'", "Baby Be Mine", "The Girl Is Mine", "Thriller", "Beat It", "Billie Jean", "Human Nature"]),
            ("Fleetwood Mac", "Rumours", "Rock", 1977, ["Second Hand News", "Dreams", "Never Going Back Again", "Don't Stop", "The Chain", "Go Your Own Way"]),
            ("Daft Punk", "Discovery", "Electronic", 2001, ["One More Time", "Aerodynamic", "Digital Love", "Harder, Better, Faster, Stronger", "Something About Us"]),
            ("Adele", "21", "Pop", 2011, ["Rolling in the Deep", "Rumour Has It", "Turning Tables", "Set Fire to the Rain", "Someone Like You"]),
            ("Queen", "A Night at the Opera", "Rock", 1975, ["Death on Two Legs", "You're My Best Friend", "Love of My Life", "Bohemian Rhapsody"]),
            ("The Weeknd", "After Hours", "Pop", 2020, ["Alone Again", "Too Late", "In Your Eyes", "Blinding Lights", "Save Your Tears"]),
            ("Kendrick Lamar", "DAMN.", "Hip-Hop", 2017, ["DNA.", "ELEMENT.", "LOYALTY.", "LOVE.", "HUMBLE."]),
            ("Billie Eilish", "Happier Than Ever", "Pop", 2021, ["Getting Older", "I Didn't Change My Number", "Therefore I Am", "Happier Than Ever"]),
            ("Pink Floyd", "The Dark Side of the Moon", "Rock", 1973, ["Speak to Me", "Breathe", "Time", "Money", "Us and Them"]),
            ("Nirvana", "Nevermind", "Grunge", 1991, ["Smells Like Teen Spirit", "In Bloom", "Come as You Are", "Lithium", "Something in the Way"]),
            ("Taylor Swift", "1989", "Pop", 2014, ["Welcome to New York", "Blank Space", "Style", "Shake It Off", "Wildest Dreams"]),
            ("Eagles", "Hotel California", "Rock", 1976, ["Hotel California", "New Kid in Town", "Life in the Fast Lane", "The Last Resort"]),
            ("Beyoncé", "Renaissance", "Dance", 2022, ["I'm That Girl", "Cozy", "Alien Superstar", "Cuff It", "Break My Soul"]),
            ("David Bowie", "Let's Dance", "Pop", 1983, ["Modern Love", "China Girl", "Let's Dance", "Cat People"]),
            ("Radiohead", "OK Computer", "Alternative", 1997, ["Airbag", "Paranoid Android", "Karma Police", "No Surprises"])
        ]
        let now = Date()
        try db.transaction {
            let source = try add(media, automatic: false)
            for (albumIndex, album) in albums.enumerated() {
                let artwork = "demo-\(albumIndex).png"
                let target = art.appendingPathComponent(artwork)
                if !FileManager.default.fileExists(atPath: target.path) {
                    try DemoArtwork.write(index: albumIndex, to: target)
                }
                for (index, title) in album.4.enumerated() {
                    let id = "demo-\(albumIndex)-\(index)"
                    let path = "\(id).wav"
                    let link = media.appendingPathComponent(path)
                    if !FileManager.default.fileExists(atPath: link.path) {
                        try FileManager.default.linkItem(at: silence, to: link)
                    }
                    try db.execute("""
                        INSERT INTO tracks(id,source_id,path,identity,signature,title,artist,album,album_artist,
                            genre,year,disc,number,duration,artwork,added,liked,visible,lyrics_checked)
                        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,1,1)
                        """, [.text(id), .text(source.id), .text(path), .text(id), .text("demo"),
                              .text(title), .text(album.0), .text(album.1), .text(album.0), .text(album.2),
                              .integer(Int64(album.3)), .integer(1), .integer(Int64(index + 1)), .real(240),
                              .text(artwork), .date(now.addingTimeInterval(Double(-albumIndex * 86400))),
                              index == 0 ? .date(now.addingTimeInterval(Double(-albumIndex * 3600))) : .null])
                    if index < 3 {
                        for repeatIndex in 0..<3 {
                            let date = now.addingTimeInterval(Double(-(albumIndex + repeatIndex * 3) * 86400 - index * 3600))
                            try db.execute("INSERT INTO listens(id,track_id,started,seconds,repeated) VALUES(?,?,?,?,?)",
                                           [.text("\(id)-listen-\(repeatIndex)"), .text(id), .date(date), .real(220), .flag(false)])
                        }
                    }
                }
            }
            for (index, name) in ["Worldwide Hits", "Late Night", "Rock Classics", "Dance Rotation"].enumerated() {
                let id = "demo-list-\(index)"
                try db.execute("INSERT INTO playlists(id,name) VALUES(?,?)", [.text(id), .text(name)])
                for position in 0..<8 {
                    let album = (position * 2 + index * 3) % albums.count
                    let track = "demo-\(album)-\(position % 3)"
                    try db.execute("INSERT INTO playlist_items(playlist_id,position,track_id) VALUES(?,?,?)",
                                   [.text(id), .integer(Int64(position)), .text(track)])
                }
            }
        }
    }
}

private enum DemoArtwork {
    static func write(index: Int, to url: URL) throws {
        let size = 320
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw LibraryError("Could not create demo artwork")
        }
        let palettes: [[UInt32]] = [
            [0x161b35, 0x5e74b4, 0xf1c497], [0xddd2bb, 0x626a72, 0x9b4937],
            [0x13182c, 0x814abd, 0x37c7d1], [0x49332b, 0xb58a67, 0xefd8ba],
            [0x211c38, 0x785a8c, 0xe7bd65], [0x2d0b1c, 0xb52a38, 0xf49064],
            [0x211919, 0x8c322a, 0xe4c6a4], [0x21342c, 0x547662, 0xb7caae]
        ]
        let colors = palettes[index % palettes.count]
        func color(_ n: UInt32) -> CGColor {
            CGColor(red: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255,
                    blue: CGFloat(n & 255) / 255, alpha: 1)
        }
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [color(colors[0]), color(colors[1])] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size, y: size), options: [])
        ctx.setStrokeColor(color(colors[2]))
        ctx.setFillColor(color(colors[2]))
        let center = CGPoint(x: 70 + (index * 37 % 170), y: 80 + (index * 23 % 150))
        for ring in 0..<9 {
            let radius = CGFloat(18 + ring * 13)
            ctx.setLineWidth(ring == 0 ? 9 : CGFloat(1 + index % 3))
            ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                         width: radius * 2, height: radius * 2))
        }
        for line in 0..<7 {
            let y = CGFloat(15 + line * (4 + index % 5))
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: 320, y: y + CGFloat(index % 4) * 14))
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
        guard let image = ctx.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw LibraryError("Could not save demo artwork")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw LibraryError("Could not save demo artwork") }
    }
}
