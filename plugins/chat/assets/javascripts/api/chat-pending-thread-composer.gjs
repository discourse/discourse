import Component from "@glimmer/component";
import DAsyncContent from "discourse/ui-kit/d-async-content";

let loaded;

export default class LazyChatPendingThreadComposer extends Component {
  get module() {
    return (loaded ??=
      import("../discourse/components/chat/composer/pending-thread.js"));
  }

  <template>
    <DAsyncContent @asyncData={{this.module}}>
      <:loading></:loading>
      <:content as |module|>
        <module.default
          @autofocus={{@autofocus}}
          @channel={{@channel}}
          @disabled={{@disabled}}
          @draft={{@draft}}
          @onDraftChanged={{@onDraftChanged}}
          @onResetDraft={{@onResetDraft}}
          @onSendMessage={{@onSendMessage}}
          @onUploadActivity={{@onUploadActivity}}
          @pane={{@pane}}
          @placeholder={{@placeholder}}
          @uploadDropZone={{@uploadDropZone}}
        />
      </:content>
    </DAsyncContent>
  </template>
}
