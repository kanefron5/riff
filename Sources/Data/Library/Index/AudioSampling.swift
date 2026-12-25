import Accelerate
import Foundation
import RiffvelioDomain

struct AudioSampling {
    static let window = 2.064
    private(set) var vectors = [[Float]]()
    private(set) var target = 5

    // Visit the middle of each fifth first, then fill the gaps on alternating sides.
    static func offsets(duration: Double) -> [Double] {
        let count = Int(min(15, max(1, floor(duration / window))))
        let width = duration / Double(count)
        let order = (0..<count).sorted { lhs, rhs in
            let a = (lhs + 2) % 3, b = (rhs + 2) % 3
            return a == b ? lhs < rhs : a < b
        }
        return order.map { max(0, (Double($0) + 0.5) * width - window / 2) }
    }

    static func audible(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return false }
        let rms = vDSP.rootMeanSquare(samples)
        return rms.isFinite && rms > 0.001 // -60 dBFS
    }

    mutating func add(_ vector: [Float]) {
        guard let unit = Taste.unit(vector) else { return }
        vectors.append(unit)
        guard vectors.count == 5 || vectors.count == 10 else { return }
        var similarity: Float = 0
        for (i, v) in vectors.enumerated() {
            for other in vectors.prefix(i) { similarity += vDSP.dot(v, other) }
        }
        similarity /= Float(vectors.count * (vectors.count - 1) / 2)
        if similarity < 0.67 { target = max(target, similarity < 0.53 ? 15 : 10) }
    }

    var result: [Float]? {
        guard let first = vectors.first else { return nil }
        return Taste.unit(vectors.dropFirst().reduce(first) { vDSP.add($0, $1) })
    }
}

extension AudioSampling {
    // At most 15 × 2.064 s of mono float PCM, even for an hour-long recording.
    // Keep the original sampling order, which differs from chronological order.
    static func extract(from stream: FileHandle, duration: Double) -> [Data] {
        let stride = MemoryLayout<Float>.size
        let length = Int((window * 16000).rounded()) * stride
        let ranges = offsets(duration: duration).map { offset in
            let start = Int((offset * 16000).rounded()) * stride
            return start..<(start + length)
        }
        var buffers = Array(repeating: Data(), count: ranges.count)
        var position = 0
        while true {
            let data = stream.readData(ofLength: 65536)
            if data.isEmpty { break }
            let chunk = position..<(position + data.count)
            for (i, range) in ranges.enumerated() where range.overlaps(chunk) {
                let part = range.clamped(to: chunk)
                buffers[i].append(data[(part.lowerBound - position)..<(part.upperBound - position)])
            }
            position += data.count
        }
        return buffers
    }
}
