import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Bar button + panel for the night light schedule. Left click opens the
// panel, right click switches the night light on/off right away.
Panel {
  id: root
  moduleName: "ll0rd.nightlight-schedule"
  ipcTarget: "nightlight-schedule.panel"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("ll0rd.nightlight-schedule") : null
  readonly property var cfg: service ? service.config : Model.normalizeConfig({})
  readonly property bool active: service ? service.active : false
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  function clock(ms) {
    return ms ? new Date(ms).toLocaleTimeString(root.locale, Locale.ShortFormat) : "—"
  }
  function clockMinutes(hhmm) {
    var m = Model.parseClock(hhmm, 0)
    return new Date(2000, 0, 1, 0, m).toLocaleTimeString(root.locale, Locale.ShortFormat)
  }
  function kelvin(t) { return Commons.I18n.formatNumber(t) + " K" }

  readonly property string statusText: {
    if (!service) return ""
    var d = service.desired
    var o = service.override
    var applied = service.appliedTemperature || service.actualTemperature || Model.DAY_TEMPERATURE
    if (active) {
      if (o && o.until) return strings.t("status.onManualUntil").arg(kelvin(applied)).arg(clock(o.until))
      if (d.fading) return strings.t("status.transition").arg(kelvin(applied))
      if (d.night && !o && d.nightEnd) return strings.t("status.onUntil").arg(kelvin(applied)).arg(clock(d.nightEnd))
      return strings.t("status.on").arg(kelvin(applied))
    }
    if (o && o.until) return strings.t("status.offManualUntil").arg(clock(o.until))
    if (cfg.mode !== "off" && d.nightStart) return strings.t("status.offUntil").arg(clock(d.nightStart))
    return strings.t("status.off")
  }

  function stepClock(key, minutes) {
    if (!service) return
    var cur = Model.parseClock(cfg[key], 0)
    service.saveConfig({ [key]: Model.formatClock(cur + minutes) })
  }

  function stepTransition(direction) {
    if (!service) return
    var list = Model.TRANSITIONS
    var i = Math.max(0, list.indexOf(cfg.transition))
    var next = list[Math.max(0, Math.min(list.length - 1, i + direction))]
    service.saveConfig({ transition: next })
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.active ? "󰖔" : "󰖙"
    tooltipText: root.active ? strings.t("bar.tooltipOn") : strings.t("bar.tooltipOff")
    onPressed: function(b) {
      if (b === Qt.RightButton) { if (root.service) root.service.toggle() }
      else root.toggle()
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // ---------- Hero: icon · title/status · switch ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroSwitch.implicitHeight)

          PlainText {
            id: heroIcon
            text: root.active ? "󰖔" : "󰖙"
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: heroSwitch.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PlainText {
              text: strings.t("title")
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }
            PlainText {
              text: root.statusText.toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              wrapMode: Text.WordWrap
              width: parent.width
            }
          }

          ToggleSwitch {
            id: heroSwitch
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            foreground: root.bar.foreground
            checked: root.active
            onToggled: if (root.service) root.service.setManual(!root.active)
          }
        }

        Button {
          visible: !!(root.service && root.service.override && root.cfg.mode !== "off")
          width: parent.width
          text: strings.t("resume")
          fontSize: Style.font.bodySmall
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          bordered: true
          onClicked: root.service.resumeSchedule()
        }

        // ---------- Temperature ----------
        PanelSeparator { foreground: root.bar.foreground }

        Column {
          width: parent.width
          spacing: Style.space(10)

          Item {
            width: parent.width
            implicitHeight: tempHeader.implicitHeight
            PanelSectionHeader {
              id: tempHeader
              text: strings.t("section.temperature").toUpperCase()
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }
            Label {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              opacity: 1
              text: root.kelvin(Math.round(tempSlider.liveValue) * 100)
            }
          }

          // The slider steps in 100 K positions: index 25 = 2500 K, 60 = 6000 K.
          // PanelSlider snaps an `integer` value to whole numbers, so mapping
          // Kelvin to an index gives exact 100 K steps while dragging.
          PanelSlider {
            id: tempSlider
            bar: root.bar
            width: parent.width
            minimum: Model.MIN_TEMPERATURE / 100
            maximum: Model.MAX_TEMPERATURE / 100
            step: 1
            integer: true
            value: root.cfg.temperature / 100
            onMoved: function(v) { if (root.service) root.service.previewTemperature(v * 100) }
            onReleased: function(v) { if (root.service) root.service.setTemperature(v * 100) }
          }

          Item {
            width: parent.width
            implicitHeight: warmLabel.implicitHeight
            Label { id: warmLabel; anchors.left: parent.left; text: strings.t("temperature.warmer") }
            Label { anchors.right: parent.right; text: strings.t("temperature.cooler") }
          }
        }

        // ---------- Schedule ----------
        PanelSeparator { foreground: root.bar.foreground }

        Column {
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: strings.t("section.schedule").toUpperCase()
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Row {
            id: modeRow
            width: parent.width
            spacing: Style.space(6)
            readonly property var modes: [
              { value: "off", label: strings.t("mode.off") },
              { value: "times", label: strings.t("mode.times") },
              { value: "sun", label: strings.t("mode.sun") }
            ]
            Repeater {
              model: modeRow.modes
              Button {
                required property var modelData
                width: (modeRow.width - modeRow.spacing * 2) / 3
                text: modelData.label
                fontSize: Style.font.bodySmall
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                horizontalPadding: Style.space(4)
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                active: root.cfg.mode === modelData.value
                onClicked: if (root.service) root.service.setMode(modelData.value)
              }
            }
          }

          StepperRow {
            visible: root.cfg.mode === "times"
            label: strings.t("row.start")
            value: root.clockMinutes(root.cfg.start)
            onDecrease: root.stepClock("start", -15)
            onIncrease: root.stepClock("start", 15)
          }
          StepperRow {
            visible: root.cfg.mode === "times"
            label: strings.t("row.end")
            value: root.clockMinutes(root.cfg.end)
            onDecrease: root.stepClock("end", -15)
            onIncrease: root.stepClock("end", 15)
          }

          // Sunset to sunrise: computed locally from the location.
          Column {
            visible: root.cfg.mode === "sun"
            width: parent.width
            spacing: Style.space(6)

            Label {
              width: parent.width
              opacity: 1
              text: root.service && root.service.sunToday
                ? strings.t("sun.times").arg(root.clock(root.service.sunToday.sunset)).arg(root.clock(root.service.sunToday.sunrise))
                : strings.t("sun.unavailable")
              wrapMode: Text.WordWrap
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(locationLabel.implicitHeight, detectButton.implicitHeight)
              Label {
                id: locationLabel
                anchors.left: parent.left
                anchors.right: detectButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: root.cfg.location
                  ? strings.t("sun.location").arg(root.cfg.location.name || (root.cfg.location.latitude.toFixed(2) + ", " + root.cfg.location.longitude.toFixed(2)))
                  : strings.t("sun.noLocation")
              }
              Button {
                id: detectButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.service && root.service.detectingLocation ? strings.t("sun.detecting") : strings.t("sun.detect")
                fontSize: Style.font.bodySmall
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                horizontalPadding: Style.spacing.controlPaddingX
                verticalPadding: Style.spacing.controlPaddingY
                bordered: true
                onClicked: if (root.service) root.service.detectLocation()
              }
            }
          }

          StepperRow {
            visible: root.cfg.mode !== "off"
            label: strings.t("row.transition")
            value: root.cfg.transition > 0 ? strings.t("transition.minutes").arg(Commons.I18n.formatNumber(root.cfg.transition)) : strings.t("transition.none")
            onDecrease: root.stepTransition(-1)
            onIncrease: root.stepTransition(1)
          }

          Label {
            width: parent.width
            wrapMode: Text.WordWrap
            text: root.cfg.mode === "off" ? strings.t("hint.off") : strings.t("hint.override")
          }
        }
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component Label: PlainText {
    opacity: 0.6
  }

  component StepperRow: Item {
    id: stepper
    property string label: ""
    property string value: ""
    signal decrease()
    signal increase()

    width: parent ? parent.width : 0
    implicitHeight: Math.max(stepLabel.implicitHeight, plus.implicitHeight)

    Label {
      id: stepLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: stepper.label
    }
    Button {
      id: plus
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(34)
      text: Commons.I18n.rightToLeft ? "‹" : "›"
      fontSize: Style.font.bodySmall
      foreground: root.bar.foreground
      fontFamily: root.bar.fontFamily
      verticalPadding: Style.spacing.controlPaddingY
      bordered: true
      onClicked: stepper.increase()
    }
    PlainText {
      anchors.right: plus.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(90)
      horizontalAlignment: Text.AlignHCenter
      text: stepper.value
    }
    Button {
      anchors.right: plus.left
      anchors.rightMargin: Style.space(102)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(34)
      text: Commons.I18n.rightToLeft ? "›" : "‹"
      fontSize: Style.font.bodySmall
      foreground: root.bar.foreground
      fontFamily: root.bar.fontFamily
      verticalPadding: Style.spacing.controlPaddingY
      bordered: true
      onClicked: stepper.decrease()
    }
  }
}
