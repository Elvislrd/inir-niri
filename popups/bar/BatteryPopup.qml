pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Quickshell.Services.UPower as UP
import QtQuick
import QtQuick.Layouts

/**
 * BatteryPopup — Órbita musical v2
 *
 *  · Centro: disco que gira (portada) + tiempo grande + título/artista + ecualizador.
 *  · Órbita punteada: progreso real de la canción (se ilumina con el avance).
 *  · Tarjetas de cristal en órbita: las SIGUIENTES canciones (cola de YtMusic).
 *      - Arrastra la órbita (o usa la rueda) para girarla, con inercia.
 *      - Clic en una tarjeta  → suena y pasa al centro.
 *      - Clic en el disco     → la órbita gira y trae otras canciones de la cola.
 *  · Órbita 3D inclinada con perspectiva y tarjetas que giran hacia el centro.
 *  · Forma de onda con reflejo, medidor de batería (pasa el mouse), estrellitas, anillos tipo sonar,
 *    paralaje con el mouse y letras tipo karaoke con el color del tema.
 *  · Letras sincronizadas (lrclib.net): clic en una línea = saltar ahí.
 *
 *  Todo con los colores del tema.
 */
StyledPopup {
    id: root
    liquidGlass: true

    property bool grace: false
    readonly property bool hovering: root.hoverTarget ? (root.hoverTarget.containsMouse ?? false) : false
    onHoveringChanged: {
        if (!root.hovering && !root.popupHovered) {
            root.grace = true;
            body.graceTimer.restart();
        } else {
            root.grace = false;
        }
    }
    onPopupHoveredChanged: {
        if (root.popupHovered) {
            root.grace = false;
        } else if (!root.hovering && root.active) {
            root.grace = true;
            body.graceTimer.restart();
        }
    }
    active: root.hoverActivates && root.hoverTarget && (root.hovering || root.popupHovered || root.grace)

    Item {
        id: body
        implicitWidth: 780
        implicitHeight: col.implicitHeight
        anchors.centerIn: parent

        property alias graceTimer: graceTimerObj
        readonly property bool live: root.active

        // animation state
        property real ft: 0
        property real spinAngle: 0
        property real spinVel: 0
        property real driftK: 1
        property real vinyl: 0
        property real dispLevel: 0
        property real fracShown: 0
        property real posVal: 0
        property real posAt: 0
        property string toast: ""

        // drag state
        property bool dragging: false
        property bool dragMoved: false
        property real dragSX: 0
        property real dragSY: 0
        property real dragLast: 0

        // orbit / music state
        property var files: []
        property var orbit: []
        property int pageIdx: 0
        property int hoverNode: -1
        property bool centerHover: false
        property bool scanned: false
        property var picked: null
        property string pickedFrom: ""

        // lyrics
        property var lyLines: []
        property var lyPlain: []
        property string lyState: "idle"
        property var lyCache: ({})

        // ── Theme tokens ─────────────────────────────────────
        readonly property color colAccent: Appearance.inirEverywhere && Appearance.inir
            ? Appearance.inir.colPrimary : Appearance.colors.colPrimary
        readonly property color colAccent2: body.colAccent
        readonly property color colWarm: ColorUtils.mix("#ffb454", body.colAccent, 0.55)
        readonly property color colText: ColorUtils.mix("#ffffff", body.colAccent, 0.80)
        readonly property color colMuted: ColorUtils.applyAlpha(body.colText, 0.62)
        readonly property color colFaint: ColorUtils.applyAlpha(body.colText, 0.34)
        readonly property color colOnAccent: body.colAccent.hslLightness > 0.6 ? "#0d0d12" : "#ffffff"
        readonly property color colCore: ColorUtils.mix("#ffffff", body.colAccent2, 0.72)
        readonly property color colGlass: ColorUtils.applyAlpha(Appearance.colors.colLayer2, 0.42)
        readonly property string lyFont: "cursive"   // cambia por "Dancing Script", "Caveat"… si tienes una fuente cursiva instalada
        property real lift: 20                        // cuánto se "levanta" el frente de la órbita (3D)
        readonly property int starCount: 34           // estrellitas de fondo (0 = sin estrellas)
        property real px: 0                           // paralaje del mouse (-1..1)
        property real py: 0
        property real paintedPx: 0
        property real paintedPy: 0
        property real livePos: 0
        property int tickN: 0

        // ── Battery ──────────────────────────────────────────
        readonly property real pct: Math.max(0, Math.min(1, Battery.percentage))
        readonly property bool full: Battery.chargeState === 4
        readonly property bool charging: Battery.isCharging
        readonly property bool plugged: Battery.isPluggedIn
        readonly property bool critical: Battery.isCriticalAndNotCharging
        readonly property bool low: Battery.isLowAndNotCharging
        readonly property real rate: Math.max(0, Battery.energyRate)
        readonly property real timeSec: body.charging ? Battery.timeToFull : Battery.timeToEmpty
        readonly property bool hasTime: !(body.full || body.timeSec <= 0 || body.rate <= 0.01)
        readonly property color levelA: body.critical ? "#ff5a5a" : (body.low ? ColorUtils.mix("#ffa94d", body.colAccent, 0.85) : body.colAccent2)
        readonly property string stateText: body.full ? "completa" : body.charging ? "cargando" : body.plugged ? "conectada" : "en batería"

        // ── Media ────────────────────────────────────────────
        // El bar ya decide qué reproductor manda (prioriza el que suena y
        // descarta duplicados). Reusar esa elección es lo que conecta el popup
        // con Elisyum en vez de con un mpv suelto.
        readonly property var player: {
            const active = MprisController.activePlayer;
            if (active)
                return active;
            const l = Mpris.players.values;
            if (!l || l.length === 0)
                return null;
            for (let i = 0; i < l.length; i++)
                if (l[i].isPlaying)
                    return l[i];
            return l[0];
        }
        // Elisyum (glasstunes) expone MPRIS igual que el mpv de YtMusic. Si hay
        // un reproductor MPRIS sonando, manda él; YtMusic solo lleva el popup
        // cuando es quien reproduce (o cuando no hay nada más).
        readonly property bool ytActive: YtMusic.currentVideoId !== "" && (YtMusic.isPlaying || !body.player || !body.player.isPlaying)
        readonly property string trackTitle: body.ytActive ? YtMusic.currentTitle : (MprisController.titleOf(body.player) ?? "")
        readonly property string trackArtist: body.ytActive ? YtMusic.currentArtist : (MprisController.artistOf(body.player) ?? "")
        readonly property string trackAlbum: body.ytActive ? "" : (body.player?.trackAlbum ?? "")
        readonly property string trackArt: body.ytActive ? YtMusic.currentThumbnail : (MprisController.artUrlOf(body.player) ?? "")
        readonly property bool playing: body.ytActive ? YtMusic.isPlaying : (body.player?.isPlaying ?? false)
        readonly property real trackLen: body.ytActive ? YtMusic.currentDuration : Math.max(0, MprisController.lengthOf(body.player) ?? 0)
        readonly property real trackPos: body.ytActive ? YtMusic.currentPosition : Math.max(0, MprisController.positionOf(body.player) ?? 0)
        readonly property string curKey: body.keyOf({ title: body.trackTitle, artist: body.trackArtist })
        onTrackPosChanged: {
            body.posVal = body.trackPos;
            body.posAt = Date.now();
        }

        readonly property string shTitle: body.picked ? body.picked.title : (body.trackTitle !== "" ? body.trackTitle : "Nada sonando")
        readonly property string shArtist: body.picked ? body.picked.artist : (body.trackTitle !== "" ? body.trackArtist : "Elige una tarjeta")
        readonly property string shArt: body.picked ? (body.picked.art ?? "") : body.trackArt
        readonly property string shownKey: body.picked ? body.keyOf(body.picked) : body.curKey

        readonly property real baseAngle: body.spinAngle + 0.3
        readonly property int queueCount: body.elActive ? body.elQueue.length : (YtMusic.queue ?? []).length
        // "pista N de M" (solo si el reproductor expone su cola/lista)
        readonly property int trackTotal: body.elActive ? body.elQueue.length : (body.ytActive ? (YtMusic.activePlaylist ?? []).length : 0)
        readonly property int trackNo: body.elActive ? body.elIndex + 1 : (body.ytActive && YtMusic.currentIndex >= 0 ? YtMusic.currentIndex + 1 : 0)
        // siguiente canción real (solo si viene de una cola/lista, no de archivos locales al azar)
        readonly property var nextSong: (body.pageIdx === 0 && body.orbit.length > 0
            && (typeof body.orbit[0].elIndex === "number" || body.orbit[0].ytSource)) ? body.orbit[0] : null
        readonly property bool hasInfo: body.nextSong !== null || (body.trackNo > 0 && body.trackTotal > 0)

        readonly property int lyIdx: {
            const L = body.lyLines;
            if (!L || L.length === 0)
                return -1;
            const p = body.livePos + 0.15;
            let k = -1;
            for (let i = 0; i < L.length; i++) {
                if (L[i].t <= p)
                    k = i;
                else
                    break;
            }
            return k;
        }
        onLyIdxChanged: if (Appearance.animationsEnabled) lyAnim.restart()

        readonly property string hint: {
            if (body.toast !== "")
                return body.toast;
            if (body.hoverNode >= 0 && body.orbit[body.hoverNode])
                return body.orbit[body.hoverNode].title + (body.orbit[body.hoverNode].artist ? " — " + body.orbit[body.hoverNode].artist : "");
            return "";
        }

        // ── Helpers ──────────────────────────────────────────
        function showToast(s) {
            body.toast = s;
            toastTimer.restart();
        }
        function pad2(n) {
            return (n < 10 ? "0" : "") + Math.floor(n);
        }
        function fmtTime(sec) {
            const s = Math.max(0, sec), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
            return h > 0 ? h + "h " + body.pad2(m) + "m" : Math.max(1, m) + "m";
        }
        function fmtClock(sec) {
            const s = Math.max(0, Math.floor(sec));
            return Math.floor(s / 60) + ":" + body.pad2(s % 60);
        }
        function keyOf(s) {
            return String(s.title ?? "").toLowerCase() + "|" + String(s.artist ?? "").toLowerCase();
        }
        function hashOf(s) {
            const str = body.keyOf(s);
            let h = 0;
            for (let i = 0; i < str.length; i++)
                h = (h * 31 + str.charCodeAt(i)) % 1000;
            return h;
        }
        function computeFrac() {
            if (body.trackLen <= 0)
                return 0;
            const extra = body.playing ? (Date.now() - body.posAt) / 1000 : 0;
            return Math.max(0, Math.min(1, (body.posVal + extra) / body.trackLen));
        }
        function seekTo(sec) {
            const pos = Math.max(0, Math.min(body.trackLen, sec));
            if (body.ytActive)
                YtMusic.seek(pos);
            else
                MprisController.seek(body.player, pos);
            body.posVal = pos;
            body.posAt = Date.now();
            body.fracShown = body.computeFrac();
            orbitCv.requestPaint();
        }

        // ── Songs / orbit ────────────────────────────────────
        function ytItem(t, source, i) {
            return {
                title: t.title ?? "",
                artist: t.artist ?? "",
                art: t.thumbnail || YtMusic._getThumbnailUrl(t.videoId),
                url: t.videoId ? "https://music.youtube.com/watch?v=" + t.videoId : "",
                ytSource: source,
                ytIndex: i
            };
        }
        // ── Elisyum (glasstunes) ─────────────────────────────
        // Su backend en 127.0.0.1:8765 sí expone la cola real, así que los
        // planetas salen de ahí y al pulsarlos reproduce en Elisyum.
        readonly property bool elActive: {
            const id = String(body.player?.identity ?? "").toLowerCase();
            return id.indexOf("elisyum") >= 0 || id.indexOf("glasstunes") >= 0;
        }
        property var elRaw: []
        property var elQueue: []
        property int elIndex: -1

        function elFetch() {
            if (!body.elActive)
                return;
            const xhr = new XMLHttpRequest();
            xhr.onreadystatechange = function () {
                if (xhr.readyState !== XMLHttpRequest.DONE || xhr.status !== 200)
                    return;
                try {
                    const j = JSON.parse(xhr.responseText);
                    const raw = j.queue ?? [];
                    const out = [];
                    for (let i = 0; i < raw.length; i++) {
                        const t = raw[i];
                        out.push({
                            title: t.title ?? "",
                            artist: t.artists ?? t.artist ?? "",
                            art: t.thumbnail ?? "",
                            elIndex: i
                        });
                    }
                    body.elRaw = raw;
                    body.elQueue = out;
                    body.elIndex = (typeof j.queue_index === "number") ? j.queue_index : -1;
                    orbitDebounce.restart();
                } catch (e) {}
            };
            xhr.open("GET", "http://127.0.0.1:8765/api/estado");
            xhr.send();
        }

        function elPlay(i) {
            const xhr = new XMLHttpRequest();
            xhr.open("POST", "http://127.0.0.1:8765/api/cola");
            xhr.setRequestHeader("Content-Type", "application/json");
            xhr.send(JSON.stringify({ tracks: body.elRaw, index: i }));
        }

        function pool() {
            const seen = {}, out = [], cur = body.shownKey;
            const add = s => {
                if (!s)
                    return;
                const k = body.keyOf(s);
                if (k === cur || seen[k])
                    return;
                seen[k] = 1;
                out.push(s);
            };
            // Elisyum manda cuando está sonando: su cola real, desde la actual.
            if (body.elActive) {
                for (let i = Math.max(0, body.elIndex + 1); i < body.elQueue.length; i++)
                    add(body.elQueue[i]);
            }
            // explicit "up next" queue first, then the rest of the playlist
            if (out.length === 0) {
                const queue = YtMusic.queue ?? [];
                for (let i = 0; i < queue.length; i++)
                    add(body.ytItem(queue[i], "queue", i));
                const playlist = YtMusic.activePlaylist ?? [];
                if (playlist.length > 0 && YtMusic.currentIndex >= 0) {
                    for (let i = YtMusic.currentIndex + 1; i < playlist.length; i++)
                        add(body.ytItem(playlist[i], "playlist", i));
                }
            }
            // fallback: local files
            if (out.length === 0)
                body.files.forEach(add);
            return out;
        }
        function setOrbit(out) {
            const sig = o => o.map(s => body.keyOf(s) + "#" + s.order).join("|");
            if (sig(out) !== sig(body.orbit))
                body.orbit = out;
        }
        function refreshOrbit(advance) {
            const p = body.pool();
            if (p.length === 0) {
                body.setOrbit([]);
                return;
            }
            if (advance)
                body.pageIdx += 1;
            const n = Math.min(6, p.length), out = [];
            for (let i = 0; i < n; i++) {
                const idx = (body.pageIdx * n + i) % p.length;
                out.push(Object.assign({}, p[idx], { order: idx + 1 }));
            }
            body.setOrbit(out);
        }
        function syncOrbit() {
            body.pageIdx = 0;
            body.refreshOrbit(false);
        }
        function ingestFiles(text) {
            const lines = String(text).split("\n").filter(l => l.length > 0), out = [];
            for (let i = 0; i < lines.length; i++) {
                const path = lines[i], parts = path.split("/"), file = parts[parts.length - 1];
                const base = file.replace(/\.[^.]+$/, "").replace(/^\d+[\s._-]+/, "");
                let title = base, artist = parts.length >= 3 ? parts[parts.length - 3] : "";
                const dash = base.indexOf(" - ");
                if (dash > 0) {
                    artist = base.substring(0, dash);
                    title = base.substring(dash + 3);
                }
                out.push({ title: title, artist: artist, art: "", url: "file://" + encodeURI(path) });
            }
            for (let i = out.length - 1; i > 0; i--) {
                const j = Math.floor(Math.random() * (i + 1)), t = out[i];
                out[i] = out[j];
                out[j] = t;
            }
            body.files = out;
            if (body.orbit.length === 0)
                body.refreshOrbit(false);
        }
        function pick(i) {
            const s = body.orbit[i];
            if (!s)
                return;
            body.picked = s;
            body.pickedFrom = body.curKey;
            pickedTimer.restart();
            body.spinVel += 0.10;
            if (typeof s.elIndex === "number" && body.elActive) {
                body.elPlay(s.elIndex);
                body.showToast("reproduciendo en Elisyum");
                return;
            }
            if (s.ytSource === "queue") {
                YtMusic.playFromQueue(s.ytIndex);
                body.showToast("reproduciendo desde la cola");
                return;
            }
            if (s.ytSource === "playlist") {
                YtMusic.playFromPlaylist(YtMusic.activePlaylist, s.ytIndex, YtMusic.activePlaylistSource);
                body.showToast("reproduciendo");
                return;
            }
            const p = body.player;
            if (!s.url) {
                body.showToast("esa canción no tiene enlace");
                return;
            }
            if (p && p.canControl) {
                p.openUri(s.url);
                body.showToast("enviado al reproductor");
            } else {
                Quickshell.execDetached(["xdg-open", s.url]);
                body.showToast("abriendo en tu reproductor");
            }
        }
        function shuffleOrbit() {
            body.spinVel += 0.30;
            body.refreshOrbit(true);
            body.showToast(body.orbit.length > 0 ? "nuevas canciones" : "no hay más canciones");
        }

        // ── Drag to rotate ───────────────────────────────────
        // 3D projection: perspective, front of the ring lifted a bit, mouse parallax
        function proj(a, k) {
            const sn = Math.sin(a), cs = Math.cos(a), d = (sn + 1) / 2;
            const persp = 1 + 0.16 * sn;
            return {
                x: scene.cx + scene.rx * k * cs * persp + body.px * 14 * d * k,
                y: scene.cy + scene.ry * k * sn * persp - body.lift * d * k + body.py * 8 * d * k,
                sn: sn
            };
        }
        function ptAngle(p) {
            return Math.atan2((p.y - scene.cy) / scene.ry, (p.x - scene.cx) / scene.rx);
        }
        function dragStart(p) {
            body.dragging = true;
            body.dragMoved = false;
            body.dragSX = p.x;
            body.dragSY = p.y;
            body.dragLast = body.ptAngle(p);
            body.spinVel = 0;
        }
        function dragMove(p) {
            if (!body.dragging)
                return;
            const a = body.ptAngle(p);
            if (!body.dragMoved) {
                if (Math.hypot(p.x - body.dragSX, p.y - body.dragSY) < 7) {
                    body.dragLast = a;
                    return;
                }
                body.dragMoved = true;
            }
            let d = a - body.dragLast;
            while (d > Math.PI)
                d -= Math.PI * 2;
            while (d < -Math.PI)
                d += Math.PI * 2;
            body.spinAngle += d;
            body.spinVel = Math.max(-0.4, Math.min(0.4, body.spinVel * 0.5 + d * 0.5));
            body.dragLast = a;
        }
        function dragEnd() {
            body.dragging = false;
        }

        // ── Lyrics ───────────────────────────────────────────
        function parseLrc(text) {
            const out = [], lines = String(text).split("\n");
            for (let i = 0; i < lines.length; i++) {
                const m = /^\[(\d+):(\d+(?:\.\d+)?)\]\s*(.*)$/.exec(lines[i]);
                if (m)
                    out.push({ t: parseInt(m[1]) * 60 + parseFloat(m[2]), s: m[3] });
            }
            return out;
        }
        function applyLyrics(entry) {
            body.lyLines = entry.synced;
            body.lyPlain = entry.plain;
            body.lyState = (entry.synced.length > 0 || entry.plain.length > 0) ? "ok" : "none";
        }
        function fetchLyrics() {
            body.lyLines = [];
            body.lyPlain = [];
            if (body.trackTitle === "") {
                body.lyState = "idle";
                return;
            }
            const key = body.curKey;
            if (body.lyCache[key]) {
                body.applyLyrics(body.lyCache[key]);
                return;
            }
            body.lyState = "loading";
            // Misma ruta que las letras de escritorio: /get + /search y verificación
            // de título/artista, así reconoce canciones que lrclib no resuelve directo.
            lyricsProc.key = key;
            lyricsProc.command = [
                "python3",
                `${Directories.scriptsPath}/lyrics/lyrics.py`,
                body.trackTitle,
                body.trackArtist,
                body.trackAlbum,
                body.trackLen > 0 ? String(Math.round(body.trackLen)) : ""
            ];
            lyricsProc.running = true;
        }

        function handleLyrics(raw) {
            const key = lyricsProc.key;
            if (key === "" || key !== body.curKey)
                return;
            let entry = { synced: [], plain: [] };
            try {
                const j = JSON.parse(String(raw).trim().split("\n").pop());
                if (j.lines) {
                    for (let i = 0; i < j.lines.length; i++) {
                        const line = j.lines[i];
                        if (line && line.text)
                            entry.synced.push({ t: Number(line.t) || 0, s: line.text });
                    }
                }
            } catch (e) {}
            const c = body.lyCache;
            c[key] = entry;
            body.lyCache = c;
            body.applyLyrics(entry);
        }

        onCurKeyChanged: {
            if (body.picked && body.curKey !== body.pickedFrom)
                body.picked = null;
            body.spinVel += 0.06;
            orbitDebounce.restart();
            lyricsDebounce.restart();
            if (body.elActive)
                body.elFetch();
        }
        onElActiveChanged: if (body.elActive) body.elFetch()

        // ── Timers / processes ───────────────────────────────
        Timer {
            id: graceTimerObj
            interval: 400
            onTriggered: root.grace = false
        }
        Timer {
            id: toastTimer
            interval: 2200
            onTriggered: body.toast = ""
        }
        Timer {
            id: pickedTimer
            interval: 9000
            onTriggered: body.picked = null
        }
        Timer {
            id: lyricsDebounce
            interval: 700
            onTriggered: body.fetchLyrics()
        }
        Timer {
            interval: 5000
            repeat: true
            running: root.active && body.elActive
            onTriggered: body.elFetch()
        }
        Timer {
            id: orbitDebounce
            interval: 300
            onTriggered: body.syncOrbit()
        }
        Timer {
            interval: 33
            repeat: true
            running: body.live
            triggeredOnStart: true
            onTriggered: {
                body.ft += 0.033;
                body.dispLevel += (body.pct - body.dispLevel) * 0.06;
                if (!body.dragging) {
                    body.spinAngle += body.spinVel + 0.0022 * body.driftK;
                    body.spinVel *= 0.93;
                }
                const still = (body.hoverNode >= 0 || body.centerHover || body.dragging) ? 0 : 1;
                body.driftK += (still - body.driftK) * 0.1;
                body.tickN += 1;
                body.livePos = body.posVal + (body.playing ? (Date.now() - body.posAt) / 1000 : 0);
                // mouse parallax (the whole scene "looks" toward the pointer)
                const tx = sceneHover.hovered ? Math.max(-1, Math.min(1, (sceneHover.point.position.x - scene.cx) / (scene.width / 2))) : 0;
                const ty = sceneHover.hovered ? Math.max(-1, Math.min(1, (sceneHover.point.position.y - scene.cy) / (scene.height / 2))) : 0;
                body.px += (tx - body.px) * 0.08;
                body.py += (ty - body.py) * 0.08;
                const f = body.computeFrac();
                let repaintOrbit = false;
                if (Math.abs(f - body.fracShown) > 0.0004) {
                    body.fracShown = f;
                    repaintOrbit = true;
                }
                if (Math.abs(body.px - body.paintedPx) + Math.abs(body.py - body.paintedPy) > 0.004) {
                    body.paintedPx = body.px;
                    body.paintedPy = body.py;
                    repaintOrbit = true;
                }
                if (repaintOrbit)
                    orbitCv.requestPaint();
                if (body.playing)
                    waveCv.requestPaint();
                if (body.starCount > 0 && body.tickN % 3 === 0)
                    starCv.requestPaint();
            }
        }
        Timer {
            interval: 500
            repeat: true
            running: body.live && body.playing && !body.ytActive
            onTriggered: if (body.player) body.player.positionChanged()
        }
        Timer {
            interval: 500
            repeat: true
            running: body.live && body.playing && body.ytActive
            onTriggered: if (YtMusic.mpvPlayer) YtMusic.mpvPlayer.positionChanged()
        }
        Process {
            id: scan
            command: ["sh", "-c", "find \"$HOME/Music\" -type f \\( -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.wav' \\) 2>/dev/null | head -400"]
            stdout: StdioCollector {
                onStreamFinished: body.ingestFiles(text)
            }
        }
        Process {
            id: lyricsProc
            property string key: ""
            command: []
            stdout: StdioCollector {
                onStreamFinished: body.handleLyrics(text)
            }
        }
        Connections {
            target: YtMusic
            function onQueueChanged() { orbitDebounce.restart(); }
            function onActivePlaylistChanged() { orbitDebounce.restart(); }
            function onCurrentIndexChanged() { orbitDebounce.restart(); }
            function onCurrentVideoIdChanged() { orbitDebounce.restart(); }
        }
        Connections {
            target: root
            function onActiveChanged() {
                if (root.active) {
                    body.toast = "";
                    body.dispLevel = 0;
                    body.hoverNode = -1;
                    body.centerHover = false;
                    if (!body.scanned) {
                        body.scanned = true;
                        scan.running = true;
                    }
                    body.syncOrbit();
                    if (body.elActive)
                        body.elFetch();
                    if (body.lyState === "idle")
                        body.fetchLyrics();
                    body.posVal = body.trackPos;
                    body.posAt = Date.now();
                    body.livePos = body.posVal;
                    body.fracShown = body.computeFrac();
                    orbitCv.requestPaint();
                    waveCv.requestPaint();
                }
            }
        }

        // ═══════════════════════════ UI ═══════════════════════════
        GridLayout {
            id: col
            width: parent.width
            columns: 2
            columnSpacing: 10
            rowSpacing: 6

            // ═══════════ ORBIT SCENE ═══════════
            Item {
                id: scene
                Layout.row: 0
                Layout.column: 0
                Layout.fillWidth: true
                Layout.preferredWidth: 450
                Layout.preferredHeight: 270
                readonly property real cx: width / 2
                readonly property real cy: height / 2
                readonly property real rx: Math.min(215, width * 0.44)
                readonly property real ry: 92

                HoverHandler {
                    id: sceneHover
                }

                // twinkling stars with parallax (very subtle)
                Canvas {
                    id: starCv
                    anchors.fill: parent
                    z: -20
                    property var stars: []
                    Component.onCompleted: {
                        const a = [];
                        for (let i = 0; i < body.starCount; i++)
                            a.push({ x: Math.random(), y: Math.random(), r: 0.5 + Math.random() * 1.0, d: 0.3 + Math.random() * 0.7, sp: 1 + Math.random() * 2.5, ph: Math.random() * 6.28 });
                        stars = a;
                        requestPaint();
                    }
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.fillStyle = body.colText;
                        for (let i = 0; i < stars.length; i++) {
                            const s = stars[i];
                            let x = (s.x * width + body.spinAngle * 22 * s.d + body.px * -10 * s.d) % width;
                            if (x < 0)
                                x += width;
                            const y = s.y * height + body.py * -6 * s.d;
                            ctx.globalAlpha = (0.10 + 0.32 * (0.5 + 0.5 * Math.sin(body.ft * s.sp + s.ph))) * s.d;
                            ctx.beginPath();
                            ctx.arc(x, y, s.r, 0, Math.PI * 2);
                            ctx.fill();
                        }
                        ctx.globalAlpha = 1;
                    }
                }

                // drag background + wheel
                MouseArea {
                    anchors.fill: parent
                    z: -10
                    onPressed: mouse => body.dragStart(Qt.point(mouse.x, mouse.y))
                    onPositionChanged: mouse => body.dragMove(Qt.point(mouse.x, mouse.y))
                    onReleased: body.dragEnd()
                    onCanceled: body.dragEnd()
                }
                WheelHandler {
                    onWheel: event => {
                        body.spinVel = Math.max(-0.4, Math.min(0.4, body.spinVel + event.angleDelta.y / 120 * 0.035));
                    }
                }

                // 3D orbit: depth-shaded dots; the travelled part lights up as dashes
                Canvas {
                    id: orbitCv
                    anchors.fill: parent
                    z: -8
                    property color lineCol: body.colAccent
                    property color progCol: body.colAccent2
                    onLineColChanged: requestPaint()
                    onProgColChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    Component.onCompleted: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        const TAU = Math.PI * 2;
                        // faint inner plane
                        ctx.fillStyle = lineCol;
                        for (let i = 0; i < 72; i++) {
                            const p = body.proj(i / 72 * TAU, 0.62);
                            ctx.globalAlpha = 0.06 + 0.16 * (p.sn + 1) / 2;
                            ctx.beginPath();
                            ctx.arc(p.x, p.y, 1, 0, TAU);
                            ctx.fill();
                        }
                        // full orbit
                        for (let i = 0; i < 200; i++) {
                            const p = body.proj(-Math.PI / 2 + i / 200 * TAU, 1);
                            const d = (p.sn + 1) / 2;
                            ctx.globalAlpha = 0.14 + 0.50 * d;
                            ctx.beginPath();
                            ctx.arc(p.x, p.y, 0.7 + 0.9 * d, 0, TAU);
                            ctx.fill();
                        }
                        // progress
                        const f = body.fracShown;
                        if (f > 0.002) {
                            const a0 = -Math.PI / 2, N = Math.max(4, Math.ceil(200 * f));
                            ctx.lineCap = "round";
                            ctx.strokeStyle = progCol;
                            // soft glow underlay
                            ctx.beginPath();
                            for (let i = 0; i <= N; i++) {
                                const p = body.proj(a0 + TAU * f * i / N, 1);
                                if (i === 0)
                                    ctx.moveTo(p.x, p.y);
                                else
                                    ctx.lineTo(p.x, p.y);
                            }
                            ctx.globalAlpha = 0.13;
                            ctx.lineWidth = 8;
                            ctx.stroke();
                            // lit dashes, thicker toward the viewer
                            let prev = body.proj(a0, 1);
                            for (let i = 1; i <= N; i++) {
                                const p = body.proj(a0 + TAU * f * i / N, 1);
                                if (i % 3 !== 0) {
                                    const d = (p.sn + 1) / 2;
                                    ctx.globalAlpha = 0.55 + 0.45 * d;
                                    ctx.lineWidth = 1.5 + 2.4 * d;
                                    ctx.beginPath();
                                    ctx.moveTo(prev.x, prev.y);
                                    ctx.lineTo(p.x, p.y);
                                    ctx.stroke();
                                }
                                prev = p;
                            }
                            // glowing head
                            const h = body.proj(a0 + TAU * f, 1);
                            const hd = (h.sn + 1) / 2;
                            ctx.fillStyle = progCol;
                            ctx.globalAlpha = 0.28;
                            ctx.beginPath();
                            ctx.arc(h.x, h.y, 8 + 4 * hd, 0, TAU);
                            ctx.fill();
                            ctx.globalAlpha = 1;
                            ctx.fillStyle = body.colCore;
                            ctx.beginPath();
                            ctx.arc(h.x, h.y, 3 + 1.6 * hd, 0, TAU);
                            ctx.fill();
                        }
                        ctx.globalAlpha = 1;
                    }
                }

                // ── CENTER: disc + big time + title ──
                Row {
                    id: center
                    z: 2
                    spacing: 14
                    x: scene.cx - width / 2
                    y: scene.cy - height / 2

                    // vinyl-like disc (click = new planets)
                    Item {
                        id: disc
                        width: 92
                        height: 92
                        anchors.verticalCenter: parent.verticalCenter
                        scale: body.centerHover ? 1.06 : 1
                        Behavior on scale {
                            enabled: Appearance.animationsEnabled
                            NumberAnimation { duration: 180; easing.type: Easing.OutBack }
                        }
                        // sonar rings while playing
                        Repeater {
                            model: 2
                            delegate: Rectangle {
                                required property int index
                                readonly property real p: (body.ft * 0.45 + index * 0.5) % 1
                                anchors.centerIn: parent
                                visible: body.playing
                                width: 92 + 44 * p
                                height: width
                                radius: width / 2
                                color: "transparent"
                                border.width: 1.5
                                border.color: ColorUtils.applyAlpha(body.colAccent2, 0.5 * (1 - p))
                            }
                        }
                        ClippingRectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: ColorUtils.mix(body.colAccent, Appearance.colors.colLayer1, 0.45)
                            border.width: 2
                            border.color: ColorUtils.applyAlpha(body.colAccent2, 0.9)
                            StyledText {
                                anchors.centerIn: parent
                                visible: centerArt.status !== Image.Ready
                                text: "♪"
                                font.pixelSize: 34
                                color: body.colOnAccent
                            }
                            Image {
                                id: centerArt
                                anchors.fill: parent
                                source: body.shArt
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onEntered: body.centerHover = true
                            onExited: body.centerHover = false
                            onPressed: mouse => {
                                if (mouse.button === Qt.LeftButton)
                                    body.dragStart(mapToItem(scene, mouse.x, mouse.y));
                            }
                            onPositionChanged: mouse => { if (pressed && body.dragging) body.dragMove(mapToItem(scene, mouse.x, mouse.y)); }
                            onReleased: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    if (body.ytActive)
                                        YtMusic.togglePlaying();
                                    else if (body.player)
                                        body.player.togglePlaying();
                                } else if (!body.dragMoved) {
                                    body.shuffleOrbit();
                                }
                                body.dragEnd();
                            }
                        }
                        // play / pause bubble
                        Rectangle {
                            z: 5
                            width: 26
                            height: 26
                            radius: 13
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: -4
                            anchors.bottomMargin: -4
                            color: playMa.containsMouse ? body.colAccent : ColorUtils.applyAlpha(Appearance.colors.colLayer2, 0.85)
                            border.width: 1
                            border.color: ColorUtils.applyAlpha(body.colText, 0.25)
                            Behavior on color {
                                enabled: Appearance.animationsEnabled
                                ColorAnimation { duration: 140 }
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: body.playing ? "pause" : "play_arrow"
                                iconSize: 18
                                color: playMa.containsMouse ? body.colOnAccent : body.colText
                            }
                            MouseArea {
                                id: playMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (body.ytActive)
                                        YtMusic.togglePlaying();
                                    else if (body.player)
                                        body.player.togglePlaying();
                                }
                            }
                        }
                    }

                    Column {
                        width: 160
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Row {
                            spacing: 6
                            StyledText {
                                text: body.fmtClock(body.trackPos)
                                font.pixelSize: 40
                                font.weight: Font.Light
                                font.features: { "tnum": 1 }
                                color: body.colAccent2
                            }
                            StyledText {
                                y: 22
                                text: "/ " + body.fmtClock(body.trackLen)
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.features: { "tnum": 1 }
                                color: body.colMuted
                            }
                        }
                        StyledText {
                            width: parent.width
                            text: body.shTitle
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.Medium
                            color: body.colText
                            elide: Text.ElideRight
                        }
                        Row {
                            spacing: 8
                            StyledText {
                                width: Math.min(implicitWidth, 150)
                                text: body.shArtist
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: body.colMuted
                                elide: Text.ElideRight
                            }
                            // equalizer
                            Item {
                                id: eq
                                width: 18
                                height: 14
                                anchors.verticalCenter: parent.verticalCenter
                                Repeater {
                                    model: 4
                                    delegate: Rectangle {
                                        required property int index
                                        x: index * 5
                                        width: 3
                                        radius: 1.5
                                        height: body.playing ? 4 + 10 * Math.abs(Math.sin(body.ft * (3 + index * 1.3) + index)) : 3
                                        y: eq.height - height
                                        color: body.colAccent2
                                    }
                                }
                            }
                        }
                    }
                }

                // ── PLANETS: next songs as glass cards ──
                Repeater {
                    model: 6
                    delegate: Item {
                        id: planet
                        required property int index
                        readonly property var song: body.orbit[planet.index] ?? null
                        readonly property string songKey: planet.song ? body.keyOf(planet.song) + "#" + planet.song.order : ""
                        readonly property real ang: body.baseAngle + planet.index * 2 * Math.PI / Math.max(1, body.orbit.length)
                        readonly property var pt: body.proj(planet.ang, 1)
                        readonly property real sn: planet.pt.sn
                        readonly property real depth: (planet.sn + 1) / 2
                        readonly property bool hov: body.hoverNode === planet.index
                        readonly property bool isNext: planet.song !== null && planet.song.order === 1
                        readonly property real mixK: planet.song ? (body.hashOf(planet.song) % 100) / 100 : 0
                        property real pop: 1

                        visible: planet.song !== null
                        width: 68
                        height: 84
                        x: planet.pt.x - width / 2
                        y: planet.pt.y - height / 2
                        z: planet.sn
                        scale: (0.64 + 0.50 * planet.depth) * (planet.hov ? 1.08 : 1) * planet.pop
                        opacity: (0.55 + 0.45 * planet.depth) * planet.pop
                        transform: [
                            Rotation {
                                origin.x: planet.width / 2
                                origin.y: planet.height / 2
                                axis { x: 0; y: 1; z: 0 }
                                angle: -Math.cos(planet.ang) * 18 - body.px * 6
                            },
                            Rotation {
                                origin.x: planet.width / 2
                                origin.y: planet.height / 2
                                axis { x: 1; y: 0; z: 0 }
                                angle: planet.sn * 9 + body.py * 4
                            }
                        ]
                        Behavior on scale {
                            enabled: Appearance.animationsEnabled
                            NumberAnimation { duration: 150 }
                        }

                        onSongKeyChanged: {
                            if (planet.song !== null && Appearance.animationsEnabled) {
                                popAnim.stop();
                                planet.pop = 0;
                                popAnim.start();
                            }
                        }
                        SequentialAnimation {
                            id: popAnim
                            PauseAnimation { duration: planet.index * 45 }
                            NumberAnimation {
                                target: planet
                                property: "pop"
                                from: 0
                                to: 1
                                duration: 300
                                easing.type: Easing.OutBack
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 6
                            anchors.leftMargin: 3
                            anchors.rightMargin: 3
                            radius: 18
                            color: ColorUtils.applyAlpha("#000000", 0.14 * planet.depth)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 18
                            color: planet.hov ? ColorUtils.applyAlpha(body.colAccent, 0.40) : (planet.isNext ? ColorUtils.applyAlpha(body.colAccent, 0.26) : body.colGlass)
                            border.width: 1
                            border.color: ColorUtils.applyAlpha(body.colText, planet.hov ? 0.38 : 0.10)
                            Behavior on color {
                                enabled: Appearance.animationsEnabled
                                ColorAnimation { duration: 140 }
                            }
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            ClippingRectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 48
                                height: 48
                                radius: 14
                                color: ColorUtils.mix(body.colAccent, body.colAccent2, planet.mixK)
                                StyledText {
                                    anchors.centerIn: parent
                                    visible: art.status !== Image.Ready
                                    text: planet.song && planet.song.title ? planet.song.title.charAt(0).toUpperCase() : "♪"
                                    font.pixelSize: 20
                                    font.weight: Font.Medium
                                    color: body.colOnAccent
                                }
                                Image {
                                    id: art
                                    anchors.fill: parent
                                    source: planet.song ? (planet.song.art ?? "") : ""
                                    sourceSize: Qt.size(96, 96)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                            StyledText {
                                width: planet.width - 10
                                horizontalAlignment: Text.AlignHCenter
                                text: planet.song ? planet.song.title : ""
                                font.pixelSize: Appearance.font.pixelSize.smallest - 1
                                color: body.colText
                                elide: Text.ElideRight
                            }
                            StyledText {
                                width: planet.width - 10
                                horizontalAlignment: Text.AlignHCenter
                                text: planet.song ? (planet.song.order === 1 ? "SIGUE" : "+" + planet.song.order) : ""
                                font.pixelSize: Appearance.font.pixelSize.smallest - 3
                                font.letterSpacing: 1.2
                                color: planet.isNext ? body.colAccent2 : body.colFaint
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: body.hoverNode = planet.index
                            onExited: if (body.hoverNode === planet.index) body.hoverNode = -1
                            onPressed: mouse => body.dragStart(mapToItem(scene, mouse.x, mouse.y))
                            onPositionChanged: mouse => { if (pressed) body.dragMove(mapToItem(scene, mouse.x, mouse.y)); }
                            onReleased: {
                                if (!body.dragMoved)
                                    body.pick(planet.index);
                                body.dragEnd();
                            }
                        }
                    }
                }

                // corner chip: queue size
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.top: parent.top
                    anchors.topMargin: 4
                    z: 20
                    height: 22
                    width: qRow.implicitWidth + 16
                    radius: 11
                    color: body.colGlass
                    visible: body.queueCount > 0
                    Row {
                        id: qRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "queue_music"
                            iconSize: 14
                            color: body.colAccent2
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: body.queueCount + " en cola"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: body.colText
                        }
                    }
                }
            }

            // hint / toast
            StyledText {
                Layout.row: 1
                Layout.column: 0
                Layout.columnSpan: 2
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 700
                Layout.preferredHeight: 14
                text: body.hint
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: (body.hoverNode >= 0 || body.centerHover || body.toast !== "") ? body.colAccent2 : body.colMuted
                elide: Text.ElideRight
            }

            // song waveform: bars light up as the song advances, with a water reflection
            RowLayout {
                Layout.row: 2
                Layout.column: 0
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                spacing: 10
                Item {
                    id: waveBox
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    property real hx: -1
                    onHxChanged: waveCv.requestPaint()
                    Canvas {
                        id: waveCv
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        Component.onCompleted: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            const w = width, H = height, base = H * 0.62;
                            const N = Math.max(24, Math.floor(w / 6));
                            const step = w / N, bw = Math.max(2, step * 0.56);
                            const seed = body.hashOf({ title: body.shTitle, artist: body.shArtist });
                            const ph = body.fracShown * N;
                            const hovI = waveBox.hx >= 0 ? waveBox.hx / step : -10;
                            const g = ctx.createLinearGradient(0, 0, w, 0);
                            g.addColorStop(0, body.colAccent);
                            g.addColorStop(1, body.colAccent2);
                            const dim = ColorUtils.applyAlpha(body.colText, 0.26);
                            ctx.lineCap = "round";
                            // baseline
                            ctx.globalAlpha = 0.18;
                            ctx.strokeStyle = body.colText;
                            ctx.lineWidth = 1;
                            ctx.beginPath();
                            ctx.moveTo(0, base + 1.5);
                            ctx.lineTo(w, base + 1.5);
                            ctx.stroke();
                            ctx.lineWidth = bw;
                            for (let i = 0; i < N; i++) {
                                let v = 0.5 + 0.26 * Math.sin(i * 0.31 + seed * 0.17) + 0.17 * Math.sin(i * 0.83 + seed * 0.41) + 0.09 * Math.sin(i * 1.9 + seed * 0.07);
                                v *= 0.72 + 0.28 * Math.sin(Math.PI * (i + 0.5) / N);
                                let h = Math.max(0.12, Math.min(1, v));
                                const dist = Math.abs(i + 0.5 - ph);
                                if (body.playing && dist < 7)
                                    h *= 1 + 0.30 * (1 - dist / 7) * Math.sin(body.ft * 8 - i * 0.9);
                                const dh = Math.abs(i + 0.5 - hovI);
                                if (dh < 3)
                                    h *= 1 + 0.18 * (1 - dh / 3);
                                h = Math.min(1.1, h);
                                const x = (i + 0.5) * step;
                                const played = i + 0.5 <= ph;
                                const hh = h * (base - 4);
                                // bar
                                ctx.globalAlpha = 1;
                                ctx.strokeStyle = played ? g : dim;
                                ctx.beginPath();
                                ctx.moveTo(x, base);
                                ctx.lineTo(x, base - hh);
                                ctx.stroke();
                                // reflection
                                const rh = Math.min(H - base - 5, hh * 0.5);
                                if (rh > 1) {
                                    ctx.globalAlpha = played ? 0.30 : 0.40;
                                    ctx.beginPath();
                                    ctx.moveTo(x, base + 4);
                                    ctx.lineTo(x, base + 4 + rh);
                                    ctx.stroke();
                                }
                            }
                            // playhead dot on the baseline
                            ctx.globalAlpha = 0.3;
                            ctx.fillStyle = body.colAccent2;
                            ctx.beginPath();
                            ctx.arc(ph * step, base + 1.5, 7, 0, Math.PI * 2);
                            ctx.fill();
                            ctx.globalAlpha = 1;
                            ctx.fillStyle = body.colCore;
                            ctx.beginPath();
                            ctx.arc(ph * step, base + 1.5, 3.4, 0, Math.PI * 2);
                            ctx.fill();
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: body.trackLen > 0 && (body.ytActive || (body.player?.canSeek ?? false))
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: mouse => waveBox.hx = mouse.x
                        onExited: waveBox.hx = -1
                        onClicked: mouse => body.seekTo(Math.max(0, Math.min(1, mouse.x / width)) * body.trackLen)
                    }
                }
                StyledText {
                    text: "-" + body.fmtClock(Math.max(0, body.trackLen - body.fracShown * body.trackLen))
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.features: { "tnum": 1 }
                    color: body.colMuted
                }
            }

            // ═══════════ LYRICS: karaoke fill with the theme color (click a line = seek) ═══════════
            Item {
                Layout.row: 0
                Layout.column: 1
                Layout.fillWidth: true
                Layout.preferredWidth: 310
                Layout.preferredHeight: 270
                clip: true

                NumberAnimation {
                    id: lyAnim
                    target: lyCol
                    property: "shift"
                    from: 18
                    to: 0
                    duration: 300
                    easing.type: Easing.OutCubic
                }
                // sin letra: en vez de un hueco, siguiente canción + posición en la cola
                Column {
                    id: infoCol
                    visible: body.lyState === "none" && body.hasInfo
                    anchors.centerIn: parent
                    width: parent.width - 40
                    spacing: 3
                    StyledText {
                        visible: body.nextSong !== null
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "SIGUIENTE"
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.letterSpacing: 2
                        color: body.colFaint
                    }
                    StyledText {
                        visible: body.nextSong !== null
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: body.nextSong ? body.nextSong.title + (body.nextSong.artist ? " — " + body.nextSong.artist : "") : ""
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: body.colText
                    }
                    StyledText {
                        width: parent.width
                        topPadding: 6
                        horizontalAlignment: Text.AlignHCenter
                        text: (body.trackNo > 0 && body.trackTotal > 0 ? "pista " + body.trackNo + " de " + body.trackTotal + "  ·  " : "") + "sin letra para esta canción"
                        font.family: body.lyFont
                        font.italic: true
                        font.pixelSize: 15
                        color: body.colFaint
                    }
                }
                Column {
                    id: lyCol
                    property real shift: 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.round((parent.height - height) / 2) + shift
                    width: parent.width - 20
                    spacing: 4
                    Repeater {
                        model: body.lyState === "ok" ? 5 : 0
                        delegate: Item {
                            id: lyLine
                            required property int index
                            readonly property bool synced: body.lyLines.length > 0
                            readonly property int off: lyLine.index - 2
                            readonly property int li: lyLine.synced ? body.lyIdx + lyLine.off : lyLine.index
                            readonly property bool curr: lyLine.synced && lyLine.off === 0
                            readonly property string raw: {
                                if (lyLine.synced) {
                                    if (lyLine.li < 0 || lyLine.li >= body.lyLines.length)
                                        return "";
                                    const t = body.lyLines[lyLine.li].s;
                                    return t === "" ? "♪" : t;
                                }
                                return body.lyPlain[lyLine.li] ?? "";
                            }
                            readonly property real fs: lyLine.synced ? (lyLine.off === 0 ? 26 : (Math.abs(lyLine.off) === 1 ? 19 : 15)) : 17
                            // how much of the current line has been "sung"
                            readonly property real frac: {
                                if (!lyLine.curr || lyLine.li < 0 || lyLine.li >= body.lyLines.length)
                                    return 0;
                                const L = body.lyLines, t0 = L[lyLine.li].t;
                                const t1 = lyLine.li + 1 < L.length ? L[lyLine.li + 1].t : t0 + 4;
                                const dur = Math.max(0.4, Math.min(t1 - t0, 7)) * 0.9;
                                return Math.max(0, Math.min(1, (body.livePos - t0) / dur));
                            }
                            width: lyCol.width
                            height: Math.round(lyLine.fs * 1.5)
                            opacity: lyLine.synced ? (lyLine.off === 0 ? 1 : (Math.abs(lyLine.off) === 1 ? 0.78 : 0.42)) : 0.7

                            StyledText {
                                id: lyBase
                                anchors.fill: parent
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: lyLine.raw
                                font.family: body.lyFont
                                font.italic: true
                                font.pixelSize: lyLine.fs
                                fontSizeMode: Text.Fit
                                minimumPixelSize: 11
                                color: lyLine.curr ? ColorUtils.applyAlpha(body.colText, 0.42) : body.colText
                            }
                            // the lit part of the current line
                            Item {
                                visible: lyLine.curr
                                clip: true
                                x: (lyLine.width - lyBase.contentWidth) / 2
                                width: lyBase.contentWidth * lyLine.frac
                                height: parent.height
                                StyledText {
                                    x: -parent.x
                                    width: lyLine.width
                                    height: lyLine.height
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: lyLine.raw
                                    font.family: body.lyFont
                                    font.italic: true
                                    font.pixelSize: lyLine.fs
                                    fontSizeMode: Text.Fit
                                    minimumPixelSize: 11
                                    font.weight: Font.Medium
                                    color: body.colAccent2
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: lyLine.synced && lyLine.li >= 0 && lyLine.li < body.lyLines.length
                                cursorShape: Qt.PointingHandCursor
                                onClicked: body.seekTo(body.lyLines[lyLine.li].t)
                            }
                        }
                    }
                    StyledText {
                        visible: body.lyState !== "ok" && !(body.lyState === "none" && body.hasInfo)
                        width: lyCol.width
                        topPadding: body.lyState === "none" ? 28 : 50
                        horizontalAlignment: Text.AlignHCenter
                        text: body.lyState === "loading" ? "buscando letra…" : (body.lyState === "none" ? "sin letra para esta canción" : "")
                        font.family: body.lyFont
                        font.italic: true
                        font.pixelSize: 18
                        color: body.colFaint
                    }
                }
            }
        }
    }

    // ═══════════ Inline components ═══════════
}
