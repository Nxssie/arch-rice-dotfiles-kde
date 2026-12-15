// Rice lock screen for kscreenlocker. KWin has no ext-session-lock, so the
// upstream quickshell-lock can't run here, and since Plasma 6 the greeter only
// takes its UI from a Plasma/Shell package (look-and-feel lockscreens are
// ignored), hence this lock-screen-only shell package.
//
// Same layout as the SDDM greeter in theme-switcher/sddm-configs/Main.qml;
// colours and wallpaper come from theme-switcher/sddm/live/LockPalette.qml,
// which switch-theme.sh regenerates on every theme switch.
import QtCore
import QtQuick
import org.kde.plasma.plasma5support as P5Support

Item {
    id: root

    // Properties and signals kscreenlocker looks up on the root object.
    property bool debug: false
    property string notification
    property bool viewVisible: false
    signal clearPassword()
    signal notificationRepeated()

    implicitWidth: 800
    implicitHeight: 600

    property bool authFailed: false
    property bool timedOut: false
    property bool busy: false          // a password was sent, waiting for PAM
    property bool secretPending: false // PAM is waiting for a password
    property string queuedPassword: ""

    // How the authenticator behaves (measured on kscreenlocker 6.8):
    // - startAuthenticating() is dropped with "Worker not ready yet" until the
    //   PAM worker is up, and nothing signals readiness;
    // - promptForSecretChanged fires on every new prompt, even with the same
    //   text, and respond() only works while one is pending;
    // - after a failure one startAuthenticating() brings a fresh prompt.
    // - respond() from inside the promptForSecretChanged handler is too early.
    // So: keep starting until a prompt is pending, never while one is, and
    // hold a password typed too early until just after the prompt arrives.
    function submit(pw) {
        if (pw.length === 0 || busy)
            return;
        busy = true;
        authFailed = false;
        timedOut = false;
        watchdog.restart();
        if (secretPending) {
            secretPending = false;
            authenticator.respond(pw);
        } else {
            queuedPassword = pw;  // starter keeps running; sent on the prompt
        }
    }

    function abort() {
        watchdog.stop();
        busy = false;
        secretPending = false;
        queuedPassword = "";
        password.selectAll();
        password.forceActiveFocus();
    }

    // Fallbacks match the Catppuccin defaults in case the palette is missing.
    readonly property var pal: paletteLoader.item
    readonly property color cBackground: pal ? pal.backgroundColor : "#1e1e2e"
    readonly property color cCard: pal ? pal.color : "#313244"
    readonly property color cPrimary: pal ? pal.primaryColor : "#cba6f7"
    readonly property color cBorder: pal ? pal.disabledColor : "#45475a"
    readonly property color cText: pal ? pal.normalTextColor : "#cdd6f4"
    readonly property color cClock: pal ? pal.clockColor : "#bac2de"
    readonly property color cError: pal ? pal.errorTextColor : "#f38ba8"
    readonly property string fMono: pal ? pal.font : "monospace"
    readonly property string fSans: pal && pal.fontSans ? pal.fontSans : fMono

    Loader {
        id: paletteLoader
        source: StandardPaths.writableLocation(StandardPaths.ConfigLocation)
                + "/theme-switcher/sddm/live/LockPalette.qml"
    }

    Connections {
        target: authenticator
        function onPromptForSecretChanged() {
            if (!authenticator.promptForSecret)
                return;
            root.secretPending = true;
            if (root.queuedPassword.length > 0)
                flushQueued.restart();
        }
        function onFailed(kind) {
            if (kind !== 0)  // fingerprint/smartcard attempts: ignore
                return;
            root.abort();
            root.authFailed = true;
        }
        function onSucceeded() {
            Qt.quit();
        }
    }

    // Starts a PAM conversation whenever none is waiting for us: at load
    // (retrying until the worker is up), after a failure and after a timeout.
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: !root.secretPending && (!root.busy || root.queuedPassword.length > 0)
        onTriggered: {
            if (!authenticator.busy)
                authenticator.startAuthenticating();
        }
    }

    // The prompt only counts as pending once the signal handler returns:
    // responding from inside it gets "no pending prompt was found".
    Timer {
        id: flushQueued
        interval: 100
        onTriggered: {
            if (!root.secretPending || root.queuedPassword.length === 0)
                return;
            const pw = root.queuedPassword;
            root.queuedPassword = "";
            root.secretPending = false;
            authenticator.respond(pw);
        }
    }

    // Never leave the screen stuck on "Checking…".
    Timer {
        id: watchdog
        interval: 10000
        onTriggered: {
            root.abort();
            root.timedOut = true;
        }
    }

    onClearPassword: {
        password.text = "";
        password.forceActiveFocus();
    }

    P5Support.DataSource {
        id: keystate
        engine: "keystate"
        connectedSources: "Caps Lock"
    }
    readonly property bool capsLock: keystate.data["Caps Lock"]
        ? !!keystate.data["Caps Lock"]["Locked"] : false

    Component.onCompleted: password.forceActiveFocus()

    Rectangle {
        anchors.fill: parent
        color: root.cBackground
    }

    Image {
        anchors.fill: parent
        source: root.pal && root.pal.background ? "file://" + root.pal.background : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
    }

    Rectangle {
        anchors.fill: parent
        color: root.cBackground
        opacity: 0.68
    }

    MouseArea {
        anchors.fill: parent
        onPressed: password.forceActiveFocus()
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(360, parent.width - 48)
        spacing: 6

        Text {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            color: root.cClock
            font.family: root.fMono
            font.pixelSize: Math.min(68, root.height * 0.11)
            font.weight: Font.Medium
        }

        Text {
            id: date
            anchors.horizontalCenter: parent.horizontalCenter
            color: root.cClock
            font.family: root.fSans
            font.pixelSize: 14
        }

        Timer {
            interval: 1000
            running: true
            repeat: true
            triggeredOnStart: true
            onTriggered: {
                const now = new Date();
                clock.text = Qt.formatTime(now, "HH:mm");
                date.text = now.toLocaleDateString(Qt.locale(), "dddd, d MMMM");
            }
        }

        Item { width: 1; height: 28 }

        Text {
            width: parent.width
            text: "LOCKED AS " + kscreenlocker_userName.toUpperCase()
            color: root.cPrimary
            horizontalAlignment: Text.AlignHCenter
            font.family: root.fMono
            font.pixelSize: 10
            font.letterSpacing: 1.5
        }

        Item { width: 1; height: 8 }

        Rectangle {
            width: parent.width
            height: 50
            radius: 9
            color: root.cCard
            border.width: 1
            border.color: root.authFailed ? root.cError
                : password.activeFocus ? root.cPrimary : root.cBorder

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: "LOCK"
                color: root.authFailed ? root.cError : root.cPrimary
                font.family: root.fMono
                font.pixelSize: 10
                font.letterSpacing: 1.2
            }

            TextInput {
                id: password
                anchors.left: parent.left
                anchors.leftMargin: 70
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                color: root.cText
                selectionColor: root.cPrimary
                selectedTextColor: root.cBackground
                font.family: root.fMono
                font.pixelSize: 16
                clip: true
                focus: true
                enabled: !authenticator.graceLocked
                onTextEdited: {
                    root.authFailed = false;
                    root.timedOut = false;
                }
                onAccepted: root.submit(text)
                Keys.onEscapePressed: text = ""
            }
        }

        Item { width: 1; height: 2 }

        Text {
            width: parent.width
            text: root.authFailed ? "Incorrect password"
                : root.timedOut ? "No answer from PAM, press Enter again"
                : root.busy ? "Checking…"
                : root.capsLock ? "Caps Lock is on"
                : "Enter to unlock"
            color: root.authFailed || root.timedOut || root.capsLock ? root.cError : root.cText
            opacity: root.authFailed || root.timedOut || root.capsLock ? 1 : 0.68
            horizontalAlignment: Text.AlignHCenter
            font.family: root.fSans
            font.pixelSize: 12
        }
    }
}
