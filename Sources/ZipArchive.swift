import Foundation
import Compression

/// Leitor ZIP mínimo (suficiente para pacotes 3MF): stored + deflate, com suporte a Zip64.
/// Qualquer inconsistência vira `ZipError` — um arquivo truncado ou corrompido não derruba o processo.
final class ZipArchive {
    struct Entry {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    enum ZipError: LocalizedError {
        case notZip, corrupt(String), unsupported(UInt16)
        var errorDescription: String? {
            switch self {
            case .notZip: return "O arquivo não é um pacote 3MF (ZIP) válido."
            case .corrupt(let s): return "Arquivo ZIP corrompido: \(s)"
            case .unsupported(let m): return "Método de compressão ZIP não suportado (\(m))."
            }
        }
    }

    /// Teto por entrada descompactada. Modelos 3MF grandes passam de centenas de MB;
    /// valores acima disso, ou desproporcionais ao tamanho compactado, são tratados como zip bomb.
    static let maxUncompressedSize = 1_024 * 1_024 * 1_024
    static let maxEntries = 100_000

    private let data: Data
    private(set) var entries: [String: Entry] = [:]
    private var lowercased: [String: String] = [:]

    init(url: URL) throws {
        // Lê o arquivo inteiro de uma vez em vez de mapeá-lo na memória: com mmap, uma falha de
        // leitura (ex.: compartilhamento de rede/SMB que oscila) vira SIGBUS e derruba o app;
        // com leitura normal ela vira um erro tratável, exibido na janela.
        data = try Data(contentsOf: url)
        try readCentralDirectory()
    }

    /// Confere se `[o, o+len)` cabe no arquivo, sem overflow de `o + len`.
    private func contains(_ o: Int, _ len: Int) -> Bool {
        o >= 0 && len >= 0 && o <= data.count && len <= data.count - o
    }

    private func u16(_ o: Int) throws -> Int {
        guard contains(o, 2) else { throw ZipError.corrupt("leitura fora do arquivo") }
        return Int(data[data.startIndex + o]) | Int(data[data.startIndex + o + 1]) << 8
    }

    private func u32(_ o: Int) throws -> Int {
        try u16(o) | u16(o + 2) << 16
    }

    /// Lê 8 bytes little-endian. Recusa valores que não cabem em um `Int` não negativo
    /// (o bit alto ligado viraria um deslocamento negativo e estouraria o índice).
    private func u64(_ o: Int) throws -> Int {
        let lo = try u32(o)
        let hi = try u32(o + 4)
        guard hi <= 0x7FFF_FFFF else { throw ZipError.corrupt("valor de 64 bits inválido") }
        return lo | hi << 32
    }

    private func readCentralDirectory() throws {
        let n = data.count
        guard n >= 22 else { throw ZipError.notZip }
        // Procura o End Of Central Directory (EOCD) de trás para frente.
        var eocd = -1
        var i = n - 22
        let limit = max(0, n - 22 - 65_535)
        while i >= limit {
            if try u32(i) == 0x0605_4b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }

        var count = try u16(eocd + 10)
        var cdOffset = try u32(eocd + 16)
        // Zip64 EOCD locator
        if eocd >= 20, try u32(eocd - 20) == 0x0706_4b50 {
            let z64 = try u64(eocd - 20 + 8)
            if contains(z64, 56), try u32(z64) == 0x0606_4b50 {
                count = try u64(z64 + 32)
                cdOffset = try u64(z64 + 48)
            }
        }

        guard count >= 0, count <= Self.maxEntries else { throw ZipError.corrupt("número de entradas") }
        guard contains(cdOffset, 0) else { throw ZipError.corrupt("diretório central") }

        var p = cdOffset
        for _ in 0..<count {
            guard contains(p, 46), try u32(p) == 0x0201_4b50 else { throw ZipError.corrupt("diretório central") }
            let method = UInt16(try u16(p + 10))
            var csize = try u32(p + 20)
            var usize = try u32(p + 24)
            let nameLen = try u16(p + 28), extraLen = try u16(p + 30), commentLen = try u16(p + 32)
            var offset = try u32(p + 42)
            let recordLen = 46 + nameLen + extraLen + commentLen
            guard contains(p, recordLen) else { throw ZipError.corrupt("entrada do diretório central") }

            let nameStart = data.startIndex + p + 46
            let name = String(decoding: data[nameStart..<nameStart + nameLen], as: UTF8.self)

            // Campo extra Zip64
            var e = p + 46 + nameLen
            let eEnd = e + extraLen
            while e + 4 <= eEnd {
                let id = try u16(e), sz = try u16(e + 2)
                guard e + 4 + sz <= eEnd else { throw ZipError.corrupt("campo extra Zip64") }
                if id == 0x0001 {
                    var q = e + 4
                    let qEnd = e + 4 + sz
                    if usize == 0xFFFF_FFFF {
                        guard q + 8 <= qEnd else { throw ZipError.corrupt("campo extra Zip64") }
                        usize = try u64(q); q += 8
                    }
                    if csize == 0xFFFF_FFFF {
                        guard q + 8 <= qEnd else { throw ZipError.corrupt("campo extra Zip64") }
                        csize = try u64(q); q += 8
                    }
                    if offset == 0xFFFF_FFFF {
                        guard q + 8 <= qEnd else { throw ZipError.corrupt("campo extra Zip64") }
                        offset = try u64(q); q += 8
                    }
                }
                e += 4 + sz
            }

            guard csize >= 0, usize >= 0, offset >= 0 else { throw ZipError.corrupt("tamanhos da entrada") }
            guard usize <= Self.maxUncompressedSize else {
                throw ZipError.corrupt("tamanho descompactado excessivo em \(name)")
            }
            // Razão absurda: cabeçalho mente sobre o tamanho descompactado.
            if csize > 0, usize / max(csize, 1) > 1_000, usize > 64 * 1_024 * 1_024 {
                throw ZipError.corrupt("tamanho descompactado excessivo em \(name)")
            }

            let entry = Entry(name: name, method: method, compressedSize: csize,
                              uncompressedSize: usize, localHeaderOffset: offset)
            entries[name] = entry
            lowercased[name.lowercased()] = name
            p += recordLen
        }
    }

    /// Normaliza caminhos no estilo "/3D/3dmodel.model" e procura sem diferenciar maiúsculas.
    func entry(named path: String) -> Entry? {
        var name = path
        while name.hasPrefix("/") { name.removeFirst() }
        if let e = entries[name] { return e }
        if let real = lowercased[name.lowercased()] { return entries[real] }
        if let decoded = name.removingPercentEncoding, decoded != name {
            return entry(named: decoded)
        }
        return nil
    }

    func contains(_ path: String) -> Bool { entry(named: path) != nil }

    func read(_ path: String) throws -> Data? {
        guard let e = entry(named: path) else { return nil }
        let lh = e.localHeaderOffset
        guard contains(lh, 30), try u32(lh) == 0x0403_4b50 else { throw ZipError.corrupt("cabeçalho local de \(e.name)") }
        let nameLen = try u16(lh + 26), extraLen = try u16(lh + 28)
        guard lh <= data.count - 30 else { throw ZipError.corrupt("cabeçalho local de \(e.name)") }
        let start = lh + 30 + nameLen + extraLen
        guard contains(start, e.compressedSize) else { throw ZipError.corrupt("tamanho de \(e.name)") }
        let src = data.subdata(in: data.startIndex + start ..< data.startIndex + start + e.compressedSize)

        switch e.method {
        case 0:
            return src
        case 8:
            if e.uncompressedSize == 0 { return Data() }
            guard e.uncompressedSize <= Self.maxUncompressedSize else {
                throw ZipError.corrupt("tamanho descompactado excessivo em \(e.name)")
            }
            var out = Data(count: e.uncompressedSize)
            let written = out.withUnsafeMutableBytes { dst -> Int in
                src.withUnsafeBytes { s in
                    guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress,
                          let srcBase = s.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(dstBase, e.uncompressedSize,
                                                     srcBase, e.compressedSize,
                                                     nil, COMPRESSION_ZLIB)
                }
            }
            guard written == e.uncompressedSize else { throw ZipError.corrupt("falha ao descompactar \(e.name)") }
            return out
        default:
            throw ZipError.unsupported(e.method)
        }
    }
}
