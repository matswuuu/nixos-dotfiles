import definePlugin from "@utils/types";
import { findStore } from "@webpack";

// Discord gates Nitro "display name styles" (custom fonts, gradients, glow
// effects on names) behind AccessibilityStore.displayNameStylesEnabled. Every
// place that renders them, Discord's own UI and plugins like ShowMeYourName,
// reads that flag, so shadowing it with `false` shows plain default-font
// names everywhere.

const PROP = "displayNameStylesEnabled";

let store: any = null;

export default definePlugin({
    name: "NoDisplayNameStyles",
    description: "Render every name in Discord's default font, without Nitro display name styles.",
    authors: [{ name: "matswuuu", id: 0n }],

    start() {
        store = findStore("AccessibilityStore");
        // The real flag is a getter on the store's prototype; an own property
        // on the instance overrides it.
        Object.defineProperty(store, PROP, { get: () => false, configurable: true });
        store.emitChange?.();
    },

    stop() {
        if (!store) return;
        delete store[PROP];
        store.emitChange?.();
        store = null;
    },
});
