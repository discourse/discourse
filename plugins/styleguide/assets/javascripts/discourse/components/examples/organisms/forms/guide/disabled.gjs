import Form from "discourse/components/form";

const DATA = { plan: "Business" };

export default <template>
  <Form @data={{DATA}} as |form|>
    <form.Field
      @description="Only the owner can change the plan."
      @disabled={{true}}
      @name="plan"
      @showOptional={{false}}
      @title="Plan"
      @type="input"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
