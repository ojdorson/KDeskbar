// KDeskbar Peek: a full-screen window covers the panels. Push the pointer into a top corner of
// its screen and the window steps behind them (keep below; it isn't resized), so the Tab Rail and
// the Capsule show over it, as macOS shows its menu bar. Move back down past the panels, or bring
// another window forward, and it comes back on top.

const CORNER = 48;      // how far from the corner counts, in logical pixels
const BELOW = 40;       // how far below the panels the pointer may go before the peek ends

let peeked = null;      // the full-screen window that stepped back

function panelsBottom(output) {
    let b = output.geometry.y;
    for (const w of workspace.windowList()) {
        if (!w.dock || w.output !== output) continue;
        const g = w.frameGeometry;
        if (g.y <= output.geometry.y + 1) b = Math.max(b, g.y + g.height);   // panels on the top edge
    }
    return b;
}

function end() {
    if (!peeked) return;
    try { peeked.keepBelow = false; } catch (e) { }
    peeked = null;
}

function moved() {
    const p = workspace.cursorPos;
    if (peeked) {
        const out = peeked.output;
        if (!out || p.y > panelsBottom(out) + BELOW) end();
        return;
    }
    const w = workspace.activeWindow;
    if (!w || !w.fullScreen || w.keepBelow) return;
    const g = w.output.geometry;
    if (p.y > g.y + 1) return;
    if (p.x <= g.x + CORNER || p.x >= g.x + g.width - 1 - CORNER) {
        peeked = w;
        w.keepBelow = true;
    }
}

workspace.cursorPosChanged.connect(moved);
workspace.windowActivated.connect(function (w) { if (peeked && w !== peeked) end(); });
workspace.currentDesktopChanged.connect(end);
workspace.windowRemoved.connect(function (w) { if (w === peeked) peeked = null; });
