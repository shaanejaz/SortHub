import AppKit
import Metal
import os

/// Draws a storm with Metal. Immutable once made, apart from the buffers that
/// `draw` cycles through, so one can be shared by every storm in turn.
final class StormRenderer: Sendable {
    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let spritePipeline: any MTLRenderPipelineState
    private let funnelPipeline: any MTLRenderPipelineState
    private let sampler: any MTLSamplerState
    // Only ever read once made.
    nonisolated(unsafe) private let papers: any MTLTexture
    nonisolated(unsafe) private let noise: any MTLTexture

    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// Takes a moment to make, so the app prepares it ahead of time. `nil` on a
    /// Mac without Metal, which then shows the folders and progress alone.
    static let shared: StormRenderer? = StormRenderer()

    private struct Uniforms {
        var viewport: SIMD2<Float>
        var base: SIMD2<Float>
        var height: Float
        var baseRadius: Float
        var topRadius: Float
        var time: Float
        var strength: Float
        var flash: Float
        var spin: Float
        var unused: Float = 0
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            // Compiled here instead of by Xcode, whose Metal compiler is a
            // separate download that not everyone building SortHub has.
            let library = try device.makeLibrary(source: stormShader, options: nil)
            func pipeline(_ name: String) throws -> any MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: name + "Vertex")
                descriptor.fragmentFunction = library.makeFunction(name: name + "Fragment")
                let target = descriptor.colorAttachments[0]!
                target.pixelFormat = Self.pixelFormat
                // Colors arrive multiplied by their opacity.
                target.isBlendingEnabled = true
                target.sourceRGBBlendFactor = .one
                target.sourceAlphaBlendFactor = .one
                target.destinationRGBBlendFactor = .oneMinusSourceAlpha
                target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            spritePipeline = try pipeline("sprite")
            funnelPipeline = try pipeline("funnel")
        } catch {
            Logger(subsystem: "app.sorthub.SortHub", category: "Storm").error("No storm: \(error)")
            return nil
        }
        let options = MTLSamplerDescriptor()
        options.minFilter = .linear
        options.magFilter = .linear
        options.mipFilter = .linear
        options.maxAnisotropy = 4
        options.sAddressMode = .repeat
        options.tAddressMode = .repeat
        guard let sampler = device.makeSamplerState(descriptor: options),
              let papers = Self.makePapers(device, queue), let noise = Self.makeNoise(device) else { return nil }
        self.sampler = sampler
        self.papers = papers
        self.noise = noise
    }

    // MARK: Pictures

    private static func makePapers(_ device: any MTLDevice, _ queue: any MTLCommandQueue) -> (any MTLTexture)? {
        let images = FileCategory.allCases.map { PaperArt.draw($0, width: 64, scale: 2, finish: .shadowed) }
        guard let first = images.first ?? nil else { return nil }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = pixelFormat
        descriptor.width = first.width
        descriptor.height = first.height
        descriptor.arrayLength = images.count
        descriptor.mipmapLevelCount = 5
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        for (slice, image) in images.enumerated() {
            guard let image, let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
            texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, slice: slice, withBytes: bytes,
                            bytesPerRow: image.bytesPerRow, bytesPerImage: image.bytesPerRow * image.height)
        }
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { return nil }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        buffer.commit()
        return texture
    }

    /// Cloudy noise that repeats without a seam.
    private static func makeNoise(_ device: any MTLDevice) -> (any MTLTexture)? {
        let side = 256
        var generator = SystemRandomNumberGenerator()
        var sum = [Float](repeating: 0, count: side * side)
        var weight: Float = 0.5
        for cells in [8, 16, 32, 64] {
            let grid = (0..<cells * cells).map { _ in Float.random(in: 0...1, using: &generator) }
            let step = side / cells
            for y in 0..<side {
                for x in 0..<side {
                    var fx = Float(x % step) / Float(step), fy = Float(y % step) / Float(step)
                    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
                    let left = x / step, up = y / step, right = (left + 1) % cells, down = (up + 1) % cells
                    let top = grid[up * cells + left] * (1 - fx) + grid[up * cells + right] * fx
                    let bottom = grid[down * cells + left] * (1 - fx) + grid[down * cells + right] * fx
                    sum[y * side + x] += (top * (1 - fy) + bottom * fy) * weight
                }
            }
            weight /= 2
        }
        let bytes = sum.map { UInt8(min(max($0 / 0.9375, 0), 1) * 255) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: bytes, bytesPerRow: side)
        return texture
    }

    // MARK: Drawing

    /// Encodes one frame. The caller presents and commits it.
    func encode(_ scene: StormScene, at time: Float, settledFrom: Float?, into texture: any MTLTexture) -> (any MTLCommandBuffer)? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let frame = scene.frame(at: time, settledFrom: settledFrom)
        let layout = scene.layout
        var uniforms = Uniforms(viewport: SIMD2(Float(layout.size.width), Float(layout.size.height)), base: SIMD2(Float(layout.base.x), Float(layout.base.y)),
                                height: Float(layout.height), baseRadius: Float(layout.baseRadius), topRadius: Float(layout.topRadius),
                                time: time, strength: frame.strength, flash: frame.flash, spin: scene.motion == .undo ? -1 : 1)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)

        func draw(_ sprites: [StormSprite]) {
            guard !sprites.isEmpty, let data = device.makeBuffer(bytes: sprites, length: sprites.count * MemoryLayout<StormSprite>.stride, options: .storageModeShared) else { return }
            encoder.setRenderPipelineState(spritePipeline)
            encoder.setVertexBuffer(data, offset: 0, index: 0)
            encoder.setFragmentTexture(papers, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: sprites.count)
        }
        draw(frame.behind)
        if scene.motion != .gather, frame.strength > 0.001 {
            encoder.setRenderPipelineState(funnelPipeline)
            encoder.setFragmentTexture(noise, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        draw(frame.front)
        encoder.endEncoding()
        return buffer
    }

    /// One moment as a picture, for checking the storm without a screen.
    func picture(_ scene: StormScene, at time: Float, settledFrom: Float? = nil, scale: CGFloat = 2) -> (image: CGImage, gpuSeconds: Double)? {
        let width = Int(scene.layout.size.width * scale), height = Int(scene.layout.size.height * scale)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let buffer = encode(scene, at: time, settledFrom: settledFrom, into: texture) else { return nil }
        buffer.commit()
        buffer.waitUntilCompleted()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), let data = context.data else { return nil }
        texture.getBytes(data, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let image = context.makeImage() else { return nil }
        return (image, buffer.gpuEndTime - buffer.gpuStartTime)
    }
}

private let stormShader = """
#include <metal_stdlib>
using namespace metal;

struct Sprite { float2 center, axisX, axisY; float4 color; float art, depth; };
struct Uniforms {
    float2 viewport, base;
    float height, baseRadius, topRadius, time, strength, flash, spin, unused;
};

static float4 toClip(float2 point, float2 viewport) {
    return float4(point.x / viewport.x * 2 - 1, 1 - point.y / viewport.y * 2, 0, 1);
}

/// Covers only as much as it shines. Any less would be brighter than its
/// opacity allows, which the window may draw as gray.
static float4 light(float3 color) {
    color = min(color, 1.0);
    return float4(color, max(color.r, max(color.g, color.b)));
}

struct SpriteOut { float4 position [[position]]; float2 uv; float4 color [[flat]]; float art [[flat]]; };

vertex SpriteOut spriteVertex(uint corner [[vertex_id]], uint index [[instance_id]],
                              const device Sprite *sprites [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    Sprite sprite = sprites[index];
    float2 side = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1);
    SpriteOut out;
    out.position = toClip(sprite.center + sprite.axisX * side.x + sprite.axisY * side.y, u.viewport);
    out.uv = side;
    out.color = sprite.color;
    out.art = sprite.art;
    return out;
}

fragment float4 spriteFragment(SpriteOut in [[stage_in]], texture2d_array<float> papers [[texture(0)]], sampler smp [[sampler(0)]]) {
    // Sampled for every pixel, as skipping it inside a branch would lose the
    // information needed to pick a smaller version of the picture.
    float4 paper = papers.sample(smp, in.uv * 0.5 + 0.5, uint(max(in.art, 0.0)));
    if (in.art < 0) {
        float r = dot(in.uv, in.uv);
        float glow = max(exp(-r * 3.6) - 0.027, 0.0);
        return light(in.color.rgb * glow);
    }
    return float4(paper.rgb * in.color.rgb, paper.a) * in.color.a;
}

struct FunnelOut { float4 position [[position]]; float2 point; };

vertex FunnelOut funnelVertex(uint corner [[vertex_id]], constant Uniforms &u [[buffer(1)]]) {
    float2 side = float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : 0);
    FunnelOut out;
    out.point = float2(u.base.x + side.x * u.topRadius * 1.9, mix(u.base.y + 40, u.base.y - u.height - 90, side.y));
    out.position = toClip(out.point, u.viewport);
    return out;
}

static float wind(texture2d<float> noise, sampler smp, float angle, float h, float time) {
    // Wide around the funnel and narrow along it, so it reads as bands of wind.
    float turn = angle / (2 * M_PI_F);
    float a = noise.sample(smp, float2(turn + time * 0.62 + h * 0.7, h * 1.15 - time * 0.10)).r;
    float b = noise.sample(smp, float2(turn * 2 + time * 1.15 + h * 1.3, h * 2.6 - time * 0.17)).r;
    return a * 0.62 + b * 0.38;
}

fragment float4 funnelFragment(FunnelOut in [[stage_in]], constant Uniforms &u [[buffer(1)]],
                               texture2d<float> noise [[texture(0)]], sampler smp [[sampler(0)]]) {
    float h = (u.base.y - in.point.y) / u.height;
    float up = clamp(h, 0.0, 1.2);
    float sway = (sin(u.time * 1.3 + up * 2.6) * 20 + sin(u.time * 2.1 - up * 4.1) * 8) * up;
    float radius = u.baseRadius + (u.topRadius - u.baseRadius) * pow(up, 1.3);
    float s = (in.point.x - u.base.x - sway) / radius;
    // Ragged edges.
    s *= 0.90 + 0.28 * noise.sample(smp, float2(h * 1.6 - u.time * 0.35, u.time * 0.12 + (s > 0 ? 0.5 : 0.0))).r;
    float inside = sqrt(max(1 - s * s, 0.0));
    float lean = 0.22 * radius * inside / u.height;
    float angle = asin(clamp(s, -1.0, 1.0));
    float time = u.time * u.spin;

    float front = wind(noise, smp, -angle, h + lean, time);
    float back = wind(noise, smp, M_PI_F + angle, h - lean, time);
    front = smoothstep(0.36, 0.74, front);
    back = smoothstep(0.42, 0.80, back);

    float body = smoothstep(1.0, 0.72, abs(s)) * (0.62 + 0.5 * s * s);
    float haze = exp(-s * s * 1.3) * 0.30;
    float ends = smoothstep(-0.05, 0.07, h) * smoothstep(1.16, 0.62, h);
    float density = ((front * 0.85 + back * 0.35) * body + haze) * ends * u.strength;

    float3 blue = float3(0.36, 0.78, 1.0), violet = float3(0.50, 0.36, 1.0), pink = float3(1.0, 0.40, 0.78);
    float blend = clamp(h * 1.05 + (front - 0.5) * 0.35, 0.0, 1.0);
    float3 color = blend < 0.5 ? mix(blue, violet, blend * 2) : mix(violet, pink, blend * 2 - 1);
    color = mix(color, float3(1), front * front * 0.28);

    // Lightning lights the cloud from within.
    float glow = u.flash * exp(-s * s * 1.2) * ends * (0.25 + front * 0.9) * u.strength;
    return light(color * density * 1.15 + float3(0.78, 0.84, 1.0) * glow * 0.8);
}
"""
