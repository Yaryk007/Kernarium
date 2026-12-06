// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Some system-as-root GSIs carry product and system_ext inside /system.
/// Read their short root symlinks before deciding which stock mounts to keep.
/// Unrecognized ext4 layouts retain the stock mounts.
public func embeddedAndroidPartitions(in file: FileHandle, start: UInt64, length: UInt64) throws -> [String] {
    func read(_ offset: UInt64, _ count: Int) throws -> Data? {
        guard offset <= length, UInt64(count) <= length - offset, offset <= UInt64.max - start else { return nil }
        try file.seek(toOffset: start + offset)
        let data = try file.read(upToCount: count)
        return data?.count == count ? data : nil
    }
    func number(_ bytes: Data, _ offset: Int, _ count: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<count { value |= UInt64(bytes[offset + i]) << (8 * i) }
        return value
    }
    guard let sb = try read(1024, 1024), number(sb, 56, 2) == 0xef53 else { return [] }
    let shift = number(sb, 24, 4)
    guard shift <= 6 else { return [] }
    let block: UInt64 = 1024 << shift
    let inodeSize = Int(number(sb, 88, 2))
    let perGroup = number(sb, 40, 4)
    let first = number(sb, 20, 4)
    let wide = number(sb, 96, 4) & 0x80 != 0
    let descriptorSize = wide ? number(sb, 254, 2) : 32
    guard first <= 1, perGroup > 0, (128...Int(block)).contains(inodeSize),
          descriptorSize >= (wide ? 64 : 32), descriptorSize <= block else { return [] }

    func inode(_ id: UInt64) throws -> Data? {
        guard id > 0, id <= number(sb, 0, 4) else { return nil }
        let group = (id - 1) / perGroup
        let descriptor = (first + 1) * block + group * descriptorSize
        guard let desc = try read(descriptor, wide ? 64 : 32) else { return nil }
        let table = number(desc, 8, 4) | (wide ? number(desc, 40, 4) << 32 : 0)
        let inside = (id - 1) % perGroup * UInt64(inodeSize)
        guard inside <= length, table <= (length - inside) / block else { return nil }
        return try read(table * block + inside, inodeSize)
    }
    guard let root = try inode(2), number(root, 0, 2) & 0xf000 == 0x4000,
          number(root, 32, 4) & 0x80000 != 0, number(root, 40, 2) == 0xf30a,
          number(root, 46, 2) == 0, number(root, 42, 2) > 0,
          number(root, 52, 4) == 0, number(root, 56, 2) > 0 else { return [] }
    // The small root of a system image fits in its first directory block.
    let physical = number(root, 60, 4) | (number(root, 58, 2) << 32)
    guard physical < length / block, let dir = try read(physical * block, Int(block)) else { return [] }
    var found: [String] = []
    var pos = 0
    while pos + 8 <= dir.count {
        let size = Int(number(dir, pos + 4, 2))
        let nameSize = Int(dir[pos + 6])
        guard size >= 8 + nameSize, size >= 8, size % 4 == 0, size <= dir.count - pos else { return [] }
        if dir[pos + 7] == 7 {
            let name = String(decoding: dir[pos+8..<pos+8+nameSize], as: UTF8.self)
            if ["product", "system_ext"].contains(name),
               let link = try inode(number(dir, pos, 4)), number(link, 0, 2) & 0xf000 == 0xa000 {
                let targetSize = Int(number(link, 4, 4))
                if targetSize <= 60 {
                    let target = String(decoding: link[40..<40+targetSize], as: UTF8.self)
                    if target == "/system/\(name)" || target == "system/\(name)" { found.append(name) }
                }
            }
        }
        pos += size
    }
    return found
}
