import AppKit
import Metal
import simd

struct Pin {
  let id: String, name: String, zone: String
  let lat: Double, lon: Double
  let home: Bool

  /// Position on cobe's unit sphere.
  let unit: SIMD3<Float>

  init(id: String, name: String, zone: String, lat: Double, lon: Double, home: Bool = false) {
    (self.id, self.name, self.zone, self.lat, self.lon, self.home) = (id, name, zone, lat, lon, home)
    let r = lat * .pi / 180, a = lon * .pi / 180 - .pi
    unit = SIMD3(Float(-cos(r) * cos(a)), Float(sin(r)), Float(cos(r) * sin(a)))
  }
}

/// Mirrors `Globe` in the shader.
struct GlobeUniforms {
  var size = SIMD2<Float>(0, 0)
  var phi: Float = 0, theta: Float = 0
  var base = SIMD4<Float>(), glow = SIMD4<Float>()
  var brightness: Float = 0, diffuse: Float = 1.4, dark: Float = 0, opacity: Float = 0.9
  var samples: Float = 16000, elevation: Float = 0.01
}

struct MarkerData { var posSize: SIMD4<Float>; var color: SIMD4<Float> }

/// Draws the globe and its markers. Values match src/globe.ts.
final class GlobeRenderer {
  static let format = MTLPixelFormat.bgra8Unorm

  let device: MTLDevice
  private let queue: MTLCommandQueue
  private let globe: MTLRenderPipelineState, marker: MTLRenderPipelineState
  private let map: MTLTexture

  init(device: MTLDevice, mapURL: URL) throws {
    self.device = device
    queue = device.makeCommandQueue()!
    let options = MTLCompileOptions()
    options.mathMode = .safe
    let library = try device.makeLibrary(source: globeShaderSource, options: options)
    func pipeline(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: v)
      d.fragmentFunction = library.makeFunction(name: f)
      let c = d.colorAttachments[0]!
      c.pixelFormat = Self.format
      c.isBlendingEnabled = true
      // The same factors for colour and alpha, as in cobe.
      c.sourceRGBBlendFactor = .sourceAlpha
      c.sourceAlphaBlendFactor = .sourceAlpha
      c.destinationRGBBlendFactor = .oneMinusSourceAlpha
      c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      return try device.makeRenderPipelineState(descriptor: d)
    }
    globe = try pipeline("globeVertex", "globeFragment")
    marker = try pipeline("markerVertex", "markerFragment")
    map = try Self.loadMap(device, mapURL)
  }

  private static func loadMap(_ device: MTLDevice, _ url: URL) throws -> MTLTexture {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw CocoaError(.fileReadCorruptFile) }
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h)
    bytes.withUnsafeMutableBytes {
      let ctx = CGContext(
        data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
    let texture = device.makeTexture(descriptor: d)!
    texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w)
    return texture
  }

  func draw(to texture: MTLTexture, phi: Double, theta: Double, look: Look, pins: [Pin]) -> MTLCommandBuffer {
    var u = GlobeUniforms()
    u.size = SIMD2(Float(texture.width), Float(texture.height))
    u.phi = Float(phi)
    u.theta = Float(theta)
    let dark = look.dark
    u.dark = dark ? 1 : 0
    u.base = dark ? SIMD4(0.3, 0.3, 0.3, 1) : SIMD4(1, 0.99, 0.97, 1)
    u.glow = dark ? SIMD4(0.09, 0.09, 0.09, 1) : SIMD4(0.96, 0.94, 0.91, 1)
    u.brightness = dark ? 5 : 7
    var color = SIMD4<Float>(0.93, 0.42, 0.35, 1) // coral
    if look.quiet {
      u.base = dark ? SIMD4(0.3, 0.3, 0.3, 1) : SIMD4(0.96, 0.96, 0.96, 1)
      u.glow = dark ? SIMD4(0.09, 0.09, 0.09, 1) : SIMD4(0.93, 0.93, 0.93, 1)
      u.brightness = dark ? 2.1 : 0.6
      color = dark ? SIMD4(0.5, 0.5, 0.5, 1) : SIMD4(0.5, 0.5, 0.5, 1)
    }
    let markers = pins.map { MarkerData(posSize: SIMD4($0.unit, $0.home ? 0.05 : 0.04), color: color) }

    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    let buffer = queue.makeCommandBuffer()!
    let e = buffer.makeRenderCommandEncoder(descriptor: pass)!
    e.setRenderPipelineState(globe)
    e.setVertexBytes(&u, length: MemoryLayout<GlobeUniforms>.stride, index: 0)
    e.setFragmentBytes(&u, length: MemoryLayout<GlobeUniforms>.stride, index: 0)
    e.setFragmentTexture(map, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    if !markers.isEmpty {
      e.setRenderPipelineState(marker)
      e.setVertexBytes(markers, length: MemoryLayout<MarkerData>.stride * markers.count, index: 1)
      e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: markers.count)
    }
    e.endEncoding()
    return buffer
  }
}
