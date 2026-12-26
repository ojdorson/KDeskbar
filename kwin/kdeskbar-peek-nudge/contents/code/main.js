// KDeskbar Peek Nudge: while KDeskbar Peek has sent a full-screen window behind the panels
// (pointer in a top corner), the window's picture slides down by the panels' height, and back
// up when the peek ends. Only the picture moves: the window keeps its size and place.

let nudged = null;
let anim = null;
let dy = 0;

function panelsHeight(w) {
    let b = w.y;
    for (const d of effects.stackingOrder) {
        if (!d.dock || d.y > w.y + 1 || d.x >= w.x + w.width || d.x + d.width <= w.x) continue;
        b = Math.max(b, d.y + d.height);
    }
    return b - w.y;
}

function slide(w, from, to) {
    return animate({ window: w, duration: 180, curve: QEasingCurve.OutCubic,
                     animations: [{ type: Effect.Translation,
                                    from: { value1: 0, value2: from }, to: { value1: 0, value2: to } }] });
}

// the same rule as KDeskbar Peek (kwin/kdeskbar-peek): both see the same pointer, so they agree
const CORNER = 48;
const BELOW = 40;
function wanted() {
    const w = effects.activeWindow;
    if (!w || !w.fullScreen) return null;
    const p = effects.cursorPos;
    if (w === nudged) return p.y <= w.y + dy + BELOW ? w : null;
    if (p.y > w.y + 1) return null;
    return (p.x <= w.x + CORNER || p.x >= w.x + w.width - 1 - CORNER) ? w : null;
}

function sync() {
    const want = wanted();
    if (want === nudged) return;
    if (nudged) {
        if (anim) cancel(anim);
        if (!nudged.deleted) slide(nudged, dy, 0);
    }
    anim = null;
    nudged = want;
    if (want) {
        dy = panelsHeight(want);
        if (dy > 0) {
            anim = set({ window: want, duration: 180, curve: QEasingCurve.OutCubic,
                         animations: [{ type: Effect.Translation,
                                        from: { value1: 0, value2: 0 }, to: { value1: 0, value2: dy } }] });
        } else nudged = null;
    }
}

effects.mouseChanged.connect(sync);
effects.windowActivated.connect(sync);
effects.desktopChanged.connect(sync);
effects.windowDeleted.connect(function (w) { if (w === nudged) { nudged = null; anim = null; } });
