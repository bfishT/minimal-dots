import QtQuick

// Clock capsule content: time as the only first-class text in the bar, with a
// small secondary label next to it. Clicking the secondary label cycles
// weekday -> date -> (nothing), so the wide date never has to live in the bar.
Item {
    id: root

    property string timeFormat: "HH:mm"
    // 0 = weekday, 1 = month/day, 2 = hidden
    property int secondaryMode: 0

    readonly property string secondaryText: {
        if (root.secondaryMode === 1)
            return (root.now.getMonth() + 1) + "月" + root.now.getDate() + "日";
        if (root.secondaryMode === 2)
            return "";
        return root.weekdayNames[root.now.getDay()];
    }

    property date now: new Date()

    // Qt's default locale is C, so Qt.formatDate(now, "ddd") renders "Fri"
    // instead of 周五. Qt.formatDate's 3-argument overload expects a QLocale in
    // a position JS cannot satisfy here, so the weekday is looked up directly.
    readonly property var weekdayNames: ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    implicitWidth: row.implicitWidth
    implicitHeight: Theme.barHeight

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatTime(root.now, root.timeFormat)
            color: Theme.foreground
            font: Theme.font(Theme.fontSizeLarge, { weight: Font.Medium })
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text.length > 0
            text: root.secondaryText
            color: Theme.subtext
            font: Theme.barFontSmall
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton)
                root.secondaryMode = 2;
            else
                root.secondaryMode = (root.secondaryMode + 1) % 3;
        }
    }
}
