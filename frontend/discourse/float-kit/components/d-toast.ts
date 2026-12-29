import lazyComponent from "discourse/lib/lazy-component";
import type { DToastSignature } from "./d-toast/renderer.gts";

export default lazyComponent<DToastSignature>(
  () => import("./d-toast/renderer.gts"),
  { loading: null }
);
