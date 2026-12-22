import { click, fillIn, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import CreateChannelModal from "../../discourse/components/modal/create-channel.gjs";

module("Integration | Concord | CreateChannelModal", function (hooks) {
  setupRenderingTest(hooks);

  const nameInput = ".form-kit__field[data-name='name'] input";

  hooks.beforeEach(function () {
    this.create = sinon.stub();
    this.addChannel = sinon.stub();
    this.model = {
      creator: { types: ["text"], create: this.create },
      sectionIndex: 0,
      sidebarSections: {
        canEdit: true,
        names: ["Gaming"],
        sections: [{ name: "Gaming" }],
        addChannel: this.addChannel,
      },
    };
  });

  async function submit(owner, model) {
    await render(<template><ModalContainer /></template>);
    owner.lookup("service:modal").show(CreateChannelModal, { model });
    await settled();
    await fillIn(nameInput, "lfg");
    await click(".concord-create-channel-modal .d-modal__footer .btn-primary");
  }

  test("a failed create keeps the form open for correction", async function (assert) {
    this.create.rejects({ responseJSON: { errors: ["Name already taken"] } });

    await submit(this.owner, this.model);

    assert
      .dom(".concord-create-channel-modal")
      .includesText("Name already taken", "shows the error");
    assert.dom(nameInput).hasValue("lfg", "preserves the entered name");
    assert.false(this.addChannel.called, "does not save a section");
  });

  test("a failed section save still opens the newly created channel", async function (assert) {
    const transition = sinon.stub(
      this.owner.lookup("service:router"),
      "transitionTo"
    );
    const toasts = this.owner.lookup("service:toasts");
    this.create.resolves({
      key: "text:42",
      route: "chat.channel",
      models: ["lfg", 42],
    });
    this.addChannel.rejects({
      responseJSON: { errors: ["Section not saved"] },
    });

    await submit(this.owner, this.model);

    assert.true(this.create.calledOnce, "only creates the channel once");
    assert.true(
      this.addChannel.calledOnceWithExactly("Gaming", "text:42"),
      "tries the selected section"
    );
    assert
      .dom(".concord-create-channel-modal")
      .doesNotExist("closes the completed form");
    assert.strictEqual(toasts.activeToasts.length, 1, "shows one notification");
    const { theme, message } = toasts.activeToasts[0].options.data;
    assert.strictEqual(theme, "warning", "warns about the partial failure");
    assert.true(
      message.includes("Section not saved"),
      "includes the server error"
    );
    assert.true(
      transition.calledOnceWithExactly("chat.channel", "lfg", 42),
      "opens the channel"
    );
  });
});
