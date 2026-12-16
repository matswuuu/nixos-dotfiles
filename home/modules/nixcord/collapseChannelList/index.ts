import * as DataStore from "@api/DataStore";
import definePlugin from "@utils/types";

// Discord ships a "click the sidebar's resize handle to collapse the channel
// list" feature, but it's switched off in its code (the collapsed flag is
// hard-coded to false). This brings it back: clicking the handle (or Enter
// while it's focused) toggles a body class, and the cutefox theme
// (home/modules/firefox/cutefox/discord.css) collapses the list from it.
// Dragging the handle still resizes the list as usual.

const CLASS = "vc-channels-collapsed";
const STORE_KEY = "CollapseChannelList_collapsed";
const HANDLE = '[class*="sidebarResizeHandle_"]';
/** Movement (px) between press and release beyond which it was a drag. */
const DRAG_SLOP = 4;

let pressedAt: { x: number; y: number } | null = null;

function isHandle(target: EventTarget | null): boolean {
    return target instanceof Element && target.closest(HANDLE) !== null;
}

function setCollapsed(collapsed: boolean) {
    document.body.classList.toggle(CLASS, collapsed);
    // Settings.json is managed by nixcord (read-only), so keep it here.
    DataStore.set(STORE_KEY, collapsed);
}

function toggle() {
    setCollapsed(!document.body.classList.contains(CLASS));
}

function onMouseDown(e: MouseEvent) {
    pressedAt = e.button === 0 && isHandle(e.target) ? { x: e.clientX, y: e.clientY } : null;
}

function onClick(e: MouseEvent) {
    if (!pressedAt || !isHandle(e.target)) return;
    const moved = Math.hypot(e.clientX - pressedAt.x, e.clientY - pressedAt.y);
    pressedAt = null;
    if (moved <= DRAG_SLOP) toggle();
}

function onKeyDown(e: KeyboardEvent) {
    if (e.key === "Enter" && isHandle(e.target)) toggle();
}

export default definePlugin({
    name: "CollapseChannelList",
    description: "Click the channel list's resize handle to collapse or expand it.",
    authors: [{ name: "matswuuu", id: 0n }],

    async start() {
        document.addEventListener("mousedown", onMouseDown, true);
        document.addEventListener("click", onClick, true);
        document.addEventListener("keydown", onKeyDown, true);
        document.body.classList.toggle(CLASS, (await DataStore.get<boolean>(STORE_KEY)) === true);
    },

    stop() {
        document.removeEventListener("mousedown", onMouseDown, true);
        document.removeEventListener("click", onClick, true);
        document.removeEventListener("keydown", onKeyDown, true);
        document.body.classList.remove(CLASS);
        pressedAt = null;
    },
});
