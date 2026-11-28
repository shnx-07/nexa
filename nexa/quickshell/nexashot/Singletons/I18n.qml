pragma Singleton
import QtQuick

QtObject {
    function tr(text, fallback) {
        return text || fallback || "";
    }
}
