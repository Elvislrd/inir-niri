// Nieve Viva — custom iNiR desktop widget (edición Navidad: nieve)
// Nieve cayendo en tres capas de profundidad: copos suaves y brillantes,
// cristales de seis puntas que giran, viento que sopla en ráfagas y destello.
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

    configEntryName: "custom.snow-live"
    defaultConfig: ({
        placementStrategy: "free", widgetScale: 100, widgetOpacity: 100,
        colorMode: "auto", dim: 0,
        x: 0, y: 0,
        drops: 130, speed: 100, dropOpacity: 85, dropLength: 100, always: true,
        wind: 35, crystals: true
    })

    // ── Config ────────────────────────────────────────────────
    // drops = cantidad de copos · dropLength = tamaño de los copos
    readonly property int cfgDrops: {
        const v = Number(root._readConfigKey("drops") ?? 130)
        return Math.max(10, Math.min(400, Math.round(Number.isFinite(v) ? v : 130)))
    }
    readonly property real cfgSpeed: {
        const v = Number(root._readConfigKey("speed") ?? 100)
        return Math.max(0.25, Math.min(3, (Number.isFinite(v) ? v : 100) / 100))
    }
    readonly property real cfgDropOpacity: {
        const v = Number(root._readConfigKey("dropOpacity") ?? 85)
        return Math.max(0.05, Math.min(1, (Number.isFinite(v) ? v : 85) / 100))
    }
    readonly property real cfgSizeFactor: {
        const v = Number(root._readConfigKey("dropLength") ?? 100)
        return Math.max(0.4, Math.min(2.5, (Number.isFinite(v) ? v : 100) / 100))
    }
    readonly property real cfgWind: {
        const v = Number(root._readConfigKey("wind") ?? 35)
        return Math.max(0, Math.min(100, Number.isFinite(v) ? v : 35)) / 100
    }
    readonly property bool cfgCrystals: Boolean(root._readConfigKey("crystals") ?? true)
    readonly property bool cfgAlways: Boolean(root._readConfigKey("always") ?? true)

    onCfgDropsChanged: reseedTimer.restart()
    onCfgSizeFactorChanged: reseedTimer.restart()
    onCfgCrystalsChanged: reseedTimer.restart()

    // ── Detección de nieve (códigos WWO) por si "Siempre activa" está apagado ──
    readonly property var snowCodes: ["179", "182", "185", "227", "230", "281", "284",
        "317", "320", "323", "326", "329", "332", "335", "338", "350", "362", "365",
        "368", "371", "374", "377", "392", "395"]
    readonly property bool weatherSnowing: {
        if (!Weather.enabled)
            return false
        const code = String(Weather.data ? Weather.data.wCode : "")
        return root.snowCodes.indexOf(code) >= 0
    }
    readonly property bool active: root.visible && (root.cfgAlways || root.weatherSnowing)

    // Blanco con un toque del color del tema
    readonly property color snowColor: ColorUtils.mix(Qt.rgba(1, 1, 1, 1), Appearance.colors.colPrimary, 0.9)

    // ── Geometría (tamaño libre; por defecto cubre 1920x1080) ──
    implicitWidth: Math.round(Number(root._readConfigKey("contentWidth") ?? 1920) * root.scaleFactor)
    implicitHeight: Math.round(Number(root._readConfigKey("contentHeight") ?? 1080) * root.scaleFactor)
    resizeMinWidth: 200
    resizeMinHeight: 150
    resizableAxes: ({ width: "contentWidth", height: "contentHeight" })

    // ── Partículas ────────────────────────────────────────────
    property var _flakes: []
    property real _time: 0
    property real _last: 0

    function _reseed(): void {
        const w = Math.max(1, snowCanvas.width)
        const h = Math.max(1, snowCanvas.height)
        const sf = root.scaleFactor
        const arr = []
        for (let i = 0; i < root.cfgDrops; i++) {
            // z: 0 = lejos (chico, lento, tenue) · 1 = cerca (grande, rápido, nítido)
            const z = Math.pow(Math.random(), 1.35)
            arr.push({
                x: Math.random() * w,
                y: Math.random() * h,
                z: z,
                r: (0.9 + z * 3.4) * sf * root.cfgSizeFactor,
                sp: h * (0.055 + 0.10 * z) * (0.8 + Math.random() * 0.4),
                a: 0.35 + z * 0.6,
                ph: Math.random() * 6.283,
                sw: 0.4 + Math.random() * 0.9,
                amp: (8 + Math.random() * 22) * (0.5 + z) * sf,
                tw: 1.2 + Math.random() * 2.5,
                rot: Math.random() * 6.283,
                rs: (Math.random() - 0.5) * 0.9,
                cry: z > 0.7 && Math.random() < 0.55
            })
        }
        root._flakes = arr
    }

    function _step(): void {
        const w = snowCanvas.width
        const h = snowCanvas.height
        const now = Date.now()
        let dt = root._last > 0 ? (now - root._last) / 1000 : 0.033
        root._last = now
        dt = Math.max(0.001, Math.min(0.05, dt))
        root._time += dt * root.cfgSpeed

        const t = root._time
        const sdt = dt * root.cfgSpeed
        // Ráfagas lentas y suaves
        const gust = 0.5 + 0.5 * Math.sin(t * 0.23) + 0.25 * Math.sin(t * 0.71 + 1.3)
        const wind = root.cfgWind * gust * w * 0.035

        const flakes = root._flakes
        for (let i = 0; i < flakes.length; i++) {
            const f = flakes[i]
            f.y += f.sp * sdt
            f.x += (Math.cos(t * f.sw + f.ph) * f.amp * f.sw + wind * (0.35 + f.z)) * sdt
            f.rot += f.rs * sdt
            const m = f.r * 3
            if (f.y > h + m) {
                f.y = -m - Math.random() * h * 0.1
                f.x = Math.random() * w
            }
            if (f.x > w + m)
                f.x = -m
            else if (f.x < -m)
                f.x = w + m
        }
        snowCanvas.requestPaint()
    }

    Timer {
        id: reseedTimer
        interval: 120
        repeat: false
        onTriggered: root._reseed()
    }

    Canvas {
        id: snowCanvas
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
            const c = root.snowColor
            const rgb = Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255)
            const flakes = root._flakes
            const t = root._time
            ctx.lineCap = "round"

            for (let i = 0; i < flakes.length; i++) {
                const f = flakes[i]
                const twinkle = 0.82 + 0.18 * Math.sin(t * f.tw + f.ph)
                const alpha = Math.max(0.03, Math.min(1, f.a * root.cfgDropOpacity * twinkle))

                if (f.cry && root.cfgCrystals) {
                    // Cristal de seis puntas con halo suave
                    const R = f.r * 2.4
                    const halo = ctx.createRadialGradient(f.x, f.y, 0, f.x, f.y, R * 1.6)
                    halo.addColorStop(0, "rgba(" + rgb + "," + (alpha * 0.45).toFixed(3) + ")")
                    halo.addColorStop(1, "rgba(" + rgb + ",0)")
                    ctx.fillStyle = halo
                    ctx.beginPath()
                    ctx.arc(f.x, f.y, R * 1.6, 0, 6.2832)
                    ctx.fill()

                    ctx.save()
                    ctx.translate(f.x, f.y)
                    ctx.rotate(f.rot)
                    ctx.strokeStyle = "rgba(" + rgb + "," + alpha.toFixed(3) + ")"
                    ctx.lineWidth = Math.max(0.8, f.r * 0.2)
                    for (let k = 0; k < 6; k++) {
                        ctx.rotate(1.0472)
                        ctx.beginPath()
                        ctx.moveTo(0, 0)
                        ctx.lineTo(0, -R)
                        ctx.moveTo(0, -R * 0.55)
                        ctx.lineTo(R * 0.28, -R * 0.82)
                        ctx.moveTo(0, -R * 0.55)
                        ctx.lineTo(-R * 0.28, -R * 0.82)
                        ctx.stroke()
                    }
                    ctx.restore()
                } else if (f.r > 2.2) {
                    // Copo suave: núcleo blanco que se difumina
                    const R = f.r * 1.8
                    const g = ctx.createRadialGradient(f.x, f.y, 0, f.x, f.y, R)
                    g.addColorStop(0, "rgba(" + rgb + "," + alpha.toFixed(3) + ")")
                    g.addColorStop(0.45, "rgba(" + rgb + "," + (alpha * 0.55).toFixed(3) + ")")
                    g.addColorStop(1, "rgba(" + rgb + ",0)")
                    ctx.fillStyle = g
                    ctx.beginPath()
                    ctx.arc(f.x, f.y, R, 0, 6.2832)
                    ctx.fill()
                } else {
                    // Copo lejano: puntito barato
                    ctx.fillStyle = "rgba(" + rgb + "," + alpha.toFixed(3) + ")"
                    ctx.beginPath()
                    ctx.arc(f.x, f.y, Math.max(0.7, f.r), 0, 6.2832)
                    ctx.fill()
                }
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
            id: snowQuickRoot
            readonly property string path: "background.widgets.custom.snow-live."
            spacing: 14

            component SnowSlider: WidgetQuickSlider {
                id: snowSlider
                required property string key
                required property int minimum
                required property int maximum
                property int step: 5
                property real fallback: minimum
                property string suffix: ""
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.maximumWidth: Number.POSITIVE_INFINITY
                from: snowSlider.minimum
                to: snowSlider.maximum
                stepSize: snowSlider.step
                unit: snowSlider.suffix
                value: {
                    const v = Number(Config.getNestedValue("background.widgets.custom.snow-live." + snowSlider.key, snowSlider.fallback))
                    return v >= snowSlider.minimum && v <= snowSlider.maximum ? v : snowSlider.fallback
                }
                onCommitted: v => Config.setNestedValue("background.widgets.custom.snow-live." + snowSlider.key, Math.round(v))
            }

            WidgetQuickSection {
                title: Translation.tr("Nieve")
                SnowSlider {
                    title: Translation.tr("Copos")
                    key: "drops"
                    minimum: 10
                    maximum: 400
                    step: 10
                    fallback: 130
                }
                SnowSlider {
                    title: Translation.tr("Velocidad")
                    key: "speed"
                    minimum: 25
                    maximum: 300
                    step: 5
                    fallback: 100
                    suffix: "%"
                }
                SnowSlider {
                    title: Translation.tr("Opacidad")
                    key: "dropOpacity"
                    minimum: 5
                    maximum: 100
                    step: 5
                    fallback: 85
                    suffix: "%"
                }
                SnowSlider {
                    title: Translation.tr("Tamaño")
                    key: "dropLength"
                    minimum: 40
                    maximum: 250
                    step: 10
                    fallback: 100
                    suffix: "%"
                }
                SnowSlider {
                    title: Translation.tr("Viento")
                    key: "wind"
                    minimum: 0
                    maximum: 100
                    step: 5
                    fallback: 35
                    suffix: "%"
                }
                WidgetQuickToggle {
                    iconName: "ac_unit"
                    label: Translation.tr("Cristales")
                    checked: Config.getNestedValue(snowQuickRoot.path + "crystals", true)
                    onToggled: Config.setNestedValue(snowQuickRoot.path + "crystals", !checked)
                }
                WidgetQuickToggle {
                    iconName: "snowing"
                    label: Translation.tr("Siempre activa")
                    checked: Config.getNestedValue(snowQuickRoot.path + "always", true)
                    onToggled: Config.setNestedValue(snowQuickRoot.path + "always", !checked)
                }
            }
        }
    }
}
