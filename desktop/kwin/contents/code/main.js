registerShortcut("AftertraceReplay", "Aftertrace: Show replay overlay", "Meta+Shift+F", () => {
    callDBus("io.github.fluxism.Aftertrace", "/runner", "io.github.fluxism.Aftertrace", "Open", "overlay");
});
