import Form from "discourse/components/form";

export default <template>
  <Form @validateOn="change" as |form|>
    <form.Field
      @name="website"
      @showOptional={{false}}
      @title="Website"
      @type="input-url"
      @validation="url"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Submit />
  </Form>
</template>
