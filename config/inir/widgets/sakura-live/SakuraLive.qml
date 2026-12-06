// Sakura Viva — custom iNiR desktop widget
// Pétalos de cerezo cayendo y girando con el viento, en tres capas de
// profundidad. Optimizado para consumir poco: estado en Float32Array (sin
// objetos por pétalo), sin gradientes, sin save/restore y solo 6 fill()
// por cuadro (uno por grupo de capa/tono).

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "custom.sakura-live"
    defaultConfig: ({
        placementStrategy: "free", widgetScale: 100, widgetOpacity: 100,
        colorMode: "auto", dim: 0,
        x: 0, y: 0,
        drops: 45, speed: 100, dropOpacity: 85, dropLength: 100,
        wind: 40, tumble: 60
    })

    // ── Config ────────────────────────────────────────────────
    // drops = cantidad de pétalos · dropLength = tamaño · tumble = cuánto giran
    readonly property int cfgDrops: {
        const v = Number(root._readConfigKey("drops") ?? 45)
        return Math.max(6, Math.min(160, Math.round(Number.isFinite(v) ? v : 45)))
    }
    readonly property real cfgSpeed: {
        const v = Number(root._readConfigKey("speed") ?? 100)
        return Math.max(0.25, Math.min(3, (Number.isFinite(v) ? v : 100) / 100))
    }
    readonly property real cfgOpacity: {
        const v = Number(root._readConfigKey("dropOpacity") ?? 85)
        return Math.max(0.05, Math.min(1, (Number.isFinite(v) ? v : 85) / 100))
    }
    readonly property real cfgSizeFactor: {
        const v = Number(root._readConfigKey("dropLength") ?? 100)
        return Math.max(0.4, Math.min(2.5, (Number.isFinite(v) ? v : 100) / 100))
    }
    readonly property real cfgWind: {
        const v = Number(root._readConfigKey("wind") ?? 40)
        return Math.max(0, Math.min(100, Number.isFinite(v) ? v : 40)) / 100
    }
    readonly property real cfgTumble: {
        const v = Number(root._readConfigKey("tumble") ?? 60)
        return Math.max(0, Math.min(100, Number.isFinite(v) ? v : 60)) / 100
    }

    onCfgDropsChanged: reseedTimer.restart()
    onCfgSizeFactorChanged: reseedTimer.restart()

    readonly property bool active: root.visible

    // Rosa sakura con un toque del color del tema, y una variante más clara
    readonly property color petalColor: ColorUtils.mix(Qt.rgba(1, 0.72, 0.80, 1), Appearance.colors.colPrimary, 0.88)
    readonly property color petalLight: ColorUtils.mix(Qt.rgba(1, 1, 1, 1), root.petalColor, 0.55)

    // ── Geometría (tamaño libre; por defecto cubre 1920x1080) ──
    implicitWidth: Math.round(Number(root._readConfigKey("contentWidth") ?? 1920) * root.scaleFactor)
    implicitHeight: Math.round(Number(root._readConfigKey("contentHeight") ?? 1080) * root.scaleFactor)
    resizeMinWidth: 200
    resizeMinHeight: 150
    resizableAxes: ({ width: "contentWidth", height: "contentHeight" })

    // ── Estado de partículas ──────────────────────────────────
    // Un solo Float32Array con stride fijo; sin objetos por pétalo.
    readonly property int stride: 11   // x y z len sp sw amp ph rf ff rs
    property var _p: null              // Float32Array
    property var _gs: null             // Int32Array(7): inicio de cada grupo
    property int _n: 0
    property real _time: 0
    property real _last: 0

    // Plantilla del pétalo (unidades de largo = 1). Puntos de control:
    // 0 base · 1-3 curva derecha · 4-5 muesca de la punta · 6-8 curva izquierda
    readonly property var _tpl: new Float32Array([
        0, 0.5,
        0.46, 0.2,   0.42, -0.55,   0.105, -0.5,
        0, -0.32,    -0.105, -0.5,
        -0.42, -0.55, -0.46, 0.2,   0, 0.5
    ])
    readonly property var _tx: new Float32Array(9)
    readonly property var _ty: new Float32Array(9)

    function _reseed(): void {
        const w = Math.max(1, sakuraCanvas.width)
        const h = Math.max(1, sakuraCanvas.height)
        const sf = root.scaleFactor
        const S = root.stride
        const n = root.cfgDrops

        // Generar y ordenar por grupo (capa*2 + tono) para pintar con 6 fill()
        const tmp = []
        for (let i = 0; i < n; i++) {
            const z = Math.pow(Math.random(), 1.1)
            const layer = z < 0.34 ? 0 : (z < 0.67 ? 1 : 2)
            const tone = Math.random() < 0.4 ? 1 : 0
            tmp.push({ g: layer * 2 + tone, z: z })
        }
        tmp.sort((a, b) => a.g - b.g)

        const p = new Float32Array(n * S)
        const gs = new Int32Array(7)
        for (let i = 0; i < n; i++) {
            const o = i * S
            const z = tmp[i].z
            p[o]     = Math.random() * w                                   // x
            p[o + 1] = Math.random() * h                                   // y
            p[o + 2] = z
            p[o + 3] = (11 + z * 27) * sf * root.cfgSizeFactor             // largo
            p[o + 4] = h * (0.05 + 0.07 * z) * (0.75 + Math.random() * 0.5) // caída px/s
            p[o + 5] = 0.4 + Math.random() * 0.8                           // frecuencia balanceo
            p[o + 6] = (24 + Math.random() * 50) * (0.5 + z) * sf          // amplitud balanceo
            p[o + 7] = Math.random() * 6.283                               // fase
            p[o + 8] = 0.7 + Math.random() * 1.2                           // frecuencia de giro
            p[o + 9] = 0.8 + Math.random() * 1.6                           // frecuencia de volteo
            p[o + 10] = (Math.random() - 0.5) * 0.9                        // giro continuo
            gs[tmp[i].g + 1]++
        }
        for (let g = 0; g < 6; g++)
            gs[g + 1] += gs[g]

        root._n = n
        root._gs = gs
        root._p = p
    }

    function _step(): void {
        const p = root._p
        if (!p)
            return
        const w = sakuraCanvas.width
        const h = sakuraCanvas.height
        const now = Date.now()
        let dt = root._last > 0 ? (now - root._last) / 1000 : 0.033
        root._last = now
        dt = Math.max(0.001, Math.min(0.05, dt))
        const sdt = dt * root.cfgSpeed
        root._time += sdt

        const t = root._time
        const gust = 0.5 + 0.5 * Math.sin(t * 0.21) + 0.25 * Math.sin(t * 0.67 + 0.9)
        // Siempre sopla un poco hacia la derecha, más fuerte en las ráfagas
        const wind = (0.25 + root.cfgWind * gust) * w * 0.03

        const S = root.stride
        const n = root._n
        for (let i = 0; i < n; i++) {
            const o = i * S
            const z = p[o + 2]
            const len = p[o + 3]
            const ph = p[o + 7]
            // Aleteo: se frenan y aceleran al planear
            const glide = 0.65 + 0.35 * Math.sin(t * 0.7 + ph)
            p[o + 1] += p[o + 4] * glide * sdt
            p[o] += (Math.cos(t * p[o + 5] + ph) * p[o + 6] * p[o + 5] + wind * (0.3 + z)) * sdt

            const m = len * 1.2
            if (p[o + 1] > h + m) {
                p[o + 1] = -m - Math.random() * h * 0.12
                p[o] = Math.random() * w
            }
            if (p[o] > w + m)
                p[o] = -m
            else if (p[o] < -m)
                p[o] = w + m
        }
        sakuraCanvas.requestPaint()
    }

    Timer {
        id: reseedTimer
        interval: 120
        repeat: false
        onTriggered: root._reseed()
    }

    Canvas {
        id: sakuraCanvas
        anchors.fill: parent
        visible: root.active
        renderStrategy: Canvas.Cooperative

        onWidthChanged: reseedTimer.restart()
        onHeightChanged: reseedTimer.restart()
        Component.onCompleted: root._reseed()

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const p = root._p
            const gs = root._gs
            if (!root.active || !p || !gs)
                return

            const T = root._tpl
            const X = root._tx
            const Y = root._ty
            const S = root.stride
            const t = root._time
            const tum = root.cfgTumble

            const a = root.petalColor
            const b = root.petalLight
            const rgbA = Math.round(a.r * 255) + "," + Math.round(a.g * 255) + "," + Math.round(a.b * 255)
            const rgbB = Math.round(b.r * 255) + "," + Math.round(b.g * 255) + "," + Math.round(b.b * 255)
            const layerAlpha = [0.38, 0.62, 0.92]

            for (let g = 0; g < 6; g++) {
                const start = gs[g]
                const end = gs[g + 1]
                if (start >= end)
                    continue
                const alpha = Math.max(0.03, Math.min(1, layerAlpha[g >> 1] * root.cfgOpacity))
                ctx.fillStyle = "rgba(" + ((g & 1) ? rgbB : rgbA) + "," + alpha.toFixed(3) + ")"
                ctx.beginPath()

                for (let i = start; i < end; i++) {
                    const o = i * S
                    const cx = p[o]
                    const cy = p[o + 1]
                    const len = p[o + 3]
                    const ph = p[o + 7]

                    const rot = Math.sin(t * p[o + 8] + ph) * 0.9 * tum + t * p[o + 10] * tum + ph * 0.3
                    const flip = 1 - (1 - Math.max(0.2, Math.abs(Math.cos(t * p[o + 9] + ph)))) * tum
                    const c = Math.cos(rot)
                    const s = Math.sin(rot)

                    for (let k = 0; k < 9; k++) {
                        const px = T[2 * k] * len * flip
                        const py = T[2 * k + 1] * len
                        X[k] = cx + px * c - py * s
                        Y[k] = cy + px * s + py * c
                    }
                    ctx.moveTo(X[0], Y[0])
                    ctx.bezierCurveTo(X[1], Y[1], X[2], Y[2], X[3], Y[3])
                    ctx.quadraticCurveTo(X[4], Y[4], X[5], Y[5])
                    ctx.bezierCurveTo(X[6], Y[6], X[7], Y[7], X[8], Y[8])
                }
                ctx.fill()
            }
        }
    }

    Timer {
        interval: 33
        repeat: true
        running: root.active
        onRunningChanged: if (running) root._last = 0
        onTriggered: root._step()
    }

    // ── Ajustes rápidos (modo edición) ────────────────────────
    editPopoverContent: Component {
        ColumnLayout {
            id: sakuraQuickRoot
            readonly property string path: "background.widgets.custom.sakura-live."
            spacing: 14

            component SakuraSlider: WidgetQuickSlider {
                id: sakuraSlider
                required property string key
                required property int minimum
                required property int maximum
                property int step: 5
                property real fallback: minimum
                property string suffix: ""
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                from: sakuraSlider.minimum
                to: sakuraSlider.maximum
                stepSize: sakuraSlider.step
                unit: sakuraSlider.suffix
                value: {
                    const v = Number(Config.getNestedValue("background.widgets.custom.sakura-live." + sakuraSlider.key, sakuraSlider.fallback))
                    return v >= sakuraSlider.minimum && v <= sakuraSlider.maximum ? v : sakuraSlider.fallback
                }
                onCommitted: v => Config.setNestedValue("background.widgets.custom.sakura-live." + sakuraSlider.key, Math.round(v))
            }

            WidgetQuickSection {
                title: Translation.tr("Sakura")
                SakuraSlider {
                    title: Translation.tr("Pétalos")
                    key: "drops"
                    minimum: 6
                    maximum: 160
                    step: 2
                    fallback: 45
                }
                SakuraSlider {
                    title: Translation.tr("Velocidad")
                    key: "speed"
                    minimum: 25
                    maximum: 300
                    step: 5
                    fallback: 100
                    suffix: "%"
                }
                SakuraSlider {
                    title: Translation.tr("Opacidad")
                    key: "dropOpacity"
                    minimum: 5
                    maximum: 100
                    step: 5
                    fallback: 85
                    suffix: "%"
                }
                SakuraSlider {
                    title: Translation.tr("Tamaño")
                    key: "dropLength"
                    minimum: 40
                    maximum: 250
                    step: 10
                    fallback: 100
                    suffix: "%"
                }
                SakuraSlider {
                    title: Translation.tr("Viento")
                    key: "wind"
                    minimum: 0
                    maximum: 100
                    step: 5
                    fallback: 40
                    suffix: "%"
                }
                SakuraSlider {
                    title: Translation.tr("Giro")
                    key: "tumble"
                    minimum: 0
                    maximum: 100
                    step: 5
                    fallback: 60
                    suffix: "%"
                }
            }
        }
    }
}
