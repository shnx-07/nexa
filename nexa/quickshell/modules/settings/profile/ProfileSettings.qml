// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "../../../NewNexaUI" as NexaUI
import "../../lockthemes/components"
import "../../../services" as Services

Item {
    id: root

    anchors.fill: parent

    signal requestClose()
    signal openWallpaper()
    signal openLockTab()

    function rad(n) { return n; }

    // ── Profile State ─────────────────────────────────────────────────────────
    property string userName: ""
    property string hostName: ""
    property string osInfo: ""
    property string kernelInfo: ""
    property string shellInfo: ""
    property string cpuInfo: ""
    property string memoryInfo: ""
    property string uptimeText: ""

    property string wallpaperPath: ""
    property string wallpaperType: "image"
    property string lockWallpaperPath: ""
    property string lockWallpaperType: "image"

    property string avatarUrl: ""
    property bool avatarLoaded: false
    property string activeAvatarPreset: ""

    readonly property var avatarPresets: [
        { id: "cyber_neon", label: "Cyber Neon", file: "cyber_neon.svg" },
        { id: "astro_space", label: "Astro Space", file: "astro_space.svg" },
        { id: "mecha_cat", label: "Mecha Cat", file: "mecha_cat.svg" },
        { id: "crystal_prism", label: "Crystal Prism", file: "crystal_prism.svg" },
        { id: "minimal_silhouette", label: "Silhouette", file: "minimal_silhouette.svg" }
    ]

    function cleanPath(raw) {
        if (!raw || raw === "") return "";
        let p = String(raw).trim();
        p = p.replace(/^['"]|['"]$/g, "");
        p = p.replace(/\\(.)/g, "$1");
        if (p.startsWith("file://")) p = p.substring(7);
        return p;
    }

    function getThumbSource(path, type) {
        const cPath = cleanPath(path);
        if (cPath === "") return "";
        const fileName = cPath.substring(cPath.lastIndexOf("/") + 1);
        const thumb = Quickshell.env("HOME") + "/.cache/nexa/wallpapers/thumbs/" + fileName + ".jpg";
        const lower = cPath.toLowerCase();
        if (type === "video" || type === "gif" || lower.endsWith(".mp4") || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".gif")) {
            return "file://" + thumb;
        }
        return "file://" + cPath;
    }

    function setAvatarPreset(presetId) {
        activeAvatarPreset = presetId;
        const nexad = Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad";
        Quickshell.execDetached([nexad, "system", "avatar", "set", presetId]);
        for (let i = 0; i < avatarPresets.length; i++) {
            if (avatarPresets[i].id === presetId) {
                root.avatarUrl = "file://" + Quickshell.env("HOME") + "/.config/nexa/config/avatars/" + avatarPresets[i].file;
                root.avatarLoaded = true;
                break;
            }
        }
    }

    function lockNow() {
        root.requestClose();
        Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/nexa/quickshell", "ipc", "call", "lockScreen", "lock"]);
    }

    // Defer process execution so modal open animation runs at full framerate
    Timer {
        interval: 180
        running: true
        repeat: false
        onTriggered: {
            sysInfoProc.running = true;
            avatarFinder.running = true;
        }
    }

    // ── System Info Collector ─────────────────────────────────────────────────
    Process {
        id: sysInfoProc
        command: [
            Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
            "system",
            "profile"
        ]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const line = lines[i].trim();
                    const split = line.indexOf(" ");
                    if (split < 0) continue;
                    const key = line.substring(0, split);
                    const value = line.substring(split + 1);

                    switch (key) {
                    case "USER": root.userName = value; break;
                    case "HOST": root.hostName = value; break;
                    case "OS": root.osInfo = value; break;
                    case "KERNEL": root.kernelInfo = value; break;
                    case "SHELL": root.shellInfo = value; break;
                    case "UPTIME": root.uptimeText = value; break;
                    case "CPU": root.cpuInfo = value; break;
                    case "MEMORY": root.memoryInfo = value; break;
                    case "WALLPAPER": root.wallpaperPath = root.cleanPath(value); break;
                    case "WALLPAPER_TYPE": root.wallpaperType = root.cleanPath(value); break;
                    case "LOCK_WALLPAPER": root.lockWallpaperPath = root.cleanPath(value); break;
                    case "LOCK_WALLPAPER_TYPE": root.lockWallpaperType = root.cleanPath(value); break;
                    }
                }
            }
        }
    }

    // ── Avatar Path Finder & Live Watcher ─────────────────────────────────────
    FileView {
        id: avatarStateFile
        path: Quickshell.env("HOME") + "/.config/nexa/config/avatar.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.path) {
                    const ver = d.updated ? ("?v=" + d.updated) : "";
                    root.avatarUrl = "file://" + d.path + ver;
                    root.avatarLoaded = true;
                }
                if (d.preset) {
                    root.activeAvatarPreset = d.preset;
                }
            } catch (_) {}
        }
    }

    Process {
        id: avatarFinder
        command: [
            Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad",
            "system",
            "avatar",
            "get"
        ]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.avatarLoaded) return;
                const p = text.trim();
                if (p.length > 0) {
                    root.avatarUrl = "file://" + p;
                    root.avatarLoaded = true;

                    // Match active preset
                    for (let i = 0; i < root.avatarPresets.length; i++) {
                        if (p.indexOf(root.avatarPresets[i].id) !== -1) {
                            root.activeAvatarPreset = root.avatarPresets[i].id;
                            break;
                        }
                    }
                }
            }
        }
    }

    // Live uptime ticker
    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: {
            sysInfoProc.running = false;
            sysInfoProc.running = true;
        }
    }

    // ── Main Scrollable View ──────────────────────────────────────────────────
    Flickable {
        id: scrollArea
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 36
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: contentCol
            width: parent.width
            spacing: 18

            // ── 1. HERO IDENTITY & AVATAR CARD ────────────────────────────────
            Rectangle {
                width: parent.width
                height: 140
                radius: root.rad(NexaUI.NexaTokens.radiusLg)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 20

                    // Left: Avatar with glowing accent ring
                    Rectangle {
                        Layout.preferredWidth: 96
                        Layout.preferredHeight: 96
                        radius: root.rad(48)
                        color: NexaUI.NexaColors.surfaceContainerHighest
                        border.width: 2.5
                        border.color: NexaUI.NexaColors.primary

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: root.rad(44)
                            clip: true
                            color: NexaUI.NexaColors.surfaceContainer

                            Image {
                                id: avatarImg
                                anchors.fill: parent
                                source: root.avatarUrl
                                sourceSize: Qt.size(192, 192)
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectCrop
                                visible: root.avatarLoaded && avatarImg.status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !avatarImg.visible
                                text: ""
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 42
                                color: NexaUI.NexaColors.primary
                            }
                        }
                    }

                    // Middle: Username, Host & Environment
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            spacing: 10

                            StyledText {
                                text: root.userName !== "" ? root.userName : "User"
                                font.pixelSize: 22
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                            }

                            // Host Tag Pill
                            Rectangle {
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: hostLabel.implicitWidth + 14
                                radius: root.rad(11)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                StyledText {
                                    id: hostLabel
                                    anchors.centerIn: parent
                                    text: "@" + (root.hostName !== "" ? root.hostName : "nexa")
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: NexaUI.NexaColors.secondary
                                }
                            }

                            // Admin / User Badge
                            Rectangle {
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: badgeLabel.implicitWidth + 14
                                radius: root.rad(11)
                                color: Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.16)
                                border.width: 1
                                border.color: Qt.rgba(NexaUI.NexaColors.primary.r, NexaUI.NexaColors.primary.g, NexaUI.NexaColors.primary.b, 0.35)

                                Row {
                                    id: badgeLabel
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "󰌽"
                                        font.family: NexaUI.NexaTypography.familyIcon
                                        font.pixelSize: 12
                                        color: NexaUI.NexaColors.primary
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Wheel / Sudoer"
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: NexaUI.NexaColors.primary
                                    }
                                }
                            }
                        }

                        StyledText {
                            text: (root.osInfo !== "" ? root.osInfo : "Nexa Desktop") + " • " + (root.shellInfo !== "" ? ("Shell: " + root.shellInfo) : "Shell: Linux")
                            font.pixelSize: 12
                            color: NexaUI.NexaColors.mutedText
                        }

                        StyledText {
                            text: "Session Uptime ~ " + (root.uptimeText !== "" ? root.uptimeText : "active")
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.mutedText
                        }
                    }

                    // Right: Quick Avatar Presets Selector
                    ColumnLayout {
                        Layout.preferredWidth: 260
                        spacing: 8

                        StyledText {
                            text: "AVATAR PRESETS"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.8
                            color: NexaUI.NexaColors.mutedText
                        }

                        RowLayout {
                            spacing: 8

                            Repeater {
                                model: root.avatarPresets

                                ClickableRect {
                                    id: presetChip
                                    required property var modelData
                                    Layout.preferredWidth: 42
                                    Layout.preferredHeight: 42
                                    radius: root.rad(21)
                                    color: root.activeAvatarPreset === modelData.id
                                        ? NexaUI.NexaColors.primaryContainer
                                        : (presetChip.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                    border.width: root.activeAvatarPreset === modelData.id ? 2 : 1
                                    border.color: root.activeAvatarPreset === modelData.id ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setAvatarPreset(modelData.id)

                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: 5
                                        source: "file://" + Quickshell.env("HOME") + "/.config/nexa/config/avatars/" + presetChip.modelData.file
                                        sourceSize: Qt.size(64, 64)
                                        asynchronous: true
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── 2. ARTWORK & WALLPAPERS (1:2 SPLIT) ────────────────────────────
            Column {
                width: parent.width
                spacing: 8

                StyledText {
                    text: "DESKTOP & LOCK SCREEN ARTWORK"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.0
                    color: NexaUI.NexaColors.mutedText
                    leftPadding: 4
                }

                RowLayout {
                    width: parent.width
                    height: 160
                    spacing: 14

                    // Left Card: Lock Screen Wallpaper Preview
                    Rectangle {
                        id: lockArtCard
                        Layout.preferredWidth: Math.round(parent.width * 0.35)
                        Layout.fillHeight: true
                        radius: root.rad(NexaUI.NexaTokens.radiusLg)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: lockArtMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                        clip: true

                        scale: lockArtMouse.pressed ? 0.985 : (lockArtMouse.containsMouse ? 1.008 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        Image {
                            anchors.fill: parent
                            source: root.getThumbSource(root.lockWallpaperPath, root.lockWallpaperType)
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            onStatusChanged: {
                                if (status === Image.Error) {
                                    const cPath = root.cleanPath(root.lockWallpaperPath);
                                    const fileName = cPath.substring(cPath.lastIndexOf("/") + 1);
                                    source = "file://" + Quickshell.env("HOME") + "/.cache/nexa/wallpapers/thumbs/" + fileName + ".jpg";
                                }
                            }
                        }

                        // Gradient protection
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.45) }
                                GradientStop { position: 0.5; color: "transparent" }
                                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.65) }
                            }
                        }

                        // Badge Top Left
                        Rectangle {
                            anchors { top: parent.top; left: parent.left; margins: 10 }
                            height: 22
                            width: lockBadgeRow.implicitWidth + 14
                            radius: root.rad(11)
                            color: Qt.rgba(0, 0, 0, 0.65)

                            Row {
                                id: lockBadgeRow
                                anchors.centerIn: parent
                                spacing: 5

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰌾"
                                    color: "white"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 11
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Lock Screen"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: "white"
                                }
                            }
                        }

                        // Bottom Action Cue
                        StyledText {
                            anchors { bottom: parent.bottom; left: parent.left; margins: 10 }
                            text: "Click to Switch Theme ↗"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: lockArtMouse.containsMouse ? NexaUI.NexaColors.primary : "white"
                        }

                        MouseArea {
                            id: lockArtMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openLockTab()
                        }
                    }

                    // Right Card: Desktop Wallpaper Preview
                    Rectangle {
                        id: wpArtCard
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: root.rad(NexaUI.NexaTokens.radiusLg)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: wpArtMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border
                        clip: true

                        scale: wpArtMouse.pressed ? 0.985 : (wpArtMouse.containsMouse ? 1.008 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        Image {
                            anchors.fill: parent
                            source: root.getThumbSource(root.wallpaperPath, root.wallpaperType)
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                        }

                        // Horizontal Dark Fade Overlay
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.00; color: Qt.rgba(NexaUI.NexaColors.background.r, NexaUI.NexaColors.background.g, NexaUI.NexaColors.background.b, 0.92) }
                                GradientStop { position: 0.32; color: Qt.rgba(NexaUI.NexaColors.background.r, NexaUI.NexaColors.background.g, NexaUI.NexaColors.background.b, 0.80) }
                                GradientStop { position: 0.58; color: Qt.rgba(NexaUI.NexaColors.background.r, NexaUI.NexaColors.background.g, NexaUI.NexaColors.background.b, 0.35) }
                                GradientStop { position: 1.00; color: "transparent" }
                            }
                        }

                        // Overlay Information
                        ColumnLayout {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 20 }
                            spacing: 4

                            Rectangle {
                                Layout.preferredHeight: 20
                                Layout.preferredWidth: wpBadgeText.implicitWidth + 12
                                radius: root.rad(10)
                                color: NexaUI.NexaColors.primaryContainer

                            StyledText {
                                    id: wpBadgeText
                                    anchors.centerIn: parent
                                    text: "DESKTOP WALLPAPER"
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.onPrimaryContainer
                                }
                            }

                            StyledText {
                                text: {
                                    const p = root.wallpaperPath;
                                    return p !== "" ? p.substring(p.lastIndexOf("/") + 1) : "Default Wallpaper";
                                }
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                            }

                            StyledText {
                                text: "Click to open 3D Wallpaper Carousel"
                                font.pixelSize: 12
                                color: wpArtMouse.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                            }
                        }

                        MouseArea {
                            id: wpArtMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openWallpaper()
                        }
                    }
                }
            }

            // ── 3. SYSTEM & HARDWARE SPECIFICATIONS ───────────────────────────
            Column {
                width: parent.width
                spacing: 8

                StyledText {
                    text: "SYSTEM SPECIFICATIONS"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.0
                    color: NexaUI.NexaColors.mutedText
                    leftPadding: 4
                }

                GridLayout {
                    width: parent.width
                    columns: 3
                    rowSpacing: 10
                    columnSpacing: 10

                    // Spec 1: Distro
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰣇"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.primary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "Distribution"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText { text: root.osInfo !== "" ? root.osInfo : "Linux"; font.pixelSize: 13; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                            }
                        }
                    }

                    // Spec 2: Kernel
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰒋"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.secondary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "Kernel"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText { text: root.kernelInfo !== "" ? root.kernelInfo : "Linux Kernel"; font.pixelSize: 12; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                            }
                        }
                    }

                    // Spec 3: Desktop Shell
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰍹"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.tertiary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "Desktop Compositor"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText { text: "Nexa • Hyprland"; font.pixelSize: 13; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                            }
                        }
                    }

                    // Spec 4: CPU
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰍛"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.primary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "Processor (CPU)"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText {
                                    text: root.cpuInfo !== "" ? root.cpuInfo : "Multi-core Processor"
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: NexaUI.NexaColors.text
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                            }
                        }
                    }

                    // Spec 5: Memory
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰘚"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.secondary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "Memory Usage (RAM)"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText { text: root.memoryInfo !== "" ? root.memoryInfo : "RAM"; font.pixelSize: 13; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                            }
                        }
                    }

                    // Spec 6: Shell
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: root.rad(NexaUI.NexaTokens.radiusMd)
                        color: NexaUI.NexaColors.surfaceContainer
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: NexaUI.NexaColors.border

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Text {
                                text: "󰞷"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 24
                                color: NexaUI.NexaColors.tertiary
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText { text: "User Shell"; font.pixelSize: 11; color: NexaUI.NexaColors.mutedText }
                                StyledText { text: root.shellInfo !== "" ? ("/bin/" + root.shellInfo) : "/bin/bash"; font.pixelSize: 13; font.weight: Font.Bold; color: NexaUI.NexaColors.text }
                            }
                        }
                    }
                }
            }

            // ── 4. NEXA PROGRESSION & ARCADE STATS ────────────────────────────
            Rectangle {
                width: parent.width
                height: 80
                radius: root.rad(NexaUI.NexaTokens.radiusLg)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 24

                    // Level & Rank
                    Row {
                        spacing: 12
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 44
                            radius: root.rad(10)
                            color: NexaUI.NexaColors.primaryContainer

                            Glyph {
                                anchors.centerIn: parent
                                text: "military_tech"
                                font.pixelSize: 22
                                color: NexaUI.NexaColors.onPrimaryContainer
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            StyledText {
                                text: "Level " + Services.LockStats.level + " • " + Services.LockStats.rank
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.text
                            }

                            StyledText {
                                text: Services.LockStats.xp.toLocaleString(Qt.locale(), "f", 0) + " total XP"
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Streak
                    Row {
                        spacing: 8
                        Glyph {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "local_fire_department"
                            font.pixelSize: 18
                            color: NexaUI.NexaColors.primary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Services.LockStats.liveStreak + "-day streak"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                        }
                    }

                    // Trophies
                    Row {
                        spacing: 8
                        Glyph {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "emoji_events"
                            font.pixelSize: 18
                            color: NexaUI.NexaColors.secondary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Services.LockStats.achievements.length + "/" + Services.LockStats.achievementDefs.length + " trophies"
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: NexaUI.NexaColors.text
                        }
                    }
                }
            }

            // ── 5. QUICK ACTIONS FOOTER ───────────────────────────────────────
            RowLayout {
                width: parent.width
                spacing: 12

                ClickableRect {
                    id: lockSessionBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: root.rad(10)
                    color: lockSessionBtn.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer
                    border.width: 1
                    border.color: NexaUI.NexaColors.border
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.lockNow()

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        Glyph { text: "lock"; font.pixelSize: 16; color: NexaUI.NexaColors.primary }
                        StyledText { text: "Lock Session"; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                    }
                }

                ClickableRect {
                    id: openWpBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: root.rad(10)
                    color: openWpBtn.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer
                    border.width: 1
                    border.color: NexaUI.NexaColors.border
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openWallpaper()

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        Text { text: "󰸉"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.secondary }
                        StyledText { text: "Wallpaper Carousel"; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                    }
                }

                ClickableRect {
                    id: openLockBtn
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: root.rad(10)
                    color: openLockBtn.hovered ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainer
                    border.width: 1
                    border.color: NexaUI.NexaColors.border
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openLockTab()

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        Text { text: "󰌾"; font.family: NexaUI.NexaTypography.familyIcon; font.pixelSize: 16; color: NexaUI.NexaColors.tertiary }
                        StyledText { text: "Lock Screen Themes"; font.pixelSize: 12; font.weight: Font.Medium; color: NexaUI.NexaColors.text }
                    }
                }
            }
        }
    }
}
