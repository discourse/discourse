import lazyComponent from "discourse/lib/lazy-component";
import type { Signature } from "discourse/static/sheets/d-stack";

export default lazyComponent<Signature>(
  () => import("discourse/static/sheets/d-stack")
);
