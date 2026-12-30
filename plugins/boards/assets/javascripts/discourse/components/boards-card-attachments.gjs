import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { and } from "discourse/truth-helpers/index";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

class AttachmentPreview extends Component {
  @tracked previewFailed = false;

  @action
  handlePreviewError() {
    this.previewFailed = true;
  }

  <template>
    <span class="discourse-boards-card-attachments__preview">
      {{#if (and @url (not this.previewFailed))}}
        <img
          alt=""
          loading="lazy"
          src={{@url}}
          {{on "error" this.handlePreviewError}}
        />
      {{else}}
        {{dIcon "file"}}
      {{/if}}
    </span>
  </template>
}

const BoardsCardAttachments = <template>
  <section
    aria-label={{i18n "boards.board.attachments.title"}}
    class="discourse-boards-card-attachments"
    ...attributes
  >
    <header class="discourse-boards-card-attachments__header">
      <h2>{{i18n "boards.board.attachments.title"}}</h2>
      {{yield to="actions"}}
    </header>
    {{#if @attachments.length}}
      <ul class="discourse-boards-card-attachments__list">
        {{#each @attachments key="id" as |attachment|}}
          <li class="discourse-boards-card-attachments__item">
            <a
              class="discourse-boards-card-attachments__link"
              href={{attachment.url}}
              rel="noopener noreferrer"
              target="_blank"
            >
              <AttachmentPreview @url={{attachment.preview_url}} />
              <span class="discourse-boards-card-attachments__name">
                {{attachment.original_filename}}
                <small>{{attachment.human_filesize}}</small>
              </span>
            </a>
            {{#if @onRemove}}
              <DButton
                class="btn-flat"
                @action={{fn @onRemove attachment.id}}
                @disabled={{@disabled}}
                @icon="xmark"
                @translatedTitle={{i18n
                  "boards.board.attachments.remove"
                  filename=attachment.original_filename
                }}
              />
            {{/if}}
          </li>
        {{/each}}
      </ul>
    {{else}}
      <p>{{i18n "boards.board.attachments.empty"}}</p>
    {{/if}}
  </section>
</template>;

export default BoardsCardAttachments;
