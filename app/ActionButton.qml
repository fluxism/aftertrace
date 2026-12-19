import QtQuick
import QtQuick.Controls
import org.kde.kirigami as K

Button {
    id: button
    property bool chosen: false
    property bool primary: false
    property bool alignLeft: false
    property string symbol: ""
    property color ink: primary ? "#0b2223" : chosen ? "#73ead1" : "#c3cedc"
    implicitHeight: 34
    implicitWidth: body.implicitWidth + 24
    opacity: enabled ? 1 : 0.5
    padding: 0
    contentItem: Item {
        implicitWidth: body.implicitWidth
        Row {
            id: body
            spacing: 10
            anchors.verticalCenter: parent.verticalCenter
            x: button.alignLeft ? 13 : Math.round((parent.width - width) / 2)
            K.Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: button.symbol !== ""
                width: 17
                height: 17
                source: button.symbol
                color: button.ink
                isMask: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: button.text
                color: button.ink
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }
    }
    background: Rectangle {
        radius: 7
        color: button.primary ? (button.hovered ? "#96f5db" : "#65e4c4") : button.chosen ? "#193b3c" : button.hovered ? "#293647" : button.alignLeft ? "transparent" : "#202a38"
        border.color: button.visualFocus ? "#73ead1" : "transparent"
        opacity: button.down ? 0.72 : 1
    }
}
