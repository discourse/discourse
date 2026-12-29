import lazyComponent from "discourse/lib/lazy-component";

export default lazyComponent(
  () => import("../discourse/components/chat/modal/new-message.gjs"),
  { loading: null }
);
