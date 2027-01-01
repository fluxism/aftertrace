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
            Item {
                anchors.verticalCenter: parent.verticalCenter
                visible: button.symbol !== ""
                width: 17
                height: 17
                K.Icon {
                    anchors.fill: parent
                    visible: GraphicsInfo.api !== GraphicsInfo.Software
                    source: button.symbol
                    color: button.ink
                    isMask: true
                }
                Canvas {
                    anchors.fill: parent
                    visible: GraphicsInfo.api === GraphicsInfo.Software
                    property color stroke: button.ink
                    onStrokeChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d");
                        c.reset();
                        c.strokeStyle = stroke;
                        c.lineWidth = 1.5;
                        c.lineJoin = "round";
                        c.lineCap = "round";
                        c.beginPath();
                        function line(points) {
                            c.moveTo(points[0], points[1]);
                            for (let i = 2; i < points.length; i += 2)
                                c.lineTo(points[i], points[i + 1]);
                        }
                        switch (button.symbol) {
                        case "application-exit":
                            line([8, 2, 2, 2, 2, 15, 8, 15]);
                            line([7, 8.5, 16, 8.5]);
                            line([12, 4.5, 16, 8.5, 12, 12.5]);
                            break;
                        case "office-chart-line":
                            line([1, 10, 4, 10, 7, 3, 10, 14, 13, 7, 16, 7]);
                            break;
                        case "dialog-warning":
                            line([1, 15, 8, 2, 16, 15, 1, 15]);
                            line([8, 7, 8, 10]);
                            line([8, 12, 8, 12.3]);
                            break;
                        case "system-software-update":
                            c.arc(8, 8, 6, 0.4, 5.6);
                            line([13, 1, 13, 5, 9, 5]);
                            break;
                        case "settings-configure":
                            for (let i = 0; i < 3; i++) {
                                let x = i === 1 ? 11 : 6, y = 3 + 5 * i;
                                line([1, y, x - 2, y]);
                                line([x + 2, y, 16, y]);
                                c.moveTo(x + 2, y);
                                c.arc(x, y, 2, 0, Math.PI * 2);
                            }
                            break;
                        default:
                            c.arc(7, 7, 5, 0, Math.PI * 2);
                            line([11, 11, 15, 15]);
                            break;
                        }
                        c.stroke();
                    }
                }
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
