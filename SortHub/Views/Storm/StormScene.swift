import CoreGraphics
import simd

/// Where the storm and the folders around it sit. Shared by the folders, which
/// SwiftUI draws, and by the papers flying into them, which Metal draws.
struct StormLayout: Sendable, Equatable {
    static let maxFolders = 12
    /// Kept free below the folders for the progress text.
    static let footer: CGFloat = 196
    static let labelHeight: CGFloat = 24

    let size: CGSize
    /// The folder artwork, without its label.
    private(set) var folders: [CGRect] = []
    /// The point the funnel touches down on.
    private(set) var base: CGPoint
    private(set) var height: CGFloat
    private(set) var topRadius: CGFloat
    let baseRadius: CGFloat = 30
    /// Papers fade out below this line, so they never cross the text.
    private(set) var textTop: CGFloat

    init(size: CGSize, folderCount: Int) {
        self.size = size
        let count = min(folderCount, Self.maxFolders)
        // Many folders stand in two rows, the back one split around the storm.
        let front = count > 7 ? (count + 1) / 2 : count
        let back = count - front
        let width = max(size.width, 1) - 56
        let bottom = size.height - Self.footer
        let folderWidth = min(116, width / CGFloat(max(front, 1)) - 14)
        let folderHeight = folderWidth * 0.74
        let top = bottom - Self.labelHeight - folderHeight
        textTop = bottom

        for index in 0..<front {
            let slot = CGFloat(index) - CGFloat(front - 1) / 2
            let step = min(width / CGFloat(max(front, 1)), 142)
            // A gentle arc: the outer folders stand a little further back.
            let lift = front > 1 ? pow(abs(slot) / (CGFloat(front) / 2), 2) * 12 : 0
            folders.append(CGRect(x: size.width / 2 + slot * step - folderWidth / 2, y: top - lift, width: folderWidth, height: folderHeight))
        }
        if back > 0 {
            let gap: CGFloat = 190, left = (back + 1) / 2
            let room = (width - gap) / 2
            let step = min(room / CGFloat(left), 124), smaller = min(folderWidth * 0.9, step - 12)
            for index in 0..<back {
                let isLeft = index < left
                let place = CGFloat(isLeft ? left - 1 - index : index - left) + 0.5
                let x = size.width / 2 + (isLeft ? -1 : 1) * (gap / 2 + place * step)
                folders.append(CGRect(x: x - smaller / 2, y: top - 20 - Self.labelHeight - smaller * 0.74, width: smaller, height: smaller * 0.74))
            }
        }
        base = CGPoint(x: size.width / 2, y: count > 0 ? top + 6 : bottom - 20)
        height = max(base.y - 26, 60)
        topRadius = min(size.width * 0.34, height * 0.72, 300)
    }

    func radius(_ h: Float) -> Float {
        Float(baseRadius) + Float(topRadius - baseRadius) * powf(max(h, 0), 1.3)
    }
}

/// One textured or glowing rectangle. Must match `Sprite` in the shader.
struct StormSprite {
    var center: SIMD2<Float>
    var axisX: SIMD2<Float>
    var axisY: SIMD2<Float>
    var color: SIMD4<Float>
    /// Below zero for a glow, otherwise the paper's picture.
    var art: Float
    var depth: Float
}

/// Works out where every paper and speck of dust is at a given moment. It
/// depends on nothing but the time, so a late frame never makes anything jump.
struct StormScene: Sendable {
    enum Motion: Sendable { case sort, undo, gather }

    struct Flyer: Sendable, Equatable { var target: Int; var art: Int }

    /// How long the papers still in the air take to reach their folders.
    static let settling: Float = 1.15

    var layout: StormLayout
    var motion = Motion.sort
    var flyers: [Flyer] = []
    /// One per folder. A gathering storm has none.
    var tints: [SIMD3<Float>] = []

    /// Papers in proportion to what each folder receives, using square roots
    /// so that small folders get some too.
    static func flyers(count: Int, folders: [(files: Int, art: [Int])]) -> [Flyer] {
        let shares = folders.map { Double(max($0.files, 0)).squareRoot() }
        let total = shares.reduce(0, +)
        guard total > 0 else { return [] }
        return (0..<count).map { index in
            // Golden-ratio steps mix the folders evenly.
            var point = ((Double(index) + 0.5) * 0.618034).truncatingRemainder(dividingBy: 1) * total
            let target = shares.firstIndex { point -= $0; return point < 0 } ?? shares.lastIndex { $0 > 0 }!
            let art = folders[target].art
            return Flyer(target: target, art: art.isEmpty ? 0 : art[index % art.count])
        }
    }

    // MARK: Building a frame

    struct Frame {
        var behind: [StormSprite] = []
        var front: [StormSprite] = []
        var strength: Float = 0
        var flash: Float = 0
    }

    /// `settledFrom` is when the work ended and no new papers take off.
    func frame(at time: Float, settledFrom: Float? = nil) -> Frame {
        var frame = Frame()
        let after = settledFrom.map { max(time - $0, 0) } ?? 0
        frame.strength = smooth(0, 0.8, time) * (1 - smooth(0.25, Self.settling * 0.95, after))
        frame.flash = flash(time) * frame.strength
        if motion == .gather {
            gather(time, &frame)
        } else {
            papers(time, settledFrom, after, &frame)
            dust(time, &frame)
        }
        frame.behind.sort { $0.depth < $1.depth }
        frame.front.sort { $0.depth < $1.depth }
        return frame
    }

    /// Soft light inside the cloud, never more than about once a second.
    private func flash(_ time: Float) -> Float {
        let beat = (time / 1.35).rounded(.down)
        let local = time - beat * 1.35 - random(Int(beat), 0, 91) * 0.5
        guard local > 0 else { return 0 }
        return min(local / 0.05, 1) * exp(-local * 6) * (0.45 + 0.55 * random(Int(beat), 0, 92))
    }

    func sway(_ h: Float, _ time: Float) -> Float {
        (sinf(time * 1.3 + h * 2.6) * 20 + sinf(time * 2.1 - h * 4.1) * 8) * h
    }

    // MARK: Papers

    private func papers(_ time: Float, _ settledFrom: Float?, _ after: Float, _ frame: inout Frame) {
        var energy = [Float](repeating: 0, count: tints.count)
        for (index, flyer) in flyers.enumerated() where flyer.target < layout.folders.count {
            let life = 2.6 + 1.1 * random(index, 0, 1)
            let birth = 1.1 * Float(index) / Float(max(flyers.count, 1))
            let moment = (settledFrom.map { min(time, $0) } ?? time) - birth
            guard moment >= 0 else { continue }
            let lap = Int(moment / life)
            var u = moment / life - Float(lap)
            var fade: Float = 1
            if let settledFrom, time > settledFrom {
                // Carries on at its own speed, then hurries to land in time.
                if u < 0.08 { fade = 1 - smooth(0, 0.3, after) }
                let length = Self.settling * (0.72 + 0.26 * random(index, lap, 2))
                let part = min(after / length, 1), speed = length / life
                u = min(u + speed * part + max(1 - u - speed, 0) * part * part, 1)
            }
            // Papers that have just landed light their folder up for a moment.
            let landing = motion == .undo ? 1 - u : u
            if motion == .sort {
                energy[flyer.target] += smooth(0.90, 0.99, landing) + (lap > 0 ? 1 - smooth(0, 0.12, landing) : 0)
            } else {
                energy[flyer.target] += smooth(0.80, 1, landing)
            }
            let now = place(index, lap, landing, time, flyer)
            let alpha = smooth(0, 0.07, landing) * (1 - smooth(0.965, 1, landing)) * fade * aboveText(now.center.y)
            guard alpha > 0.004 else { continue }

            let cosRoll = cosf(now.roll), sinRoll = sinf(now.roll)
            let turn = cosf(now.yaw)
            let half = now.width / 2 * Float(1 + PaperArt.margin * 2)
            let tall = now.width / 2 * Float(Paper.aspect + PaperArt.margin * 2)
            let wide = half * (abs(turn) < 0.14 ? (turn < 0 ? -0.14 : 0.14) : turn)
            // Papers at the back of the storm sit in its shadow.
            let light = (0.66 + 0.34 * abs(turn)) * (0.80 + 0.20 * smooth(-200, 120, now.depth))
            let sprite = StormSprite(center: now.center, axisX: SIMD2(cosRoll, sinRoll) * wide, axisY: SIMD2(-sinRoll, cosRoll) * tall,
                                     color: SIMD4(light, light, light, alpha), art: Float(flyer.art), depth: now.depth)
            if now.depth < 0 { frame.behind.append(sprite) } else { frame.front.append(sprite) }

            // A colored streak follows each paper thrown out of the storm.
            if now.thrown > 0.02, now.thrown < 0.995 {
                let was = place(index, lap, max(landing - 0.035, 0), time, flyer)
                let glow = sinf(now.thrown * .pi) * 0.6 * alpha
                frame.front.append(streak(from: was.center, to: now.center, width: now.width * 0.34, reach: 1.5, color: tints[flyer.target] * glow, depth: now.depth - 1))
            }
        }
        for (index, amount) in energy.enumerated() {
            let folder = layout.folders[index]
            let level = (1 - exp(-amount * 0.55)) * (1 - smooth(Self.settling * 0.98, Self.settling * 1.3, after))
            guard level > 0.01 else { continue }
            let center = SIMD2(Float(folder.midX), Float(folder.minY + folder.height * 0.3)), width = Float(folder.width)
            frame.behind.append(StormSprite(center: center, axisX: SIMD2(width * 0.95, 0), axisY: SIMD2(0, width * 0.72),
                                            color: SIMD4(tints[index] * level * 0.85 + level * 0.10, 0), art: -1, depth: -10_000))
        }
    }

    struct Place { var center: SIMD2<Float>; var depth: Float; var width: Float; var roll: Float; var yaw: Float; var thrown: Float }

    /// `u` runs from 0, far outside the storm, to 1, inside the folder.
    func place(_ index: Int, _ lap: Int, _ u: Float, _ time: Float, _ flyer: Flyer) -> Place {
        func random(_ salt: Int) -> Float { self.random(index, lap, salt) }
        let pulledIn = 1 - powf(1 - min(u / 0.30, 1), 3)
        let lift = mix(0.02 + 0.62 * random(10), 0.42 + 0.60 * random(11), smooth(0.04, 0.80, u))
        let angle = 2 * .pi * (random(12) + (1.9 + 0.9 * random(13)) * (u * 0.75 + u * u * 0.25))
        // Wide orbits are kept within bounds, or papers would move too fast to follow.
        let orbitRadius = min(layout.radius(lift) * (0.80 + 0.95 * random(14)), Float(layout.topRadius) * 1.12)
        let reach = orbitRadius * mix(1.45, 1, pulledIn) + 80 * (1 - pulledIn)
        let depth = sinf(angle) * reach
        let perspective = 900 / (900 - min(depth, 260))
        let orbit = SIMD2(Float(layout.base.x) + sway(lift, time) + cosf(angle) * reach * perspective,
                          Float(layout.base.y) - lift * Float(layout.height) + depth * 0.22 * perspective)

        let folder = layout.folders[flyer.target]
        let raw = min(max((u - 0.62) / 0.38, 0), 1)
        let thrown = raw * raw * raw * (raw * (raw * 6 - 15) + 10)
        // Comes down into the folder from above, not from the side.
        let mouth = SIMD2(Float(folder.midX) + (random(15) - 0.5) * Float(folder.width) * 0.44,
                          Float(folder.minY) + Float(folder.height) * 0.42 - 190 * powf(1 - raw, 1.5))
        let loose = 1 - thrown
        return Place(center: mix(orbit, mouth, thrown), depth: mix(depth, 60, thrown),
                     width: mix((19 + 19 * random(16)) * perspective, Float(folder.width) * 0.34, thrown),
                     roll: ((random(17) - 0.5) * 2.4 + (random(18) - 0.5) * 12 * u) * loose,
                     yaw: (random(19) * 2 * .pi + (5 + 7 * random(20)) * u) * loose, thrown: thrown)
    }

    // MARK: Dust

    private static let dustCount = 300
    private static let cloud: [SIMD3<Float>] = [SIMD3(0.36, 0.78, 1), SIMD3(0.55, 0.42, 1), SIMD3(1, 0.42, 0.77)]

    /// Specks stretched along their path, which the eye reads as wind.
    private func dust(_ time: Float, _ frame: inout Frame) {
        for index in 0..<Self.dustCount {
            let life = 1.3 + 1.2 * random(index, 0, 50)
            let moment = time + life * random(index, 0, 51)
            let lap = Int(moment / life), u = moment / life - Float(lap)
            let low = random(index, lap, 52) * 0.75, reach = 0.55 + 1.15 * random(index, lap, 53), start = random(index, lap, 54)
            func spot(_ u: Float, _ time: Float) -> (SIMD2<Float>, Float) {
                let h = low + u * 0.35
                let angle = 2 * .pi * (start + u * (1.1 + 0.6 * (1 - low)) * (motion == .undo ? -1 : 1))
                let radius = layout.radius(h) * reach, depth = sinf(angle) * radius, perspective = 900 / (900 - min(depth, 260))
                return (SIMD2(Float(layout.base.x) + sway(h, time) + cosf(angle) * radius * perspective,
                              Float(layout.base.y) - h * Float(layout.height) + depth * 0.22 * perspective), depth)
            }
            let (now, depth) = spot(u, time), (was, _) = spot(u - 0.028 / life * 1.6, time - 0.028)
            let alpha = sinf(u * .pi) * frame.strength * (0.34 + 0.46 * smooth(-200, 200, depth)) * aboveText(now.y)
            let shade = Self.cloud[index % 3] * 0.65 + 0.35
            let sprite = streak(from: was, to: now, width: 1.6 + 1.8 * random(index, 0, 55), reach: 1, color: shade * alpha, depth: depth)
            if depth < 0 { frame.behind.append(sprite) } else { frame.front.append(sprite) }
        }
    }

    private func streak(from: SIMD2<Float>, to: SIMD2<Float>, width: Float, reach: Float, color: SIMD3<Float>, depth: Float) -> StormSprite {
        let path = to - from, length = simd_length(path)
        let along = length > 0.001 ? path / length : SIMD2(1, 0)
        let half = max(length * reach * 0.5, 0) + width
        return StormSprite(center: to - along * (half - width), axisX: along * half, axisY: SIMD2(-along.y, along.x) * width, color: SIMD4(color, 0), art: -1, depth: depth)
    }

    // MARK: Gathering, while scanning

    /// Papers spiraling into the ring in the middle of the view. `flyers`
    /// holds the kinds found so far.
    private func gather(_ time: Float, _ frame: inout Frame) {
        guard !flyers.isEmpty else { return }
        let center = SIMD2(Float(layout.size.width / 2), Float(layout.size.height / 2))
        let count = 64
        for index in 0..<count {
            let life = 1.5 + 0.8 * random(index, 0, 70)
            let moment = time - 0.5 * Float(index) / Float(count)
            guard moment >= 0 else { continue }
            let lap = Int(moment / life), u = moment / life - Float(lap)
            let start = random(index, lap, 71), far = 300 + 170 * random(index, lap, 72)
            func spot(_ u: Float) -> SIMD2<Float> {
                let angle = 2 * .pi * (start + 0.85 * u * (0.5 + 0.5 * u)), reach = mix(far, 92, u * (0.45 + 0.55 * u))
                return center + SIMD2(cosf(angle) * reach * 1.12, sinf(angle) * reach * 0.92)
            }
            let now = spot(u), was = spot(u - 0.03)
            let alpha = smooth(0, 0.22, u) * (1 - smooth(0.93, 1, u)) * (1 - smooth(center.y + 105, center.y + 140, now.y))
            guard alpha > 0.004 else { continue }
            let width = mix(46, 24, u) * (0.8 + 0.4 * random(index, lap, 73))
            let roll = (random(index, lap, 74) - 0.5) * 2 + (random(index, lap, 75) - 0.5) * 7 * u
            let turn = cosf(random(index, lap, 76) * 6 + 5 * u), wide = abs(turn) < 0.2 ? 0.2 : turn
            let light = 0.7 + 0.3 * abs(turn)
            frame.front.append(StormSprite(center: now, axisX: SIMD2(cosf(roll), sinf(roll)) * width / 2 * Float(1 + PaperArt.margin * 2) * wide,
                                           axisY: SIMD2(-sinf(roll), cosf(roll)) * width / 2 * Float(Paper.aspect + PaperArt.margin * 2),
                                           color: SIMD4(light, light, light, alpha), art: Float(flyers[(index + lap) % flyers.count].art), depth: u))
            frame.behind.append(streak(from: was, to: now, width: width * 0.22, reach: 2.2, color: Self.cloud[index % 3] * alpha * 0.3, depth: 0))
        }
    }

    // MARK: Small helpers

    private func aboveText(_ y: Float) -> Float { 1 - smooth(Float(layout.textTop) - 26, Float(layout.textTop) + 4, y) }

    /// The same number every time for the same paper, lap and use.
    private func random(_ index: Int, _ lap: Int, _ salt: Int) -> Float {
        var x = UInt64(truncatingIfNeeded: index &* 73_856_093 ^ lap &* 19_349_663 ^ salt &* 83_492_791) &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return Float((x ^ (x >> 31)) >> 40) / Float(1 << 24)
    }
}

private func smooth(_ from: Float, _ to: Float, _ x: Float) -> Float {
    let t = min(max((x - from) / (to - from), 0), 1)
    return t * t * (3 - 2 * t)
}
private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func mix(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> { a + (b - a) * t }
