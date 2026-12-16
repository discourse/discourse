import { tracked } from "@glimmer/tracking";
import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import Badge from "discourse/models/badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { DSelect } from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DSelectBadge from "discourse/ui-kit/select/recipes/badges/d-select-badge";

/** One badge of each kind the recipe has to draw. */
function badges() {
  return [
    Badge.create({ id: 1, name: "Spark", icon: "bolt" }),
    Badge.create({
      id: 2,
      name: "Gardener",
      image_url: "/images/gardener.png",
    }),
    Badge.create({ id: 3, name: "Old guard", icon: "fa-certificate" }),
    { id: 5, name: "Archivist", image_url: "/images/archivist.png" },
    Badge.create({
      id: 4,
      name: "Lighthouse",
      icon: "bolt",
      image_url: "/images/lighthouse.png",
    }),
  ];
}

/** Renders a badge select that shows descriptions, and opens it. Returns its driver. */
async function openWithDescriptions(options) {
  await render(
    <template>
      <DSelectBadge @descriptions={{true}} @options={{options}} />
    </template>
  );
  const select = new DSelect();
  await select.open();
  return select;
}

module(
  "Integration | ui-kit | select | recipes | DSelectBadge",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(function () {
      document.body.style.removeProperty("--d-select-glyph-size");
    });

    test("draws each badge's icon or image before its name", async function (assert) {
      const options = badges();

      await render(<template><DSelectBadge @options={{options}} /></template>);
      const select = new DSelect();
      await select.open();

      assert.dom(select.optionElement(1)).includesText("Spark");
      assert
        .dom(".d-select__glyph .d-icon-bolt", select.optionElement(1))
        .exists("an icon badge draws its icon");

      assert.dom(select.optionElement(2)).includesText("Gardener");
      assert
        .dom(".d-select__glyph img", select.optionElement(2))
        .hasAttribute(
          "src",
          "/images/gardener.png",
          "an image badge draws its image"
        );
      assert
        .dom(".d-select__glyph img", select.optionElement(2))
        .hasAttribute("alt", "", "the image is decorative beside the name");

      assert
        .dom(".d-select__glyph .d-icon-certificate", select.optionElement(3))
        .exists("a class-style icon name is converted");

      const both = select.optionElement(4);
      assert
        .dom(".d-select__glyph img", both)
        .exists("a badge with an image draws it");
      assert
        .dom(".d-select__glyph img", select.optionElement(5))
        .hasAttribute(
          "src",
          "/images/archivist.png",
          "a plain badge record from the server draws its image too"
        );
      assert.dom(".d-icon", both).doesNotExist("and not its icon as well");
    });

    test("shows the held badge's icon or image in the trigger", async function (assert) {
      const options = badges();
      const value = tracked(2);

      await render(
        <template>
          <DSelectBadge @options={{options}} @value={{value.value}} />
        </template>
      );

      assert
        .dom(".d-select__trigger .d-select__glyph img")
        .hasAttribute("src", "/images/gardener.png");
      assert.dom(".d-select__trigger").includesText("Gardener");

      value.value = 1;
      await settled();
      assert
        .dom(".d-select__trigger .d-select__glyph .d-icon-bolt")
        .exists("an icon badge shows its icon");
      assert.dom(".d-select__trigger .d-select__glyph img").doesNotExist();
    });

    test("sizes icons and images from one variable", async function (assert) {
      const options = badges();
      // Computed sizes: the test fixture is scaled, so rendered boxes are halved.
      const size = (glyph) => {
        const { width, height } = getComputedStyle(glyph);
        return [width, height];
      };

      // The open list floats outside the select, so the variable is set where both inherit it.
      document.body.style.setProperty("--d-select-glyph-size", "30px");
      await render(
        <template><DSelectBadge @options={{options}} @value={{2}} /></template>
      );

      assert.deepEqual(
        size(find(".d-select__trigger .d-select__glyph img")),
        ["30px", "30px"],
        "the held image follows the variable"
      );

      const select = new DSelect();
      await select.open();
      assert.deepEqual(
        size(select.optionElement(1).querySelector(".d-select__glyph .d-icon")),
        ["30px", "30px"],
        "a listed icon follows the variable"
      );
      assert.deepEqual(
        size(select.optionElement(2).querySelector(".d-select__glyph img")),
        ["30px", "30px"],
        "a listed image follows the variable"
      );
    });

    test("emits the picked badge's id, and null for none", async function (assert) {
      const options = badges();
      const emitted = [];
      const onChange = (id) => emitted.push(id);

      await render(
        <template>
          <DSelectBadge
            @noneOption={{true}}
            @onChange={{onChange}}
            @options={{options}}
            @value={{1}}
          />
        </template>
      );

      const select = new DSelect();
      await select.select(2);
      await select.selectNone();

      assert.deepEqual(emitted, [2, null]);
    });

    test("searches badges by name", async function (assert) {
      const options = badges();

      await render(<template><DSelectBadge @options={{options}} /></template>);
      const select = new DSelect();
      await select.search("light");

      assert.dSelect(select).hasOptions(["4"]);
    });

    test("@descriptions shows each badge's description as plain text, and nothing without it", async function (assert) {
      const options = [
        Badge.create({
          id: 1,
          name: "Spark",
          icon: "bolt",
          description:
            '<a href="/about">Granted</a> for   <b>bright</b>\nideas',
        }),
        Badge.create({ id: 2, name: "Gardener", icon: "seedling" }),
      ];

      const select = await openWithDescriptions(options);

      assert.strictEqual(
        select.option(1).description,
        "Granted for bright ideas",
        "markup is dropped, spacing kept"
      );
      assert
        .dom(
          ".d-select__option-description a, .d-select__option-description b",
          select.optionElement(1)
        )
        .doesNotExist("no markup is drawn");
      assert.strictEqual(
        select.option(2).description,
        null,
        "a badge without a description shows none"
      );

      await render(<template><DSelectBadge @options={{options}} /></template>);
      const plain = new DSelect();
      await plain.open();
      assert.strictEqual(
        plain.option(1).description,
        null,
        "descriptions are hidden unless asked for"
      );
    });

    test("@descriptions cuts a long description short, ending on a word, not a space", async function (assert) {
      const cases = [
        {
          name: "a long description",
          description: "a".repeat(500),
          expected: `${"a".repeat(200)}…`,
        },
        {
          name: "a cut that falls on a space",
          description: `${"a".repeat(199)} ${"b".repeat(100)}`,
          expected: `${"a".repeat(199)}…`,
        },
      ];

      for (const { name, description, expected } of cases) {
        const options = [Badge.create({ id: 1, name: "Spark", description })];

        const select = await openWithDescriptions(options);

        assert.strictEqual(select.option(1).description, expected, name);
      }
    });

    test("@descriptions lines a description up with the name, and every name up with the others", async function (assert) {
      const options = [
        Badge.create({
          id: 1,
          name: "Spark",
          icon: "bolt",
          description: "Bright ideas",
        }),
        Badge.create({
          id: 2,
          name: "Gardener",
          image_url: "/images/gardener.png",
          description: "Tidy gardens",
        }),
        Badge.create({ id: 3, name: "Lighthouse", icon: "bolt" }),
      ];

      const select = await openWithDescriptions(options);

      const nameStart = (id) => {
        const mark = select.optionElement(id).querySelector(".d-select__glyph");
        const text = [...mark.parentElement.childNodes].find(
          (node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim()
        );
        const range = document.createRange();
        range.selectNodeContents(text);
        return range.getBoundingClientRect().left;
      };

      for (const id of [1, 2]) {
        const descriptionStart = select
          .optionElement(id)
          .querySelector(".d-select__option-description")
          .getBoundingClientRect().left;

        assert.true(
          Math.abs(nameStart(id) - descriptionStart) < 1,
          `badge ${id}: the description starts under the name (${nameStart(id)} vs ${descriptionStart})`
        );
      }
      assert.true(
        Math.abs(nameStart(1) - nameStart(3)) < 1,
        `a name without a description starts where a described one does (${nameStart(1)} vs ${nameStart(3)})`
      );
    });
    test("@descriptions reads markup without loading it", async function (assert) {
      const probe = new URL(
        `/images/badge-description-probe-${Date.now()}.png`,
        window.location.href
      ).href;
      const options = [
        Badge.create({
          id: 1,
          name: "Spark",
          description: `Bright<img src="${probe}">`,
        }),
      ];

      const select = await openWithDescriptions(options);

      // An image requested while parsing has finished loading by the time one requested after it has.
      await new Promise((resolve) => {
        const control = new Image();
        control.addEventListener("error", resolve);
        control.addEventListener("load", resolve);
        control.src = `/images/badge-description-control-${Date.now()}.png`;
      });

      assert.strictEqual(select.option(1).description, "Bright");
      assert.strictEqual(
        performance.getEntriesByName(probe).length,
        0,
        "the description's image is never requested"
      );
    });
  }
);
