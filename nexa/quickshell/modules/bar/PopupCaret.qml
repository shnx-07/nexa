import QtQuick
import "../../NewNexaUI" as NexaUI

Item {
    id: root
    required property Item cardItem
    property string edge: "top"
    property real anchorX: -1
    property real anchorY: -1
    property color bgColor: NexaUI.NexaColors.surface
    property color borderColor: NexaUI.NexaColors.activeBorder
    property int borderWidth: NexaUI.NexaTokens.borderThin

    anchors.fill: parent
    z: 2
    visible: cardItem && cardItem.opacity > 0.01

    readonly property bool isVert: edge === "left" || edge === "right"

    Rectangle {
        id: caretSquare
        width: 12
        height: 12
        rotation: 45
        color: root.bgColor
        border.color: root.borderColor
        border.width: root.borderWidth
        z: 2
        opacity: root.cardItem.opacity

        x: {
            if (root.edge === "left") return root.cardItem.x - 4;
            if (root.edge === "right") return root.cardItem.x + root.cardItem.width - 8;
            const tx = root.anchorX >= 0 ? root.anchorX : (root.cardItem.x + root.cardItem.width / 2);
            return Math.round(Math.max(root.cardItem.x + 16, Math.min(root.cardItem.x + root.cardItem.width - 28, tx - 6)));
        }

        y: {
            if (root.edge === "top") return root.cardItem.y - 4;
            if (root.edge === "bottom") return root.cardItem.y + root.cardItem.height - 8;
            const ty = root.anchorY >= 0 ? root.anchorY : (root.cardItem.y + root.cardItem.height / 2);
            return Math.round(Math.max(root.cardItem.y + 16, Math.min(root.cardItem.y + root.cardItem.height - 28, ty - 6)));
        }
    }

    Rectangle {
        color: root.bgColor
        z: 3
        opacity: root.cardItem.opacity

        x: {
            if (root.edge === "left") return root.cardItem.x;
            if (root.edge === "right") return root.cardItem.x + root.cardItem.width - 6;
            return caretSquare.x - 2;
        }
        y: {
            if (root.edge === "top") return root.cardItem.y;
            if (root.edge === "bottom") return root.cardItem.y + root.cardItem.height - 6;
            return caretSquare.y - 2;
        }
        width: root.isVert ? 6 : 16
        height: root.isVert ? 16 : 6
    }
}
