pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: graph
    property var overview: ({})
    property var sample: ({})
    property int cursor: 0
    property int span: 600
    property int end: overview.end || 0
    property int start: end - span
    property int preview: 0
    property real peak: Math.max(1, ...(overview.series || []).map(p => p.io))
    property var lanes: [["CPU", "cpu", "#64e3c0"], ["GPU", "gpu", "#79b4ff"], ["GPU VRAM", "vram", "#f28fad"], ["Memory", "ram", "#bf9aff"], ["Disk I/O", "io", "#ffb978"]]
    signal seek(int t)
    function xFor(t) {
        return (t - start) * plot.width / span;
    }
    function clock(t) {
        return t > 0 ? Qt.formatDateTime(new Date(t * 1000), span >= 86400 ? "ddd HH:mm" : "HH:mm:ss") : "—";
    }
    color: "#151e2a"
    radius: 11
    border.color: "#283444"
    Column {
        x: 18
        y: 12
        Repeater {
            model: graph.lanes
            delegate: Item {
                required property var modelData
                height: plot.height / graph.lanes.length
                width: 121
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: plot.height / graph.lanes.length < 44 ? 0 : 3
                    Text {
                        text: modelData[0]
                        color: "#a2afc0"
                        font.pixelSize: 12
                    }
                    Text {
                        property var val: modelData[1] === "io" ? graph.sample.t ? graph.sample.rd + graph.sample.wr : null : graph.sample[modelData[1]]
                        text: val == null ? "—" : val.toFixed(1) + (modelData[1] === "io" ? " MiB/s" : "%")
                        font.pixelSize: plot.height / graph.lanes.length < 44 ? 14 : 16
                        font.weight: Font.DemiBold
                        color: modelData[2]
                    }
                }
            }
        }
    }
    Canvas {
        id: plot
        anchors.fill: parent
        anchors.margins: 12
        anchors.leftMargin: 145
        anchors.rightMargin: 24
        anchors.bottomMargin: 32
        Connections {
            target: graph
            function onOverviewChanged() {
                plot.requestPaint();
            }
        }
        onPaint: {
            let ctx = getContext("2d");
            ctx.reset();
            let h = height / graph.lanes.length;
            ctx.lineWidth = 1;
            ctx.strokeStyle = "#2a3645";
            ctx.beginPath();
            for (let i = 0; i <= 6; i++) {
                let x = Math.floor(width * i / 6) + 0.5;
                ctx.moveTo(x, 0);
                ctx.lineTo(x, height);
            }
            for (let j = 1; j <= graph.lanes.length; j++) {
                ctx.moveTo(0, j * h - 0.5);
                ctx.lineTo(width, j * h - 0.5);
            }
            ctx.stroke();
            for (let l = 0; l < graph.lanes.length; l++) {
                let lane = graph.lanes[l], key = lane[1], bottom = (l + 1) * h - 5;
                let scale = key === "io" ? graph.peak : 100;
                let previous = 0, first = 0, last = 0;
                function finish() {
                    if (!previous)
                        return;
                    ctx.strokeStyle = lane[2];
                    ctx.lineWidth = 1.7;
                    ctx.stroke();
                    ctx.lineTo(last, bottom);
                    ctx.lineTo(first, bottom);
                    ctx.closePath();
                    let gradient = ctx.createLinearGradient(0, bottom - h, 0, bottom);
                    gradient.addColorStop(0, "#66" + lane[2].slice(1));
                    gradient.addColorStop(1, "#10" + lane[2].slice(1));
                    ctx.fillStyle = gradient;
                    ctx.fill();
                    previous = 0;
                }
                for (let p of (graph.overview.series || [])) {
                    if (p[key] == null) {
                        finish();
                        continue;
                    }
                    if (p.t - previous > Math.max(8, graph.span / 350))
                        finish();
                    let x = graph.xFor(p.t), y = bottom - (h - 11) * Math.min(p[key] / scale, 1);
                    if (!previous) {
                        ctx.beginPath();
                        ctx.moveTo(x - 1, y);
                        first = x - 1;
                    }
                    ctx.lineTo(x, y);
                    last = x;
                    previous = p.t;
                }
                finish();
            }
            for (let e of (graph.overview.events || [])) {
                if (e.kind !== "incident" || e.t < graph.start || e.t > graph.end)
                    continue;
                let x = graph.xFor(e.t);
                ctx.fillStyle = "#fb937a";
                ctx.beginPath();
                ctx.moveTo(x - 5, 0);
                ctx.lineTo(x + 5, 0);
                ctx.lineTo(x, 8);
                ctx.fill();
            }
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.CrossCursor
            function point(mx) {
                return Math.round(graph.start + Math.min(1, Math.max(0, mx / width)) * graph.span);
            }
            onPressed: mouse => graph.seek(point(mouse.x))
            onPositionChanged: mouse => {
                graph.preview = point(mouse.x);
                if (pressed)
                    graph.seek(graph.preview);
            }
            onExited: graph.preview = 0
        }
        Rectangle {
            visible: graph.cursor >= graph.start && graph.cursor <= graph.end && graph.cursor > 0
            x: graph.xFor(graph.cursor)
            width: 1
            height: parent.height
            color: "#bcd7dc"
        }
        Rectangle {
            visible: graph.preview > 0
            x: graph.xFor(graph.preview)
            width: 1
            height: parent.height
            color: "#90aabb"
            Rectangle {
                x: Math.max(-parent.x, Math.min(-43, plot.width - parent.x - 86))
                y: -6
                width: 86
                height: 25
                radius: 5
                color: "#344459"
                Text {
                    anchors.centerIn: parent
                    text: graph.clock(graph.preview)
                    color: "white"
                    font.pixelSize: 12
                }
            }
        }
        Repeater {
            model: 7
            delegate: Text {
                required property int index
                x: (plot.width - width) * index / 6
                y: plot.height + 7
                text: graph.end ? graph.clock(graph.start + graph.span * index / 6) : ""
                font.pixelSize: 11
                color: "#93a4ba"
            }
        }
    }
}
