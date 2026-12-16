import Component from "@glimmer/component";
import DUploadOverlay from "discourse/ui-kit/d-upload-overlay";
import { i18n } from "discourse-i18n";
import ChatThread from "discourse/plugins/chat/discourse/models/chat-thread";

export default class ChatUploadDropZone extends Component {
  get title() {
    if (this.#isThread()) {
      return i18n("chat.upload_to_thread");
    } else {
      return i18n("chat.upload_to_channel", {
        title: this.args.model.title,
      });
    }
  }

  #isThread() {
    return this.args.model instanceof ChatThread;
  }

  <template>
    <DUploadOverlay class="chat-upload-drop-zone" @title={{this.title}} />
  </template>
}
