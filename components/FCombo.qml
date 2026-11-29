import QtQuick
import QtQuick.Controls.Basic
import org.kde.kirigami as K

ComboBox {
    id: c
    implicitWidth: 220
    implicitHeight: 32
    font.pixelSize: 14
    leftPadding: 12
    contentItem: Txt {
        text: c.displayText
        verticalAlignment: Text.AlignVCenter
        rightPadding: 28
    }
    indicator: K.Icon {
        source: "go-down-symbolic"; width: 12; height: 12; isMask: true; color: theme.textSecondary
        x: c.width - width - 12; anchors.verticalCenter: parent.verticalCenter
    }
    background: Rectangle {
        radius: theme.controlRadius
        color: c.down ? theme.cardPressed : c.hovered ? theme.controlHover : theme.control
        border.color: theme.controlBorder
        Rectangle { anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter; width: parent.width - 2; height: 1; color: theme.controlBorderBottom }
        FocusRing { visible: c.visualFocus }
    }
    delegate: ItemDelegate {
        id: d
        width: ListView.view.width
        height: 34
        highlighted: c.highlightedIndex === index
        contentItem: Txt {
            text: c.textRole ? (Array.isArray(c.model) ? modelData[c.textRole] : model[c.textRole]) : modelData
            leftPadding: 6
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            anchors.fill: parent; anchors.margins: 2
            radius: 4
            color: d.highlighted || d.hovered ? theme.navHover : "transparent"
            Rectangle {
                visible: c.currentIndex === index
                width: 3; height: 16; radius: 2; color: theme.accent
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    popup: Popup {
        y: c.height + 2
        width: Math.max(c.width, 220)
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 360)
        padding: 4
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: c.popup.visible ? c.delegateModel : null
            currentIndex: c.highlightedIndex
            ScrollIndicator.vertical: ScrollIndicator {}
        }
        background: Rectangle { color: theme.popup; radius: 8; border.color: theme.controlBorder }
    }
}
