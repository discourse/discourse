import { helper } from "@ember/component/helper";

export default helper(([labels, value]) => {
  return labels && Object.hasOwn(labels, value) ? labels[value] : value;
});
