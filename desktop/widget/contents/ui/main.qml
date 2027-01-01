import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC
import org.kde.plasma.workspace.dbus as DBus
import org.kde.kirigami as K

PlasmoidItem {
    id: root
    property var dataPoint: ({
            active: false
        })
    function call(member, args) {
        DBus.SessionBus.asyncCall({
            service: "io.github.fluxism.Aftertrace",
            path: "/runner",
            iface: "io.github.fluxism.Aftertrace",
            member: member,
            arguments: args
        }, reply => {
            if (member === "Status")
                root.dataPoint = JSON.parse(reply.value);
        }, error => root.dataPoint = ({
                    active: false
                }));
    }
    function percent(key) {
        let n = dataPoint[key];
        return n == null ? "—" : n.toFixed(0) + "%";
    }
    toolTipMainText: "Aftertrace"
    toolTipSubText: dataPoint.active ? "CPU " + percent("cpu") + "  ·  RAM " + percent("ram") : "Recorder offline"
    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.call("Status", [])
    }
    compactRepresentation: MouseArea {
        Layout.minimumWidth: K.Units.iconSizes.small
        Layout.minimumHeight: K.Units.iconSizes.small
        K.Icon {
            anchors.fill: parent
            source: "io.github.fluxism.aftertrace"
            opacity: root.dataPoint.active ? 1 : 0.5
        }
        onClicked: root.expanded = !root.expanded
    }
    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: K.Units.gridUnit * 15
        Layout.minimumHeight: K.Units.gridUnit * 14
        spacing: K.Units.smallSpacing
        K.Heading {
            level: 3
            text: root.dataPoint.active ? "Aftertrace  ·  Live" : "Aftertrace  ·  Offline"
        }
        Repeater {
            model: [["CPU", "cpu"], ["GPU", "gpu"], ["VRAM", "vram"], ["Memory", "ram"], ["I/O stalls", "iopsi"]]
            delegate: RowLayout {
                required property var modelData
                PC.Label {
                    text: modelData[0]
                    Layout.preferredWidth: K.Units.gridUnit * 4
                }
                PC.ProgressBar {
                    Layout.fillWidth: true
                    from: 0
                    to: 100
                    value: root.dataPoint.active ? root.dataPoint[modelData[1]] || 0 : 0
                }
                PC.Label {
                    text: root.dataPoint.active ? root.percent(modelData[1]) : "—"
                    Layout.preferredWidth: K.Units.gridUnit * 3
                }
            }
        }
        PC.Button {
            text: "Open timeline"
            Layout.fillWidth: true
            onClicked: root.call("Open", ["timeline"])
        }
        PC.Button {
            text: "Review incidents"
            Layout.fillWidth: true
            onClicked: root.call("Open", ["incidents"])
        }
    }
}
