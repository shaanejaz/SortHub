import AppKit
import SwiftUI

// Draws the install steps: the background of the disk image's window, and the
// picture in README.md. Usage: install-guide <logo.png> <output folder>

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

let logo = NSImage(contentsOfFile: CommandLine.arguments[1])!
let output = URL(filePath: CommandLine.arguments[2], directoryHint: .isDirectory)

private let ink = Color(hex: 0x262626)

/// Drawn after the windows macOS 15 shows, so people recognize them. The blue
/// button is the wrong one in both alerts, which is what the marks are for.
struct MacButton: View {
    enum Mark { case none, press, avoid }
    let title: String
    var isBlue = false
    var mark = Mark.none
    var height: CGFloat = 22

    var body: some View {
        Text(title)
            .font(.system(size: 10.5))
            .foregroundStyle(isBlue ? .white : ink)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(isBlue ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x4B93FA), Color(hex: 0x2F74F2)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color(hex: 0xCFCECD)),
                        in: .rect(cornerRadius: 5.5))
            .overlay { if mark == .press { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x12B35A), lineWidth: 3).padding(-4) } }
            .overlay(alignment: .topTrailing) {
                if mark != .none {
                    Image(systemName: mark == .press ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white, mark == .press ? Color(hex: 0x12B35A) : Color(hex: 0xE5352B))
                        .background(.white, in: .circle.inset(by: 2))
                        .offset(x: 9, y: -9)
                }
            }
            .zIndex(mark == .press ? 1 : 0)
    }
}

/// The house with a lock dial that macOS puts on these alerts.
struct GatekeeperIcon: View {
    var body: some View {
        ZStack {
            Image(systemName: "house.fill")
                .font(.system(size: 39))
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xC9D3DB), Color(hex: 0x8796A1)], startPoint: .top, endPoint: .bottom))
            Circle().fill(Color(hex: 0x23282D)).frame(width: 22, height: 22).offset(y: 5)
            Circle().fill(LinearGradient(colors: [Color(hex: 0xE4E9ED), Color(hex: 0x77838C)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 12, height: 12).offset(y: 5)
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 21))
                .foregroundStyle(.white, Color(hex: 0xF2B01E))
                .offset(x: 15, y: 14)
        }
        .frame(height: 46)
    }
}

struct MacAlert<Buttons: View>: View {
    let title: String
    let message: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            GatekeeperIcon().padding(.top, 16)
            Text(title).font(.system(size: 11, weight: .bold)).padding(.top, 11)
            Text(message)
                .font(.system(size: 9.2))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            buttons.padding(.top, 13)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: 212)
        .background(Color(hex: 0xE6E5E4), in: .rect(cornerRadius: 9))
        .overlay(alignment: .topTrailing) {
            Text("?").font(.system(size: 10, weight: .semibold)).foregroundStyle(ink).frame(width: 16, height: 16).background(Color(hex: 0xCFCECD), in: .circle).padding(10)
        }
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.2), lineWidth: 0.5) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 12, y: 7)
    }
}

/// System Settings, with just enough around the button to find it.
struct SettingsWindow: View {
    private static let rows: [(String, String, UInt32)] = [
        ("Notifications", "bell.badge.fill", 0xF0473C), ("Sound", "speaker.wave.2.fill", 0xF0417B), ("Focus", "moon.fill", 0x5E5CDE),
        ("Screen Time", "hourglass", 0x5E5CDE), ("Lock Screen", "lock.fill", 0x1C1C1E), ("Privacy & Security", "hand.raised.fill", 0x2F7CF6),
        ("Login Password", "lock.fill", 0x8E8E93), ("Users & Groups", "person.2.fill", 0x2F7CF6),
    ]

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 8, height: 8) } }
                    .padding(.leading, 4)
                    .padding(.bottom, 8)
                ForEach(Self.rows, id: \.0) { name, symbol, color in
                    let isSelected = name == "Privacy & Security"
                    HStack(spacing: 5) {
                        Image(systemName: symbol).font(.system(size: 7, weight: .semibold)).foregroundStyle(.white).frame(width: 14, height: 14).background(Color(hex: color), in: .rect(cornerRadius: 3.5))
                        Text(name).font(.system(size: 8.8)).foregroundStyle(isSelected ? .white : ink).fixedSize()
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 20)
                    .background(isSelected ? Color(hex: 0x2F7CF6) : .clear, in: .rect(cornerRadius: 5))
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(width: 136)
            .background(Color(hex: 0xDAD9D8))
            VStack(alignment: .leading, spacing: 8) {
                Label("Privacy & Security", systemImage: "chevron.left").font(.system(size: 10.5, weight: .bold)).padding(.bottom, 8)
                Text("Security").font(.system(size: 9.5, weight: .bold)).padding(.leading, 2)
                HStack(spacing: 4) {
                    Text("Allow applications from").lineLimit(1)
                    Spacer(minLength: 2)
                    Text("App Store & Known…").lineLimit(1).foregroundStyle(ink.opacity(0.75))
                }
                .font(.system(size: 8.2))
                .padding(8)
                .background(.white.opacity(0.65), in: .rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text("“SortHub” was blocked to protect your Mac.").font(.system(size: 9.2)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text("Open Anyway")
                            .font(.system(size: 9.2))
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background { RoundedRectangle(cornerRadius: 5).fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5) }
                            .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0x12B35A), lineWidth: 3).padding(-4) }
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.white, Color(hex: 0x12B35A)).offset(x: 10, y: -11)
                            }
                            .fixedSize()
                    }
                    Text("Apple could not verify “SortHub” is free of malware that may harm your Mac or compromise your privacy.")
                        .font(.system(size: 7.4)).foregroundStyle(ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                .padding(.leading, 8)
                .padding(.trailing, 13)
                .background(.white.opacity(0.65), in: .rect(cornerRadius: 6))
                Spacer(minLength: 0)
            }
            .padding(11)
            .background(Color(hex: 0xECEBEA))
        }
        .foregroundStyle(ink)
        .frame(width: 366, height: 226)
        .clipShape(.rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.2), lineWidth: 0.5) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.45), radius: 12, y: 7)
    }
}

struct Step<Picture: View>: View {
    let number: Int
    let title: String
    let detail: String
    var width: CGFloat = 212
    @ViewBuilder let picture: Picture
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(number)").font(.system(size: 13, weight: .bold)).frame(width: 23, height: 23).background(Color(hex: 0x8B6BFF), in: .circle)
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 34, alignment: .top)
                .padding(.top, 6)
            picture.padding(.top, 10)
        }
        .frame(width: width)
    }
}

/// What to do about the warning, with each window as it looks.
struct FirstOpening: View {
    let start: Int
    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            Step(number: start, title: "Open it, click Done", detail: "Not the blue button. It deletes SortHub.") {
                MacAlert(title: "“SortHub” Not Opened", message: "Apple could not verify “SortHub” is free of malware that may harm your Mac or compromise your privacy.") {
                    HStack(spacing: 8) {
                        MacButton(title: "Done", mark: .press)
                        MacButton(title: "Move to Bin", isBlue: true, mark: .avoid)
                    }
                }
            }
            Step(number: start + 1, title: "Open System Settings", detail: "Choose Privacy & Security, scroll down to Security, and click Open Anyway.", width: 366) { SettingsWindow() }
            Step(number: start + 2, title: "Click Open Anyway", detail: "Then confirm with your password or Touch ID.") {
                MacAlert(title: "Open “SortHub”?", message: "Apple is not able to verify that it is free from malware that could harm your Mac or compromise your privacy. Don’t open this unless you are certain it is from a trustworthy source.") {
                    VStack(spacing: 6) {
                        MacButton(title: "Move to Bin", isBlue: true, mark: .avoid)
                        MacButton(title: "Open Anyway", mark: .press)
                        MacButton(title: "Done")
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }
}

struct Backdrop: View {
    var body: some View {
        GeometryReader { proxy in
            let reach = max(proxy.size.width, proxy.size.height)
            ZStack {
                Color(hex: 0x150C33)
                RadialGradient(colors: [Color(hex: 0x4A28C9).opacity(0.9), .clear], center: .init(x: 0.3, y: -0.05), startRadius: 0, endRadius: reach * 0.8)
                RadialGradient(colors: [Color(hex: 0x1C4FD6).opacity(0.75), .clear], center: .init(x: 0.05, y: 1.1), startRadius: 0, endRadius: reach * 0.6)
                RadialGradient(colors: [Color(hex: 0xB02E8F).opacity(0.75), .clear], center: .init(x: 1.05, y: 0.8), startRadius: 0, endRadius: reach * 0.65)
            }
        }
    }
}

/// Finder draws the two icons and their names on top of this, at the
/// positions set in make-dmg.sh.
struct DiskWindow: View {
    static let size = CGSize(width: 920, height: 640)
    var body: some View {
        ZStack(alignment: .top) {
            Backdrop()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("1").font(.system(size: 13, weight: .bold)).frame(width: 23, height: 23).background(Color(hex: 0x8B6BFF), in: .circle)
                    Text("Drag SortHub into Applications").font(.system(size: 18, weight: .bold))
                }
                .padding(.top, 20)
                // Finder writes names in black or white, depending on the
                // Mac. This purple is readable behind both.
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color(hex: 0x7C64D8))
                    .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.35)) }
                    .overlay { Image(systemName: "arrow.right").font(.system(size: 42, weight: .bold)).offset(y: -8) }
                    .frame(width: 520, height: 152)
                    .padding(.top, 12)
                Text("The first time, macOS stops it. This is how to let it open:").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).padding(.top, 16)
                FirstOpening(start: 2).padding(.top, 14)
                Text("Keep this window open until SortHub starts. The button may say Move to Trash. On macOS 14, right-click SortHub and choose Open.")
                    .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.88)).padding(.top, 16)
            }
            .foregroundStyle(.white)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

struct ReadmePicture: View {
    var body: some View {
        FirstOpening(start: 1)
            .padding(.horizontal, 24)
            .padding(.vertical, 26)
            .background { Backdrop() }
            .clipShape(.rect(cornerRadius: 22))
    }
}

@MainActor func save(_ view: some View, _ name: String, scale: CGFloat) throws {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
    renderer.scale = scale
    let bitmap = NSBitmapImageRep(cgImage: renderer.cgImage!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
}

try save(DiskWindow(), "background.png", scale: 1)
try save(DiskWindow(), "background@2x.png", scale: 2)
try save(ReadmePicture(), "install.png", scale: 2)
