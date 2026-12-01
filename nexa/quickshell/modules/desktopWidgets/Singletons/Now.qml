pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root
    SystemClock { id: clk; precision: SystemClock.Minutes }
    readonly property date date: clk.date
}
