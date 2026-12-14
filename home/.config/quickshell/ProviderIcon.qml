import QtQuick
import QtQuick.Shapes

// Provider marks, path-for-path the same as the Hyperion web app's icons, drawn natively so they
// stay sharp at any size. `providerId`: claude, codex, gemini, opencode-go,
// glm, antigravity-claude, nan. Mono marks take `color`; Gemini keeps its own
// four-colour sparkle. `cutColor` is whatever sits behind the icon: the
// Antigravity badge "cuts" Claude's mark by painting over it.
Item {
    id: icon
    property string providerId: ""
    property real size: 18
    property color color: Theme.text
    property color cutColor: Theme.surface
    // NaN's mark is a wide wordmark: it fills ~73% of the height and runs wider.
    readonly property bool wide: providerId === "nan"
    implicitWidth: wide ? size * 0.733 * 84 / 32 : size
    implicitHeight: size

    readonly property var paths: ({
        "glm": "M24.51,28.51H5.49c-2.21,0-4-1.79-4-4V5.49c0-2.21,1.79-4,4-4h19.03c2.21,0,4,1.79,4,4v19.03C28.51,26.72,26.72,28.51,24.51,28.51z M15.47,7.1l-1.3,1.85c-0.2,0.29-0.54,0.47-0.9,0.47h-7.1V7.09C6.16,7.1,15.47,7.1,15.47,7.1z M24.3,7.1 L13.14,22.91 L5.7,22.91 L16.86,7.1 Z M14.53,22.91l1.31-1.86c0.2-0.29,0.54-0.47,0.9-0.47h7.09v2.33H14.53z",
        "claude": "M17.3041 3.541h-3.6718l6.696 16.918H24Zm-10.6082 0L0 20.459h3.7442l1.3693-3.5527h7.0052l1.3693 3.5528h3.7442L10.5363 3.5409Zm-.3712 10.2232 2.2914-5.9456 2.2914 5.9456Z",
        "gemini": "M11.04 19.32Q12 21.51 12 24q0-2.49.93-4.68.96-2.19 2.58-3.81t3.81-2.55Q21.51 12 24 12q-2.49 0-4.68-.93a12.3 12.3 0 0 1-3.81-2.58 12.3 12.3 0 0 1-2.58-3.81Q12 2.49 12 0q0 2.49-.96 4.68-.93 2.19-2.55 3.81a12.3 12.3 0 0 1-3.81 2.58Q2.49 12 0 12q2.49 0 4.68.96 2.19.93 3.81 2.55t2.55 3.81",
        "codex": "M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z",
        "opencode-go": "M22 24H2V0h20zM17 4.8H7v14.4h10z",
        // NaN wordmark from nan.builders/brand/nan-wordmark-white.svg (84x32 box)
        "nan": "M33.7896 21.6821V11.3621H43.2171C53.4443 11.3621 53.5294 11.3518 54.6592 9.9151C55.0409 9.4276 55.1983 8.85756 55.1983 7.94962C55.1983 6.8405 55.0822 6.55161 54.3368 5.80618C53.8622 5.33158 53.1503 4.86213 52.7505 4.76154C52.2836 4.64547 48.933 5.13812 43.2249 6.16729C38.3834 7.03653 34.2797 7.75101 34.1069 7.75101C33.8696 7.75101 33.7896 6.79149 33.7896 4.00063V0.24766L43.7846 0.325041C53.4056 0.397263 53.826 0.420477 54.9893 0.959563C56.3977 1.60956 57.8266 2.99726 58.6288 4.49844C59.1911 5.55082 59.1963 5.65142 59.1963 18.7133V31.868L46.4929 31.9351L33.7896 32.0021V21.6821ZM53.6403 27.8055C55.4562 26.8744 55.7141 26.1135 55.7141 21.6796C55.7141 17.2431 55.4588 16.4899 53.6326 15.5433C52.5209 14.9681 52.3249 14.9526 46.2995 15.0274C39.41 15.1099 38.8632 15.2312 37.9914 16.8484C37.4368 17.8802 37.1918 23.8153 37.638 25.4712C38.3422 28.0918 39.1805 28.3601 46.6967 28.3756C52.2294 28.3859 52.5647 28.3575 53.6403 27.8055ZM0.108333 31.5017C0.0490073 31.4424 0 24.3337 0 15.7032V0.0129386H6.01506C13.1779 0.0129386 13.8537 0.162541 15.8811 2.18734C17.9678 4.27662 18.0555 4.72801 18.0555 13.4669V20.898L18.7958 21.7286C19.7605 22.8042 21.1327 22.8454 22.1515 21.8266L22.8273 21.1534L22.8995 10.5754L22.9718 4.19617e-05L26.6396 0.0696848L30.3075 0.141906V11.749C30.3075 24.7619 30.2688 25.0895 28.4761 27.5089C26.5003 30.1811 23.8797 31.5224 20.6091 31.5353C16.0952 31.5559 12.6801 28.5226 11.9837 23.872C11.8831 23.2143 12.1617 20.8671 12.7498 17.3798C13.7841 11.2538 13.8537 10.075 13.2476 9.05101C12.3164 7.47502 10.0647 6.96947 8.44224 7.97284C6.8353 8.96589 6.8482 8.87561 6.70633 20.7561L6.57736 31.5714L3.39701 31.5894C1.64821 31.6023 0.167658 31.5611 0.108333 31.5017ZM62.2244 15.9405L62.2915 0.141906L66.5474 0.0800014L70.8034 0.0206763L75.423 5.56114C77.9663 8.60994 80.1381 11.1042 80.2542 11.1042C80.3702 11.1042 80.4966 8.63831 80.5353 5.62304L80.6049 0.141906H82.1293H83.6512L83.6073 15.876L83.5661 31.6101L79.3617 31.6797L75.1573 31.7519L71.1645 26.9079C68.9695 24.246 66.9447 21.7518 66.6661 21.3649C66.3875 20.9805 66.0728 20.6607 65.9671 20.6555C65.8613 20.6504 65.7736 23.1446 65.7736 26.1934V31.739H63.9655H62.1574L62.2244 15.9405Z"
    })
    readonly property bool antigravity: providerId === "antigravity-claude"
    readonly property string mainPath: antigravity ? paths["claude"] : (paths[providerId] || "")
    readonly property real box: providerId === "glm" ? 30 : 24
    readonly property real markScale: wide ? size * 0.733 / 32 : size / box

    // The sparkle's four colours swept around its points (blue owns the right).
    ConicalGradient {
        id: sparkle
        centerX: 12; centerY: 12; angle: 0
        GradientStop { position: 0.00; color: "#3186FF" }
        GradientStop { position: 0.22; color: "#FC413D" }
        GradientStop { position: 0.45; color: "#FFD43B" }
        GradientStop { position: 0.70; color: "#00B95C" }
        GradientStop { position: 1.00; color: "#3186FF" }
    }

    Shape {
        visible: icon.mainPath.length > 0
        width: icon.wide ? 84 : icon.box; height: icon.wide ? 32 : icon.box
        y: icon.wide ? (icon.size - 32 * icon.markScale) / 2 : 0
        scale: icon.markScale
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillRule: ShapePath.OddEvenFill
            fillColor: icon.providerId === "gemini" ? "transparent" : icon.color
            fillGradient: icon.providerId === "gemini" ? sparkle : null
            PathSvg { path: icon.mainPath }
        }
        // Antigravity: notch out Claude's corner, seat a small sparkle in it.
        ShapePath {
            strokeWidth: -1
            fillColor: icon.antigravity ? icon.cutColor : "transparent"
            PathAngleArc { centerX: 20; centerY: 20; radiusX: 6.6; radiusY: 6.6; startAngle: 0; sweepAngle: 360 }
        }
    }
    Shape {
        visible: icon.antigravity
        width: 24; height: 24
        x: 15 * icon.size / 24; y: 15 * icon.size / 24
        scale: 0.42 * icon.size / 24
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: sparkle
            PathSvg { path: icon.paths["gemini"] }
        }
    }
}
