import CoreGraphics
import Foundation
import Metal
import MetalKit
import simd

/// Draws every circle of a frame in one instanced draw call
@MainActor
final class BubbleRenderer {
    struct Instance {
        var center: SIMD2<Float>
        var radius: Float
        var alpha: Float
        var color: SIMD4<Float>
        var ring: SIMD4<Float>
        var params: SIMD4<Float>
        /// x: how wavy the rim is, 0...1 (the water of a folder that opens); y: how far the selection ring has come
        var extra: SIMD4<Float> = .zero
    }

    /// One body of the water of a splash: the clicked bubble or a drop
    struct Blob {
        var center: SIMD2<Float>
        var radius: Float
        var wobble: Float
        var color: SIMD4<Float>
    }

    /// The water of one frame: drawn after the first `under` instances and below the rest
    struct Water {
        var blobs: [Blob] = []
        /// Reach of the smooth union in level units
        var blend: Float = 0
        var under = 0
    }

    private struct WaterUniforms {
        var count: Int32
        var blend: Float
        var unused = SIMD2<Float>(0, 0)
    }

    struct Uniforms {
        var viewport: SIMD2<Float>
        var origin: SIMD2<Float>
        var scale: Float
        var pixels: Float
        var time: Float = 0
        var unused: Float = 0
        /// Ring and tint of selected bubbles
        var accent = SIMD4<Float>(0.2, 0.5, 1, 1)
        /// Ring of the bubble the keyboard is on
        var focus = SIMD4<Float>(1, 1, 1, 1)
    }

    /// The water is one pass over the window that looks at every blob per pixel, so their number is bounded
    static let blobLimit = 128
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let waterPipeline: MTLRenderPipelineState
    private var buffer: MTLBuffer?
    private var blobBuffer: MTLBuffer?
    private var capacity = 0

    init?(pixelFormat: MTLPixelFormat) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: Shaders.source, options: nil)
        } catch {
            // a shader that does not compile must be loud: the window would stay empty
            FileHandle.standardError.write(Data("shader: \(error.localizedDescription)\n".utf8))
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "bubble_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "bubble_fragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = pixelFormat
        // premultiplied alpha: later circles cover earlier ones
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.vertexFunction = library.makeFunction(name: "water_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "water_fragment")
        guard let waterPipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.waterPipeline = waterPipeline
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    /// The same picture into a texture of its own and out as an image (smoke check)
    func image(_ instances: [Instance], uniforms: Uniforms, width: Int, height: Int, clear: MTLClearColor) -> CGImage? {
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        description.usage = [.renderTarget, .shaderRead]
        description.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: description) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = clear
        draw(instances, uniforms: uniforms, descriptor: pass, drawable: nil, wait: true)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    }

    func draw(
        _ instances: [Instance], water: Water? = nil, uniforms: Uniforms, descriptor: MTLRenderPassDescriptor,
        drawable: MTLDrawable?, wait: Bool = false
    ) {
        guard let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor)
        else { return }
        var uniforms = uniforms
        let under = water.map { min(max($0.under, 0), instances.count) } ?? instances.count
        if !instances.isEmpty {
            if instances.count > capacity {
                capacity = max(instances.count * 2, 1024)
                buffer = device.makeBuffer(length: capacity * MemoryLayout<Instance>.stride, options: .storageModeShared)
            }
            if let buffer {
                instances.withUnsafeBytes { buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            }
        }
        func bubbles(from: Int, count: Int) {
            guard count > 0, let buffer else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count, baseInstance: from)
        }
        bubbles(from: 0, count: under)
        if let water, !water.blobs.isEmpty {
            if blobBuffer == nil {
                blobBuffer = device.makeBuffer(length: Self.blobLimit * MemoryLayout<Blob>.stride, options: .storageModeShared)
            }
            if let blobBuffer {
                let blobs = Array(water.blobs.prefix(Self.blobLimit))
                blobs.withUnsafeBytes { blobBuffer.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                var settings = WaterUniforms(count: Int32(blobs.count), blend: water.blend)
                encoder.setRenderPipelineState(waterPipeline)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBuffer(blobBuffer, offset: 0, index: 2)
                encoder.setFragmentBytes(&settings, length: MemoryLayout<WaterUniforms>.stride, index: 3)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        bubbles(from: under, count: instances.count - under)
        encoder.endEncoding()
        if let drawable { commands.present(drawable) }
        commands.commit()
        if wait { commands.waitUntilCompleted() }
    }
}
