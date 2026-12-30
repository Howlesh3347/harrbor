import QtQuick
import QtQuick.Controls.Basic

ApplicationWindow {
    id: window
    // Starts minimised, and gives its parts their places only once it is up, as
    // Gigapixel 1.5.2 does (seen 30 Dec 2026).
    visibility: Window.Minimized
    property bool arranged: false
    // The same goes for the number of pictures in the cloud when it shows up.
    property bool counted: false
    onInCloudChanged: if (visibility === Window.Minimized && inCloud === 1) counted = false
    onFrameSwapped: if (visibility !== Window.Minimized) { arranged = true; counted = true }
    width: 1100; height: 640
    title: "Topaz Gigapixel"
    property int current: -1
    // While it works out the time a render takes, there is nothing to press.
    property bool calculating: false
    property int inCloud: 0
    function rescale(by) {
        if (current < 0 || !(by >= 1 && by <= 6)) return
        list.setProperty(current, "scale", by)
        calculating = true
        settle.restart()
    }
    Timer { id: settle; interval: 700; onTriggered: window.calculating = false }
    ListModel { id: list }

    Label { x: 40; y: 370; text: "Cloud queue" }
    Label { x: 140; y: window.counted ? 370 : 0; visible: window.inCloud > 0; text: window.inCloud }

    Connections {
        target: backend
        function onCloud(more) { window.inCloud += more }
        function onOpened(path, name) {
            list.append({ path: path, name: name, scale: 4 })
            window.current = list.count - 1
            window.title = name
            window.rescale(4)
            // The first one leaves it minimised, the next ones bring it up.
            if (list.count > 1) { window.show(); window.raise(); window.requestActivate() }
        }
    }

    component Label: Text { Accessible.role: Accessible.StaticText; Accessible.name: text; font.pixelSize: 14 }

    Row {
        x: 800; y: 40; spacing: 4
        Repeater {
            model: [2, 4, 6]
            Button { text: modelData + "x"; width: 45; height: 28; onClicked: window.rescale(modelData) }
        }
    }
    Label { x: 800; y: 90; text: "Scale factor" }
    TextField {
        id: factor
        x: 890; y: 82; width: 180; height: 32
        horizontalAlignment: TextInput.AlignRight
        validator: DoubleValidator { bottom: 1; top: 6; decimals: 2; notation: DoubleValidator.StandardNotation; locale: "C" }
        // Only a confirmed value counts, as in Gigapixel.
        onAccepted: { backend.note("fake-gigapixel-log", "enter " + text); window.rescale(parseFloat(text)) }
        onActiveFocusChanged: backend.note("fake-gigapixel-log", "focus " + activeFocus)
        onPressed: backend.note("fake-gigapixel-log", "pressed")
        onTextEdited: backend.note("fake-gigapixel-log", "text " + text)
        Binding on text { value: window.current < 0 ? "" : String(list.get(window.current).scale); when: !factor.activeFocus }
    }
    Label { x: 800; y: 130; text: "Dimensions" }
    TextField { x: 800; y: 150; width: 120; height: 32; onAccepted: backend.note("fake-gigapixel-wrong", "width " + text) }

    Button {
        x: 800; y: window.arranged ? 520 : 565; width: 270; height: 40
        visible: plugIn === ""
        enabled: window.current >= 0 && !window.calculating
        contentItem: Label { text: window.calculating ? "Calculating..." : "Cloud render" }
        onClicked: { window.requestActivate(); backend.render(list.get(window.current).path, list.get(window.current).scale) }
    }
    Button { x: 800; y: 565; width: 270; height: 40; text: plugIn === "" ? "Export 1 image" : "Export to " + plugIn; onClicked: backend.note("fake-gigapixel-wrong", "export") }

    Column {
        x: 5; y: 400
        Repeater {
            model: list
            Item {
                width: 780; height: 32
                // Without a box of its own: in Gigapixel the last line has one without a size.
                Label { x: 40; y: 8; width: 250; text: model.name }
                Label { x: window.arranged ? 350 : 40; y: 8; text: model.scale.toFixed(2) + "x" }
                Label { x: window.arranged ? 480 : 40; y: 8; text: "Wonder v4" }
                Button {
                    x: 730; y: 4; width: 30; height: 24
                    onClicked: {
                        backend.note("fake-gigapixel-removed", model.name)
                        window.current = Math.min(window.current, list.count - 2)
                        list.remove(index)
                    }
                }
            }
        }
    }
}
