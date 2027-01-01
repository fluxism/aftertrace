pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: win
    title: "Aftertrace"
    visible: true
    width: overlay ? 880 : 1190
    height: overlay ? 540 : 810
    minimumWidth: overlay ? 790 : 970
    minimumHeight: overlay ? 480 : 675
    flags: overlay ? Qt.Window | Qt.WindowStaysOnTopHint | Qt.FramelessWindowHint : Qt.Window
    color: overlay ? "#ec101720" : "#0e151f"
    palette.windowText: "#edf3fa"
    palette.text: "#edf3fa"
    palette.highlight: "#266359"
    palette.base: "#151e2a"
    font.pixelSize: 14
    property bool overlay: false
    property bool exiting: false
    function exitApp() {
        exiting = true;
        Qt.quit();
    }
    onClosing: event => {
        if (!exiting && !overlay && backend.closeToTray() && backend.trayAvailable()) {
            event.accepted = false;
            replaying = false;
            hide();
        }
    }
    property string section: "timeline"
    property int selected: 0
    property int span: 600
    property var info: ({
            events: [],
            series: []
        })
    property var point: ({})
    property string order: "cpu"
    property bool descending: true
    property bool exited: false
    property var changes: []
    property string diagnosis: ""
    property string journal: ""
    property bool thinking: false
    property string message: ""
    property bool busy: false
    property bool replaying: false
    property string gguf: ""
    property string executable: ""
    property var nav: [["timeline", "Timeline", "office-chart-line"], ["incidents", "Incidents", "dialog-warning"], ["updates", "Updates", "system-software-update"], ["diagnose", "Diagnose", "tools-report-bug"], ["settings", "Settings", "settings-configure"]]
    property color ink: "#eef4fc"
    property color muted: "#9aaaae"
    property color mint: "#71e8c9"
    function stamp(t) {
        return t ? Qt.formatDateTime(new Date(t * 1000), "dd MMM  ·  HH:mm:ss") : "No recording";
    }
    function seek(t) {
        replaying = false;
        selected = Math.max(0, Math.min(t, info.last || 0));
        if (section !== "timeline")
            section = "timeline";
        refresh();
    }
    function refresh() {
        info = backend.overview(selected, span);
        if (section === "timeline")
            inspect();
    }
    function inspect() {
        point = backend.inspect(selected || info.last || 0, exited, filter.text, order, descending);
    }
    function navigate(page) {
        replaying = false;
        section = page;
        if (page === "updates")
            changes = backend.revisions();
        if (page === "incidents" && journal === "")
            backend.action("journal", "", 0);
        refresh();
    }
    function notify(t) {
        message = t;
        notice.restart();
    }
    Component.onCompleted: {
        gguf = backend.setting("model");
        executable = backend.setting("cli");
        navigate(section);
    }
    Connections {
        target: backend
        function onError(value) {
            win.notify(value);
        }
        function onFinished(name, result) {
            if (name === "ask") {
                win.diagnosis = result;
                win.thinking = false;
            } else if (name === "journal")
                win.journal = result;
            else {
                win.busy = false;
                win.notify(result);
                win.refresh();
            }
        }
    }
    Timer {
        id: notice
        interval: 5500
        onTriggered: win.message = ""
    }
    Timer {
        interval: 4000
        running: win.visible
        repeat: true
        onTriggered: win.refresh()
    }
    Timer {
        interval: 500
        repeat: true
        running: win.replaying
        onTriggered: {
            if (win.selected + 4 >= win.info.last)
                win.seek(0);
            else {
                win.selected += 4;
                if (win.selected > win.info.end)
                    win.refresh();
                else
                    win.inspect();
            }
        }
    }
    Timer {
        id: scrub
        interval: 60
        onTriggered: win.inspect()
    }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (win.overlay)
                win.close();
            else
                win.seek(0);
        }
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: win.seek(0)
    }
    Shortcut {
        sequence: "Alt+Left"
        onActivated: win.seek((win.selected || win.info.last) - 4)
    }
    Shortcut {
        sequence: "Alt+Right"
        onActivated: win.seek((win.selected || win.info.last) + 4)
    }

    component ExitButton: ActionButton {
        text: "Exit"
        symbol: "application-exit"
        onClicked: win.exitApp()
    }
    component LabelText: Text {
        color: win.ink
        font.pixelSize: 14
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Note: LabelText {
        color: "#9daec2"
        font.pixelSize: 13
    }
    component Panel: Rectangle {
        radius: 11
        color: "#151e2a"
        border.color: "#283444"
    }
    component Field: TextField {
        color: win.ink
        placeholderTextColor: "#90a0b5"
        leftPadding: 12
        implicitHeight: 35
        background: Rectangle {
            color: "#111a26"
            radius: 7
            border.color: parent.activeFocus ? win.mint : "#314156"
        }
    }
    component Spacer: Item {
        Layout.fillWidth: true
    }
    component Heading: LabelText {
        font.pixelSize: 18
        font.weight: Font.DemiBold
    }
    component Cell: LabelText {
        font.pixelSize: 13
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: 94
    }
    RowLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            visible: !win.overlay
            Layout.fillHeight: true
            Layout.preferredWidth: 193
            color: "#111b27"
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 15
                spacing: 6
                RowLayout {
                    Layout.topMargin: 9
                    Layout.leftMargin: 6
                    Layout.bottomMargin: 34
                    spacing: 8
                    Image {
                        source: "aftertrace.svg"
                        sourceSize: Qt.size(36, 36)
                    }
                    Heading {
                        text: "Aftertrace"
                        font.pixelSize: 20
                    }
                }
                Repeater {
                    model: win.nav
                    delegate: ActionButton {
                        required property var modelData
                        objectName: modelData[0] + "Button"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        chosen: win.section === modelData[0]
                        text: modelData[1]
                        symbol: modelData[2]
                        alignLeft: true
                        onClicked: win.navigate(modelData[0])
                    }
                }
                Item {
                    Layout.fillHeight: true
                }
                ExitButton {
                    objectName: "exitButton"
                    Layout.fillWidth: true
                    alignLeft: true
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: "#2b3848"
                }
                RowLayout {
                    Layout.leftMargin: 9
                    Layout.topMargin: 10
                    spacing: 8
                    Rectangle {
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: win.info.active ? win.mint : "#ebae75"
                    }
                    LabelText {
                        text: win.info.active ? "Recording" : "Recorder offline"
                        font.weight: Font.Medium
                    }
                }
                Note {
                    Layout.leftMargin: 9
                    text: win.info.last ? win.stamp(win.info.last) : "Waiting for data"
                    font.pixelSize: 12
                    Layout.bottomMargin: 8
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: win.overlay ? 16 : 24
            spacing: win.overlay ? 9 : 15
            RowLayout {
                Layout.fillWidth: true
                Image {
                    visible: win.overlay
                    source: "aftertrace.svg"
                    sourceSize: Qt.size(30, 30)
                }
                LabelText {
                    text: win.overlay ? "Aftertrace" : win.nav.find(n => n[0] === win.section)[1]
                    font.pixelSize: win.overlay ? 18 : 25
                    font.weight: Font.DemiBold
                    MouseArea {
                        anchors.fill: parent
                        onPressed: win.startSystemMove()
                    }
                }
                Spacer {
                    MouseArea {
                        anchors.fill: parent
                        onPressed: win.startSystemMove()
                    }
                }
                Note {
                    visible: win.section === "timeline" || win.section === "diagnose"
                    text: win.stamp(win.selected || win.info.last)
                    font.family: "monospace"
                }
                ActionButton {
                    visible: win.section === "timeline" || win.section === "diagnose"
                    text: win.selected ? (win.info.active ? "Go live" : "Latest") : win.info.active ? "●  Live" : "Latest"
                    chosen: !win.selected && win.info.active
                    onClicked: win.seek(0)
                }
                ActionButton {
                    visible: win.overlay
                    text: "Expand"
                    onClicked: {
                        win.overlay = false;
                        win.width = 1190;
                        win.height = 810;
                        win.show();
                    }
                }
                ActionButton {
                    visible: win.overlay
                    text: "✕"
                    onClicked: win.close()
                }
            }
            Panel {
                visible: win.message !== "" || !win.info.last
                Layout.fillWidth: true
                implicitHeight: 52
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 9
                    Note {
                        Layout.fillWidth: true
                        text: win.message || "Start the recorder to see your first sample in four seconds."
                        wrapMode: Text.Wrap
                    }
                    ActionButton {
                        visible: !win.info.last
                        enabled: !win.busy
                        text: "Start recorder"
                        primary: true
                        onClicked: {
                            win.busy = true;
                            backend.action("start", "", 0);
                        }
                    }
                }
            }
            ColumnLayout {
                visible: win.section === "timeline"
                Layout.fillHeight: true
                Layout.fillWidth: true
                spacing: win.overlay ? 8 : 13
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: [[120, "2 min"], [600, "10 min"], [3600, "1 hr"], [21600, "6 hr"], [86400, "24 hr"]]
                        delegate: ActionButton {
                            required property var modelData
                            text: modelData[1]
                            chosen: win.span === modelData[0]
                            onClicked: {
                                win.span = modelData[0];
                                win.refresh();
                            }
                        }
                    }
                    Spacer {}
                    Note {
                        visible: win.width > 1160
                        text: "Drag to rewind"
                    }
                    ActionButton {
                        text: win.replaying ? "Pause" : "Replay"
                        enabled: !!win.info.last
                        chosen: win.replaying
                        onClicked: {
                            if (!win.selected)
                                win.selected = Math.max(win.info.end - win.span, win.info.series.length ? win.info.series[0].t : 0);
                            win.replaying = !win.replaying;
                        }
                    }
                    ActionButton {
                        text: "‹"
                        Accessible.name: "Earlier"
                        onClicked: win.seek((win.selected || win.info.last) - win.span / 2)
                    }
                    ActionButton {
                        text: "›"
                        Accessible.name: "Later"
                        enabled: !!win.selected
                        onClicked: win.seek(win.selected + win.span / 2)
                    }
                    ActionButton {
                        text: "Diagnose"
                        symbol: "tools-report-bug"
                        primary: true
                        onClicked: {
                            if (win.overlay) {
                                win.overlay = false;
                                win.show();
                            }
                            win.navigate("diagnose");
                        }
                    }
                }
                Trace {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.overlay ? 232 : Math.min(360, win.height * 0.37)
                    overview: win.info
                    sample: win.point
                    span: win.span
                    cursor: win.selected || win.info.last || 0
                    onSeek: t => {
                        win.replaying = false;
                        win.selected = t;
                        if (!scrub.running)
                            scrub.start();
                    }
                }
                RowLayout {
                    visible: !win.overlay
                    Layout.fillWidth: true
                    Note {
                        text: "Memory stalls   " + (win.point.mempsi != null ? win.point.mempsi.toFixed(1) + "%" : "—")
                    }
                    Note {
                        Layout.leftMargin: 14
                        text: (win.point.frame != null ? "KWin peak   " + win.point.frame + " ms     " : "") + "I/O stalls   " + (win.point.iopsi != null ? win.point.iopsi.toFixed(1) + "%" : "—")
                    }
                    Spacer {}
                    Note {
                        text: win.point.t ? "Read   " + win.point.rd.toFixed(1) + " MiB/s     Write   " + win.point.wr.toFixed(1) + " MiB/s" : "No sample at this time"
                    }
                }
                RowLayout {
                    Repeater {
                        model: ["Processes", "Exited · 10 min"]
                        delegate: ActionButton {
                            required property string modelData
                            required property int index
                            text: modelData
                            chosen: win.exited === (index === 1)
                            onClicked: {
                                win.exited = index === 1;
                                win.order = win.exited ? "t" : "cpu";
                                win.descending = true;
                                win.inspect();
                            }
                        }
                    }
                    Note {
                        text: win.point.items ? (win.point.items.length + " / " + win.point.total) : ""
                    }
                    Note {
                        visible: !win.exited && !!win.point.t && !win.overlay && win.width > 1040
                        Layout.leftMargin: 12
                        text: (win.point.started || 0) + " started  ·  " + (win.point.ended || 0) + " exited"
                    }
                    Spacer {}
                    Field {
                        id: filter
                        objectName: "filter"
                        placeholderText: "Filter by name or PID"
                        Layout.preferredWidth: 210
                        onTextEdited: scrub.restart()
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5
                            Layout.rightMargin: 12
                            Repeater {
                                model: win.exited ? [["name", "Process"], ["pid", "PID"], ["rss", "Last RSS"], ["t", "Exit seen"]] : [["name", "Process"], ["pid", "PID"], ["cpu", "CPU"], ["rss", "RSS"], ["io", "I/O MiB/s"]]
                                delegate: Note {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: index === 0
                                    Layout.preferredWidth: 94
                                    horizontalAlignment: index === 0 ? Text.AlignLeft : Text.AlignRight
                                    Layout.preferredHeight: 26
                                    color: win.order === modelData[0] ? win.mint : "#a1b3cb"
                                    text: modelData[1] + (win.order === modelData[0] ? (win.descending ? "  ↓" : "  ↑") : "")
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            win.descending = win.order === modelData[0] ? !win.descending : index !== 0;
                                            win.order = modelData[0];
                                            win.inspect();
                                        }
                                    }
                                }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: "#2d3b4f"
                        }
                        ListView {
                            id: procs
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.point.items || []
                            ScrollBar.vertical: ScrollBar {}
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                width: ListView.view.width - 12
                                height: 32
                                color: index % 2 === 0 ? "transparent" : "#192432"
                                radius: 4
                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 5
                                    LabelText {
                                        Layout.fillWidth: true
                                        font.pixelSize: 13
                                        text: modelData.name + (modelData.state === "new" ? "    +" : "")
                                    }
                                    Cell {
                                        text: modelData.pid
                                        color: "#a6b7ca"
                                    }
                                    Cell {
                                        visible: !win.exited
                                        text: modelData.cpu.toFixed(1) + "%"
                                        color: win.mint
                                    }
                                    Cell {
                                        text: modelData.rss ? (modelData.rss / 1024).toFixed(1) + " MiB" : "—"
                                    }
                                    Cell {
                                        text: win.exited ? Qt.formatDateTime(new Date((modelData.t || 0) * 1000), "HH:mm:ss") : modelData.read == null ? "—" : (modelData.read + modelData.write).toFixed(2)
                                    }
                                }
                            }
                            Note {
                                anchors.centerIn: parent
                                visible: procs.count === 0
                                text: !win.point.t ? "No sample at this time" : win.point.total ? "No matches" : win.exited ? "No exits recorded in the preceding ten minutes" : "Process snapshot unavailable or expired"
                            }
                        }
                    }
                }
            }
            Loader {
                Layout.fillHeight: true
                Layout.fillWidth: true
                visible: win.section !== "timeline"
                sourceComponent: win.section === "incidents" ? incidentPage : win.section === "diagnose" ? diagnosisPage : win.section === "updates" ? updatePage : win.section === "settings" ? settingsPage : null
            }
        }
    }
    Component {
        id: incidentPage
        ColumnLayout {
            spacing: 12
            Note {
                text: "Select an event to inspect its surroundings. Orange marks a detected incident."
            }
            ListView {
                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                spacing: 6
                model: win.info.events || []
                ScrollBar.vertical: ScrollBar {}
                delegate: Panel {
                    required property var modelData
                    width: ListView.view.width - 12
                    height: 62
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12
                        Note {
                            text: win.stamp(modelData.t)
                            font.family: "monospace"
                        }
                        Note {
                            text: modelData.kind.toUpperCase()
                            color: modelData.kind === "incident" ? "#ffac77" : win.mint
                            Layout.preferredWidth: 77
                            font.weight: Font.DemiBold
                        }
                        LabelText {
                            text: modelData.title
                            Layout.fillWidth: true
                        }
                        ActionButton {
                            text: "Review"
                            onClicked: {
                                win.span = 600;
                                win.seek(modelData.t);
                            }
                        }
                    }
                }
            }
            Heading {
                text: "Previous boot"
            }
            Note {
                text: "Sleep, GPU, memory and watchdog messages visible in the kernel journal."
            }
            Panel {
                Layout.fillWidth: true
                Layout.preferredHeight: 160
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 12
                    clip: true
                    TextArea {
                        text: win.journal || "Reading journal…"
                        readOnly: true
                        wrapMode: Text.Wrap
                        color: "#b8c8dc"
                        font.family: "monospace"
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
    Component {
        id: updatePage
        ColumnLayout {
            spacing: 12
            Note {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "Compare the six hours before and after each package transaction or kernel change. Increases may reflect different workloads. Select a row for versions."
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: win.changes
                ScrollBar.vertical: ScrollBar {}
                delegate: Panel {
                    id: revisionRow
                    required property var modelData
                    property bool expanded: false
                    width: ListView.view.width - 12
                    height: revisionBody.implicitHeight + 32
                    ColumnLayout {
                        id: revisionBody
                        x: 16
                        y: 16
                        width: parent.width - 32
                        spacing: 9
                        RowLayout {
                            Note {
                                text: modelData.t ? Qt.formatDateTime(new Date(modelData.t * 1000), "dd MMM yyyy  HH:mm") : "—"
                            }
                            Note {
                                text: modelData.kind
                                color: win.mint
                                Layout.leftMargin: 10
                            }
                            LabelText {
                                text: modelData.title
                                Layout.fillWidth: true
                                Layout.leftMargin: 10
                                font.weight: Font.Medium
                            }
                            Note {
                                visible: modelData.flagged
                                text: "Possible regression"
                                color: "#ffac77"
                            }
                            ActionButton {
                                text: revisionRow.expanded ? "Hide" : "Details"
                                onClicked: revisionRow.expanded = !revisionRow.expanded
                            }
                        }
                        Note {
                            Layout.fillWidth: true
                            text: modelData.comparison
                            wrapMode: Text.Wrap
                        }
                        ScrollView {
                            visible: revisionRow.expanded
                            Layout.fillWidth: true
                            Layout.preferredHeight: 150
                            clip: true
                            TextArea {
                                text: revisionRow.modelData.details
                                readOnly: true
                                wrapMode: Text.Wrap
                                color: win.ink
                                font.family: "monospace"
                                font.pixelSize: 12
                            }
                        }
                    }
                }
                Note {
                    anchors.centerIn: parent
                    visible: win.changes.length === 0
                    text: "No recorded updates found."
                }
            }
        }
    }
    Component {
        id: diagnosisPage
        ColumnLayout {
            spacing: 16
            Note {
                text: "Ask about the selected sample or include a relative time, such as “20 minutes ago”."
            }
            RowLayout {
                Field {
                    id: question
                    Layout.fillWidth: true
                    maximumLength: 400
                    placeholderText: "What was slowing down my desktop?"
                    onAccepted: if (ask.enabled)
                        ask.clicked()
                }
                ActionButton {
                    id: ask
                    objectName: "ask"
                    primary: true
                    text: win.thinking ? "Analyzing…" : "Analyze"
                    enabled: !!win.info.last && !win.thinking
                    onClicked: {
                        win.thinking = true;
                        backend.action("ask", question.text.trim() || question.placeholderText, win.selected || win.info.last);
                    }
                }
            }
            Panel {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 16
                    clip: true
                    TextArea {
                        text: win.thinking ? "Inspecting the recording…" : win.diagnosis || "Choose Analyze for measured evidence. You can add a local llama.cpp model in Settings."
                        wrapMode: Text.Wrap
                        color: win.ink
                        readOnly: true
                        selectByMouse: true
                        font.pixelSize: 15
                    }
                }
            }
            RowLayout {
                Note {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "AI explanations are hypotheses. A spike alone cannot establish the cause of a slowdown."
                }
                ActionButton {
                    enabled: !!win.diagnosis
                    text: "Copy report"
                    onClicked: {
                        backend.copy(win.diagnosis);
                        win.notify("Copied to clipboard");
                    }
                }
            }
        }
    }
    FileDialog {
        id: picker
        property string key: "model"
        title: key === "model" ? "Select a local GGUF model" : "Select the llama-cli executable"
        nameFilters: key === "model" ? ["GGUF models (*.gguf)"] : ["llama-cli (llama-cli)", "All files (*)"]
        onAccepted: {
            let path = backend.save(key, selectedFile.toString());
            if (key === "model")
                win.gguf = path;
            else
                win.executable = path;
        }
    }
    Component {
        id: settingsPage
        ColumnLayout {
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                Heading {
                    text: "Local recording"
                }
                Spacer {}
                CheckBox {
                    objectName: "closeToTrayCheck"
                    text: "Close to system tray"
                    checked: backend ? backend.closeToTray() : false
                    onToggled: backend.setCloseToTray(checked)
                    ToolTip.visible: hovered
                    ToolTip.text: "Keep Aftertrace in the tray when you close the window. Choose Exit to quit."
                }
            }
            Panel {
                Layout.fillWidth: true
                implicitHeight: settingsBody.implicitHeight + 38
                ColumnLayout {
                    id: settingsBody
                    anchors.fill: parent
                    anchors.margins: 19
                    spacing: 13
                    RowLayout {
                        LabelText {
                            text: win.info.active ? "Sampling every four seconds" : "No recent samples"
                            Layout.fillWidth: true
                        }
                        ActionButton {
                            enabled: !win.busy
                            text: win.info.active ? "Stop recorder" : "Start recorder"
                            onClicked: {
                                win.busy = true;
                                backend.action(win.info.active ? "stop" : "start", "", 0);
                            }
                        }
                    }
                    Note {
                        Layout.fillWidth: true
                        text: backend ? backend.setting("directory") : ""
                        wrapMode: Text.WrapAnywhere
                    }
                    Note {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: "Keeps process names and counters for one hour, metrics for one day and minute summaries for 30 days. The last 24 incident windows are retained for up to seven days. No command lines, window titles or screenshots are recorded."
                    }
                }
            }
            Heading {
                text: "Offline diagnosis"
            }
            Note {
                text: "Select a trusted instruction model and llama.cpp executable. Measurements work without them."
            }
            Repeater {
                model: ["model", "cli"]
                delegate: Panel {
                    required property string modelData
                    Layout.fillWidth: true
                    implicitHeight: 76
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        ColumnLayout {
                            Layout.fillWidth: true
                            LabelText {
                                text: modelData === "model" ? "GGUF model" : "llama-cli"
                            }
                            Note {
                                Layout.fillWidth: true
                                elide: Text.ElideMiddle
                                text: modelData === "model" ? win.gguf || "Use AFTERTRACE_MODEL if set" : win.executable || "Use AFTERTRACE_LLAMA or search PATH"
                            }
                        }
                        ActionButton {
                            text: "Choose…"
                            onClicked: {
                                picker.key = modelData;
                                picker.open();
                            }
                        }
                        ActionButton {
                            text: "Clear"
                            onClicked: {
                                backend.save(modelData, "");
                                if (modelData === "model")
                                    win.gguf = "";
                                else
                                    win.executable = "";
                            }
                        }
                    }
                }
            }
            Note {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "Alt + ← / →   Step through samples      Ctrl + L   Return to live      Esc   Leave replay or close overlay"
            }
            Item {
                Layout.fillHeight: true
            }
        }
    }
}
