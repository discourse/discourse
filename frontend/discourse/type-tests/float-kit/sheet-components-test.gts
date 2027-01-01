import DSheet from "discourse/float-kit/components/d-sheet";

const Positives = <template>
  <DSheet.Scroll.Root as |scroll|>
    <DSheet.Scroll.View
      @controller={{scroll}}
      @onScrollStart={{hash dismissKeyboard=true}}
      @scrollGestureTrap={{hash yEnd=true}}
    >
      <DSheet.Scroll.Content @controller={{scroll}}>List</DSheet.Scroll.Content>
    </DSheet.Scroll.View>
    <DSheet.Scroll.Trigger
      @action={{hash type="scroll-by" progress=0.5}}
      @asChild={{true}}
      @controller={{scroll}}
      as |trigger|
    >
      {{#if trigger}}
        <button type="button" {{on "click" trigger.handlePress}}>More</button>
      {{/if}}
    </DSheet.Scroll.Trigger>
  </DSheet.Scroll.Root>

  <DSheet.Root as |sheet|>
    <DSheet.View
      @detents="50vh"
      @enteringAnimationSettings="smooth"
      @exitingAnimationSettings={{hash track="top" skip=true}}
      @sheet={{sheet}}
      @snapOutAcceleration="initial"
      as |view|
    >
      <view.Backdrop @themeColorDimming="auto" />
      <view.Content as |Content|>
        <Content>
          <DSheet.Header @sheet={{sheet}}>
            <:left as |button|><button.Close /></:left>
            <:title>Settings</:title>
            <:right as |Button|><Button @label="save" /></:right>
          </DSheet.Header>
          <DSheet.Handle
            @action={{hash type="step" detent=1}}
            @sheet={{sheet}}
          />
        </Content>
      </view.Content>
    </DSheet.View>
  </DSheet.Root>
</template>;

export default Positives;
