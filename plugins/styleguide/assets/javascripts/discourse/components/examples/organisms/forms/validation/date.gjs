import Form from "discourse/components/form";

export default <template>
  <Form @validateOn="change" as |form|>
    <form.Field
      @helpText="Any day in 2027."
      @name="start_date"
      @showOptional={{false}}
      @title="Start date"
      @type="input-date"
      @validation="dateAfterOrEqual:2027-01-01|dateBeforeOrEqual:2027-12-31"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Submit />
  </Form>
</template>
