import QtQuick
import QtQuick.Layouts
import Quickshell

// Three equal columns, each on its own raised surface: weather, the month,
// and what is on. The events column follows the e-ink screen — the headline
// event fills a block of its own, the rest of the day sits under it, and
// what is coming up follows.
Popover {
    id: calendar
    required property var shellState

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    property int selectedDay: new Date().getDate()

    property var today: new Date()
    readonly property bool viewingToday: viewYear === today.getFullYear() && viewMonth === today.getMonth()
    readonly property bool selectedIsToday: viewingToday && selectedDay === today.getDate()

    SystemClock {
        id: calendarClock
        precision: SystemClock.Minutes
        onDateChanged: calendar.refreshToday(date)
    }

    function refreshToday(now) {
        if (now.getFullYear() === today.getFullYear()
                && now.getMonth() === today.getMonth()
                && now.getDate() === today.getDate()) return;

        // Follow midnight only when the selection was on the previous today.
        const followToday = selectedIsToday;
        today = now;
        if (followToday) resetToToday();
    }

    readonly property var cells: {
        const first = new Date(viewYear, viewMonth, 1);
        const lead = (first.getDay() + 6) % 7;
        const start = new Date(viewYear, viewMonth, 1 - lead);
        const result = [];
        for (let index = 0; index < 42; index++) {
            const day = new Date(start.getFullYear(), start.getMonth(), start.getDate() + index);
            result.push({
                "day": day.getDate(),
                "month": day.getMonth(),
                "year": day.getFullYear(),
                "inMonth": day.getMonth() === viewMonth,
                "isToday": day.getDate() === today.getDate()
                    && day.getMonth() === today.getMonth()
                    && day.getFullYear() === today.getFullYear(),
                "isWeekend": index % 7 >= 5
            });
        }
        return result;
    }

    readonly property var dayEvents: Hyperion.eventsOn(viewYear, viewMonth, selectedDay)
    readonly property var headline: dayEvents.length > 0 ? dayEvents[0] : null
    readonly property var restOfDay: dayEvents.slice(1)
    readonly property var upcoming: Hyperion.calendarUpcoming

    function step(delta) {
        let month = viewMonth + delta;
        let year = viewYear;
        if (month < 0) { month = 11; year -= 1; }
        else if (month > 11) { month = 0; year += 1; }
        viewMonth = month;
        viewYear = year;
        selectedDay = 1;
        Hyperion.loadMonth(year, month);
    }

    function resetToToday() {
        viewYear = today.getFullYear();
        viewMonth = today.getMonth();
        selectedDay = today.getDate();
        Hyperion.loadMonth(viewYear, viewMonth);
    }

    function timeOf(item) {
        if (!item) return "";
        if (item.allDay) return "all day";
        const start = new Date(item.startAt);
        return String(start.getHours()).padStart(2, "0") + ":"
             + String(start.getMinutes()).padStart(2, "0");
    }

    function dateOf(item) {
        const start = new Date(item.startAt);
        return start.getDate() + " "
             + Qt.locale().standaloneMonthName(start.getMonth(), Locale.ShortFormat);
    }

    open: shell.calendarOpen
    cardWidth: Hyperion.configured ? 1000 : 404
    cardHeight: Hyperion.configured ? 620 : 454
    onOpened: {
        refreshToday(new Date());
        resetToToday();
    }

    // Each section sits on its own surface, which is what stops the panel
    // reading as one undifferentiated slab.
    component Section: Platter {
        default property alias body: sectionBody.data
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1        // equal thirds
        Item { id: sectionBody; anchors.fill: parent; anchors.margins: 18 }
    }

    component NavButton: Rectangle {
        property string glyph: ""
        signal triggered()
        width: 28; height: 28; radius: 14
        color: Theme.veil
        Text {
            anchors.centerIn: parent
            text: Icons.chevron
            rotation: parent.glyph === "‹" ? 180 : 0
            color: Theme.text
            font.family: Theme.fontIcon; font.pixelSize: 9
        }
        StateLayer { onClicked: parent.triggered() }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onLeftPressed: calendar.step(-1)
        Keys.onRightPressed: calendar.step(1)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 18
          spacing: 10

          // The same header every panel opens with.
          RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            spacing: 8
            Text {
                text: Icons.calendar
                font.family: Theme.fontIcon; font.pixelSize: 12
                color: Theme.accent
            }
            Text {
                text: "CALENDAR"
                color: Theme.accentText
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption; font.letterSpacing: 1.4
            }
            Item { Layout.fillWidth: true }
            Text {
                text: Qt.formatDate(calendar.today, "dddd d MMMM").toLowerCase()
                color: Theme.textFaint
                font.family: Theme.fontMono; font.pixelSize: Theme.fontCaption
            }
          }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            // ---- Weather ---------------------------------------------------
            //
            // The column answers, in order: what now is (the reading, what
            // it feels like, humidity, wind), then what is coming. The
            // forecast is a small table with a header row, because its
            // numbers — a chance of rain, a low and a high — only communicate
            // once named; and the TODAY row is tinted so the day's range
            // reads as context for the big number above it, not as a smaller
            // competing one.
            Section {
                visible: Hyperion.configured
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Weather"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            Layout.maximumWidth: 150
                            text: Hyperion.weatherCurrent
                                ? Hyperion.weatherCurrent.locationName : ""
                            color: Theme.textDim
                            elide: Text.ElideRight
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                        }
                    }

                    Item { Layout.preferredHeight: 2 }

                    Text {
                        text: Hyperion.weatherCurrent
                            ? Math.round(Hyperion.weatherCurrent.temp) + "°" : "--"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontHero; font.weight: Font.ExtraBold
                    }
                    Text {
                        Layout.fillWidth: true
                        text: Hyperion.weatherCurrent ? Hyperion.weatherCurrent.conditionsLabel : ""
                        color: Theme.accentText
                        wrapMode: Text.Wrap
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        font.capitalization: Font.Capitalize
                    }
                    Text {
                        text: Hyperion.weatherCurrent
                            ? "Feels like " + Math.round(Hyperion.weatherCurrent.feelsLike) + "°" : ""
                        color: Theme.textDim
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Medium
                    }

                    Item { Layout.preferredHeight: 6 }

                    // The rest of "now": two labelled readings kept beside the
                    // big number, so they stay part of the current picture
                    // instead of piling up at the foot of the column where
                    // they read as one more forecast block.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 20
                        Repeater {
                            model: [
                                { "label": "Humidity", "value": Hyperion.weatherCurrent
                                    ? Hyperion.weatherCurrent.humidity + "%" : "--" },
                                { "label": "Wind", "value": Hyperion.weatherCurrent
                                    ? Math.round(Hyperion.weatherCurrent.windSpeed) + " m/s" : "--" }
                            ]
                            ColumnLayout {
                                id: nowStat
                                required property var modelData
                                spacing: 4
                                Text {
                                    text: nowStat.modelData.label
                                    color: Theme.textDim
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.fontLabel; font.weight: Font.Medium
                                }
                                Text {
                                    text: nowStat.modelData.value
                                    color: Theme.text
                                    font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Bold
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: Hyperion.degraded && !Hyperion.weatherCurrent
                        text: "Weather needs Hyperion Core"
                        wrapMode: Text.Wrap
                        color: Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                    }

                    Item { Layout.fillHeight: true }

                    // The days ahead, each figure named once by the header
                    // row rather than four times over in the rows themselves.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: Hyperion.weatherDaily.length > 0

                        Text {
                            text: "Forecast"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: 8
                            Text {
                                Layout.preferredWidth: 62
                                text: "Day"
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                Layout.preferredWidth: 44
                                horizontalAlignment: Text.AlignRight
                                text: "Rain"
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                            }
                            Text {
                                Layout.preferredWidth: 34
                                horizontalAlignment: Text.AlignRight
                                text: "Low"
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                            }
                            Text {
                                Layout.preferredWidth: 34
                                horizontalAlignment: Text.AlignRight
                                text: "High"
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.fontCaption; font.weight: Font.Medium
                            }
                        }

                        Repeater {
                            model: Hyperion.weatherDaily.slice(0, 4)
                            Rectangle {
                                id: day
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: 34
                                radius: height / 2
                                color: day.index === 0 ? Theme.veil : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 8
                                    Text {
                                        Layout.preferredWidth: 62
                                        text: day.index === 0 ? "Today"
                                            : Qt.locale().dayName(
                                                new Date(day.modelData.date).getDay(),
                                                Locale.ShortFormat)
                                        color: day.index === 0 ? Theme.text : Theme.textDim
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                                        font.weight: Font.DemiBold
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        Layout.preferredWidth: 44
                                        horizontalAlignment: Text.AlignRight
                                        text: day.modelData.precipitationProb > 5
                                            ? day.modelData.precipitationProb + "%" : ""
                                        color: Theme.accentText
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.preferredWidth: 34
                                        horizontalAlignment: Text.AlignRight
                                        text: Math.round(day.modelData.tempMin) + "°"
                                        color: Theme.textFaint
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.preferredWidth: 34
                                        horizontalAlignment: Text.AlignRight
                                        text: Math.round(day.modelData.tempMax) + "°"
                                        color: Theme.text
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- The month --------------------------------------------------
            Section {
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            text: Qt.locale().standaloneMonthName(calendar.viewMonth) + " " + calendar.viewYear
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            visible: !calendar.selectedIsToday
                            implicitWidth: todayLabel.implicitWidth + 20
                            implicitHeight: 28
                            radius: 14
                            color: Theme.accent
                            Text {
                                id: todayLabel
                                anchors.centerIn: parent
                                text: "Today"
                                color: Theme.base
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                            StateLayer { onClicked: calendar.resetToToday() }
                        }
                        NavButton { glyph: "‹"; onTriggered: calendar.step(-1) }
                        NavButton { glyph: "›"; onTriggered: calendar.step(1) }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 7
                        uniformCellWidths: true
                        rowSpacing: 1
                        columnSpacing: 1

                        Repeater {
                            model: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                            Text {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.bottomMargin: 6
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData
                                color: Theme.textFaint
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontCaption; font.weight: Font.DemiBold
                            }
                        }

                        Repeater {
                            model: calendar.cells
                            Item {
                                id: cell
                                required property var modelData
                                readonly property int count: Hyperion.eventsOn(
                                    cell.modelData.year, cell.modelData.month, cell.modelData.day).length
                                readonly property bool selected: cell.modelData.inMonth
                                    && cell.modelData.day === calendar.selectedDay
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width, 40)
                                    height: width
                                    radius: width / 2
                                    color: cell.modelData.isToday ? Theme.accent
                                         : cell.selected ? Theme.veil : "transparent"
                                    Behavior on color { enabled: !Theme.switching; ColorAnimation { duration: Theme.durationEffects } }

                                    Text {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: cell.count > 0 ? -3 : 0
                                        text: cell.modelData.day
                                        color: cell.modelData.isToday ? Theme.onAccent
                                             : !cell.modelData.inMonth ? Theme.alpha(Theme.textFaint, 0.35)
                                             : cell.modelData.isWeekend ? Theme.textDim : Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.fontTitle
                                        font.weight: cell.modelData.isToday || cell.selected ? Font.Bold : Font.DemiBold
                                    }

                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 5
                                        spacing: 2
                                        visible: cell.count > 0
                                        Repeater {
                                            model: Math.min(3, cell.count)
                                            Rectangle {
                                                width: 4; height: 4; radius: 2
                                                color: cell.modelData.isToday ? Theme.onAccent : Theme.accent
                                            }
                                        }
                                    }

                                    StateLayer {
                                        enabled: cell.modelData.inMonth
                                        onClicked: calendar.selectedDay = cell.modelData.day
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // ---- What is on --------------------------------------------------
            Section {
                visible: Hyperion.configured
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 10

                    Text {
                        text: calendar.selectedIsToday ? "Today" : calendar.selectedDay + " "
                            + Qt.locale().standaloneMonthName(calendar.viewMonth, Locale.ShortFormat)
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                    }

                    // The headline event gets a block of its own, the way the
                    // e-ink screen marks "this is the one happening".
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: headlineContent.implicitHeight + 22
                        visible: calendar.headline !== null
                        radius: Theme.radiusMedium
                        color: Theme.alpha(Theme.accent, 0.2)
                        Rectangle {
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 8 }
                            width: 4; radius: 2
                            color: Theme.accent
                        }
                        Column {
                            id: headlineContent
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11; leftMargin: 22 }
                            spacing: 6
                            Text {
                                text: calendar.timeOf(calendar.headline)
                                color: Theme.accentText
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                text: calendar.headline ? calendar.headline.summary : ""
                                color: Theme.text
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                            }
                        }
                    }

                    // The rest of that day, compact.
                    Repeater {
                        model: calendar.restOfDay.slice(0, 2)
                        RowLayout {
                            id: row
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 9
                            Text {
                                text: calendar.timeOf(row.modelData)
                                color: Theme.textDim
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.summary
                                color: Theme.text
                                elide: Text.ElideRight
                                font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Medium
                            }
                        }
                    }
                    Text {
                        visible: calendar.restOfDay.length > 2
                        text: "+" + (calendar.restOfDay.length - 2) + " more"
                        color: Theme.textFaint
                        font.family: Theme.fontSans; font.pixelSize: Theme.fontBody
                    }

                    // Most days are empty, and that should read as calm.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: calendar.headline === null
                        Text {
                            text: Hyperion.degraded ? "No connection" : "Nothing scheduled"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: Hyperion.degraded
                                ? "Events need Hyperion Core" : "This day is wide open"
                            color: Theme.textDim
                            wrapMode: Text.Wrap
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontBody; font.weight: Font.Medium
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // What is coming, each row carrying its own date.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: calendar.upcoming.length > 0

                        Text {
                            text: "Upcoming"
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                        }
                        Repeater {
                            model: calendar.upcoming.slice(0, 3)
                            Rectangle {
                                id: soon
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 44
                                radius: Theme.radiusMedium
                                color: Theme.alpha(Theme.white, Theme.isLight ? 0.4 : 0.04)
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 12
                                    spacing: 10
                                    Rectangle {
                                        Layout.preferredWidth: 3
                                        Layout.preferredHeight: 26
                                        radius: 1.5
                                        color: Theme.accent
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: soon.modelData.summary
                                        color: Theme.text
                                        elide: Text.ElideRight
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontTitle; font.weight: Font.Medium
                                    }
                                    Text {
                                        text: calendar.dateOf(soon.modelData)
                                        color: Theme.accentText
                                        font.family: Theme.fontSans; font.pixelSize: Theme.fontLabel; font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        }
    }
}
