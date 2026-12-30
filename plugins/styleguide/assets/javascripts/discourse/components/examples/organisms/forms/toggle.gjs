import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @name="enabled"
      @showOptional={{false}}
      @title="Enabled"
      @type="toggle"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
