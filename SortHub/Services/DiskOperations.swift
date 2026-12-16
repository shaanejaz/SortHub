import Foundation

/// The few low-level operations that change the disk, kept in one place.
enum DiskOperations {
    struct Info {
        let inode: UInt64
        let isFile: Bool
        let isFolder: Bool
        let isLocked: Bool
    }

    /// Looks at an item without following links.
    static func info(_ path: String) -> Info? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let type = info.st_mode & S_IFMT
        return Info(inode: info.st_ino, isFile: type == S_IFREG, isFolder: type == S_IFDIR,
                    isLocked: info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0)
    }

    /// Moves a file, failing if anything already has the new name. The system
    /// checks and renames in one step, which `FileManager.moveItem` doesn't, so
    /// a file appearing at the last moment can't be overwritten.
    static func move(_ source: String, to destination: String) throws(MoveProblem) {
        if renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 { return }
        switch errno {
        case EEXIST, ENOTEMPTY: throw .nameTaken
        case ENOENT: throw .missing
        case EROFS: throw .readOnly
        case EPERM, EACCES: throw info(source)?.isLocked == true ? .locked : .permission
        case ENOTSUP, EINVAL:
            // Some USB and network disks can't do it in one step.
            guard info(destination) == nil else { throw .nameTaken }
            do { try FileManager.default.moveItem(atPath: source, toPath: destination) } catch {
                throw (error as? CocoaError)?.code == .fileWriteFileExists ? .nameTaken : .other
            }
        default: throw .other
        }
    }

    /// Moves a file, adding a number to its name if needed. `willUse` runs
    /// before each new name is tried. Returns the name used.
    static func moveNumbering(_ source: String, toFolder folder: String, name: String, willUse: (String) throws -> Void) throws -> String {
        var candidate = name
        var number = 2
        while true {
            do {
                try move(source, to: folder + "/" + candidate)
                return candidate
            } catch MoveProblem.nameTaken {
                guard number < 100_000 else { throw MoveProblem.nameTaken }
                // Skip names that are clearly taken without logging each one.
                repeat {
                    candidate = ConflictNamer.numbered(name, number)
                    number += 1
                } while info(folder + "/" + candidate) != nil && number < 100_000
                try willUse(candidate)
            }
        }
    }

    /// Puts back the Date Added that moving resets. Not every disk keeps one,
    /// so this is best effort.
    static func setDateAdded(_ date: Date, _ path: String) {
        var attributes = attrlist()
        attributes.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        let seconds = date.timeIntervalSince1970
        var value = timespec(tv_sec: Int(seconds.rounded(.down)), tv_nsec: Int((seconds - seconds.rounded(.down)) * 1_000_000_000))
        _ = setattrlist(path, &attributes, &value, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW))
    }

    /// Creates `path` inside `root`, reporting each folder that had to be made.
    /// Refuses to go through anything that isn't a real folder, so a link can't
    /// lead files somewhere else.
    static func makeFolder(_ path: String, in root: String, created: (String) throws -> Void) throws {
        var relative = ""
        for part in path.split(separator: "/") {
            relative += relative.isEmpty ? String(part) : "/" + part
            let full = root + "/" + relative
            if let info = info(full) {
                guard info.isFolder else { throw MoveProblem.blockedFolder }
                continue
            }
            guard mkdir(full, 0o777) == 0 else {
                switch errno {
                case EEXIST: continue
                case EROFS: throw MoveProblem.readOnly
                case EPERM, EACCES: throw MoveProblem.permission
                default: throw MoveProblem.other
                }
            }
            try created(relative)
        }
    }

    /// The disk's format, such as "apfs".
    static func fileSystem(_ path: String) -> String {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return "" }
        return withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// The names in a folder by file number. Empty if any part of the path is
    /// a link, which could lead outside `root`.
    static func filesByNumber(in folder: String, root: String) -> [UInt64: [String]] {
        var path = root
        for part in folder.split(separator: "/") {
            path += "/" + part
            guard info(path)?.isFolder == true else { return [:] }
        }
        guard let directory = opendir(path) else { return [:] }
        defer { closedir(directory) }
        var files: [UInt64: [String]] = [:]
        while let entry = readdir(directory) {
            guard entry.pointee.d_type == UInt8(DT_REG) else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) } }
            files[entry.pointee.d_ino, default: []].append(name)
        }
        return files
    }

    /// Finder leaves this behind in folders that are otherwise empty.
    private static let finderFile = ".DS_Store"

    /// Whether a folder holds nothing but other empty folders.
    static func isHollow(_ path: String) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return names.allSatisfy { name in
            name == finderFile || (info(path + "/" + name)?.isFolder == true && isHollow(path + "/" + name))
        }
    }

    /// Deletes a folder only if it is empty. `rmdir` itself refuses otherwise.
    static func removeIfEmpty(_ path: String) {
        guard info(path)?.isFolder == true, let names = try? FileManager.default.contentsOfDirectory(atPath: path),
              names.allSatisfy({ $0 == finderFile }) else { return }
        if !names.isEmpty { unlink(path + "/" + finderFile) }
        rmdir(path)
    }
}
