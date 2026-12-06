// Plumas Vivas — custom iNiR desktop widget
// Plumas blancas que flotan, giran y se balancean por toda la pantalla, en tres
// capas de profundidad, con ráfagas de viento y polvo de luz opcional.
// Tinte tomado del tema. No cuesta nada mientras el widget esté oculto.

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

    configEntryName: "custom.feather-live"
    defaultConfig: ({
        placementStrategy: "free", widgetScale: 100, widgetOpacity: 100,
        colorMode: "auto", dim: 0,
        x: 0, y: 0,
        drops: 26, speed: 100, dropOpacity: 85, dropLength: 100,
        wind: 30, tumble: 60, dust: true
    })

    // ── Config ────────────────────────────────────────────────
    // drops = cantidad de plumas · dropLength = tamaño · tumble = cuánto giran
    readonly property int cfgDrops: {
        const v = Number(root._readConfigKey("drops") ?? 26)
        return Math.max(4, Math.min(120, Math.round(Number.isFinite(v) ? v : 26)))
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
        const v = Number(root._readConfigKey("wind") ?? 30)
        return Math.max(0, Math.min(100, Number.isFinite(v) ? v : 30)) / 100
    }
    readonly property real cfgTumble: {
        const v = Number(root._readConfigKey("tumble") ?? 60)
        return Math.max(0, Math.min(100, Number.isFinite(v) ? v : 60)) / 100
    }
    readonly property bool cfgDust: Boolean(root._readConfigKey("dust") ?? true)

    onCfgDropsChanged: reseedTimer.restart()
    onCfgSizeFactorChanged: reseedTimer.restart()
    onCfgDustChanged: reseedTimer.restart()

    readonly property bool active: root.visible

    // Blanco con un toque del color del tema
    readonly property color featherColor: ColorUtils.mix(Qt.rgba(1, 1, 1, 1), Appearance.colors.colPrimary, 0.93)

    // ── Geometría (tamaño libre; por defecto cubre 1920x1080) ──
    implicitWidth: Math.round(Number(root._readConfigKey("contentWidth") ?? 1920) * root.scaleFactor)
    implicitHeight: Math.round(Number(root._readConfigKey("contentHeight") ?? 1080) * root.scaleFactor)
    resizeMinWidth: 200
    resizeMinHeight: 150
    resizableAxes: ({ width: "contentWidth", height: "contentHeight" })

    // ── Partículas ────────────────────────────────────────────
    property var _feathers: []
    property var _motes: []
    property real _time: 0
    property real _last: 0

    function _reseed(): void {
        const w = Math.max(1, featherCanvas.width)
        const h = Math.max(1, featherCanvas.height)
        const sf = root.scaleFactor
        const arr = []
        for (let i = 0; i < root.cfgDrops; i++) {
            // z: 0 = lejos (chica, tenue, lenta) · 1 = cerca (grande, nítida)
            const z = Math.pow(Math.random(), 1.2)
            arr.push({
                x: Math.random() * w,
                y: Math.random() * h,
                z: z,
                len: (16 + z * 34) * sf * root.cfgSizeFactor,
                sp: h * (0.035 + 0.06 * z) * (0.75 + Math.random() * 0.5),
                a: 0.3 + z * 0.65,
                ph: Math.random() * 6.283,
                sw: 0.3 + Math.random() * 0.6,
                amp: (30 + Math.random() * 50) * (0.5 + z) * sf,
                rot0: Math.random() * 6.283,
                rf: 0.5 + Math.random() * 0.9,
                rs: (Math.random() - 0.5) * 0.5,
                ff: 0.6 + Math.random() * 1.2,
                lift: 0.5 + Math.random() * 0.6
            })
        }
        root._feathers = arr

        const m = []
        const nm = root.cfgDust ? 40 : 0
        for (let j = 0; j < nm; j++) {
            m.push({
                x: Math.random() * w,
                y: Math.random() * h,
                r: (1.2 + Math.random() * 2.6) * sf,
                vx: (Math.random() - 0.5) * 8 * sf,
                vy: (Math.random() - 0.5) * 12 * sf,
                tw: 0.6 + Math.random() * 1.8,
                ph: Math.random() * 6.283,
                a: 0.25 + Math.random() * 0.6
            })
        }
        root._motes = m
    }

    function _step(): void {
        const w = featherCanvas.width
        const h = featherCanvas.height
        const now = Date.now()
        let dt = root._last > 0 ? (now - root._last) / 1000 : 0.033
        root._last = now
        dt = Math.max(0.001, Math.min(0.05, dt))
        const sdt = dt * root.cfgSpeed
        root._time += sdt

        const t = root._time
        const gust = 0.5 + 0.5 * Math.sin(t * 0.19) + 0.25 * Math.sin(t * 0.63 + 1.1)
        const wind = root.cfgWind * gust * w * 0.03

        const fs = root._feathers
        for (let i = 0; i < fs.length; i++) {
            const f = fs[i]
            // Flotan: la caída se frena y casi se detiene cuando "planean"
            const glide = 1 - f.lift * (0.5 + 0.5 * Math.sin(t * 0.6 + f.ph)) * 0.8
            f.y += f.sp * glide * sdt
            f.x += (Math.cos(t * f.sw + f.ph) * f.amp * f.sw + wind * (0.3 + f.z)) * sdt
            const m = f.len * 1.5
            if (f.y > h + m) {
                f.y = -m - Math.random() * h * 0.15
                f.x = Math.random() * w
            }
            if (f.x > w + m)
                f.x = -m
            else if (f.x < -m)
                f.x = w + m
        }

        const ms = root._motes
        for (let j = 0; j < ms.length; j++) {
            const p = ms[j]
            p.x += (p.vx + wind * 0.2) * sdt
            p.y += p.vy * sdt
            if (p.x > w + 10) p.x = -10
            else if (p.x < -10) p.x = w + 10
            if (p.y > h + 10) p.y = -10
            else if (p.y < -10) p.y = h + 10
        }
        featherCanvas.requestPaint()
    }

    function _drawFeather(ctx, f, rgb, alpha, t): void {
        const L = f.len
        const W = L * 0.27
        const flip = Math.max(0.24, Math.abs(Math.cos(t * f.ff + f.ph)))
        const tilt = f.rot0 * 0.15 + Math.sin(t * f.rf + f.ph) * 0.75 * root.cfgTumble
                     + t * f.rs * root.cfgTumble

        ctx.save()
        ctx.translate(f.x, f.y)
        ctx.rotate(tilt)
        ctx.scale(1 - (1 - flip) * root.cfgTumble, 1)

        // Vane (la parte con barbas): forma de hoja un poco asimétrica
        const g = ctx.createLinearGradient(0, -L / 2, 0, L / 2)
        g.addColorStop(0, "rgba(" + rgb + "," + (alpha * 0.95).toFixed(3) + ")")
        g.addColorStop(0.6, "rgba(" + rgb + "," + (alpha * 0.7).toFixed(3) + ")")
        g.addColorStop(1, "rgba(" + rgb + "," + (alpha * 0.3).toFixed(3) + ")")
        ctx.fillStyle = g
        ctx.beginPath()
        ctx.moveTo(0, L / 2)
        ctx.bezierCurveTo(W * 1.0, L * 0.25, W * 0.9, -L * 0.3, 0, -L / 2)
        ctx.bezierCurveTo(-W * 0.7, -L * 0.25, -W * 1.1, L * 0.2, 0, L / 2)
        ctx.closePath()
        ctx.fill()

        // Barbas (solo en las cercanas, donde se aprecian)
        if (L > 26) {
            ctx.strokeStyle = "rgba(" + rgb + "," + (alpha * 0.28).toFixed(3) + ")"
            ctx.lineWidth = Math.max(0.5, L * 0.012)
            ctx.beginPath()
            for (let k = 1; k <= 7; k++) {
                const ty = L / 2 - k * L * 0.12
                const bw = Math.sin(Math.PI * k / 8) * W * 0.85
                ctx.moveTo(0, ty)
                ctx.lineTo(bw, ty - bw * 0.9)
                ctx.moveTo(0, ty)
                ctx.lineTo(-bw, ty - bw * 0.9)
            }
            ctx.stroke()
        }

        // Cálamo (el eje central, que sobresale por la base)
        ctx.strokeStyle = "rgba(" + rgb + "," + (alpha * 0.85).toFixed(3) + ")"
        ctx.lineWidth = Math.max(0.8, L * 0.022)
        ctx.lineCap = "round"
        ctx.beginPath()
        ctx.moveTo(0, L / 2 + L * 0.14)
        ctx.quadraticCurveTo(W * 0.12, 0, 0, -L * 0.47)
        ctx.stroke()
        ctx.restore()
    }

    Timer {
        id: reseedTimer
        interval: 120
        repeat: false
        onTriggered: root._reseed()
    }

    Canvas {
        id: featherCanvas
        anchors.fill: parent
        visible: root.active
        renderStrategy: Canvas.Cooperative

        onWidthChanged: reseedTimer.restart()
        onHeightChanged: reseedTimer.restart()
        Component.onCompleted: root._reseed()

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (!root.active)
                return
            const c = root.featherColor
            const rgb = Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255)
            const t = root._time

            // Polvo de luz (detrás de las plumas)
            const ms = root._motes
            for (let j = 0; j < ms.length; j++) {
                const p = ms[j]
                const tw = 0.5 + 0.5 * Math.sin(t * p.tw + p.ph)
                const a = Math.max(0.02, Math.min(1, p.a * tw * root.cfgOpacity))
                const R = p.r * 3
                const g = ctx.createRadialGradient(p.x, p.y, 0, p.x, p.y, R)
                g.addColorStop(0, "rgba(" + rgb + "," + a.toFixed(3) + ")")
                g.addColorStop(1, "rgba(" + rgb + ",0)")
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.arc(p.x, p.y, R, 0, 6.2832)
                ctx.fill()
            }

            // Plumas: primero las lejanas, al final las cercanas
            const fs = root._feathers
            const order = fs.slice().sort((a, b) => a.z - b.z)
            for (let i = 0; i < order.length; i++) {
                const f = order[i]
                const alpha = Math.max(0.03, Math.min(1, f.a * root.cfgOpacity))
                root._drawFeather(ctx, f, rgb, alpha, t)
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
            id: featherQuickRoot
            readonly property string path: "background.widgets.custom.feather-live."
            spacing: 14

            component FeatherSlider: WidgetQuickSlider {
                id: featherSlider
                required property string key
                required property int minimum
                required property int maximum
                property int step: 5
                property real fallback: minimum
                property string suffix: ""
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                from: featherSlider.minimum
                to: featherSlider.maximum
                stepSize: featherSlider.step
                unit: featherSlider.suffix
                value: {
                    const v = Number(Config.getNestedValue("background.widgets.custom.feather-live." + featherSlider.key, featherSlider.fallback))
                    return v >= featherSlider.minimum && v <= featherSlider.maximum ? v : featherSlider.fallback
                }
                onCommitted: v => Config.setNestedValue("background.widgets.custom.feather-live." + featherSlider.key, Math.round(v))
            }

            WidgetQuickSection {
                title: Translation.tr("Plumas")
                FeatherSlider {
                    title: Translation.tr("Plumas")
                    key: "drops"
                    minimum: 4
                    maximum: 120
                    step: 2
                    fallback: 26
                }
                FeatherSlider {
                    title: Translation.tr("Velocidad")
                    key: "speed"
                    minimum: 25
                    maximum: 300
                    step: 5
                    fallback: 100
                    suffix: "%"
                }
                FeatherSlider {
                    title: Translation.tr("Opacidad")
                    key: "dropOpacity"
                    minimum: 5
                    maximum: 100
                    step: 5
                    fallback: 85
                    suffix: "%"
                }
                FeatherSlider {
                    title: Translation.tr("Tamaño")
                    key: "dropLength"
                    minimum: 40
                    maximum: 250
                    step: 10
                    fallback: 100
                    suffix: "%"
                }
                FeatherSlider {
                    title: Translation.tr("Viento")
                    key: "wind"
                    minimum: 0
                    maximum: 100
                    step: 5
                    fallback: 30
                    suffix: "%"
                }
                FeatherSlider {
                    title: Translation.tr("Giro")
                    key: "tumble"
                    minimum: 0
                    maximum: 100
                    step: 5
                    fallback: 60
                    suffix: "%"
                }
                WidgetQuickToggle {
                    iconName: "auto_awesome"
                    label: Translation.tr("Polvo de luz")
                    checked: Config.getNestedValue(featherQuickRoot.path + "dust", true)
                    onToggled: Config.setNestedValue(featherQuickRoot.path + "dust", !checked)
                }
            }
        }
    }
}
