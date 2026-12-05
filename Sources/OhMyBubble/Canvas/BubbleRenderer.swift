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
        /// x: how wavy the rim is, 0...1 (the water of a folder that opens)
        var extra: SIMD4<Float> = .zero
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

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var buffer: MTLBuffer?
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
        _ instances: [Instance], uniforms: Uniforms, descriptor: MTLRenderPassDescriptor, drawable: MTLDrawable?,
        wait: Bool = false
    ) {
        guard let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor)
        else { return }
        if !instances.isEmpty {
            if instances.count > capacity {
                capacity = max(instances.count * 2, 1024)
                buffer = device.makeBuffer(length: capacity * MemoryLayout<Instance>.stride, options: .storageModeShared)
            }
            if let buffer {
                instances.withUnsafeBytes { buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                var uniforms = uniforms
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances.count)
            }
        }
        encoder.endEncoding()
        if let drawable { commands.present(drawable) }
        commands.commit()
        if wait { commands.waitUntilCompleted() }
    }
}
