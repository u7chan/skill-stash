const list = document.querySelector(".grid");
new ResizeObserver(() => {}).observe(list);

const supportsScrollTimeline = CSS.supports("animation-timeline", "scroll()");
export { supportsScrollTimeline };
