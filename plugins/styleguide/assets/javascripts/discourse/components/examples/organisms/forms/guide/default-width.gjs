import Form from "discourse/components/form";

const VISIBILITY = [
  { id: "public", name: "Public" },
  { id: "private", name: "Private" },
];

export default <template>
  <Form as |form|>
    <form.Field
      @name="username"
      @showOptional={{false}}
      @title="Username"
      @type="input"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Field
      @name="visibility"
      @showOptional={{false}}
      @title="Visibility"
      @type="select"
      as |field|
    >
      <field.Control @options={{VISIBILITY}} @variant="static" />
    </form.Field>
    <form.Field
      @name="email"
      @showOptional={{false}}
      @title="Email"
      @type="input-email"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
