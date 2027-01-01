import DStack from "discourse/ui-kit/d-stack";
import { i18n } from "discourse-i18n";

const StacksExample = <template>
  <DStack as |stack|>
    <stack.Trigger>
      {{i18n "styleguide.sections.sheets.open_stack"}}
    </stack.Trigger>
    <stack.Content as |content|>
      <content.Title>{{i18n
          "styleguide.sections.sheets.level"
          level=1
        }}</content.Title>
      <content.Stack as |nested|>
        <nested.Trigger>
          {{i18n "styleguide.sections.sheets.open_nested"}}
        </nested.Trigger>
        <nested.Content as |nestedContent|>
          <nestedContent.Title>{{i18n
              "styleguide.sections.sheets.level"
              level=2
            }}</nestedContent.Title>
          <nestedContent.Stack as |deepNested|>
            <deepNested.Trigger>
              {{i18n "styleguide.sections.sheets.open_deep"}}
            </deepNested.Trigger>
            <deepNested.Content as |deepNestedContent|>
              <deepNestedContent.Title>{{i18n
                  "styleguide.sections.sheets.level"
                  level=3
                }}</deepNestedContent.Title>
              <deepNestedContent.Trigger @action="dismiss">
                {{i18n "styleguide.sections.sheets.close_deep"}}
              </deepNestedContent.Trigger>
            </deepNested.Content>
          </nestedContent.Stack>
          <nestedContent.Trigger @action="dismiss">
            {{i18n "styleguide.sections.sheets.close_nested"}}
          </nestedContent.Trigger>
        </nested.Content>
      </content.Stack>
      <content.Trigger @action="dismiss">
        {{i18n "close"}}
      </content.Trigger>
    </stack.Content>
  </DStack>
</template>;

export default StacksExample;
