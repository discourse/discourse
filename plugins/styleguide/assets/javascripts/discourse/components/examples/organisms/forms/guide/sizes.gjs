import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Section>
      <form.Field
        @format="small"
        @name="small"
        @showOptional={{false}}
        @title="Small"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="medium"
        @name="medium"
        @showOptional={{false}}
        @title="Medium"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="large"
        @name="large"
        @showOptional={{false}}
        @title="Large"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="max"
        @name="max"
        @showOptional={{false}}
        @title="Max"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="full"
        @name="full"
        @showOptional={{false}}
        @title="Full"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
    </form.Section>
  </Form>
</template>
