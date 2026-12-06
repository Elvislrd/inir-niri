import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

LazyLoader {
    id: root

    property Item hoverTarget
    property bool hoverActivates: true
    property bool closeOnOutsideClick: false
    property bool popupHovered: false
    default property Item contentItem
    property real popupBackgroundMargin: 0
    // Opt-in: draw the Liquid lens behind the popup (only the popups that ask for it).
    property bool liquidGlass: false
    readonly property bool _liquidActive: root.liquidGlass && Appearance.liquidEverywhere

    // Sticky mode (opt-in): the popup opens on hover like always, but stays open
    // while the pointer is over the target OR over the popup itself. It closes
    // stickyGraceMs after the pointer has left both (the grace bridges the small
    // gap between the bar and the popup). Other popups are unaffected.
    property bool sticky: false
    property int stickyGraceMs: 450
    property bool held: false
    readonly property bool hoverNow: !!(root.hoverActivates && root.hoverTarget && (root.hoverTarget.containsMouse ?? root.hoverTarget.buttonHovered ?? false))

    signal requestClose()

    active: root.sticky ? (root.hoverNow || root.held) : root.hoverNow
    onActiveChanged: {
        if (root.sticky)
            console.log("[STICKY] active ->", root.active);
        if (!root.active)
            root.popupHovered = false;
    }

    onHoverNowChanged: {
        if (!root.sticky)
            return;
        console.log("[STICKY] hoverNow ->", root.hoverNow, "| popupHovered:", root.popupHovered, "| held:", root.held);
        if (root.hoverNow)
            root.held = true;
    }
    onPopupHoveredChanged: {
        if (!root.sticky)
            return;
        console.log("[STICKY] popupHovered ->", root.popupHovered, "| hoverNow:", root.hoverNow, "| held:", root.held);
    }
    onRequestClose: root.held = false

    // Fullscreen transparent backdrop for Niri to detect clicks outside
    // (same pattern as ContextMenu / SysTrayMenu)
    // Color must be non-zero alpha so the compositor registers it as a surface,
    // but visually invisible — do not use "transparent" (alpha=0 breaks input)
    PanelWindow {
        id: clickOutsideBackdrop
        visible: root.active && root.closeOnOutsideClick
        color: Qt.rgba(0, 0, 0, 1/255)
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:popup-catcher"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: root.requestClose()
        }
    }

    component: PanelWindow {
        id: popupWindow
        color: "transparent"

        HoverHandler {
            id: popupHoverHandler
            onHoveredChanged: root.popupHovered = hovered
        }

        // Sticky close timer. It lives inside the popup window (which only exists while
        // the popup is open) and is driven by a binding: it runs while the pointer is
        // over neither the target nor the popup, and any hover resets it.
        Timer {
            id: stickyCloseTimer
            interval: root.stickyGraceMs
            repeat: false
            running: root.sticky && !root.hoverNow && !root.popupHovered
            onTriggered: {
                console.log("[STICKY] close timer fired -> closing");
                root.held = false;
            }
        }

        anchors.left: !(Config.options?.material.bar?.vertical ?? false) || ((Config.options?.material.bar?.vertical ?? false) && !(Config.options?.material.bar?.bottom ?? false))
        anchors.right: (Config.options?.material.bar?.vertical ?? false) && (Config.options?.material.bar?.bottom ?? false)
        anchors.top: (Config.options?.material.bar?.vertical ?? false) || (!(Config.options?.material.bar?.vertical ?? false) && !(Config.options?.material.bar?.bottom ?? false))
        anchors.bottom: !(Config.options?.material.bar?.vertical ?? false) && (Config.options?.material.bar?.bottom ?? false)

        implicitWidth: popupBackground.implicitWidth + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin
        implicitHeight: popupBackground.implicitHeight + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin

        readonly property real centeredLeft: {
            const margin = Appearance.sizes.elevationMargin
            const base = root.QsWindow?.mapFromItem(
                root.hoverTarget,
                ((root.hoverTarget?.width ?? 0) - popupBackground.implicitWidth) / 2,
                0
            ).x ?? margin
            const maxLeft = Math.max(margin,
                (popupWindow.screen?.width ?? popupBackground.implicitWidth)
                - popupBackground.implicitWidth - margin)
            return Math.max(margin, Math.min(base, maxLeft))
        }

        readonly property real centeredTop: {
            const margin = Appearance.sizes.elevationMargin
            const base = root.QsWindow?.mapFromItem(
                root.hoverTarget,
                0,
                ((root.hoverTarget?.height ?? 0) - popupBackground.implicitHeight) / 2
            ).y ?? margin
            const maxTop = Math.max(margin,
                (popupWindow.screen?.height ?? popupBackground.implicitHeight)
                - popupBackground.implicitHeight - margin)
            return Math.max(margin, Math.min(base, maxTop))
        }

        mask: Region {
            item: popupBackground
        }

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        margins {
            left: {
                if (!(Config.options?.material?.bar?.vertical ?? false))
                    return popupWindow.centeredLeft
                return Appearance.sizes.verticalBarWidth
            }
            top: {
                if (!(Config.options?.material?.bar?.vertical ?? false)) return Appearance.sizes.barHeight;
                return popupWindow.centeredTop
            }
            right: Appearance.sizes.verticalBarWidth
            bottom: Appearance.sizes.barHeight
        }
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay

        // Blur nativo del compositor debajo de la forma del popup (como el sidebar).
        property Region popupBlurRegion: Region {
            x: Math.round(popupBackground.x)
            y: Math.round(popupBackground.y)
            width: Math.round(popupBackground.width)
            height: Math.round(popupBackground.height)
            radius: Math.round(popupBackground.radius)
        }
        BackgroundEffect.blurRegion: CompositorService.blurRegions ? popupBlurRegion : null

        StyledRectangularShadow {
            target: popupBackground
            visible: !(CompositorService.blurRegions && Appearance.effectsEnabled) && !root._liquidActive
        }

        // Liquid lens: same plate geometry as the popup background, drawn underneath the content.
        GlassBackground {
            id: popupGlass
            anchors.fill: popupBackground
            z: 0
            visible: root._liquidActive
            forceBackdrop: true
            followWindow: true
            fallbackColor: popupBackground._baseBg
            overlayColor: popupBackground._baseBg
            auroraTransparency: Appearance.aurora.popupTransparentize
            radius: popupBackground.radius
        }

        Rectangle {
            id: popupBackground
            z: 1
            readonly property real margin: 10

            property bool _shown: false
            Component.onCompleted: _shown = true

            opacity: _shown ? 1 : 0
            scale: _shown ? 1.0 : 0.88
            transformOrigin: (Config.options?.material?.bar?.bottom ?? false) ? Item.Bottom : Item.Top

            Behavior on opacity {
                enabled: Appearance.animationsEnabled
                NumberAnimation { duration: Appearance.animation.elementMoveFast.duration; easing.type: Appearance.animation.elementMoveFast.type; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
            }
            Behavior on scale {
                enabled: Appearance.animationsEnabled
                NumberAnimation { duration: Appearance.animation.elementMoveFast.duration; easing.type: Appearance.animation.elementMoveFast.type; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
            }
            anchors {
                fill: parent
                leftMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.left)
                rightMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.right)
                topMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.top)
                bottomMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.bottom)
            }
            implicitWidth: root.contentItem.implicitWidth + margin * 2
            implicitHeight: root.contentItem.implicitHeight + margin * 2
            readonly property color _baseBg: Appearance.regaliaEverywhere ? Appearance.regalia.bg2
                : Appearance.angelEverywhere ? Appearance.angel.colGlassPopup
                : Appearance.inirEverywhere ? Appearance.inir.colLayer2
                : Appearance.colors.colSurfaceContainer
            color: root._liquidActive ? "transparent" : popupBackground._baseBg
            radius: Appearance.regaliaEverywhere ? Appearance.regalia.roundNormal
                : Appearance.angelEverywhere ? Appearance.angel.roundingNormal
                : Appearance.inirEverywhere ? Appearance.inir.roundingNormal : Appearance.rounding.small
            children: [root.contentItem]

            border.width: root._liquidActive ? 0 : (Appearance.regaliaEverywhere ? 0 : 1)
            border.color: Appearance.angelEverywhere ? Appearance.angel.colBorder
                : Appearance.inirEverywhere ? Appearance.inir.colBorder 
                : Appearance.colors.colLayer0Border
        }

        PopupDust {
            anchors.fill: popupBackground
            anchors.margins: 6
            z: 100
            opacity: popupBackground.opacity
            running: root.active && popupWindow.visible
        }
    }
}
