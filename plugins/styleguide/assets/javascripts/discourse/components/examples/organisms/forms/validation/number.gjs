import Form from "discourse/components/form";

export default <template>
  <Form @validateOn="change" as |form|>
    <form.Field
      @name="guests"
      @showOptional={{false}}
      @title="Guests"
      @type="input-number"
      @validation="integer|between:1,10"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Submit />
  </Form>
</template>
