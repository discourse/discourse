import lazyComponent from "discourse/lib/lazy-component";
import type { Signature } from "discourse/static/sheets/d-bottom-sheet";

export default lazyComponent<Signature>(
  () => import("discourse/static/sheets/d-bottom-sheet")
);
