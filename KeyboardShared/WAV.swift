import Foundation

enum WAV {
    /// 16-bit mono PCM with a 44-byte RIFF header.
    static func encode(_ samples: [Int16], sampleRate: Int) -> Data {
        let dataSize = UInt32(samples.count * 2)
        var data = Data(capacity: 44 + Int(dataSize))
        data.append(contentsOf: Array("RIFF".utf8))
        data.wavAppend32(36 + dataSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.wavAppend32(16)
        data.wavAppend16(1) // PCM
        data.wavAppend16(1) // mono
        data.wavAppend32(UInt32(sampleRate))
        data.wavAppend32(UInt32(sampleRate * 2))
        data.wavAppend16(2) // block align
        data.wavAppend16(16) // bits per sample
        data.append(contentsOf: Array("data".utf8))
        data.wavAppend32(dataSize)
        samples.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        return data
    }
}

private extension Data {
    mutating func wavAppend16(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func wavAppend32(_ value: UInt32) {
        wavAppend16(UInt16(value & 0xFFFF))
        wavAppend16(UInt16(value >> 16))
    }
}
