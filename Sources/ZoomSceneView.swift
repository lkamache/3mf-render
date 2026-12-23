import AppKit
import SceneKit
import simd

/// SCNView em que o scroll (roda do mouse ou dois dedos no trackpad) faz zoom em direção ao ponto
/// sob o cursor, como no Bambu Studio. Girar continua no botão esquerdo. Arrastar com o botão
/// direito ou com o botão do meio desloca a câmera no plano da tela, com o modelo acompanhando o cursor.
final class ZoomSceneView: SCNView {
    /// Distância mínima/máxima entre a câmera e o alvo da órbita (mm).
    var zoomLimits: ClosedRange<Float> = 1...10_000

    /// Último ponto do arraste de deslocamento, em coordenadas desta view.
    private var panLastPoint: CGPoint?

    /// Ajusta os limites a partir da distância do enquadramento inicial.
    func resetZoomLimits() {
        guard let cam = pointOfView else { return }
        if cam.camera?.usesOrthographicProjection == true {
            let s = Float(cam.camera?.orthographicScale ?? 10)
            zoomLimits = max(0.5, s * 0.05)...max(1, s * 20)
            return
        }
        let d = simd_length(cam.simdWorldPosition - SIMD3<Float>(defaultCameraController.target))
        zoomLimits = max(0.5, d * 0.02)...max(1, d * 8)
    }

    override func scrollWheel(with event: NSEvent) {
        guard allowsCameraControl, scene != nil, pointOfView != nil else {
            return super.scrollWheel(with: event)
        }
        // Direção física do dispositivo: rodar para baixo / dedos para baixo aproxima,
        // independentemente da "rolagem natural" do macOS.
        var dy = -event.scrollingDeltaY
        if event.isDirectionInvertedFromDevice { dy = -dy }
        guard dy != 0 else { return }
        // Roda do mouse manda "linhas" (≈1 por clique); trackpad e Magic Mouse mandam pixels.
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.006 : 0.12
        zoom(by: Float(exp(-dy * sensitivity)), at: convert(event.locationInWindow, from: nil))
    }

    /// factor < 1 aproxima, > 1 afasta. `point` em coordenadas desta view.
    func zoom(by factor: Float, at point: CGPoint) {
        guard let cam = pointOfView else { return }
        let ctrl = defaultCameraController
        let target = SIMD3<Float>(ctrl.target)
        let eye = cam.simdWorldPosition
        let dist = simd_length(target - eye)
        guard dist > 0 else { return }

        if cam.camera?.usesOrthographicProjection == true {
            let scale = Float(cam.camera?.orthographicScale ?? 1)
            let newScale = min(max(scale * factor, zoomLimits.lowerBound), zoomLimits.upperBound)
            guard abs(newScale - scale) > 1e-5 else { return }
            cam.camera?.orthographicScale = Double(newScale)
            return
        }

        // Mantém a distância dentro dos limites.
        let newDist = min(max(dist * factor, zoomLimits.lowerBound), zoomLimits.upperBound)
        let f = newDist / dist
        guard abs(f - 1) > 1e-5 else { return }

        // Ponto de ancoragem: onde o raio do cursor cruza o plano do alvo (perpendicular à visão).
        // Mais barato que um hit test na malha, que pode ter milhões de triângulos.
        var anchor = target
        if let hit = worldPoint(at: point, eye: eye, target: target),
           simd_dot(hit - eye, (target - eye) / dist) > 0 {
            anchor = hit
        }

        // Escala câmera e alvo em torno da âncora: o ponto sob o cursor fica parado na tela.
        cam.simdWorldPosition = anchor + (eye - anchor) * f
        ctrl.target = SCNVector3(anchor + (target - anchor) * f)
    }

    // MARK: - Deslocar a câmera (botão direito ou botão do meio)

    override func rightMouseDown(with event: NSEvent) {
        beginPan(with: event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        continuePan(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        endPan()
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { beginPan(with: event) }
        else { super.otherMouseDown(with: event) }
    }

    override func otherMouseDragged(with event: NSEvent) {
        if panLastPoint != nil { continuePan(with: event) }
        else { super.otherMouseDragged(with: event) }
    }

    override func otherMouseUp(with event: NSEvent) {
        if panLastPoint != nil { endPan() }
        else { super.otherMouseUp(with: event) }
    }

    private func beginPan(with event: NSEvent) {
        guard allowsCameraControl, scene != nil, pointOfView != nil else { return }
        defaultCameraController.stopInertia()
        panLastPoint = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)
    }

    private func continuePan(with event: NSEvent) {
        guard let last = panLastPoint else { return }
        let now = convert(event.locationInWindow, from: nil)
        pan(from: last, to: now)
        panLastPoint = now
    }

    private func endPan() {
        panLastPoint = nil
    }

    /// Move câmera e alvo no plano da tela para o ponto agarrado continuar sob o cursor.
    /// A velocidade acompanha o zoom (distância da câmera ou escala ortográfica).
    func pan(from start: CGPoint, to end: CGPoint) {
        guard start != end, let cam = pointOfView else { return }
        let ctrl = defaultCameraController
        let target = SIMD3<Float>(ctrl.target)
        let eye = cam.simdWorldPosition
        let delta: SIMD3<Float>
        if let from = worldPoint(at: start, eye: eye, target: target),
           let to = worldPoint(at: end, eye: eye, target: target) {
            delta = from - to
        } else {
            delta = fallbackPanDelta(from: start, to: end, cam: cam, eye: eye, target: target)
        }
        guard simd_length(delta) > 0 else { return }
        cam.simdWorldPosition = eye + delta
        ctrl.target = SCNVector3(target + delta)
    }

    /// Interseção do raio do cursor com o plano do alvo, perpendicular à visão.
    private func worldPoint(at point: CGPoint, eye: SIMD3<Float>, target: SIMD3<Float>) -> SIMD3<Float>? {
        let dist = simd_length(target - eye)
        guard dist > 0 else { return nil }
        let near = SIMD3<Float>(unprojectPoint(SCNVector3(point.x, point.y, 0)))
        let far = SIMD3<Float>(unprojectPoint(SCNVector3(point.x, point.y, 1)))
        let ray = far - near
        let viewDir = (target - eye) / dist
        let denom = simd_dot(ray, viewDir)
        guard simd_length(ray) > 0, abs(denom) > 1e-6 else { return nil }
        let t = simd_dot(target - near, viewDir) / denom
        return near + ray * t
    }

    /// Reserva se a unprojeção falhar: converte pixels em unidades do mundo pelo zoom atual.
    private func fallbackPanDelta(from start: CGPoint, to end: CGPoint,
                                  cam: SCNNode, eye: SIMD3<Float>, target: SIMD3<Float>) -> SIMD3<Float> {
        let height = Float(max(bounds.height, 1))
        let unitsPerPixel: Float
        if cam.camera?.usesOrthographicProjection == true {
            // orthographicScale no SceneKit é a meia-altura visível, em unidades da cena.
            unitsPerPixel = Float(cam.camera?.orthographicScale ?? 1) * 2 / height
        } else {
            let dist = simd_length(target - eye)
            let fov = Float(cam.camera?.fieldOfView ?? 30) * .pi / 180
            unitsPerPixel = 2 * dist * tan(fov / 2) / height
        }
        let dx = Float(end.x - start.x)
        let dy = Float(end.y - start.y)
        return -cam.simdWorldRight * dx * unitsPerPixel - cam.simdWorldUp * dy * unitsPerPixel
    }
}
