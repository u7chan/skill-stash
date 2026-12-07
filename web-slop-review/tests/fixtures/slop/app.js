const overlay = document.querySelector(".overlay");
const trigger = document.getElementById("open");
const closeBtn = document.getElementById("close");
trigger.onclick = () => {
  overlay.style.display = "grid";
  closeBtn.focus();
};
closeBtn.onclick = () => {
  overlay.style.display = "none";
  trigger.focus();
};

const supportsScrollTimeline =
  typeof CSS !== "undefined" &&
  typeof CSS.supports === "function" &&
  CSS.supports("animation-timeline", "scroll()");

const list = document.querySelector(".grid");
const onResize = () => {};
if ("ResizeObserver" in window) {
  new ResizeObserver(onResize).observe(list);
} else {
  window.addEventListener("resize", onResize);
}

const guide = document.querySelector(".guide");
const bar = document.querySelector(".bar");
const updateBar = () => {
  const distance = guide.scrollHeight - guide.clientHeight;
  const ratio = distance ? guide.scrollTop / distance : 0;
  bar.style.width = `${ratio * 100}%`;
};
guide.addEventListener("scroll", updateBar);
