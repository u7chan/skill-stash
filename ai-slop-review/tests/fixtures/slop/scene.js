import { WebGLRenderer } from "three";
import { WebGPURenderer } from "three/webgpu";

const renderer = "gpu" in navigator ? new WebGPURenderer() : new WebGLRenderer();
export default renderer;
