import Component from "@glimmer/component";
import { action } from "@ember/object";
import DiscourseURL from "discourse/lib/url";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { membershipCardUrl } from "../lib/boards-topic-pill.js";
import BoardsColumnLabel from "./boards-column-label.gjs";

export default class BoardsMenu extends Component {
  get memberships() {
    return this.args.data.memberships.map((membership) => ({
      ...membership,
      fancyTitle: membership.unicode_board_name || membership.board_name,
      cards: membership.cards.map((card) => ({
        ...card,
        fancyTitle: card.unicode_column_title || card.column_title,
      })),
    }));
  }

  @action
  goToBoard(membership) {
    this.args.close();
    DiscourseURL.routeTo(membershipCardUrl(membership));
  }

  <template>
    <DDropdownMenu as |dropdown|>
      {{#each this.memberships as |membership|}}
        <dropdown.item>
          <DButton
            class="btn-transparent discourse-boards-boards-menu__item --with-description"
            @action={{fn this.goToBoard membership}}
          >
            <div class="discourse-boards-boards-menu__item-texts">
              <span
                class="discourse-boards-boards-menu__item-label"
              >{{membership.fancyTitle}}</span>
              {{#each membership.cards as |card|}}
                <BoardsColumnLabel
                  class="discourse-boards-boards-menu__column"
                  @color={{card.column_color}}
                  @icon={{card.column_icon}}
                  @title={{card.fancyTitle}}
                />
              {{/each}}
            </div>
          </DButton>
        </dropdown.item>
      {{/each}}
    </DDropdownMenu>
  </template>
}
