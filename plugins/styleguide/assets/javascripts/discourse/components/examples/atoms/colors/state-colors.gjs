import DButton from "discourse/ui-kit/d-button";
import DHighlightedCode from "discourse/ui-kit/d-highlighted-code";
import { i18n } from "discourse-i18n";
import ColorExample from "discourse/plugins/styleguide/discourse/components/color-example";

const CODE = `- const day = "Tuesday";\n+ const day = "Thursday";`;

export default <template>
  <section class="color-row">
    <ColorExample @color="success" />
    <ColorExample @color="success-hover" />
    <ColorExample @color="success-medium" />
    <ColorExample @color="success-low" />
    <ColorExample @color="success-very-low" />
    <ColorExample @color="highlight-success" />
  </section>
  <section class="color-row">
    <ColorExample @color="danger" />
    <ColorExample @color="danger-hover" />
    <ColorExample @color="danger-medium" />
    <ColorExample @color="danger-low-mid" />
    <ColorExample @color="danger-low" />
    <ColorExample @color="danger-very-low" />
    <ColorExample @color="highlight-danger" />
  </section>

  <div class="styleguide-state-colors">
    <div class="styleguide-state-colors__buttons">
      <DButton
        class="btn-success"
        @icon="check"
        @label="styleguide.sections.colors.state_colors.save"
      />
      <DButton
        class="btn-danger"
        @icon="trash-can"
        @label="styleguide.sections.colors.state_colors.delete"
      />
    </div>

    <div class="alert alert-success">
      {{i18n "styleguide.sections.colors.state_colors.success_alert"}}
    </div>
    <div class="alert alert-error">
      {{i18n "styleguide.sections.colors.state_colors.danger_alert"}}
    </div>

    <div class="styleguide-state-colors__box --success">
      <div class="styleguide-state-colors__box-title">
        {{i18n "styleguide.sections.colors.state_colors.success_box_title"}}
      </div>
      <div class="styleguide-state-colors__box-body">
        {{i18n "styleguide.sections.colors.state_colors.success_box_text"}}
      </div>
    </div>
    <div class="styleguide-state-colors__box --danger">
      <div class="styleguide-state-colors__box-title">
        {{i18n "styleguide.sections.colors.state_colors.danger_box_title"}}
      </div>
      <div class="styleguide-state-colors__box-body">
        {{i18n "styleguide.sections.colors.state_colors.danger_box_text"}}
      </div>
    </div>

    <div class="styleguide-state-colors__diff">
      <span>{{i18n
          "styleguide.sections.colors.state_colors.diff_before"
        }}</span>
      <del>{{i18n "styleguide.sections.colors.state_colors.diff_removed"}}</del>
      <ins>
        {{i18n "styleguide.sections.colors.state_colors.diff_added"}}
        <a href="/styleguide/atoms/colors">{{i18n
            "styleguide.sections.colors.state_colors.diff_link"
          }}</a>
      </ins>
    </div>

    <DHighlightedCode @code={{CODE}} @lang="diff" />
  </div>
</template>
