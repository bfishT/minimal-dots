import QtQuick

// Month grid of the overview page.
//
// Always six rows: a five-row month would change the panel height on every
// arrow press, and the card would visibly jump while the user is only browsing
// months. The weekday header starts on Monday to match the rest of the shell.
Item {
    id: root

    property date today: new Date()
    property int shownYear: root.today.getFullYear()
    property int shownMonth: root.today.getMonth()
    // Clicked day, or today when nothing has been clicked yet.
    property int selectedDay: root.today.getDate()

    readonly property int cellHeight: 28
    readonly property int rowGap: 2
    // 0 = Monday, so the header and the leading blanks agree.
    readonly property int leadingBlanks: (new Date(root.shownYear, root.shownMonth, 1).getDay() + 6) % 7
    readonly property int daysInMonth: new Date(root.shownYear, root.shownMonth + 1, 0).getDate()
    readonly property var cells: {
        const list = [];
        for (let i = 0; i < 42; ++i) {
            const day = i - root.leadingBlanks + 1;
            list.push(day >= 1 && day <= root.daysInMonth ? day : 0);
        }
        return list;
    }

    readonly property bool showingTodayMonth: root.shownYear === root.today.getFullYear()
        && root.shownMonth === root.today.getMonth()

    implicitHeight: header.height + 6 + weekdayRow.height + 4 + grid.height
    height: implicitHeight

    function shiftMonth(delta): void {
        const next = new Date(root.shownYear, root.shownMonth + delta, 1);
        root.shownYear = next.getFullYear();
        root.shownMonth = next.getMonth();
    }

    Item {
        id: header

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 26

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.shownYear + "年 " + (root.shownMonth + 1) + "月"
            color: Theme.foreground
            font: Theme.font(13, { weight: Font.Medium })
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Item {
                width: 24
                height: 24

                Text {
                    anchors.centerIn: parent
                    text: Theme.iconChevronLeft
                    color: prevHandler.hovered ? Theme.foreground : Theme.subtext
                    font: Theme.font(11)
                }

                HoverHandler {
                    id: prevHandler
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(-1)
                }
            }

            Item {
                width: 24
                height: 24

                Text {
                    anchors.centerIn: parent
                    text: Theme.iconChevronRight
                    color: nextHandler.hovered ? Theme.foreground : Theme.subtext
                    font: Theme.font(11)
                }

                HoverHandler {
                    id: nextHandler
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(1)
                }
            }
        }
    }

    Row {
        id: weekdayRow

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.topMargin: 6

        readonly property real cellWidth: width / 7

        Repeater {
            model: ["一", "二", "三", "四", "五", "六", "日"]

            Text {
                required property string modelData

                width: weekdayRow.cellWidth
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                color: Theme.subtext
                font: Theme.barFontSmall
            }
        }
    }

    Grid {
        id: grid

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: weekdayRow.bottom
        anchors.topMargin: 4
        columns: 7
        rowSpacing: root.rowGap

        readonly property real cellWidth: width / 7

        Repeater {
            model: root.cells

            Item {
                id: cell

                required property int index
                required property int modelData

                readonly property bool isToday: cell.modelData > 0 && root.showingTodayMonth
                    && cell.modelData === root.today.getDate()
                readonly property bool isSelected: cell.modelData > 0
                    && cell.modelData === root.selectedDay

                width: grid.cellWidth
                height: root.cellHeight

                Rectangle {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    radius: 12
                    color: cell.isSelected || cell.isToday ? Theme.activeBg : "transparent"
                    visible: cell.modelData > 0
                }

                Text {
                    anchors.centerIn: parent
                    text: cell.modelData > 0 ? cell.modelData : ""
                    color: cell.modelData === 0 ? "transparent"
                        : cell.isToday ? Theme.accent
                        : cell.isSelected ? Theme.foreground : Theme.foreground
                    font: Theme.font(12, { weight: cell.isToday ? Font.Bold : Font.Normal })
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: cell.modelData > 0
                    acceptedButtons: Qt.LeftButton
                    cursorShape: cell.modelData > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.selectedDay = cell.modelData
                }
            }
        }
    }
}
