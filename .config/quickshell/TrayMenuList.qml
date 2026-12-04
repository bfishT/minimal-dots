import Quickshell
import QtQuick
import QtQuick.Layouts

// One level of a DBusMenu, rendered with the bar's theme. Recurses into
// itself (via the Loader below) to expand submenus inline.
Column {
    id: root

    property var handle: null

    signal triggered()

    spacing: 0

    QsMenuOpener {
        id: opener
        menu: root.handle
    }

    // Natural width of the widest label at this level. The rows themselves fill
    // whatever width the menu is given (`width: parent.width`), so the widest
    // text has to be measured separately — otherwise the menu can only be a
    // fixed width and short menus end up with a dead band on the right.
    readonly property real naturalWidth: measure.implicitWidth
    // Whether any entry in this level carries an icon; the icon slot collapses
    // when it does not, so its width must only be reserved when needed.
    readonly property bool hasIcon: {
        // `children` is an UntypedObjectModel: indexing it (and `.length`) only
        // works for the model itself, so JS has to go through `.values`.
        // Without this the loop never ran and the icon slot was never reserved.
        const kids = opener.children.values;
        for (let i = 0; i < kids.length; ++i)
            if (kids[i].icon && kids[i].icon.length > 0)
                return true;
        return false;
    }

    Column {
        id: measure
        visible: false

        Repeater {
            model: opener.children

            Text {
                required property QsMenuEntry modelData

                text: modelData.text
                font: Theme.barFont
            }
        }
    }

    Repeater {
        model: opener.children

        Column {
            id: entry
            required property QsMenuEntry modelData

            readonly property bool isSep: modelData.isSeparator
            readonly property bool hasChildren: modelData.hasChildren
            property bool expanded: false

            width: root.width

            // ---- separator ----
            Item {
                width: parent.width
                implicitHeight: 9
                visible: entry.isSep

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.surface1
                }
            }

            // ---- normal entry ----
            Item {
                id: rowItem
                width: parent.width
                implicitHeight: 30
                visible: !entry.isSep

                // Hover highlight: the accent hue as an 18% tint (see
                // Theme.activeBg). Opaque accent/hue colours made the row look
                // like a piece of the wallpaper.
                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: hover.containsMouse ? Theme.activeBg : "transparent"
                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.animFast
                        }
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 8

                    // Check / radio indicator
                    Text {
                        Layout.preferredWidth: visible ? 14 : 0
                        Layout.alignment: Qt.AlignVCenter
                        visible: text.length > 0
                        text: {
                            if (entry.modelData.buttonType === QsMenuButtonType.RadioButton)
                                return entry.modelData.checkState === Qt.Checked ? "\u25cf" : "";
                            if (entry.modelData.buttonType === QsMenuButtonType.CheckBox)
                                return entry.modelData.checkState === Qt.Checked ? "\u2713" : "";
                            return "";
                        }
                        color: Theme.foreground
                        font: Theme.barFontSmall
                    }

                    Image {
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        Layout.alignment: Qt.AlignVCenter
                        visible: entry.modelData.icon !== "" && status === Image.Ready
                        source: entry.modelData.icon
                        sourceSize.width: 16
                        sourceSize.height: 16
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: entry.modelData.text
                        color: !entry.modelData.enabled ? Theme.subtext : Theme.foreground
                        font: Theme.barFont
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        visible: entry.hasChildren
                        text: entry.expanded ? "\u25be" : "\u25b8"
                        color: Theme.subtext
                        font: Theme.barFontSmall
                    }
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onClicked: {
                        if (!entry.modelData.enabled)
                            return;
                        if (entry.hasChildren) {
                            entry.expanded = !entry.expanded;
                        } else {
                            entry.modelData.triggered();
                            root.triggered();
                        }
                    }
                }
            }

            // ---- inline submenu ----
            Loader {
                width: parent.width
                active: entry.expanded
                visible: active
                // Loading by URL avoids QML's compile-time self-recursion check.
                source: active ? "TrayMenuList.qml" : ""
                onLoaded: {
                    item.handle = entry.modelData;
                    item.triggered.connect(root.triggered);
                }
            }
        }
    }
}
