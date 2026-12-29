import DButton from "discourse/ui-kit/d-button";
import DStack from "discourse/ui-kit/d-stack";

const Example = <template>
  <DStack as |stack|>
    <stack.Content as |parent|>
      <parent.Title>Settings</parent.Title>
      <parent.Stack as |child|>
        <child.Trigger>Next</child.Trigger>
        <child.Content as |content|>
          <content.Title>Preferences</content.Title>
          <content.Trigger @action="dismiss">Back</content.Trigger>
        </child.Content>
      </parent.Stack>
    </stack.Content>
  </DStack>

  <DStack as |stack|>
    <stack.Content as |parent|>
      {{! @glint-expect-error - only bottom sheets can expand }}
      <DButton @action={{parent.expand}}>Expand</DButton>
    </stack.Content>
  </DStack>
</template>;

export default Example;
