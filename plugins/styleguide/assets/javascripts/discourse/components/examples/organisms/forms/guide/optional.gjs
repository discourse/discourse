import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @name="name"
      @title="Name"
      @type="input"
      @validation="required"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Field
      @name="contact_email"
      @title="Email"
      @type="input-email"
      @validation="required"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Field @name="company" @title="Company" @type="input" as |field|>
      <field.Control />
    </form.Field>
  </Form>
</template>
