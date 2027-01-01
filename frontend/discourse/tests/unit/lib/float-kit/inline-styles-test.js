import { module, test } from "qunit";
import InlineStyles from "discourse/float-kit/lib/inline-styles";

module("Unit | Lib | FloatKit | InlineStyles", function () {
  for (const originalPriority of ["important", ""]) {
    const priority = originalPriority ? "" : "important";

    test(`a custom property can temporarily change to ${priority || "normal"} priority`, function (assert) {
      const { style } = document.createElement("div");
      const overrides = new InlineStyles(style);
      const property = "--offset";
      style.setProperty(property, "11px", originalPriority);

      overrides.set(property, "14px", priority || undefined);
      assert.strictEqual(
        style.getPropertyValue(property),
        "14px",
        "the temporary value takes effect"
      );
      assert.strictEqual(
        style.getPropertyPriority(property),
        priority,
        "the override owns the priority"
      );

      overrides.restore(property);
      assert.strictEqual(
        style.getPropertyValue(property),
        "11px",
        "the original value returns"
      );
      assert.strictEqual(
        style.getPropertyPriority(property),
        originalPriority,
        "the original priority returns"
      );
    });
  }
});
