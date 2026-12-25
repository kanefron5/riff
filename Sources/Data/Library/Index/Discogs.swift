import RiffvelioLocalization
import Accelerate
import AudioSupport
import CoreML
import Foundation
import RiffvelioDomain

// The setup is immutable after creation and owned until the worker is released.
private final class FFTStorage: @unchecked Sendable {
    let setup: FFTSetup
    init(_ setup: FFTSetup) { self.setup = setup }
    deinit { vDSP_destroy_fftsetup(setup) }
}

/// One instance per worker. Model and FFT buffers stay off the main actor.
actor Discogs {
    static let version = "discogs-bsdynamic-1/coreml16/mel-v1/adaptive-v1"
    private let model: MLModel
    private let fft: FFTStorage
    private let window = (0..<512).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / 511)) }

    init() throws {
        let url: URL
        let bundled = Bundle.main.url(forResource: "Discogs", withExtension: "mlmodelc")
        if let bundled {
            url = bundled
        } else {
            guard Bundle.main.bundleURL.pathExtension != "app",
                  let source = Bundle.module.url(forResource: "Discogs", withExtension: "mlpackage", subdirectory: "AudioModel") else {
                throw LibraryError(L("discogs.effnet.model.is.missing"))
            }
            url = try MLModel.compileModel(at: source)
        }
        defer {
            if bundled == nil { try? FileManager.default.removeItem(at: url) }
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: configuration)
        guard let setup = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else {
            throw LibraryError(L("could.not.prepare.fft"))
        }
        fft = FFTStorage(setup)
    }


    // Essentia TensorflowInputMusiCNN: Slaney scale, linear triangles of unit area.
    private static let filters: [[(Int, Float)]] = {
        let step = log(6.4) / 27
        let edges = (0...97).map { i -> Double in
            let mel = (15 + log(8.0) / step) * Double(i) / 97
            return mel < 15 ? mel * 200 / 3 : 1000 * exp(step * (mel - 15))
        }
        return (0..<96).map { band in
            let a = edges[band], b = edges[band+1], c = edges[band+2]
            return (0...256).compactMap { bin in
                let hz = Double(bin) * 31.25
                let height = min((hz-a)/(b-a), (c-hz)/(c-b))
                return height > 0 ? (bin, Float(2 * height / (c-a))) : nil
            }
        }
    }()

    func predict(_ samples: [Float]) throws -> [Float] {
        let input = try MLMultiArray(shape: [1,128,96], dataType: .float32)
        let mel = input.dataPointer.assumingMemoryBound(to: Float.self)
        var real = [Float](repeating: 0, count: 512)
        var imaginary = real, power = real
        for frame in 0..<128 {
            for i in 0..<512 {
                let j = frame * 256 + i
                real[i] = j < samples.count ? samples[j] * window[i] : 0
                imaginary[i] = 0
            }
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: im.baseAddress!)
                    vDSP_fft_zip(fft.setup, &split, 1, 9, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &power, 1, 257)
                }
            }
            for (band, weights) in Self.filters.enumerated() {
                let energy = weights.reduce(Float.zero) { $0 + power[$1.0] * $1.1 }
                mel[frame*96 + band] = log10(1 + 10000 * energy)
            }
        }
        let features = try MLDictionaryFeatureProvider(dictionary: ["mel":input])
        guard let result = try model.prediction(from: features).featureValue(for: "embedding")?.multiArrayValue,
              result.count == 1280 else { throw LibraryError(L("invalid.discogs.effnet.output")) }
        return (0..<1280).map { result[$0].floatValue }
    }

    func analyze(_ url: URL, duration: Double) async throws -> [Float]? {
        guard let decoder = AudioTools.url("ffmpeg") else { throw AudioDecodingError.noDecoder }
        var sampling = AudioSampling()
        var failed = false
        for offset in AudioSampling.offsets(duration: duration) {
            if sampling.vectors.count >= sampling.target { break }
            try Task.checkCancellation()
            let process = Process(), pipe = Pipe()
            process.executableURL = decoder
            process.qualityOfService = .background
            process.arguments = ["-nostdin","-v","error","-threads","1","-protocol_whitelist","file,pipe",
                                 "-ss",String(offset),"-i",url.path,"-map","0:a:0","-t",String(AudioSampling.window),
                                 "-ac","1","-ar","16000","-f","f32le","pipe:1"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = await withTaskCancellationHandler {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                return data
            } onCancel: {
                if process.isRunning { process.terminate() }
            }
            try Task.checkCancellation()
            guard process.terminationStatus == 0, data.count >= 4 else {
                failed = true
                continue
            }
            let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            if AudioSampling.audible(samples) { sampling.add(try predict(samples)) }
        }
        return try finish(sampling, failed: failed)
    }

    private func finish(_ sampling: AudioSampling, failed: Bool) throws -> [Float]? {
        if let result = sampling.result { return result }
        guard !failed, sampling.vectors.isEmpty else { throw AudioDecodingError.unreadable }
        return nil
    }

    func analyze(windows: [Data]) throws -> [Float]? {
        var sampling = AudioSampling()
        var failed = false
        for data in windows {
            if sampling.vectors.count >= sampling.target { break }
            try Task.checkCancellation()
            guard data.count >= 4 else { failed = true; continue }
            let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            if AudioSampling.audible(samples) { sampling.add(try predict(samples)) }
        }
        return try finish(sampling, failed: failed)
    }
}
