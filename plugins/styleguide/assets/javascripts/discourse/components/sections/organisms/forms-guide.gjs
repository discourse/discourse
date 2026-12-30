import { i18n } from "discourse-i18n";
import DefaultWidthExample from "../../examples/organisms/forms/guide/default-width.gjs";
import defaultWidthSource from "../../examples/organisms/forms/guide/default-width?source=file";
import DisabledExample from "../../examples/organisms/forms/guide/disabled.gjs";
import disabledSource from "../../examples/organisms/forms/guide/disabled?source=file";
import GroupingExample from "../../examples/organisms/forms/guide/grouping.gjs";
import groupingSource from "../../examples/organisms/forms/guide/grouping?source=file";
import HelpExample from "../../examples/organisms/forms/guide/help.gjs";
import helpSource from "../../examples/organisms/forms/guide/help?source=file";
import HiddenTitleExample from "../../examples/organisms/forms/guide/hidden-title.gjs";
import hiddenTitleSource from "../../examples/organisms/forms/guide/hidden-title?source=file";
import LabelWidthExample from "../../examples/organisms/forms/guide/label-width.gjs";
import labelWidthSource from "../../examples/organisms/forms/guide/label-width?source=file";
import OptionalExample from "../../examples/organisms/forms/guide/optional.gjs";
import optionalSource from "../../examples/organisms/forms/guide/optional?source=file";
import ParentSizeExample from "../../examples/organisms/forms/guide/parent-size.gjs";
import parentSizeSource from "../../examples/organisms/forms/guide/parent-size?source=file";
import SettingsExample from "../../examples/organisms/forms/guide/settings.gjs";
import settingsSource from "../../examples/organisms/forms/guide/settings?source=file";
import SizesExample from "../../examples/organisms/forms/guide/sizes.gjs";
import sizesSource from "../../examples/organisms/forms/guide/sizes?source=file";
import StyleguideExample from "../../styleguide-example.gjs";

const FormsGuide = <template>
  <div class="section-description">{{i18n
      "styleguide.sections.forms.guide.intro"
    }}</div>

  <h2 class="styleguide-group__title">{{i18n
      "styleguide.sections.forms.guide.sizing_title"
    }}</h2>

  <StyleguideExample
    @code={{defaultWidthSource}}
    @description={{i18n
      "styleguide.sections.forms.guide.default_width_description"
    }}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.default_width_example"}}
  >
    <DefaultWidthExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{sizesSource}}
    @description={{i18n "styleguide.sections.forms.guide.sizes_description"}}
    @headingLevel={{3}}
    @note={{i18n "styleguide.sections.forms.guide.sizes_note"}}
    @title={{i18n "styleguide.sections.forms.guide.sizes_example"}}
  >
    <SizesExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{parentSizeSource}}
    @description={{i18n
      "styleguide.sections.forms.guide.parent_size_description"
    }}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.parent_size_example"}}
  >
    <ParentSizeExample />
  </StyleguideExample>

  <h2 class="styleguide-group__title">{{i18n
      "styleguide.sections.forms.guide.optional_title"
    }}</h2>

  <StyleguideExample
    @code={{optionalSource}}
    @description={{i18n "styleguide.sections.forms.guide.optional_description"}}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.optional_example"}}
  >
    <OptionalExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{settingsSource}}
    @description={{i18n "styleguide.sections.forms.guide.settings_description"}}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.settings_example"}}
  >
    <SettingsExample />
  </StyleguideExample>

  <h2 class="styleguide-group__title">{{i18n
      "styleguide.sections.forms.guide.labels_title"
    }}</h2>

  <StyleguideExample
    @code={{helpSource}}
    @description={{i18n "styleguide.sections.forms.guide.help_description"}}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.help_example"}}
  >
    <HelpExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{labelWidthSource}}
    @description={{i18n
      "styleguide.sections.forms.guide.label_width_description"
    }}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.label_width_example"}}
  >
    <LabelWidthExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{hiddenTitleSource}}
    @description={{i18n
      "styleguide.sections.forms.guide.hidden_title_description"
    }}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.hidden_title_example"}}
  >
    <HiddenTitleExample />
  </StyleguideExample>

  <StyleguideExample
    @code={{disabledSource}}
    @description={{i18n "styleguide.sections.forms.guide.disabled_description"}}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.disabled_example"}}
  >
    <DisabledExample />
  </StyleguideExample>

  <h2 class="styleguide-group__title">{{i18n
      "styleguide.sections.forms.guide.grouping_title"
    }}</h2>

  <StyleguideExample
    @code={{groupingSource}}
    @description={{i18n "styleguide.sections.forms.guide.grouping_description"}}
    @headingLevel={{3}}
    @title={{i18n "styleguide.sections.forms.guide.grouping_example"}}
  >
    <GroupingExample />
  </StyleguideExample>
</template>;

export default FormsGuide;
