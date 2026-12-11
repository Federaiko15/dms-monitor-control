import QtQuick
import qs.Common
import qs.DCommon.Widgets

// Miniature of the logical layout. Drag a display and drop it next to another
// one: the controller snaps it to the nearest free edge.
StyledRect {
    id: map

    required property var controller

    readonly property real pad: Theme.spacingM
    readonly property var names: controller.monitorNames.filter(n => controller.monitorMap[n]?.enabled)
    readonly property var bounds: {
        let minX = Infinity;
        let minY = Infinity;
        let maxX = -Infinity;
        let maxY = -Infinity;
        for (const name of names) {
            const m = controller.monitorMap[name];
            minX = Math.min(minX, m.x);
            minY = Math.min(minY, m.y);
            maxX = Math.max(maxX, m.x + m.lw);
            maxY = Math.max(maxY, m.y + m.lh);
        }
        if (names.length === 0)
            return {
                "x": 0,
                "y": 0,
                "w": 1,
                "h": 1
            };
        return {
            "x": minX,
            "y": minY,
            "w": Math.max(1, maxX - minX),
            "h": Math.max(1, maxY - minY)
        };
    }
    readonly property real factor: Math.min((width - pad * 2) / bounds.w, (height - pad * 2) / bounds.h)
    readonly property real offsetX: (width - bounds.w * factor) / 2
    readonly property real offsetY: (height - bounds.h * factor) / 2

    width: parent?.width ?? 0
    height: 132
    radius: Theme.cornerRadius
    color: Theme.foregroundColor(Theme.cardSurface)

    Repeater {
        model: map.names

        Rectangle {
            id: tile

            required property string modelData
            readonly property var monitor: map.controller.monitorMap[modelData] ?? null
            property bool dragging: false
            property real dragX: 0
            property real dragY: 0

            x: dragging ? dragX : map.offsetX + ((monitor?.x ?? 0) - map.bounds.x) * map.factor
            y: dragging ? dragY : map.offsetY + ((monitor?.y ?? 0) - map.bounds.y) * map.factor
            z: dragging ? 2 : 1
            width: Math.max(24, (monitor?.lw ?? 0) * map.factor - 2)
            height: Math.max(18, (monitor?.lh ?? 0) * map.factor - 2)
            radius: Theme.cornerRadiusS
            color: dragging ? Theme.withAlpha(Theme.primary, 0.32) : (dragArea.containsMouse ? Theme.withAlpha(Theme.primary, 0.22) : Theme.chipSurface)
            border.width: Theme.outlineWidth
            border.color: (dragging || dragArea.containsMouse) ? Theme.primary : Theme.outlineVariant
            opacity: dragging ? 0.9 : 1

            Behavior on x {
                enabled: !tile.dragging && !SettingsData.reduceMotion
                NumberAnimation {
                    duration: Theme.mediumDuration
                    easing.type: Theme.standardEasing
                }
            }

            Behavior on y {
                enabled: !tile.dragging && !SettingsData.reduceMotion
                NumberAnimation {
                    duration: Theme.mediumDuration
                    easing.type: Theme.standardEasing
                }
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - Theme.spacingXS * 2
                spacing: 0

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: tile.monitor?.title ?? tile.modelData
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: tile.height > 44
                    text: tile.modelData
                    color: Theme.surfaceVariantText
                    font.pixelSize: Theme.fontSizeSmall
                    elide: Text.ElideRight
                }
            }

            MouseArea {
                id: dragArea

                property real startX: 0
                property real startY: 0
                property real originX: 0
                property real originY: 0

                anchors.fill: parent
                hoverEnabled: true
                enabled: map.names.length > 1
                cursorShape: tile.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                onPressed: mouse => {
                    const point = mapToItem(map, mouse.x, mouse.y);
                    startX = point.x;
                    startY = point.y;
                    originX = tile.x;
                    originY = tile.y;
                }

                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const point = mapToItem(map, mouse.x, mouse.y);
                    const dx = point.x - startX;
                    const dy = point.y - startY;
                    if (!tile.dragging && Math.abs(dx) + Math.abs(dy) < 4)
                        return;
                    tile.dragX = originX + dx;
                    tile.dragY = originY + dy;
                    tile.dragging = true;
                }

                onReleased: {
                    if (!tile.dragging)
                        return;
                    const logicalX = (tile.dragX - map.offsetX) / map.factor + map.bounds.x;
                    const logicalY = (tile.dragY - map.offsetY) / map.factor + map.bounds.y;
                    tile.dragging = false;
                    map.controller.moveOutput(tile.modelData, logicalX, logicalY);
                }

                onCanceled: tile.dragging = false
            }
        }
    }
}
