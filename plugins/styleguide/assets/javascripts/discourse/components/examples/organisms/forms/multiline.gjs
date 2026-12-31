import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Row as |row|>
      <row.Col @size={{6}}>
        <form.Field
          @name="username"
          @title="Username"
          @type="input"
          @validation="required"
          as |field|
        >
          <field.Control />
        </form.Field>
      </row.Col>
      <row.Col @size={{6}}>
        <form.Field
          @name="email"
          @showOptional={{false}}
          @title="Email"
          @type="input"
          as |field|
        >
          <field.Control />
        </form.Field>
      </row.Col>

      <row.Col @size={{12}}>
        <form.Field
          @name="address"
          @showOptional={{false}}
          @title="Address"
          @type="input"
          as |field|
        >
          <field.Control />
        </form.Field>
      </row.Col>
    </form.Row>
  </Form>
</template>
