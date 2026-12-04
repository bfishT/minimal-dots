import QtQuick

// Page-switch timing for the clock panel.
//
// Why this is a separate object: the card has to resize when the page changes,
// and every page lays itself out from the card's size. If the two overlap, the
// outgoing page is squashed while still readable and the incoming one is drawn
// at the wrong size for a frame. So the order is fixed:
//
//   fade out (90ms) -> swap `displayedIndex` (card resizes, 220ms) -> fade in
//
// `displayedIndex` is what the card sizes itself from and which page is visible,
// so size and content always belong to the same page. `currentIndex` is only the
// request.
QtObject {
    id: root

    property var pages: []
    property int currentIndex: 0
    property int displayedIndex: 0
    // Driven by the animations below; the content container's opacity and the
    // "can the user click a tab" gate both read it.
    property real contentOpacity: 0
    property bool animating: false

    readonly property var displayedPage: root.pages.length > root.displayedIndex
        ? root.pages[root.displayedIndex] : null

    // Show the requested page immediately. Used when the panel is revealed:
    // there is nothing to cross-fade from.
    function reveal(): void {
        swapAnim.stop();
        revealAnim.stop();
        root.displayedIndex = root.currentIndex;
        root.animating = false;
        root.contentOpacity = 0;
        // Content appears after the card has grown, not while it is 34px tall:
        // otherwise the first frames show a sliver of tab bar inside the capsule.
        revealAnim.start();
    }

    // Collapse: drop the content opacity without animating, so the next reveal
    // starts from a clean slate.
    function hide(): void {
        swapAnim.stop();
        revealAnim.stop();
        root.animating = false;
        root.contentOpacity = 0;
    }

    onCurrentIndexChanged: {
        if (root.currentIndex === root.displayedIndex && !root.animating)
            return;
        swapAnim.restart();
    }

    property SequentialAnimation revealAnim: SequentialAnimation {
        // Short pause only: the content is at its final size and clipped by the
        // growing card, so it can fade in while the card is still unfolding.
        PauseAnimation { duration: 40 }
        NumberAnimation {
            target: root
            property: "contentOpacity"
            to: 1
            duration: 110
            easing.type: Easing.OutCubic
        }
    }

    // The pause covers the card's own resize animation (Theme.animNormal + 40);
    // overlapping them would show the new page at an intermediate card size.
    // QtObject has no default property, so the animations are declared as
    // properties instead of children.
    property SequentialAnimation swapAnim: SequentialAnimation {
        ScriptAction {
            script: {
                root.animating = true;
                root.displayedIndex = root.currentIndex;
            }
        }
        // Hold the tab bar while the card resizes (the animation itself is the
        // card's Behavior, not this host).
        PauseAnimation { duration: Theme.animFast + 40 }
        ScriptAction { script: root.animating = false }
    }
}
