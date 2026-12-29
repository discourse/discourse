import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.InputGroup as |inputGroup|>
      <inputGroup.Field
        @name="username"
        @showOptional={{false}}
        @title="Username"
        @type="input"
        as |field|
      >
        <field.Control />
      </inputGroup.Field>
      <inputGroup.Field
        @name="email"
        @showOptional={{false}}
        @title="Email"
        @type="input"
        as |field|
      >
        <field.Control />
      </inputGroup.Field>
    </form.InputGroup>
  </Form>
</template>
