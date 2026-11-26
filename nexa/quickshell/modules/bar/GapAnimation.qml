import QtQuick
import "../../NewNexaUI" as NexaUI
import "../../services" as Services

Item {
    id: root
    property string mode: Services.BarConfig.motion || "off"
    property color accent: NexaUI.NexaColors.primary
    property bool active: Services.BarConfig.driftWhenSilent || Services.Media.isPlaying
    property real tick: 0

    visible: mode !== "off" && width > 28

    Timer {
        interval: 33
        repeat: true
        running: root.visible && root.active && root.mode !== "quotes"
        onTriggered: root.tick += 0.08
    }

    // 1. STREAM: Flowing sine wave
    Canvas {
        anchors.fill: parent
        visible: root.mode === "stream"
        property real t: root.tick
        onTChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const mid = height / 2;
            ctx.strokeStyle = root.accent;
            ctx.lineWidth = 1.6;
            ctx.globalAlpha = 0.75;
            ctx.beginPath();
            for (let x = 4; x < width - 4; x += 3) {
                const y = mid + Math.sin(x * 0.06 - root.tick * 1.8) * (height * 0.22);
                if (x === 4) ctx.moveTo(x, y);
                else ctx.lineTo(x, y);
            }
            ctx.stroke();
        }
    }

    // 2. SURGE: Traveling pulse bead
    Item {
        anchors.fill: parent
        visible: root.mode === "surge"
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            height: 1
            color: root.accent
            opacity: 0.22
        }
        Rectangle {
            width: 24; height: 3; radius: 1.5
            anchors.verticalCenter: parent.verticalCenter
            color: root.accent
            opacity: 0.9
            x: 6 + ((Math.sin(root.tick * 0.9) * 0.5 + 0.5) * Math.max(0, parent.width - 36))
        }
    }

    // 3. BOLT: Single electric spark
    Canvas {
        anchors.fill: parent
        visible: root.mode === "bolt"
        property real t: root.tick
        onTChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const mid = height / 2;
            ctx.strokeStyle = root.accent;
            ctx.lineWidth = 1.4;
            ctx.globalAlpha = 0.85;
            ctx.beginPath();
            ctx.moveTo(6, mid);
            for (let x = 14; x < width - 6; x += 12) {
                const jitter = Math.sin(x * 1.7 + root.tick * 6.0) * (height * 0.22);
                ctx.lineTo(x, mid + jitter);
            }
            ctx.lineTo(width - 6, mid);
            ctx.stroke();
        }
    }

    // 4. BOLT-2: Dual counter-phase bolts
    Canvas {
        anchors.fill: parent
        visible: root.mode === "bolt2"
        property real t: root.tick
        onTChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const mid = height / 2;
            for (let p = 0; p < 2; p++) {
                ctx.strokeStyle = root.accent;
                ctx.lineWidth = p === 0 ? 1.5 : 1.0;
                ctx.globalAlpha = p === 0 ? 0.85 : 0.45;
                ctx.beginPath();
                ctx.moveTo(6, mid);
                for (let x = 14; x < width - 6; x += 10) {
                    const jitter = Math.sin(x * 1.3 + root.tick * (p === 0 ? 5.5 : -4.2) + p * 2.1) * (height * 0.24);
                    ctx.lineTo(x, mid + jitter);
                }
                ctx.lineTo(width - 6, mid);
                ctx.stroke();
            }
        }
    }

    // 5. REACTOR: Center-outward symmetric equalizer bars
    Row {
        anchors.centerIn: parent
        spacing: 3
        visible: root.mode === "reactor"
        Repeater {
            model: Math.max(3, Math.min(18, Math.floor((root.width - 16) / 6)))
            delegate: Rectangle {
                required property int index
                width: 3
                radius: 1.5
                anchors.verticalCenter: parent.verticalCenter
                color: root.accent
                opacity: 0.8
                height: Math.max(4, Math.min(root.height * 0.65,
                    6 + Math.abs(Math.sin(root.tick * 1.4 + index * 0.6)) * (root.height * 0.45)))
            }
        }
    }

    // 6. QUOTES: Rotating minimal quotes
    Item {
        anchors.fill: parent
        visible: root.mode === "quotes"
        property int quoteIdx: 0
        readonly property var quotes: [
            "less noise, more signal",
            "stay focused",
            "simplicity is clarity",
            "crafted in motion",
            "breathe and build"
        ]
        Timer {
            interval: 12000
            repeat: true
            running: root.visible && root.mode === "quotes"
            onTriggered: parent.quoteIdx = (parent.quoteIdx + 1) % parent.quotes.length
        }
        Text {
            anchors.centerIn: parent
            width: parent.width - 16
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: parent.quotes[parent.quoteIdx]
            font.family: NexaUI.NexaTypography.familyMono
            font.pixelSize: 10
            color: NexaUI.NexaColors.mutedText
            opacity: 0.75
        }
    }
}
