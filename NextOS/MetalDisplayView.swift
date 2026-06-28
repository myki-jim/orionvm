import SwiftUI
import MetalKit
import CoreVideo

#if os(iOS)
typealias PlatformMTKViewRepresentable = UIViewRepresentable
#else
typealias PlatformMTKViewRepresentable = NSViewRepresentable
#endif

struct MetalDisplayView: PlatformMTKViewRepresentable {
    let pixelBuffer: [UInt8]
    let width: Int
    let height: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    #if os(iOS)
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.delegate = context.coordinator
        view.framebufferOnly = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.coordinator.setup(with: view)
        return view
    }
    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.update(pixelBuffer: pixelBuffer, width: width, height: height)
    }
    #else
    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.delegate = context.coordinator
        view.framebufferOnly = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.coordinator.setup(with: view)
        return view
    }
    func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.update(pixelBuffer: pixelBuffer, width: width, height: height)
    }
    #endif

    class Coordinator: NSObject, MTKViewDelegate {
        private var device: MTLDevice?
        private var texture: MTLTexture?
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private var textureWidth = 0
        private var textureHeight = 0

        func setup(with view: MTKView) {
            device = view.device
            commandQueue = device?.makeCommandQueue()
            buildPipeline()
        }

        private func buildPipeline() {
            guard let device = device else { return }
            let library: any MTLLibrary
            if let defaultLib = device.makeDefaultLibrary() {
                library = defaultLib
            } else if let sourceLib = try? device.makeLibrary(source: """
                #include <metal_stdlib>
                using namespace metal;
                struct VertexOut {
                    float4 position [[position]];
                    float2 texCoord;
                };
                vertex VertexOut vertex_main(uint vertexID [[vertex_id]]) {
                    float2 positions[] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
                    VertexOut out;
                    out.position = float4(positions[vertexID], 0, 1);
                    out.texCoord = out.position.xy * 0.5 + 0.5;
                    return out;
                }
                fragment float4 fragment_main(VertexOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
                    constexpr sampler s(filter::linear);
                    return tex.sample(s, in.texCoord);
                }
            """, options: nil) {
                library = sourceLib
            } else {
                return
            }
            let vertexFunc = library.makeFunction(name: "vertex_main")
            let fragmentFunc = library.makeFunction(name: "fragment_main")
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFunc
            desc.fragmentFunction = fragmentFunc
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipelineState = try? device.makeRenderPipelineState(descriptor: desc)
        }

        func update(pixelBuffer: [UInt8], width: Int, height: Int) {
            guard let device = device else { return }
            // 简单创建或更新纹理
            if texture == nil || textureWidth != width || textureHeight != height {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
                texture = device.makeTexture(descriptor: desc)
                textureWidth = width
                textureHeight = height
            }
            if let texture = texture {
                let region = MTLRegionMake2D(0, 0, width, height)
                pixelBuffer.withUnsafeBytes { ptr in
                    texture.replace(region: region, mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: width * 4)
                }
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let descriptor = view.currentRenderPassDescriptor,
                  let commandBuffer = commandQueue?.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor),
                  let pipeline = pipelineState,
                  let texture = texture else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
