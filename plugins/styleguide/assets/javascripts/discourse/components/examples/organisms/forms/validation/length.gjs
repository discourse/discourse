import Form from "discourse/components/form";

export default <template>
  <Form @validateOn="change" as |form|>
    <form.Field
      @name="nickname"
      @showOptional={{false}}
      @title="Nickname"
      @type="input"
      @validation="length:5,16"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Submit />
  </Form>
</template>
