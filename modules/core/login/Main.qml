// Forge login screen for SDDM (Qt 6, theme API 2).
//
// Layout borrowed from a lock screen: date and a large clock at the top, the
// user's avatar, name and a pill-shaped password field at the bottom, session
// and power controls in the corners. The background is the desktop wallpaper
// of the last session: sharp while idle, cross-fading to a pre-blurred copy as
// soon as there is any input. Colours come from theme.conf, overridden by
// theme.conf.user, which the desktop rewrites on every wallpaper change.

import QtQuick
import QtQuick.Window
import QtQuick.Effects

Rectangle {
    id: root

    width: Screen.width
    height: Screen.height
    color: "#101014"

    // Every size is designed for a 1440 px tall screen and scales from there.
    readonly property real u: Math.max(0.6, height / 1440) * (Number(config.Scale) || 1)

    readonly property color accent: config.Accent || "#b4befe"
    readonly property color surface: config.Surface || "#1e1e2e"
    readonly property color textColor: config.Text || "#ffffff"
    readonly property color errorColor: config.Error || "#f38ba8"
    readonly property string fontFamily: config.Font || "Inter"
    readonly property string iconFont: config.IconFont || "Symbols Nerd Font"

    // Set by any key press or pointer movement: wakes the blurred background.
    property bool active: false
    property bool failed: false
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0

    // ----- data from SDDM's models -------------------------------------------

    // Hidden views give easy access to the roles of the current user and session.
    ListView {
        id: users
        visible: false
        model: userModel
        currentIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
        delegate: Item {
            readonly property string userName: model.name
            readonly property string realName: model.realName
            readonly property string icon: model.icon
        }
    }

    ListView {
        id: sessions
        visible: false
        model: sessionModel
        currentIndex: root.sessionIndex
        delegate: Item {
            readonly property string sessionName: model.name
        }
    }

    readonly property string userName: users.currentItem ? users.currentItem.userName : userModel.lastUser
    readonly property string displayName: {
        const real = users.currentItem ? users.currentItem.realName : "";
        if (real !== "")
            return real;
        return userName.charAt(0).toUpperCase() + userName.slice(1);
    }
    // SDDM falls back to its stock face; draw initials instead of that one.
    readonly property string avatar: {
        const icon = users.currentItem ? users.currentItem.icon : "";
        return icon.indexOf("/share/sddm/faces/") >= 0 ? "" : icon;
    }

    function login() {
        if (password.text === "" && config.AllowEmptyPassword !== "true")
            return;
        failed = false;
        busy.running = true;
        sddm.login(userName, password.text, sessionIndex);
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            busy.running = false;
            root.failed = true;
            password.text = "";
            password.forceActiveFocus();
            shake.restart();
        }
        function onLoginSucceeded() {
            fadeOut.start();
        }
    }

    // ----- background --------------------------------------------------------

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.darker(root.surface, 1.2) }
            GradientStop { position: 1.0; color: Qt.darker(root.accent, 4.0) }
        }
    }

    Image {
        id: sharp
        anchors.fill: parent
        source: config.Wallpaper ? "file://" + config.Wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        smooth: true
    }

    Image {
        id: blurred
        anchors.fill: parent
        source: config.WallpaperBlur ? "file://" + config.WallpaperBlur : ""
        fillMode: Image.PreserveAspectCrop
        cache: false
        smooth: true
        opacity: root.active || sharp.status !== Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
    }

    // A soft vignette keeps white text readable on bright wallpapers.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.32) }
            GradientStop { position: 0.35; color: Qt.rgba(0, 0, 0, 0.08) }
            GradientStop { position: 0.65; color: Qt.rgba(0, 0, 0, 0.10) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onPositionChanged: root.active = true
        onClicked: { root.active = true; password.forceActiveFocus(); }
    }

    // ----- clock -------------------------------------------------------------

    Column {
        id: clock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 120 * root.u
        spacing: 2 * root.u

        property date now: new Date()
        Timer {
            interval: 1000
            running: true
            repeat: true
            onTriggered: clock.now = new Date()
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(clock.now, config.DateFormat || "dddd d MMMM")
            color: root.textColor
            opacity: 0.88
            font.family: root.fontFamily
            font.pixelSize: 30 * root.u
            font.weight: Font.DemiBold
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.35; shadowBlur: 0.6 }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(clock.now, config.TimeFormat || "HH:mm")
            color: root.textColor
            opacity: 0.94
            font.family: root.fontFamily
            font.pixelSize: 168 * root.u
            font.weight: Font.Bold
            font.letterSpacing: -4 * root.u
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.30; shadowBlur: 0.8 }
        }
    }

    // ----- user and password -------------------------------------------------

    Column {
        id: form
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 150 * root.u
        spacing: 14 * root.u

        transform: Translate { id: shakeOffset; x: 0 }
        SequentialAnimation {
            id: shake
            loops: 1
            NumberAnimation { target: shakeOffset; property: "x"; to: -14 * root.u; duration: 50 }
            NumberAnimation { target: shakeOffset; property: "x"; to: 14 * root.u; duration: 70 }
            NumberAnimation { target: shakeOffset; property: "x"; to: -10 * root.u; duration: 70 }
            NumberAnimation { target: shakeOffset; property: "x"; to: 6 * root.u; duration: 70 }
            NumberAnimation { target: shakeOffset; property: "x"; to: 0; duration: 60 }
        }

        // Avatar: the account picture if there is one, initials otherwise.
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 112 * root.u
            height: width

            Rectangle {
                id: avatarDisc
                anchors.fill: parent
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.lighter(root.accent, 1.15) }
                    GradientStop { position: 1.0; color: Qt.darker(root.accent, 1.6) }
                }
                border.width: 2 * root.u
                border.color: Qt.rgba(1, 1, 1, 0.28)
                layer.enabled: true
                layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.4; shadowBlur: 0.7; shadowVerticalOffset: 4 * root.u }

                Text {
                    anchors.centerIn: parent
                    visible: picture.status !== Image.Ready
                    text: root.displayName.charAt(0).toUpperCase()
                    color: "white"
                    font.family: root.fontFamily
                    font.pixelSize: parent.height * 0.44
                    font.weight: Font.DemiBold
                }
            }

            Image {
                id: picture
                anchors.fill: parent
                source: root.avatar
                visible: false
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(width * 2, height * 2)
            }
            Rectangle {
                id: pictureMask
                anchors.fill: parent
                radius: width / 2
                visible: false
                layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent
                source: picture
                visible: picture.status === Image.Ready
                maskEnabled: true
                maskSource: pictureMask
            }

            MouseArea {
                anchors.fill: parent
                enabled: userModel.count > 1
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: users.currentIndex = (users.currentIndex + 1) % userModel.count
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.displayName
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: 24 * root.u
            font.weight: Font.DemiBold
            layer.enabled: true
            layer.effect: MultiEffect { shadowEnabled: true; shadowOpacity: 0.35; shadowBlur: 0.5 }
        }

        // Pill-shaped password field with a submit arrow that appears on input.
        Rectangle {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 300 * root.u
            height: 44 * root.u
            radius: height / 2
            color: Qt.rgba(1, 1, 1, password.activeFocus ? 0.22 : 0.16)
            border.width: Math.max(1, 1.5 * root.u)
            border.color: root.failed ? root.errorColor
                        : password.activeFocus ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.9)
                        : Qt.rgba(1, 1, 1, 0.22)
            Behavior on color { ColorAnimation { duration: 180 } }
            Behavior on border.color { ColorAnimation { duration: 180 } }

            TextInput {
                id: password
                anchors.left: parent.left
                anchors.right: submit.left
                anchors.leftMargin: 20 * root.u
                anchors.rightMargin: 8 * root.u
                anchors.verticalCenter: parent.verticalCenter
                echoMode: TextInput.Password
                passwordCharacter: "\u2022"
                color: root.textColor
                selectionColor: root.accent
                font.family: root.fontFamily
                font.pixelSize: 17 * root.u
                font.letterSpacing: 2 * root.u
                clip: true
                focus: true
                Component.onCompleted: forceActiveFocus()
                onTextChanged: { root.active = true; if (text !== "") root.failed = false; }
                Keys.onPressed: (event) => { root.active = true; }
                Keys.onReturnPressed: root.login()
                Keys.onEnterPressed: root.login()
                Keys.onEscapePressed: text = ""

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: password.text === ""
                    text: root.failed ? "Incorrect password" : "Enter Password"
                    color: root.failed ? root.errorColor : Qt.rgba(1, 1, 1, 0.62)
                    font.family: root.fontFamily
                    font.pixelSize: 16 * root.u
                }
            }

            // Caps Lock warning, or the submit arrow once something is typed.
            Rectangle {
                id: submit
                anchors.right: parent.right
                anchors.rightMargin: 6 * root.u
                anchors.verticalCenter: parent.verticalCenter
                width: 32 * root.u
                height: width
                radius: width / 2
                color: submitArea.containsMouse ? Qt.lighter(root.accent, 1.1) : root.accent
                opacity: password.text !== "" && !busy.running ? 1 : 0
                scale: opacity > 0 ? 1 : 0.6
                Behavior on opacity { NumberAnimation { duration: 160 } }
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }

                Text {
                    anchors.centerIn: parent
                    text: "\uf061" // arrow-right
                    color: Qt.darker(root.surface, 1.4)
                    font.family: root.iconFont
                    font.pixelSize: 14 * root.u
                }
                MouseArea {
                    id: submitArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.login()
                }
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 16 * root.u
                anchors.verticalCenter: parent.verticalCenter
                visible: keyboard.capsLock && password.text === ""
                text: "\uf062" // arrow-up: Caps Lock
                color: Qt.rgba(1, 1, 1, 0.7)
                font.family: root.iconFont
                font.pixelSize: 15 * root.u
            }

            // Thin spinner while PAM is busy.
            Item {
                anchors.right: parent.right
                anchors.rightMargin: 12 * root.u
                anchors.verticalCenter: parent.verticalCenter
                width: 20 * root.u
                height: width
                visible: busy.running
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 2 * root.u
                    border.color: Qt.rgba(1, 1, 1, 0.25)
                }
                Rectangle {
                    width: 6 * root.u
                    height: width
                    radius: width / 2
                    color: root.accent
                    x: parent.width / 2 - width / 2 + Math.cos(spin.angle) * (parent.width / 2 - width / 2)
                    y: parent.height / 2 - height / 2 + Math.sin(spin.angle) * (parent.height / 2 - height / 2)
                }
                QtObject {
                    id: spin
                    property real angle: 0
                    NumberAnimation on angle { from: 0; to: Math.PI * 2; duration: 900; loops: Animation.Infinite; running: busy.running }
                }
            }
            QtObject {
                id: busy
                property bool running: false
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: keyboard.capsLock ? "Caps Lock is on" : "Press Enter to log in"
            color: Qt.rgba(1, 1, 1, 0.55)
            font.family: root.fontFamily
            font.pixelSize: 13 * root.u
        }
    }

    // ----- corners: session, keyboard layout, power ---------------------------

    component CornerButton: Rectangle {
        id: btn
        property string icon
        property string label
        signal activated()
        width: row.implicitWidth + 28 * root.u
        height: 38 * root.u
        radius: height / 2
        color: Qt.rgba(1, 1, 1, area.containsMouse ? 0.20 : 0.10)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, area.containsMouse ? 0.30 : 0.14)
        Behavior on color { ColorAnimation { duration: 150 } }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 9 * root.u
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: btn.icon !== ""
                text: btn.icon
                color: root.textColor
                font.family: root.iconFont
                font.pixelSize: 15 * root.u
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: btn.label
                color: root.textColor
                opacity: 0.9
                font.family: root.fontFamily
                font.pixelSize: 14 * root.u
                font.weight: Font.Medium
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.activated()
        }
    }

    Row {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 36 * root.u
        spacing: 10 * root.u

        CornerButton {
            icon: "\uf2d0" // window
            label: sessions.currentItem ? sessions.currentItem.sessionName : ""
            onActivated: root.sessionIndex = (root.sessionIndex + 1) % Math.max(1, sessionModel.count)
        }
        CornerButton {
            visible: keyboard.layouts.length > 0
            icon: "\uf11c" // keyboard
            label: keyboard.layouts.length > 0
                   ? keyboard.layouts[keyboard.currentLayout].shortName.toUpperCase() : ""
            onActivated: keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 36 * root.u
        spacing: 10 * root.u

        CornerButton {
            visible: sddm.canReboot
            icon: "\uf01e" // rotate-right
            label: "Restart"
            onActivated: sddm.reboot()
        }
        CornerButton {
            visible: sddm.canPowerOff
            icon: "\uf011" // power-off
            label: "Shut Down"
            onActivated: sddm.powerOff()
        }
    }

    // Fade to black once the session starts.
    Rectangle {
        id: curtain
        anchors.fill: parent
        color: "black"
        opacity: 0
        NumberAnimation on opacity { id: fadeOut; running: false; to: 1; duration: 350 }
    }

    // Open on the clean wallpaper; any key press wakes the form.
    Keys.onPressed: (event) => { root.active = true; password.forceActiveFocus(); }
}
