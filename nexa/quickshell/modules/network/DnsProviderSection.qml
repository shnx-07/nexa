import QtQuick
import Quickshell
import Quickshell.Io
import "../../NewNexaUI" as NexaUI

Column {
    id: section

    property color fillIdle: NexaUI.NexaColors.surfaceContainerHigh
    property color fillHover: NexaUI.NexaColors.surfaceContainerHighest
    property color fillActive: NexaUI.NexaColors.primaryContainer
    property color seal: NexaUI.NexaColors.primary
    property color ink: NexaUI.NexaColors.text
    property color sumi: NexaUI.NexaColors.mutedText
    property color sep: NexaUI.NexaColors.borderSubtle
    property string mono: NexaUI.NexaTypography.familyMono
    property real buttonRadius: 6

    spacing: 4

    property string currentProvider: "dhcp"
    property string pendingProvider: ""
    property bool busy: false
    property bool customOpen: false
    property string customText: ""
    property string errorText: ""

    readonly property string shownProvider: pendingProvider !== "" ? pendingProvider : currentProvider

    readonly property string nexadBin: Quickshell.env("HOME") + "/.config/nexa/rust/target/release/nexad"

    function refresh() {
        dnsGetProc.running = false
        dnsGetProc.running = true
    }

    function customServers() {
        var text = customText.trim()
        return text === "" ? [] : text.split(/[\s,]+/).filter(function(v) { return v !== "" })
    }

    function submitProvider(provider, servers) {
        if (busy) return
        errorText = ""
        pendingProvider = provider
        currentProvider = provider
        busy = true

        let cmd = [nexadBin, "network", "dns", "set", provider]
        if (servers && servers.length > 0) {
            cmd.push(servers.join(","))
        }
        dnsSetProc.command = cmd
        dnsSetProc.running = false
        dnsSetProc.running = true
    }

    function chooseProvider(provider) {
        if (provider === "custom") {
            customOpen = !customOpen
            if (customOpen) Qt.callLater(customInput.forceActiveFocus)
            return
        }
        customOpen = false
        submitProvider(provider, [])
    }

    Process {
        id: dnsGetProc
        command: [section.nexadBin, "network", "dns", "get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (!raw) return
                try {
                    const p = JSON.parse(raw)
                    if (p.provider && p.provider !== "None") {
                        section.currentProvider = p.provider.toLowerCase()
                    }
                    if (p.current && section.currentProvider === "custom" && section.customText === "") {
                        section.customText = p.current.trim()
                    }
                } catch(e) {}
            }
        }
    }

    Process {
        id: dnsSetProc
        stderr: StdioCollector {
            onStreamFinished: {
                const err = this.text.trim()
                if (err) section.errorText = err
            }
        }
        onExited: function(code) {
            section.busy = false
            section.pendingProvider = ""
            section.refresh()
        }
    }

    Item {
        width: parent.width
        height: 20

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "DNS PROVIDER"
            color: section.ink
            font.family: section.mono
            font.pixelSize: 10
            font.letterSpacing: 1
            font.weight: Font.Medium
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: section.busy ? "applying…" : ""
            color: section.seal
            font.family: section.mono
            font.pixelSize: 9
        }
    }

    Row {
        id: providerRow
        width: parent.width
        height: 28
        spacing: 4

        Repeater {
            model: [
                { label: "DHCP", value: "dhcp" },
                { label: "Cloudflare", value: "cloudflare" },
                { label: "Google", value: "google" },
                { label: "Custom", value: "custom" }
            ]

            delegate: Rectangle {
                id: providerBtn
                required property var modelData

                width: Math.floor((providerRow.width - providerRow.spacing * 3) / 4)
                height: providerRow.height
                radius: section.buttonRadius
                enabled: !section.busy

                readonly property bool active: section.shownProvider === modelData.value
                color: active ? Qt.rgba(section.seal.r, section.seal.g, section.seal.b, 0.16)
                              : btnMouse.containsMouse ? section.fillHover
                              : section.fillIdle
                border.color: active || btnMouse.containsMouse ? section.seal : section.sep
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: providerBtn.modelData.label
                    color: providerBtn.active ? section.seal : section.ink
                    font.family: section.mono
                    font.pixelSize: 10
                    font.weight: providerBtn.active ? Font.Bold : Font.Normal
                }

                MouseArea {
                    id: btnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: section.chooseProvider(providerBtn.modelData.value)
                }
            }
        }
    }

    Item {
        width: parent.width
        height: section.customOpen ? 30 : 0
        visible: height > 0
        clip: true

        Behavior on height {
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: applyButton.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            height: 28
            radius: section.buttonRadius
            color: section.fillIdle
            border.color: customInput.activeFocus ? section.seal : section.sep
            border.width: 1

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: customInput.text === "" && !customInput.activeFocus
                text: "1.1.1.1, 8.8.8.8"
                color: section.sumi
                font.family: section.mono
                font.pixelSize: 9
            }

            TextInput {
                id: customInput
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                text: section.customText
                color: section.ink
                font.family: section.mono
                font.pixelSize: 10
                clip: true
                onTextEdited: section.customText = text
                onAccepted: section.submitProvider("custom", section.customServers())
            }
        }

        Rectangle {
            id: applyButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 28
            radius: section.buttonRadius
            color: applyMouse.containsMouse ? section.fillHover : section.seal
            enabled: !section.busy && section.customServers().length > 0

            Text {
                anchors.centerIn: parent
                text: "apply"
                color: NexaUI.NexaColors.onPrimary
                font.family: section.mono
                font.pixelSize: 9
                font.weight: Font.Bold
            }

            MouseArea {
                id: applyMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: section.submitProvider("custom", section.customServers())
            }
        }
    }

    Text {
        width: parent.width
        visible: section.errorText !== ""
        text: section.errorText
        color: NexaUI.NexaColors.error
        wrapMode: Text.Wrap
        font.family: section.mono
        font.pixelSize: 9
    }
}
