//
//  QiblaGlobe.swift
//  salattracker
//
//  The turning globe of the Qibla page: a SceneKit ball with the world map around
//  it, seen straight on and without any lights. It only draws a frame when it has
//  turned. The light and shade on it belong to the page and stay put (QiblaStage).
//
//  It is drawn by an SCNRenderer rather than an SCNView, because that one shows its
//  frames in its own time: a moment after the lines on top, which then slide over the
//  map while turning. Here both reach the screen together.
//

import Metal
import QuartzCore
import SceneKit
import simd
import SwiftUI

/// Decodes the big map away from the main thread, so the page opens at once.
enum GlobeMap {
    static func load() async -> UIImage? {
        await UIImage(named: "GlobeMap")?.byPreparingForDisplay()
    }
}

struct QiblaGlobe: UIViewRepresentable {
    let map: UIImage
    let pose: GlobePose
    /// What the map's colors are multiplied with: it gets warmer near the Qibla.
    let tint: GlobeColor
    /// The same for the sea on the side away from the light.
    let sea: GlobeColor
    /// The color of the dots on the land.
    let dots: GlobeColor
    /// How strongly the land along the way to Makkah glows golden.
    let glow: Double

    func makeUIView(context: Context) -> GlobeView { GlobeView(map: map) }

    func updateUIView(_ view: GlobeView, context: Context) {
        view.show(pose: pose, tint: tint, sea: sea, dots: dots, glow: glow)
    }
}

final class GlobeView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    private let globe = GlobeScene()
    private let device = MTLCreateSystemDefaultDevice()
    private let queue: MTLCommandQueue?
    private let renderer: SCNRenderer
    /// Four samples for every pixel, for a smooth edge, and what is in front of what.
    private var samples: (color: MTLTexture, depth: MTLTexture)?
    private var isReady = false

    init(map: UIImage) {
        queue = device?.makeCommandQueue()
        renderer = SCNRenderer(device: device, options: nil)
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.isOpaque = false
        metalLayer.presentsWithTransaction = true
        globe.material.diffuse.contents = map
        renderer.scene = globe.scene
        renderer.pointOfView = globe.cameraNode
        NotificationCenter.default.addObserver(self, selector: #selector(draw as () -> Void),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        // Handing over the big map takes a moment: not on the main thread, and the globe
        // fades in when it is done.
        alpha = 0
        renderer.prepare([globe.scene]) { [weak self] _ in
            Task { @MainActor [weak self] in self?.appear() }
        }
    }

    private func appear() {
        isReady = true
        draw()
        UIView.animate(withDuration: 0.3) { self.alpha = 1 }
    }

    required init?(coder: NSCoder) { fatalError("Only made in code") }

    func show(pose: GlobePose, tint: GlobeColor, sea: GlobeColor, dots: GlobeColor, glow: Double) {
        globe.show(pose: pose, tint: tint, sea: sea, dots: dots, glow: glow)
        draw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size.width > 0, size.height > 0, size != metalLayer.drawableSize || samples == nil else { return }
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = size
        if let color = makeSamples(metalLayer.pixelFormat, size), let depth = makeSamples(.depth32Float, size) {
            samples = (color, depth)
        }
        draw()
    }

    private func makeSamples(_ format: MTLPixelFormat, _ size: CGSize) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: Int(size.width), height: Int(size.height), mipmapped: false)
        descriptor.textureType = .type2DMultisample
        descriptor.sampleCount = 4
        descriptor.usage = .renderTarget
        #if targetEnvironment(simulator)
        descriptor.storageMode = .private
        #else
        descriptor.storageMode = .memoryless   // only needed while drawing
        #endif
        return device?.makeTexture(descriptor: descriptor)
    }

    @objc private func draw() {
        // iOS doesn't let an app in the background draw; it is drawn on coming back.
        guard isReady, let samples, UIApplication.shared.applicationState != .background,
              let commands = queue?.makeCommandBuffer(), let drawable = metalLayer.nextDrawable() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = samples.color
        pass.colorAttachments[0].resolveTexture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = samples.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        SCNTransaction.flush()
        renderer.render(atTime: CACurrentMediaTime(),
                        viewport: CGRect(origin: .zero, size: metalLayer.drawableSize),
                        commandBuffer: commands, passDescriptor: pass)
        // Together with everything else that changes on the screen now.
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }
}

/// The ball, its map and the camera in front of it.
@MainActor
final class GlobeScene {
    let scene = SCNScene()
    let material = SCNMaterial()
    let cameraNode = SCNNode()
    private let ball: SCNNode
    private let camera = SCNCamera()

    init() {
        let sphere = SCNSphere(radius: 1)
        sphere.segmentCount = 128
        sphere.firstMaterial = material
        ball = SCNNode(geometry: sphere)

        material.lightingModel = .constant
        // The map is almost as big as the globe on the screen, but squeezed together
        // near its edge: these keep the dots from flickering there while it turns.
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 16
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .clamp
        material.shaderModifiers = [.fragment: Self.light]

        camera.usesOrthographicProjection = true
        camera.zNear = 0.5
        camera.zFar = 6
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 3)

        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(ball)
        scene.rootNode.addChildNode(cameraNode)
    }

    func show(pose: GlobePose, tint: GlobeColor, sea: GlobeColor, dots: GlobeColor, glow: Double) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        ball.simdOrientation = simd_quatf(vector: simd_float4(pose.rotation.vector))
        // Half the height of the view, which is as wide and high as the globe.
        camera.orthographicScale = 1 / pose.zoom
        let path = pose.path
        set("you", path.you)
        set("ahead", path.ahead(heading: path.direction))
        set("tint", tint.linear)
        set("sea", sea.linear)
        set("dots", dots.linear)
        // How far the glow reaches: the same on the screen, zoomed in or not.
        set("way", simd_double3(path.angle, 0.24 / pose.zoom, glow))
        SCNTransaction.commit()
    }

    private func set(_ name: String, _ value: simd_double3) {
        material.setValue(NSValue(scnVector3: SCNVector3(value.x, value.y, value.z)), forKey: name)
    }

    /// Gives the map its light and colors. Everything is found in the map itself: the
    /// land is brighter than the sea, and the dots on it are brighter still. A softer
    /// copy of the map tells how far inside its dot a spot is, so that the dots can be
    /// fine ones, and larger and golden close to the way to Makkah.
    private static let light = """
    #pragma arguments
    float3 you;
    float3 ahead;
    float3 tint;
    float3 sea;
    float3 dots;
    float3 way;

    #pragma body
    float3 spot = normalize((scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz);
    float along = clamp(atan2(dot(spot, ahead), dot(spot, you)), 0.0, way.x);
    float3 nearest = you * cos(along) + ahead * sin(along);
    float distance = acos(clamp(dot(spot, nearest), -1.0, 1.0));
    float warmth = way.z * exp(-(distance * distance) / (way.y * way.y));

    float3 map = _output.color.rgb;
    float3 soft = u_diffuseTexture.sample(u_diffuseTextureSampler, _surface.diffuseTexcoord, level(1.7)).rgb;
    float isDot = smoothstep(0.075, 0.13, map.r);
    float size = mix(0.36, 0.16, smoothstep(0.0, 0.8, warmth));
    float isFine = smoothstep(size - 0.08, size + 0.08, soft.r);
    // Seen from the side, near the edge, the soft copy is too soft.
    float isFlat = smoothstep(0.30, 0.60, _surface.normal.z);
    isFine = mix(smoothstep(0.08, 0.50, map.r), isFine, isFlat);
    float3 ground = mix(map, float3(0.045, 0.089, 0.831), isDot);

    // The light comes from the upper left. The page lays the shade on top; what turns
    // away from the light gets darker than that here, the sea most, but not the dots.
    float2 place = _surface.position.xy * scn_frame.projectionTransform[1][1];
    float fromLight = length(place - float2(-0.45, 0.5)) / 1.75;
    float away = fromLight - 0.25 * max(0.0, place.y);
    float isSea = 1.0 - smoothstep(0.32, 0.75, ground.b);
    float3 water = mix(float3(1.0), sea, smoothstep(0.15, 0.40, fromLight));
    water *= mix(float3(1.0), float3(0.78, 0.76, 0.88), smoothstep(0.42, 0.68, away));
    ground *= tint * mix(float3(1.0), water, isSea);
    ground *= pow(1.0 - 0.39 * smoothstep(0.28, 0.70, away), 2.2);

    // Pale gold in the light, deep gold in the shade.
    float3 gold = mix(float3(1.0, 0.80, 0.42), float3(1.0, 0.52, 0.10), smoothstep(0.40, 0.75, fromLight));
    float3 dotColor = mix(dots, gold, min(1.0, warmth * 1.15));
    float3 lit = mix(ground, dotColor, isFine * mix(0.68, 1.0, warmth));
    lit *= 1.0 + 0.55 * exp(-(fromLight * fromLight) / 0.036);
    _output.color.rgb = lit;
    """
}

/// A color that can be blended without SwiftUI. 1 is full; what multiplies may be more.
nonisolated struct GlobeColor: Equatable {
    var red, green, blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    func blended(with other: GlobeColor, by share: Double) -> GlobeColor {
        GlobeColor(red + (other.red - red) * share, green + (other.green - green) * share,
                   blue + (other.blue - blue) * share)
    }

    /// As SceneKit calculates with it.
    var linear: simd_double3 {
        simd_double3(pow(red, 2.2), pow(green, 2.2), pow(blue, 2.2))
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}
