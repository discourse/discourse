import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @name="username"
      @showOptional={{false}}
      @title="Username"
      @type="input"
      as |field|
    >
      <field.Control placeholder="Username" />
    </form.Field>
    <form.Field
      @format="small"
      @name="age"
      @showOptional={{false}}
      @title="Age"
      @type="input-number"
      as |field|
    >
      <field.Control placeholder="Age" />
    </form.Field>
    <form.Field
      @name="slug"
      @showOptional={{false}}
      @title="Slug"
      @type="input"
      as |field|
    >
      <field.Control @before="/blog/" />
    </form.Field>
    <form.Field
      @name="timeout"
      @showOptional={{false}}
      @title="Timeout"
      @type="input-number"
      as |field|
    >
      <field.Control @after="seconds" />
    </form.Field>
    <form.Field
      @name="price"
      @showOptional={{false}}
      @title="Price"
      @type="input-number"
      as |field|
    >
      <field.Control @after="USD" @before="$" />
    </form.Field>
    <form.Field
      @description="An important password"
      @name="secret"
      @showOptional={{false}}
      @title="Secret"
      @type="password"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
