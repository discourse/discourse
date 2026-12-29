import Form from "discourse/components/form";

const CHOICES = [
  { id: "true", name: "Yes" },
  { id: "false", name: "No" },
];

export default <template>
  <Form as |form|>
    <form.Field
      @name="enabled"
      @showOptional={{false}}
      @title="Enabled"
      @type="select"
      as |field|
    >
      <field.Control @options={{CHOICES}} @variant="static" />
    </form.Field>
  </Form>
</template>
