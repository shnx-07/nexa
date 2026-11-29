// pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../../NewNexaUI" as NexaUI

Item {
    id: root

    anchors.fill: parent

    signal requestClose()

    function rad(n) {
        if (NexaUI.NexaTokens.nexaRounding === 0) return 0;
        return Math.max(0, Math.round(n * (NexaUI.NexaTokens.nexaRounding / 10.0)));
    }

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"
    readonly property string motionConfigPath: Quickshell.env("HOME") + "/.config/nexa/config/motion.json"

    // ────────────────────────────────────────────────────────────
    // STATE & MODELS
    // ────────────────────────────────────────────────────────────
    property bool masterEnabled: true
    property real motionScale: 1.0
    property bool reduceMotion: false
    property bool slowMotion: false
    property string activePreset: "fluid"
    property string activeProfile: "slidefade"

    property string selectedCurve: "nexa_fluid"
    property var curvesList: [
        { "name": "nexa_fluid", "x0": 0.05, "y0": 0.9, "x1": 0.1, "y1": 1.05 },
        { "name": "nexa_snappy", "x0": 0.2, "y0": 0.9, "x1": 0.1, "y1": 1.0 },
        { "name": "nexa_bouncy", "x0": 0.68, "y0": -0.6, "x1": 0.32, "y1": 1.6 },
        { "name": "nexa_slidefade", "x0": 0.16, "y0": 1.0, "x1": 0.3, "y1": 1.0 },
        { "name": "nexa_gentle", "x0": 0.25, "y0": 1.0, "x1": 0.5, "y1": 1.0 },
        { "name": "nexa_pop", "x0": 0.34, "y0": 1.56, "x1": 0.64, "y1": 1.0 },
        { "name": "easeOutQuint", "x0": 0.23, "y0": 1.0, "x1": 0.32, "y1": 1.0 },
        { "name": "quick", "x0": 0.15, "y0": 0.0, "x1": 0.1, "y1": 1.0 },
        { "name": "snap", "x0": 0.05, "y0": 0.9, "x1": 0.1, "y1": 1.05 }
    ]

    property var leavesList: [
        { "leaf": "windowsIn", "enabled": true, "speed": 4.2, "bezier": "nexa_fluid", "style": "popin 85%" },
        { "leaf": "windowsOut", "enabled": true, "speed": 3.5, "bezier": "nexa_fluid", "style": "popin 85%" },
        { "leaf": "windowsMove", "enabled": true, "speed": 4.5, "bezier": "nexa_fluid", "style": "" },
        { "leaf": "workspaces", "enabled": true, "speed": 4.8, "bezier": "nexa_slidefade", "style": "slidefade 20%" },
        { "leaf": "specialWorkspace", "enabled": true, "speed": 4.5, "bezier": "nexa_fluid", "style": "slidevert" },
        { "leaf": "layers", "enabled": true, "speed": 4.0, "bezier": "nexa_fluid", "style": "popin 90%" },
        { "leaf": "fade", "enabled": true, "speed": 3.5, "bezier": "nexa_fluid", "style": "" },
        { "leaf": "border", "enabled": true, "speed": 4.0, "bezier": "nexa_fluid", "style": "" }
    ]

    readonly property var personalityProfiles: [
        { "id": "fluid", "name": "Fluid", "desc": "Apple organic harmonic spring", "icon": "󰀵" },
        { "id": "snappy", "name": "Snappy", "desc": "180ms crisp high responsiveness", "icon": "󰅒" },
        { "id": "bouncy", "name": "Bouncy", "desc": "Elastic overshoot recoil physics", "icon": "󰑮" },
        { "id": "slidefade", "name": "Slide & Fade", "desc": "Combined translate & crossfade", "icon": "󰖲" },
        { "id": "cinematic", "name": "Cinematic", "desc": "Luxurious velvety slow easing", "icon": "󰏢" },
        { "id": "arcade", "name": "Arcade Pop", "desc": "Center 50% pop-in scale rebound", "icon": "󱐋" },
        { "id": "air", "name": "Air Float", "desc": "Feather-light ethereal float", "icon": "󰘦" },
        { "id": "mechanical", "name": "Mechanical", "desc": "Rigid industrial linear dynamics", "icon": "󰌌" },
        { "id": "minimal", "name": "Minimal", "desc": "Zero motion translation (pure fade)", "icon": "󰅖" },
        { "id": "off", "name": "Disabled", "desc": "Instantaneous 0ms cut (0 latency)", "icon": "󰊴" }
    ]

    readonly property var feels: [
        { "name": "Linear", "c": [0.0, 0.0, 1.0, 1.0] },
        { "name": "Gentle", "c": [0.45, 0.0, 0.25, 1.0] },
        { "name": "Smooth", "c": [0.25, 0.1, 0.25, 1.0] },
        { "name": "Snappy", "c": [0.3, 0.0, 0.1, 1.0] },
        { "name": "Bouncy", "c": [0.34, 1.5, 0.64, 1.0] }
    ]

    // ────────────────────────────────────────────────────────────
    // TOAST FEEDBACK
    // ────────────────────────────────────────────────────────────
    property string toastText: ""
    property bool toastVisible: false

    function showToast(msg) {
        toastText = msg;
        toastVisible = true;
        toastTimer.restart();
    }

    Timer {
        id: toastTimer
        interval: 2200
        repeat: false
        onTriggered: root.toastVisible = false
    }

    // ────────────────────────────────────────────────────────────
    // CURVE HELPERS
    // ────────────────────────────────────────────────────────────
    function getCurve(name) {
        for (let i = 0; i < curvesList.length; i++) {
            if (curvesList[i].name === name) return curvesList[i];
        }
        return { "name": name, "x0": 0.25, "y0": 0.1, "x1": 0.25, "y1": 1.0 };
    }

    function curveNames() {
        let names = [];
        for (let i = 0; i < curvesList.length; i++) {
            names.push(curvesList[i].name);
        }
        return names;
    }

    function isFeelActive(c) {
        const q = getCurve(selectedCurve);
        return Math.abs(q.x0 - c[0]) < 0.04 && Math.abs(q.y0 - c[1]) < 0.04
            && Math.abs(q.x1 - c[2]) < 0.04 && Math.abs(q.y1 - c[3]) < 0.04;
    }

    function upsertCurve(name, x0, y0, x1, y1) {
        if (!name || name.trim() === "") return;
        let nextList = [];
        let found = false;
        for (let i = 0; i < curvesList.length; i++) {
            if (curvesList[i].name === name) {
                nextList.push({ "name": name, "x0": x0, "y0": y0, "x1": x1, "y1": y1 });
                found = true;
            } else {
                nextList.push(curvesList[i]);
            }
        }
        if (!found) {
            nextList.push({ "name": name, "x0": x0, "y0": y0, "x1": x1, "y1": y1 });
        }
        curvesList = nextList;

        // Apply dynamically in background (execDetached never drops rapid updates)
        Quickshell.execDetached([
            root.nexadBin,
            "hypr",
            "animations",
            "curve",
            name,
            x0.toFixed(3),
            y0.toFixed(3),
            x1.toFixed(3),
            y1.toFixed(3)
        ]);
    }

    function addCustomCurve() {
        let idx = 1;
        let name = "custom" + idx;
        const existing = curveNames();
        while (existing.indexOf(name) >= 0) {
            idx++;
            name = "custom" + idx;
        }
        upsertCurve(name, 0.25, 0.1, 0.25, 1.0);
        selectedCurve = name;
        showToast("Created curve: " + name);
    }

    function resetOrDeleteCurve(name) {
        if (name.startsWith("custom")) {
            let nextList = [];
            for (let i = 0; i < curvesList.length; i++) {
                if (curvesList[i].name !== name) nextList.push(curvesList[i]);
            }
            curvesList = nextList;
            if (curvesList.length > 0) selectedCurve = curvesList[0].name;
            showToast("Deleted curve: " + name);
        } else {
            // Reset to defaults
            const defaults = {
                "nexa_fluid": [0.05, 0.9, 0.1, 1.05],
                "nexa_snappy": [0.2, 0.9, 0.1, 1.0],
                "nexa_bouncy": [0.68, -0.6, 0.32, 1.6],
                "nexa_slidefade": [0.16, 1.0, 0.3, 1.0],
                "nexa_gentle": [0.25, 1.0, 0.5, 1.0],
                "nexa_pop": [0.34, 1.56, 0.64, 1.0],
                "easeOutQuint": [0.23, 1.0, 0.32, 1.0],
                "quick": [0.15, 0.0, 0.1, 1.0],
                "snap": [0.05, 0.9, 0.1, 1.05]
            };
            if (defaults[name]) {
                const c = defaults[name];
                upsertCurve(name, c[0], c[1], c[2], c[3]);
                showToast("Reset curve: " + name);
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // LEAF HELPERS
    // ────────────────────────────────────────────────────────────
    function updateLeaf(leaf, key, val) {
        let nextList = [];
        for (let i = 0; i < leavesList.length; i++) {
            let row = Object.assign({}, leavesList[i]);
            if (row.leaf === leaf) {
                row[key] = val;
                // Live Hyprland update (execDetached never drops rapid clicks)
                Quickshell.execDetached([
                    root.nexadBin,
                    "hypr",
                    "animations",
                    "leaf",
                    row.leaf,
                    row.enabled ? "true" : "false",
                    Number(row.speed).toFixed(1),
                    row.bezier || "nexa_fluid",
                    row.style || ""
                ]);
            }
            nextList.push(row);
        }
        leavesList = nextList;
    }

    function styleOptionsForLeaf(leaf) {
        if (!leaf) return ["default"];
        if (leaf.startsWith("windows")) {
            return ["default", "popin 85%", "popin 70%", "slide", "gnomed"];
        }
        if (leaf.startsWith("workspaces") || leaf === "specialWorkspace") {
            return ["default", "slidefade 20%", "slide", "slidevert", "fade", "slidefadevert 25%"];
        }
        if (leaf === "layers") {
            return ["default", "popin 90%", "slide", "fade"];
        }
        return ["default", "fade", "slide"];
    }

    // ────────────────────────────────────────────────────────────
    // PROCESS IPC
    // ────────────────────────────────────────────────────────────
    Process {
        id: loadStatusProcess
        command: [root.nexadBin, "hypr", "animations", "status"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!this.text || this.text.trim() === "") return;
                try {
                    const data = JSON.parse(this.text);
                    if (data) {
                        if (data.enabled !== undefined) root.masterEnabled = data.enabled;
                        if (data.motionScale !== undefined) root.motionScale = data.motionScale;
                        if (data.reduceMotion !== undefined) root.reduceMotion = data.reduceMotion;
                        if (data.slowMotion !== undefined) root.slowMotion = data.slowMotion;
                        if (data.hyprAnimationProfile) {
                            root.activeProfile = data.hyprAnimationProfile;
                            root.activePreset = data.hyprAnimationProfile;
                        }
                        if (Array.isArray(data.curves) && data.curves.length > 0) {
                            let curMap = {};
                            for (let i = 0; i < root.curvesList.length; i++) {
                                curMap[root.curvesList[i].name] = root.curvesList[i];
                            }
                            for (let j = 0; j < data.curves.length; j++) {
                                curMap[data.curves[j].name] = data.curves[j];
                            }
                            root.curvesList = Object.values(curMap);
                        }
                        if (Array.isArray(data.leaves) && data.leaves.length > 0) {
                            let leafMap = {};
                            for (let i = 0; i < root.leavesList.length; i++) {
                                leafMap[root.leavesList[i].leaf] = root.leavesList[i];
                            }
                            for (let j = 0; j < data.leaves.length; j++) {
                                leafMap[data.leaves[j].leaf] = data.leaves[j];
                            }
                            root.leavesList = Object.values(leafMap);
                        }
                    }
                } catch (e) {
                    console.warn("[MotionSettings] parse status failed:", e);
                }
            }
        }
    }

    Process { id: applyCurveProcess }
    Process { id: applyLeafProcess }
    Process { id: profileProcess }
    Process {
        id: slowmoProcess
        onExited: (code) => {
            root.showToast(root.slowMotion ? "Slow-Motion (5x) engaged" : "Normal motion restored");
        }
    }
    Process {
        id: persistProcess
        command: [root.nexadBin, "hypr", "animations", "persist"]
        onExited: (code) => {
            if (code === 0) root.showToast("Animation configuration committed & saved");
            else root.showToast("Failed to persist animation settings");
        }
    }

    function applyProfile(id) {
        activeProfile = id;
        activePreset = id;
        NexaUI.NexaMotion.hyprAnimationProfile = id;
        Quickshell.execDetached([root.nexadBin, "hypr", "animations", "profile", id]);
        showToast("Applied & saved profile: " + id);
    }

    Timer {
        id: loadStatusTimer
        interval: 350
        repeat: false
        onTriggered: {
            loadStatusProcess.running = true;
        }
    }

    function toggleSlowMotion(val) {
        slowMotion = val;
        slowmoProcess.command = [root.nexadBin, "hypr", "animations", "slowmo", val ? "true" : "false"];
        slowmoProcess.running = true;
    }

    // ────────────────────────────────────────────────────────────
    // MAIN CONTENT SCROLL
    // ────────────────────────────────────────────────────────────
    Flickable {
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            bottom: footerBar.top
            topMargin: 18
            leftMargin: 18
            rightMargin: 18
            bottomMargin: 10
        }
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 24
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        NexaUI.NexaSmoothScroll {}

        ColumnLayout {
            id: contentCol
            width: parent.width
            spacing: 16

            // ────────────────────────────────────────────────────────────
            // 1. MASTER MOTION INSTRUMENT HEADER
            // ────────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: masterHeadCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: masterHeadCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 44
                            height: 44
                            radius: root.rad(22)
                            color: NexaUI.NexaColors.primaryContainer
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                anchors.centerIn: parent
                                text: "󰏢"
                                font.family: NexaUI.NexaTypography.familyIcon
                                font.pixelSize: 22
                                color: NexaUI.NexaColors.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                text: "Desktop Motion & Easing"
                                font.family: NexaUI.NexaTypography.familyDisplay
                                font.pixelSize: 16
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Text {
                                text: "Compositor dynamics, interactive 2D cubic bezier curves & per-leaf Hyprland transitions"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Master Switch
                        RowLayout {
                            spacing: 8

                            Text {
                                text: root.masterEnabled ? "ANIMATIONS ON" : "ANIMATIONS OFF"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: root.masterEnabled ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                            }

                            NexaUI.NexaToggle {
                                checked: root.masterEnabled
                                onToggled: (val) => {
                                    root.masterEnabled = val;
                                    if (val) {
                                        root.applyProfile(root.activeProfile || "fluid");
                                    } else {
                                        root.applyProfile("off");
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                        opacity: 0.6
                    }

                    // Global Tweaks: Speed Scale, Reduce Motion, Slow-Mo (5x)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        // Speed Scale Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 52
                            radius: root.rad(10)
                            color: NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "Shell Speed Scale"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.text
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(root.motionScale * 100) + "%"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.primary
                                    }
                                }

                                NexaUI.NexaSlider {
                                    Layout.fillWidth: true
                                    sliderHeight: 18
                                    from: 0.25
                                    to: 2.50
                                    stepSize: 0.05
                                    value: root.motionScale
                                    onMoved: (val) => {
                                        root.motionScale = Math.round(val * 20) / 20;
                                        NexaUI.NexaMotion.setAnimationSpeed(root.motionScale);
                                    }
                                }
                            }
                        }

                        // Reduce Motion Card
                        Rectangle {
                            implicitWidth: redMotionCol.implicitWidth + 24
                            implicitHeight: 52
                            radius: root.rad(10)
                            color: root.reduceMotion ? NexaUI.NexaColors.secondaryContainer : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: root.reduceMotion ? NexaUI.NexaColors.secondary : NexaUI.NexaColors.border

                            RowLayout {
                                id: redMotionCol
                                anchors.centerIn: parent
                                spacing: 10

                                ColumnLayout {
                                    spacing: 1
                                    Text {
                                        text: "Reduce Motion"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.text
                                    }
                                    Text {
                                        text: "Snap directly without easing"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 9
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                }

                                NexaUI.NexaToggle {
                                    checked: root.reduceMotion
                                    onToggled: (val) => {
                                        root.reduceMotion = val;
                                        if (val) root.applyProfile("minimal");
                                        else root.applyProfile(root.activeProfile || "fluid");
                                    }
                                }
                            }
                        }

                        // 5x Slow-Motion Audit Mode Card
                        Rectangle {
                            id: slowmoBtn
                            implicitWidth: slowmoRow.implicitWidth + 24
                            implicitHeight: 52
                            radius: root.rad(10)
                            color: root.slowMotion ? NexaUI.NexaColors.primaryContainer : (slowmoHover.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                            border.width: root.slowMotion ? 1.5 : NexaUI.NexaTokens.borderThin
                            border.color: root.slowMotion ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                            RowLayout {
                                id: slowmoRow
                                anchors.centerIn: parent
                                spacing: 8

                                Text {
                                    text: "󰔚"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 15
                                    color: root.slowMotion ? NexaUI.NexaColors.primary : NexaUI.NexaColors.text
                                }

                                ColumnLayout {
                                    spacing: 1
                                    Text {
                                        text: "Slow-Mo (5x)"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: root.slowMotion ? NexaUI.NexaColors.onPrimaryContainer : NexaUI.NexaColors.text
                                    }
                                    Text {
                                        text: root.slowMotion ? "Active · Inspecting Easing" : "Click to audit curves visually"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 9
                                        color: root.slowMotion ? NexaUI.NexaColors.primary : NexaUI.NexaColors.mutedText
                                    }
                                }
                            }

                            MouseArea {
                                id: slowmoHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSlowMotion(!root.slowMotion)
                            }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────────
            // 2. COMPOSITOR PERSONALITY PRESETS
            // ────────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: profilesCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: profilesCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Compositor Animation Profiles"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            font.bold: true
                            color: NexaUI.NexaColors.text
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "Select a physics profile to instantly reload Hyprland window & workspace easing"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.mutedText
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 5
                        columnSpacing: 10
                        rowSpacing: 10

                        Repeater {
                            model: root.personalityProfiles

                            Rectangle {
                                id: profileTile
                                required property var modelData
                                Layout.fillWidth: true
                                height: 68
                                radius: root.rad(10)
                                readonly property bool isSelected: root.activeProfile === modelData.id

                                color: isSelected
                                    ? NexaUI.NexaColors.text
                                    : (profHover.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                border.width: isSelected ? 0 : NexaUI.NexaTokens.borderThin
                                border.color: isSelected ? "transparent" : NexaUI.NexaColors.border

                                Behavior on color { ColorAnimation { duration: 140 } }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: profileTile.modelData.icon
                                            font.family: NexaUI.NexaTypography.familyIcon
                                            font.pixelSize: 14
                                            color: profileTile.isSelected ? NexaUI.NexaColors.surface : NexaUI.NexaColors.primary
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: profileTile.modelData.name
                                            font.family: NexaUI.NexaTypography.familyBody
                                            font.pixelSize: 12
                                            font.weight: profileTile.isSelected ? Font.Bold : Font.DemiBold
                                            elide: Text.ElideRight
                                            color: profileTile.isSelected ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: profileTile.modelData.desc
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 9
                                        elide: Text.ElideRight
                                        color: profileTile.isSelected ? Qt.rgba(NexaUI.NexaColors.surface.r, NexaUI.NexaColors.surface.g, NexaUI.NexaColors.surface.b, 0.75) : NexaUI.NexaColors.mutedText
                                    }
                                }

                                MouseArea {
                                    id: profHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applyProfile(profileTile.modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────────
            // 3. INTERACTIVE 2D CUBIC BEZIER WORKSHOP
            // ────────────────────────────────────────────────────────────
            Rectangle {
                id: workshopCard
                Layout.fillWidth: true
                implicitHeight: workshopCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                readonly property var currentCurveObj: root.getCurve(root.selectedCurve)

                ColumnLayout {
                    id: workshopCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    // Workshop Header & Actions
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            spacing: 1
                            Text {
                                text: "Cubic Bezier Curve Workshop"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 13
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "Drag control points P0 & P1 to mold custom easing curves with elastic recoil & overshoot"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // New Curve Button
                        Rectangle {
                            implicitWidth: newBtnTxt.implicitWidth + 20
                            height: 32
                            radius: root.rad(16)
                            color: newBtnHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    text: "+"
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 14
                                    font.bold: true
                                    color: NexaUI.NexaColors.primary
                                }
                                Text {
                                    id: newBtnTxt
                                    text: "New Curve"
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    color: NexaUI.NexaColors.text
                                }
                            }

                            MouseArea {
                                id: newBtnHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.addCustomCurve()
                            }
                        }

                        // Reset / Delete Curve Button
                        Rectangle {
                            implicitWidth: rstBtnTxt.implicitWidth + 20
                            height: 32
                            radius: root.rad(16)
                            color: rstBtnHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                            border.width: NexaUI.NexaTokens.borderThin
                            border.color: NexaUI.NexaColors.border

                            Text {
                                id: rstBtnTxt
                                anchors.centerIn: parent
                                text: root.selectedCurve.startsWith("custom") ? "Delete" : "Reset"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 11
                                color: root.selectedCurve.startsWith("custom") ? NexaUI.NexaColors.error : NexaUI.NexaColors.mutedText
                            }

                            MouseArea {
                                id: rstBtnHov
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.resetOrDeleteCurve(root.selectedCurve)
                            }
                        }
                    }

                    // Curve Chips Selector with smooth horizontal flick
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.preferredWidth: 46
                            text: "CURVE"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.mutedText
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            contentWidth: curveChipsRow.implicitWidth + 12
                            contentHeight: 32
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Row {
                                id: curveChipsRow
                                spacing: 6

                                Repeater {
                                    model: root.curveNames()

                                    Rectangle {
                                        id: curveChip
                                        required property var modelData
                                        readonly property bool isCurSelected: root.selectedCurve === modelData
                                        width: chipText.implicitWidth + 20
                                        height: 28
                                        radius: root.rad(14)
                                        color: isCurSelected
                                            ? NexaUI.NexaColors.text
                                            : (chipHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                        border.width: isCurSelected ? 0 : 1
                                        border.color: isCurSelected ? "transparent" : NexaUI.NexaColors.border

                                        Text {
                                            id: chipText
                                            anchors.centerIn: parent
                                            text: curveChip.modelData
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 11
                                            font.weight: curveChip.isCurSelected ? Font.Bold : Font.Normal
                                            color: curveChip.isCurSelected ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                        }

                                        MouseArea {
                                            id: chipHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.selectedCurve = curveChip.modelData
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // One-Tap Feel Presets
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.preferredWidth: 46
                            text: "FEEL"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: NexaUI.NexaColors.mutedText
                        }

                        Repeater {
                            model: root.feels

                            Rectangle {
                                id: feelChip
                                required property var modelData
                                readonly property bool isFeelActive: root.isFeelActive(modelData.c)
                                implicitWidth: feelTxt.implicitWidth + 20
                                height: 28
                                radius: root.rad(14)
                                color: isFeelActive
                                    ? NexaUI.NexaColors.text
                                    : (feelHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh)
                                border.width: isFeelActive ? 0 : 1
                                border.color: isFeelActive ? "transparent" : NexaUI.NexaColors.border

                                Text {
                                    id: feelTxt
                                    anchors.centerIn: parent
                                    text: feelChip.modelData.name
                                    font.family: NexaUI.NexaTypography.familyBody
                                    font.pixelSize: 11
                                    font.weight: feelChip.isFeelActive ? Font.Bold : Font.Normal
                                    color: feelChip.isFeelActive ? NexaUI.NexaColors.surface : NexaUI.NexaColors.text
                                }

                                MouseArea {
                                    id: feelHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.upsertCurve(root.selectedCurve, feelChip.modelData.c[0], feelChip.modelData.c[1], feelChip.modelData.c[2], feelChip.modelData.c[3]);
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: "one-tap starting baseline"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 10
                            color: NexaUI.NexaColors.mutedText
                        }
                    }

                    // Live Motion Preview Block
                    Rectangle {
                        id: previewBox
                        Layout.fillWidth: true
                        height: 110
                        radius: root.rad(10)
                        color: NexaUI.NexaColors.surfaceContainerHigh
                        border.width: NexaUI.NexaTokens.borderThin
                        border.color: prevArea.containsMouse ? NexaUI.NexaColors.primary : NexaUI.NexaColors.border

                        readonly property real pad: 16
                        readonly property real winW: 56
                        readonly property real leftW: 160
                        readonly property real trackY: 66
                        readonly property real dest: (width - leftW - 2 * pad - winW) * 0.90

                        function replay() {
                            slideAnim.stop();
                            testWin.x = 0;
                            slideAnim.start();
                        }

                        onDestChanged: replay()

                        Connections {
                            target: workshopCard
                            function onCurrentCurveObjChanged() {
                                previewBox.replay();
                            }
                        }

                        RowLayout {
                            anchors { left: parent.left; top: parent.top; margins: 12 }
                            spacing: 8
                            Text {
                                text: "LIVE MOTION PREVIEW"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: NexaUI.NexaColors.mutedText
                            }
                            Text {
                                text: "· tap anywhere to replay"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Left column info
                        Column {
                            anchors {
                                left: parent.left
                                leftMargin: previewBox.pad
                                bottom: parent.bottom
                                bottomMargin: 16
                            }
                            width: previewBox.leftW - 20
                            spacing: 2

                            Text {
                                text: root.selectedCurve
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 13
                                font.bold: true
                                elide: Text.ElideRight
                                color: NexaUI.NexaColors.text
                            }
                            Text {
                                text: "450 ms · Easing.Bezier"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        // Runway Track
                        Item {
                            id: runway
                            anchors {
                                left: parent.left
                                right: parent.right
                                top: parent.top
                                bottom: parent.bottom
                                leftMargin: previewBox.leftW + previewBox.pad
                                rightMargin: previewBox.pad
                            }
                            clip: true

                            // Graduation tick marks
                            Repeater {
                                model: 21
                                delegate: Rectangle {
                                    required property int index
                                    readonly property bool major: index % 5 === 0
                                    x: index / 20 * runway.width
                                    y: previewBox.trackY
                                    width: 1
                                    height: major ? 8 : 4
                                    color: major ? NexaUI.NexaColors.text : NexaUI.NexaColors.border
                                    opacity: major ? 0.35 : 0.2
                                }
                            }

                            // Center Track Line
                            Rectangle {
                                anchors { left: parent.left; right: parent.right }
                                y: previewBox.trackY
                                height: 1
                                color: NexaUI.NexaColors.border
                                opacity: 0.4
                            }

                            // Ghost Destination Target
                            Rectangle {
                                width: previewBox.winW
                                height: 32
                                radius: root.rad(8)
                                color: "transparent"
                                border.width: 1
                                border.color: NexaUI.NexaColors.border
                                opacity: 0.5
                                y: previewBox.trackY - height - 2
                                x: previewBox.dest
                            }

                            // Sliding Test Window
                            Rectangle {
                                id: testWin
                                width: previewBox.winW
                                height: 32
                                radius: root.rad(8)
                                color: NexaUI.NexaColors.text
                                y: previewBox.trackY - height - 2
                                x: 0

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰍹"
                                    font.family: NexaUI.NexaTypography.familyIcon
                                    font.pixelSize: 14
                                    color: NexaUI.NexaColors.surface
                                }
                            }

                            NumberAnimation {
                                id: slideAnim
                                target: testWin
                                property: "x"
                                from: 0
                                to: previewBox.dest
                                duration: 450
                                easing.type: Easing.Bezier
                                easing.bezierCurve: [
                                    workshopCard.currentCurveObj.x0,
                                    workshopCard.currentCurveObj.y0,
                                    workshopCard.currentCurveObj.x1,
                                    workshopCard.currentCurveObj.y1,
                                    1.0, 1.0
                                ]
                            }

                            Text {
                                anchors { left: parent.left; top: parent.top; topMargin: previewBox.trackY + 10 }
                                text: "0.0 START"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                color: NexaUI.NexaColors.mutedText
                            }

                            Text {
                                anchors { right: parent.right; top: parent.top; topMargin: previewBox.trackY + 10 }
                                text: "1.0 SETTLE"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 9
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        MouseArea {
                            id: prevArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: previewBox.replay()
                        }
                    }

                    // 2D Cubic Bezier Canvas Editor & Handle Coordinates
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 20

                        // 2D Canvas Workshop (Explicit minimum and preferred sizes prevent collapse)
                        Item {
                            id: canvasArea
                            Layout.fillWidth: true
                            Layout.minimumWidth: 280
                            Layout.preferredWidth: 420
                            Layout.preferredHeight: 260
                            implicitWidth: 420
                            implicitHeight: 260

                            readonly property real pad: 20
                            readonly property real yMin: -1.0
                            readonly property real yMax: 2.0

                            function px(x) { return pad + x * (width - 2 * pad); }
                            function py(y) { return height - pad - (y - yMin) / (yMax - yMin) * (height - 2 * pad); }
                            function ux(p) { return Math.max(0.0, Math.min(1.0, (p - pad) / (width - 2 * pad))); }
                            function uy(p) { return Math.max(yMin, Math.min(yMax, yMin + (height - pad - p) / (height - 2 * pad) * (yMax - yMin))); }

                            onWidthChanged: bezierCv.requestPaint()
                            onHeightChanged: bezierCv.requestPaint()

                            Rectangle {
                                anchors.fill: parent
                                radius: root.rad(10)
                                color: Qt.rgba(0, 0, 0, 0.22)
                                border.width: 1
                                border.color: NexaUI.NexaColors.border
                            }

                            Canvas {
                                id: bezierCv
                                anchors.fill: parent
                                antialiasing: true

                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.reset();

                                    const cur = workshopCard.currentCurveObj;
                                    const p0x = canvasArea.px(0);
                                    const p0y = canvasArea.py(0);
                                    const p1x = canvasArea.px(1);
                                    const p1y = canvasArea.py(1);
                                    const c0x = canvasArea.px(cur.x0);
                                    const c0y = canvasArea.py(cur.y0);
                                    const c1x = canvasArea.px(cur.x1);
                                    const c1y = canvasArea.py(cur.y1);

                                    // Baseline Progress 0 and 1 rules
                                    ctx.lineWidth = 1;
                                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.12);
                                    ctx.beginPath();
                                    ctx.moveTo(p0x, p0y);
                                    ctx.lineTo(p1x, p0y);
                                    ctx.moveTo(p0x, p1y);
                                    ctx.lineTo(p1x, p1y);
                                    ctx.stroke();

                                    // Diagonal Progress Guide
                                    ctx.lineWidth = 1;
                                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.06);
                                    ctx.beginPath();
                                    ctx.moveTo(p0x, p0y);
                                    ctx.lineTo(p1x, p1y);
                                    ctx.stroke();

                                    // Handle Arms
                                    ctx.lineWidth = 1.5;
                                    ctx.strokeStyle = NexaUI.NexaColors.mutedText;
                                    ctx.beginPath();
                                    ctx.moveTo(p0x, p0y);
                                    ctx.lineTo(c0x, c0y);
                                    ctx.moveTo(p1x, p1y);
                                    ctx.lineTo(c1x, c1y);
                                    ctx.stroke();

                                    // Main Bezier Spline
                                    ctx.lineWidth = 2.5;
                                    ctx.strokeStyle = NexaUI.NexaColors.primary;
                                    ctx.beginPath();
                                    ctx.moveTo(p0x, p0y);
                                    ctx.bezierCurveTo(c0x, c0y, c1x, c1y, p1x, p1y);
                                    ctx.stroke();
                                }
                            }

                            Connections {
                                target: workshopCard
                                function onCurrentCurveObjChanged() {
                                    bezierCv.requestPaint();
                                }
                            }

                            // Control Point P0 Handle Puck
                            Rectangle {
                                id: puck0
                                width: 16
                                height: 16
                                radius: 8
                                x: canvasArea.px(workshopCard.currentCurveObj.x0) - 8
                                y: canvasArea.py(workshopCard.currentCurveObj.y0) - 8
                                color: p0Drag.active ? NexaUI.NexaColors.text : NexaUI.NexaColors.primary
                                border.width: 2
                                border.color: NexaUI.NexaColors.surface

                                DragHandler {
                                    id: p0Drag
                                    target: null
                                    property real startPx: 0
                                    property real startPy: 0
                                    onActiveChanged: {
                                        if (active) {
                                            startPx = canvasArea.px(workshopCard.currentCurveObj.x0);
                                            startPy = canvasArea.py(workshopCard.currentCurveObj.y0);
                                        }
                                    }
                                    onTranslationChanged: {
                                        if (!active) return;
                                        const nx = canvasArea.ux(startPx + translation.x);
                                        const ny = canvasArea.uy(startPy + translation.y);
                                        const cur = workshopCard.currentCurveObj;
                                        root.upsertCurve(root.selectedCurve, nx, ny, cur.x1, cur.y1);
                                        bezierCv.requestPaint();
                                    }
                                }

                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                            }

                            // Control Point P1 Handle Puck
                            Rectangle {
                                id: puck1
                                width: 16
                                height: 16
                                radius: 8
                                x: canvasArea.px(workshopCard.currentCurveObj.x1) - 8
                                y: canvasArea.py(workshopCard.currentCurveObj.y1) - 8
                                color: p1Drag.active ? NexaUI.NexaColors.text : NexaUI.NexaColors.primary
                                border.width: 2
                                border.color: NexaUI.NexaColors.surface

                                DragHandler {
                                    id: p1Drag
                                    target: null
                                    property real startPx: 0
                                    property real startPy: 0
                                    onActiveChanged: {
                                        if (active) {
                                            startPx = canvasArea.px(workshopCard.currentCurveObj.x1);
                                            startPy = canvasArea.py(workshopCard.currentCurveObj.y1);
                                        }
                                    }
                                    onTranslationChanged: {
                                        if (!active) return;
                                        const nx = canvasArea.ux(startPx + translation.x);
                                        const ny = canvasArea.uy(startPy + translation.y);
                                        const cur = workshopCard.currentCurveObj;
                                        root.upsertCurve(root.selectedCurve, cur.x0, cur.y0, nx, ny);
                                        bezierCv.requestPaint();
                                    }
                                }

                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                            }
                        }

                        // Right Column Readouts & Numeric Controls
                        ColumnLayout {
                            Layout.preferredWidth: 260
                            Layout.minimumWidth: 240
                            Layout.fillHeight: true
                            spacing: 12

                            Text {
                                text: "Curve Coordinates"
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 12
                                font.bold: true
                                color: NexaUI.NexaColors.text
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 52
                                radius: root.rad(8)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    Rectangle {
                                        width: 10; height: 10; radius: 5
                                        color: NexaUI.NexaColors.primary
                                    }
                                    Text {
                                        text: "P0 (Start Velocity)"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: workshopCard.currentCurveObj.x0.toFixed(2) + ", " + workshopCard.currentCurveObj.y0.toFixed(2)
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.text
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 52
                                radius: root.rad(8)
                                color: NexaUI.NexaColors.surfaceContainerHigh
                                border.width: 1
                                border.color: NexaUI.NexaColors.border

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    Rectangle {
                                        width: 10; height: 10; radius: 5
                                        color: NexaUI.NexaColors.primary
                                    }
                                    Text {
                                        text: "P1 (Arrival Damping)"
                                        font.family: NexaUI.NexaTypography.familyBody
                                        font.pixelSize: 11
                                        color: NexaUI.NexaColors.mutedText
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: workshopCard.currentCurveObj.x1.toFixed(2) + ", " + workshopCard.currentCurveObj.y1.toFixed(2)
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.text
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: "Points are shared compositor-wide. Leaves in the Advanced table below reference them by name."
                                font.family: NexaUI.NexaTypography.familyBody
                                font.pixelSize: 10
                                color: NexaUI.NexaColors.mutedText
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }

            // ────────────────────────────────────────────────────────────
            // 4. GRANULAR PER-LEAF ANIMATION MATRIX (PIXEL-PERFECT ALIGNED)
            // ────────────────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: leafMatrixCol.implicitHeight + 28
                radius: root.rad(14)
                color: NexaUI.NexaColors.surfaceContainer
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                ColumnLayout {
                    id: leafMatrixCol
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Hyprland Per-Leaf Animation Overrides"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 13
                            font.bold: true
                            color: NexaUI.NexaColors.text
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "Independent speeds, styles & curve bindings for windows, workspaces and layers"
                            font.family: NexaUI.NexaTypography.familyBody
                            font.pixelSize: 11
                            color: NexaUI.NexaColors.mutedText
                        }
                    }

                    // Table Header: EXACT fixed widths match every data row
                    RowLayout {
                        Layout.fillWidth: true
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12
                        opacity: 0.65

                        Text {
                            Layout.preferredWidth: 150
                            Layout.minimumWidth: 150
                            Layout.maximumWidth: 150
                            text: "LEAF ELEMENT"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        Item {
                            Layout.preferredWidth: 50
                            Layout.minimumWidth: 50
                            Layout.maximumWidth: 50
                            Text {
                                anchors.centerIn: parent
                                text: "STATE"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.bold: true
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        Item {
                            Layout.preferredWidth: 120
                            Layout.minimumWidth: 120
                            Layout.maximumWidth: 120
                            Text {
                                anchors.centerIn: parent
                                text: "SPEED"
                                font.family: NexaUI.NexaTypography.familyMono
                                font.pixelSize: 10
                                font.bold: true
                                color: NexaUI.NexaColors.mutedText
                            }
                        }

                        Text {
                            Layout.preferredWidth: 170
                            Layout.minimumWidth: 170
                            Layout.maximumWidth: 170
                            text: "STYLE VARIANT"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        Text {
                            Layout.preferredWidth: 150
                            Layout.minimumWidth: 150
                            Layout.maximumWidth: 150
                            text: "BOUND CURVE"
                            font.family: NexaUI.NexaTypography.familyMono
                            font.pixelSize: 10
                            font.bold: true
                            color: NexaUI.NexaColors.mutedText
                        }

                        Item { Layout.fillWidth: true }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: NexaUI.NexaColors.border
                    }

                    // Leaf Rows: perfectly aligned columns with zero zig-zagging
                    Repeater {
                        model: root.leavesList

                        Rectangle {
                            id: leafRow
                            required property var modelData
                            readonly property string leafName: modelData.leaf
                            readonly property string leafStyle: modelData.style || ""
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: root.rad(8)
                            color: leafRowHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHigh : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 12

                                // 1. Leaf Name
                                Text {
                                    Layout.preferredWidth: 150
                                    Layout.minimumWidth: 150
                                    Layout.maximumWidth: 150
                                    text: leafRow.leafName
                                    font.family: NexaUI.NexaTypography.familyMono
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: leafRow.modelData.enabled ? NexaUI.NexaColors.text : NexaUI.NexaColors.mutedText
                                }

                                // 2. Enabled Toggle
                                Item {
                                    Layout.preferredWidth: 50
                                    Layout.minimumWidth: 50
                                    Layout.maximumWidth: 50
                                    height: 24

                                    NexaUI.NexaToggle {
                                        anchors.centerIn: parent
                                        checked: leafRow.modelData.enabled
                                        onToggled: (val) => root.updateLeaf(leafRow.leafName, "enabled", val)
                                    }
                                }

                                // 3. Speed Stepper (Fixed 120px prevents any crushing)
                                RowLayout {
                                    Layout.preferredWidth: 120
                                    Layout.minimumWidth: 120
                                    Layout.maximumWidth: 120
                                    spacing: 4

                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: NexaUI.NexaColors.surfaceContainerHighest
                                        border.width: 1; border.color: NexaUI.NexaColors.border
                                        Text { anchors.centerIn: parent; text: "−"; font.bold: true; color: NexaUI.NexaColors.text }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const nextSp = Math.max(0.5, +(Number(leafRow.modelData.speed) - 0.5).toFixed(1));
                                                root.updateLeaf(leafRow.leafName, "speed", nextSp);
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: Number(leafRow.modelData.speed).toFixed(1) + " s"
                                        font.family: NexaUI.NexaTypography.familyMono
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: NexaUI.NexaColors.text
                                    }

                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: NexaUI.NexaColors.surfaceContainerHighest
                                        border.width: 1; border.color: NexaUI.NexaColors.border
                                        Text { anchors.centerIn: parent; text: "+"; font.bold: true; color: NexaUI.NexaColors.text }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const nextSp = Math.min(25.0, +(Number(leafRow.modelData.speed) + 0.5).toFixed(1));
                                                root.updateLeaf(leafRow.leafName, "speed", nextSp);
                                            }
                                        }
                                    }
                                }

                                // 4. Style Selector Pill (Clean 170px pill cycles styles on click)
                                Rectangle {
                                    id: styleBoundBtn
                                    Layout.preferredWidth: 170
                                    Layout.minimumWidth: 170
                                    Layout.maximumWidth: 170
                                    height: 28
                                    radius: root.rad(14)
                                    color: stBoundHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.border

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 6

                                        Text {
                                            Layout.fillWidth: true
                                            text: leafRow.leafStyle === "" ? "default" : leafRow.leafStyle
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 11
                                            font.weight: leafRow.leafStyle === "" ? Font.Normal : Font.Bold
                                            elide: Text.ElideRight
                                            color: leafRow.leafStyle === "" ? NexaUI.NexaColors.mutedText : NexaUI.NexaColors.text
                                        }
                                        Text {
                                            text: "▾"
                                            font.pixelSize: 10
                                            color: NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    MouseArea {
                                        id: stBoundHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const opts = root.styleOptionsForLeaf(leafRow.leafName);
                                            const cur = leafRow.leafStyle === "" ? "default" : leafRow.leafStyle;
                                            let curIdx = opts.indexOf(cur);
                                            let nextIdx = (curIdx + 1) % opts.length;
                                            const nextVal = opts[nextIdx] === "default" ? "" : opts[nextIdx];
                                            root.updateLeaf(leafRow.leafName, "style", nextVal);
                                            root.showToast(leafRow.leafName + " style: " + opts[nextIdx]);
                                        }
                                    }
                                }

                                // 5. Bound Curve Selector Pill (Clean 150px pill cycles curves on click)
                                Rectangle {
                                    id: curveBoundBtn
                                    Layout.preferredWidth: 150
                                    Layout.minimumWidth: 150
                                    Layout.maximumWidth: 150
                                    height: 28
                                    radius: root.rad(14)
                                    color: curBoundHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                                    border.width: 1
                                    border.color: NexaUI.NexaColors.border

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 6

                                        Text {
                                            Layout.fillWidth: true
                                            text: leafRow.modelData.bezier || root.selectedCurve
                                            font.family: NexaUI.NexaTypography.familyMono
                                            font.pixelSize: 11
                                            font.bold: true
                                            elide: Text.ElideRight
                                            color: NexaUI.NexaColors.primary
                                        }
                                        Text {
                                            text: "▾"
                                            font.pixelSize: 10
                                            color: NexaUI.NexaColors.mutedText
                                        }
                                    }

                                    MouseArea {
                                        id: curBoundHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const allCurves = root.curveNames();
                                            let curIdx = allCurves.indexOf(leafRow.modelData.bezier || root.selectedCurve);
                                            let nextIdx = (curIdx + 1) % allCurves.length;
                                            root.updateLeaf(leafRow.leafName, "bezier", allCurves[nextIdx]);
                                            root.showToast(leafRow.leafName + " curve: " + allCurves[nextIdx]);
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }

                            MouseArea {
                                id: leafRowHov
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }
                        }
                    }
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // 5. STICKY PERSISTENCE & ACTIONS FOOTER
    // ────────────────────────────────────────────────────────────
    Rectangle {
        id: footerBar
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            leftMargin: 18
            rightMargin: 18
            bottomMargin: 14
        }
        height: 54
        radius: root.rad(12)
        color: NexaUI.NexaColors.surfaceContainer
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 12

            Text {
                Layout.fillWidth: true
                text: "Changes apply live in Hyprland. Click Commit & Save to persist across reboots."
                font.family: NexaUI.NexaTypography.familyBody
                font.pixelSize: 11
                color: NexaUI.NexaColors.mutedText
                elide: Text.ElideRight
            }

            // Reset to Default Profile
            Rectangle {
                implicitWidth: revertTxt.implicitWidth + 24
                height: 36
                radius: root.rad(18)
                color: revHov.containsMouse ? NexaUI.NexaColors.surfaceContainerHighest : NexaUI.NexaColors.surfaceContainerHigh
                border.width: NexaUI.NexaTokens.borderThin
                border.color: NexaUI.NexaColors.border

                Text {
                    id: revertTxt
                    anchors.centerIn: parent
                    text: "Revert to Default"
                    font.family: NexaUI.NexaTypography.familyBody
                    font.pixelSize: 12
                    font.bold: true
                    color: NexaUI.NexaColors.text
                }

                MouseArea {
                    id: revHov
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.applyProfile("fluid");
                        root.showToast("Reverted to Fluid default profile");
                    }
                }
            }

            // Commit & Persist
            Rectangle {
                implicitWidth: commitTxt.implicitWidth + 28
                height: 36
                radius: root.rad(18)
                color: comHov.containsMouse ? NexaUI.NexaColors.text : NexaUI.NexaColors.primary
                border.width: 0

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        text: "󰄬"
                        font.family: NexaUI.NexaTypography.familyIcon
                        font.pixelSize: 14
                        color: NexaUI.NexaColors.surface
                    }

                    Text {
                        id: commitTxt
                        text: "Commit & Save"
                        font.family: NexaUI.NexaTypography.familyBody
                        font.pixelSize: 12
                        font.bold: true
                        color: NexaUI.NexaColors.surface
                    }
                }

                MouseArea {
                    id: comHov
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        persistProcess.running = false;
                        persistProcess.running = true;
                    }
                }
            }
        }
    }

    // ────────────────────────────────────────────────────────────
    // FLOATING TOAST POPUP
    // ────────────────────────────────────────────────────────────
    Rectangle {
        id: toast
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 76
        anchors.horizontalCenter: parent.horizontalCenter
        width: toastTextItem.implicitWidth + 36
        height: 38
        radius: root.rad(19)
        color: NexaUI.NexaColors.surfaceContainerHighest
        border.width: NexaUI.NexaTokens.borderThin
        border.color: NexaUI.NexaColors.border
        opacity: root.toastVisible ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        Row {
            anchors.centerIn: parent
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰄬"
                font.family: NexaUI.NexaTypography.familyIcon
                font.pixelSize: 14
                color: NexaUI.NexaColors.primary
            }

            Text {
                id: toastTextItem
                anchors.verticalCenter: parent.verticalCenter
                text: root.toastText
                font.family: NexaUI.NexaTypography.familyBody
                font.pixelSize: 12
                font.weight: Font.Medium
                color: NexaUI.NexaColors.text
            }
        }
    }
}
